import os
import re
import shlex
import subprocess
import tomllib
from collections.abc import Callable
from pathlib import Path

import pytest
from conftest import ROOT, mise_tools

Shell = Callable[[str], subprocess.CompletedProcess[str]]


@pytest.fixture
def linux(tmp_path: Path) -> Shell:
    env = {
        **os.environ,
        "HOME": str(tmp_path),
        "PATH": "/usr/bin:/bin",
        "TMPDIR": str(tmp_path),
        "DOTFILES_ASSUME_YES": "true",
        "DOTFILES_PROFILE": "core",
        "DOTFILES_DIR": str(ROOT),
        "DOTFILES_WITH": "",
        "DOTFILES_SKIP_MANAGED_TOOLS": "false",
        "XDG_CONFIG_HOME": str(tmp_path / ".config"),
        "XDG_STATE_HOME": str(tmp_path / ".local/state"),
        "HOST_SYSTEMD_DIR": str(tmp_path / "no-systemd"),
    }

    def execute(script: str) -> subprocess.CompletedProcess[str]:
        return subprocess.run(
            [
                "bash",
                "-Eeuo",
                "pipefail",
                "-c",
                'source "$DOTFILES_DIR/setup/linux.sh"\n' + script,
            ],
            env=env,
            text=True,
            capture_output=True,
            check=False,
        )

    return execute


def test_transcripts_are_private_and_unique(linux: Shell) -> None:
    logs: list[Path] = []
    for _ in range(2):
        result = linux("""
umask 022
phase_gum() { :; }
phase_packages() { :; }
phase_git() { :; }
phase_mise() { :; }
phase_github_notice() { printf 'mock authentication output\n'; }
phase_nix() { :; }
phase_dotfiles() { :; }
phase_shell() { :; }
main
""")
        assert result.returncode == 0, result.stderr
        match = re.search(r"^transcript: (.+)$", result.stdout, re.MULTILINE)
        assert match is not None, result.stdout
        log = Path(match.group(1))
        assert log.stat().st_mode & 0o777 == 0o600
        assert "mock authentication output" in log.read_text()
        logs.append(log)
    assert logs[0] != logs[1]


def test_privileged_task_preserves_arguments_and_failure(linux: Shell) -> None:
    result = linux("""
need_sudo() { printf 'sudo checked\n'; }
sudo() { "$@"; }
probe() {
  [[ "$#" == 2 && "$1" == 'two words' && "$2" == "a'b" ]] || return 99
  return 17
}
if run_task 'Probe' --sudo probe 'two words' "a'b"; then exit 1; else rc=$?; fi
[[ $rc == 17 ]]
""")
    assert result.returncode == 0, result.stderr
    assert "sudo checked" in result.stdout
    assert "✓ Probe" not in result.stdout


@pytest.mark.parametrize("status", [0, 17])
def test_dotfile_apply_captures_output_and_preserves_failures(
    linux: Shell, tmp_path: Path, status: int
) -> None:
    binary = tmp_path / "bin" / "chezmoi"
    binary.parent.mkdir()
    binary.write_text("""#!/usr/bin/env bash
[[ "$1" == --source && "$2" == "$DOTFILES_DIR" ]] || exit 99
[[ "${*:3}" == '--no-tty --error-on-conflict apply' ]] || exit 98
[[ $DOTFILES_PROFILE == full && $DOTFILES_SKIP_MANAGED_TOOLS == true ]] || exit 97
printf '{"plugin":"aamini.sample"}\n'
exit "$APPLY_STATUS"
""")
    binary.chmod(0o755)
    script = f"""
source "$DOTFILES_DIR/setup/linux.sh"
export PATH="$HOME/bin:$PATH" APPLY_STATUS={status}
PROFILE=full
SKIP_MANAGED_TOOLS=true
INTERACTIVE=true
LOG_FILE="$HOME/transcript.log"
gum() {{
  if [[ "$1" == spin ]]; then
    while [[ "$1" != -- ]]; do shift; done
    shift; "$@"
  else
    printf '%s\\n' "${{*: -1}}"
  fi
}}
if phase_dotfiles; then rc=0; else rc=$?; fi
[[ $rc == {status} ]]
grep -q 'aamini.sample' "$LOG_FILE"
grep -q 'chezmoi --source' "$LOG_FILE"
"""
    command = shlex.quote("bash -Eeuo pipefail -c " + shlex.quote(script))
    result = linux(f"script -q -e -c {command} /dev/null")
    assert result.returncode == 0, result.stdout + result.stderr
    if status == 0:
        assert "aamini.sample" not in result.stdout
        assert "chezmoi --source" not in result.stdout
        assert re.search(r"✓ Dotfiles\s+applied", result.stdout)
        assert "in a terminal to review" not in result.stdout
    else:
        assert "aamini.sample" in result.stdout
        assert "✓ Dotfiles" not in result.stdout
        assert "in a terminal to review" in result.stdout


@pytest.mark.parametrize(
    ("steps", "sections"),
    [
        ("", ["System", "Dotfiles", "Developer Tools", "Summary"]),
        (
            "docker,tailscale,pitchfork,t3,hermes",
            [
                "System",
                "Dotfiles",
                "Developer Tools",
                "Services",
                "Summary",
            ],
        ),
        (
            "t3",
            [
                "System",
                "Dotfiles",
                "Developer Tools",
                "Services",
                "Summary",
            ],
        ),
    ],
)
def test_optional_sections(linux: Shell, steps: str, sections: list[str]) -> None:
    result = linux(f"""
PROFILE=full
OPTIONAL_STEPS='{steps}'
validate_optional_steps
configure_sections
for entry in "${{SECTIONS[@]}}"; do
  printf '%s\n' "${{entry%%|*}}"
done
[[ "${{SECTIONS[0]}}" == 'System|packages git mise nix' ]]
""")
    assert result.returncode == 0, result.stderr
    assert result.stdout.splitlines() == sections


@pytest.mark.parametrize("steps", ["invalid", "docker,invalid"])
def test_invalid_optional_step_fails_before_setup(linux: Shell, steps: str) -> None:
    result = linux(f"""
PROFILE=full
OPTIONAL_STEPS='{steps}'
phase_gum() {{ printf 'unexpected install\n'; }}
main
""")
    assert result.returncode != 0
    assert "unknown optional step: invalid" in result.stderr
    assert "unexpected install" not in result.stdout


def test_core_rejects_optional_steps(linux: Shell) -> None:
    result = linux("OPTIONAL_STEPS=tailscale; validate_optional_steps")
    assert result.returncode != 0
    assert "--with requires the full profile" in result.stderr


@pytest.mark.parametrize("selection", ["", "mise_tools\\ntailscale\\nt3"])
def test_optional_menu_controls_the_phase_list(linux: Shell, selection: str) -> None:
    script = f"""
source "$DOTFILES_DIR/setup/linux.sh"
PROFILE=full
INTERACTIVE=true
gum() {{
  if [[ "$1" == choose ]]; then
    printf '{selection}'
  else
    printf '%s\\n' "${{*: -1}}"
  fi
}}
configure_sections
printf 'selected=%s\\n' "$OPTIONAL_STEPS"
printf 'skip-managed=%s\\n' "$SKIP_MANAGED_TOOLS"
printf '%s\\n' "${{SECTIONS[@]}}"
"""
    command = shlex.quote("bash -Eeuo pipefail -c " + shlex.quote(script))
    result = linux(f"script -q -e -c {command} /dev/null")
    assert result.returncode == 0, result.stdout + result.stderr
    if selection:
        assert "selected=tailscale,t3" in result.stdout
        assert "Services|tailscale t3" in result.stdout
        assert "skip-managed=false" in result.stdout
    else:
        assert "selected=\n" in result.stdout
        assert "Services|" not in result.stdout
        assert "Workspaces|" not in result.stdout
        assert "Developer Tools|" not in result.stdout
        assert "skip-managed=true" in result.stdout
    assert "Docker|" not in result.stdout
    assert "Workspaces" not in result.stdout


def test_bootstrap_forwards_optional_steps_in_preview(linux: Shell) -> None:
    result = linux(
        'bash "$DOTFILES_DIR/bootstrap.sh" '
        "--dry-run --yes --with t3 --skip-managed-tools"
    )
    assert result.returncode == 0, result.stderr
    assert "Optional steps: t3" in result.stdout
    assert "Skip managed tools: true" in result.stdout


@pytest.mark.parametrize("branch", ["", "cleanup"])
def test_bootstrap_runs_setup_from_repository_root(
    linux: Shell, tmp_path: Path, branch: str
) -> None:
    repo = tmp_path / "dotfiles repo"
    (repo / "home").mkdir(parents=True)
    (repo / "setup").mkdir()
    (repo / ".chezmoiroot").write_text("home\n")
    (repo / "setup" / "linux.sh").write_text(
        '[[ "$DOTFILES_DIR" == "$FAKE_REPO" ]] || exit 99\n'
        '[[ "$DOTFILES_SKIP_MANAGED_TOOLS" == true ]] || exit 95\n'
        'printf "setup reached repository root\\n"\n'
    )
    binary = tmp_path / ".local" / "bin" / "chezmoi"
    binary.parent.mkdir(parents=True)
    binary.write_text("""#!/usr/bin/env bash
if [[ "$1" == --source ]]; then
  [[ "$2" == "$FAKE_REPO" ]] || exit 96
  shift 2
fi
case "$1" in
init) [[ "${*:2}" == "$EXPECTED_INIT" ]] ;;
source-path) printf '%s/home\\n' "$FAKE_REPO" ;;
execute-template)
  [[ "$2" == '{{ .chezmoi.workingTree }}' ]] || exit 98
  printf '%s\\n' "$FAKE_REPO"
  ;;
*) exit 97 ;;
esac
""")
    binary.chmod(0o755)
    flags = ""
    expected_init = "--use-builtin-git=true aria-amini"
    if branch:
        flags = f" --branch {branch} --source {shlex.quote(str(repo))}"
        expected_init = f"--use-builtin-git=true --branch {branch} aria-amini"
    script = (
        f"export FAKE_REPO={shlex.quote(str(repo))}\n"
        f"export EXPECTED_INIT={shlex.quote(expected_init)}\n"
        f'bash "$DOTFILES_DIR/bootstrap.sh" --yes --skip-managed-tools{flags}'
    )
    result = linux(script)
    assert result.returncode == 0, result.stdout + result.stderr
    assert "setup reached repository root" in result.stdout
    (repo / "setup" / "linux.sh").unlink()
    result = linux(script)
    assert result.returncode != 0
    assert "use --source DIR --branch BRANCH for a fresh clone" in result.stderr


def test_system_versions_do_not_bootstrap_github_cli(linux: Shell) -> None:
    result = linux("""
mise() {
  case "$*" in
  --version) printf '2026.10.1 linux-x64\n' ;;
  *) return 99 ;;
  esac
}
run() { printf 'unexpected bootstrap install\n'; return 99; }
phase_mise
docker() { printf 'Docker version 29.8.2, build abc\n'; }
show_version Docker 2 docker --version
""")
    assert result.returncode == 0, result.stderr
    versions = dict(re.findall(r"^  ✓ (.+?)\s+(\S+)$", result.stdout, re.MULTILINE))
    assert versions == {
        "Mise": "2026.10.1",
        "Docker": "29.8.2",
    }
    assert "Installing" not in result.stdout
    assert "unexpected bootstrap install" not in result.stdout


@pytest.mark.parametrize("state", ["absent", "authenticated", "unauthenticated"])
def test_github_summary_never_installs_or_prompts(
    linux: Shell, tmp_path: Path, state: str
) -> None:
    binary = tmp_path / "bin" / "gh"
    binary.parent.mkdir()
    binary.write_text("""#!/usr/bin/env bash
[[ $MISE_AUTO_INSTALL == false && $MISE_OFFLINE == true ]] || exit 99
printf '%s\n' "$*" >> "$HOME/gh-calls"
case "$*" in
--version) [[ $GH_STATE != absent ]] ;;
'auth status') [[ $GH_STATE == authenticated ]] ;;
*) exit 99 ;;
esac
""")
    binary.chmod(0o755)
    result = linux(f"""
export PATH="$HOME/bin:$PATH" GH_STATE={state}
INTERACTIVE=true
gum_ui() {{ printf 'unexpected prompt\\n'; return 99; }}
phase_github_notice
printf '%s\\n' "${{NOTES[@]}}"
""")
    assert result.returncode == 0, result.stdout + result.stderr
    assert "unexpected prompt" not in result.stdout
    assert ("Optional GitHub sign-in:" in result.stdout) == (state == "unauthenticated")
    calls = (tmp_path / "gh-calls").read_text().splitlines()
    assert calls == (
        ["--version"] if state == "absent" else ["--version", "auth status"]
    )


@pytest.mark.parametrize("status", [0, 17])
def test_live_output_streams_to_tty_and_preserves_logs(
    linux: Shell, status: int
) -> None:
    script = f"""
source "$DOTFILES_DIR/setup/linux.sh"
INTERACTIVE=true
gum() {{ :; }}
LOG_FILE="$HOME/transcript.log"
exec > >(tee -a "$LOG_FILE") 2>&1
rc=0
run 'Live probe' --live bash -c \\
  'printf "live output\\n"; sleep 0.3; exit {status}' || rc=$?
[[ $rc == {status} ]]
printf 'completed with %s\\n' "$rc"
sleep 0.05
grep -q 'live output' "$LOG_FILE"
"""
    command = shlex.quote("bash -Eeuo pipefail -c " + shlex.quote(script))
    result = linux(f"script -q -e -c {command} /dev/null")
    assert result.returncode == 0, result.stdout + result.stderr
    assert "Live probe..." in result.stdout
    assert "live output" in result.stdout
    assert "\x1b[" not in result.stdout.replace("\x1b[?", "")
    assert result.stdout.count("live output") == 1
    assert f"completed with {status}" in result.stdout


SERVICES_SET_UP = """
HOST_SYSTEMD_DIR="$HOME/systemd"
mkdir -p "$HOST_SYSTEMD_DIR"
docker() { :; }
dockerd() { :; }
tailscale() { :; }
id() { printf 'tester wheel docker\\n'; }
systemctl() { [[ $1 == is-enabled && $2 == --quiet ]]; }
"""


def test_installed_services(linux: Shell) -> None:
    result = linux(
        SERVICES_SET_UP
        + """
mkdir -p "$XDG_CONFIG_HOME/systemd/user"
touch "$XDG_CONFIG_HOME/systemd/user/t3code.service"
for step in docker tailscale t3; do
  setup_step_installed "$step"
  setup_step_label "$step"; printf '\n'
done
"""
    )
    assert result.returncode == 0, result.stderr
    assert result.stdout.splitlines() == [
        "Docker",
        "Tailscale",
        "T3 Code",
    ]


@pytest.mark.parametrize(
    ("step", "gap"),
    [
        ("docker", "id() { printf 'tester wheel\\n'; }"),
        ("docker", "systemctl() { [[ $3 != docker ]]; }"),
        ("tailscale", "systemctl() { [[ $3 != tailscaled ]]; }"),
        ("tailscale", "tailscale() { [[ $1 != status ]]; }"),
    ],
)
def test_installed_but_unconfigured_services_are_not_ready(
    linux: Shell, step: str, gap: str
) -> None:
    result = linux(
        SERVICES_SET_UP + gap + f"\nif setup_step_installed {step}; then exit 99; fi"
    )
    assert result.returncode == 0, result.stderr


def test_docker_client_without_engine_is_ready(linux: Shell) -> None:
    result = linux("""
docker() { :; }
command() {
  if [[ "$1" == -v && "$2" == dockerd ]]; then return 1; fi
  builtin command "$@"
}
setup_step_installed docker
""")
    assert result.returncode == 0, result.stderr


def test_absent_services_and_residual_package_are_not_installed(linux: Shell) -> None:
    result = linux("""
command() {
  if [[ "$1" == -v && "$2" =~ ^(docker|tailscale|t3)$ ]]; then return 1; fi
  builtin command "$@"
}
dpkg-query() { printf 'deinstall ok config-files'; }
for step in docker tailscale t3; do
  if setup_step_installed "$step"; then exit 99; fi
done
""")
    assert result.returncode == 0, result.stderr
    assert result.stdout == ""


def test_t3_cli_without_service_is_not_ready(linux: Shell) -> None:
    result = linux("t3() { :; }; if setup_step_installed t3; then exit 99; fi")
    assert result.returncode == 0, result.stderr
    assert result.stdout == ""


def test_entry_versions_use_offline_probes_and_active_t3_runtime(linux: Shell) -> None:
    result = linux("""
timeout() {
  [[ $MISE_AUTO_INSTALL == false && $MISE_OFFLINE == true ]]
  [[ $MISE_NO_ENV == true && $MISE_NO_HOOKS == true ]]
  shift; "$@"
}
docker() { printf 'Docker version 29.7.2, build abc\n'; }
tailscale() { printf '1.102.3\n  commit: abc\n'; }
pitchfork() { printf 'pitchfork 2.28.0\n'; }
mkdir -p "$HOME/.t3/runtime"
printf '{"activeVersion":"0.0.40"}' > "$HOME/.t3/runtime/service-state.json"
jq() {
  [[ "$2" == '.activeVersion // empty' ]]
  printf '0.0.40\n'
}
for step in docker tailscale pitchfork t3; do
  printf '%s=' "$step"; setup_step_version "$step"; printf '\n'
done
""")
    assert result.returncode == 0, result.stdout + result.stderr
    assert result.stdout.splitlines() == [
        "docker=29.7.2",
        "tailscale=1.102.3",
        "pitchfork=2.28.0",
        "t3=0.0.40",
    ]


def test_missing_pitchfork_shim_does_not_count_as_installed(linux: Shell) -> None:
    result = linux("""
pitchfork() { return 1; }
timeout() { shift; "$@"; }
if setup_step_installed pitchfork; then exit 99; fi
setup_step_version pitchfork
""")
    assert result.returncode == 0, result.stdout + result.stderr
    assert result.stdout == ""


@pytest.mark.parametrize(
    ("tools", "status"),
    [
        ("node 22 installed\\nuv 0.12 installed", "2/2 installed; sync"),
        ("uv 0.12 installed", "1/2 installed; install"),
        ("", "0/2 installed; install"),
        (
            "uv 0.12 installed\\nuv 0.13 installed\\nother 1 installed",
            "1/2 installed; install",
        ),
    ],
)
def test_managed_tools_status_is_offline(linux: Shell, tools: str, status: str) -> None:
    result = linux(f"""
managed_tool_names() {{ printf 'node\\nuv\\n'; }}
timeout() {{ shift; "$@"; }}
mise() {{
  [[ $MISE_OFFLINE == true && $MISE_NO_ENV == true && $MISE_NO_HOOKS == true ]]
  [[ "$*" == 'ls --installed --no-header' ]] || return 99
  printf '{tools}'
}}
managed_tools_status
""")
    assert result.returncode == 0, result.stderr
    assert result.stdout == status


def test_managed_tools_probe_failure_is_informational(linux: Shell) -> None:
    result = linux("""
managed_tool_names() { printf 'node\nuv\n'; }
timeout() { shift; "$@"; }
mise() { return 1; }
managed_tools_status
""")
    assert result.returncode == 0, result.stderr
    assert result.stdout == "?/2 installed; sync"


def test_fresh_machine_counts_the_source_catalog(linux: Shell) -> None:
    result = linux("""
command() {
  if [[ "$*" == '-v mise' ]]; then return 1; fi
  builtin command "$@"
}
managed_tools_status
""")
    assert result.returncode == 0, result.stdout + result.stderr
    assert result.stdout == f"0/{len(mise_tools())} installed; install"


@pytest.mark.parametrize("skip", ["false", "true"])
def test_menu_detects_services_and_sets_managed_default(
    linux: Shell, skip: str
) -> None:
    script = f"""
source "$DOTFILES_DIR/setup/linux.sh"
PROFILE=full
INTERACTIVE=true
SKIP_MANAGED_TOOLS={skip}
docker_ready() {{ :; }}
tailscale_ready() {{ :; }}
setup_step_version() {{ printf '1.2.3'; }}
mkdir -p "$XDG_CONFIG_HOME/systemd/user"
touch "$XDG_CONFIG_HOME/systemd/user/t3code.service"
gum() {{
  if [[ "$1" == choose ]]; then
    printf '%s\\n' "$@" > "$HOME/menu-args"
    cat "$HOME/menu-args" > /dev/tty
    [[ "$SKIP_MANAGED_TOOLS" == true ]] || printf 'mise_tools\\n'
  else
    printf '%s\\n' "${{*: -1}}"
  fi
}}
configure_sections
if grep -E '[|](docker|tailscale|pitchfork|t3)$' "$HOME/menu-args"; then exit 99; fi
selected="$(grep -A 1 -- '--selected' "$HOME/menu-args")"
if [[ {skip} == false ]]; then
  [[ "$selected" == *'Developer tools'* ]]
else
  [[ "$selected" != *'Developer tools'* ]]
fi
[[ "$selected" != *'Workspaces'* ]]
[[ "$selected" != *'Hermes'* ]]
[[ "$SKIP_MANAGED_TOOLS" == {skip} ]]
"""
    command = shlex.quote("bash -Eeuo pipefail -c " + shlex.quote(script))
    result = linux(f"script -q -e -c {command} /dev/null")
    assert result.returncode == 0, result.stdout + result.stderr
    assert re.search(r"✓ Docker\s+1\.2\.3\s+Ready", result.stdout)
    assert re.search(r"✓ T3 Code\s+1\.2\.3\s+Ready", result.stdout)


def test_host_detects_systemd(linux: Shell, tmp_path: Path) -> None:
    assert linux("host_has_systemd").returncode != 0
    (tmp_path / "no-systemd").mkdir()
    assert linux("host_has_systemd").returncode == 0


@pytest.mark.parametrize(
    ("step", "requested", "selected"),
    [
        ("docker", "", True),
        ("tailscale", "", True),
        ("docker", "docker", True),
        ("docker", "t3", False),
        ("t3", "t3", True),
        ("tailscale", "t3", False),
        ("mise_tools", "t3", True),
        ("hermes", "", False),
        ("hermes", "t3,hermes", True),
    ],
)
def test_default_selection_follows_the_request(
    linux: Shell, step: str, requested: str, selected: bool
) -> None:
    result = linux(f"setup_step_default_selected {step} '{requested}'")
    assert (result.returncode == 0) is selected


def test_menu_preselects_only_the_requested_steps(linux: Shell) -> None:
    script = """
source "$DOTFILES_DIR/setup/linux.sh"
PROFILE=full
INTERACTIVE=true
OPTIONAL_STEPS=t3
setup_step_installed() { return 1; }
gum() {
  if [[ "$1" == choose ]]; then
    printf '%s\\n' "$@" > "$HOME/menu-args"
  fi
}
configure_sections
selected="$(grep -A 1 -- '--selected' "$HOME/menu-args")"
[[ "$selected" == *'T3 Code'* ]]
[[ "$selected" == *'Developer tools'* ]]
for label in Docker Tailscale Pitchfork; do
  [[ "$selected" != *"$label"* ]]
done
"""
    command = shlex.quote("bash -Eeuo pipefail -c " + shlex.quote(script))
    result = linux(f"script -q -e -c {command} /dev/null")
    assert result.returncode == 0, result.stdout + result.stderr


@pytest.mark.parametrize(
    ("release", "expected"),
    [
        ("ID=ubuntu\nVERSION_CODENAME=noble\n", "noble"),
        (
            "ID=linuxmint\nID_LIKE=ubuntu\nVERSION_CODENAME=wilma\nUBUNTU_CODENAME=noble\n",
            "noble",
        ),
    ],
)
def test_docker_repository_uses_the_ubuntu_codename(
    linux: Shell, tmp_path: Path, release: str, expected: str
) -> None:
    os_release = tmp_path / "os-release"
    os_release.write_text(release)
    result = linux(f"HOST_OS_RELEASE={shlex.quote(str(os_release))}; ubuntu_codename")
    assert result.returncode == 0, result.stdout + result.stderr
    assert result.stdout == expected


def test_docker_repository_rejects_other_distributions(
    linux: Shell, tmp_path: Path
) -> None:
    os_release = tmp_path / "os-release"
    os_release.write_text("ID=fedora\nVERSION_CODENAME=\n")
    result = linux(
        f'HOST_OS_RELEASE={shlex.quote(str(os_release))}\ncodename="$(ubuntu_codename)"'
    )
    assert result.returncode != 0
    assert "Ubuntu only" in result.stderr


ARCH_RELEASE = "ID=arch\n"


def fake_host(tmp_path: Path, release: str, *, pacman_databases: bool = True) -> str:
    """Shell lines that point host facts at a fake os-release and pacman sync dir."""
    os_release = tmp_path / "os-release"
    os_release.write_text(release)
    sync = tmp_path / "pacman-sync"
    sync.mkdir(exist_ok=True)
    if pacman_databases:
        (sync / "core.db").write_text("")
    return (
        f"HOST_OS_RELEASE={shlex.quote(str(os_release))}\n"
        f"HOST_PACMAN_SYNC_DIR={shlex.quote(str(sync))}\n"
    )


@pytest.mark.parametrize(
    ("release", "expected"),
    [
        ("ID=ubuntu\n", "apt"),
        ("ID=debian\n", "apt"),
        ("ID=linuxmint\nID_LIKE=ubuntu\n", "apt"),
        ('ID=pop\nID_LIKE="ubuntu debian"\n', "apt"),
        ("ID=arch\n", "pacman"),
        ("ID=omarchy\nID_LIKE=arch\n", "pacman"),
        ("ID=endeavouros\nID_LIKE=arch\n", "pacman"),
    ],
)
def test_package_manager_follows_the_distribution_family(
    linux: Shell, tmp_path: Path, release: str, expected: str
) -> None:
    result = linux(fake_host(tmp_path, release) + "host_package_manager")
    assert result.returncode == 0, result.stdout + result.stderr
    assert result.stdout == expected


@pytest.mark.parametrize("release", ["ID=fedora\nID_LIKE=rhel\n", "ID=archy\n"])
def test_unsupported_distribution_fails_before_setup(
    linux: Shell, tmp_path: Path, release: str
) -> None:
    result = linux(
        fake_host(tmp_path, release)
        + "phase_gum() { printf 'unexpected install\\n'; }\nmain"
    )
    assert result.returncode != 0
    assert "unsupported Linux distribution" in result.stderr
    assert "unexpected install" not in result.stdout


ARCH_STUBS = """
need_sudo() { :; }
run() { printf 'RAN: %s\\n' "$*"; }
run_task() { run "$@"; }
show_version() { :; }
"""


def test_arch_base_packages_install_without_a_partial_upgrade(
    linux: Shell, tmp_path: Path
) -> None:
    result = linux(fake_host(tmp_path, ARCH_RELEASE) + ARCH_STUBS + "phase_packages")
    assert result.returncode == 0, result.stdout + result.stderr
    assert result.stdout.splitlines() == [
        "RAN: Installing base packages --sudo pacman -S --needed --noconfirm "
        "xz zsh curl ca-certificates libcap procps-ng"
    ]


def test_arch_without_package_databases_asks_for_an_upgrade(
    linux: Shell, tmp_path: Path
) -> None:
    result = linux(
        fake_host(tmp_path, ARCH_RELEASE, pacman_databases=False)
        + ARCH_STUBS
        + "phase_packages"
    )
    assert result.returncode != 0
    assert "RAN:" not in result.stdout
    assert "sudo pacman -Syu" in result.stderr


def test_arch_git_comes_from_pacman(linux: Shell, tmp_path: Path) -> None:
    result = linux(
        fake_host(tmp_path, ARCH_RELEASE)
        + ARCH_STUBS
        + """
git_at_least() { [[ -e "$HOME/git-installed" ]]; }
run() { printf 'RAN: %s\\n' "$*"; touch "$HOME/git-installed"; }
phase_git
"""
    )
    assert result.returncode == 0, result.stdout + result.stderr
    assert "RAN: Installing Git --sudo pacman -S --needed --noconfirm git" in (
        result.stdout
    )
    assert "ppa" not in result.stdout


def test_arch_docker_comes_from_pacman(linux: Shell, tmp_path: Path) -> None:
    result = linux(
        fake_host(tmp_path, ARCH_RELEASE)
        + ARCH_STUBS
        + """
docker_installed() { return 1; }
docker_engine_installed() { return 1; }
phase_docker
"""
    )
    assert result.returncode == 0, result.stdout + result.stderr
    assert result.stdout.splitlines()[0] == (
        "RAN: Installing Docker --sudo pacman -S --needed --noconfirm "
        "docker docker-buildx docker-compose"
    )
    assert "download.docker.com" not in result.stdout


def test_arch_tailscale_comes_from_pacman(linux: Shell, tmp_path: Path) -> None:
    result = linux(
        fake_host(tmp_path, ARCH_RELEASE)
        + ARCH_STUBS
        + """
host_has_systemd() { return 0; }
tailscale_installed() { return 1; }
root_plain() { return 0; }
run_script() { printf 'SCRIPT: %s\\n' "$2"; }
phase_tailscale
"""
    )
    assert result.returncode == 0, result.stdout + result.stderr
    assert result.stdout.splitlines()[0] == (
        "RAN: Installing Tailscale --sudo pacman -S --needed --noconfirm tailscale"
    )
    assert "SCRIPT:" not in result.stdout


def test_docker_client_only_skips_engine_setup(linux: Shell) -> None:
    result = linux("""
docker_installed() { return 0; }
docker_engine_installed() { return 1; }
docker() { printf 'Docker version 29.8.2, build abc\\n'; }
run_task() { printf 'RAN: %s\\n' "$1"; }
phase_docker
""")
    assert result.returncode == 0, result.stdout + result.stderr
    assert "RAN:" not in result.stdout
    assert "docker client only" in result.stdout


@pytest.mark.parametrize("skip", ["false", "true"])
def test_menu_selects_all_missing_options(linux: Shell, skip: str) -> None:
    script = f"""
source "$DOTFILES_DIR/setup/linux.sh"
PROFILE=full
INTERACTIVE=true
SKIP_MANAGED_TOOLS={skip}
setup_step_installed() {{ return 1; }}
gum() {{
  if [[ "$1" == choose ]]; then
    printf '%s\\n' "$@" > "$HOME/menu-args"
  fi
}}
configure_sections
selected="$(grep -A 1 -- '--selected' "$HOME/menu-args")"
for label in Docker Tailscale Pitchfork 'T3 Code'; do
  [[ "$selected" == *"$label"* ]]
done
if [[ {skip} == false ]]; then
  [[ "$selected" == *'Developer tools'* ]]
else
  [[ "$selected" != *'Developer tools'* ]]
fi
if grep -E 'Service not installed|not configured|Workspaces' "$HOME/menu-args"; then
  exit 99
fi
"""
    command = shlex.quote("bash -Eeuo pipefail -c " + shlex.quote(script))
    result = linux(f"script -q -e -c {command} /dev/null")
    assert result.returncode == 0, result.stdout + result.stderr


def test_full_debug_skip_applies_dotfiles_and_blocks_auto_install(linux: Shell) -> None:
    result = linux("""
PROFILE=full
SKIP_MANAGED_TOOLS=true
phase_gum() { :; }
phase_packages() { :; }
phase_git() { :; }
phase_mise() { :; }
phase_github_notice() { :; }
phase_nix() { :; }
phase_dotfiles() { printf 'dotfiles applied\n'; }
run() { printf 'unexpected tool install\n'; return 99; }
phase_shell() { [[ "$MISE_AUTO_INSTALL" == false ]]; }
main
""")
    assert result.returncode == 0, result.stdout + result.stderr
    assert "dotfiles applied" in result.stdout
    assert "Developer Tools|" not in result.stdout
    assert "▸ [3/3] Summary" in result.stdout
    assert "Workspaces" not in result.stdout
    assert "unexpected tool install" not in result.stdout


def test_skipped_catalog_installs_only_selected_service_prerequisites(
    linux: Shell,
) -> None:
    result = linux("""
host_has_systemd() { return 0; }
SKIP_MANAGED_TOOLS=true
run() { printf '%s\n' "$*"; }
run_task() { :; }
root_plain() { return 1; }
mise() { printf '/tools/node/bin/node\n'; }
mkdir -p "$HOME/.local/state/pitchfork/proxy"
touch "$HOME/.local/state/pitchfork/proxy/ca.pem"
phase_pitchfork
phase_t3
""")
    assert result.returncode == 0, result.stdout + result.stderr
    assert "--live mise install pitchfork" in result.stdout
    assert "--live mise install node jq" in result.stdout


def test_debug_runner_forwards_managed_skip(linux: Shell, tmp_path: Path) -> None:
    binary = tmp_path / "bin" / "docker"
    binary.parent.mkdir()
    binary.write_text("""#!/usr/bin/env bash
case "$1" in
info) exit 0 ;;
build) printf 'debug-image\n' ;;
run) printf '<%s>\n' "$@" ;;
*) exit 99 ;;
esac
""")
    binary.chmod(0o755)
    result = linux(
        f"export PATH={shlex.quote(str(binary.parent))}:$PATH\n"
        "export TERM=xterm-256color COLORTERM=truecolor\n"
        'bash "$DOTFILES_DIR/scripts/debug-linux.sh" '
        "--skip-managed-tools --yes --no-shell"
    )
    assert result.returncode == 0, result.stdout + result.stderr
    assert "<DOTFILES_SKIP_MANAGED_TOOLS=true>" in result.stdout
    assert "<DOTFILES_PROFILE=full>" in result.stdout
    assert "<TERM=xterm-256color>" in result.stdout
    assert "<COLORTERM=truecolor>" in result.stdout


def run_age_setup(
    tmp_path: Path, *, key_file: bool, config: str | None = None, encrypted: bool = True
) -> tuple[subprocess.CompletedProcess[str], Path]:
    home = tmp_path / "home"
    source = tmp_path / "source"
    home.mkdir()
    source.mkdir()
    if encrypted:
        (source / "encrypted_token.age").write_text("ciphertext")
    env = {
        **{k: v for k, v in os.environ.items() if k != "XDG_CONFIG_HOME"},
        "HOME": str(home),
        "DOTFILES_DIR": str(source),
        "DOTFILES_ASSUME_YES": "true",
    }
    if config is not None:
        (home / ".config/chezmoi").mkdir(parents=True)
        (home / ".config/chezmoi/chezmoi.toml").write_text(config)
    if key_file:
        key = tmp_path / "key.txt"
        subprocess.run(
            ["chezmoi", "age-keygen", "--output", str(key)], check=True, env=env
        )
        env["DOTFILES_AGE_KEY_FILE"] = str(key)
    result = subprocess.run(
        ["bash", "-c", f'source "{ROOT}/setup/common.sh"; ensure_age_identity'],
        env=env,
        text=True,
        capture_output=True,
        check=False,
    )
    return result, home / ".config/chezmoi"


def test_age_key_file_configures_encryption(tmp_path: Path) -> None:
    result, chezmoi_dir = run_age_setup(tmp_path, key_file=True)
    assert result.returncode == 0, result.stderr
    assert (chezmoi_dir / "age-key.txt").stat().st_mode & 0o777 == 0o600
    config = tomllib.loads((chezmoi_dir / "chezmoi.toml").read_text())
    assert config["encryption"] == "age"
    assert config["age"]["recipient"].startswith("age1")
    assert "skipped" not in result.stderr


def test_missing_age_key_skips_with_hint(tmp_path: Path) -> None:
    result, chezmoi_dir = run_age_setup(tmp_path, key_file=False)
    assert result.returncode == 0
    assert "Encrypted credentials skipped" in result.stderr
    assert not (chezmoi_dir / "chezmoi.toml").exists()


def test_existing_config_is_not_overwritten(tmp_path: Path) -> None:
    result, chezmoi_dir = run_age_setup(tmp_path, key_file=True, config="[data]\n")
    assert result.returncode == 0
    assert (chezmoi_dir / "chezmoi.toml").read_text() == "[data]\n"
    assert 'encryption = "age"' in result.stderr


def test_age_setup_ignores_repos_without_encrypted_files(tmp_path: Path) -> None:
    result, chezmoi_dir = run_age_setup(tmp_path, key_file=True, encrypted=False)
    assert result.returncode == 0
    assert result.stderr == ""
    assert not chezmoi_dir.exists()


def test_invalid_age_key_file_is_rejected_and_replaceable(tmp_path: Path) -> None:
    bad = tmp_path / "bad.txt"
    bad.write_text("not a key\n")
    source = tmp_path / "source"
    source.mkdir()
    (source / "x.age").write_text("c")
    chezmoi_dir = tmp_path / "home/.config/chezmoi"
    env = {
        **{k: v for k, v in os.environ.items() if k != "XDG_CONFIG_HOME"},
        "HOME": str(tmp_path / "home"),
        "DOTFILES_DIR": str(source),
        "DOTFILES_ASSUME_YES": "true",
        "DOTFILES_AGE_KEY_FILE": str(bad),
    }
    run = lambda: subprocess.run(  # noqa: E731
        ["bash", "-c", f'source "{ROOT}/setup/common.sh"; ensure_age_identity'],
        env=env,
        text=True,
        capture_output=True,
        check=False,
    )
    first = run()
    assert first.returncode == 0
    assert "Age key is invalid" in first.stderr
    assert not (chezmoi_dir / "age-key.txt").exists()
    good = tmp_path / "good.txt"
    subprocess.run(
        ["chezmoi", "age-keygen", "--output", str(good)], check=True, env=env
    )
    env["DOTFILES_AGE_KEY_FILE"] = str(good)
    assert run().returncode == 0
    assert (chezmoi_dir / "chezmoi.toml").exists()


def test_age_config_follows_xdg_config_home(tmp_path: Path) -> None:
    xdg = tmp_path / "xdg"
    key = tmp_path / "key.txt"
    source = tmp_path / "source"
    source.mkdir()
    (source / "x.age").write_text("c")
    subprocess.run(["chezmoi", "age-keygen", "--output", str(key)], check=True)
    result = subprocess.run(
        ["bash", "-c", f'source "{ROOT}/setup/common.sh"; ensure_age_identity'],
        env={
            **os.environ,
            "HOME": str(tmp_path / "home"),
            "XDG_CONFIG_HOME": str(xdg),
            "DOTFILES_DIR": str(source),
            "DOTFILES_AGE_KEY_FILE": str(key),
        },
        text=True,
        capture_output=True,
        check=False,
    )
    assert result.returncode == 0, result.stderr
    assert (xdg / "chezmoi/chezmoi.toml").exists()


def test_non_age_encryption_config_is_reported(tmp_path: Path) -> None:
    result, _ = run_age_setup(tmp_path, key_file=True, config='encryption = "gpg"\n')
    assert result.returncode == 0
    assert 'encryption = "age"' in result.stderr


@pytest.mark.parametrize("supported", [True, False])
def test_t3_browser_setup_preserves_user_runtime_under_sudo(
    linux: Shell, supported: bool
) -> None:
    result = linux(f"""
setup_step_version() {{ printf '0.1.1-fork.37\\n'; }}
runtime="$HOME/.t3/runtime/versions/0.1.1-fork.37/t3"
mkdir -p "$(dirname "$runtime")"
cat > "$runtime" <<'SCRIPT'
#!/bin/sh
[ "$*" = 'browser setup --help' ] || exit 99
exit {0 if supported else 1}
SCRIPT
chmod +x "$runtime"
run_task() {{ printf '<%s>\\n' "$@"; }}
setup_t3_browser
""")
    assert result.returncode == 0, result.stdout + result.stderr
    if supported:
        assert "<--sudo>" in result.stdout
        assert "<T3CODE_HOME=" in result.stdout
        assert "/.t3/runtime/versions/0.1.1-fork.37/t3>" in result.stdout
        assert "<browser>\n<setup>\n<--base-dir>" in result.stdout
        assert "/root/.t3" not in result.stdout
    else:
        assert "upgrade T3" in result.stdout
        assert "<--sudo>" not in result.stdout


def test_t3_browser_setup_reports_provisioning_failure(linux: Shell) -> None:
    result = linux("""
setup_step_version() { printf '0.1.1-fork.37\\n'; }
runtime="$HOME/.t3/runtime/versions/0.1.1-fork.37/t3"
mkdir -p "$(dirname "$runtime")"
printf '#!/bin/sh\\nexit 0\\n' > "$runtime"
chmod +x "$runtime"
run_task() { return 17; }
setup_t3_browser
""")
    assert result.returncode == 17, result.stdout + result.stderr


SHELL_STUBS = r"""
HOST_SYSTEMD_DIR="$HOME/systemd"
mkdir -p "$HOST_SYSTEMD_DIR"
zsh() { :; }
command() {
  if [[ "$1" == -v && "$2" == zsh ]]; then printf '/usr/bin/zsh\n'; return; fi
  builtin command "$@"
}
getent() { printf 'tester:x:1000:1000::/home/tester:/usr/bin/zsh\n'; }
"""


@pytest.mark.parametrize(
    ("manager", "expected"),
    [
        ("printf 'PATH=/usr/bin\\nSHELL=/usr/bin/bash\\n'", "SHELL=/usr/bin/zsh"),
        ("printf 'SHELL=/usr/bin/zsh\\n'", ""),
        ("return 1", ""),
    ],
)
def test_login_shell_updates_a_stale_user_manager(
    linux: Shell, manager: str, expected: str
) -> None:
    result = linux(
        SHELL_STUBS
        + f"""
systemctl() {{
  [[ $1 == --user ]] || return 1
  case $2 in
  show-environment) {manager} ;;
  set-environment) printf '%s' "$3" > "$HOME/manager-shell" ;;
  esac
}}
phase_shell > /dev/null
cat "$HOME/manager-shell" 2> /dev/null || true
"""
    )
    assert result.returncode == 0, result.stdout + result.stderr
    assert result.stdout == expected


def test_hermes_blocks_private_networks_for_agent_containers(linux: Shell) -> None:
    result = linux("""
sudo() { "$@"; }
ufw() { [[ $1 == status ]] && echo 'Status: active'; :; }
ufw-docker() { :; }
run_task() { shift; printf '%s\\n' "$*"; }
phase_hermes
""")
    assert result.returncode == 0, result.stdout + result.stderr
    rules = [line for line in result.stdout.splitlines() if "ufw route deny" in line]
    assert len(rules) == 5
    assert all("from 172.30.8.0/21" in rule for rule in rules)
    assert any("to 100.64.0.0/10" in rule for rule in rules)
    assert "ufw insert 1 deny in from 172.30.8.0/21" in result.stdout


def test_hermes_refuses_to_run_with_ufw_off(linux: Shell) -> None:
    result = linux("""
sudo() { "$@"; }
ufw() { [[ $1 == status ]] && echo 'Status: inactive'; :; }
ufw-docker() { :; }
run_task() { shift; printf '%s\\n' "$*"; }
phase_hermes
""")
    assert result.returncode != 0
    assert "UFW is off" in result.stdout + result.stderr
    assert "ufw route deny" not in result.stdout
