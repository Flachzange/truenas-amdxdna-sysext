# Project constraints
- Keep the host appliance unchanged: no developer mode, apt, DKMS, or manual firmware replacement on TrueNAS.
- Temporary activation, inference and rollback validated on build #4. Opt-in persistence and successful activation after one reboot were validated on build #5. Full uninstall, kernel-update fallback and crash recovery remain untested on hardware. Never execute host activation, rollback, installation or reboot without explicit approval. Do not claim persistent boot validation before an actual reboot test.
- Pin TrueNAS image checksum and driver commit. Keep the matching firmware from the same snapshot; do not track latest independently.
- Require original kernel headers and Module.symvers; never suppress modpost errors or force module loading.
- Sysext must be gated by exact kernel release and validated against module signature policy, firmware search order, boot timing and existing extensions. Prefer no global module index changes unless strictly required and verified.
- Hardware validation and a successful CI build are separate gates. Never publish a candidate as production-ready without both.
- Include corresponding upstream driver source and original driver and firmware license notices with candidate binaries. Redistribute firmware only unmodified and within AMD license terms.
- Keep native module tree and npu.sbin unchanged. First test is Strix Point rev 10 only; refuse other active/discovered sysexts, never force module loading or disable security controls.
- PREINIT uses only a root-protected data-pool bundle and the existing tested loader; no persistent changes to the boot pool. Refuse kernel mismatch, duplicate hooks, and existing installs. Crash latch must be flushed before activation. No automatic updates or releases; prerelease publication requires manual dispatch.
