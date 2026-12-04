#!/usr/bin/env bash
# Self-contained mock test suite for rustdesk-kde-privacy.
# Does NOT interact with real displays, real Plasma, or real krfb-virtualmonitor.
set -euo pipefail

REPO_DIR="$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)"
TMP_ROOT="$(mktemp -d)"
TEST_VIRT_NAME="rdtest$$"
TEST_VIRT_OUT="Virtual-${TEST_VIRT_NAME}"

PASS_COUNT=0
FAIL_COUNT=0

cleanup() {
  pkill -f "krfb-virtualmonitor --name ${TEST_VIRT_NAME}" 2>/dev/null || true
  pkill -f "krfb-virtualmonitor --name cfgvirt$$" 2>/dev/null || true
  rm -rf "$TMP_ROOT"
}
trap cleanup EXIT

pass() {
  PASS_COUNT=$((PASS_COUNT + 1))
  printf '[PASS] %s\n' "$1"
}

fail() {
  FAIL_COUNT=$((FAIL_COUNT + 1))
  printf '[FAIL] %s\n' "$1" >&2
}

assert_eq() {
  local expected="$1" actual="$2" msg="$3"
  if [[ "$expected" == "$actual" ]]; then
    pass "$msg"
  else
    fail "$msg (expected='${expected}', actual='${actual}')"
  fi
}

assert_contains() {
  local haystack="$1" needle="$2" msg="$3"
  if [[ "$haystack" == *"$needle"* ]]; then
    pass "$msg"
  else
    fail "$msg (missing '${needle}' in output)"
  fi
}

assert_not_contains() {
  local haystack="$1" needle="$2" msg="$3"
  if [[ "$haystack" != *"$needle"* ]]; then
    pass "$msg"
  else
    fail "$msg (unexpectedly found '${needle}')"
  fi
}

# ---------------------------------------------------------------------------
# 1. Syntax check on all scripts
# ---------------------------------------------------------------------------
echo "=== 1. Bash syntax checks ==="
for f in \
  "${REPO_DIR}/bin/rd-privacy-lib.sh" \
  "${REPO_DIR}/bin/rd-privacy-on" \
  "${REPO_DIR}/bin/rd-privacy-off" \
  "${REPO_DIR}/bin/rd-privacy-status" \
  "${REPO_DIR}/bin/rd-privacy-rescue" \
  "${REPO_DIR}/install.sh" \
  "${REPO_DIR}/uninstall.sh" \
  "${REPO_DIR}/tests/test_rd_privacy.sh"; do
  if bash -n "$f"; then
    pass "bash -n $(basename "$f")"
  else
    fail "bash -n $(basename "$f")"
  fi
done

# ---------------------------------------------------------------------------
# Prepare isolated mock environment
# ---------------------------------------------------------------------------
MOCK_BIN="${TMP_ROOT}/mock-bin"
MOCK_STATE="${TMP_ROOT}/mock-state"
MOCK_HOME="${TMP_ROOT}/home"
mkdir -p "$MOCK_BIN" "$MOCK_STATE" "$MOCK_HOME/.config" "$MOCK_HOME/MyDesktop"
touch "$MOCK_HOME/.config/plasma-org.kde.plasma.desktop-appletsrc"
touch "$MOCK_HOME/MyDesktop/app1.desktop"
touch "$MOCK_HOME/MyDesktop/notes.txt"
touch "$MOCK_HOME/MyDesktop/bad,comma.txt"

init_mock_displays() {
  cat >"${MOCK_STATE}/displays.json" <<'EOF'
{
  "outputs": [
    {
      "id": 1,
      "name": "DP-2",
      "connected": true,
      "enabled": true,
      "priority": 1,
      "replicationSource": 0,
      "scale": 1.25,
      "currentModeId": "1",
      "size": { "width": 2560, "height": 1440 },
      "modes": [
        { "id": "1", "name": "2560x1440@60", "size": { "width": 2560, "height": 1440 } }
      ]
    }
  ]
}
EOF
  : >"${MOCK_STATE}/kwriteconfig6.log"
  : >"${MOCK_STATE}/systemctl.log"
  : >"${MOCK_STATE}/notify.log"
  : >"${MOCK_STATE}/krfb.args"
}

cat >"${MOCK_BIN}/kscreen-doctor" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
STATE_JSON="${MOCK_STATE}/displays.json"

if [[ "${1:-}" == "-j" ]]; then
  cat "$STATE_JSON"
  exit 0
fi

if [[ "${1:-}" == "-o" ]]; then
  python3 - "$STATE_JSON" <<'PY'
import json, sys
with open(sys.argv[1], "r", encoding="utf-8") as f:
    data = json.load(f)
for o in data.get("outputs", []):
    print(f"Output: {o['id']} {o['name']} mock-uuid-{o['id']}")
    print(f"\t{'enabled' if o.get('enabled') else 'disabled'}")
    print(f"\t{'connected' if o.get('connected', True) else 'disconnected'}")
    print(f"\tpriority {o.get('priority', 0)}")
    print(f"\treplication source:{o.get('replicationSource', 0)}")
    sz = o.get("size", {"width": 1920, "height": 1080})
    sc = float(o.get("scale", 1.0))
    lw = max(1, round(sz["width"] / sc))
    lh = max(1, round(sz["height"] / sc))
    print(f"\tGeometry: 0,0 {lw}x{lh}")
    print(f"\tScale: {sc:g}")
PY
  exit 0
fi

# Mutate display state according to output.<NAME>.<ACTION> args
python3 - "$STATE_JSON" "$@" <<'PY'
import json, sys
path = sys.argv[1]
args = sys.argv[2:]
with open(path, "r", encoding="utf-8") as f:
    data = json.load(f)
outputs = data.get("outputs", [])
by_name = {o["name"]: o for o in outputs}

for arg in args:
    if not arg.startswith("output."):
        continue
    rest = arg[len("output."):]
    # Format: <name>.<action>[.<value>]
    parts = rest.split(".")
    if len(parts) < 2:
        continue
    name = parts[0]
    action = parts[1]
    val = ".".join(parts[2:]) if len(parts) > 2 else ""
    o = by_name.get(name)
    if o is None:
        continue
    if action == "enable":
        o["enabled"] = True
    elif action == "disable":
        o["enabled"] = False
    elif action == "priority":
        o["priority"] = int(val) if val.isdigit() else 1
    elif action == "mirror":
        if val == "none":
            o["replicationSource"] = 0
        else:
            src = by_name.get(val)
            o["replicationSource"] = src["id"] if src else val

with open(path, "w", encoding="utf-8") as f:
    json.dump(data, f, indent=2)
PY
EOF

cat >"${MOCK_BIN}/krfb-virtualmonitor" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
STATE_JSON="${MOCK_STATE}/displays.json"
printf '%s\n' "$*" >>"${MOCK_STATE}/krfb.args"

name="rdprivacy"
res="1920x1080"
scale="1"
while [[ $# -gt 0 ]]; do
  case "$1" in
    --name) name="$2"; shift 2 ;;
    --resolution) res="$2"; shift 2 ;;
    --scale) scale="$2"; shift 2 ;;
    --password) shift 2 ;;
    --port) shift 2 ;;
    *) shift ;;
  esac
done

virt_out="Virtual-${name}"
w="${res%x*}"
h="${res#*x}"

python3 - "$STATE_JSON" "$virt_out" "$w" "$h" "$scale" <<'PY'
import json, sys
path, vname, w, h, sc = sys.argv[1], sys.argv[2], int(sys.argv[3]), int(sys.argv[4]), float(sys.argv[5])
with open(path, "r", encoding="utf-8") as f:
    data = json.load(f)
outputs = [o for o in data.get("outputs", []) if o["name"] != vname]
outputs.append({
    "id": 99,
    "name": vname,
    "connected": True,
    "enabled": True,
    "priority": 2,
    "replicationSource": 0,
    "scale": sc,
    "size": {"width": w, "height": h},
    "modes": [{"id": "1", "name": f"{w}x{h}@60", "size": {"width": w, "height": h}}],
})
data["outputs"] = outputs
with open(path, "w", encoding="utf-8") as f:
    json.dump(data, f, indent=2)
PY

on_term() {
  python3 - "$STATE_JSON" "$virt_out" <<'PY'
import json, sys
path, vname = sys.argv[1], sys.argv[2]
try:
    with open(path, "r", encoding="utf-8") as f:
        data = json.load(f)
    data["outputs"] = [o for o in data.get("outputs", []) if o["name"] != vname]
    with open(path, "w", encoding="utf-8") as f:
        json.dump(data, f, indent=2)
except Exception:
    pass
PY
  exit 0
}
trap on_term TERM INT

while true; do
  sleep 0.2
done
EOF

cat >"${MOCK_BIN}/kwriteconfig6" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"${MOCK_STATE}/kwriteconfig6.log"
EOF

cat >"${MOCK_BIN}/systemctl" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"${MOCK_STATE}/systemctl.log"
exit 0
EOF

cat >"${MOCK_BIN}/notify-send" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"${MOCK_STATE}/notify.log"
EOF

cat >"${MOCK_BIN}/xdg-user-dir" <<'EOF'
#!/usr/bin/env bash
if [[ "${1:-}" == "DESKTOP" ]]; then
  echo "${HOME}/MyDesktop"
fi
EOF

cat >"${MOCK_BIN}/kbuildsycoca6" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF

chmod +x "${MOCK_BIN}"/*

export HOME="$MOCK_HOME"
export XDG_CONFIG_HOME="${MOCK_HOME}/.config"
export XDG_DATA_HOME="${MOCK_HOME}/.local/share"
export MOCK_STATE
export PATH="${MOCK_BIN}:${PATH}"
export RD_PRIVACY_VIRT_NAME="$TEST_VIRT_NAME"
export RD_PRIVACY_PRE_DELAY="0"
export RD_PRIVACY_POLL_INTERVAL="0.05"
export RD_PRIVACY_SETTLE_DELAY="0"
export RD_PRIVACY_PLASMA_WAIT="0"
export RD_PRIVACY_TEARDOWN_DELAY="0"
export RD_PRIVACY_LANG="en"

init_mock_displays

# ---------------------------------------------------------------------------
# 2. Initial status -> OFF (exit 1) + auto-detect DP-2
# ---------------------------------------------------------------------------
echo "=== 2. Initial OFF status & non-eDP-1 auto-detection ==="
set +e
out="$("${REPO_DIR}/bin/rd-privacy-status")"
rc=$?
set -e
assert_eq "1" "$rc" "initial status exit code is 1 (OFF)"
assert_contains "$out" "privacy: OFF" "initial status reports OFF"
assert_contains "$out" "physical: DP-2 (enabled" "auto-detected physical output DP-2"

# ---------------------------------------------------------------------------
# 3. Privacy ON -> creates virtual monitor, random password, disables DP-2, remaps icons
# ---------------------------------------------------------------------------
echo "=== 3. Privacy ON (first creation) ==="
on_out="$("${REPO_DIR}/bin/rd-privacy-on")"
assert_contains "$on_out" "created ${TEST_VIRT_OUT} mode=2560x1440 scale=1.25; DP-2 disabled" "rd-privacy-on matched DP-2 resolution & scale"

krfb_line="$(tail -n 1 "${MOCK_STATE}/krfb.args")"
assert_contains "$krfb_line" "--resolution 2560x1440" "krfb-virtualmonitor received 2560x1440"
assert_contains "$krfb_line" "--scale 1.25" "krfb-virtualmonitor received scale 1.25"
assert_not_contains "$krfb_line" "--password rdprivacy" "krfb-virtualmonitor did NOT use hardcoded password 'rdprivacy'"

pw_val="$(awk '{for(i=1;i<=NF;i++) if($i=="--password") print $(i+1)}' <<<"$krfb_line")"
if [[ ${#pw_val} -ge 16 ]]; then
  pass "ephemeral VNC password length >= 16 (${#pw_val} chars)"
else
  fail "ephemeral VNC password too short (${#pw_val} chars)"
fi

kw_log="$(cat "${MOCK_STATE}/kwriteconfig6.log")"
assert_contains "$kw_log" "desktop:/app1.desktop,0" "icon mapping includes .desktop file from XDG desktop dir"
assert_contains "$kw_log" "desktop:/notes.txt,0" "icon mapping includes regular desktop file"
assert_not_contains "$kw_log" "bad,comma.txt" "icon mapping safely skips filename with comma"

set +e
out="$("${REPO_DIR}/bin/rd-privacy-status")"
rc=$?
set -e
assert_eq "0" "$rc" "status after ON returns exit code 0"
assert_contains "$out" "privacy: ON" "status reports ON"
assert_contains "$out" "physical: DP-2 (disabled" "DP-2 is disabled while ON"
assert_contains "$out" "virtual:  ${TEST_VIRT_OUT} (present=1" "virtual output is present"

# ---------------------------------------------------------------------------
# 4. Idempotent ON reuse (no duplicate krfb-virtualmonitor spawn)
# ---------------------------------------------------------------------------
echo "=== 4. Idempotent ON reuse ==="
pid_before="$(tr -d '[:space:]' <"${XDG_CONFIG_HOME}/rd-privacy/virtualmonitor.pid")"
reuse_out="$("${REPO_DIR}/bin/rd-privacy-on")"
assert_contains "$reuse_out" "reused ${TEST_VIRT_OUT}" "second rd-privacy-on reuses existing virtual output"
pid_after="$(tr -d '[:space:]' <"${XDG_CONFIG_HOME}/rd-privacy/virtualmonitor.pid")"
assert_eq "$pid_before" "$pid_after" "virtualmonitor PID unchanged on reuse"
spawn_count="$(wc -l <"${MOCK_STATE}/krfb.args")"
assert_eq "1" "$spawn_count" "krfb-virtualmonitor was only spawned once"

# ---------------------------------------------------------------------------
# 5. Soft OFF (first rd-privacy-off from ON -> SOFT)
# ---------------------------------------------------------------------------
echo "=== 5. Soft OFF (ON -> SOFT) ==="
sys_lines_before="$(wc -l <"${MOCK_STATE}/systemctl.log")"
soft_out="$("${REPO_DIR}/bin/rd-privacy-off")"
assert_contains "$soft_out" "privacy soft-off: DP-2 mirrors ${TEST_VIRT_OUT}" "first rd-privacy-off enters soft-off mirroring"
sys_lines_after="$(wc -l <"${MOCK_STATE}/systemctl.log")"
assert_eq "$sys_lines_before" "$sys_lines_after" "soft-off does not restart plasmashell by default"

set +e
out="$("${REPO_DIR}/bin/rd-privacy-status")"
rc=$?
set -e
assert_eq "3" "$rc" "status after soft-off returns exit code 3 (SOFT)"
assert_contains "$out" "privacy: SOFT" "status reports SOFT"
assert_contains "$out" "physical: DP-2 (enabled" "DP-2 re-enabled in SOFT mode"
assert_contains "$out" "replication 99" "DP-2 mirrors virtual output id 99"

# ---------------------------------------------------------------------------
# 6. SOFT -> ON reuses virtual output without respawn
# ---------------------------------------------------------------------------
echo "=== 6. SOFT -> ON reuse ==="
back_on_out="$("${REPO_DIR}/bin/rd-privacy-on")"
assert_contains "$back_on_out" "reused ${TEST_VIRT_OUT}" "SOFT -> ON reuses virtual monitor"
spawn_count="$(wc -l <"${MOCK_STATE}/krfb.args")"
assert_eq "1" "$spawn_count" "still only 1 krfb-virtualmonitor spawn"

# ---------------------------------------------------------------------------
# 7. ON -> SOFT -> OFF (second rd-privacy-off destroys virtual output)
# ---------------------------------------------------------------------------
echo "=== 7. Second rd-privacy-off (SOFT -> OFF full teardown) ==="
"${REPO_DIR}/bin/rd-privacy-off" >/dev/null
full_out="$("${REPO_DIR}/bin/rd-privacy-off")"
assert_contains "$full_out" "full teardown (DP-2 only)" "second rd-privacy-off performs full teardown"

set +e
out="$("${REPO_DIR}/bin/rd-privacy-status")"
rc=$?
set -e
assert_eq "1" "$rc" "status after full teardown returns exit code 1 (OFF)"
assert_contains "$out" "privacy: OFF" "status reports OFF"
assert_contains "$out" "virtual:  ${TEST_VIRT_OUT} (present=0)" "virtual output removed"
assert_contains "$out" "process:  alive=0" "virtualmonitor process terminated"

# ---------------------------------------------------------------------------
# 8. ON -> rd-privacy-off --full (immediate teardown)
# ---------------------------------------------------------------------------
echo "=== 8. Immediate teardown via --full ==="
"${REPO_DIR}/bin/rd-privacy-on" >/dev/null
full_flag_out="$("${REPO_DIR}/bin/rd-privacy-off" --full)"
assert_contains "$full_flag_out" "full teardown (DP-2 only)" "--full skips soft-off and tears down immediately"
set +e
"${REPO_DIR}/bin/rd-privacy-status" >/dev/null
rc=$?
set -e
assert_eq "1" "$rc" "status after --full is OFF (exit 1)"

# ---------------------------------------------------------------------------
# 9. rd-privacy-rescue from ON and from PARTIAL (stale PID)
# ---------------------------------------------------------------------------
echo "=== 9. Rescue from ON and PARTIAL ==="
"${REPO_DIR}/bin/rd-privacy-on" >/dev/null
"${REPO_DIR}/bin/rd-privacy-rescue" >/dev/null
set +e
"${REPO_DIR}/bin/rd-privacy-status" >/dev/null
rc=$?
set -e
assert_eq "1" "$rc" "rescue from ON restores OFF (exit 1)"

# Simulate stale state after crash/reboot (PARTIAL)
printf 'soft\n' >"${XDG_CONFIG_HOME}/rd-privacy/mode"
printf '999999\n' >"${XDG_CONFIG_HOME}/rd-privacy/virtualmonitor.pid"
set +e
out="$("${REPO_DIR}/bin/rd-privacy-status")"
rc=$?
set -e
assert_eq "2" "$rc" "stale state detected as PARTIAL (exit 2)"
assert_contains "$out" "privacy: PARTIAL" "status reports PARTIAL"

"${REPO_DIR}/bin/rd-privacy-rescue" >/dev/null
set +e
"${REPO_DIR}/bin/rd-privacy-status" >/dev/null
rc=$?
set -e
assert_eq "1" "$rc" "rescue from PARTIAL restores OFF (exit 1)"

# ---------------------------------------------------------------------------
# 10. Config file loading + env/CLI override precedence
# ---------------------------------------------------------------------------
echo "=== 10. Config file & override precedence ==="
cat >"${XDG_CONFIG_HOME}/rd-privacy/config" <<EOF
# Comment line
RD_PRIVACY_PORT=5999
RD_PRIVACY_RESOLUTION="1920x1080"
RD_PRIVACY_SCALE='1.5'
RD_PRIVACY_VIRT_NAME="cfgvirt$$"
EOF

# Unset env RD_PRIVACY_VIRT_NAME so config takes effect; override scale via CLI and port via env
unset RD_PRIVACY_VIRT_NAME
RD_PRIVACY_PORT=6001 "${REPO_DIR}/bin/rd-privacy-on" --scale 2 >/dev/null
last_args="$(tail -n 1 "${MOCK_STATE}/krfb.args")"
assert_contains "$last_args" "--name cfgvirt$$" "config file RD_PRIVACY_VIRT_NAME loaded"
assert_contains "$last_args" "--resolution 1920x1080" "config file RD_PRIVACY_RESOLUTION loaded"
assert_contains "$last_args" "--port 6001" "env var RD_PRIVACY_PORT overrides config file"
assert_contains "$last_args" "--scale 2" "CLI --scale overrides config file"
"${REPO_DIR}/bin/rd-privacy-off" --full >/dev/null
export RD_PRIVACY_VIRT_NAME="$TEST_VIRT_NAME"
rm -f "${XDG_CONFIG_HOME}/rd-privacy/config"

# ---------------------------------------------------------------------------
# 11. install.sh & uninstall.sh end-to-end (copy mode & symlink mode)
# ---------------------------------------------------------------------------
echo "=== 11. install.sh & uninstall.sh end-to-end ==="
INST_BIN="${TMP_ROOT}/inst-bin"
INST_APP="${TMP_ROOT}/inst-app"

"${REPO_DIR}/install.sh" --check-only >/dev/null
pass "install.sh --check-only succeeds with all mock deps"

"${REPO_DIR}/install.sh" --bindir "$INST_BIN" --appdir "$INST_APP" --shortcut-on "Meta+Alt+P" --shortcut-off "Meta+Alt+O" >/dev/null
for s in rd-privacy-lib.sh rd-privacy-on rd-privacy-off rd-privacy-status rd-privacy-rescue; do
  if [[ -x "${INST_BIN}/${s}" ]]; then
    pass "installed executable ${s}"
  else
    fail "missing executable ${s}"
  fi
done

on_desktop="$(cat "${INST_APP}/rd-privacy-on.desktop")"
off_desktop="$(cat "${INST_APP}/rd-privacy-off.desktop")"
assert_contains "$on_desktop" "Exec=${INST_BIN}/rd-privacy-on" "on .desktop renders BINDIR"
assert_contains "$on_desktop" "X-KDE-Shortcuts=Meta+Alt+P" "on .desktop renders custom shortcut"
assert_not_contains "$on_desktop" "@BINDIR@" "on .desktop has no leftover placeholders"
assert_contains "$off_desktop" "Exec=${INST_BIN}/rd-privacy-off" "off .desktop renders BINDIR"
assert_contains "$off_desktop" "X-KDE-Shortcuts=Meta+Alt+O" "off .desktop renders custom shortcut"

# Verify installed scripts work and uninstall safely tears down an active session
"${INST_BIN}/rd-privacy-on" >/dev/null
"${REPO_DIR}/uninstall.sh" --bindir "$INST_BIN" --appdir "$INST_APP" --purge-config >/dev/null
if [[ ! -e "${INST_BIN}/rd-privacy-on" && ! -e "${INST_APP}/rd-privacy-on.desktop" && ! -d "${XDG_CONFIG_HOME}/rd-privacy" ]]; then
  pass "uninstall.sh removed scripts, .desktop files, and purged config"
else
  fail "uninstall.sh left files behind"
fi
if ! pgrep -af "krfb-virtualmonitor --name ${TEST_VIRT_NAME}" >/dev/null 2>&1; then
  pass "uninstall.sh safely tore down active virtual monitor before removal"
else
  fail "uninstall.sh left virtual monitor process running"
fi

# Symlink install mode
"${REPO_DIR}/install.sh" --bindir "$INST_BIN" --appdir "$INST_APP" --symlink --no-desktop >/dev/null
if [[ -L "${INST_BIN}/rd-privacy-on" && ! -e "${INST_APP}/rd-privacy-on.desktop" ]]; then
  pass "install.sh --symlink --no-desktop creates symlinks and skips desktop files"
else
  fail "install.sh --symlink --no-desktop failed"
fi
"${REPO_DIR}/uninstall.sh" --bindir "$INST_BIN" --appdir "$INST_APP" >/dev/null

# ---------------------------------------------------------------------------
# Summary
# ---------------------------------------------------------------------------
echo
echo "=== Summary: ${PASS_COUNT} passed, ${FAIL_COUNT} failed ==="
[[ "$FAIL_COUNT" -eq 0 ]]
