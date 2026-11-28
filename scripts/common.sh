#!/usr/bin/env bash
# Shared helpers for the persistent installation. Source, do not execute.
name=amdxdna-truenas
comment='AMD XDNA sysext (managed by amdxdna-truenas)'
runtime="/run/$name-test"
files=(amdxdna.ko modinfo.txt build-info.txt firmware-source.sha256 extension-release.amdxdna-truenas test-sysext.sh build-driver.sh versions.env amdxdna-source.tar.gz amdxdna-truenas.raw install.sh uninstall.sh preinit.sh status.sh common.sh SHA256SUMS)
fail() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }
require_root() { [[ $EUID == 0 ]] || fail 'Run as root'; }
root_dir() {
  local p=$1 mode
  [[ -d $p && ! -L $p && $(stat -c %u -- "$p") == 0 ]] || fail "Not a root-owned real directory: $p"
  mode=$(stat -c %a -- "$p")
  (( (8#$mode & 022) == 0 )) || fail "Group/other writable directory: $p"
}
pool_path() {
  local pool=$1
  [[ $pool =~ ^[A-Za-z][A-Za-z0-9_.-]*$ ]] || fail 'Supply a valid ZFS pool name'
  root_dir /mnt
  root_dir "/mnt/$pool"
  [[ $(findmnt -n -o FSTYPE --mountpoint "/mnt/$pool") == zfs ]] || fail 'Pool root must be a mounted ZFS filesystem'
  dest="/mnt/$pool/.$name"
}
installed_path() {
  local p=$1 pool
  [[ $p =~ ^/mnt/([A-Za-z][A-Za-z0-9_.-]*)/\.amdxdna-truenas$ ]] || fail 'Not an installed directory'
  pool=${BASH_REMATCH[1]}
  pool_path "$pool"
  root_dir "$dest"
  [[ $(stat -c %a -- "$dest") == 700 ]] || fail 'Installation directory must have mode 0700'
}
verify_bundle() {
  local dir=$1 f
  for f in "${files[@]}"; do
    [[ -f $dir/$f && ! -L $dir/$f ]] || fail "Missing or nonregular bundle file: $f"
  done
  (cd "$dir" && sha256sum --check --strict SHA256SUMS)
}
kernel_for() { sed -n 's/^kernel=//p' "$1/build-info.txt"; }
command_for() { printf '/bin/bash %s/preinit.sh' "$1"; }
# Reject duplicate project entries or unexpected paths. Never delete another task.
hook_id() {
  local expected=$1
  midclt call initshutdownscript.query | python3 -c '
import json,sys
comment,command=sys.argv[1:]
rows=json.load(sys.stdin)
matches=[r for r in rows if r.get("comment")==comment or r.get("command")==command]
if not matches:
    sys.exit(0)
if len(matches)!=1:
    sys.exit("Duplicate or conflicting XDNA PREINIT tasks")
r=matches[0]
if (r.get("type"),r.get("when"),r.get("comment"),r.get("command"))!=("COMMAND","PREINIT",comment,command):
    sys.exit("Unexpected XDNA PREINIT task; inspect in TrueNAS UI")
if not isinstance(r["id"],int):
    sys.exit("Invalid task id")
print(r["id"])
' "$comment" "$expected"
}
