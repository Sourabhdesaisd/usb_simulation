// Passive testbench-only observation interface.
// This interface does not drive or modify any DUT signal.
interface usb_internal_if(input logic clk);
  logic rst_n;
  logic [1:0] speed;

  // SIE handshake / TX source
  logic [7:0] sie_data;
  logic sie_valid, sie_ready, sie_sop, sie_eop, sof_packet;

  // TX bit timing and FIFO
  logic bit_tick;
  logic [7:0] fifo_data;
  logic fifo_valid, fifo_sop, fifo_eop, fifo_pop, fifo_full, fifo_empty;

  // TX PISO
  logic serial_out, serial_valid, serial_sop, serial_last;
  logic tx_busy, tx_underrun;

  // TX bit stuffer
  logic stuff_ready;
  logic stuffed_bit, stuffed_valid, stuffed_sop, stuffed_last;

  // TX NRZI / line conversion
  logic nrzi_bit, nrzi_valid, nrzi_last;
  logic [1:0] data_line_state;
  logic data_line_valid;

  // TX EOP and final mux
  logic eop_start, eop_valid, eop_done, eop_busy;
  logic [1:0] eop_line_state;
  logic [1:0] tx_line_state;
  logic tx_valid, dp, dm;

  // RX input from the CDR / line state detector
  logic d_plus, d_minus, sample_valid;
  logic line_j, line_k, line_se0, line_se1;
  logic sop_det, eop_det, sync_error, sync_search_en;
  logic sym_bit, sym_valid;

  // RX controller alignment / framing controls
  logic dec_sop, dec_eop, unst_sop, unst_eop, sipo_clear;
  logic rx_pkt_active, rx_drain, rx_sop_eff, rx_eop_eff;
  logic rx_sop_d1, rx_sop_d2, rx_eop_d1, rx_eop_d2;
  logic rx_fin;

  // RX NRZI decoder
  logic nrzi_dec_out, dec_valid;

  // RX bit unstuffer
  logic unst_bit, unst_valid, stuff_err;

  // RX SIPO
  logic [7:0] sipo_data;
  logic sipo_valid, sipo_busy;
  logic [2:0] sipo_bit_count;

  // RX public interface/status
  logic [7:0] DataOut;
  logic RxValid, RxActive, RxError;
  logic [1:0] LineState;
  logic rx_sop, rx_eop;
  logic rx_stuff_err, rx_align_err, rx_line_err, rx_sync_err, rx_bus_reset;
  logic bus_reset_internal;

  // CDR input and synchronization/deglitch observation
  logic analog_enable, rx_serial;
  logic afe_dp, afe_dm, bus_contention;
  logic afe_se0_serial, afe_se1_serial;
  logic rx_sync, rx_s, d_p_sync, d_n_sync, cdr_se0, cdr_se1, cdr_idle;

  // CDR oversampler
  logic [39:0] sample_shift, sample_window;
  logic rx_s_d;

  // CDR timing recovery / NCO / sampler / lock FSM
  logic edge_w, ted_valid;
  logic signed [5:0] ted_value;
  logic [23:0] ted_phase_value;
  logic signed [23:0] ted_error;
  logic ted_edge_q, ted_bit_center_tick, ted_phase_msb_d;
  logic [31:0] ted_phase_acc;
  logic signed [17:0] loop_delta, p_term, i_delta, i_state;
  logic cdr_acc_reset, cdr_fsm_acc_reset, cdr_loop_reset, cdr_gain_sel, cdr_lf_valid;
  logic [23:0] phase, step_eff;
  logic [5:0] phase_idx;
  logic phase_frac, bit_strobe, sample_tap;
  logic recovered_data, rx_bit_valid, recovered_bit_clk;
  logic locked;
  logic [5:0] quality;
  logic [1:0] cdr_fsm_state;
  logic cdr_ce, cdr_en_eff;

  // Checker totals exported for testbench/report integration.
  int unsigned tx_piso_checks;
  int unsigned tx_stuff_checks;
  int unsigned tx_nrzi_checks;
  int unsigned tx_line_checks;
  int unsigned tx_eop_checks;
  int unsigned rx_line_checks;
  int unsigned rx_sync_eop_checks;
  int unsigned rx_reset_checks;
  int unsigned rx_nrzi_checks;
  int unsigned rx_unstuff_checks;
  int unsigned rx_sipo_checks;
  int unsigned rx_ctrl_checks;
  int unsigned cdr_oversample_checks;
  int unsigned cdr_phase_checks;
  int unsigned internal_error_count;
  int unsigned tx_piso_errors, tx_stuff_errors, tx_nrzi_errors;
  int unsigned tx_line_errors, tx_eop_errors;
  int unsigned rx_line_errors, rx_sync_eop_errors, rx_nrzi_errors, rx_unstuff_errors;
  int unsigned rx_sipo_errors, rx_ctrl_errors, rx_reset_errors;
  int unsigned cdr_errors;
  int unsigned tx_fifo_checks, tx_fifo_errors;
  int unsigned rx_analog_checks, rx_analog_errors;

  // Capture synchronous source handshakes before DUT nonblocking updates and
  // before the UVM driver deasserts valid on the same active clock edge.
  // The checker consumes these sampled values at the following negedge, where
  // the post-edge FIFO/datapath outputs have settled.
  clocking cb_ref @(posedge clk);
    default input #1step;
    input rst_n, speed;
    input sie_data, sie_valid, sie_ready, sie_sop, sie_eop, sof_packet;
    input fifo_valid, fifo_pop;

    // Raw analog inputs and RX reset-detector boundary. These are sampled
    // before the active edge so the reference model consumes the same values
    // that the DUT sequential blocks sample on that edge.
    input rx_serial, afe_dp, afe_dm;
    input d_plus, d_minus, sample_valid, bus_reset_internal;
    input line_j, line_k, line_se0, line_se1;

    // CDR outputs sampled at the same pre-edge observation point. The
    // internal reference model advances these values after comparison to
    // predict the state seen at the next clocking event.
    input analog_enable;
    input rx_sync, rx_s, d_p_sync, d_n_sync;
    input cdr_se0, cdr_se1, cdr_idle;
    input sample_shift, sample_window, rx_s_d;
    input edge_w, ted_valid, ted_value, ted_phase_value, ted_error;
    input ted_edge_q, ted_bit_center_tick, ted_phase_msb_d, ted_phase_acc;
    input loop_delta, p_term, i_delta, i_state;
    input cdr_acc_reset, cdr_fsm_acc_reset, cdr_loop_reset;
    input cdr_gain_sel, cdr_lf_valid;
    input phase, step_eff, phase_idx, phase_frac, bit_strobe, sample_tap;
    input recovered_data, rx_bit_valid, recovered_bit_clk;
    input locked, quality, cdr_fsm_state, cdr_ce, cdr_en_eff;
  endclocking
endinterface
