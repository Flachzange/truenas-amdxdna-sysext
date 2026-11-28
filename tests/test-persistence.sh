#!/usr/bin/env bash
# Test helper behavior without calling real middleware or loading kernel modules.
set -euo pipefail
source "$(dirname "$0")/../scripts/common.sh"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
printf 'kernel=6.18.52-production+truenas\n' > "$work/build-info.txt"
[[ $(kernel_for "$work") == 6.18.52-production+truenas ]]
cmd=$(command_for /mnt/tank/.amdxdna-truenas)
[[ $cmd == '/bin/bash /mnt/tank/.amdxdna-truenas/preinit.sh' ]]
midclt() { printf '%s\n' "$fixture"; }
fixture='[]'
[[ -z $(hook_id "$cmd") ]]
fixture=$(python3 -c 'import json,sys; print(json.dumps([dict(id=42,type="COMMAND",when="PREINIT",command=sys.argv[1],comment=sys.argv[2])]))' "$cmd" "$comment")
[[ $(hook_id "$cmd") == 42 ]]
if hook_id '/bin/bash /mnt/other/.amdxdna-truenas/preinit.sh'; then exit 1; fi
fixture=$(python3 -c 'import json,sys; x=json.loads(sys.argv[1]); print(json.dumps(x+x))' "$fixture")
if hook_id "$cmd"; then exit 1; fi
echo 'Persistence helper tests passed'
