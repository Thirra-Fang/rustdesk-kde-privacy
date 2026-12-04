#!/usr/bin/env bash
# Installer for rustdesk-kde-privacy.
set -euo pipefail

shopt -u patsub_replacement 2>/dev/null || true

REPO_DIR="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
BINDIR="${XDG_BIN_HOME:-$HOME/.local/bin}"
APPDIR="${XDG_DATA_HOME:-$HOME/.local/share}/applications"
USE_SYMLINK=0
INSTALL_DESKTOP=1
CHECK_ONLY=0
SHORTCUT_ON="Meta+Shift+P"
SHORTCUT_OFF="Meta+Shift+O"

SCRIPTS=(
  rd-privacy-lib.sh
  rd-privacy-on
  rd-privacy-off
  rd-privacy-status
  rd-privacy-rescue
)

usage() {
  cat <<'EOF'
Usage: ./install.sh [OPTIONS]

Install rustdesk-kde-privacy scripts and KDE desktop entries/shortcuts.

Options:
  --bindir DIR             Target directory for scripts (default: ~/.local/bin)
  --appdir DIR             Target directory for .desktop files
                           (default: ~/.local/share/applications)
  --symlink                Symlink scripts from this repo instead of copying
  --no-desktop             Skip installing .desktop entries and KDE shortcuts
  --shortcut-on KEY        Global shortcut for Privacy On (default: Meta+Shift+P)
  --shortcut-off KEY       Global shortcut for Privacy Off (default: Meta+Shift+O)
  --check-only             Check runtime dependencies and exit without installing
  -h, --help               Show this help message and exit
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --bindir)
      [[ $# -ge 2 ]] || { echo "error: $1 requires a directory" >&2; exit 2; }
      BINDIR="$2"
      shift 2
      ;;
    --appdir)
      [[ $# -ge 2 ]] || { echo "error: $1 requires a directory" >&2; exit 2; }
      APPDIR="$2"
      shift 2
      ;;
    --symlink)
      USE_SYMLINK=1
      shift
      ;;
    --no-desktop)
      INSTALL_DESKTOP=0
      shift
      ;;
    --shortcut-on)
      [[ $# -ge 2 ]] || { echo "error: $1 requires a keybinding" >&2; exit 2; }
      SHORTCUT_ON="$2"
      shift 2
      ;;
    --shortcut-off)
      [[ $# -ge 2 ]] || { echo "error: $1 requires a keybinding" >&2; exit 2; }
      SHORTCUT_OFF="$2"
      shift 2
      ;;
    --check-only)
      CHECK_ONLY=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "error: unknown option: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

check_deps() {
  local missing_req=()
  local missing_opt=()
  local cmd

  for cmd in bash kscreen-doctor krfb-virtualmonitor python3; do
    if ! command -v "$cmd" >/dev/null 2>&1; then
      missing_req+=("$cmd")
    fi
  done

  for cmd in notify-send kwriteconfig6 xdg-user-dir kbuildsycoca6; do
    if ! command -v "$cmd" >/dev/null 2>&1; then
      missing_opt+=("$cmd")
    fi
  done

  echo "==> Checking runtime dependencies..."
  if [[ ${#missing_req[@]} -eq 0 ]]; then
    echo "    Required: bash, kscreen-doctor, krfb-virtualmonitor, python3 [OK]"
  else
    echo "    WARNING: Missing required tools: ${missing_req[*]}" >&2
    echo "    Install hints:" >&2
    echo "      Arch / CachyOS : sudo pacman -S krfb libkscreen python" >&2
    echo "      Fedora         : sudo dnf install krfb kscreen python3" >&2
    echo "      Debian / Ubuntu: sudo apt install krfb kscreen python3" >&2
    echo "      openSUSE       : sudo zypper install krfb kscreen6 python3" >&2
  fi

  if [[ ${#missing_opt[@]} -eq 0 ]]; then
    echo "    Optional: notify-send, kwriteconfig6, xdg-user-dir, kbuildsycoca6 [OK]"
  else
    echo "    Optional (not found, features degrade gracefully): ${missing_opt[*]}"
  fi

  [[ ${#missing_req[@]} -eq 0 ]]
}

render_desktop() {
  local src="$1"
  local dst="$2"
  local content
  content="$(<"$src")"
  content="${content//@BINDIR@/$BINDIR}"
  content="${content//@SHORTCUT_ON@/$SHORTCUT_ON}"
  content="${content//@SHORTCUT_OFF@/$SHORTCUT_OFF}"
  printf '%s\n' "$content" >"$dst"
  chmod 0644 "$dst"
}

dep_ok=0
if check_deps; then
  dep_ok=1
fi

if [[ "$CHECK_ONLY" -eq 1 ]]; then
  [[ "$dep_ok" -eq 1 ]] && exit 0 || exit 1
fi

mkdir -p "$BINDIR"
echo "==> Installing scripts to ${BINDIR}..."
for name in "${SCRIPTS[@]}"; do
  src="${REPO_DIR}/bin/${name}"
  dst="${BINDIR}/${name}"
  if [[ "$USE_SYMLINK" -eq 1 ]]; then
    ln -sfn "$src" "$dst"
    echo "    linked: ${dst} -> ${src}"
  else
    install -m 0755 "$src" "$dst"
    echo "    copied: ${dst}"
  fi
done

if [[ "$INSTALL_DESKTOP" -eq 1 ]]; then
  mkdir -p "$APPDIR"
  echo "==> Installing KDE desktop entries to ${APPDIR}..."
  render_desktop "${REPO_DIR}/desktop/rd-privacy-on.desktop.in" "${APPDIR}/rd-privacy-on.desktop"
  render_desktop "${REPO_DIR}/desktop/rd-privacy-off.desktop.in" "${APPDIR}/rd-privacy-off.desktop"
  echo "    installed: ${APPDIR}/rd-privacy-on.desktop (shortcut: ${SHORTCUT_ON})"
  echo "    installed: ${APPDIR}/rd-privacy-off.desktop (shortcut: ${SHORTCUT_OFF})"

  if command -v kbuildsycoca6 >/dev/null 2>&1; then
    kbuildsycoca6 --noincremental >/dev/null 2>&1 || true
    echo "    refreshed KDE service cache (kbuildsycoca6)"
  fi
fi

case ":${PATH}:" in
  *":${BINDIR}:"*) ;;
  *)
    echo
    echo "NOTE: ${BINDIR} is not currently in your PATH."
    echo "      Add this to your shell profile (~/.bashrc or ~/.zshrc):"
    echo "        export PATH=\"${BINDIR}:\$PATH\""
    ;;
esac

echo
echo "Done! Quick commands:"
echo "  ${BINDIR}/rd-privacy-status"
echo "  ${BINDIR}/rd-privacy-on"
echo "  ${BINDIR}/rd-privacy-off"
echo "  ${BINDIR}/rd-privacy-rescue"
echo
echo "Optional config: cp \"${REPO_DIR}/config.example\" \"\${XDG_CONFIG_HOME:-\$HOME/.config}/rd-privacy/config\""
