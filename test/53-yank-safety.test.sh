#!/bin/sh
set -e
# shellcheck disable=SC1091
. ./test/env.sh

module="$PONT_MODULES_HOME/yank_traversal"
decoy_deps="$PONT_PRESETS_HOME/.dependencies"
dry_preset="$PONT_PRESETS_HOME/yank_dry_preset.preset"
out="$PONT_TARGET/yank_safe_out"
ro_out="$PONT_TARGET/yank_safe_ro"
outside_marker="$PONT_TARGET/presets"

cleanup() {
	[ ! -d "$ro_out" ] || chmod 755 "$ro_out"
	rm -rf "$module" "$decoy_deps" "$dry_preset" "$outside_marker"
}
trap cleanup EXIT
trap 'trap "" HUP INT TERM; exit 1' HUP INT TERM
cleanup

mkdir -p "$module" "$out" "$ro_out"
printf '%s\n' '../presets' '../../tmp' >"$module/.dependencies"
printf '%s\n' 'yank_decoy_module' >"$decoy_deps"
printf '%s\n' 'base' >"$dry_preset"

listed=$(./pont.sh -eL ../presets 2>/dev/null)
case $listed in
	*yank_decoy_module*) fail "get_dependencies read outside PONT_MODULES_HOME: $listed" ;;
esac

for bad in '../presets' '../../tmp' '..' '.' 'base/sub'; do
	rm -rf "$out"
	mkdir -p "$out"
	status=0
	$COVERAGE ./pont.sh -q -y "$out" "$bad" >/dev/null 2>&1 || status=$?
	[ "$status" != 0 ] || fail "-y accepted traversal entry: $bad"
	[ -z "$(ls -A "$out")" ] || fail "-y wrote into $out for $bad"
	[ ! -e "$outside_marker" ] || fail "-y wrote outside $out for $bad"
done

rm -rf "$out"
mkdir -p "$out"
status=0
$COVERAGE ./pont.sh -q -Y "$out" yank_traversal >/dev/null 2>&1 || status=$?
[ "$status" != 0 ] || fail "-Y accepted traversal in .dependencies"
[ -z "$(ls -A "$out")" ] || fail "-Y wrote into $out on traversal dependency"
[ ! -e "$outside_marker" ] || fail "-Y wrote outside $out on traversal dependency"

for bad_preset in '+../presets/a' '+' '+.' '+..'; do
	rm -rf "$out"
	mkdir -p "$out"
	status=0
	./pont.sh -q -y "$out" "$bad_preset" >/dev/null 2>&1 || status=$?
	[ "$status" != 0 ] || fail "-y accepted invalid preset name: $bad_preset"
	[ -z "$(ls -A "$out")" ] ||
		fail "-y wrote into $out on invalid preset: $bad_preset"
done

rm -rf "$out"
mkdir -p "$out"
$COVERAGE ./pont.sh -q -d -y "$out" base
[ -z "$(ls -A "$out")" ] || fail "-d -y created files in $out"
$COVERAGE ./pont.sh -q -d -Y "$out" +yank_dry_preset
[ -z "$(ls -A "$out")" ] || fail "-d -Y created files in $out"

status=0
./pont.sh -q -d -y "$out" ../presets >/dev/null 2>&1 || status=$?
[ "$status" != 0 ] || fail "-d -y accepted traversal entry"

if [ "$(id -u)" != 0 ]; then
	chmod 555 "$ro_out"
	status=0
	$COVERAGE ./pont.sh -q -y "$ro_out" base >/dev/null 2>&1 || status=$?
	[ "$status" != 0 ] || fail "-y ignored cp failure on read-only target"
	status=0
	./pont.sh -q -y "$ro_out" +yank_dry_preset >/dev/null 2>&1 || status=$?
	[ "$status" != 0 ] || fail "-y ignored preset cp failure on read-only target"
fi
