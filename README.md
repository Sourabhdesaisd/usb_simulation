> **Work in progress:** This snapshot has not been compiled or simulated and does not satisfy the requested complete verification acceptance criteria. Read [INCREMENTAL_UPDATE.md](INCREMENTAL_UPDATE.md) and [VERIFICATION_MATRIX.md](VERIFICATION_MATRIX.md) first.

# USB 2.0 PHY UVM environment

This project retains the attached UART bench's folder structure. `apb_agent/` contains the USB SIE byte agent (the PHY has no APB port); `serial_agent/` contains the active USB line peer, `env/` contains top, scoreboard, wire oracle and coverage, `rtl/` contains supplied DUT plus interfaces, `test/` contains directed tests, `test_pkg/` contains the UVM package, and `sim/` contains Xcelium commands.

The peer drives received SYNC/NRZI/stuffed payload/EOP through the resolved D+/D- analog front-end pins and separately listens to DUT TX pins. The TX oracle constructs symbols from accepted SIE handshakes, compares line symbols and duration, decodes bytes independently, then the scoreboard compares bytes and packet tags. On RX, expected bytes are published by the peer before it drives SYNC; the scoreboard checks actual DataOut and SOP/EOP and status events. See `SLAVE_MODEL_README.md` and `TESTPLAN.md`.

Read `ANALYSIS.md` for the full port contract, UART files excluded, design mismatches, AFE assumptions and implemented scope. Run from `sim/` with Cadence Xcelium and a UVM 1.2 compatible library (`make compile`, `make regression`). No suitable simulator is installed here: all test results remain Pending. The peer emits and checks LS/FS/HS line traffic. RX/CDR at every required speed is mandatory; RTL failures must be reported, not waived. The run scripts require this source tree layout.

## Transaction logs

Default `UVM_MEDIUM` verbosity prints `USB_PEER_PACKET` / `USB_PEER_DATA` for intended device data, `USB_RX_EXPECT` for the queued receive oracle, `USB_TX_SIE` for bytes accepted by the PHY transmitter, and `USB_SLAVE_SENT` for bytes scheduled by the peer. `USB_TX_COMPARE` and `USB_RX_COMPARE` print every expected and actual byte with `MATCH` or `MISMATCH`, speed, SOP and EOP. `USB_RX_UNSCORED` labels fault stimulus for which no expected byte was supplied. `USB_RX_STATUS` prints observed flags and configured error expectations. `USB_TX_WIRE` reports packet-level timing and line-symbol match results; symbol mismatches also produce `UVM_ERROR` with the symbol index and expected/actual D+/D− levels. Logs are event-based, so there is no per-system-clock message flood. In `sim/`, use `make run TEST=usb_phy_full_path_test USB_SPEED=1 UVM_VERBOSITY=UVM_MEDIUM`; inspect `logs/*.log` and search for `USB_TX_COMPARE|USB_RX_COMPARE|MISMATCH|UVM_ERROR`. No simulator was available here, so these messages have not yet been observed in a run.


## Specification-directed internal checking

The UVM testbench exercises LS, FS and HS without adding RTL-based test skips. Passive internal observations and independent TX/RX/CDR reference checks are connected through `usb_internal_if`; the scoreboard reports each block as PASS, FAIL or NOT TESTED. The full-path test enables strict per-speed sign-off gating. In HS mode the LS/FS CDR block is not treated as the HS receive implementation: the top-level must provide a separate valid HS receive sample path, otherwise the HS integration checker reports a DUT failure. The LS/FS SE0 reset counter is also not treated as HS reset verification; HS reset/chirp behavior remains a separate required check and prevents strict HS sign-off until verified. See `INTERNAL_CHECKER_README.md` and `SPEC_DIRECTED_UPDATE.md`. No DUT functional RTL was changed. The current tree has not been compiled or simulated here.


### Latest internal-checker timing correction

The passive observation interface now captures CDR and reset-detector values at the rising edge with `#1step`. Their independent reference models compare against the same pre-edge state and then advance once per sampled edge. The external AFE model also disables the receive path during local DUT transmit (`analog_enable_req && !tx_valid`) to prevent self-reception. No functional DUT RTL is changed. Xcelium compile and simulation are still required to validate these changes.


### Latest reset-model correction

The CDR reset reference now models the deglitch and oversampler registers independently using their own pre-edge inputs. The LS/FS bus-reset reference also aligns the registered output threshold with the pre-edge clocking-block snapshot. The AFE receive enable is suppressed during local DUT transmit to avoid scoring self-echo as peer traffic. These changes are not yet Xcelium-validated.

### Latest CDR block-boundary reference update

The latest update separates CDR reference models at their actual block interfaces and fixes the RX line-state check to use one coherent rising-edge snapshot for both input and output values. The motivation, block input contracts, and validation limits are documented in [CDR_MODULAR_REFERENCE_UPDATE.md](CDR_MODULAR_REFERENCE_UPDATE.md). This is a source-level checker correction only; it still requires Xcelium compile and simulation before its results can be trusted.
