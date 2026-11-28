# TrueNAS AMD XDNA sysext — experimental

Target: TrueNAS 27.0.0-RC.1, kernel `6.18.52-production+truenas`, AMD Strix Point PCI 1022:17f0 rev 10. Native firmware 1.0.0.63; candidate 1.1.2.64. Phase 1 CI build [#2](https://github.com/Flachzange/truenas-amdxdna-sysext/actions/runs/46123507043) succeeded. Phase 2 packages an experimental image; it is **not hardware-validated**.

## Build

The **Build XDNA candidate** workflow runs on pushes to main or manual dispatch. Alternatively use a disposable Debian 13 x86_64 build machine (not TrueNAS):

```sh
sudo apt-get update
sudo apt-get install -y ca-certificates curl git build-essential gcc-14 gcc-13 gcc-12 kmod squashfs-tools flex bison libelf-dev libssl-dev bc dwarves python3
bash scripts/build-driver.sh
```

Optional: `TRUENAS_UPDATE_FILE=/path/to/TrueNAS-27.0.0-RC.1.update bash scripts/build-driver.sh`. The image checksum, exact generated headers, original Module.symvers, GCC major and module vermagic are checked. The pinned upstream source archive and firmware license are included with the output. No DKMS or host package installation. BTF is skipped when vmlinux is absent.

## Image layout

- `usr/lib/amdxdna-truenas/amdxdna.ko` — candidate module, separate from native module tree.
- `usr/lib/firmware/updates/<kernel>/amdnpu/17f0_10/npu_7.sbin` — unchanged upstream 1.1.2.64 binary. The candidate requests this filename first. The native driver requests npu.sbin, which is not overwritten.
- `usr/lib/extension-release.d/extension-release.amdxdna-truenas` — identity taken from the original TrueNAS image.
- Driver and firmware license notices. No module index, native firmware, service, boot hook or initramfs is replaced.

## Temporary hardware test (not yet approved)

Only after successful CI and explicit approval of a hardware test: download the artifact from the matching GitHub Actions run, unpack it into a trusted local directory and verify its checksums. Review the script before running as root. Use a maintenance window and stop NPU clients. Have console access; a kernel crash cannot be rolled back by a shell script. The script refuses existing/discovered system extensions, unsupported hardware, signature enforcement/lockdown, unexpected native firmware and kernel mismatch. It merges only the test image from /run, explicitly loads the candidate module, verifies the firmware version and device, and attempts rollback on error. No global depmod, forced load, or persistence. Do not run concurrent sysext operations. If another extension becomes merged, automatic rollback refuses to unmerge it.

```sh
sha256sum --check --strict SHA256SUMS
sudo bash test-sysext.sh activate
```

Rollback (stop NPU clients first):

```sh
sudo bash test-sysext.sh rollback
```

A normal reboot removes the /run image and restores the native driver; it is the fallback if rollback fails. Neither loadability nor firmware initialization nor inference have been validated. The test is specifically for the known single rev 10 NPU; other systems need separate validation.

## Sources

- TrueNAS update: https://www.truenas.com/download/
- Driver snapshot: https://github.com/lemonade-sdk/amdxdna-dkms/tree/bc8437aa9eb3dbf71cfe16de99e6a6aa6e9e7960
- Header extraction: https://github.com/truenas-community-sysexts/.github/blob/main/docs/sysext-guide.md
- Prior art: https://github.com/fonix232/truenas-amdxdna
- Firmware paths: https://docs.kernel.org/driver-api/firmware/fw_search_path.html
- Sysext: https://www.freedesktop.org/software/systemd/man/latest/systemd-sysext.html

## Next gates

1. CI builds and verifies the image.
2. Explicitly approved temporary hardware activation, rollback, and FastFlowLM inference.
3. Only then persistence, kernel-update handling and production releases.

The upstream driver is GPL-2.0; AMD firmware redistribution is allowed in unmodified binary form with its license notice. Source and notices accompany the CI artifact. Project-specific licensing remains open before production release.
