# Project constraints
- Keep the host appliance unchanged: no developer mode, apt, DKMS, or manual firmware replacement on TrueNAS.
- Phase 1 is build-only. Never install, unload or load a module, or create a persistent hook until explicitly approved and tested.
- Pin TrueNAS image checksum and driver commit. Keep the matching firmware from the same snapshot; do not track latest independently.
- Require original kernel headers and Module.symvers; never suppress modpost errors or force module loading.
- Future sysext must be gated by exact kernel release and validated against module signature policy, firmware search order, boot timing and existing extensions. Prefer no global module index changes unless strictly required and verified.
- Hardware validation and a successful CI build are separate gates. Never publish a candidate as production-ready without both.
- Retain upstream driver and firmware license notices when distributing binaries. No firmware redistribution in phase 1.
