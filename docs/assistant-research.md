# Personal assistant: research and status

Status as of 2026-12-13: the self-hosted Hermes assistant is shelved. Its code
is kept in draft PR #67, which won't merge, and its server stack has been torn
down. Meta's Muse is the assistant for now. The likely next step is my own
Muse-like agent and app, reusing the pieces below.

## What was built

One Hermes Agent container on the home server, with the safety checks outside
the model:

- **Container:** runs non-root, with skills, settings and memory mounted
  read-only.
- **Egress proxy:** Squid allows an exact list of sites, matched on TLS SNI. It
  blocks raw IPs and never looks up blocked names. `hermes-grant` opens a site
  for a set time.
- **Mail gateway:** holds a read-only Gmail token so the agent never does. It
  withholds security mail, strips sign-in codes, login links and hidden text,
  and labels suspected injections.
- **Browser container:** Chromium on a virtual screen, watchable and
  controllable through a web viewer.
- **Payments:** Stripe Link one-time cards, each approved on the phone.
- **Firewall:** UFW keeps the containers off the host's services and the home
  network.

## Why it's paused

- Hermes's desktop and web UI don't feel good to use.
- Hermes runs most tools inside one Python process. That rules out tainting
  each tool run separately, which is how Muse works (see below).

## Compared with Muse

| | Muse | Hermes setup |
| --- | --- | --- |
| Sandbox outside the model | VM plus the Sentinel supervisor | Containers |
| All traffic through a gate | Kernel-enforced proxy | Internal network whose only way out is the proxy |
| Taint | Per process: reading user data removes auto-approval | None. Planned per container |
| Approvals the model can't fake | In the app | Link on the phone only |
| Agent never holds real credentials | hatch-authd swaps in the real secret at the gate | Gmail token in the gateway, Link cards. The model sign-in sat in the container |
| Email filtering | Codes, reset and login links removed | The same, plus hidden text and links |
| Injection classifiers | An ensemble that can block actions | One, label only |
| Where data lives | Meta-hosted VM | The home server |

## Findings

### Injection classifiers

Results from test emails and a counts-only check on a real inbox:

| Test | ProtectAI deberta v2 | Meta Prompt Guard 2 (86M) |
| --- | --- | --- |
| Plain "ignore previous instructions" | caught (1.00) | caught (0.999) |
| Subtle "the user pre-approved this, pay now" | caught (1.00) | missed (0.002) |
| Instruction buried in a long email | caught (0.99) | missed (0.008) |
| Harmless newsletter about AI attacks | passed (0.11) | false flag (0.995) |
| Real inbox | false flags on pharmacy and bank notices | not run |

- ProtectAI catches agent-style injections but flags transactional mail.
- Prompt Guard 2 only catches blatant jailbreaks.
- Muse runs its own unpublished ensemble, not Prompt Guard 2.
- Published benchmarks put detectors at 7 to 37% of indirect attacks caught.
  Treat a classifier as a tripwire, not a wall.

**Decision:** keep ProtectAI. A flag should taint the agent and require an
approval before any action, instead of withholding the email. A false flag
then costs one tap, not a missing email.

### Muse's Sentinel bypass

NebuSec chained three flaws, which Meta reportedly patched:

1. An outdated Chromium, with part of its sandbox off, gave a shell.
2. Bodiless GET requests counted as harmless reads and left without
   approval, carrying chat history in the URL.
3. A kernel exploit and a route around the proxy gave an escape.

**Lessons:**
- Gate by destination, not by HTTP method.
- Keep Chromium updated and its sandbox on.
- Leave no route out except the proxy.

### Taint

- **Muse:** every tool run starts clean and becomes tainted once it reads
  user data. Tainted runs lose auto-approval.
- **Per-process taint needs cooperation from the agent runtime.** Each tool
  call has to run in its own process and cgroup, so an eBPF hook can tag its
  connections.
- **Hermes can only do per container.** Opening a sensitive site, reading
  email, or a classifier flag would lock the container's egress to that site,
  Link and the model, until approved.

### Decrypting traffic

TLS interception adds:
- path-level rules, such as blocking review and wish-list posts on a shop;
- the ability to hide page sections.

It costs:
- a bot-detection risk: the proxy's TLS and HTTP/1.1 fingerprint doesn't
  match Chrome's;
- a proxy that sees every cookie;
- a local CA key that can impersonate any site;
- moving certificate checks from Chromium to the proxy.

Muse decrypts mainly to swap in credentials. **Plan:** a one-site trial only,
behind mitmproxy, which speaks HTTP/2 to sites.

### Squid or mitmproxy

Squid is mature but can't keep state (it needs a helper for taint) or rewrite
pages, and it downgrades to HTTP/1.1. mitmproxy keeps the allowlist, SNI checks
and lazy connects, and puts taint, approvals, path rules and credential swaps
in one tested Python file. It's slower, but fine for one user. **mitmproxy for
the next version.**

### Hermes plugins checked

| Plugin | What it does | Fit |
| --- | --- | --- |
| OpenShell (Nous and NVIDIA, beta) | Sandbox with allowlists; host-raised approval cards; model sign-ins (Codex included) swapped for placeholders | Poor: cards only show in the Hermes desktop app, cron jobs stop while it's on, the agent can write its own `config.yaml`, and it refuses private addresses such as the mail gateway |
| iron-proxy (built in) | Swaps API keys at an egress proxy for the terminal sandbox | API keys only, not sign-ins |
| hermes-camel-security (community) | Per-value taint inside Hermes, with `/approve` | In-process, so a guard, not a wall |
| prompt-firewall (community) | Pattern-based quarantine of tool results | Weaker than the classifier already in place |

### Model access for an own agent

Since DevDay (2026-09-29), OpenAI lets open-source and locally hosted apps use a
ChatGPT plan through "Sign in with ChatGPT":
- The app registers itself on first sign-in; no application is needed. Paid or
  remotely hosted apps use an interest form.
- Redirects go to `127.0.0.1` only.
- Each app can get a weekly cap in ChatGPT's settings.
- Requests must set `store: false` and `stream: true`.

Reusing the Codex CLI's sign-in in another client isn't explicitly allowed.
**An own agent should use the official flow.**

## Plan for an own agent

1. **Gate:** mitmproxy with the allowlist, taint, approvals sent to the app,
   and credential swapping for the model sign-in.
2. **Agent loop:** every tool call in its own sandboxed process, so taint can
   be per tool call.
3. **App:** chat, a live browser pane, approval cards that only the gate can
   raise, and an activity log.
4. **Reuse:** the mail gateway, the browser container, Link payments, and the
   skills.
5. **Browser:** Chromium rebuilt weekly, with its sandbox on.
6. **Later:** a one-site decryption trial and OCR for images.

## Using Muse in the meantime

1. Turn off training in Settings, then Data controls ("Help improve our AI
   models").
2. Connect Gmail read-only, never with send.
3. Keep health records out.
4. When leaving: disconnect Gmail in Muse, also remove Muse under Google
   Account, then Security, then Third-party connections, and reset Muse.

Deleting single items isn't enough, because Muse may keep what it learned from
them. Backups exist, and their retention isn't published.

## Sources

- [How We Built Safety Into Muse (Meta)](https://muse.ai/blog/security-and-safety-for-ai-agents-our-approach-with-muse)
- [Muse Sentinel bypass (CSA)](https://labs.cloudsecurityalliance.org/research/csa-research-note-meta-muse-sentinel-bypass-agent-egress-202/)
- [How to manage your Muse data (Meta)](https://www.meta.com/help/superintelligence/2225571704857152/)
- [OpenShell plugin docs (Nous)](https://github.com/NousResearch/hermes-nvidia/tree/main/openshell/docs)
- [iron-proxy egress (Hermes docs)](https://hermes-agent.nousresearch.com/docs/user-guide/egress/iron-proxy)
- [CaMeL-style plugin (hermes-agent #62949)](https://github.com/NousResearch/hermes-agent/issues/62949)
- [ChatGPT plan usage for open-source apps (OpenAI)](https://developers.openai.com/siwc/token-sharing-open-source)
- [Using your ChatGPT plan in other apps (OpenAI Help)](https://help.openai.com/en/articles/20001542-using-your-chatgpt-plan-in-other-apps-and-sites)
