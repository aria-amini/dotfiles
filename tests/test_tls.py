import os
import pwd
import shutil
import subprocess
import tomllib
from pathlib import Path

import pytest
from conftest import ROOT, mise_tools
from test_setup import Shell
from test_setup import linux as linux


@pytest.fixture(scope="module")
def chezmoi_binary() -> str:
    binary = shutil.which("chezmoi")
    assert binary is not None, "Install the test dependency with: mise install chezmoi"
    return binary


@pytest.fixture
def modifier(tmp_path: Path, chezmoi_binary: str) -> tuple[list[str], Path]:
    source = tmp_path / "source"
    template = source / "dot_config/pitchfork/modify_config.toml"
    template.parent.mkdir(parents=True)
    shutil.copyfile(ROOT / "home/dot_config/pitchfork/modify_config.toml", template)
    shutil.copyfile(ROOT / "home/.chezmoidata.toml", source / ".chezmoidata.toml")
    target = tmp_path / "home/.config/pitchfork/config.toml"
    target.parent.mkdir(parents=True)
    config = tmp_path / "chezmoi.toml"
    config.write_text("")
    command = [
        chezmoi_binary,
        "--config",
        str(config),
        "--source",
        str(source),
        "--destination",
        str(tmp_path / "home"),
        "--persistent-state",
        str(tmp_path / "state.boltdb"),
        "--force",
        "apply",
        str(target),
    ]
    return command, target


MANAGED_SETTINGS = {
    "proxy": {
        "enable": True,
        "host": "127.0.0.1",
        "port": 9443,
        "sync_hosts": False,
        "idle_timeout": "30m",
        "tld": tomllib.loads((ROOT / "home/.chezmoidata.toml").read_text())["proxy"][
            "tld"
        ],
    },
    "supervisor": {"user": pwd.getpwuid(os.getuid()).pw_name},
}


@pytest.mark.parametrize(
    "config",
    [
        "",
        'namespace = "global"\n[daemons.other]\nrun = "keep"\n'
        '[slugs]\napp = {dir = "/app", daemon = "dev"}\n',
        '[daemons.tls]\nrun = "old"\n[daemons.tls.ready_cmd]\nrun = "old-check"\n'
        '[daemons.tls.health_cmd]\nrun = "old-health"\n',
        '[settings]\nlog_level = "debug"\n[settings.proxy]\nport = 1\nhttps = false\n',
    ],
)
def test_tls_modifier_preserves_other_configuration(
    config: str, modifier: tuple[list[str], Path]
) -> None:
    command, target = modifier

    def apply(value: str) -> str:
        target.write_text(value)
        subprocess.run(command, text=True, capture_output=True, check=True)
        return target.read_text()

    before = tomllib.loads(config)
    rendered = apply(config)
    after = tomllib.loads(rendered)
    assert after["daemons"].pop("tls")["retry"] is True
    for table, values in MANAGED_SETTINGS.items():
        for key, value in values.items():
            assert after["settings"][table][key] == value
    for config_table in (before, after):
        settings = config_table.get("settings", {})
        for table, values in MANAGED_SETTINGS.items():
            for key in values:
                settings.get(table, {}).pop(key, None)
            if settings.get(table) == {}:
                del settings[table]
        if settings == {}:
            config_table.pop("settings", None)
    if "daemons" in before:
        before["daemons"].pop("tls", None)
    else:
        before["daemons"] = {}
    assert after == before
    assert apply(rendered) == rendered


def test_tls_modifier_rejects_invalid_input_without_output(
    modifier: tuple[list[str], Path],
) -> None:
    command, target = modifier
    invalid = '[daemons.tls]\nrun = "unterminated'
    target.write_text(invalid)
    result = subprocess.run(command, text=True, capture_output=True, check=False)
    assert result.returncode != 0
    assert result.stdout == ""
    assert target.read_text() == invalid


def test_caddy_start_uses_live_address_and_local_token(linux: Shell) -> None:
    result = linux(r"""
mkdir -p "$HOME/.config/personal-secrets" "$HOME/.local/share/caddy-cf"
printf 'export CF_API_TOKEN=local-token\n' > "$HOME/.config/personal-secrets/caddy.env"
cat > "$HOME/.local/share/caddy-cf/caddy-cf" <<'CADDY'
#!/usr/bin/env bash
set -euo pipefail
[[ $CADDY_BIND == 100.64.0.2 ]]
[[ $CF_API_TOKEN == local-token ]]
[[ $# == 3 && $1 == run && $2 == --config ]]
[[ $3 == "$HOME/.config/caddy-lab/Caddyfile" ]]
printf started > "$HOME/started"
CADDY
chmod +x "$HOME/.local/share/caddy-cf/caddy-cf"
export CF_API_TOKEN=old
tailscale() { printf '100.64.0.2\n'; }
ip() { printf '    inet 100.64.0.2/32 scope global tailscale0\n'; }
export -f tailscale ip
bash "$DOTFILES_DIR/home/dot_local/bin/executable_caddy-start"
test -s "$HOME/started"
""")
    assert result.returncode == 0, result.stdout + result.stderr


def test_caddy_start_requires_enrollment(linux: Shell) -> None:
    result = linux('bash "$DOTFILES_DIR/home/dot_local/bin/executable_caddy-start"')
    assert result.returncode != 0
    assert "caddy.env is missing or empty" in result.stderr


def test_caddy_start_rejects_empty_token(linux: Shell) -> None:
    result = linux("""
mkdir -p "$HOME/.config/personal-secrets"
printf 'export CF_API_TOKEN=\\n' > "$HOME/.config/personal-secrets/caddy.env"
CF_API_TOKEN=inherited bash "$DOTFILES_DIR/home/dot_local/bin/executable_caddy-start"
""")
    assert result.returncode != 0
    assert "local CF_API_TOKEN is empty" in result.stderr


def test_pitchfork_setup_starts_supervisor_and_trusts_ca(linux: Shell) -> None:
    result = linux("""
host_has_systemd() { return 0; }
SKIP_MANAGED_TOOLS=false
USER=tester
XDG_STATE_HOME="$HOME/state"
mkdir -p "$XDG_STATE_HOME/pitchfork/proxy"
touch "$XDG_STATE_HOME/pitchfork/proxy/ca.pem"
run_task() { shift; [[ $1 != --sudo ]] || shift; printf '%s\n' "$*" >> "$HOME/calls"; }
mise() { [[ "$*" == "which pitchfork" ]] && printf 'pitchfork\n'; }
pitchfork() {
  case "$1 $2" in
  'supervisor status') return 1 ;;
  'proxy status') printf 'Trusted: no\n' ;;
  esac
}
phase_pitchfork
cat "$HOME/calls"
""")
    assert result.returncode == 0, result.stdout + result.stderr
    assert result.stdout.splitlines()[-4:] == [
        "loginctl enable-linger tester",
        "pitchfork boot enable",
        "pitchfork supervisor start",
        "pitchfork proxy trust",
    ]


CADDY_BUILD_STUBS = r"""
CADDY_CF_DIR="$HOME/caddy-cf"
# Setup runs mise through env, so the stub must be a file on PATH.
mkdir -p "$HOME/bin"
cat > "$HOME/bin/mise" <<'MISE'
#!/usr/bin/env bash
set -euo pipefail
[[ $1 == exec && $2 == go && $3 == -- && $4 == go && $5 == build ]]
[[ $GOFLAGS == -mod=readonly && $GOTOOLCHAIN == local ]]
[[ " $* " == *" -C $DOTFILES_DIR/scripts/linux/caddy-cf "* ]]
printf built >> "$HOME/builds"
printf '#!/bin/sh\n' > "${@: -2:1}"
chmod +x "${@: -2:1}"
MISE
chmod +x "$HOME/bin/mise"
PATH="$HOME/bin:$PATH"
sysctl() {
  [[ "$*" == '-n net.ipv4.ip_unprivileged_port_start' ]]
  printf '%s\n' "$FIRST_PORT"
}
sudo() {
  [[ $# == 3 && $1 == setcap && $2 == cap_net_bind_service=+ep ]]
  [[ $3 == "$CADDY_CF_DIR/caddy-cf.new" ]]
  printf granted > "$HOME/capability"
}
need_sudo() { :; }
"""


@pytest.mark.parametrize("first_port", [0, 443, 1024])
def test_caddy_build_grants_bind_permission_when_required(
    linux: Shell, first_port: int
) -> None:
    result = linux(
        f"FIRST_PORT={first_port}\n"
        + CADDY_BUILD_STUBS
        + r"""
build_caddy_cf
test -x "$CADDY_CF_DIR/caddy-cf"
test ! -e "$CADDY_CF_DIR/caddy-cf.new"
if [[ $FIRST_PORT -gt 443 ]]; then
  test -s "$HOME/capability"
else
  test ! -e "$HOME/capability"
fi
"""
    )
    assert result.returncode == 0, result.stdout + result.stderr


def test_caddy_build_skips_an_unchanged_module(linux: Shell) -> None:
    result = linux(
        "FIRST_PORT=0\n"
        + CADDY_BUILD_STUBS
        + r"""
build_caddy_cf
build_caddy_cf
[[ $(cat "$HOME/builds") == built ]]
printf 'stale\n' > "$CADDY_CF_DIR/stamp"
build_caddy_cf
[[ $(cat "$HOME/builds") == builtbuilt ]]
"""
    )
    assert result.returncode == 0, result.stdout + result.stderr


def test_caddy_module_pins_its_dependencies() -> None:
    module = ROOT / "scripts/linux/caddy-cf"
    go_mod = (module / "go.mod").read_text()
    assert "github.com/caddyserver/caddy/v2 v" in go_mod
    assert "github.com/caddy-dns/cloudflare v" in go_mod
    go_sum = (module / "go.sum").read_text()
    for dependency in (
        "github.com/caddyserver/caddy/v2",
        "github.com/caddy-dns/cloudflare",
    ):
        assert f"{dependency} " in go_sum
    assert "go" in mise_tools()
