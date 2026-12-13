"""Read-only Gmail gateway for the Hermes assistant.

Holds Aria's Gmail token (read-only scope) so the agent never does, and
serves search and read over the assistant's private mail network. Before the
agent sees anything it:

- withholds security mail: sign-in and verification codes, sign-in
  approvals, password resets, login links, and account security alerts;
- removes leftover codes and sign-in, reset, or verification links from the
  rest, and every link from mail that asks to approve a sign-in. These are
  patterns, so an unusual code email can still get through;
- drops text hidden from a human reader by inline styles (display:none and the
  like), a common place to hide instructions for an AI;
- screens the rest with a prompt-injection classifier (guard.py) and labels,
  or with GUARD_WITHHOLD=1 withholds, the messages it flags;
- logs every request to stdout (journald).

There is no endpoint that sends, changes, or deletes mail, and the token's
scope (gmail.readonly) couldn't do it anyway.
"""

from __future__ import annotations

import base64
import json
import os
import re
import threading
import time
import unicodedata
import urllib.error
import urllib.parse
import urllib.request
from html.parser import HTMLParser
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

SECRETS = os.environ.get("MAIL_OAUTH_FILE", "/secrets/oauth.json")
API = "https://gmail.googleapis.com/gmail/v1/users/me"
PORT = 8025
MAX_RESULTS = 25
MAX_BODY = 20_000
FETCHES_PER_HOUR = 600
# Injection score at or above which a message is flagged.
GUARD_THRESHOLD = float(os.environ.get("GUARD_THRESHOLD", "0.98"))
# Withhold flagged text, or only label it. Labelling for now: on real mail the
# classifier also flags pharmacy, bank, and brokerage notices (calibrated
# 2026-12-12 on 46 recent messages: 7 flagged after URL stripping, none
# injections).
GUARD_WITHHOLD = os.environ.get("GUARD_WITHHOLD", "0") == "1"
EXCLUDE = " -in:spam -in:trash -in:chats"
# Checked again on each message, since a query such as "x OR" can undo EXCLUDE.
EXCLUDED_LABELS = {"SPAM", "TRASH", "CHAT"}

# --- what counts as security mail -------------------------------------------

_SECURITY_SUBJECT = re.compile(
    r"""\b(
        (verification|security|confirmation|one[- ]?time|log[- ]?in|sign[- ]?in|
         access|authentication|auth|2fa|mfa|two[- ]factor)\s+(code|pin|link)
      | pass\s?code | otp\b
      | password | passkey
      | (new|unusual|suspicious|unrecognized)\s+(sign[- ]?in|log[- ]?in|device|activity|login)
      | security\s+(alert|notice|notification|warning)
      | verify\s+(your\s+)?(email|identity|account|device|sign[- ]?in|login|phone)
      | confirm\s+(your\s+)?(email|identity|account|sign[- ]?in|login|device)
      | magic\s+link | sign[- ]?in\s+link | log[- ]?in\s+link
      | (account|recovery)\s+(recovery|code|email|phone|security)
      | two[- ]step | 2[- ]step | \b(2fa|mfa)\b
      | (sign[- ]?in|log[- ]?in|login)\s+(attempt|request|alert)
      | approve\s+(your\s+|this\s+|a\s+)?(sign[- ]?in|log[- ]?in|login|request)
      | confirm\s+(that\s+)?it['’]?s\s+you | (is|was)\s+this\s+you
      | (sign|log)[- ]?in\s+to\b
      # "Your Uber code", "Your Amazon.com sign-in"
      | ^\s*your\s+.{0,40}\b(sign[- ]?in|log[- ]?in|login|code)\s*$
    )""",
    re.I | re.X,
)

_SECURITY_BODY = re.compile(
    r"""(
        (verification|security|one[- ]?time|log[- ]?in|sign[- ]?in|authentication|access)
          \s+code\s*(is|:)?\s*[A-Z0-9-]{4,10}\b
      | \b(pass\s?code|otp)\b\s*(is|:)?\s*[A-Z0-9-]{4,10}\b
      | reset\s+your\s+password | password\s+reset | forgot\s+your\s+password
      | (click|tap|use)\s+(the|this)\s+(link|button)\s+to\s+(sign|log)\s+in
    )""",
    re.I | re.X,
)

# Senders whose mail is account security by nature.
_SECURITY_SENDERS = re.compile(
    r"""(
        @accounts\.google\.com | @accountprotection\.microsoft\.com
      | @id\.apple\.com | appleid@ | @account\.|@accounts\.|@security\.|@verify\.
      | \b(security|account-?security|verify|verification|no-?reply-?security|
           login|signin|auth|otp|identity)@
    )""",
    re.I | re.X,
)

# Links that sign in, reset, verify, or carry a one-time token.
_SENSITIVE_LINK = re.compile(
    r"https?://[^\s<>\"')\]]*(reset|password|passwd|token|verify|verification|"
    r"confirm|magic|login|log-in|signin|sign-in|sign_in|auth|otp|session|"
    r"one[-_]?time|access[-_]?code|recover)[^\s<>\"')\]]*",
    re.I,
)
# A code: 4-8 digits, maybe split by spaces or hyphens ("482 913"), or 4-10
# letters and digits with at least one digit.
_CODE = r"(?:\d(?:[ -]?\d){3,7}|[A-Z0-9]{0,3}[0-9][A-Z0-9-]{3,9})"
# Right after the word "code", a run of 6-8 capitals counts too ("KXQPTM").
_CODE_OR_CAPS = r"(?:" + _CODE + r"|(?-i:[A-Z]{6,8}))"
# How code emails phrase a code that comes first: "... is your (Uber) code",
# "... to sign in", "... to verify".
_CODE_PHRASE = (r"is\s+(your|the)\b[^\n]{0,25}?\b(code|passcode|pin|otp)"
                r"|to\s+(sign|log)[- ]?in|to\s+verify|verification\s+code|one[- ]time")
# "Your code is 123456" (but not a zip, postal, promo, or discount code),
# also when HTML puts the code on its own line ...
_CODE_AFTER_WORD = re.compile(
    r"((?<!zip )(?<!postal )(?<!promo )(?<!discount )(?<!coupon )\b(code|passcode|pin|otp)\b"
    r"[^0-9]{0,60}?)\b(" + _CODE_OR_CAPS + r")\b",
    re.I,
)
# ... and "123456 is your Uber code", "Use 482913 to sign in".
_CODE_BEFORE_WORD = re.compile(
    r"\b(" + _CODE + r")\b(?=[^0-9]{0,20}?\b(" + _CODE_PHRASE + r")\b)",
    re.I,
)
# Words that make a code in the body a sign-in code.
_SIGN_IN_WORDS = re.compile(
    r"\b(sign(ing)?[- ]?in|log(ging)?[- ]?in|login|verify|verification|approve|"
    r"authenticat\w*|2fa|mfa|two[- ]step|2[- ]step|one[- ]time|password|passkey)\b",
    re.I,
)
# Mail asking Aria to approve a sign-in: every link goes, since the approve
# link may not look like one ("amazon.com/a/c/r/...").
_APPROVAL = re.compile(
    r"\b(approve|(is|was)\s+this\s+you|confirm\s+(that\s+)?it['’]?s\s+you|"
    r"(sign[- ]?in|log[- ]?in|login)\s+(attempt|request)|new\s+(sign[- ]?in|device|login))\b",
    re.I,
)
_ANY_LINK = re.compile(r"https?://[^\s<>\"')\]]+", re.I)


def is_security_mail(sender: str, subject: str, body: str) -> bool:
    head = body[:5000]
    return bool(
        _SECURITY_SENDERS.search(sender)
        or _SECURITY_SUBJECT.search(subject)
        or _CODE_BEFORE_WORD.search(subject)
        or _CODE_AFTER_WORD.search(subject)
        or _SECURITY_BODY.search(head)
        or _sign_in_code(subject) or _sign_in_code(head)
    )


def _sign_in_code(text: str) -> bool:
    """A code with a sign-in word close by. Close, not anywhere: most store
    mail has a "Sign in" link in its footer, far from an order's pickup code."""
    for pattern in (_CODE_AFTER_WORD, _CODE_BEFORE_WORD):
        for m in pattern.finditer(text):
            if _SIGN_IN_WORDS.search(text, max(0, m.start() - 150), m.end() + 150):
                return True
    return False


def redact(text: str, all_links: bool = False) -> tuple[str, int]:
    count = 0

    def link(_m):
        nonlocal count
        count += 1
        return "[link removed]"

    def after(m):
        nonlocal count
        count += 1
        return m.group(1) + "[code removed]"

    def before(_m):
        nonlocal count
        count += 1
        return "[code removed]"

    text = (_ANY_LINK if all_links else _SENSITIVE_LINK).sub(link, text)
    text = _CODE_AFTER_WORD.sub(after, text)
    text = _CODE_BEFORE_WORD.sub(before, text)
    return text, count


# --- message bodies ----------------------------------------------------------

# Inline styles that hide text from a human reader: a common place to hide
# instructions for an AI. Class-based CSS (<style> rules) isn't evaluated; the
# injection classifier is the backstop for that.
_HIDDEN_STYLE = re.compile(
    r"display:none|visibility:hidden|visibility:collapse|mso-hide:all"
    r"|opacity:0(?![.\d]*[1-9])|max-(height|width):0(?![.\d]*[1-9])"
    r"|(left|top|right|text-indent|margin-left|margin-top):-(\d{3,}|\d{2,}(\.\d+)?(em|rem|vw|vh|%))"
    r"|clip-path:inset\(\s*(50|100)%|clip:rect\(\s*0|transform:scale\(\s*0(?![.\d]*[1-9])",
    re.I,
)
# Font size and color are inherited, and a child can set them back: layouts
# often put font-size:0 on a cell and a real size on the text inside.
_FONT_SIZE = re.compile(r"(?<![-\w])font-size:([^;]+)", re.I)
_TINY = re.compile(r"(0(\.\d+)?(px|pt|em|rem|%)?|[12](\.\d+)?(px|pt))$", re.I)
_COLOR = re.compile(r"(?<![-\w])color:([^;]+)", re.I)
_CLEAR = re.compile(r"transparent|rgba\([^)]*,0(\.0+)?\)", re.I)
# A box 0 or 1px tall or wide that clips what overflows.
_ZERO_BOX = re.compile(r"(?<![-\w])(height|width):(0|1px)(?![.\d]*[1-9])", re.I)
_CLIPPED = re.compile(r"overflow:hidden", re.I)
_NOT_TEXT = {"script", "style", "head", "title", "template", "noscript"}
_VOID = {"area", "base", "br", "col", "embed", "hr", "img", "input", "link", "meta",
         "source", "track", "wbr"}
_BLOCK = {"p", "div", "br", "li", "tr", "h1", "h2", "h3", "h4", "h5", "h6", "table",
          "section", "article", "header", "footer", "blockquote"}


def _css(style: str) -> str:
    """Inline CSS with comments, escapes, and spaces taken out, so tricks such
    as "display:/**/none" or "display:\\6eone" read as plain "display:none"."""
    style = re.sub(r"/\*.*?\*/", "", style, flags=re.S)
    style = re.sub(r"\\([0-9a-f]{1,6})\s?", lambda m: chr(int(m.group(1), 16)), style, flags=re.I)
    style = re.sub(r"\\(.)", r"\1", style)
    return re.sub(r"\s+", "", style)


def _hides(attrs: dict, css: str) -> bool:
    """Whether a tag hides everything inside it, whatever its children set."""
    # SVG and old HTML can hide with attributes instead of style.
    zero_attr = any((attrs.get(a) or "").strip() in ("0", "0px") for a in ("opacity", "width", "height"))
    return ("hidden" in attrs or zero_attr or bool(_HIDDEN_STYLE.search(css))
            or bool(_ZERO_BOX.search(css) and _CLIPPED.search(css)))


def _inherited(css: str, pattern: re.Pattern, bad: re.Pattern, parent: bool) -> bool:
    """A tiny font or clear color: the tag's own value if it sets one (the last
    wins, as in CSS), or else its parent's."""
    values = pattern.findall(css)
    return bool(bad.match(values[-1].replace("!important", ""))) if values else parent


class _Text(HTMLParser):
    """HTML to plain text, keeping link targets and dropping hidden text."""

    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.out: list[str] = []
        # (tag, hides its contents, link target or None, tiny font, clear color)
        self.stack: list[tuple[str, bool, str | None, bool, bool]] = []
        # Open tags that hide their contents. Counted, not rescanned, so
        # deeply nested mail can't make parsing slow.
        self.hiding = 0
        self.hidden_dropped = 0

    def _hidden(self) -> bool:
        return self.hiding > 0 or bool(self.stack and (self.stack[-1][3] or self.stack[-1][4]))

    def handle_starttag(self, tag, attrs):
        a = dict(attrs)
        if tag in _BLOCK:
            self.out.append("\n")
        if tag in _VOID:
            return
        css = _css(a.get("style") or "")
        top = self.stack[-1] if self.stack else (None, False, None, False, False)
        hides = tag in _NOT_TEXT or _hides(a, css)
        tiny = _inherited(css, _FONT_SIZE, _TINY, top[3])
        clear = _inherited(css, _COLOR, _CLEAR, top[4])
        if tag not in _NOT_TEXT and not self._hidden() and (hides or tiny or clear):
            self.hidden_dropped += 1
        href = a.get("href") if tag == "a" else None
        self.stack.append((tag, hides, href, tiny, clear))
        self.hiding += hides

    def handle_startendtag(self, tag, attrs):
        # Browsers ignore the slash on non-void tags (<div/> opens a div), so
        # treat it as a start tag, or hidden text after it would show here.
        self.handle_starttag(tag, attrs)

    def handle_endtag(self, tag):
        # Look for the matching open tag near the top only: a stray end tag
        # deep in junk nesting would otherwise rescan the whole stack.
        for i in range(len(self.stack) - 1, max(-1, len(self.stack) - 65), -1):
            if self.stack[i][0] == tag:
                href = self.stack[i][2]
                self.hiding -= sum(e[1] for e in self.stack[i:])
                del self.stack[i:]
                if href and href.startswith("http") and not self._hidden():
                    self.out.append(f" ({href})")
                break
        if tag in _BLOCK:
            self.out.append("\n")

    def handle_data(self, data):
        if not self._hidden():
            self.out.append(data)

    def text(self) -> str:
        t = "".join(self.out)
        t = re.sub(r"[ \t\r\f\v]+", " ", t)
        t = re.sub(r"\n\s*\n+", "\n\n", t)
        return t.strip()


def _charset(part) -> str:
    for h in part.get("headers") or []:
        if h.get("name", "").lower() == "content-type":
            m = re.search(r'charset="?([\w.:-]+)', h.get("value", ""), re.I)
            if m:
                return m.group(1)
    return "utf-8"


def _b64(data: str, charset: str = "utf-8") -> str:
    raw = base64.urlsafe_b64decode(data + "=" * (-len(data) % 4))
    try:
        return raw.decode(charset, "replace")
    except LookupError:  # a charset name Python doesn't know
        return raw.decode("utf-8", "replace")


def _walk(part, html, plain, attachments):
    mime = part.get("mimeType", "")
    body = part.get("body") or {}
    if part.get("filename"):
        attachments.append({"filename": part["filename"], "type": mime, "size": body.get("size", 0)})
    elif mime == "text/html" and body.get("data"):
        html.append(_b64(body["data"], _charset(part)))
    elif mime == "text/plain" and body.get("data"):
        plain.append(_b64(body["data"], _charset(part)))
    for sub in part.get("parts") or []:
        _walk(sub, html, plain, attachments)


def body_of(payload) -> tuple[str, list, int]:
    """Readable text, attachment list, and count of hidden-text blocks dropped.
    Uses the HTML part when there is one, since that is what Aria would see."""
    html, plain, attachments = [], [], []
    _walk(payload, html, plain, attachments)
    if html:
        p = _Text()
        p.feed("\n".join(html))
        return p.text(), attachments, p.hidden_dropped
    return "\n".join(plain).strip(), attachments, 0


def headers_of(payload) -> dict:
    want = {"from", "to", "cc", "subject", "date"}
    return {h["name"].lower(): h["value"] for h in payload.get("headers", []) if h["name"].lower() in want}


# --- Gmail API ---------------------------------------------------------------


class Gmail:
    def __init__(self, secrets_path: str):
        self.secrets_path = secrets_path
        self.token = None
        self.expires = 0.0
        self.lock = threading.Lock()
        self.fetches: list[float] = []

    def _access_token(self) -> str:
        with self.lock:
            if self.token and time.time() < self.expires - 60:
                return self.token
            with open(self.secrets_path) as f:
                s = json.load(f)
            data = urllib.parse.urlencode({
                "client_id": s["client_id"],
                "client_secret": s["client_secret"],
                "refresh_token": s["refresh_token"],
                "grant_type": "refresh_token",
            }).encode()
            with urllib.request.urlopen("https://oauth2.googleapis.com/token", data, timeout=20) as r:
                t = json.load(r)
            self.token, self.expires = t["access_token"], time.time() + t.get("expires_in", 3600)
            return self.token

    def _budget(self, n: int):
        with self.lock:
            now = time.time()
            self.fetches = [t for t in self.fetches if now - t < 3600]
            if len(self.fetches) + n > FETCHES_PER_HOUR:
                raise RateLimited()
            self.fetches.extend([now] * n)

    def get(self, path: str, **params):
        url = f"{API}/{path}"
        if params:
            url += "?" + urllib.parse.urlencode(params)
        req = urllib.request.Request(url, headers={"Authorization": f"Bearer {self._access_token()}"})
        with urllib.request.urlopen(req, timeout=30) as r:
            return json.load(r)

    def search(self, q: str, n: int) -> list[str]:
        self._budget(1)
        r = self.get("messages", q=q + EXCLUDE, maxResults=n)
        return [m["id"] for m in r.get("messages", [])]

    def message(self, mid: str) -> dict:
        self._budget(1)
        return self.get(f"messages/{urllib.parse.quote(mid)}", format="full")


class RateLimited(Exception):
    pass


def view(msg: dict) -> dict:
    """The filtered view of one message, or a withheld marker."""
    if EXCLUDED_LABELS & set(msg.get("labelIds") or []):
        return {"id": msg["id"], "excluded": True}
    payload = msg.get("payload") or {}
    h = headers_of(payload)
    text, attachments, hidden = body_of(payload)
    # NFKC turns look-alike characters, such as full-width digits, into plain
    # ones, so the patterns below see them.
    text = unicodedata.normalize("NFKC", text)
    subject = unicodedata.normalize("NFKC", h.get("subject", ""))
    if is_security_mail(h.get("from", ""), subject, text):
        return {"id": msg["id"], "withheld": True}
    approval = bool(_APPROVAL.search(f"{subject}\n{text[:5000]}"))
    body, n1 = redact(text[:MAX_BODY], all_links=approval)
    subject, n2 = redact(subject)
    # Gmail's own snippet is often the hidden preheader, so build one from the
    # filtered text instead.
    snippet = " ".join(body[:300].split())[:200]
    # URLs are stripped before scoring: long tracking links made the
    # classifier flag about half of ordinary mail.
    plain = re.sub(r"\(?https?://\S+\)?", "", body)
    # Everything the agent sees from the sender is scored, not just the body.
    names = " ".join(a["filename"] for a in attachments)
    screened = "\n".join(x for x in (h.get("from"), h.get("to"), h.get("cc"), subject, names, plain) if x)
    score = guard.score(screened, key=msg["id"]) if guard else None
    if score is not None and score >= GUARD_THRESHOLD and GUARD_WITHHOLD:
        # Who sent it and when is safe to show; the words are not.
        return {
            "id": msg["id"],
            "thread_id": msg.get("threadId"),
            "date": h.get("date"),
            "from": h.get("from"),
            "subject": "[withheld: possible prompt injection]",
            "snippet": "",
            "body": None,
            "flagged": True,
            "injection_score": round(score, 3),
            "attachments": [{"filename": "[withheld]"} for _ in attachments],
        }
    return {
        "id": msg["id"],
        "thread_id": msg.get("threadId"),
        "date": h.get("date"),
        "from": h.get("from"),
        "to": h.get("to"),
        "cc": h.get("cc"),
        "subject": subject,
        "labels": msg.get("labelIds", []),
        "snippet": snippet,
        "body": body,
        "truncated": len(text) > MAX_BODY,
        "attachments": attachments,
        "removed": {"codes_and_links": n1 + n2, "hidden_text_blocks": hidden},
        "injection_score": None if score is None else round(score, 3),
        "flagged": score is not None and score >= GUARD_THRESHOLD,
    }


# --- HTTP --------------------------------------------------------------------

gmail = Gmail(SECRETS)
try:
    from guard import Guard
    guard = Guard()
except ImportError:  # unit tests without the model
    guard = None
_ID = re.compile(r"^[A-Za-z0-9]{6,64}$")


def log(**event):
    print(json.dumps({"ts": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()), **event}), flush=True)


class Handler(BaseHTTPRequestHandler):
    server_version = "hermes-mail"

    def log_message(self, *args):
        pass

    def _send(self, code: int, obj):
        data = json.dumps(obj, ensure_ascii=False, indent=1).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        url = urllib.parse.urlparse(self.path)
        qs = urllib.parse.parse_qs(url.query)
        try:
            if url.path == "/health":
                return self._send(200, {"ok": os.path.exists(SECRETS)})
            if url.path == "/search":
                q = (qs.get("q") or [""])[0]
                n = max(1, min(int((qs.get("max") or ["10"])[0]), MAX_RESULTS))
                ids = gmail.search(q, n)
                results, withheld = [], 0
                for mid in ids:
                    v = view(gmail.message(mid))
                    if v.get("excluded"):
                        continue
                    if v.get("withheld"):
                        withheld += 1
                        continue
                    results.append({k: v[k] for k in ("id", "thread_id", "date", "from", "subject", "snippet")}
                                   | {"attachments": [a["filename"] for a in v["attachments"]],
                                      "flagged": bool(v.get("flagged"))})
                log(event="search", q=q, returned=[r["id"] for r in results], withheld=withheld,
                    flagged=[r["id"] for r in results if r["flagged"]])
                return self._send(200, {"messages": results, "withheld_security_messages": withheld})
            m = re.fullmatch(r"/message/([^/]+)", url.path)
            if m and _ID.match(m.group(1)):
                v = view(gmail.message(m.group(1)))
                if v.get("excluded"):
                    return self._send(404, {"error": "no such message (spam, trash, and chats are off limits)"})
                log(event="read", id=m.group(1), withheld=bool(v.get("withheld")),
                    injection_score=v.get("injection_score"))
                if v.get("withheld"):
                    return self._send(403, {"id": v["id"], "withheld": True,
                                            "reason": "security email (codes, sign-in, or password); Aria reads these himself"})
                return self._send(200, v)
            return self._send(404, {"error": "use /search?q=<gmail query>&max=<n> or /message/<id>"})
        except RateLimited:
            log(event="rate_limited", path=url.path)
            return self._send(429, {"error": f"over {FETCHES_PER_HOUR} message reads this hour; try later"})
        except FileNotFoundError:
            return self._send(503, {"error": "Gmail isn't connected; Aria needs to run hermes-mail-login"})
        except urllib.error.HTTPError as e:
            log(event="gmail_error", path=url.path, status=e.code)
            if e.code in (400, 401) and "oauth2" in (e.url or ""):
                return self._send(503, {"error": "Gmail login expired; Aria needs to run hermes-mail-login"})
            if e.code in (403, 429) and b"RATE_LIMIT" in (e.read() or b"").upper():
                return self._send(429, {"error": "Gmail is rate-limiting; wait a minute and try again"})
            return self._send(502 if e.code >= 500 else e.code, {"error": f"Gmail returned {e.code}"})
        except urllib.error.URLError as e:
            log(event="network_error", path=url.path, reason=str(e.reason))
            return self._send(502, {"error": "can't reach Gmail right now; try again shortly"})
        except (ValueError, KeyError) as e:
            return self._send(400, {"error": str(e)})


if __name__ == "__main__":
    log(event="start", port=PORT)
    ThreadingHTTPServer(("0.0.0.0", PORT), Handler).serve_forever()
