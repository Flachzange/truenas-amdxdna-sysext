# TrueNAS AMD XDNA sysext — experimental

Target: TrueNAS 27.0.0-RC.1, kernel `6.18.52-production+truenas`, AMD Strix Point PCI 1022:17f0 rev 10. Native firmware 1.0.0.63; candidate 1.1.2.64. Phase 1 CI build [#2](https://github.com/Flachzange/truenas-amdxdna-sysext/actions/runs/46123507043) succeeded. CI build [#4](https://github.com/Flachzange/truenas-amdxdna-sysext/actions/runs/46124434897) was hardware-tested on a Minisforum N5 Pro: activation, firmware 1.1.2.64, FastFlowLM inference (875 completed NPU submissions, zero errors), and rollback to native firmware 1.0.0.63 succeeded. CI build [#5](https://github.com/Flachzange/truenas-amdxdna-sysext/actions/runs/46126159635) was installed persistently and activated successfully after a TrueNAS reboot on 2026-11-28. See [hardware validation](VALIDATION.md). This is an experimental prerelease for the exact target below, not general TrueNAS support.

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

## Temporary hardware test

After successful CI: download the artifact from the matching GitHub Actions run, unpack it into a trusted local directory and verify its checksums. Review the script before running as root. Use a maintenance window and stop NPU clients. Have console access; a kernel crash cannot be rolled back by a shell script. The script refuses existing/discovered system extensions, unsupported hardware, signature enforcement/lockdown, unexpected native firmware and kernel mismatch. It merges only the test image from /run, explicitly loads the candidate module, verifies the firmware version and device, and attempts rollback on error. No global depmod, forced load, or persistence. Do not run concurrent sysext operations. If another extension becomes merged, automatic rollback refuses to unmerge it.

```sh
sha256sum --check --strict SHA256SUMS
sudo bash test-sysext.sh activate
```

Rollback (stop NPU clients first):

```sh
sudo bash test-sysext.sh rollback
```

Without an enabled persistent PREINIT hook, a normal reboot removes the /run image and restores the native driver; it is the fallback if rollback fails. These were validated for build #4 on the above hardware, not on other platforms or newer builds. The test is specifically for the known single rev 10 NPU; other systems need separate validation.

## Persistent installation (experimental)

Download the complete verified artifact, extract into a trusted directory and check SHA256SUMS. Use a maintenance window with console access. Stop NPU clients and roll back any temporary activation first. Choose a mounted ZFS pool whose root and ACLs are controlled exclusively by trusted administrators; no untrusted user may replace or rename the installation directory. The installer refuses group/other-writable pool roots and does not create a dataset or alter ACLs.

```sh
sha256sum --check --strict SHA256SUMS
sudo bash install.sh tank
```

Replace `tank` with your actual pool name. The installer stages a root-owned mode-0700 bundle at `/mnt/tank/.amdxdna-truenas` and registers a 120-second PREINIT command through middleware. It does not load a driver or reboot. Existing installs are refused; uninstall first for a manual upgrade. At boot the script verifies the bundle and exact kernel, waits briefly for the native NPU, then runs the same temporary activation helper as build #4. Incompatible kernel: skip without touching native driver. No automatic download, package installation or changes to the boot pool. Other discovered/merged sysexts are still refused.

Before attempting activation, PREINIT flushes a persistent crash latch. If interrupted or unsuccessful, the latch remains and further automatic attempts are skipped. On success it is cleared. This protects against repeated crashes during activation, not arbitrary later kernel crashes. Inspect status and logs; only after resolving the cause and ensuring the native driver is active, clear the latch explicitly:

```sh
sudo bash /mnt/tank/.amdxdna-truenas/status.sh
sudo rm -f /mnt/tank/.amdxdna-truenas/activation-pending
```

Status includes the hook configuration, kernel, firmware and boot log. PREINIT output is in `/run/amdxdna-truenas-boot.log` and summary messages in the journal. If a boot problem persists, disable the named PREINIT task in TrueNAS System > Advanced > Init/Shutdown Scripts; reboot restores the native driver as long as the hook is disabled.

Uninstall (stop NPU clients first):

```sh
sudo bash /mnt/tank/.amdxdna-truenas/uninstall.sh
```

Disables the hook before rollback, removes only the matching task and known project files. If rollback fails, files remain and hook stays disabled; stop clients and retry, or reboot then retry. If registration fails, staged files remain for inspection/uninstall. Persistent installation and activation on one reboot were confirmed on build #5. Full uninstall, kernel-update handling and interrupted-activation recovery have not been tested on hardware.

## Releases

Normal CI only uploads artifacts. Manual workflow dispatch with `publish_prerelease=true` creates the self-contained v0.1.0 prerelease and SHA256 file after build success. The persistent boot path has been verified on the target system; publish only as a prerelease. Download the archive and its .sha256 file from the Releases page, verify the archive checksum, then extract and follow the installation instructions. No automatic updates.

## Sources

- TrueNAS update: https://www.truenas.com/download/
- Driver snapshot: https://github.com/lemonade-sdk/amdxdna-dkms/tree/bc8437aa9eb3dbf71cfe16de99e6a6aa6e9e7960
- Header extraction: https://github.com/truenas-community-sysexts/.github/blob/main/docs/sysext-guide.md
- Prior art: https://github.com/fonix232/truenas-amdxdna
- Firmware paths: https://docs.kernel.org/driver-api/firmware/fw_search_path.html
- Sysext: https://www.freedesktop.org/software/systemd/man/latest/systemd-sysext.html

## Next gates

1. Temporary hardware activation, rollback and FastFlowLM inference: completed on build #4.
2. CI verification, persistent installation, reboot and status: completed on build #5.
3. Manual v0.1.0 prerelease publication.
4. Remaining hardware tests: full uninstall, kernel mismatch after update, crash latch and recovery, repeated reboots and inference after persistent boot; verify coexistence with other extensions before supporting them.

The upstream driver is GPL-2.0; AMD firmware redistribution is allowed in unmodified binary form with its license notice. Source and notices accompany the CI artifact. Project-specific licensing remains open before production release.
