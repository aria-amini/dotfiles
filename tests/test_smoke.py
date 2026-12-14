import re
from pathlib import Path

import pytest
from conftest import ROOT
from testcontainers.core.container import DockerContainer

pytestmark = [pytest.mark.e2e, pytest.mark.timeout(1200)]
SNAPSHOT = Path(__file__).with_name("snapshots") / "linux-core.txt"
ARTIFACTS = ROOT / ".pytest_cache" / "smoke"

INSTALL_PREREQUISITES = {
    "ubuntu:24.04": """
set -eu
apt-get update
DEBIAN_FRONTEND=noninteractive apt-get install -y curl ca-certificates sudo
""",
    # A full upgrade, never -Sy alone: setup installs from these databases.
    "archlinux:latest": """
set -eu
pacman -Syu --noconfirm curl ca-certificates sudo
""",
}

PREPARE = """
useradd --create-home --shell /bin/bash smoke
printf 'smoke ALL=(ALL) NOPASSWD: ALL\n' > /etc/sudoers.d/smoke
chmod 0440 /etc/sudoers.d/smoke
mkdir /dotfiles
cp -r /source/home /source/scripts /source/.chezmoiroot /source/mise-global \\
  /dotfiles/
chown -R smoke:smoke /dotfiles
"""

INSTALL = """
set -Eeuo pipefail
export PATH="$HOME/.local/bin:$PATH"
curl -fsSL --retry 3 https://get.chezmoi.io -o /tmp/chezmoi-installer.sh
sh /tmp/chezmoi-installer.sh -b "$HOME/.local/bin"
bash /dotfiles/scripts/linux.sh
"""

VERIFY = """
set -Eeuo pipefail
trap 'printf "Verification failed: %s\\n" "$BASH_COMMAND" >&2' ERR
export PATH="$HOME/.local/bin:$HOME/.local/share/mise/shims:$PATH"
export PATH="$HOME/.nix-profile/bin:$PATH"
gum --version
git --version
zsh --version
mise --version
nix --version
if MISE_AUTO_INSTALL=false gh --version > /dev/null 2>&1; then exit 99; fi
if MISE_AUTO_INSTALL=false uv --version > /dev/null 2>&1; then exit 99; fi
test "$(getent passwd smoke | cut -d: -f7)" = "$(command -v zsh)"
test -s "$HOME/.zshrc"
test -s "$HOME/.config/mise/config.toml"
test -s "$HOME/AGENTS.md"
chezmoi --source /dotfiles --no-tty --error-on-conflict verify --exclude scripts
logs=(/tmp/dotfiles-setup-*.log)
test "${#logs[@]}" = 1
test "$(stat -c %a "${logs[0]}")" = 600
grep -q '✓ Setup complete' "${logs[0]}"
chezmoi --source /dotfiles --no-tty --error-on-conflict apply --include scripts \\
  > /tmp/hook-reapply.txt
test ! -s /tmp/hook-reapply.txt
"""

VERIFY_COLOR = """
set -Eeuo pipefail
export PATH="$HOME/.local/bin:$PATH"
source /dotfiles/scripts/linux.sh
INTERACTIVE=true
LOG_FILE="$HOME/ui-transcript.log"
exec > >(tee -a "$LOG_FILE") 2>&1
ok 'Color probe' 'ready'
sleep 0.05
grep -q 'Color probe' "$LOG_FILE"
if grep -q $'\\033' "$LOG_FILE"; then exit 99; fi
"""


def progress_snapshot(output: str) -> str:
    lines: list[str] = []
    for line in output.splitlines():
        if line.startswith("▸ [") or line == "✓ Setup complete":
            lines.append(line)
        elif line.startswith("  ✓ "):
            label = line[4:].strip()
            label = re.sub(
                r"^(Gum|Zsh|Git|Mise|GitHub CLI|uv|Nix)\s{2,}.*$", r"\1", label
            )
            lines.append(f"✓ {label}")
        elif line.startswith("  ! "):
            lines.append(line.strip())
        elif line.startswith(("Optional GitHub sign-in:", "Open a new login session")):
            lines.append(line)
    return "\n".join(lines) + "\n"


def execute(
    container: DockerContainer,
    script: str,
    name: str,
    artifacts: Path,
    *,
    user: str = "smoke",
    tty: bool = False,
) -> str:
    result = container.get_wrapped_container().exec_run(
        ["bash", "-c", script],
        user=user,
        tty=tty,
        environment={
            "HOME": "/root" if user == "root" else "/home/smoke",
            "USER": user,
            "DOTFILES_DIR": "/dotfiles",
            "DOTFILES_PROFILE": "core",
            "DOTFILES_ASSUME_YES": "true",
        },
    )
    assert isinstance(result.output, bytes)
    output = result.output.decode("utf-8", errors="replace")
    artifacts.mkdir(parents=True, exist_ok=True)
    (artifacts / f"{name}.log").write_text(output)
    assert result.exit_code == 0, f"{name} failed:\n{output}"
    return output


@pytest.mark.parametrize("image", sorted(INSTALL_PREREQUISITES))
def test_linux_core_setup(image: str) -> None:
    artifacts = ARTIFACTS / image.split(":")[0]
    with (
        DockerContainer(image, docker_client_kw={"timeout": 1200})
        .with_volume_mapping(str(ROOT), "/source", mode="ro")
        .with_command("sleep infinity")
    ) as container:
        prepare = INSTALL_PREREQUISITES[image] + PREPARE
        execute(container, prepare, "prepare", artifacts, user="root")
        output = execute(container, INSTALL, "install", artifacts)
        actual = progress_snapshot(output)
        (artifacts / "progress.txt").write_text(actual)
        execute(container, VERIFY, "verify", artifacts)
        colors = execute(container, VERIFY_COLOR, "colors", artifacts, tty=True)
        assert "\x1b[38;5;82m" in colors
        assert "\x1b]11;" not in colors
        assert "\x1b[6n" not in colors
        assert actual == SNAPSHOT.read_text()
