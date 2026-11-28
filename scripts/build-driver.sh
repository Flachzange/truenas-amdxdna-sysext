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
for tool in curl git unsquashfs mksquashfs make modinfo sha256sum gcc; do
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
unsquashfs -no-xattrs -d "$work/rootfs" "$work/outer/rootfs.squashfs" usr/src usr/lib/os-release etc/os-release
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
# Package only the newer firmware name requested first by this driver.
# Do not overwrite npu.sbin: the native 6.18 driver still needs that file.
firmware="$work/upstream/firmware/amdnpu/17f0_10"
fw_version=1.1.2.64
fw_file="$firmware/npu.sbin.$fw_version"
[[ -s $fw_file ]] || fail 'Expected Strix Point firmware missing'
[[ -L $firmware/npu_7.sbin && $(readlink "$firmware/npu_7.sbin") == "npu.sbin.$fw_version" ]] || fail 'Unexpected upstream firmware symlink'
modinfo -F firmware "$module" | grep -Fx 'amdnpu/17f0_10/npu_7.sbin' >/dev/null || fail 'Module does not advertise expected firmware'
# Prefer /etc/os-release (systemd precedence); never follow an extracted
# absolute symlink into the build container's own root filesystem.
os_release="$work/rootfs/etc/os-release"
if [[ -L $os_release || ! -f $os_release ]]; then
  os_release="$work/rootfs/usr/lib/os-release"
fi
[[ -f $os_release && ! -L $os_release ]] || fail 'Original os-release missing'
name=amdxdna-truenas
stage="$work/stage"
private="$stage/usr/lib/$name"
fw_dest="$stage/usr/lib/firmware/updates/$KERNEL_RELEASE/amdnpu/17f0_10"
metadata="$stage/usr/lib/extension-release.d/extension-release.$name"
mkdir -p "$private" "$fw_dest" "$(dirname "$metadata")"
(
  unset ID VERSION_ID SYSEXT_LEVEL
  source "$os_release"
  # os-release permits missing VERSION_ID (and defaults ID to linux).
  # Match actual values, rather than imposing our own version syntax.
  # Double-quote and escape values using os-release shell-compatible syntax.
  emit_os_field() {
    local key=$1 value=$2
    [[ $value != *$'\n'* && $value != *$'\r'* ]] || fail "Invalid multiline $key"
    value=${value//\\/\\\\}
    value=${value//\"/\\\"}
    value=${value//\$/\\\$}
    value=${value//\`/\\\`}
    printf '%s="%s"\n' "$key" "$value"
  }
  emit_os_field ID "${ID:-linux}"
  [[ -z ${VERSION_ID:-} ]] || emit_os_field VERSION_ID "$VERSION_ID"
  [[ -z ${SYSEXT_LEVEL:-} ]] || emit_os_field SYSEXT_LEVEL "$SYSEXT_LEVEL"
  printf 'ARCHITECTURE=x86-64\n'
) > "$metadata"
printf 'Extension identity from %s:\n' "$os_release"
cat "$metadata"
install -m 0644 "$module" "$private/amdxdna.ko"
install -m 0644 "$fw_file" "$fw_dest/npu_7.sbin"
install -m 0644 "$work/upstream/firmware/amdnpu/LICENSE.amdnpu" "$private/LICENSE.amdnpu"
install -m 0644 "$work/upstream/LICENSE" "$private/LICENSE.driver"
# No base module tree, depmod index, initramfs or service is replaced.
mkdir -p "$out"
install -m 0644 "$module" "$out/amdxdna.ko"
modinfo "$module" > "$out/modinfo.txt"
printf 'truenas=%s\nkernel=%s\ndriver_commit=%s\nupdate_sha256=%s\ncompiler=%s\nexpected_firmware=%s\n' "$TRUENAS_RELEASE" "$KERNEL_RELEASE" "$DRIVER_COMMIT" "$UPDATE_SHA256" "$("$compiler" --version | head -n 1)" "$fw_version" > "$out/build-info.txt"
sha256sum "$fw_file" | awk '{print $1 "  npu_7.sbin"}' > "$out/firmware-source.sha256"
install -m 0644 "$metadata" "$out/extension-release.$name"
install -m 0755 "$project/scripts/test-sysext.sh" "$out/test-sysext.sh"
install -m 0644 "$project/scripts/build-driver.sh" "$out/build-driver.sh"
install -m 0644 "$project/versions.env" "$out/versions.env"
for script in install uninstall preinit status common; do
  install -m 0755 "$project/scripts/$script.sh" "$out/$script.sh"
done
# Include the exact corresponding upstream source and license materials.
git -C "$work/upstream" archive --format=tar.gz --prefix=amdxdna-source/ "$DRIVER_COMMIT" > "$out/amdxdna-source.tar.gz"
mksquashfs "$stage" "$out/$name.raw" -noappend -all-root -comp zstd -no-progress -processors 2
# Verify image content independently of staging.
unsquashfs -cat "$out/$name.raw" "usr/lib/$name/amdxdna.ko" | cmp - "$module"
unsquashfs -cat "$out/$name.raw" "usr/lib/firmware/updates/$KERNEL_RELEASE/amdnpu/17f0_10/npu_7.sbin" | cmp - "$fw_file"
unsquashfs -cat "$out/$name.raw" "usr/lib/extension-release.d/extension-release.$name" | cmp - "$metadata"
(cd "$out" && sha256sum amdxdna.ko modinfo.txt build-info.txt firmware-source.sha256 "extension-release.$name" test-sysext.sh build-driver.sh versions.env amdxdna-source.tar.gz "$name.raw" install.sh uninstall.sh preinit.sh status.sh common.sh > SHA256SUMS)
printf 'Built experimental sysext: %s/%s.raw\nBoot persistence not hardware-validated.\n' "$out" "$name"
