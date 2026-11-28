# Project constraints
- Keep the host appliance unchanged: no developer mode, apt, DKMS, or manual firmware replacement on TrueNAS.
- Phase 2 builds an experimental image and temporary test script. Never execute host activation or rollback without explicit approval. No persistent hook until successful hardware validation and explicit approval.
- Pin TrueNAS image checksum and driver commit. Keep the matching firmware from the same snapshot; do not track latest independently.
- Require original kernel headers and Module.symvers; never suppress modpost errors or force module loading.
- Sysext must be gated by exact kernel release and validated against module signature policy, firmware search order, boot timing and existing extensions. Prefer no global module index changes unless strictly required and verified.
- Hardware validation and a successful CI build are separate gates. Never publish a candidate as production-ready without both.
- Include corresponding upstream driver source and original driver and firmware license notices with candidate binaries. Redistribute firmware only unmodified and within AMD license terms.
- Keep native module tree and npu.sbin unchanged. First test is Strix Point rev 10 only; refuse other active/discovered sysexts, never force module loading or disable security controls.
