#!/usr/bin/env bash
# Shared helper library for rustdesk-kde-privacy (rd-privacy-*).

RD_PRIVACY_VERSION="1.0.0"

# Load optional KEY=VALUE config file without executing arbitrary code.
# Caller-supplied environment variables always take precedence.
rd_privacy_load_config() {
  local cfg_file="${RD_PRIVACY_CONFIG:-${XDG_CONFIG_HOME:-$HOME/.config}/rd-privacy/config}"
  [[ -f "$cfg_file" ]] || return 0

  local line key val
  while IFS= read -r line || [[ -n "$line" ]]; do
    # Trim leading/trailing whitespace
    line="${line#"${line%%[![:space:]]*}"}"
    line="${line%"${line##*[![:space:]]}"}"
    [[ -z "$line" || "$line" == \#* ]] && continue
    [[ "$line" == *=* ]] || continue

    key="${line%%=*}"
    val="${line#*=}"
    key="${key%"${key##*[![:space:]]}"}"
    val="${val#"${val%%[![:space:]]*}"}"

    # Allowlist only RD_PRIVACY_* identifiers
    [[ "$key" =~ ^RD_PRIVACY_[A-Z0-9_]+$ ]] || continue

    # Strip matching surrounding quotes; otherwise strip trailing inline comment
    if [[ "$val" =~ ^\"(.*)\"$ ]]; then
      val="${BASH_REMATCH[1]}"
    elif [[ "$val" =~ ^\'(.*)\'$ ]]; then
      val="${BASH_REMATCH[1]}"
    else
      val="${val%%[[:space:]]#*}"
      val="${val%"${val##*[![:space:]]}"}"
    fi

    # Only apply if not already set in environment
    if [[ -z "${!key+x}" ]]; then
      printf -v "$key" '%s' "$val"
    fi
  done <"$cfg_file"
}

rd_privacy_init_vars() {
  rd_privacy_load_config

  STATE_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/rd-privacy"
  LOG_FILE="${STATE_DIR}/virtualmonitor.log"
  PID_FILE="${STATE_DIR}/virtualmonitor.pid"
  ACTIVE_FILE="${STATE_DIR}/active"

  VIRT_NAME="${RD_PRIVACY_VIRT_NAME:-rdprivacy}"
  VIRT_OUTPUT="${RD_PRIVACY_VIRT_OUTPUT:-Virtual-${VIRT_NAME}}"
  VNC_PORT="${RD_PRIVACY_PORT:-5910}"
}

rd_privacy_is_zh() {
  local lang="${RD_PRIVACY_LANG:-auto}"
  case "${lang,,}" in
    zh|zh_*|zh-*) return 0 ;;
    en|en_*|en-*) return 1 ;;
  esac
  local sys_lang="${LC_ALL:-${LC_MESSAGES:-${LANG:-}}}"
  [[ "${sys_lang,,}" == zh* ]]
}

rd_privacy_notify() {
  [[ "${RD_PRIVACY_NOTIFY:-1}" == "1" ]] || return 0
  command -v notify-send >/dev/null 2>&1 || return 0
  local app="RustDesk Privacy"
  if rd_privacy_is_zh; then
    app="RustDesk 防窥"
  fi
  notify-send -a "$app" "$1" "${2:-}" 2>/dev/null || true
}

rd_privacy_die() {
  local title="Privacy mode failed"
  if rd_privacy_is_zh; then
    title="防窥操作失败"
  fi
  rd_privacy_notify "$title" "$1"
  echo "error: $1" >&2
  exit 1
}

rd_privacy_mode_file() {
  echo "${STATE_DIR:-${XDG_CONFIG_HOME:-$HOME/.config}/rd-privacy}/mode"
}

rd_privacy_get_mode() {
  local f
  f="$(rd_privacy_mode_file)"
  if [[ -f "$f" ]]; then
    tr -d '[:space:]' <"$f"
  else
    echo "off"
  fi
}

rd_privacy_set_mode() {
  local f
  f="$(rd_privacy_mode_file)"
  mkdir -p "$(dirname "$f")"
  printf '%s\n' "$1" >"$f"
}

# Detect the physical display output name.
# Usage: rd_privacy_detect_physical [prefer_saved: 0|1]
rd_privacy_detect_physical() {
  local prefer_saved="${1:-0}"
  local state_dir="${STATE_DIR:-${XDG_CONFIG_HOME:-$HOME/.config}/rd-privacy}"
  local virt_out="${VIRT_OUTPUT:-Virtual-rdprivacy}"

  if [[ -n "${RD_PRIVACY_PHYSICAL:-}" ]]; then
    printf '%s\n' "$RD_PRIVACY_PHYSICAL"
    return 0
  fi

  local saved=""
  if [[ -f "${state_dir}/physical" ]]; then
    saved="$(tr -d '[:space:]' <"${state_dir}/physical")"
  fi
  if [[ "$prefer_saved" == "1" && -n "$saved" ]]; then
    printf '%s\n' "$saved"
    return 0
  fi

  local json=""
  if command -v kscreen-doctor >/dev/null 2>&1; then
    json="$(kscreen-doctor -j 2>/dev/null || true)"
  fi

  local detected=""
  if [[ -n "$json" ]] && command -v python3 >/dev/null 2>&1; then
    detected="$(VIRT_OUT="$virt_out" python3 -c '
import json, os, sys

virt_out = os.environ.get("VIRT_OUT", "Virtual-rdprivacy")
raw = sys.stdin.read().strip()
if not raw:
    raise SystemExit(0)
try:
    data = json.loads(raw)
except Exception:
    raise SystemExit(0)

outputs = data.get("outputs") or []
candidates = []
for idx, o in enumerate(outputs):
    name = (o.get("name") or "").strip()
    if not name or name == virt_out or name.startswith("Virtual-"):
        continue
    connected = bool(o.get("connected", True))
    enabled = bool(o.get("enabled", False))
    prio = o.get("priority")
    prio_rank = prio if isinstance(prio, int) and prio > 0 else 9999
    is_internal = name.startswith(("eDP", "LVDS", "DSI"))
    # Prefer connected -> enabled -> lower positive priority -> internal panel -> original order
    candidates.append((
        0 if connected else 1,
        0 if enabled else 1,
        prio_rank,
        0 if is_internal else 1,
        idx,
        name,
    ))

if candidates:
    candidates.sort()
    print(candidates[0][-1])
' <<<"$json" 2>/dev/null || true)"
  fi

  if [[ -n "$detected" ]]; then
    printf '%s\n' "$detected"
  elif [[ -n "$saved" ]]; then
    printf '%s\n' "$saved"
  else
    printf '%s\n' "eDP-1"
  fi
}

# Print "modeWxH scale logicalWxH" for the given output (fallback: 1920x1080 1 1920x1080).
rd_privacy_detect_geometry() {
  local physical="${1:-eDP-1}"
  local virt_out="${VIRT_OUTPUT:-Virtual-rdprivacy}"
  local fallback="1920x1080 1 1920x1080"
  local json=""

  if command -v kscreen-doctor >/dev/null 2>&1; then
    json="$(kscreen-doctor -j 2>/dev/null || true)"
  fi

  if [[ -z "$json" ]] || ! command -v python3 >/dev/null 2>&1; then
    printf '%s\n' "$fallback"
    return 0
  fi

  PHYSICAL="$physical" VIRT_OUT="$virt_out" python3 -c '
import json, os, sys

physical = os.environ.get("PHYSICAL", "eDP-1")
virt_out = os.environ.get("VIRT_OUT", "Virtual-rdprivacy")
fallback = "1920x1080 1 1920x1080"
raw = sys.stdin.read().strip()
if not raw:
    print(fallback)
    raise SystemExit(0)
try:
    data = json.loads(raw)
except Exception:
    print(fallback)
    raise SystemExit(0)

outputs = data.get("outputs") or []
non_virt = [
    o for o in outputs
    if (o.get("name") or "") != virt_out and not (o.get("name") or "").startswith("Virtual-")
]
target = next((o for o in outputs if o.get("name") == physical), None)
if target is None:
    target = next((o for o in non_virt if o.get("enabled")), None)
if target is None and non_virt:
    target = non_virt[0]
if target is None and outputs:
    target = outputs[0]
if target is None:
    print(fallback)
    raise SystemExit(0)

scale = float(target.get("scale") or 1.0)
if scale <= 0:
    scale = 1.0

size = target.get("size") or {}
pw = int(size.get("width") or 0)
ph = int(size.get("height") or 0)

if pw <= 0 or ph <= 0:
    cur_id = str(target.get("currentModeId") or "")
    modes = target.get("modes") or []
    mode_obj = next((m for m in modes if str(m.get("id") or "") == cur_id), None)
    if mode_obj is None and modes:
        mode_obj = modes[0]
    if mode_obj:
        msize = mode_obj.get("size") or {}
        pw = int(msize.get("width") or 0)
        ph = int(msize.get("height") or 0)

if pw <= 0 or ph <= 0:
    pw, ph = 1920, 1080

lw = max(1, round(pw / scale))
lh = max(1, round(ph / scale))
scale_s = ("%g" % scale)
print(f"{pw}x{ph} {scale_s} {lw}x{lh}")
' <<<"$json"
}

# Return an explicit or ephemeral random password for krfb-virtualmonitor.
rd_privacy_generate_password() {
  if [[ -n "${RD_PRIVACY_VNC_PASSWORD:-}" ]]; then
    printf '%s' "$RD_PRIVACY_VNC_PASSWORD"
    return 0
  fi

  local pw=""
  if command -v python3 >/dev/null 2>&1; then
    pw="$(python3 -c 'import secrets; print(secrets.token_urlsafe(18))' 2>/dev/null || true)"
  fi
  if [[ -z "$pw" ]] && command -v openssl >/dev/null 2>&1; then
    pw="$(openssl rand -base64 18 2>/dev/null | tr -d '\n' || true)"
  fi
  if [[ -z "$pw" ]]; then
    pw="$(LC_ALL=C tr -dc 'A-Za-z0-9' </dev/urandom 2>/dev/null | head -c 24 || true)"
  fi
  if [[ -z "$pw" ]]; then
    pw="rdp-$(date +%s)-$$"
  fi
  printf '%s' "$pw"
}

rd_privacy_desktop_dir() {
  local dir=""
  if command -v xdg-user-dir >/dev/null 2>&1; then
    dir="$(xdg-user-dir DESKTOP 2>/dev/null || true)"
  fi
  if [[ -n "$dir" && "$dir" != "$HOME" && -d "$dir" ]]; then
    printf '%s\n' "$dir"
    return 0
  fi
  if [[ -d "${HOME}/Desktop" ]]; then
    printf '%s\n' "${HOME}/Desktop"
    return 0
  fi
  return 1
}

rd_privacy_virtual_running() {
  local pid_file="${PID_FILE:-${STATE_DIR}/virtualmonitor.pid}"
  local virt_name="${VIRT_NAME:-rdprivacy}"
  if [[ -f "$pid_file" ]]; then
    local pid
    pid="$(tr -d '[:space:]' <"$pid_file")"
    if [[ -n "$pid" ]] && kill -0 "$pid" 2>/dev/null; then
      return 0
    fi
  fi
  if pgrep -af "krfb-virtualmonitor --name ${virt_name}" >/dev/null 2>&1; then
    return 0
  fi
  return 1
}

rd_privacy_virtual_output_present() {
  local virt_out="${VIRT_OUTPUT:-Virtual-rdprivacy}"
  kscreen-doctor -o 2>/dev/null | sed 's/\x1b\[[0-9;]*m//g' | grep -qE "Output:.* ${virt_out}( |$)"
}

# Rebind Desktop icons to Plasma screen index (default 0 = primary).
# Privacy ON makes Virtual-* primary (screen 0); icons must be mapped there
# or the remote desktop shows an empty Folder View.
#
# Usage: rd_privacy_restore_desktop_icons [target_screen=0] [default_restart=1]
rd_privacy_restore_desktop_icons() {
  local target_screen="${1:-0}"
  local default_restart="${2:-1}"
  local restart_plasma="${RD_PRIVACY_RESTART_PLASMA:-$default_restart}"
  local plasma_wait="${RD_PRIVACY_PLASMA_WAIT:-1}"
  local cfg="${XDG_CONFIG_HOME:-$HOME/.config}/plasma-org.kde.plasma.desktop-appletsrc"
  [[ -f "$cfg" ]] || return 0

  local desktop_dir=""
  desktop_dir="$(rd_privacy_desktop_dir 2>/dev/null || true)"
  [[ -n "$desktop_dir" ]] || return 0

  _rd_privacy_write_icon_mapping() {
    local screen="$1"
    local map="" base name f
    for f in "${desktop_dir}"/*; do
      [[ -e "$f" ]] || continue
      base="$(basename "$f")"
      # Plasma stores screenMapping as a comma-separated list; skip names with commas
      [[ "$base" == *,* ]] && continue
      name="desktop:/${base}"
      if [[ -n "$map" ]]; then
        map+=",${name},${screen}"
      else
        map="${name},${screen}"
      fi
    done
    kwriteconfig6 --file "$cfg" --group ScreenMapping --key itemsOnDisabledScreens ""
    if [[ -n "$map" ]]; then
      kwriteconfig6 --file "$cfg" --group ScreenMapping --key screenMapping "$map"
    fi
  }

  if command -v kwriteconfig6 >/dev/null 2>&1; then
    _rd_privacy_write_icon_mapping "$target_screen"
  fi

  if [[ "$restart_plasma" == "1" ]]; then
    if systemctl --user restart plasma-plasmashell.service 2>/dev/null; then
      [[ "$plasma_wait" != "0" ]] && sleep "$plasma_wait"
      # Plasmashell may rewrite ScreenMapping on start — pin icons again.
      command -v kwriteconfig6 >/dev/null 2>&1 && _rd_privacy_write_icon_mapping "$target_screen"
      return 0
    fi
    if command -v kquitapp6 >/dev/null 2>&1; then
      kquitapp6 plasmashell 2>/dev/null || true
      [[ "$plasma_wait" != "0" ]] && sleep "$plasma_wait"
      if command -v kstart >/dev/null 2>&1; then
        kstart plasmashell 2>/dev/null || true
      elif command -v plasmashell >/dev/null 2>&1; then
        (plasmashell --replace &>/dev/null &) || true
      fi
      [[ "$plasma_wait" != "0" ]] && sleep "$plasma_wait"
      command -v kwriteconfig6 >/dev/null 2>&1 && _rd_privacy_write_icon_mapping "$target_screen"
    fi
  fi
}

# Full teardown: physical panel only, no virtual output. May break an active RustDesk stream.
rd_privacy_teardown() {
  local physical="${1:-eDP-1}"
  local state_dir="${STATE_DIR:-${XDG_CONFIG_HOME:-$HOME/.config}/rd-privacy}"
  local pid_file="${PID_FILE:-${state_dir}/virtualmonitor.pid}"
  local virt_name="${VIRT_NAME:-rdprivacy}"
  local teardown_delay="${RD_PRIVACY_TEARDOWN_DELAY:-0.3}"

  kscreen-doctor "output.${physical}.mirror.none" 2>/dev/null || true
  kscreen-doctor "output.${physical}.enable" "output.${physical}.priority.1" 2>/dev/null || \
    kscreen-doctor "output.${physical}.enable" 2>/dev/null || true

  if [[ -f "$pid_file" ]]; then
    local pid
    pid="$(tr -d '[:space:]' <"$pid_file")"
    if [[ -n "$pid" ]] && kill -0 "$pid" 2>/dev/null; then
      kill "$pid" 2>/dev/null || true
      for _ in $(seq 1 20); do
        kill -0 "$pid" 2>/dev/null || break
        sleep 0.1
      done
      kill -9 "$pid" 2>/dev/null || true
    fi
    rm -f "$pid_file"
  fi
  pkill -f "krfb-virtualmonitor --name ${virt_name}" 2>/dev/null || true

  rm -f "${state_dir}/active" "${state_dir}/virtual"
  rd_privacy_set_mode "off"
  [[ "$teardown_delay" != "0" ]] && sleep "$teardown_delay"
  rd_privacy_restore_desktop_icons 0 1
}
