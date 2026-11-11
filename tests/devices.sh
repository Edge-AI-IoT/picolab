#!/usr/bin/env bash
# Device-selection tests: fake USB trees, no hardware needed.
#
#   ./tests/devices.sh
#
# The important rule under test: a target is NEVER a probe, not even a probe that is
# sitting in BOOTSEL (its product name is identical to a target's there). picolab
# remembers probe serials, so those stay probes across a firmware update.
set -uo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
PICOLAB="$HERE/../picolab"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/picolab-devices.XXXXXX")"
ROOT="$TMP/usb"
PROBES="$TMP/probes"
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$ROOT"
: > "$PROBES"

pass=0 fail=0
ok()  { pass=$((pass + 1)); printf '  ok   %s\n' "$1"; }
bad() { fail=$((fail + 1)); printf '  FAIL %s\n' "$1"; }
eq()  { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1 (want '$3', got '$2')"; fi; }

# Load the functions, but run no command. The fake USB root and probe cache must be
# EXPORTED before sourcing: the globals are initialised there, and the helpers read
# PICOLAB_PROBES_FILE at call time.
export PICOLAB_SOURCE_ONLY=1 PICOLAB_NO_ENV=1
export PICOLAB_USB_ROOT="$ROOT" PICOLAB_PROBES_FILE="$PROBES"
    source "$PICOLAB"
set +e   # the sourced script enables -e; each check below decides for itself

mkdev() {   # mkdev <sysfs-name> <pid> <serial> <product> <bus> <devnum> [tty]
    local name="$1" pid="$2" serial="$3" product="$4" bus="$5" dev="$6" tty="${7:-}"
    local d="$ROOT/$name"
    mkdir -p "$d"
    printf '2e8a\n' > "$d/idVendor"
    printf '%s\n' "$pid" > "$d/idProduct"
    printf '%s\n' "$serial" > "$d/serial"
    printf '%s\n' "$product" > "$d/product"
    printf '%s\n' "$bus" > "$d/busnum"
    printf '%s\n' "$dev" > "$d/devnum"
    if [ -n "$tty" ]; then mkdir -p "$d/$name:1.0/tty/$tty"; fi
}

reset_fixture() {
    rm -rf "$ROOT"; mkdir -p "$ROOT"; : > "$PROBES"
    PROBE_SEL=""; BOARD_SEL=""
    PROBE_SERIAL=""; PROBE_TTY=""; PROBE_MODEL=""; RP_PROBE=""
    TARGET_SERIAL=""; TARGET_TTY=""; TARGET_MODEL=""; RP_TARGET=""
    OCD_SEL=(); OCD_SEL_SHOW=""
}

echo "== one probe + one target =="
reset_fixture
mkdev 1-5 0009 E6614C311B5A2F34 'PicoGremlin-CMSIS-DAP+LogicAnalyzer' 1 5 ttyACM0
mkdev 1-6 0009 4A3B2C1D00E5F6A7 'Pico 2 W' 1 6 ttyACM1
if resolve_probe; then eq "probe resolves" "$PROBE_SERIAL" E6614C311B5A2F34; else bad "probe resolves"; fi
eq "probe tty" "$PROBE_TTY" /dev/ttyACM0
if grep -qxF "E6614C311B5A2F34" "$PROBES"; then ok "probe serial remembered"; else bad "probe serial remembered"; fi
if resolve_usb_target; then eq "target is the board, not the probe" "$TARGET_SERIAL" 4A3B2C1D00E5F6A7
else bad "target is the board, not the probe"; fi
eq "target tty" "$TARGET_TTY" /dev/ttyACM1

echo "== probe in BOOTSEL is still a probe (remembered serial) =="
reset_fixture
printf 'E6614C311B5A2F34\n' > "$PROBES"
mkdev 1-5 000f E6614C311B5A2F34 'RP2350 Boot' 1 5
mkdev 1-6 0009 4A3B2C1D00E5F6A7 'Pico 2 W' 1 6 ttyACM1
eq "kinds" "$(rp_usb_devices | cut -f1 | paste -sd, -)" "probe-bootsel,target"
if resolve_usb_target; then eq "target chosen, probe excluded" "$TARGET_SERIAL" 4A3B2C1D00E5F6A7
else bad "target chosen, probe excluded"; fi
BOARD_SEL="E6614C311B5A2F34"
if resolve_usb_target 2>/dev/null; then bad "probe serial refused as --board"; else ok "probe serial refused as --board"; fi

echo "== only a probe in BOOTSEL =="
reset_fixture
printf 'E6614C311B5A2F34\n' > "$PROBES"
mkdev 1-5 000f E6614C311B5A2F34 'RP2350 Boot' 1 5
BOARD_SEL=""
if resolve_usb_target 2>/dev/null; then bad "BOOTSEL probe is never a target"; else ok "BOOTSEL probe is never a target"; fi
if resolve_probe 2>/dev/null; then bad "BOOTSEL probe is not a usable probe"; else ok "BOOTSEL probe is not a usable probe"; fi

echo "== a never-seen BOOTSEL board is a target =="
reset_fixture
mkdev 1-6 000f 4A3B2C1D00E5F6A7 'RP2350 Boot' 1 6
BOARD_SEL=""
if resolve_usb_target 2>/dev/null; then eq "unknown BOOTSEL treated as target" "$TARGET_SERIAL" 4A3B2C1D00E5F6A7
else bad "unknown BOOTSEL treated as target"; fi

echo "== two target boards =="
reset_fixture
mkdev 1-6 0009 AAAA1111 'Pico 2 W one' 1 6 ttyACM1
mkdev 1-7 0009 BBBB2222 'Pico 2 W two' 1 7 ttyACM2
BOARD_SEL=""
if resolve_usb_target </dev/null 2>/dev/null; then bad "ambiguous targets refused without a choice"; else ok "ambiguous targets refused without a choice"; fi
BOARD_SEL="BBBB"
if resolve_usb_target; then eq "board by serial fragment" "$TARGET_SERIAL" BBBB2222; else bad "board by serial fragment"; fi
BOARD_SEL="2"
if resolve_usb_target; then eq "board by index" "$TARGET_SERIAL" BBBB2222; else bad "board by index"; fi
BOARD_SEL="nope"
if resolve_usb_target 2>/dev/null; then bad "unknown board id refused"; else ok "unknown board id refused"; fi

echo "== two probes =="
reset_fixture
mkdev 1-5 0009 E6614C311B5A2F34 'PicoGremlin-CMSIS-DAP+LogicAnalyzer' 1 5 ttyACM0
mkdev 1-7 000c DDDD3333 'Debug Probe (CMSIS-DAP)' 1 7 ttyACM2
PROBE_SEL=""
if resolve_probe </dev/null 2>/dev/null; then bad "ambiguous probes refused without a choice"; else ok "ambiguous probes refused without a choice"; fi
PROBE_SEL="3333"
if resolve_probe; then eq "probe by serial fragment" "$PROBE_SERIAL" DDDD3333; else bad "probe by serial fragment"; fi
PROBE_SEL="1"
if resolve_probe; then eq "probe by index" "$PROBE_SERIAL" E6614C311B5A2F34; else bad "probe by index"; fi

echo "== id matching =="
line=$'target\tAAAA1111\t1\t6\t0009\tPico 2 W\t/dev/ttyACM1\t1-6'
if match_id "1" "$line" "2"; then bad "a one-character id is not a serial substring"; else ok "a one-character id is not a serial substring"; fi
if match_id "AAAA" "$line" ""; then ok "4+ character serial fragment matches"; else bad "4+ character serial fragment matches"; fi
if match_id "" "$line" ""; then bad "empty id matches nothing"; else ok "empty id matches nothing"; fi

echo "== OpenOCD selection =="
set_ocd_selection "ABC123"
eq "adapter serial arg" "${OCD_SEL[1]}" "adapter serial ABC123"
eq "printed form" "$OCD_SEL_SHOW" "-c 'adapter serial ABC123'"
set_ocd_selection ""
eq "no selection -> no args" "${#OCD_SEL[@]}" "0"

echo
echo "Summary: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
