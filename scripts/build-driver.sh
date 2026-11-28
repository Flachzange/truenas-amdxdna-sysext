#!/usr/bin/env bash
set -euo pipefail
export LC_ALL=C
project=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
# shellcheck source=../versions.env
source "$project/versions.env"
work=$(mktemp -d "${TMPDIR:-/tmp}/xdna-build.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
out=$(realpath -m -- "${1:-$project/dist}")
fail() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }
[[ $(uname -m) == x86_64 ]] || fail 'x86_64 build environment required'
for tool in curl git unsquashfs make modinfo sha256sum gcc; do
  command -v "$tool" >/dev/null || fail "Missing tool: $tool"
done
if [[ -n ${TRUENAS_UPDATE_FILE:-} ]]; then
  update=$(realpath -- "$TRUENAS_UPDATE_FILE")
else
  update="$work/truenas.update"
  curl --fail --location --retry 3 --output "$update" "$UPDATE_URL"
fi
printf '%s  %s\n' "$UPDATE_SHA256" "$update" | sha256sum --check --strict
unsquashfs -no-xattrs -d "$work/outer" "$update" rootfs.squashfs
[[ -s $work/outer/rootfs.squashfs ]] || fail 'rootfs.squashfs missing'
unsquashfs -no-xattrs -d "$work/rootfs" "$work/outer/rootfs.squashfs" usr/src
# Select the exact release, not a guessed TrueNAS header directory name.
mapfile -t releases < <(find "$work/rootfs/usr/src" -path '*/include/config/kernel.release' -type f -print)
matches=()
for release in "${releases[@]}"; do
  if [[ $(<"$release") == "$KERNEL_RELEASE" ]]; then
    matches+=("${release%/include/config/kernel.release}")
  fi
done
[[ ${#matches[@]} == 1 ]] || fail "Expected exactly one header tree for $KERNEL_RELEASE; found ${#matches[@]}"
headers=${matches[0]}
[[ -s $headers/Module.symvers ]] || fail 'Original Module.symvers missing; do not substitute modules_prepare'
# Packaged kernel headers need not ship .config. External Kbuild uses the
# original generated auto.conf/autoconf.h; do not regenerate configuration.
config="$headers/include/config/auto.conf"
[[ -s $config ]] || fail 'Original generated include/config/auto.conf missing'
[[ -s $headers/include/generated/autoconf.h ]] || fail 'Original generated autoconf.h missing'
printf 'Using prepared kernel headers: %s\n' "$headers"
# CONFIG_GCC_VERSION is numeric in auto.conf. Compiler description is
# diagnostic only and may also be shipped in cc-version-text.
cc_text=$(sed -n 's/^CONFIG_CC_VERSION_TEXT=//p' "$config")
if [[ -z $cc_text && -s $headers/include/config/cc-version-text ]]; then
  cc_text=$(<"$headers/include/config/cc-version-text")
fi
gcc_version=$(sed -n 's/^CONFIG_GCC_VERSION=\([0-9]*\)$/\1/p' "$config")
printf 'Kernel compiler: %s (CONFIG_GCC_VERSION=%s)\n' "$cc_text" "$gcc_version"
if [[ $gcc_version =~ ^[0-9]+$ && $gcc_version -gt 0 ]]; then
  major=$((gcc_version / 10000))
  compiler=${CC:-gcc-$major}
  command -v "$compiler" >/dev/null || fail "Kernel compiler major $major unavailable ($cc_text)"
  [[ $("$compiler" -dumpversion | cut -d. -f1) == "$major" ]] || fail 'Compiler major mismatch'
else
  fail "Non-GCC or unknown kernel compiler: $cc_text"
fi
# Match upstream Debian package layout without installing DKMS or running its hooks.
git init -q "$work/upstream"
git -C "$work/upstream" remote add origin "$DRIVER_REPO"
git -C "$work/upstream" fetch --depth=1 origin "$DRIVER_COMMIT"
git -C "$work/upstream" checkout --detach FETCH_HEAD
[[ $(git -C "$work/upstream" rev-parse HEAD) == "$DRIVER_COMMIT" ]] || fail 'Driver commit mismatch'
mkdir "$work/module"
cp -a "$work/upstream/src/amdxdna/." "$work/module/"
cp -a "$work/upstream/src/include" "$work/upstream/src/trace" "$work/module/"
# Kbuild and modpost must fail on unresolved symbols; no force flags.
unset KBUILD_MODPOST_WARN KBUILD_MODPOST_NOFINAL
actual=$(make -s -C "$headers" CC="$compiler" kernelrelease)
[[ $actual == "$KERNEL_RELEASE" ]] || fail "Kbuild release mismatch: $actual"
make -C "$headers" M="$work/module" CC="$compiler" -j"$(nproc)" modules
module="$work/module/amdxdna.ko"
[[ -s $module ]] || fail 'Module missing'
vermagic=$(modinfo -F vermagic "$module")
[[ ${vermagic%% *} == "$KERNEL_RELEASE" ]] || fail "Unexpected vermagic: $vermagic"
# Keep only explicitly requested firmware files from the same pinned snapshot.
# Phase 1 checks only Strix Point. Actual firmware load remains a hardware test.
firmware="$work/upstream/firmware/amdnpu/17f0_10"
[[ -s $firmware/npu.sbin.1.1.2.64 ]] || fail 'Expected Strix Point firmware missing'
mkdir -p "$out"
install -m 0644 "$module" "$out/amdxdna.ko"
modinfo "$module" > "$out/modinfo.txt"
printf 'truenas=%s\nkernel=%s\ndriver_commit=%s\nupdate_sha256=%s\ncompiler=%s\n' "$TRUENAS_RELEASE" "$KERNEL_RELEASE" "$DRIVER_COMMIT" "$UPDATE_SHA256" "$("$compiler" --version | head -n 1)" > "$out/build-info.txt"
sha256sum "$firmware/npu.sbin.1.1.2.64" | awk '{print $1 "  npu.sbin.1.1.2.64"}' > "$out/firmware-source.sha256"
(cd "$out" && sha256sum amdxdna.ko modinfo.txt build-info.txt firmware-source.sha256 > SHA256SUMS)
printf 'Built candidate module: %s/amdxdna.ko\nNot installed or hardware-validated.\n' "$out"
