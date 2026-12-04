#!/usr/bin/env bash
# Uninstaller for rustdesk-kde-privacy.
set -euo pipefail

BINDIR="${XDG_BIN_HOME:-$HOME/.local/bin}"
APPDIR="${XDG_DATA_HOME:-$HOME/.local/share}/applications"
STATE_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/rd-privacy"
PURGE_CONFIG=0
NO_TEARDOWN=0

SCRIPTS=(
  rd-privacy-lib.sh
  rd-privacy-on
  rd-privacy-off
  rd-privacy-status
  rd-privacy-rescue
)

DESKTOP_FILES=(
  rd-privacy-on.desktop
  rd-privacy-off.desktop
)

usage() {
  cat <<'EOF'
Usage: ./uninstall.sh [OPTIONS]

Uninstall rustdesk-kde-privacy scripts and KDE desktop entries.

Options:
  --bindir DIR             Directory where scripts were installed (default: ~/.local/bin)
  --appdir DIR             Directory where .desktop files were installed
                           (default: ~/.local/share/applications)
  --purge-config           Also remove ~/.config/rd-privacy (config and runtime state)
  --no-teardown            Do not automatically tear down an active virtual monitor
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
    --purge-config)
      PURGE_CONFIG=1
      shift
      ;;
    --no-teardown)
      NO_TEARDOWN=1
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

# Safety check: restore physical display before removing scripts if virtual monitor is active.
if [[ "$NO_TEARDOWN" -eq 0 && -f "${BINDIR}/rd-privacy-lib.sh" ]]; then
  # shellcheck source=/dev/null
  source "${BINDIR}/rd-privacy-lib.sh"
  rd_privacy_init_vars
  if rd_privacy_virtual_running || rd_privacy_virtual_output_present; then
    echo "==> Active privacy virtual monitor detected; restoring physical display first..."
    phys="$(rd_privacy_detect_physical 1)"
    rd_privacy_teardown "$phys"
  fi
fi

echo "==> Removing scripts from ${BINDIR}..."
for name in "${SCRIPTS[@]}"; do
  target="${BINDIR}/${name}"
  if [[ -e "$target" || -L "$target" ]]; then
    rm -f "$target"
    echo "    removed: ${target}"
  fi
done

echo "==> Removing desktop entries from ${APPDIR}..."
for name in "${DESKTOP_FILES[@]}"; do
  target="${APPDIR}/${name}"
  if [[ -e "$target" || -L "$target" ]]; then
    rm -f "$target"
    echo "    removed: ${target}"
  fi
done

if command -v kbuildsycoca6 >/dev/null 2>&1; then
  kbuildsycoca6 --noincremental >/dev/null 2>&1 || true
fi

if [[ "$PURGE_CONFIG" -eq 1 ]]; then
  if [[ -d "$STATE_DIR" ]]; then
    rm -rf "$STATE_DIR"
    echo "==> Purged config/state directory: ${STATE_DIR}"
  fi
else
  if [[ -d "$STATE_DIR" ]]; then
    echo "NOTE: Kept config/state directory: ${STATE_DIR} (pass --purge-config to remove it)."
  fi
fi

echo "Done."
