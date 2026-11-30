# USB PHY UVM checker debug fix — 30 Nov 2026

## Source of the latest reported failures

The supplied run compiled and elaborated successfully. Its final report showed:

- TX internal checks: zero mismatches.
- RX analog/line/SYNC/NRZI/unstuffer/controller checks: zero mismatches.
- RX SIPO: 45,415 mismatches.
- RX reset detector: one mismatch.
- CDR: 686,567 mismatches.
- External TX/RX packet scoreboard: PASS for this LS scenario (34/34 RX byte checks).

The log's first 40 UVM errors were all `CDR_NCO` range reports. That global suppression hid the first mismatch messages from the other failing checker IDs.

## Corrections in this update

1. `env/usb_phy_internal_checker.sv` — fixed the SIPO expected-byte construction. The reference now forms the 8th-bit output using the pre-shift register value, then advances the reference shift register, matching the RTL's nonblocking assignments.
2. The CDR tap-range check now runs only when the NCO bit strobe and clock enable cause the sampler to consume a tap. Intermediate phase values do not by themselves constitute a sample event.
3. Error reporting now logs the first failure for each unique checker ID and retains cumulative mismatch counts. The report phase prints count and first message per failing ID.

No DUT RTL has been modified. No failing checker has been disabled, and the full-path sign-off gate remains strict.

## Validate in Xcelium 20.09

From `sim/`:

```sh
make run TEST=usb_phy_full_path_test USB_SPEED=0 SEED=11
```

Review the first failure per `CDR_*`, `RX_SIPO`, and `RX_RESET` ID plus the per-ID mismatch counts near the end of the log. These corrections have not been simulated in this environment; a clean Xcelium compile/run is still required before accepting them.
