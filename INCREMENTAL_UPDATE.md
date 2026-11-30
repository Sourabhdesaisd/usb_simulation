# USB PHY UVM incremental update — internal checker snapshot

## Delivery status

This snapshot extends the supplied UVM environment. It does not replace the existing agents, peer, sequences, scoreboard, TX wire oracle, tests, or functional DUT RTL. The USB 2.0 specification remains the acceptance target. No speed-specific waiver is added to make the supplied RTL pass.

**Important:** no SystemVerilog simulator/compiler is available in this environment. The updated source has not been compiled, elaborated, or simulated. It is an implementation snapshot for Xcelium validation—not a verified sign-off result. See `INTERNAL_CHECKER_README.md` for checker details and limitations.

## Implemented in this snapshot

- Added `rtl/usb_internal_if.sv`, a passive observation interface with a rising-edge clocking block for pre-update SIE/FIFO event capture. The UVM checker consumes those captured events after the edge, avoiding the driver's same-edge `sie_valid` deassertion race.
- Added `env/usb_phy_internal_checker.sv` and instantiated it in the existing `usb_phy_env`.
- Added TX reference checks for FIFO push/pop ordering and metadata, the SIE-to-PISO SYNC/payload bit stream, USB bit stuffing, NRZI encode, speed-specific J/K mapping, EOP state sequence, TX mux priority, and pad mapping.
- Added RX reference checks for the digital AFE bus-to-serial abstraction, independent DP/DM line decode, SYNC/EOP state recognition, NRZI decode, bit unstuffing, SIPO byte assembly, independently delayed RX controller SOP/EOP markers, and the LS/FS SE0 reset detector.
- Added a cycle-by-cycle reference model for the supplied LS/FS CDR microarchitecture: input synchronizers, deglitch, clock enable, 40-sample history, TED, loop filter, NCO, sampler registers, and lock FSM.
- Added an explicit HS RX integration failure when the receiver is enabled but the top-level does not provide the HS sample-valid path. The existing CDR is documented as LS/FS; the HS receive datapath must be provided separately and connected. The checker does not claim the LS/FS CDR itself is the HS receiver.
- Added per-block PASS / FAIL / NOT TESTED reporting. The full-path test enables strict per-speed gating. An observed mismatch raises UVM_ERROR; any mandatory block with no checks or errors prevents full-path PASS.
- Kept LS, FS, and HS in the regression matrix. The regression continues after individual run failures and returns a failing shell status when any run fails.
- Updated the docs with the new checker hierarchy and current limitations.

## Remaining verification work

1. Compile and elaborate with the project's supported Cadence Xcelium/UVM version. Fix syntax, hierarchy, interface, and scheduling issues revealed by the actual compiler.
2. Run focused LS, FS, and HS tests and examine the per-block check counts and first mismatch. Validate the rising-edge capture / falling-edge compare convention against the Xcelium scheduling and the clocking blocks used by the drivers.
3. Debug checker timing or DUT mismatches from the first failing stage. Do not add waivers or source expected data from the same DUT output being checked.
4. The CDR cycle model is microarchitecture-specific and needs Xcelium validation against the exact parameter values. It is not yet an external timestamp/tolerance compliance measurement.
5. The digital AFE check is not an electrical analog model. Eye, jitter, slew, common-mode, receiver threshold, and electrical compliance are not proven.
6. The present 1240-clock reset stimulus is only a roughly 2.58-us LS/FS detector-threshold exercise, not a full-duration USB bus-reset protocol test. Add a dedicated long-duration reset sequence. HS reset/chirp/termination switching remains not tested.
7. The supplied `phy_top` routes RX `sample_valid` from the CDR recovered strobe. Its CDR disables its recovery path at HS. HS RX is therefore expected to fail until a valid HS receiver/sample path is connected at the top-level boundary.
8. Add regression aggregation, assertion-result extraction, and simulator-exported coverage merging before claiming multi-seed regression sign-off. The UVM report is only a per-simulation snapshot.

## Commands for a licensed Xcelium environment

From `sim/`:

```sh
make compile
make run TEST=usb_phy_full_path_test USB_SPEED=0 SEED=11
make run TEST=usb_phy_full_path_test USB_SPEED=1 SEED=11
make run TEST=usb_phy_full_path_test USB_SPEED=2 SEED=11
make run TEST=usb_phy_cdr_test USB_SPEED=0 SEED=11
make run TEST=usb_phy_cdr_test USB_SPEED=1 SEED=11
make regression SEEDS="11 22 33"
```

`USB_SPEED=0/1/2` selects LS/FS/HS. Each full-path speed run enables strict per-run internal-block evidence. The HS run must exercise and check the high-speed receive interface; absent required HS sampling is a failure, not a skip. `make -n compile` and `make -n regression SEEDS="11 22"` only print commands and do not validate HDL.

All logs are placed under `sim/logs/`. Inspect `UVM_ERROR`, `UVM_FATAL`, the `USB_VERIFY` block report, packet comparisons, pending queues, and coverage sample counts. A clean compile or a passing focused test is not overall USB 2.0 PHY sign-off.
