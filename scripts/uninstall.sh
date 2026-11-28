#!/usr/bin/env bash
set -euo pipefail
umask 077
bundle=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
source "$bundle/common.sh"
require_root
[[ $# == 0 ]] || fail 'No arguments expected; run the installed script'
installed_path "$bundle"
exec 8>"/run/$name-preinit.lock"
flock -n 8 || fail 'Activation in progress'
cmd=$(command_for "$dest")
id=$(hook_id "$cmd") || fail 'Could not identify PREINIT task'
if [[ -n $id ]]; then
  midclt call initshutdownscript.update "$id" '{"enabled":false}'
fi
# If NPU clients prevent unloading, keep files and disabled hook for retry.
if [[ -e $runtime ]]; then
  bash "$bundle/test-sysext.sh" rollback || fail 'Rollback incomplete; hook disabled; stop NPU clients and retry'
fi
if [[ -n $id ]]; then
  midclt call initshutdownscript.delete "$id"
fi
id=$(hook_id "$cmd") || fail 'Could not verify PREINIT removal'
[[ -z $id ]] || fail 'PREINIT task still registered; keeping files'
# Remove only known project files. Never recursively delete a pool directory.
for f in "${files[@]}" activation-pending; do
  rm -f -- "$dest/$f"
done
rmdir -- "$dest" || { echo "Unregistered; extra files retained in $dest"; exit 0; }
echo 'Uninstalled; native driver retained or restored.'
