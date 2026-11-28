# TrueNAS AMD XDNA sysext — phase 1

Experimental build-only project. Target: TrueNAS 27.0.0-RC.1, kernel `6.18.52-production+truenas`, AMD Strix Point 1022:17f0 rev 10. Native firmware observed: 1.0.0.63. Candidate snapshot includes 1.1.2.64. No module is installed or loaded by this project.

## Build

The **Build XDNA candidate** GitHub Actions workflow runs on pushes to main and can also be dispatched manually. Alternatively, on a disposable Debian 13 x86_64 build machine (not TrueNAS):

```sh
sudo apt-get update
sudo apt-get install -y ca-certificates curl git build-essential gcc-14 gcc-13 gcc-12 kmod squashfs-tools flex bison libelf-dev libssl-dev bc dwarves python3
bash scripts/build-driver.sh
```

Optional: `TRUENAS_UPDATE_FILE=/path/to/TrueNAS-27.0.0-RC.1.update bash scripts/build-driver.sh` uses a local download and verifies the same pinned SHA-256. Allow sufficient disk space for the multi-GB update and its extracted header tree.

The script checks the exact header release, original Module.symvers, GCC major, pinned driver commit and resulting vermagic. It uses the upstream DKMS source layout without executing installation hooks. Output in `dist/` is an unvalidated module candidate, build metadata and hashes, not an installable sysext. The firmware hash records the candidate firmware; no firmware is shipped. Build success has not yet been demonstrated on this kernel. Header trees may require further adaptation for external builds (absolute links, generated host tools, compiler or BTF requirements). Module signing/enforcement and runtime ABI remain open.

## Sources

- TrueNAS update URL and SHA-256: https://www.truenas.com/download/
- Release/kernel: https://www.truenas.com/docs/scale/27/gettingstarted/versionnotes/
- Driver snapshot: https://github.com/lemonade-sdk/amdxdna-dkms/tree/bc8437aa9eb3dbf71cfe16de99e6a6aa6e9e7960
- Header extraction approach: https://github.com/truenas-community-sysexts/.github/blob/main/docs/sysext-guide.md
- Prior art: https://github.com/fonix232/truenas-amdxdna

## Next gates

1. Successful strict build on exact TrueNAS headers; inspect modinfo, dependencies, requested firmware names and versioned symbols.
2. Design paired sysext and controlled temporary activation, checking firmware search order and native driver already loaded at boot. Resolve signing and coexistence with other sysexts before hardware testing.
3. Explicitly approved hardware validation: loaded firmware, accelerator node and FastFlowLM inference; recovery to native driver.
4. Only then persistence, kernel-update handling and releases.

Upstream kernel driver is GPL-2.0; AMD firmware has separate proprietary license terms. Include the appropriate upstream license materials and corresponding source before any binary release. Project-specific licensing is to be settled before publishing.
