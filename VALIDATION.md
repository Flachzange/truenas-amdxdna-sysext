# Hardware validation

## Target

- Minisforum N5 Pro, AMD Ryzen AI 9 HX PRO 370 (Strix Point).
- TrueNAS 27.0.0-RC.1, kernel `6.18.52-production+truenas`.
- PCI AMD 1022:17f0 revision 10, tested device `0000:c8:00.1`.
- Driver source: `bc8437aa9eb3dbf71cfe16de99e6a6aa6e9e7960` (lemonade-sdk/amdxdna-dkms).
- Native firmware 1.0.0.63; candidate firmware 1.1.2.64.

## Confirmed on 2026-11-28

Evidence: operator-reported shell output and CI results, not a remote automated hardware test.

| Test | Build | Result |
| --- | --- | --- |
| Strict kernel build, sysext assembly and integrity | [#4](https://github.com/Flachzange/truenas-amdxdna-sysext/actions/runs/46124434897) | Pass |
| Temporary activation | #4 | Candidate firmware 1.1.2.64; accelerator node present |
| FastFlowLM 1.0.14 inference | #4 | Llama 3.2 1B generated text in Ubuntu 24.04 Docker with NPU passthrough and XRT 2.25.0 |
| Hardware counters (xrt-smi aie-partitions) | #4 | 4 active contexts, 875 submissions, 875 completions, 0 reported errors |
| Temporary rollback | #4 | Operator confirmed success |
| Persistence helper tests and package checksums | [#5](https://github.com/Flachzange/truenas-amdxdna-sysext/actions/runs/46126159635) | Pass |
| Persistent installation | #5 | PREINIT enabled, native firmware unchanged before reboot |
| One reboot | #5 | Extension merged, firmware 1.1.2.64, accelerator node present, latch clear, ACTIVE boot log |

Build #4 commit: `03dba675af8ea9edac387ddbc85576eb2b97806d`.

Build #5 commit: `ec68bd00566f7ba0f1d4c9610257800b90c5c892`.

The release workflow rebuilds the same pinned driver and firmware with the unchanged installer and loader. A new CI artifact is not byte-for-byte hardware-validated by these earlier tests.

## Not yet confirmed on hardware

- Full persistent uninstall, including middleware task removal.
- Kernel mismatch following a TrueNAS update.
- Interrupted activation, crash latch and recovery behavior.
- Repeated reboots and NPU inference following persistent boot.
- Other hardware, other kernels, simultaneous system extensions, signature enforcement configurations and exact startup ordering against NPU-consuming Apps.

## Scope

This is a prerelease, not a general-purpose TrueNAS driver. Only one system has been tested. A successful firmware initialization and NPU inference demonstrate the basic runtime path but not long-term stability. No forced loading, DKMS, global module index updates or host package installation are performed. Automatic updates are intentionally excluded.
