import os
import shlex
import subprocess
import tomllib
from collections.abc import Callable
from functools import partial
from pathlib import Path
from typing import Any

import pytest

ROOT = Path(__file__).resolve().parent.parent
Shell = Callable[[str], subprocess.CompletedProcess[str]]


def run_linux(
    tmp_path: Path, script: str, *, tty: bool = False
) -> subprocess.CompletedProcess[str]:
    env = {
        **os.environ,
        "HOME": str(tmp_path),
        "PATH": "/usr/bin:/bin",
        "TMPDIR": str(tmp_path),
        "DOTFILES_ASSUME_YES": "true",
        "DOTFILES_PROFILE": "core",
        "DOTFILES_AGE_KEY_FILE": "",
        "DOTFILES_DIR": str(ROOT),
        "DOTFILES_WITH": "",
        "DOTFILES_SKIP_MANAGED_TOOLS": "false",
        "XDG_CONFIG_HOME": str(tmp_path / ".config"),
        "XDG_STATE_HOME": str(tmp_path / ".local/state"),
        "HOST_SYSTEMD_DIR": str(tmp_path / "no-systemd"),
    }

    command = ["bash", "-ec", 'source "$DOTFILES_DIR/scripts/linux.sh"\n' + script]
    if tty:
        command = ["script", "-qe", "-c", shlex.join(command), "/dev/null"]
    return subprocess.run(command, env=env, text=True, capture_output=True)


@pytest.fixture
def linux(tmp_path: Path) -> Shell:
    return partial(run_linux, tmp_path)


@pytest.fixture
def linux_tty(tmp_path: Path) -> Shell:
    return partial(run_linux, tmp_path, tty=True)


def mise_tools() -> dict[str, Any]:
    tools: dict[str, Any] = {}
    files = [
        ROOT / "mise-global/config.toml",
        *sorted(ROOT.glob("mise-global/conf.d/*.toml")),
    ]
    for file in files:
        tools |= tomllib.loads(file.read_text()).get("tools", {})
    return tools


def pytest_addoption(parser: pytest.Parser) -> None:
    parser.addoption("--e2e", action="store_true", help="Run Docker setup smoke tests")


def pytest_collection_modifyitems(
    config: pytest.Config, items: list[pytest.Item]
) -> None:
    if config.getoption("--e2e"):
        return
    skip = pytest.mark.skip(reason="Use --e2e to run real setup in Docker")
    for item in items:
        if "e2e" in item.keywords:
            item.add_marker(skip)
