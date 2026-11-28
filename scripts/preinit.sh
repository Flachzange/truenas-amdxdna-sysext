#!/usr/bin/env bash
set -euo pipefail
umask 077
bundle=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
source "$bundle/common.sh"
require_root
installed_path "$bundle"
log="/run/$name-boot.log"
exec > >(tee -a "$log") 2>&1
exec 8>"/run/$name-preinit.lock"
flock -n 8 || fail 'Another activation attempt is running'
note() { printf '%s %s\n' "$(date -Is)" "$*"; logger -t "$name" -- "$*" || :; }
[[ $# == 0 ]] || fail 'No arguments expected'
verify_bundle "$bundle"
if [[ $(kernel_for "$bundle") != "$(uname -r)" ]]; then
  note "SKIP: kernel $(uname -r) differs from $(kernel_for "$bundle"); native driver unchanged"
  exit 0
fi
if [[ -e $bundle/activation-pending ]]; then
  note 'SKIP: previous activation was interrupted or failed; inspect log and clear latch manually'
  exit 0
fi
if [[ -e $runtime ]]; then
  note 'SKIP: runtime state already exists; no repeated activation'
  exit 0
fi
# The native driver normally probes before PREINIT. Wait a bounded time
# without touching any hardware if this boot is slower.
for ((i=0;i<20;i++)); do
  if [[ -d /sys/module/amdxdna && -c /dev/accel/accel0 ]]; then break; fi
  sleep 1
done
if [[ ! -d /sys/module/amdxdna || ! -c /dev/accel/accel0 ]]; then
  note 'SKIP: native NPU not ready; no driver changes'
  exit 0
fi
# Persist and flush the crash latch BEFORE calling the tested loader.
# Clear only on success; even SIGKILL or a kernel panic leaves the latch.
printf '%s %s\n' "$(date -Is)" "$(uname -r)" > "$bundle/activation-pending"
sync -f "$bundle"
if bash "$bundle/test-sysext.sh" activate; then
  rm -- "$bundle/activation-pending"
  sync -f "$bundle"
  note 'ACTIVE: candidate loaded successfully'
else
  rc=$?
  note "FAILED: activation returned $rc; latch retained; loader attempted rollback if needed"
  exit "$rc"
fi
