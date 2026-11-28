#!/usr/bin/env bash
# Explicitly invoked on TrueNAS only. No persistence, no force flags.
set -euo pipefail
export LC_ALL=C
umask 077
name=amdxdna-truenas
state="/run/$name-test"
image="/run/extensions/$name.raw"
module="/usr/lib/$name/amdxdna.ko"
action=${1:-}
bundle=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
fail() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }
[[ $action == activate || $action == rollback ]] || fail "Usage: $0 activate|rollback"
[[ $EUID == 0 ]] || fail 'Run as root'
for tool in systemd-sysext python3 flock modprobe rmmod insmod modinfo sha256sum; do
  command -v "$tool" >/dev/null || fail "Missing host tool: $tool"
done
exec 9>"/run/$name-test.lock"
flock -n 9 || fail 'Another XDNA test is running'
# First test is deliberately limited to one Strix Point NPU, rev 10.
devices=()
for d in /sys/bus/pci/devices/*; do
  [[ -r $d/vendor && -r $d/device ]] || continue
  [[ $(<"$d/vendor") == 0x1022 ]] || continue
  case $(<"$d/device") in 0x17f0|0x1502) devices+=("$d");; esac
done
[[ ${#devices[@]} == 1 ]] || fail 'Exactly one AMD NPU required'
pci=${devices[0]}
[[ $(<"$pci/device") == 0x17f0 && $(<"$pci/revision") == 0x10 ]] || fail 'Only Strix Point rev 10 is supported by this test'
firmware_version() {
  [[ -r $pci/fw_version ]] && cat "$pci/fw_version"
}
wait_firmware() {
  local expected=$1 i
  for ((i=0; i<10; i++)); do
    if [[ $(firmware_version || :) == "$expected" && -c /dev/accel/accel0 ]]; then return 0; fi
    sleep 1
  done
  printf 'Expected firmware %s, observed %s\n' "$expected" "$(firmware_version || :)" >&2
  return 1
}
# Use systemd's own image discovery, not a hardcoded list of directories.
check_images() {
  systemd-sysext --json=short list | python3 -c '
import json,sys
images=json.load(sys.stdin)
expected=sys.argv[1:]
if not isinstance(images,list) or sorted(x["name"] for x in images)!=sorted(expected):
    print("Other system extensions present or unexpected image list:",images,file=sys.stderr)
    sys.exit(1)
' "$@"
}
# v257 records the merged extension names in each hierarchy. Never unmerge
# if any other extension is present; never run refresh on a production NAS.
marker() { printf '%s/.systemd-sysext/extensions' "$1"; }
check_no_merge() {
  [[ ! -e $(marker /usr) && ! -e $(marker /opt) ]]
}
check_own_merge_only() {
  local h m
  for h in /usr /opt; do
    m=$(marker "$h")
    if [[ -e $m ]]; then
      [[ -f $m && $(<"$m") == "$name" ]] || return 1
    fi
  done
}
rollback() {
  [[ -d $state ]] || { echo 'No temporary XDNA test state'; return 0; }
  check_own_merge_only || { echo 'Other extensions are merged; refusing global unmerge' >&2; return 1; }
  if [[ -e $state/native-removed && -d /sys/module/amdxdna ]]; then
    rmmod amdxdna || { echo 'Stop all NPU users before retrying rollback' >&2; return 1; }
  fi
  if ! check_no_merge; then
    systemd-sysext unmerge || return 1
    check_no_merge || return 1
  fi
  if [[ -L $image && $(readlink "$image") == "$state/$name.raw" ]]; then
    rm -- "$image" || return 1
  elif [[ -e $image || -L $image ]]; then
    echo "Unexpected image at $image; not removing" >&2; return 1
  fi
  if [[ ! -d /sys/module/amdxdna ]]; then
    modprobe amdxdna || return 1
  fi
  wait_firmware 1.0.0.63 || return 1
  rm -rf -- "$state" || return 1
  echo 'Native XDNA driver and firmware restored.'
}
if [[ $action == rollback ]]; then
  rollback
  exit
fi
[[ ! -e $state && ! -e $image && ! -L $image ]] || fail 'Existing XDNA test state; rollback first'
check_no_merge || fail 'System extensions already merged; refusing to change them'
check_images || fail 'Other system extensions discovered; use a clean test environment'
[[ $(</proc/sys/kernel/modules_disabled) == 0 ]] || fail 'Module loading/unloading disabled'
if [[ -r /sys/module/module/parameters/sig_enforce ]]; then
  [[ $(</sys/module/module/parameters/sig_enforce) == N ]] || fail 'Module signature enforcement enabled; not bypassing'
fi
if [[ -r /sys/kernel/security/lockdown ]]; then
  grep -Fq '[none]' /sys/kernel/security/lockdown || fail 'Kernel lockdown active; not bypassing'
fi
[[ -d /sys/module/amdxdna && $(firmware_version || :) == 1.0.0.63 ]] || fail 'Expected native driver and firmware not running'
[[ -c /dev/accel/accel0 && $(</sys/module/amdxdna/refcnt) == 0 ]] || fail 'NPU unavailable or module in use; stop NPU applications'
[[ -z $(cat /sys/module/firmware_class/parameters/path 2>/dev/null || :) ]] || fail 'Custom firmware search path configured'
(cd "$bundle" && sha256sum --check --strict SHA256SUMS) || fail 'Bundle checksum verification failed'
kernel=$(sed -n 's/^kernel=//p' "$bundle/build-info.txt")
expected=$(sed -n 's/^expected_firmware=//p' "$bundle/build-info.txt")
[[ $kernel == "$(uname -r)" && $expected == 1.1.2.64 ]] || fail 'Bundle kernel or firmware does not match this test'
[[ $(modinfo -F vermagic "$bundle/amdxdna.ko" | cut -d' ' -f1) == "$kernel" ]] || fail 'Module vermagic mismatch'
[[ $(modinfo -n amdxdna) == /lib/modules/"$kernel"/kernel/drivers/accel/amdxdna/amdxdna.ko || $(modinfo -n amdxdna) == /usr/lib/modules/"$kernel"/kernel/drivers/accel/amdxdna/amdxdna.ko ]] || fail 'Native module not at expected path'
for prefix in "/lib/firmware/updates/$kernel" /lib/firmware/updates "/lib/firmware/$kernel" /lib/firmware; do
  for suffix in '' .xz .zst; do
    [[ ! -e $prefix/amdnpu/17f0_10/npu_7.sbin$suffix && ! -L $prefix/amdnpu/17f0_10/npu_7.sbin$suffix ]] || fail 'New firmware path already exists'
  done
done
[[ ! -e /usr/lib/$name ]] || fail 'Private module path already exists'
# Native module dependencies stay loaded when using rmmod (not modprobe -r).
# Load any additional declared dependencies from the unchanged native tree.
deps=$(modinfo -F depends "$bundle/amdxdna.ko")
IFS=, read -r -a dep_array <<< "$deps"
for dep in "${dep_array[@]}"; do
  [[ -z $dep ]] || modprobe "$dep"
done
mkdir -m 0700 -- "$state"
cleanup_on_error() {
  local rc=$?
  trap - EXIT
  if ((rc != 0)); then
    echo 'Activation failed; attempting native rollback.' >&2
    if ! rollback; then echo 'Rollback incomplete. Stop NPU clients, retry rollback or reboot; no persistent changes were made.' >&2; fi
  fi
  exit "$rc"
}
trap cleanup_on_error EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
install -m 0600 "$bundle/$name.raw" "$state/$name.raw"
mkdir -p /run/extensions
ln -s "$state/$name.raw" "$image"
check_images "$name" || fail 'Extension discovery changed'
systemd-sysext merge
[[ -f $(marker /usr) && $(<"$(marker /usr)") == "$name" ]] || fail 'Expected extension was not merged'
check_own_merge_only || fail 'Unexpected merged extensions'
cmp "$module" "$bundle/amdxdna.ko" || fail 'Merged module does not match candidate'
fw="/usr/lib/firmware/updates/$kernel/amdnpu/17f0_10/npu_7.sbin"
fw_hash=$(awk '{print $1}' "$bundle/firmware-source.sha256")
printf '%s  %s\n' "$fw_hash" "$fw" | sha256sum --check --strict
# Do not unload the native module until image, paths and hashes are verified.
rmmod amdxdna
touch "$state/native-removed"
insmod "$module"
wait_firmware "$expected" || fail 'Candidate did not initialize with expected firmware'
trap - EXIT INT TERM
printf 'Candidate active: firmware %s. Runtime inference not yet validated.\n' "$expected"
echo "Rollback: sudo bash $bundle/test-sysext.sh rollback"
