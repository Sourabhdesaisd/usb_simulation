# CDR modular reference-checker update

## Input run analyzed

The supplied LS run (`USB_SPEED=0`, `SEED=11`) compiled and elaborated successfully. Its external packet scoreboard reported 34/34 byte check events passed. The internal checker reported 45,734 mismatches:

- CDR loop filter: 7,684
- CDR NCO: 23,147
- CDR sampler: 1,327
- CDR TED: 13,568
- RX line-state checker: 8

The previous CDR reference implementation chained its local expected state across the complete CDR path. A timing/phase mismatch in one reference stage could consequently appear as additional failures in downstream stages. The reported mismatch count therefore did not prove that every affected DUT block was independently wrong.

## Changes in this update

### RX line-state checker

The previous checker mixed D+/D- values captured by the rising-edge clocking block with live D+/D- and line-state values read later at the falling edge. This update adds line-state outputs to the same `cb_ref` snapshot and compares the complete input/output tuple from one sampling instant.

### CDR checker boundaries

The CDR reference models now use each block's actual sampled inputs as its local stimulus:

- Synchronizer: raw `rx_serial`, `afe_dp`, and `afe_dm` inputs.
- Deglitch: sampled `rx_sync` input.
- Oversampler: sampled `rx_s` and `cdr_ce` inputs.
- TED: sampled `rx_s`, `rx_s_d`, `phase`, and `cdr_ce` inputs.
- Loop filter: sampled `ted_value`, `cdr_gain_sel`, `cdr_lf_valid`, `cdr_loop_reset`, `speed`, and `cdr_ce` inputs.
- NCO: sampled `loop_delta`, `cdr_acc_reset`, `speed`, and `cdr_ce` inputs.
- Sampler: sampled `sample_window`, `phase_idx`, `phase_frac`, `bit_strobe`, and `cdr_ce` inputs.
- Lock FSM: sampled TED outputs, line qualifiers, enable, and `cdr_ce` inputs.

This is a block-boundary checking approach. Each block's output is checked against an independent reference driven by that block's sampled inputs. An upstream mismatch remains visible at its own block boundary without automatically multiplying into unrelated downstream mismatches.

## Files changed

- `env/usb_phy_internal_checker.sv`
- `rtl/usb_internal_if.sv` (testbench-only passive observation interface)
- `README.md`

No functional DUT RTL modules were changed. No checker was disabled and no speed-specific DUT waiver was added.

## Validation status

- ZIP integrity: checked.
- `make -n run TEST=usb_phy_full_path_test USB_SPEED=0 SEED=11`: checked.
- `make -n compile`: checked.
- SystemVerilog compile/elaboration: **not run in this environment**; Xcelium is not installed here.
- Simulation and regression: **pending**.

The next required validation is to compile and run the same LS test in the user's Xcelium 20.09 environment. Any remaining per-ID mismatch must be reviewed against the DUT block equations and timing before sign-off. The project must not be described as passing until those runs complete.
