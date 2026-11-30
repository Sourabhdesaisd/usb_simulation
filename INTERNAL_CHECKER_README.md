# USB 2.0 PHY internal reference checker

## Purpose

`usb_phy_internal_checker` adds passive, stage-level observations to the existing UVM environment. It does not replace the existing agents, USB peer, TX wire oracle, byte scoreboard, or coverage model. It does not drive DUT inputs and does not modify DUT functional RTL.

The intent is to make a stage failure visible at the first relevant boundary, while retaining the external USB 2.0 packet checks. The USB 2.0 protocol behavior remains the acceptance target. A checker derived from a particular RTL microarchitecture is an additional implementation-consistency check; it is not, by itself, proof that the microarchitecture implements the USB 2.0 specification correctly.

## Files and connectivity

| File | Responsibility |
|---|---|
| `rtl/usb_internal_if.sv` | Testbench-only passive observation interface and checker counters |
| `env/top_tb.sv` | Hierarchical assignments from `dut.dut_tx`, `dut.dut_rx`, and `dut.dut_cdr` into the passive interface |
| `env/usb_phy_internal_checker.sv` | Independent reference models and mismatch reporting |
| `env/usb_phy_env.sv` | Creates the checker when the scoreboard is enabled |
| `env/usb_phy_scb.sv` | Reports per-block PASS / FAIL / NOT TESTED and applies strict full-path sign-off gating |
| `test/usb_phy_full_path_test.sv` | Enables strict per-speed block coverage checks for the full-path scenario |
| `sim/filelist.f` | Compiles the passive interface before the UVM package |

The checker uses a clocking-block snapshot and a falling-edge processing point. `usb_internal_if.cb_ref` captures accepted SIE handshakes, raw AFE inputs, the RX reset-detector boundary, and the CDR inputs/outputs at the rising edge with `#1step` sampling. The CDR model compares these pre-edge snapshots against reference state representing the same pre-edge cycle, then advances its model once using the values sampled for that edge. This avoids comparing post-NBA CDR outputs against a pre-edge reference state. TX and the non-CDR RX datapath checks still consume the appropriate observed values at the following falling edge. The actual scheduling must still be confirmed with the target Xcelium version.

## TX checks

- **TX FIFO / holding register:** Models accepted SIE handshakes in a reference queue. Checks `fifo_valid`, `fifo_empty`, `fifo_full`, `sie_ready`, FIFO head data, SOP/EOP metadata, and illegal empty pops.
- **PISO:** Builds the expected SYNC and payload bit stream from accepted SIE bytes. It checks LS/FS 8-bit SYNC, HS 32-bit SYNC, LSB-first byte serialization, and SOP tagging.
- **Bit stuffer:** Independently counts consecutive ones, inserts a zero after six ones, checks `bit_in_ready`, data, valid, SOP, and last-tag movement.
- **NRZI encoder:** Checks zero-toggle / one-hold behavior and validity/last propagation.
- **EOP generator:** Checks the LS/FS SE0-SE0-J sequence and the HS 8-symbol / SOF 40-symbol EOP state progression, polarity, busy, valid, and done.
- **Line converter / mux / pads:** Checks speed-correct J/K polarity, EOP priority, idle behavior, TX-valid, and DP/DM mapping.

The PISO source oracle is created from SIE accepted bytes. The separate TX wire oracle remains enabled and provides an additional packet-level line-symbol and duration check.

## RX checks

- **AFE boundary model:** Checks the testbench's differential-bus-to-serial abstraction against the resolved DP/DM lines and contention indication. This validates the BFM boundary model; it is not a transistor-level analog AFE model.
- **Line-state detector:** Independently decodes J, K, SE0, and SE1 from the sampled DP/DM values with LS polarity inversion.
- **SYNC/EOP detector:** Independently tracks SYNC matching, FS/LS SE0-to-J EOP, HS repeated-symbol EOP, SYNC error, and HS holdoff. Its expected line decode is based on DP/DM, not the DUT line-state outputs.
- **NRZI decoder:** Checks SYNC reference initialization and subsequent NRZI data bits/valid.
- **Bit unstuffer:** Checks removal of the zero after six ones and the illegal seventh-one indication.
- **SIPO:** Reconstructs bytes LSB first and checks output byte, valid, busy, and bit count.
- **RX controller:** Checks search enable, an independent sequential one-/two-cycle SOP/EOP delay reference, decoder/unstuffer/SIPO control alignment, and that output SOP/EOP markers are not asserted without a valid byte. It does not yet model every sticky error, drain transition, and one-byte holding-register data/tag case; those remain additional controller-level verification work.
- **Reset detector:** Checks the LS/FS continuous-SE0 detection threshold at 480 MHz (1200 system clocks for the RTL's 2.5-us TDETRST threshold), using the pre-edge D+/D- and bus_reset snapshot sampled by the detector itself. The current 1240-clock stimulus is only a threshold smoke test; it is about 2.58 us and is not the full host-driven USB reset interval. A separate long-duration reset sequence is required to verify protocol reset timing. The existing reset detector is an LS/FS block. In HS, this internal LS/FS reset check is deliberately NOT TESTED; HS reset detection requires the separate 3.0–3.125-ms idle/FS-termination transition and chirp behavior, which must be verified independently. Strict full-path sign-off therefore cannot pass HS based only on this LS/FS counter.

The existing peer-to-scoreboard byte and status comparisons continue to check the top-level RX result. The internal SIPO reference consumes the independently checked unstuffer boundary; a failure in an upstream stage is reported separately.

## CDR checks

The CDR reference model checks the LS/FS 40-sample digital CDR architecture, including:

- two-flop synchronizer behavior and deglitch filtering;
- LS clock-enable cadence and FS full-rate enable;
- 40-sample history and sample-window registration;
- edge detection, captured phase, signed TED error/value, TED valid and center tick;
- proportional/integral terms, saturation, integrator state and loop delta;
- NCO step clamp, phase accumulation, carry/strobe, phase index and fraction;
- sampler tap, registered recovered data and recovered-bit-valid;
- acquire/track/loss FSM state and its lock/reset/gain outputs.

These cycle-reference checks are deliberately tied to the supplied CDR block's parameterized microarchitecture. They are diagnostic internal checks and must be paired with independent external bit timing / packet checks. Any mismatch raises `UVM_ERROR`.

### HS receive integration

The supplied `usb2_cdr_top` documents itself as an LS/FS CDR and disables its `en_eff` in HS mode. A USB 2.0 high-speed receiver still needs a valid HS receive sample path at the PHY-to-RX boundary. The top-level currently connects the RX `sample_valid` input to `dut.recovered_bit_clk`; therefore, when HS receiver operation is enabled but no HS sample-valid pulse is produced, the checker raises `CDR_HS_RX` as a DUT integration failure. This is not an HS waiver. A future HS front-end may be a separate block, but it must be connected and independently verified rather than silently bypassed.

## Result semantics

The scoreboard prints each block as:

- `PASS`: at least one check was exercised and no mismatch was observed.
- `FAIL`: at least one mismatch was observed.
- `NOT TESTED`: no check event occurred for that block in the run.

Any observed internal mismatch is a `UVM_ERROR`, including in focused tests. `usb_phy_full_path_test` enables `strict_signoff`; in that mode, any required block with zero checks or nonzero errors prints `OVERALL RESULT: FAIL` and raises `USB_SIGNOFF`. A PASS applies only to the exercised single-speed full-path scenario; it is not an aggregate regression pass or protocol certification.

## Important limitations / required validation

1. This update has not been compiled or simulated in this environment because no SystemVerilog simulator or compiler is installed. Hierarchical references, UVM integration, procedural scheduling, and cycle offsets must be validated with the project's supported Cadence Xcelium version.
2. The exact cycle-by-cycle CDR reference must be reviewed against the selected RTL parameter overrides and then checked in simulation. The checker intentionally reports mismatches rather than adding timing waivers.
3. The AFE is a digital bus-to-serial abstraction, not an electrical analog receiver model. Eye, jitter, slew, common-mode, receiver-threshold, and analog tolerance compliance are not established by this checker.
4. The full USB reset protocol duration is not covered by the current 1240-clock threshold stimulus. Add a dedicated long-duration reset sequence and verify reset release/recovery. HS reset/chirp/termination switching is also not implemented in this checker.
5. HS RX must be provided by the proper high-speed receive front-end/sample path. If it is absent, the HS full-path scenario must fail. The checker does not invent an alternate HS path or modify the DUT.
6. Passing this checker does not replace protocol-level USB 2.0 test coverage, formal assertions, CDC analysis, electrical compliance, or sign-off review.

## How to run

From `sim/` in a licensed Xcelium environment:

```sh
make compile
make run TEST=usb_phy_full_path_test USB_SPEED=0 SEED=11
make run TEST=usb_phy_full_path_test USB_SPEED=1 SEED=11
make run TEST=usb_phy_full_path_test USB_SPEED=2 SEED=11
make regression SEEDS="11 22 33"
```

A failure is expected until actual DUT defects or checker timing/model issues are debugged. In HS, reset/chirp behavior is a required separate check and is not covered by the LS/FS reset counter. Do not suppress a required USB 2.0 check just to make an existing RTL implementation pass.

## Xcelium LS divider sampling correction

The LS CDR clock enable is a combinational decode of `ce_cnt`, while the UVM
checker samples at the falling edge and the testbench releases reset on a
falling edge. At the first falling-edge sample after reset release, the most
recent rising edge may still have sampled reset low. The checker therefore
uses `cb_ref.rst_n` to determine whether that most recent rising edge reset the
LS divider and aligns the first reference count accordingly. This prevents a
one-system-clock phase error in the independent `ce` model. The checker report
also prints per-block mismatch totals so the next simulation distinguishes a
CDR-only problem from TX/RX checker issues.

## Checker diagnostic corrections (30 Nov 2026)

- The SIPO reference model now forms the expected completed byte from the
  pre-shift reference register, matching the RTL's nonblocking assignment
  semantics. Previously the reference shifted first and then used the shifted
  value to construct the output byte, duplicating the incoming bit.
- The CDR phase-index range check now runs only when a recovered-bit strobe and
  clock enable cause the sampler to consume a tap. Intermediate NCO phase
  values 40..63 are not, by themselves, invalid samples; the sampler input is
  only functionally consumed on the bit strobe.
- The checker reports the first mismatch for each unique check ID and retains
  full cumulative mismatch totals. This prevents repeated errors from one
  checker from hiding first-failure diagnostics from other blocks.

These are checker corrections, not DUT RTL changes. They still require a new
Xcelium compile/run. Any remaining `CDR_*`, `RX_SIPO`, or `RX_RESET` failures
must be treated as unresolved until their first-failure messages are reviewed.


## CDR/reset checker sample alignment correction (30 Nov 2026)

- The original checker compared live post-edge CDR outputs at the falling edge with reference state that was advanced from pre-edge inputs. That mixed observation domains and caused transition-related false mismatches across the synchronizer, deglitch, TED, loop filter, NCO, sampler, and FSM.
- `cb_ref` now samples the CDR outputs and RX reset-detector inputs with `#1step` at the rising edge. The reference model compares the same pre-edge cycle, then advances its state once for the next sample.
- LS `ce_cnt` reference state now represents the pre-edge divider count. CE-controlled reference models use that pre-edge decode, not the post-edge decode.
- The reset detector reference now consumes the same pre-edge `d_plus/d_minus` that its sequential counter consumes.
- The top-level AFE abstraction now suppresses `analog_enable` while the DUT drives `tx_valid`, preventing the DUT's own TX waveform from being decoded as peer RX traffic. This is an AFE/testbench integration behavior, not a DUT RTL waiver.

These are scheduling and AFE-model corrections. They have not been compiled or simulated in this environment and must be validated with Xcelium 20.09 before treating any block as passing.


### Follow-up sequential-reset alignment (30 Nov 2026)

- On a reset edge, the deglitch register and oversampler both sample their own pre-edge inputs. The deglitch register loads the old synchronizer FF1, while the oversampler loads the old deglitch output. The independent reset model now preserves that old deglitch value for the oversampler instead of incorrectly loading the newly predicted deglitch value. Startup oversampler comparisons remain unarmed until that independently modeled value is known.
- The LS/FS reset-detector model now raises its expected registered output after the reference counter advances from 1199 to 1200. Since the checker compares a `#1step` pre-edge snapshot, this matches the RTL's nonblocking registered-output timing.
- The external AFE squelches the local receiver during DUT TX. Peer RX traffic remains enabled when the DUT is not transmitting.

These changes preserve strict checking; they do not mask a mismatch by changing the expected USB behavior. A new Xcelium run is required to confirm the model against the actual simulation scheduler.
