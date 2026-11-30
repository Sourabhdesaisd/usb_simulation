# Run with Xcelium

Requires Cadence Xcelium `xrun` with SystemVerilog, UVM 1.2-compatible support, and functional coverage. Run commands from `sim/`:

```sh
make compile
make run TEST=usb_phy_full_path_test USB_SPEED=0 SEED=11
make run TEST=usb_phy_full_path_test USB_SPEED=1 SEED=11
make run TEST=usb_phy_full_path_test USB_SPEED=2 SEED=11
make run TEST=usb_phy_hs_peer_test USB_SPEED=2 SEED=11
make run TEST=usb_phy_fault_test USB_SPEED=0 FAULT=2 SEED=11
make run TEST=usb_phy_reset_test USB_SPEED=1 RESET_CASE=2 SEED=11
make regression SEEDS="101 202 303"
```

`USB_SPEED=0/1/2` selects LS/FS/HS. The HS peer test checks HS line traffic, TX decode, peer symbols, and bus ownership. It is **not** a substitute for DUT HS RX validation. `usb_phy_full_path_test` exercises RX at all three speeds and enables strict per-run internal checker gating. If HS RX does not provide the required sample-valid behavior, the test must fail.

`FAULT=1/2/3/4` selects the supported fault injection modes. `RESET_CASE=0/1/2` selects the corresponding reset scenario. Check the test's sequence implementation before assuming every fault/reset parameter is applicable to every speed; do not treat an unexercised required case as PASS.

## Internal checker

`rtl/usb_internal_if.sv` passively observes the actual TX, RX, and CDR hierarchy. A rising-edge clocking block captures accepted SIE/FIFO events before driver outputs are deasserted; `usb_phy_internal_checker` compares the settled datapath on the following falling edge. The checker is instantiated by the existing environment and reports per-block PASS / FAIL / NOT TESTED. Full-path strict checking prevents PASS when a required block has no checks or any mismatch.

The implemented checks and boundaries are described in `../INTERNAL_CHECKER_README.md`. The LS/FS CDR arithmetic reference is specific to the supplied CDR microarchitecture. The HS CDR block is not treated as the HS receiver; a separate valid HS sampling path is required at the RX boundary, and its absence is a DUT failure. The AFE is currently a digital DP/DM-to-serial abstraction, not an electrical analog receiver model.

## Regression behavior

The `regression` target launches the configured test/speed/fault/reset matrix for each seed in `SEEDS` (or `SEED` when `SEEDS` is omitted), writes separate log files, continues after individual failures, and exits nonzero if any run fails. `-exitstatus` is enabled and coverage collection is requested with `-coverage all`. `make -n regression` prints the command matrix only; it does not compile or execute anything.

## Evidence and debug

Inspect `logs/*.log` for `UVM_ERROR`, `UVM_FATAL`, `USB_VERIFY`, `USB_INT_CHK`, `USB_TX_COMPARE`, `USB_RX_COMPARE`, `USB_TX_WIRE`, and coverage sample counters. First classify the earliest failing block, then determine whether the cause is a DUT mismatch, an incorrect expected model, an interface timing issue, or a testbench scheduling race. Do not suppress a required USB 2.0 check merely to make an existing RTL implementation pass.

A report applies to one simulation and one speed. It is not a merged multi-seed result, an assertion summary, electrical compliance, or protocol certification. A simulator/compiler was unavailable when this update was prepared; compile, elaboration, scheduling, and behavioral results remain unverified until run in the licensed Xcelium environment.

The filelist uses paths relative to this source tree. Do not compile another copy of modules with the same names; replace the supplied DUT source files in `filelist.f` with the production revision when required.
