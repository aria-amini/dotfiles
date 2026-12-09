import json
import subprocess
from pathlib import Path

import pytest
from conftest import ROOT

HOME_SOURCE = ROOT / "home"
# --override-data merges into the real host's data, so every host sets
# osRelease.id to keep the machine running the tests from leaking in.
HOSTS = {
    "linux": {
        "os": "linux",
        "kernel": {"osrelease": "6.8.0-generic"},
        "osRelease": {"id": "ubuntu"},
    },
    "omarchy": {
        "os": "linux",
        "kernel": {"osrelease": "7.2.15-1-omarchy"},
        "osRelease": {"id": "omarchy", "idLike": "arch"},
    },
    "mac": {"os": "darwin", "kernel": {}, "osRelease": {"id": ""}},
    "windows": {"os": "windows", "kernel": {}, "osRelease": {"id": ""}},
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
                ".config/caddy-lab": False,
                ".agents/skills/tailnet-publish": False,
            },
        ),
        (
            "mac",
            {
                ".config/caddy-lab": True,
                ".config/personal-secrets": True,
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
    # Pinned to linux: the Mac now ignores personal-secrets regardless of age.
    rules = render_ignore(tmp_path, config, "linux")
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


@pytest.mark.parametrize(
    ("host", "kept"), [("omarchy", True), ("linux", False), ("mac", False)]
)
def test_omarchy_keeps_its_ghostty_and_bash_profile(host: str, kept: bool) -> None:
    rules = render(".chezmoiignore", host).split()
    assert (".config/ghostty/config" in rules) is kept
    assert (".bash_profile" in rules) is kept
    assert ".config/nvim" not in rules
    assert ".omarchy" not in rules


def run_script(
    tmp_path: Path, template: str, host: str, path: str = "/usr/bin:/bin"
) -> subprocess.CompletedProcess[str] | None:
    """Render a run_ script for a host and run it with a scratch HOME.

    Returns None when the script renders empty, which chezmoi skips.
    """
    script = render(template, host)
    if not script.strip():
        return None
    script_file = tmp_path / "script.sh"
    script_file.write_text(script)
    return subprocess.run(
        ["bash", str(script_file)],
        env={"HOME": str(tmp_path / "home"), "PATH": path},
        capture_output=True,
        text=True,
        check=False,
    )


SKILLS_SCRIPT = "run_before_claude_skills_folder.sh.tmpl"


def test_skills_folder_moves_into_agents_skills(tmp_path: Path) -> None:
    claude = tmp_path / "home/.claude/skills"
    agents = tmp_path / "home/.agents/skills"
    claude.mkdir(parents=True)
    agents.mkdir(parents=True)
    (claude / "shared").symlink_to("/opt/skills/shared")
    (agents / "shared").symlink_to("/opt/skills/shared")
    (claude / "only-claude").symlink_to("/opt/skills/only-claude")
    (claude / "local").mkdir()
    (claude / "local/SKILL.md").write_text("local skill")

    result = run_script(tmp_path, SKILLS_SCRIPT, "linux")
    assert result is not None and result.returncode == 0, result
    assert not claude.exists()
    assert sorted(p.name for p in agents.iterdir()) == [
        "local",
        "only-claude",
        "shared",
    ]
    assert (agents / "local/SKILL.md").read_text() == "local skill"
    assert str((agents / "only-claude").readlink()) == "/opt/skills/only-claude"

    again = run_script(tmp_path, SKILLS_SCRIPT, "linux")
    assert again is not None
    assert (again.returncode, again.stdout, again.stderr) == (0, "", "")


def test_skills_folder_conflict_stops_without_moving(tmp_path: Path) -> None:
    claude = tmp_path / "home/.claude/skills"
    agents = tmp_path / "home/.agents/skills"
    claude.mkdir(parents=True)
    agents.mkdir(parents=True)
    (claude / "same-name").symlink_to("/opt/a")
    (agents / "same-name").symlink_to("/opt/b")

    result = run_script(tmp_path, SKILLS_SCRIPT, "linux")
    assert result is not None
    assert result.returncode != 0
    assert "Merge them by hand" in result.stderr
    assert str((claude / "same-name").readlink()) == "/opt/a"


def test_skills_folder_script_skips_windows(tmp_path: Path) -> None:
    assert run_script(tmp_path, SKILLS_SCRIPT, "windows") is None


NVIM_SCRIPT = "run_before_omarchy_nvim.sh.tmpl"


@pytest.mark.parametrize("package_installed", [True, False])
def test_omarchy_lazyvim_moves_aside(tmp_path: Path, package_installed: bool) -> None:
    nvim = tmp_path / "home/.config/nvim"
    nvim.mkdir(parents=True)
    (nvim / "lazyvim.json").write_text("{}")
    fake_bin = tmp_path / "bin"
    fake_bin.mkdir()
    (fake_bin / "pacman").write_text(
        f"#!/bin/sh\nexit {0 if package_installed else 1}\n"
    )
    (fake_bin / "pacman").chmod(0o755)

    result = run_script(tmp_path, NVIM_SCRIPT, "omarchy", f"{fake_bin}:/usr/bin:/bin")
    assert result is not None and result.returncode == 0, result
    assert not nvim.exists()
    backups = list(nvim.parent.glob("nvim.omarchy-*"))
    assert len(backups) == 1
    assert (backups[0] / "lazyvim.json").exists()
    assert ("omarchy pkg drop omarchy-nvim" in result.stdout) is package_installed

    again = run_script(tmp_path, NVIM_SCRIPT, "omarchy", f"{fake_bin}:/usr/bin:/bin")
    assert again is not None
    assert (again.returncode, again.stdout) == (0, "")


def test_omarchy_nvim_script_leaves_other_configs(tmp_path: Path) -> None:
    nvim = tmp_path / "home/.config/nvim"
    nvim.mkdir(parents=True)
    (nvim / "init.lua").write_text("-- mine")
    result = run_script(tmp_path, NVIM_SCRIPT, "omarchy")
    assert result is not None
    assert (result.returncode, result.stdout) == (0, "")
    assert (nvim / "init.lua").exists()


@pytest.mark.parametrize("host", ["linux", "mac", "windows"])
def test_nvim_script_runs_only_on_omarchy(tmp_path: Path, host: str) -> None:
    assert run_script(tmp_path, NVIM_SCRIPT, host) is None
