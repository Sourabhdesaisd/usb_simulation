# Specification-directed UVM update

## Intent

The DUT RTL is not modified by this update. The UVM environment must apply the USB 2.0 requirements to LS, FS and HS. It must not skip RX/CDR checks or mark a feature out of scope merely because the current RTL fails to implement it. A failed or absent required DUT behavior must produce a verification failure.

## Changes in this update

- Removed speed-based skips from the RX, turnaround, CDR, fault and reset tests.
- Enabled expected RX packet scoring at HS as well as LS/FS.
- Extended the full-path test to drive and check peer-originated RX traffic at every speed.
- Removed the scoreboard's RTL-specific assumption that HS bus-reset indication must always be zero.
- Fixed TX/RX packet status classification so a nonzero set of successful byte comparisons reports PASS for that specific end-to-end check.
- Added a passive `usb_internal_if` and hierarchical observation wiring for the existing TX, RX and CDR blocks.
- Added an independent TX reference path for FIFO handshakes, PISO serialization, bit stuffing, NRZI, EOP generation, line conversion, muxing and pad mapping.
- Added an independent RX reference path for the digital AFE boundary abstraction, line-state decode, SYNC/EOP detection, NRZI decode, bit unstuffing, SIPO byte assembly, controller marker alignment and LS/FS reset detection.
- Added a cycle-reference model for the LS/FS CDR synchronizer/deglitch, oversampler, TED, loop filter, NCO, sampler and lock FSM.
- Added a mandatory HS RX integration failure when the receiver is enabled but the top-level does not supply a high-speed sample-valid path. This exposes the missing HS receive behavior instead of treating it as a waived feature.
- Added per-block PASS / FAIL / NOT TESTED reporting. `usb_phy_full_path_test` enables strict sign-off gating and reports overall FAIL for any required untested or failing internal block.
- Added `-exitstatus` to the Xcelium invocation and an all-speed regression matrix that continues after failures and returns failure if any run fails.
- Removed the invalid enum cast warning in the TX wire checker by validating the enum value directly.

The checker architecture, limitations and run procedure are described in `INTERNAL_CHECKER_README.md`.

## Important verification status

This is an expanded verification environment, but it is not yet a verified USB 2.0 PHY sign-off result. The new stage-level models have not been compiled or simulated, so hierarchy, scheduling, latency and model arithmetic must be validated in Xcelium. The HS receiver path must also be implemented and connected at the PHY-to-RX boundary; the current missing sample-valid path must fail, not be waived. Strict full-path sign-off requires every mandatory checker row to be exercised with zero mismatches.

No RTL files were changed. No claim of successful compilation or simulation is made here because Cadence Xcelium is not available in this execution environment. Run `make compile` and the all-speed `make regression SEED=<seed>` in your licensed Xcelium setup, then resolve actual spec-versus-DUT failures without weakening the expected model.
