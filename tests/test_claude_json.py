import json
import os
import shutil
import subprocess
from pathlib import Path

import pytest
from conftest import ROOT

TEMPLATE = "modify_private_dot_claude.json"
LAUNCHER = ROOT / "home/dot_local/bin/executable_chrome-devtools-mcp-headless"


def make_modifier(tmp_path: Path, os_name: str) -> tuple[list[str], Path]:
    binary = shutil.which("chezmoi")
    assert binary is not None, "Install the test dependency with: mise install chezmoi"
    source = tmp_path / "source"
    source.mkdir()
    shutil.copyfile(ROOT / "home" / TEMPLATE, source / TEMPLATE)
    home = tmp_path / "home"
    home.mkdir()
    target = home / ".claude.json"
    config = tmp_path / "chezmoi.toml"
    config.write_text("")
    command = [
        binary,
        "--config",
        str(config),
        "--source",
        str(source),
        "--destination",
        str(home),
        "--persistent-state",
        str(tmp_path / "state.boltdb"),
        "--override-data",
        json.dumps({"chezmoi": {"os": os_name}}),
        "--force",
        "apply",
        str(target),
    ]
    return command, target


def apply(modifier: tuple[list[str], Path], value: str | None) -> str:
    command, target = modifier
    if value is not None:
        target.write_text(value)
    subprocess.run(command, text=True, capture_output=True, check=True)
    return target.read_text()


def check_windows_server(server: dict[str, object]) -> None:
    assert server["command"] == "cmd"
    args = server["args"]
    assert isinstance(args, list)
    assert args[:5] == [
        "/c",
        "npx",
        "-y",
        "chrome-devtools-mcp@latest",
        "--autoConnect",
    ]
    profile = args[args.index("--userDataDir") + 1]
    assert Path(profile).parts[-3:] == ("imput", "Helium", "User Data")
    assert args[args.index("--idleTimeout") + 1] == "10m"


def check_mac_server(server: dict[str, object]) -> None:
    assert server["command"] == "npx"
    args = server["args"]
    assert isinstance(args, list)
    assert args[:3] == ["-y", "chrome-devtools-mcp@latest", "--autoConnect"]
    profile = args[args.index("--userDataDir") + 1]
    assert Path(profile).parts[-3:] == (
        "Library",
        "Application Support",
        "net.imput.helium",
    )
    assert args[args.index("--idleTimeout") + 1] == "10m"


def check_devbox_server(server: dict[str, object]) -> None:
    assert str(server["command"]).endswith("chrome-devtools-mcp-headless")
    assert server["args"] == []


@pytest.mark.parametrize(
    ("os_name", "check"),
    [
        ("windows", check_windows_server),
        ("darwin", check_mac_server),
        ("linux", check_devbox_server),
    ],
)
@pytest.mark.parametrize(
    "existing",
    [
        None,
        "",
        "{}",
        json.dumps(
            {
                "numStartups": 1733300000000,
                "oauthAccount": {"emailAddress": "someone@example.com"},
                "projects": {"/work": {"allowedTools": [], "hasTrustDialog": True}},
                "mcpServers": {
                    "other": {"command": "keep"},
                    "chrome-devtools": {"command": "stale", "args": []},
                },
            }
        ),
    ],
)
def test_modifier_sets_only_the_chrome_server(
    tmp_path: Path, os_name: str, check, existing: str | None
) -> None:
    modifier = make_modifier(tmp_path, os_name)
    rendered = apply(modifier, existing)
    after = json.loads(rendered)
    check(after["mcpServers"].pop("chrome-devtools"))
    before = json.loads(existing) if existing else {}
    before.setdefault("mcpServers", {}).pop("chrome-devtools", None)
    assert after == before
    assert apply(modifier, rendered) == rendered


def test_modifier_rejects_invalid_input_without_output(tmp_path: Path) -> None:
    command, target = make_modifier(tmp_path, "linux")
    invalid = '{"numStartups": '
    target.write_text(invalid)
    result = subprocess.run(command, text=True, capture_output=True, check=False)
    assert result.returncode != 0
    assert target.read_text() == invalid


def run_launcher(home: Path) -> subprocess.CompletedProcess[str]:
    shims = home / ".local/share/mise/shims"
    shims.mkdir(parents=True)
    npx = shims / "npx"
    npx.write_text('#!/usr/bin/env bash\nprintf "%s\\n" "$@"\n')
    npx.chmod(0o755)
    return subprocess.run(
        ["bash", str(LAUNCHER)],
        env={
            **os.environ,
            "HOME": str(home),
            "PATH": "/usr/bin:/bin",
            # Port 1 never answers, so a running agent browser is ignored.
            "AGENT_BROWSER_URL": "http://127.0.0.1:1",
        },
        text=True,
        capture_output=True,
        check=False,
    )


def test_launcher_uses_the_newest_full_chromium(tmp_path: Path) -> None:
    builds = tmp_path / ".cache/ms-playwright"
    for folder in (
        "chromium-999/chrome-linux",
        "chromium-1200/chrome-linux-arm64",
        "chromium_headless_shell-1300/chrome-linux",
    ):
        (builds / folder).mkdir(parents=True)
        (builds / folder / "chrome").touch()
    result = run_launcher(tmp_path)
    assert result.returncode == 0, result.stderr
    args = result.stdout.splitlines()
    assert args[:2] == ["-y", "chrome-devtools-mcp@latest"]
    chrome = args[args.index("--executablePath") + 1]
    assert chrome == str(builds / "chromium-1200/chrome-linux-arm64/chrome")
    for flag in ("--headless", "--isolated", "--acceptInsecureCerts"):
        assert flag in args


def test_launcher_explains_a_missing_chromium(tmp_path: Path) -> None:
    result = run_launcher(tmp_path)
    assert result.returncode == 1
    assert "npx playwright install chromium" in result.stderr
    assert result.stdout == ""
