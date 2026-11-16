#!/usr/bin/env bash
# Update-command tests; the LA installer is mocked so no software is installed.
set -uo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
PICOLAB="$HERE/../picolab"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/picolab-update.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

export PICOLAB_SOURCE_ONLY=1 PICOLAB_NO_ENV=1 PICOLAB_ENV="$TMP/env"
export PICOLAB_USB_ROOT="$TMP/usb" PICOLAB_PROBES_FILE="$TMP/probes"
mkdir -p "$PICOLAB_USB_ROOT" "$TMP/bin"
source "$PICOLAB"
set +e

fail=0
check() {
    local name="$1" expected="$2" actual="$3"
    if [ "$actual" = "$expected" ]; then printf '  ok   %s\n' "$name"
    else printf '  FAIL %s (expected "%s", got "%s")\n' "$name" "$expected" "$actual"; fail=$((fail + 1)); fi
}

calls=()
# Keep the real proposal function for a later mocked-installer test.
eval "$(declare -f update_la | sed '1s/update_la/update_la_real/')"
update_la() { calls+=(la); }
fix_picotool_build() { calls+=(picotool); }
fix_openocd() { calls+=(openocd); }

update_cmd all
check "all updates the host-tool components in order" "la picotool openocd" "${calls[*]}"
calls=(); update_cmd la
check "la selects only the LA tools" la "${calls[*]}"
calls=(); update_cmd picotool
check "picotool selects only picotool" picotool "${calls[*]}"
calls=(); update_cmd openocd
check "openocd selects only OpenOCD" openocd "${calls[*]}"
if update_cmd firmware >/dev/null 2>&1; then
    printf '  FAIL probe firmware is not an update target\n'; fail=$((fail + 1))
else
    check "probe firmware is deliberately excluded" 2 "$?"
fi

# Exercise the real LA updater/proposal with a fake curl that emits a harmless script.
cat > "$TMP/bin/curl" <<'MOCK'
#!/usr/bin/env bash
printf '%s\n' 'echo MOCK_LA_INSTALLER_RAN'
MOCK
chmod +x "$TMP/bin/curl"
PATH="$TMP/bin:$PATH" YES=1 update_la_real > "$TMP/la.log" 2>&1
rc=$?
check "LA update proposal runs successfully with approval" 0 "$rc"
if grep -q 'MOCK_LA_INSTALLER_RAN' "$TMP/la.log"; then
    printf '  ok   LA installer command reached the mocked installer\n'
else
    printf '  FAIL LA installer command did not reach the mocked installer\n'; fail=$((fail + 1))
fi
if grep -q 'picogremlin-la/main/install.sh' "$TMP/la.log"; then
    printf '  ok   LA updater uses the published installer\n'
else
    printf '  FAIL LA updater did not name the published installer\n'; fail=$((fail + 1))
fi

echo
echo "Summary: $((8 - fail)) passed, $fail failed"
[ "$fail" -eq 0 ]
