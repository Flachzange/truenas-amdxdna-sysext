#!/usr/bin/env bash
set -euo pipefail
umask 077
bundle=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
source "$bundle/common.sh"
require_root
[[ $# == 1 ]] || fail "Usage: sudo bash $0 POOL"
pool_path "$1"
[[ ! -e $dest && ! -L $dest ]] || fail "Installation already exists: $dest (uninstall first)"
[[ ! -e $runtime ]] || fail 'Temporary test active; stop NPU clients and roll back first'
verify_bundle "$bundle"
[[ $(kernel_for "$bundle") == "$(uname -r)" ]] || fail 'Kernel mismatch; not installing'
[[ $(modinfo -F vermagic "$bundle/amdxdna.ko" | cut -d' ' -f1) == "$(uname -r)" ]] || fail 'Module vermagic mismatch'
cmd=$(command_for "$dest")
id=$(hook_id "$cmd") || fail 'Could not check PREINIT configuration'
[[ -z $id ]] || fail 'PREINIT task already registered'
# Explicitly selected pool must not be writable by untrusted users, including ACLs.
mkdir -m 0700 -- "$dest"
for f in "${files[@]}"; do
  install -m 0600 -- "$bundle/$f" "$dest/$f"
done
verify_bundle "$dest"
# Registration happens only after the full bundle is staged. If the API fails
# ambiguously, retain the files so any registered hook remains valid.
payload=$(python3 -c 'import json,sys; print(json.dumps(dict(type="COMMAND",command=sys.argv[1],when="PREINIT",enabled=True,timeout=120,comment=sys.argv[2])))' "$cmd" "$comment")
midclt call initshutdownscript.create "$payload"
id=$(hook_id "$cmd") || fail 'Could not verify registered PREINIT task'
[[ -n $id ]] || fail 'PREINIT registration not found; files retained'
printf 'Installed at %s; PREINIT task %s. No live driver changes. Reboot to activate.\n' "$dest" "$id"
