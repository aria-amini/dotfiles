import json
import shutil
import subprocess
from pathlib import Path

import pytest
from conftest import ROOT

TEMPLATE = "modify_private_dot_claude.json"


@pytest.fixture
def modifier(tmp_path: Path) -> tuple[list[str], Path]:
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
                "projects": {"C:/work": {"allowedTools": [], "hasTrustDialog": True}},
                "mcpServers": {
                    "other": {"command": "keep"},
                    "chrome-devtools": {"command": "stale", "args": []},
                },
            }
        ),
    ],
)
def test_modifier_sets_only_the_chrome_server(
    modifier: tuple[list[str], Path], existing: str | None
) -> None:
    rendered = apply(modifier, existing)
    after = json.loads(rendered)
    server = after["mcpServers"].pop("chrome-devtools")
    assert server["command"] == "cmd"
    assert server["args"][:5] == [
        "/c",
        "npx",
        "-y",
        "chrome-devtools-mcp@latest",
        "--autoConnect",
    ]
    assert server["args"][5] == "--userDataDir"
    assert Path(server["args"][6]).parts[-3:] == ("imput", "Helium", "User Data")
    before = json.loads(existing) if existing else {}
    before.setdefault("mcpServers", {}).pop("chrome-devtools", None)
    assert after == before
    assert apply(modifier, rendered) == rendered


def test_modifier_rejects_invalid_input_without_output(
    modifier: tuple[list[str], Path],
) -> None:
    command, target = modifier
    invalid = '{"numStartups": '
    target.write_text(invalid)
    result = subprocess.run(command, text=True, capture_output=True, check=False)
    assert result.returncode != 0
    assert target.read_text() == invalid
