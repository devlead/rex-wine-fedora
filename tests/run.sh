#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Tests for rex-wine: Wine smoke tests of the helpers (bridge relay, icu.dll,
# normaliz.dll) and tests of the launcher's subcommands. Needs wine,
# mingw64-gcc, socat, icoutils, jq, file.
#
# By default it tests the build tree (make all). To test an installed copy
# (CI tests the RPM): REX_WINE_BIN=/usr/bin/rex-wine REX_WINE_LIBDIR=/usr/lib64/rex-wine
set -uo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
bin=${REX_WINE_BIN:-$root/build/rex-wine}
export REX_WINE_LIBDIR=${REX_WINE_LIBDIR:-$root/build}
export REX_WINE_DATADIR=${REX_WINE_DATADIR:-$root/share}
cc=x86_64-w64-mingw32-gcc
windres=x86_64-w64-mingw32-windres

work=$(mktemp -d)
logs=${REX_WINE_TEST_LOGS:-$work/logs}
mkdir -p "$logs"
export WINEPREFIX=$work/prefix WINEDEBUG=-all
export WINEDLLOVERRIDES="winemenubuilder.exe=d;mscoree=;mshtml=;winebth.sys=d;winebus.sys=d;winehid.sys=d;wineusb.sys=d"
unset DISPLAY WAYLAND_DISPLAY REX_SERVER REX_SESSION REX_BLOCK REX_CLIENT
socat_pid=

cleanup() {
	wineserver -k 2>/dev/null
	[ -n "$socat_pid" ] && kill "$socat_pid" 2>/dev/null
	if [ -z "${REX_WINE_TEST_LOGS-}" ]; then rm -rf "$work"; fi
}
trap cleanup EXIT

passed=0 failed=0
ok() { echo "ok   - $1"; passed=$((passed + 1)); }
fail() { echo "FAIL - $1"; failed=$((failed + 1)); }
indent() { sed 's/^/     | /'; }
# fails_with NAME TEXT COMMAND...: COMMAND must fail and print TEXT.
fails_with() {
	local name=$1 text=$2 out; shift 2
	if out=$("$@" 2>&1); then fail "$name (succeeded)"; indent <<<"$out"
	elif grep -qF -- "$text" <<<"$out"; then ok "$name"
	else fail "$name"; indent <<<"$out"; fi
}
check() { # check NAME COMMAND...
	local name=$1; shift
	if "$@" >"$logs/last.out" 2>&1; then ok "$name"; else fail "$name"; sed 's/^/     | /' "$logs/last.out"; fi
}

for f in rex-bridge.exe icu.dll normaliz.dll; do
	[ -f "$REX_WINE_LIBDIR/$f" ] || { echo "missing $REX_WINE_LIBDIR/$f (run make)"; exit 1; }
done
[ -x "$bin" ] || { echo "missing $bin (run make)"; exit 1; }

# ------------------------------------------------------------------ probes
echo "# building test probes"
"$cc" -O2 -Wall -Werror -o "$work/pipe-client.exe" "$root/tests/pipe-client.c" || exit 1
"$cc" -O2 -Wall -Werror -o "$work/icu-test.exe" "$root/tests/icu-test.c" || exit 1
"$cc" -O2 -Wall -Werror -o "$work/normaliz-test.exe" "$root/tests/normaliz-test.c" || exit 1

# A 16x16 32-bit icon, written byte by byte, for the stub app's APPICON.
le16() { printf '%b' "\\x$(printf %02x $(($1 & 255)))\\x$(printf %02x $(($1 >> 8 & 255)))"; }
le32() { le16 $(($1 & 65535)); le16 $(($1 >> 16 & 65535)); }
{
	le16 0; le16 1; le16 1                                     # ICONDIR
	printf '\x10\x10\x00\x00'; le16 1; le16 32; le32 1128; le32 22 # entry
	le32 40; le32 16; le32 32; le16 1; le16 32; le32 0; le32 0; le32 0; le32 0; le32 0; le32 0
	for _ in $(seq 256); do printf '\x40\x80\xe0\xff'; done   # BGRA pixels
	for _ in $(seq 64); do printf '\x00'; done                # AND mask
} >"$work/stub.ico"
cp "$root/tests/stub-app.rc" "$work/"
(cd "$work" && "$windres" stub-app.rc -O coff -o stub-app.res.o) || exit 1
"$cc" -O2 -Wall -Werror -o "$work/rexapp-stub.exe" "$root/tests/stub-app.c" "$work/stub-app.res.o" || exit 1

echo "# preparing a Wine prefix"
timeout 300 wineboot -i >"$logs/wineboot.log" 2>&1
wineserver -w
sys32=$WINEPREFIX/drive_c/windows/system32
[ -d "$sys32" ] || { echo "wineboot failed; see $logs/wineboot.log"; tail -20 "$logs/wineboot.log"; exit 1; }
# normaliz.dll is a known DLL, which wineserver maps when it starts: put the
# helpers in system32 while no Wine runs, as the launcher does.
cp "$REX_WINE_LIBDIR/icu.dll" "$REX_WINE_LIBDIR/normaliz.dll" "$sys32/"

# ----------------------------------------------------------------- helpers
echo "# helpers under $(wine --version)"

sock=$work/server.sock
socat "UNIX-LISTEN:$sock,fork" EXEC:cat 2>"$logs/socat.log" &
socat_pid=$!
for _ in $(seq 100); do [ -S "$sock" ] && break; sleep 0.05; done

ready=$work/bridge.ready
timeout 120 wine "$REX_WINE_LIBDIR/rex-bridge.exe" --socket "$sock" --ready "Z:${ready//\//\\}" \
	>>"$logs/bridge.log" 2>&1 </dev/null &
bridge_pid=$!
for _ in $(seq 400); do [ -e "$ready" ] && break; sleep 0.05; done
check "bridge creates the pipe and marks ready" test -e "$ready"
check "bridge relays 1 MiB both ways" timeout 60 wine "$work/pipe-client.exe" 1048576
check "bridge serves a second connection" timeout 60 wine "$work/pipe-client.exe" 4096
ready2=$work/bridge2.ready
check "a second bridge marks ready and exits" bash -c \
	"timeout 30 wine '$REX_WINE_LIBDIR/rex-bridge.exe' --socket '$sock' --ready 'Z:${ready2//\//\\}' && test -e '$ready2'"
kill "$bridge_pid" 2>/dev/null

check "icu.dll reports TZ" env TZ=Europe/Stockholm WINEDLLOVERRIDES="$WINEDLLOVERRIDES;icu=n" \
	timeout 60 wine "$work/icu-test.exe" Europe/Stockholm
check "icu.dll falls back to Etc/UTC" env -u TZ WINEDLLOVERRIDES="$WINEDLLOVERRIDES;icu=n" \
	timeout 60 wine "$work/icu-test.exe" Etc/UTC

check "normaliz.dll proxy loads and passes IDN calls through" \
	env WINEDLLOVERRIDES="$WINEDLLOVERRIDES;normaliz=n" timeout 60 wine "$work/normaliz-test.exe"
wineserver -k 2>/dev/null

# ---------------------------------------------------------------- launcher
echo "# launcher"
export XDG_DATA_HOME=$work/xdg
data=$XDG_DATA_HOME/rex-wine
lprefix=$data/prefix
rexdir=$lprefix/drive_c/users/${USER:-$(id -un)}/AppData/Local/Superlogical/Rex

check "--help" bash -c "'$bin' --help | grep -q install-app"
check "--version" bash -c "'$bin' --version | grep -q '^rex-wine '"
fails_with "start without the app says to run install-app" "rex-wine install-app" "$bin"
check "install-app refuses a non-PE file" bash -c "! '$bin' install-app '$root/README.md'"
check "install-app installs the app and its icon" bash -c \
	"'$bin' install-app '$work/rexapp-stub.exe' | tee /dev/stderr | grep -q 'installed 1 icon' &&
	 cmp -s '$work/rexapp-stub.exe' '$data/app/rexapp.exe' &&
	 test -s '$XDG_DATA_HOME/icons/hicolor/16x16/apps/rex-wine.png'"
fails_with "start without a Rex server says so" "no Rex server" env REX_WINE_SOCKET="$work/none.sock" "$bin"

mkdir -p "$rexdir"
echo 'theme = light' >"$rexdir/config.ini"
"$bin" import-config "$root/tests/fixtures/windows-config.ini" >"$logs/import-config.out" 2>&1
cfg=$rexdir/config.ini
check "import-config backs up the old config" bash -c "ls '$rexdir'/config.ini.bak-* >/dev/null && grep -q 'theme = light' '$rexdir'/config.ini.bak-*"
check "import-config keeps settings and sections" bash -c \
	"grep -qx 'tab_placement = left' '$cfg' && grep -qx 'pane_focus_move:up = ctrl+shift+up' '$cfg' && grep -qx 'port = 1234' '$cfg'"
check "import-config drops [server] tailscale_*" bash -c "! grep -q '^tailscale_' '$cfg'"
check "import-config sets Linux fallback fonts" bash -c \
	"grep -qx 'fallback_fonts = Noto Sans Symbols 2, Noto Emoji, Symbola' '$cfg' && ! grep -q 'Segoe UI Emoji' '$cfg' &&
	 [ \"\$(awk '/^\\[/{exit} /^fallback_fonts/' '$cfg' | wc -l)\" = 1 ]"
check "import-config sets vsync off once, in [win32]" bash -c \
	"[ \"\$(grep -c '^vsync' '$cfg')\" = 1 ] && awk '/^\\[win32\\]/{w=1} w && /^vsync = false/{f=1} END{exit !f}' '$cfg'"
check "import-config strips CRLF" bash -c "! grep -q \$'\\r' '$cfg'"

hostslog=$work/hosts.put
fakebin=$work/fakebin
mkdir -p "$fakebin"
ln -s "$root/tests/fake-rex" "$fakebin/rex"
export FAKE_REX_LOG=$hostslog
check "import-hosts --dry-run adds nothing" bash -c \
	"PATH='$fakebin':\$PATH '$bin' import-hosts --dry-run '$root/tests/fixtures/hosts.json' | tee /dev/stderr |
	 grep -q 'dry run: 2 to add, 3 skipped' && test ! -e '$hostslog'"
PATH="$fakebin:$PATH" "$bin" import-hosts "$root/tests/fixtures/hosts.json" >"$logs/import-hosts.out" 2>&1
check "import-hosts puts the 2 other hosts" bash -c "[ \"\$(wc -l <'$hostslog')\" = 2 ]"
check "import-hosts keeps ids, endpoints, added_from and icon" bash -c \
	"jq -se '.[0].host == {label:\"Studio\",endpoints:[\"rex-studio.example.ts.net\"],id:\"host:0001\",added_from:\"Rex for Windows\"} and
	 .[1].host == {label:\"Build box\",endpoints:[\"rex-build.example.ts.net\",\"unix:///tmp/rex.sock\"],id:\"host:0005\",added_from:\"Rex for Windows\",icon:\"server\"}' '$hostslog'"
check "import-hosts skips this machine (dns and host_id) and config-declared hosts" bash -c \
	"grep -q 'skip   This machine' '$logs/import-hosts.out' && grep -q 'skip   Same host id' '$logs/import-hosts.out' &&
	 grep -q 'skip   From init.lua' '$logs/import-hosts.out'"

echo
echo "# $passed passed, $failed failed"
[ "$failed" -eq 0 ]
