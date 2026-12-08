import json
import subprocess

import pytest
from conftest import ROOT

HOME_SOURCE = ROOT / "home"
HOSTS = {
    "linux": {"os": "linux", "kernel": {"osrelease": "6.8.0-generic"}},
    "mac": {"os": "darwin", "kernel": {}},
    "windows": {"os": "windows", "kernel": {}},
}


def render(template: str, host: str) -> str:
    result = subprocess.run(
        [
            "chezmoi",
            "--source",
            str(ROOT),
            "execute-template",
            "--override-data",
            json.dumps({"chezmoi": HOSTS[host]}),
        ],
        input=(HOME_SOURCE / template).read_text(),
        capture_output=True,
        text=True,
        check=True,
    )
    return result.stdout


@pytest.mark.parametrize(
    ("host", "os", "osrelease"),
    [
        ("linux", "linux", "6.8.0-generic"),
        ("mac", "darwin", ""),
        ("windows", "windows", ""),
        ("other", "freebsd", ""),
    ],
)
def test_host_kind(host: str, os: str, osrelease: str) -> None:
    template = (
        '{{ includeTemplate "host-kind" '
        f'(dict "os" "{os}" "osrelease" "{osrelease}") }}}}'
    )
    result = subprocess.run(
        ["chezmoi", "--source", str(ROOT), "execute-template", template],
        capture_output=True,
        text=True,
        check=True,
    )
    assert result.stdout == host


@pytest.mark.parametrize(
    ("host", "ignored"),
    [
        (
            "linux",
            {
                ".config/lima": True,
                ".config/caddy-lab": False,
                ".agents/skills/tailnet-publish": False,
            },
        ),
        (
            "mac",
            {
                ".config/lima": False,
                ".config/caddy-lab": True,
                ".agents/skills/tailnet-publish": True,
            },
        ),
    ],
)
def test_ignore_rules_follow_the_host(host: str, ignored: dict[str, bool]) -> None:
    rules = render(".chezmoiignore", host).split()
    for path, expected in ignored.items():
        assert (path in rules) is expected, f"{host}: {path}"


@pytest.mark.parametrize(
    ("host", "managed"),
    [("windows", True), ("linux", True), ("mac", True)],
)
def test_browser_server_is_managed_on_windows_the_mac_and_the_vm(
    host: str, managed: bool
) -> None:
    rules = render(".chezmoiignore", host).split()
    assert (".claude.json" in rules) is not managed
    assert ("!.claude.json" in rules) is (host == "windows")
    launcher = ".local/bin/chrome-devtools-mcp-headless"
    assert (launcher in rules) is (host != "linux")


def test_windows_gets_only_the_browser_skill() -> None:
    rules = render(".chezmoiignore", "windows").split()
    assert "**" in rules
    for path in (".claude/skills", ".agents/skills", ".agents/skills/browser{,/**}"):
        assert f"!{path}" in rules
    assert not [rule for rule in rules if rule.startswith("!.agents/skills/file-pr")]


@pytest.mark.parametrize(("host", "exported"), [("linux", True), ("mac", False)])
def test_tailscale_ip_only_on_the_vm(host: str, exported: bool) -> None:
    assert ("TAILSCALE_IP" in render("dot_zprofile.tmpl", host)) is exported


def render_ignore(tmp_path, config: str, host: str | None = None) -> list[str]:
    config_file = tmp_path / "chezmoi.toml"
    config_file.write_text(config)
    command = ["chezmoi", "--config", str(config_file), "--source", str(ROOT)]
    if host is not None:
        command += ["--override-data", json.dumps({"chezmoi": HOSTS[host]})]
    result = subprocess.run(
        [*command, "execute-template"],
        input=(HOME_SOURCE / ".chezmoiignore").read_text(),
        capture_output=True,
        text=True,
        check=True,
    )
    return result.stdout.split()


@pytest.mark.parametrize(
    ("config", "ignored"), [("", True), ('encryption = "age"\n', False)]
)
def test_secrets_wait_for_age(tmp_path, config: str, ignored: bool) -> None:
    rules = render_ignore(tmp_path, config)
    assert (".config/personal-secrets" in rules) is ignored
    assert (".agents/skills/about-me" in rules) is ignored


@pytest.mark.parametrize(
    ("config", "deployed"), [("", False), ('encryption = "age"\n', True)]
)
def test_windows_gets_about_me_only_with_age(
    tmp_path, config: str, deployed: bool
) -> None:
    rules = render_ignore(tmp_path, config, "windows")
    assert ("!.agents/skills/about-me{,/**}" in rules) is deployed
    assert (".agents/skills/about-me" in rules) is not deployed
