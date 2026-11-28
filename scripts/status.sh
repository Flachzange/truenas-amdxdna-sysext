#!/usr/bin/env bash
set -euo pipefail
bundle=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
source "$bundle/common.sh"
require_root
installed_path "$bundle"
printf 'Installed: %s\nRunning kernel: %s\nTarget kernel: %s\n' "$dest" "$(uname -r)" "$(kernel_for "$bundle")"
if [[ -e $bundle/activation-pending ]]; then
  printf 'Activation latch: SET (%s)\n' "$(cat "$bundle/activation-pending")"
else
  echo 'Activation latch: clear'
fi
id=$(hook_id "$(command_for "$dest")") || fail 'Could not query PREINIT task'
if [[ -n $id ]]; then
  midclt call initshutdownscript.get_instance "$id"
else
  echo 'PREINIT: not registered'
fi
if [[ -r /usr/.systemd-sysext/extensions ]]; then
  printf 'Merged extensions:\n'
  cat /usr/.systemd-sysext/extensions
  printf '\n'
fi
for d in /sys/bus/pci/drivers/amdxdna/*; do
  [[ -r $d/fw_version ]] || continue
  printf 'NPU %s firmware: %s\n' "$(basename "$d")" "$(cat "$d/fw_version")"
done
if [[ -c /dev/accel/accel0 ]]; then echo 'Accelerator device: present'; else echo 'Accelerator device: absent'; fi
if [[ -r /run/$name-boot.log ]]; then tail -n 30 "/run/$name-boot.log"; fi
