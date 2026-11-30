// Independent, passive internal-path checker for the supplied USB PHY RTL.
// The checker samples only. It never drives DUT pins and never changes DUT RTL.
class usb_phy_internal_checker extends uvm_component;
  `uvm_component_utils(usb_phy_internal_checker)

  virtual usb_internal_if vif;

  int unsigned error_count;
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
  int unsigned tx_piso_errors, tx_stuff_errors, tx_nrzi_errors;
  int unsigned tx_line_errors, tx_eop_errors;
  int unsigned rx_line_errors, rx_sync_eop_errors, rx_nrzi_errors, rx_unstuff_errors;
  int unsigned rx_sipo_errors, rx_ctrl_errors, rx_reset_errors;
  int unsigned cdr_errors;
  int unsigned tx_fifo_checks, tx_fifo_errors;
  int unsigned rx_analog_checks, rx_analog_errors;

  // Keep per-check-ID diagnostics. The first message for each ID is reported
  // once, while every mismatch is still counted. This prevents one repetitive
  // CDR assertion from hiding the first failure in RX/TX or another CDR block.
  int unsigned error_count_by_id[string];
  string first_error_by_id[string];
  bit error_reported_by_id[string];

  // Independent PISO model built from SIE handshakes.
  typedef struct packed {
    bit [7:0] data;
    bit sop;
    bit eop;
  } tx_fifo_item_t;
  tx_fifo_item_t tx_fifo_model[$];
  bit expected_piso_bits[$];
  bit expected_piso_sop[$];

  // Rising-edge clocking-block snapshot. Raw SIE signals are not reliable at
  // negedge because phy_driver may already have deasserted valid after a
  // successful posedge handshake.
  bit pending_sie_hs;
  bit [7:0] pending_sie_data;
  bit pending_sie_sop, pending_sie_eop;
  bit pending_fifo_pop;

  // TX bit-stuffer reference state.
  int unsigned tx_ones_count;
  bit tx_last_held;

  // TX NRZI reference state and next registered outputs.
  bit tx_nrzi_state;
  bit exp_tx_nrzi_bit;
  bit exp_tx_nrzi_valid;
  bit exp_tx_nrzi_last;

  // EOP reference FSM: 0=IDLE, 1=SE0_1, 2=SE0_2, 3=FS_J, 4=HS_EOP.
  int unsigned tx_eop_state;
  int unsigned tx_eop_count;
  int unsigned tx_eop_length;
  bit tx_eop_force_k;

  // RX NRZI decoder reference state / registered output.
  bit rx_nrzi_active;
  bit rx_nrzi_prev;
  bit exp_rx_nrzi_data;
  bit exp_rx_nrzi_valid;

  // RX bit-unstuffer reference state / registered output.
  int unsigned rx_ones_count;
  bit exp_rx_unstuff_bit;
  bit exp_rx_unstuff_valid;
  bit exp_rx_stuff_error;

  // RX SIPO reference state / registered outputs.
  bit [7:0] rx_sipo_shift;
  int unsigned rx_sipo_count;
  bit [7:0] exp_rx_sipo_data;
  bit exp_rx_sipo_valid;
  bit exp_rx_sipo_busy;

  // RX reset detector reference state.
  int unsigned rx_reset_count;
  bit exp_rx_bus_reset;

  // CDR synchronizer and deglitch reference state.
  logic cdr_rx_ff0_ref, cdr_rx_ff1_ref;
  logic cdr_dp_ff0_ref, cdr_dp_ff1_ref;
  logic cdr_dn_ff0_ref, cdr_dn_ff1_ref;
  logic cdr_rx_s_ref;
  int unsigned cdr_dg_count;
  bit cdr_sync_ref_initialized;

  // CDR oversampler reference state.
  logic [39:0] cdr_shift_ref;
  logic [39:0] cdr_window_ref;
  logic cdr_rx_s_d_ref;
  bit cdr_oversample_ref_initialized;
  int unsigned cdr_ls_ce_count;
  bit cdr_hs_failure_reported;

  // Exact CDR arithmetic reference state.
  logic [23:0] cdr_phase_ref;
  bit cdr_bit_strobe_ref;
  bit cdr_recovered_data_ref;
  bit cdr_rx_bit_valid_ref;
  longint signed cdr_i_state_ref;
  longint signed cdr_p_hold_ref;
  logic [23:0] cdr_ted_phase_value_ref;
  bit cdr_ted_edge_q_ref;
  logic [31:0] cdr_ted_phase_acc_ref;
  bit cdr_ted_phase_msb_ref;
  bit cdr_ted_bit_center_ref;

  // Independent CDR lock-FSM state/counter model.
  int unsigned cdr_fsm_state_ref;
  int unsigned cdr_edge_count_ref;
  int unsigned cdr_good_count_ref;
  int unsigned cdr_bad_count_ref;
  int unsigned cdr_timeout_count_ref;
  int unsigned cdr_se0_count_ref;
  int unsigned cdr_idle_count_ref;

  // Independent packet-boundary detector state. The model consumes only the
  // resolved line-state/sample-valid interface and does not read DUT state.
  logic [5:0] rx_sync_count_ref;
  bit rx_sync_active_ref;
  int unsigned rx_sync_se0_count_ref;
  bit rx_sync_previous_valid_ref;
  bit rx_sync_previous_line_ref;
  int unsigned rx_sync_hs_repeat_count_ref;
  int unsigned rx_sync_hs_hold_ref;
  bit rx_sync_dead_ref;
  bit rx_sync_last_valid_ref;
  bit rx_sync_last_sym_ref;
  bit exp_rx_sop_det;
  bit exp_rx_eop_det;
  bit exp_rx_sync_error;

  // Independent sequential reference for the controller's SOP/EOP delay taps.
  bit rx_ctrl_sop_d1_ref, rx_ctrl_sop_d2_ref;
  bit rx_ctrl_eop_d1_ref, rx_ctrl_eop_d2_ref;

  localparam int unsigned CDR_OS = 40;
  localparam int unsigned CDR_STEP_NOM = (32'd1 << 24) / CDR_OS;
  localparam int unsigned CDR_STEP_FS_LIM = (CDR_STEP_NOM + 100) / 200;
  localparam int unsigned CDR_STEP_LS_LIM = (CDR_STEP_NOM + 25) / 50;
  localparam logic [23:0] CDR_RESET_PHASE = 24'h83333b;
  localparam logic [23:0] CDR_EDGE_REF = 24'h76666f;
  localparam logic [31:0] CDR_TED_FCW = 32'd515396076;

  function new(string name = "usb_phy_internal_checker", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(virtual usb_internal_if)::get(this, "", "vif", vif))
      `uvm_fatal("USB_INT_CHK", "usb_internal_if virtual interface was not configured")
  endfunction

  task automatic report_check_error(string id, string message);
    error_count++;
    case (id)
      "TX_FIFO": tx_fifo_errors++;
      "TX_PISO": tx_piso_errors++;
      "RX_ANALOG": rx_analog_errors++;
      "TX_STUFF": tx_stuff_errors++;
      "TX_NRZI": tx_nrzi_errors++;
      "TX_LINE", "TX_MUX", "TX_PADS": tx_line_errors++;
      "TX_EOP": tx_eop_errors++;
      "RX_LINE": rx_line_errors++;
      "RX_SYNC_EOP": rx_sync_eop_errors++;
      "RX_NRZI": rx_nrzi_errors++;
      "RX_UNSTUFF": rx_unstuff_errors++;
      "RX_SIPO": rx_sipo_errors++;
      "RX_CTRL": rx_ctrl_errors++;
      "RX_RESET": rx_reset_errors++;
      default: cdr_errors++;
    endcase
    if (error_count_by_id.exists(id))
      error_count_by_id[id]++;
    else
      error_count_by_id[id] = 1;

    if (!first_error_by_id.exists(id))
      first_error_by_id[id] = message;

    // Report the first mismatch from every unique checker ID. Repeated errors
    // remain in the counters but do not flood the log or hide other block IDs.
    if (!error_reported_by_id.exists(id)) begin
      error_reported_by_id[id] = 1'b1;
      `uvm_error(id, message)
    end
  endtask

  task automatic reset_reference_models();
    tx_fifo_model.delete();
    expected_piso_bits.delete();
    pending_sie_hs = 0;
    pending_sie_data = '0;
    pending_sie_sop = 0;
    pending_sie_eop = 0;
    pending_fifo_pop = 0;
    expected_piso_sop.delete();

    tx_ones_count = 0;
    tx_last_held = 0;
    tx_nrzi_state = 1;
    exp_tx_nrzi_bit = 1;
    exp_tx_nrzi_valid = 0;
    exp_tx_nrzi_last = 0;
    tx_eop_state = 0;
    tx_eop_count = 0;
    tx_eop_length = 8;
    tx_eop_force_k = 0;

    rx_nrzi_active = 0;
    rx_nrzi_prev = 0;
    exp_rx_nrzi_data = 0;
    exp_rx_nrzi_valid = 0;
    rx_ones_count = 0;
    exp_rx_unstuff_bit = 0;
    exp_rx_unstuff_valid = 0;
    exp_rx_stuff_error = 0;

    rx_sipo_shift = 0;
    rx_sipo_count = 0;
    exp_rx_sipo_data = 0;
    exp_rx_sipo_valid = 0;
    exp_rx_sipo_busy = 0;
    rx_reset_count = 0;
    exp_rx_bus_reset = 0;

    // CDR sub-block reference models are initialized independently in the
    // reset sampling loop. Each model consumes the actual sampled input at
    // its own block boundary, so one upstream reference error cannot cascade.
    cdr_rx_s_ref = 1'bx;
    cdr_dg_count = 0;
    cdr_shift_ref = 'x;
    cdr_window_ref = 'x;
    cdr_rx_s_d_ref = 1'bx;
    cdr_oversample_ref_initialized = 0;
    cdr_ls_ce_count = 0;
    cdr_hs_failure_reported = 0;

    cdr_phase_ref = CDR_RESET_PHASE;
    cdr_bit_strobe_ref = 0;
    cdr_recovered_data_ref = 1'b1;
    cdr_rx_bit_valid_ref = 1'b0;
    cdr_i_state_ref = 0;
    cdr_p_hold_ref = 0;
    cdr_ted_phase_value_ref = 0;
    cdr_ted_edge_q_ref = 0;
    cdr_ted_phase_acc_ref = 0;
    cdr_ted_phase_msb_ref = 0;
    cdr_ted_bit_center_ref = 0;

    cdr_fsm_state_ref = 0;
    cdr_edge_count_ref = 0;
    cdr_good_count_ref = 0;
    cdr_bad_count_ref = 0;
    cdr_timeout_count_ref = 0;
    cdr_se0_count_ref = 0;
    cdr_idle_count_ref = 0;

    rx_sync_count_ref = 0;
    rx_sync_active_ref = 0;
    rx_sync_se0_count_ref = 0;
    rx_sync_previous_valid_ref = 0;
    rx_sync_previous_line_ref = 0;
    rx_sync_hs_repeat_count_ref = 0;
    rx_sync_hs_hold_ref = 0;
    rx_sync_dead_ref = 0;
    rx_sync_last_valid_ref = 0;
    rx_sync_last_sym_ref = 0;
    exp_rx_sop_det = 0;
    exp_rx_eop_det = 0;
    exp_rx_sync_error = 0;
    rx_ctrl_sop_d1_ref = 0;
    rx_ctrl_sop_d2_ref = 0;
    rx_ctrl_eop_d1_ref = 0;
    rx_ctrl_eop_d2_ref = 0;
  endtask

  function automatic longint signed clamp_loop_value(
    input longint signed value,
    input longint signed limit_value
  );
    if (value > limit_value)
      return limit_value;
    if (value < -limit_value)
      return -limit_value;
    return value;
  endfunction

  task automatic check_tx_fifo();
    tx_fifo_item_t expected_item;
    tx_fifo_item_t incoming_item;
    bit push_now;
    bit pop_now;

    // These events were sampled immediately before the posedge. Apply them
    // in the same order as the FIFO's pointer/count update, then compare the
    // post-edge FIFO state visible at this negedge.
    push_now = pending_sie_hs;
    pop_now  = pending_fifo_pop;

    if (pop_now) begin
      if (tx_fifo_model.size() == 0)
        report_check_error("TX_FIFO", "FIFO accepted a pop while the reference queue was empty");
      else
        void'(tx_fifo_model.pop_front());
    end

    if (push_now) begin
      incoming_item.data = pending_sie_data;
      incoming_item.sop  = pending_sie_sop;
      incoming_item.eop  = pending_sie_eop;
      tx_fifo_model.push_back(incoming_item);
    end

    if (push_now || pop_now || (tx_fifo_model.size() != 0))
      tx_fifo_checks++;

    if (vif.fifo_valid !== (tx_fifo_model.size() != 0))
      report_check_error("TX_FIFO", $sformatf("FIFO valid mismatch: model_count=%0d fifo_valid=%0b", tx_fifo_model.size(), vif.fifo_valid));
    if (vif.fifo_empty !== (tx_fifo_model.size() == 0))
      report_check_error("TX_FIFO", $sformatf("FIFO empty mismatch: model_count=%0d fifo_empty=%0b", tx_fifo_model.size(), vif.fifo_empty));
    if (vif.fifo_full !== (tx_fifo_model.size() == 16))
      report_check_error("TX_FIFO", $sformatf("FIFO full mismatch: model_count=%0d fifo_full=%0b", tx_fifo_model.size(), vif.fifo_full));
    if (vif.sie_ready !== (tx_fifo_model.size() < 16))
      report_check_error("TX_FIFO", $sformatf("SIE ready mismatch: model_count=%0d sie_ready=%0b", tx_fifo_model.size(), vif.sie_ready));

    if (tx_fifo_model.size() != 0) begin
      expected_item = tx_fifo_model[0];
      if (vif.fifo_data !== expected_item.data)
        report_check_error("TX_FIFO", $sformatf("FIFO head data mismatch: expected=0x%02x observed=0x%02x", expected_item.data, vif.fifo_data));
      if (vif.fifo_sop !== expected_item.sop)
        report_check_error("TX_FIFO", "FIFO head SOP metadata mismatch");
      if (vif.fifo_eop !== expected_item.eop)
        report_check_error("TX_FIFO", "FIFO head EOP metadata mismatch");
    end

    // Current fifo_pop is the request for the NEXT posedge. It must never
    // target an empty FIFO. The completed pop was sampled in pending_fifo_pop.
    if ((vif.fifo_pop === 1'b1) && (vif.fifo_valid !== 1'b1))
      report_check_error("TX_FIFO", "PISO asserted FIFO pop while fifo_valid was low");
  endtask

  task automatic check_rx_analog_boundary();
    logic expected_serial;
    expected_serial = 1'bx;
    rx_analog_checks++;

    if (vif.bus_contention === 1'b1) begin
      expected_serial = 1'bx;
    end
    else begin
      case ({vif.afe_dp, vif.afe_dm})
        2'b10: expected_serial = (vif.speed == 2'b00) ? 1'b0 : 1'b1;
        2'b01: expected_serial = (vif.speed == 2'b00) ? 1'b1 : 1'b0;
        2'b00: expected_serial = vif.afe_se0_serial;
        2'b11: expected_serial = vif.afe_se1_serial;
        default: expected_serial = 1'bx;
      endcase
    end

    if (vif.rx_serial !== expected_serial)
      report_check_error("RX_ANALOG", $sformatf("AFE differential-to-serial decode mismatch: DP/DM=%b%b speed=%0d expected=%b observed=%b", vif.afe_dp, vif.afe_dm, vif.speed, expected_serial, vif.rx_serial));
  endtask

  task automatic check_tx_path();
    bit expected_bit;
    bit expected_sop;
    bit expected_stuffed_bit;
    bit expected_stuffed_valid;
    bit expected_stuffed_sop;
    bit expected_stuffed_last;
    bit stuff_now;
    bit will_stuff;
    bit [1:0] expected_j;
    bit [1:0] expected_line;
    bit expected_line_valid;
    bit [1:0] expected_eop_line;
    bit expected_eop_valid;
    bit expected_eop_done;
    bit expected_eop_busy;
    bit [1:0] expected_tx_line;
    bit expected_tx_valid;
    bit expected_dp;
    bit expected_dm;
    bit prev_nrzi;
    int i;

    check_tx_fifo();

    // PISO oracle: reconstruct SYNC + payload bits from accepted SIE bytes.
    // Bytes are consumed LSB first. SYNC is 8 bits for LS/FS and 32 bits for HS.
    if (pending_sie_hs) begin
      if (pending_sie_sop) begin
        for (i = 0; i < ((vif.speed == 2'b10) ? 32 : 8); i++) begin
          expected_piso_bits.push_back((i == ((vif.speed == 2'b10) ? 31 : 7)) ? 1'b1 : 1'b0);
          expected_piso_sop.push_back((i == 0) ? 1'b1 : 1'b0);
        end
      end
      for (i = 0; i < 8; i++) begin
        expected_piso_bits.push_back(pending_sie_data[i]);
        expected_piso_sop.push_back(1'b0);
      end
    end

    if ((vif.bit_tick === 1'b1) && (vif.serial_valid === 1'b1) && (vif.stuff_ready === 1'b1)) begin
      tx_piso_checks++;
      if (expected_piso_bits.size() == 0) begin
        report_check_error("TX_PISO", "PISO consumed a serial bit but the independent SIE-to-PISO model had no expected bit");
      end
      else begin
        expected_bit = expected_piso_bits.pop_front();
        expected_sop = expected_piso_sop.pop_front();
        if (vif.serial_out !== expected_bit)
          report_check_error("TX_PISO", $sformatf("PISO bit mismatch: expected=%0b observed=%0b speed=%0d", expected_bit, vif.serial_out, vif.speed));
        if (vif.serial_sop !== expected_sop)
          report_check_error("TX_PISO", $sformatf("PISO SOP tag mismatch: expected=%0b observed=%0b", expected_sop, vif.serial_sop));
      end
    end

    // Independent USB bit-stuffing model. The final SYNC 1 is part of the run.
    stuff_now = (tx_ones_count == 6);
    will_stuff = (vif.serial_out === 1'b1) && (tx_ones_count == 5);
    expected_stuffed_bit = stuff_now ? 1'b0 : vif.serial_out;
    expected_stuffed_valid = stuff_now ? 1'b1 : vif.serial_valid;
    expected_stuffed_sop = (!stuff_now) && vif.serial_sop;
    expected_stuffed_last = stuff_now ? tx_last_held :
                              ((vif.serial_valid === 1'b1) && (vif.serial_last === 1'b1) && !will_stuff);
    if ((vif.serial_valid === 1'b1) || stuff_now)
      tx_stuff_checks++;
    if (vif.stuff_ready !== !stuff_now)
      report_check_error("TX_STUFF", $sformatf("bit_in_ready mismatch: ones_count=%0d expected=%0b observed=%0b", tx_ones_count, !stuff_now, vif.stuff_ready));
    if (vif.stuffed_bit !== expected_stuffed_bit)
      report_check_error("TX_STUFF", $sformatf("stuffed bit mismatch: expected=%0b observed=%0b", expected_stuffed_bit, vif.stuffed_bit));
    if (vif.stuffed_valid !== expected_stuffed_valid)
      report_check_error("TX_STUFF", $sformatf("stuffed valid mismatch: expected=%0b observed=%0b", expected_stuffed_valid, vif.stuffed_valid));
    if (vif.stuffed_sop !== expected_stuffed_sop)
      report_check_error("TX_STUFF", $sformatf("stuffed SOP mismatch: expected=%0b observed=%0b", expected_stuffed_sop, vif.stuffed_sop));
    if (vif.stuffed_last !== expected_stuffed_last)
      report_check_error("TX_STUFF", $sformatf("stuffed last mismatch: expected=%0b observed=%0b", expected_stuffed_last, vif.stuffed_last));

    // NRZI reference model: 0 toggles, 1 holds; SOP reference level is J.
    if ((vif.stuffed_valid === 1'b1) || (exp_tx_nrzi_valid === 1'b1))
      tx_nrzi_checks++;
    if (vif.nrzi_bit !== exp_tx_nrzi_bit)
      report_check_error("TX_NRZI", $sformatf("NRZI output mismatch: expected=%0b observed=%0b", exp_tx_nrzi_bit, vif.nrzi_bit));
    if (vif.nrzi_valid !== exp_tx_nrzi_valid)
      report_check_error("TX_NRZI", $sformatf("NRZI valid mismatch: expected=%0b observed=%0b", exp_tx_nrzi_valid, vif.nrzi_valid));
    if (vif.nrzi_last !== exp_tx_nrzi_last)
      report_check_error("TX_NRZI", $sformatf("NRZI last tag mismatch: expected=%0b observed=%0b", exp_tx_nrzi_last, vif.nrzi_last));

    // NRZI symbol -> speed-correct J/K line-state reference model.
    expected_j = (vif.speed == 2'b00) ? 2'b01 : 2'b10;
    expected_line = vif.nrzi_bit ? expected_j : ~expected_j;
    expected_line_valid = vif.nrzi_valid;
    if ((vif.nrzi_valid === 1'b1) || (vif.data_line_valid === 1'b1))
      tx_line_checks++;
    if (vif.data_line_state !== expected_line)
      report_check_error("TX_LINE", $sformatf("line conversion mismatch: nrzi=%0b speed=%0d expected=%b observed=%b", vif.nrzi_bit, vif.speed, expected_line, vif.data_line_state));
    if (vif.data_line_valid !== expected_line_valid)
      report_check_error("TX_LINE", "line converter valid does not match NRZI valid");

    // Independent EOP FSM oracle.
    expected_eop_line = expected_j;
    expected_eop_valid = 0;
    expected_eop_done = 0;
    expected_eop_busy = (tx_eop_state != 0);
    case (tx_eop_state)
      1, 2: begin
        expected_eop_line = 2'b00;
        expected_eop_valid = 1;
      end
      3: begin
        expected_eop_line = expected_j;
        expected_eop_valid = 1;
        expected_eop_done = 1;
      end
      4: begin
        expected_eop_line = tx_eop_force_k ? ~expected_j : expected_j;
        expected_eop_valid = 1;
        expected_eop_done = (tx_eop_count == tx_eop_length-1);
      end
      default: ;
    endcase

    if ((tx_eop_state != 0) || (vif.eop_start === 1'b1))
      tx_eop_checks++;
    if (vif.eop_line_state !== expected_eop_line)
      report_check_error("TX_EOP", $sformatf("EOP line state mismatch: state=%0d expected=%b observed=%b", tx_eop_state, expected_eop_line, vif.eop_line_state));
    if (vif.eop_valid !== expected_eop_valid)
      report_check_error("TX_EOP", $sformatf("EOP valid mismatch: state=%0d expected=%0b observed=%0b", tx_eop_state, expected_eop_valid, vif.eop_valid));
    if (vif.eop_done !== expected_eop_done)
      report_check_error("TX_EOP", $sformatf("EOP done mismatch: state=%0d count=%0d length=%0d", tx_eop_state, tx_eop_count, tx_eop_length));
    if (vif.eop_busy !== expected_eop_busy)
      report_check_error("TX_EOP", "EOP busy does not match reference FSM state");

    // EOP has priority over data; otherwise the output is speed-correct J idle.
    if (vif.eop_valid === 1'b1) begin
      expected_tx_line = vif.eop_line_state;
      expected_tx_valid = 1;
    end
    else if (vif.data_line_valid === 1'b1) begin
      expected_tx_line = vif.data_line_state;
      expected_tx_valid = 1;
    end
    else begin
      expected_tx_valid = 0;
      expected_tx_line = (vif.speed == 2'b00) ? 2'b01 :
                         (vif.speed == 2'b01) ? 2'b10 : 2'b00;
    end
    if ((expected_tx_valid === 1'b1) || (vif.tx_valid === 1'b1))
      tx_line_checks++;
    if (vif.tx_line_state !== expected_tx_line)
      report_check_error("TX_MUX", $sformatf("TX mux line mismatch: expected=%b observed=%b", expected_tx_line, vif.tx_line_state));
    if (vif.tx_valid !== expected_tx_valid)
      report_check_error("TX_MUX", $sformatf("TX mux valid mismatch: expected=%0b observed=%0b", expected_tx_valid, vif.tx_valid));

    case (vif.speed)
      2'b00: begin
        expected_dp = expected_tx_valid ? expected_tx_line[1] : 1'b0;
        expected_dm = expected_tx_valid ? expected_tx_line[0] : 1'b1;
      end
      2'b01: begin
        expected_dp = expected_tx_valid ? expected_tx_line[1] : 1'b1;
        expected_dm = expected_tx_valid ? expected_tx_line[0] : 1'b0;
      end
      default: begin
        expected_dp = expected_tx_valid ? expected_tx_line[1] : 1'b0;
        expected_dm = expected_tx_valid ? expected_tx_line[0] : 1'b0;
      end
    endcase
    if (vif.dp !== expected_dp || vif.dm !== expected_dm)
      report_check_error("TX_PADS", $sformatf("TX pad mapping mismatch: expected DP/DM=%0b%0b observed=%0b%0b", expected_dp, expected_dm, vif.dp, vif.dm));

    // Advance the reference states for the next active clock edge.
    if (vif.bit_tick === 1'b1) begin
      if (stuff_now) begin
        tx_ones_count = 0;
        tx_last_held = 0;
      end
      else if (vif.serial_valid === 1'b1) begin
        if (vif.serial_out === 1'b1)
          tx_ones_count++;
        else
          tx_ones_count = 0;
        tx_last_held = vif.serial_last;
      end

      if (vif.stuffed_valid === 1'b1) begin
        prev_nrzi = vif.stuffed_sop ? 1'b1 : tx_nrzi_state;
        tx_nrzi_state = vif.stuffed_bit ? prev_nrzi : ~prev_nrzi;
        exp_tx_nrzi_bit = tx_nrzi_state;
        exp_tx_nrzi_valid = 1;
        exp_tx_nrzi_last = vif.stuffed_last;
      end
      else begin
        exp_tx_nrzi_valid = 0;
        exp_tx_nrzi_last = 0;
      end

      case (tx_eop_state)
        0: if (vif.eop_start === 1'b1) begin
          tx_eop_count = 0;
          if (vif.speed == 2'b10) begin
            tx_eop_force_k = vif.nrzi_bit;
            tx_eop_length = (vif.cb_ref.sof_packet === 1'b1) ? 40 : 8;
            tx_eop_state = 4;
          end
          else begin
            tx_eop_state = 1;
          end
        end
        1: tx_eop_state = 2;
        2: tx_eop_state = 3;
        3: tx_eop_state = 0;
        4: begin
          if (tx_eop_count == tx_eop_length-1) begin
            tx_eop_count = 0;
            tx_eop_state = 0;
          end
          else tx_eop_count++;
        end
        default: tx_eop_state = 0;
      endcase
    end

    pending_sie_hs = 0;
    pending_fifo_pop = 0;
  endtask

  task automatic check_rx_sync_eop();
    bit is_jk;
    bit current_line;
    bit eop_hit_fsls;
    bit eop_hit_hs;
    bit eop_hit;
    int unsigned sync_min;
    int unsigned sync_max;
    int unsigned hs_hold_old;
    bit prior_sop;
    bit prior_last_valid;
    bit prior_last_sym;
    bit exp_line_j;
    bit exp_line_k;
    bit exp_line_se0;
    bit exp_line_se1;

    exp_line_j = 0;
    exp_line_k = 0;
    exp_line_se0 = ({vif.d_plus, vif.d_minus} == 2'b00);
    exp_line_se1 = ({vif.d_plus, vif.d_minus} == 2'b11);
    if (!exp_line_se0 && !exp_line_se1) begin
      if (vif.speed == 2'b00) begin
        exp_line_j = (vif.d_plus == 1'b0) && (vif.d_minus == 1'b1);
        exp_line_k = (vif.d_plus == 1'b1) && (vif.d_minus == 1'b0);
      end
      else begin
        exp_line_j = (vif.d_plus == 1'b1) && (vif.d_minus == 1'b0);
        exp_line_k = (vif.d_plus == 1'b0) && (vif.d_minus == 1'b1);
      end
    end
    is_jk = exp_line_j || exp_line_k;
    current_line = exp_line_j; // J=1, K=0
    sync_min = (vif.speed == 2'b10) ? 11 : 7;
    sync_max = (vif.speed == 2'b10) ? 31 : 15;

    eop_hit_fsls = ((vif.speed == 2'b00) || (vif.speed == 2'b01)) &&
                   (vif.sample_valid === 1'b1) && (exp_line_j === 1'b1) &&
                   (rx_sync_se0_count_ref >= 1) &&
                   (rx_sync_se0_count_ref <= 3) &&
                   (vif.sync_search_en === 1'b0);
    eop_hit_hs = (vif.speed == 2'b10) && (vif.sample_valid === 1'b1) &&
                 is_jk && rx_sync_previous_valid_ref &&
                 (current_line == rx_sync_previous_line_ref) &&
                 (rx_sync_hs_repeat_count_ref == 6) &&
                 (vif.sync_search_en === 1'b0);
    eop_hit = eop_hit_fsls || eop_hit_hs;
    prior_sop = exp_rx_sop_det;
    prior_last_valid = rx_sync_last_valid_ref;
    prior_last_sym = rx_sync_last_sym_ref;
    hs_hold_old = rx_sync_hs_hold_ref;

    if (vif.sop_det !== exp_rx_sop_det)
      report_check_error("RX_SYNC_EOP", $sformatf("SYNC detector SOP mismatch: expected=%0b observed=%0b", exp_rx_sop_det, vif.sop_det));
    if (vif.eop_det !== exp_rx_eop_det)
      report_check_error("RX_SYNC_EOP", $sformatf("EOP detector mismatch: expected=%0b observed=%0b", exp_rx_eop_det, vif.eop_det));
    if (vif.sync_error !== exp_rx_sync_error)
      report_check_error("RX_SYNC_EOP", $sformatf("SYNC error pulse mismatch: expected=%0b observed=%0b", exp_rx_sync_error, vif.sync_error));
    if ((vif.sample_valid === 1'b1) || (vif.sop_det === 1'b1) ||
        (vif.eop_det === 1'b1) || (vif.sync_error === 1'b1) ||
        (rx_sync_active_ref === 1'b1) || (rx_sync_se0_count_ref != 0) ||
        (rx_sync_hs_repeat_count_ref != 0))
      rx_sync_eop_checks++;

    // Every pulse output is a register: default low on every clock, updated
    // only when one sample-valid symbol is consumed.
    exp_rx_sop_det = 0;
    exp_rx_eop_det = 0;
    exp_rx_sync_error = 0;

    if (vif.sample_valid === 1'b1) begin
      exp_rx_eop_det = eop_hit;

      // FS/LS EOP: count 1..3 SE0 symbols, then recognize J as the EOP end.
      if ((vif.speed == 2'b00) || (vif.speed == 2'b01)) begin
        if (exp_line_se0) begin
          if (rx_sync_se0_count_ref != 4)
            rx_sync_se0_count_ref++;
        end
        else rx_sync_se0_count_ref = 0;
      end
      else rx_sync_se0_count_ref = 0;

      // HS EOP: seven repeated J/K symbols after the first occurrence.
      if (vif.speed == 2'b10) begin
        if (is_jk) begin
          if (rx_sync_previous_valid_ref && (current_line == rx_sync_previous_line_ref)) begin
            if (rx_sync_hs_repeat_count_ref < 7)
              rx_sync_hs_repeat_count_ref++;
          end
          else rx_sync_hs_repeat_count_ref = 0;
          rx_sync_previous_line_ref = current_line;
          rx_sync_previous_valid_ref = 1;
        end
        else begin
          rx_sync_previous_valid_ref = 0;
          rx_sync_hs_repeat_count_ref = 0;
        end
      end
      else begin
        rx_sync_previous_valid_ref = 0;
        rx_sync_hs_repeat_count_ref = 0;
      end

      // The HS holdoff state is updated by this edge, but SYNC search uses
      // the pre-edge holdoff value (nonblocking RTL semantics).
      // SYNC search is armed only outside a packet/drain and is blocked for
      // the cycle immediately following a detected SOP.
      if ((vif.sync_search_en !== 1'b1) || (prior_sop === 1'b1)) begin
        rx_sync_count_ref = 0;
        rx_sync_active_ref = 0;
        rx_sync_dead_ref = 0;
      end
      else if (exp_line_se1 || exp_line_se0) begin
        if (rx_sync_active_ref && (rx_sync_count_ref >= 5))
          exp_rx_sync_error = 1;
        rx_sync_count_ref = 0;
        rx_sync_active_ref = 0;
        rx_sync_dead_ref = 0;
      end
      else if (is_jk) begin
        if (rx_sync_dead_ref) begin
          if (prior_last_valid && (current_line == prior_last_sym))
            rx_sync_dead_ref = 0;
        end
        else if ((vif.speed == 2'b10) && (hs_hold_old != 0)) begin
          rx_sync_count_ref = 0;
          rx_sync_active_ref = 0;
        end
        else if (!rx_sync_active_ref) begin
          if (exp_line_k) begin
            rx_sync_active_ref = 1;
            rx_sync_count_ref = 1;
          end
        end
        else if (rx_sync_count_ref[0]) begin
          if (exp_line_j) begin
            if (rx_sync_count_ref >= sync_max) begin
              exp_rx_sync_error = 1;
              rx_sync_count_ref = 0;
              rx_sync_active_ref = 0;
              rx_sync_dead_ref = 1;
            end
            else rx_sync_count_ref++;
          end
          else if (rx_sync_count_ref >= sync_min) begin
            exp_rx_sop_det = 1;
            rx_sync_active_ref = 0;
            rx_sync_count_ref = 0;
          end
          else begin
            if (rx_sync_count_ref >= 5)
              exp_rx_sync_error = 1;
            rx_sync_count_ref = 1;
          end
        end
        else begin
          if (exp_line_k)
            rx_sync_count_ref++;
          else begin
            if (rx_sync_count_ref >= 5)
              exp_rx_sync_error = 1;
            rx_sync_count_ref = 0;
            rx_sync_active_ref = 0;
          end
        end
      end

      // An EOP always terminates any partial SYNC search.
      if (eop_hit) begin
        rx_sync_count_ref = 0;
        rx_sync_active_ref = 0;
      end

      // Commit state that is updated in separate nonblocking assignments in
      // the RTL, after all decisions above used the pre-edge values.
      if (vif.speed == 2'b10) begin
        if (exp_line_se0)
          rx_sync_hs_hold_ref = 0;
        else if (hs_hold_old != 0)
          rx_sync_hs_hold_ref = hs_hold_old - 1;
        else
          rx_sync_hs_hold_ref = 0;
        if (eop_hit_hs)
          rx_sync_hs_hold_ref = 16384;
      end
      else rx_sync_hs_hold_ref = 0;

      rx_sync_last_valid_ref = is_jk;
      if (is_jk)
        rx_sync_last_sym_ref = current_line;
    end
  endtask

  task automatic check_rx_path();
    bit exp_j;
    bit exp_k;
    int unsigned cnt_eff;
    bit expected_bit;

    check_rx_analog_boundary();
    check_rx_sync_eop();

    // Independent line-state decoder. All input and output values come from
    // the same posedge #1step snapshot. Do not mix cb_ref values with live
    // interface values at the negedge checker process: the bus can change
    // between those two observation points.
    exp_j = 0;
    exp_k = 0;
    if ({vif.cb_ref.d_plus, vif.cb_ref.d_minus} == 2'b00) begin
      // SE0: neither J nor K.
    end
    else if ({vif.cb_ref.d_plus, vif.cb_ref.d_minus} == 2'b11) begin
      // SE1: neither J nor K.
    end
    else if (vif.cb_ref.speed == 2'b00) begin
      exp_j = (vif.cb_ref.d_plus == 1'b0) && (vif.cb_ref.d_minus == 1'b1);
      exp_k = (vif.cb_ref.d_plus == 1'b1) && (vif.cb_ref.d_minus == 1'b0);
    end
    else begin
      exp_j = (vif.cb_ref.d_plus == 1'b1) && (vif.cb_ref.d_minus == 1'b0);
      exp_k = (vif.cb_ref.d_plus == 1'b0) && (vif.cb_ref.d_minus == 1'b1);
    end
    if (vif.cb_ref.sample_valid === 1'b1)
      rx_line_checks++;
    if ((^{vif.cb_ref.d_plus, vif.cb_ref.d_minus,
           vif.cb_ref.line_j, vif.cb_ref.line_k,
           vif.cb_ref.line_se0, vif.cb_ref.line_se1} !== 1'bx) &&
        ((vif.cb_ref.line_j !== exp_j) || (vif.cb_ref.line_k !== exp_k) ||
         (vif.cb_ref.line_se0 !== ({vif.cb_ref.d_plus, vif.cb_ref.d_minus} == 2'b00)) ||
         (vif.cb_ref.line_se1 !== ({vif.cb_ref.d_plus, vif.cb_ref.d_minus} == 2'b11))))
      report_check_error("RX_LINE", $sformatf(
        "RX line decode mismatch speed=%0d DP/DM=%b%b expected J/K/SE0/SE1=%b%b%b%b observed=%b%b%b%b",
        vif.cb_ref.speed, vif.cb_ref.d_plus, vif.cb_ref.d_minus,
        exp_j, exp_k,
        ({vif.cb_ref.d_plus, vif.cb_ref.d_minus} == 2'b00),
        ({vif.cb_ref.d_plus, vif.cb_ref.d_minus} == 2'b11),
        vif.cb_ref.line_j, vif.cb_ref.line_k,
        vif.cb_ref.line_se0, vif.cb_ref.line_se1));

    // RX controller framing and pipeline alignment. The d1/d2 references
    // were captured on the preceding negedge from the independent SOP/EOP
    // boundary events; they are not aliases of the DUT delay flops.
    if ((vif.sop_det === 1'b1) || (vif.eop_det === 1'b1) ||
        (vif.rx_pkt_active === 1'b1) || (vif.rx_drain === 1'b1) ||
        (vif.rx_sop_d1 === 1'b1) || (vif.rx_eop_d1 === 1'b1) ||
        (vif.rx_sop_d2 === 1'b1) || (vif.rx_eop_d2 === 1'b1))
      rx_ctrl_checks++;
    if (vif.sync_search_en !== ((!vif.rx_pkt_active) && (!vif.rx_drain)))
      report_check_error("RX_CTRL", "sync_search_en must be !pkt_active && !drain");
    if (vif.dec_sop !== vif.rx_sop_eff || vif.dec_eop !== vif.rx_eop_eff)
      report_check_error("RX_CTRL", "NRZI decoder SOP/EOP controls are not aligned with accepted SOP/EOP");
    if (vif.rx_sop_d1 !== rx_ctrl_sop_d1_ref || vif.rx_eop_d1 !== rx_ctrl_eop_d1_ref)
      report_check_error("RX_CTRL", $sformatf("one-cycle controller delay mismatch: SOP expected=%0b observed=%0b EOP expected=%0b observed=%0b", rx_ctrl_sop_d1_ref, vif.rx_sop_d1, rx_ctrl_eop_d1_ref, vif.rx_eop_d1));
    if (vif.rx_sop_d2 !== rx_ctrl_sop_d2_ref || vif.rx_eop_d2 !== rx_ctrl_eop_d2_ref)
      report_check_error("RX_CTRL", $sformatf("two-cycle controller delay mismatch: SOP expected=%0b observed=%0b EOP expected=%0b observed=%0b", rx_ctrl_sop_d2_ref, vif.rx_sop_d2, rx_ctrl_eop_d2_ref, vif.rx_eop_d2));
    if (vif.unst_sop !== rx_ctrl_sop_d1_ref || vif.unst_eop !== rx_ctrl_eop_d1_ref)
      report_check_error("RX_CTRL", "unstuffer SOP/EOP controls do not match the independent one-cycle delay reference");
    if (vif.sipo_clear !== rx_ctrl_sop_d2_ref || vif.rx_fin !== rx_ctrl_eop_d2_ref)
      report_check_error("RX_CTRL", "SIPO clear / finish controls do not match the independent two-cycle delay reference");
    if (((vif.rx_sop === 1'b1) || (vif.rx_eop === 1'b1)) && (vif.RxValid !== 1'b1))
      report_check_error("RX_CTRL", "RX SOP/EOP marker asserted without a valid output byte");

    // Predict the controller's registered d1/d2 values for the following
    // active edge. At this negedge, sop_eff/eop_eff are the values sampled by
    // the next posedge in the same timing convention used by the datapath.
    rx_ctrl_sop_d2_ref = rx_ctrl_sop_d1_ref;
    rx_ctrl_sop_d1_ref = vif.rx_sop_eff;
    rx_ctrl_eop_d2_ref = rx_ctrl_eop_d1_ref;
    rx_ctrl_eop_d1_ref = vif.rx_eop_eff;

    // NRZI decoder reference: SYNC final K loads the reference level; 0 toggles.
    if ((vif.sym_valid === 1'b1) || (vif.dec_valid === 1'b1) ||
        (vif.dec_sop === 1'b1) || (vif.dec_eop === 1'b1))
      rx_nrzi_checks++;
    if (vif.nrzi_dec_out !== exp_rx_nrzi_data)
      report_check_error("RX_NRZI", $sformatf("RX NRZI data mismatch: expected=%0b observed=%0b", exp_rx_nrzi_data, vif.nrzi_dec_out));
    if (vif.dec_valid !== exp_rx_nrzi_valid)
      report_check_error("RX_NRZI", $sformatf("RX NRZI valid mismatch: expected=%0b observed=%0b", exp_rx_nrzi_valid, vif.dec_valid));

    // Bit-unstuffer reference: discard the zero after six consecutive ones.
    if ((vif.dec_valid === 1'b1) || (vif.unst_valid === 1'b1) ||
        (vif.stuff_err === 1'b1) || (exp_rx_unstuff_valid === 1'b1))
      rx_unstuff_checks++;
    if (vif.unst_bit !== exp_rx_unstuff_bit)
      report_check_error("RX_UNSTUFF", $sformatf("unstuffed data mismatch: expected=%0b observed=%0b", exp_rx_unstuff_bit, vif.unst_bit));
    if (vif.unst_valid !== exp_rx_unstuff_valid)
      report_check_error("RX_UNSTUFF", $sformatf("unstuffed valid mismatch: expected=%0b observed=%0b", exp_rx_unstuff_valid, vif.unst_valid));
    if (vif.stuff_err !== exp_rx_stuff_error)
      report_check_error("RX_UNSTUFF", $sformatf("stuff error pulse mismatch: expected=%0b observed=%0b", exp_rx_stuff_error, vif.stuff_err));

    // SIPO reference model, LSB-first on the serial wire.
    if ((vif.unst_valid === 1'b1) || (vif.sipo_valid === 1'b1) ||
        (vif.sipo_busy === 1'b1) || (exp_rx_sipo_busy === 1'b1))
      rx_sipo_checks++;
    if (vif.sipo_data !== exp_rx_sipo_data)
      report_check_error("RX_SIPO", $sformatf("SIPO byte mismatch: expected=0x%02x observed=0x%02x", exp_rx_sipo_data, vif.sipo_data));
    if (vif.sipo_valid !== exp_rx_sipo_valid)
      report_check_error("RX_SIPO", "SIPO parallel_valid does not match the independent 8-bit counter");
    if (vif.sipo_busy !== exp_rx_sipo_busy)
      report_check_error("RX_SIPO", "SIPO busy does not match the independent serial activity model");
    if (vif.sipo_bit_count !== rx_sipo_count[2:0])
      report_check_error("RX_SIPO", $sformatf("SIPO bit count mismatch: expected=%0d observed=%0d", rx_sipo_count, vif.sipo_bit_count));

    // The dedicated counter in this RTL is explicitly an LS/FS TDETRST
    // detector. Do not score its constant-zero HS output as USB HS reset
    // verification: HS reset requires the separate termination/chirp
    // detection and speed-switch behavior. Leaving this counter at zero in
    // HS makes strict full-path reporting classify that requirement as
    // NOT TESTED (and the HS reset sequence is checked at top level).
    if (vif.cb_ref.speed == 2'b10) begin
      rx_reset_count = 0;
      exp_rx_bus_reset = 0;
    end
    else begin
      // cb_ref captures the bus_reset output before the active edge. The RTL
      // asserts bus_reset at the edge whose pre-edge counter is 1199; therefore
      // the pre-edge output remains low while the model count is 1199. The
      // reference output becomes high for the following sampled edge, after
      // the count advances to 1200.
      if (({vif.cb_ref.d_plus, vif.cb_ref.d_minus} == 2'b00) ||
          (rx_reset_count != 0) || (vif.cb_ref.bus_reset_internal === 1'b1) ||
          (exp_rx_bus_reset === 1'b1))
        rx_reset_checks++;
      if (vif.cb_ref.bus_reset_internal !== exp_rx_bus_reset)
        report_check_error("RX_RESET", $sformatf("LS/FS bus reset detector mismatch: expected=%0b observed=%0b", exp_rx_bus_reset, vif.cb_ref.bus_reset_internal));
      if ({vif.cb_ref.d_plus, vif.cb_ref.d_minus} != 2'b00) begin
        rx_reset_count = 0;
        exp_rx_bus_reset = 0;
      end
      else begin
        if (rx_reset_count < 1200)
          rx_reset_count++;
        if (rx_reset_count >= 1200)
          exp_rx_bus_reset = 1;
      end
    end

    // Advance reference states for the next clock edge.
    exp_rx_nrzi_valid = 0;
    if (vif.dec_sop === 1'b1) begin
      rx_nrzi_prev = 0;
      rx_nrzi_active = 1;
    end
    else if (vif.dec_eop === 1'b1) begin
      rx_nrzi_active = 0;
    end
    else if ((rx_nrzi_active === 1'b1) && (vif.sym_valid === 1'b1)) begin
      exp_rx_nrzi_data = ~(vif.sym_bit ^ rx_nrzi_prev);
      rx_nrzi_prev = vif.sym_bit;
      exp_rx_nrzi_valid = 1;
    end

    exp_rx_unstuff_valid = 0;
    exp_rx_stuff_error = 0;
    cnt_eff = (vif.unst_sop === 1'b1) ? 1 : rx_ones_count;
    if (vif.unst_sop === 1'b1)
      rx_ones_count = 1;
    if (vif.dec_valid === 1'b1) begin
      if (cnt_eff == 6) begin
        if (vif.nrzi_dec_out === 1'b0) begin
          rx_ones_count = 0;
        end
        else begin
          exp_rx_stuff_error = 1;
          rx_ones_count = 6;
        end
      end
      else begin
        exp_rx_unstuff_bit = vif.nrzi_dec_out;
        exp_rx_unstuff_valid = 1;
        rx_ones_count = (vif.nrzi_dec_out === 1'b1) ? (cnt_eff + 1) : 0;
      end
    end
    if (vif.unst_eop === 1'b1)
      rx_ones_count = 0;

    exp_rx_sipo_valid = 0;
    if (vif.sipo_clear === 1'b1) begin
      rx_sipo_count = 0;
      exp_rx_sipo_busy = 0;
    end
    else if (vif.unst_valid === 1'b1) begin
      exp_rx_sipo_busy = 1;
      // Match the RTL nonblocking assignments: parallel_out is formed from
      // the OLD shift_reg plus the incoming serial bit. Do not update the
      // reference shift register before constructing the completed byte.
      if (rx_sipo_count == 7) begin
        exp_rx_sipo_data = {vif.unst_bit, rx_sipo_shift[7:1]};
        exp_rx_sipo_valid = 1;
        rx_sipo_count = 0;
      end
      else begin
        rx_sipo_count++;
      end
      rx_sipo_shift = {vif.unst_bit, rx_sipo_shift[7:1]};
    end
    else begin
      exp_rx_sipo_busy = 0;
    end
  endtask

  task automatic check_cdr_path();
    logic expected_edge;
    logic expected_ted_valid;
    logic expected_rx_s;
    logic expected_se0;
    logic expected_se1;
    logic expected_idle;
    logic expected_en_eff;
    logic expected_fsm_acc_reset;
    logic expected_loop_reset;
    logic expected_gain_sel;
    logic expected_locked;
    logic expected_lf_valid;
    logic expected_sample_tap;
    logic [23:0] ted_error_bits;
    logic signed [5:0] expected_ted_value;
    logic signed [17:0] expected_p_term;
    logic signed [17:0] expected_i_delta;
    logic signed [17:0] expected_loop_delta;
    logic [23:0] expected_step;
    logic [24:0] nco_sum;
    int unsigned expected_phase_index;
    int unsigned sample_index;
    bit expected_ce;
    bit err_small;
    bit err_large;
    bit se0_ok;
    bit idle_ok;
    bit lock_ev;
    bit drop_ev;
    bit timeout_ev;
    longint signed ted_s;
    longint signed ted_abs;
    longint signed loop_limit;
    longint signed p_raw;
    longint signed p_sat;
    longint signed i_raw;
    longint signed loop_sum;
    longint signed step_calc;
    longint signed step_min;
    longint signed step_max;

    // ------------------------------------------------------------------
    // CDR input synchronizers: the RTL has no reset on these two-flop
    // synchronizers, so the model advances continuously, including reset.
    // ------------------------------------------------------------------
    if (cdr_sync_ref_initialized) begin
      if ((cdr_rx_ff1_ref !== 1'bx) && (vif.cb_ref.rx_sync !== cdr_rx_ff1_ref))
        report_check_error("CDR_SYNC", $sformatf(
          "rx_serial synchronizer mismatch: expected=%0b observed=%0b",
          cdr_rx_ff1_ref, vif.cb_ref.rx_sync));
      if ((cdr_dp_ff1_ref !== 1'bx) && (vif.cb_ref.d_p_sync !== cdr_dp_ff1_ref))
        report_check_error("CDR_SYNC", $sformatf(
          "D+ synchronizer mismatch: expected=%0b observed=%0b",
          cdr_dp_ff1_ref, vif.cb_ref.d_p_sync));
      if ((cdr_dn_ff1_ref !== 1'bx) && (vif.cb_ref.d_n_sync !== cdr_dn_ff1_ref))
        report_check_error("CDR_SYNC", $sformatf(
          "D- synchronizer mismatch: expected=%0b observed=%0b",
          cdr_dn_ff1_ref, vif.cb_ref.d_n_sync));
    end

    // ------------------------------------------------------------------
    // Deglitch block: consume the actual sampled rx_sync block input.
    // This isolates its checker from a synchronizer reference mismatch.
    // ------------------------------------------------------------------
    expected_rx_s = cdr_rx_s_ref;
    if ((expected_rx_s !== 1'bx) && (vif.cb_ref.rx_s !== expected_rx_s))
      report_check_error("CDR_DEGLITCH", $sformatf(
        "deglitch output mismatch: expected=%0b observed=%0b sampled_rx_sync=%0b",
        expected_rx_s, vif.cb_ref.rx_s, vif.cb_ref.rx_sync));

    // Independent clock-enable divider, checked separately. Downstream block
    // models consume the observed ce input so a divider error is not counted
    // again as a false failure in every CDR sub-block.
    if (vif.cb_ref.speed == 2'b00) begin
      expected_ce = (cdr_ls_ce_count == 7);
      if (vif.cb_ref.cdr_ce !== expected_ce)
        report_check_error("CDR_CE", $sformatf(
          "LS CDR CE mismatch: model_count=%0d expected=%0b observed=%0b",
          cdr_ls_ce_count, expected_ce, vif.cb_ref.cdr_ce));
      if (cdr_ls_ce_count == 7) cdr_ls_ce_count = 0;
      else cdr_ls_ce_count++;
    end
    else begin
      expected_ce = 1'b1;
      if (vif.cb_ref.cdr_ce !== expected_ce)
        report_check_error("CDR_CE", "FS/HS CDR clock-enable must be asserted on every 480-MHz system clock");
      cdr_ls_ce_count = 0;
    end

    expected_en_eff = (vif.cb_ref.analog_enable === 1'b1) &&
                      (vif.cb_ref.speed != 2'b10);
    if (vif.cb_ref.cdr_en_eff !== expected_en_eff)
      report_check_error("CDR_FSM", "CDR en_eff does not match analog-enable and HS gating");

    // Line qualifier logic consumes the synchronized D+/D- outputs. Check it
    // independently of the two-flop synchronizer reference above.
    case ({vif.cb_ref.d_p_sync, vif.cb_ref.d_n_sync})
      2'b00: begin expected_se0 = 1; expected_se1 = 0; expected_idle = 0; end
      2'b11: begin expected_se0 = 0; expected_se1 = 1; expected_idle = 0; end
      2'b01: begin
        expected_se0 = 0; expected_se1 = 0;
        expected_idle = (vif.cb_ref.speed == 2'b00);
      end
      2'b10: begin
        expected_se0 = 0; expected_se1 = 0;
        expected_idle = (vif.cb_ref.speed != 2'b00);
      end
      default: begin expected_se0 = 1'bx; expected_se1 = 1'bx; expected_idle = 1'bx; end
    endcase
    if ((vif.cb_ref.cdr_se0 !== expected_se0) ||
        (vif.cb_ref.cdr_se1 !== expected_se1) ||
        (vif.cb_ref.cdr_idle !== expected_idle))
      report_check_error("CDR_LINE", $sformatf(
        "CDR line qualifier mismatch: sync DP/DM=%b%b speed=%0d expected SE0/SE1/idle=%b%b%b observed=%b%b%b",
        vif.cb_ref.d_p_sync, vif.cb_ref.d_n_sync, vif.cb_ref.speed,
        expected_se0, expected_se1, expected_idle,
        vif.cb_ref.cdr_se0, vif.cb_ref.cdr_se1, vif.cb_ref.cdr_idle));

    // ------------------------------------------------------------------
    // Oversampler: this block's input is the observed rx_s signal. It is
    // intentionally not fed by the expected deglitch model output.
    // ------------------------------------------------------------------
    if (cdr_oversample_ref_initialized) begin
      if (vif.cb_ref.sample_shift !== cdr_shift_ref)
        report_check_error("CDR_OVERSAMPLE", "sample_shift differs from the independent 40-sample history");
      if (vif.cb_ref.sample_window !== cdr_window_ref)
        report_check_error("CDR_OVERSAMPLE", "sample_window differs from the independently registered history");
      if (vif.cb_ref.rx_s_d !== cdr_rx_s_d_ref)
        report_check_error("CDR_OVERSAMPLE", "rx_s_d differs from the one-sample history model");
      cdr_oversample_checks++;
    end

    // ------------------------------------------------------------------
    // TED: inputs are the observed rx_s, rx_s_d, phase and ce at the TED
    // boundary. This checks TED locally without inheriting NCO model errors.
    // ------------------------------------------------------------------
    expected_edge = (vif.cb_ref.rx_s ^ vif.cb_ref.rx_s_d);
    if (vif.cb_ref.edge_w !== expected_edge)
      report_check_error("CDR_TED", $sformatf(
        "edge detect mismatch: rx_s=%0b rx_s_d=%0b expected=%0b observed=%0b",
        vif.cb_ref.rx_s, vif.cb_ref.rx_s_d, expected_edge, vif.cb_ref.edge_w));

    if (vif.cb_ref.ted_phase_value !== cdr_ted_phase_value_ref)
      report_check_error("CDR_TED", $sformatf(
        "phase capture mismatch: expected=0x%06x observed=0x%06x",
        cdr_ted_phase_value_ref, vif.cb_ref.ted_phase_value));
    if (vif.cb_ref.ted_edge_q !== cdr_ted_edge_q_ref)
      report_check_error("CDR_TED", "TED edge_q pipeline register mismatch");
    ted_error_bits = cdr_ted_phase_value_ref - CDR_EDGE_REF;
    if (vif.cb_ref.ted_error !== $signed(ted_error_bits))
      report_check_error("CDR_TED", $sformatf(
        "signed phase error mismatch: expected=0x%06x observed=0x%06x",
        ted_error_bits, vif.cb_ref.ted_error));
    expected_ted_value = cdr_ted_edge_q_ref ? $signed(ted_error_bits[23:18]) : 6'sd0;
    if (vif.cb_ref.ted_value !== expected_ted_value)
      report_check_error("CDR_TED", $sformatf(
        "TED value mismatch: expected=%0d observed=%0d",
        expected_ted_value, vif.cb_ref.ted_value));
    if (vif.cb_ref.ted_phase_acc !== cdr_ted_phase_acc_ref)
      report_check_error("CDR_TED", "TED free-running phase accumulator mismatch");
    if (vif.cb_ref.ted_phase_msb_d !== cdr_ted_phase_msb_ref)
      report_check_error("CDR_TED", "TED phase MSB history register mismatch");
    if (vif.cb_ref.ted_bit_center_tick !== cdr_ted_bit_center_ref)
      report_check_error("CDR_TED", "TED center tick does not match the independent MSB rising-edge detector");
    expected_ted_valid = cdr_ted_edge_q_ref || cdr_ted_bit_center_ref;
    if (vif.cb_ref.ted_valid !== expected_ted_valid)
      report_check_error("CDR_TED", "TED valid is not edge_q OR bit_center_tick");
    if (vif.cb_ref.quality !== expected_ted_value)
      report_check_error("CDR_TED", $sformatf(
        "quality diagnostic mismatch: expected=%0d observed=%0d",
        expected_ted_value, vif.cb_ref.quality));

    // ------------------------------------------------------------------
    // Lock FSM: its local inputs are the observed TED outputs and line
    // qualifiers. Check Moore outputs before updating the state reference.
    // ------------------------------------------------------------------
    expected_locked = (cdr_fsm_state_ref == 2);
    expected_loop_reset = (cdr_fsm_state_ref == 0);
    expected_fsm_acc_reset = (cdr_fsm_state_ref == 0) || (cdr_fsm_state_ref == 3);
    expected_gain_sel = (cdr_fsm_state_ref == 0) || (cdr_fsm_state_ref == 1);
    if (vif.cb_ref.cdr_fsm_state !== cdr_fsm_state_ref[1:0])
      report_check_error("CDR_FSM", $sformatf(
        "state mismatch: expected=%0d observed=%0d",
        cdr_fsm_state_ref, vif.cb_ref.cdr_fsm_state));
    if (vif.cb_ref.locked !== expected_locked)
      report_check_error("CDR_FSM", "locked output does not match TRACK state");
    if (vif.cb_ref.cdr_fsm_acc_reset !== expected_fsm_acc_reset)
      report_check_error("CDR_FSM", "acc_reset output does not match IDLE/LOSS state");
    if (vif.cb_ref.cdr_loop_reset !== expected_loop_reset)
      report_check_error("CDR_FSM", "loop_reset output does not match IDLE state");
    if (vif.cb_ref.cdr_gain_sel !== expected_gain_sel)
      report_check_error("CDR_FSM", "gain_sel output does not match ACQUIRE/TRACK state");
    if (vif.cb_ref.cdr_acc_reset !==
        (vif.cb_ref.cdr_fsm_acc_reset || !expected_en_eff))
      report_check_error("CDR_FSM", "NCO reset must combine FSM accumulator reset with disabled-speed gating");
    expected_lf_valid = vif.cb_ref.ted_valid && !vif.cb_ref.cdr_fsm_acc_reset;
    if (vif.cb_ref.cdr_lf_valid !== expected_lf_valid)
      report_check_error("CDR_LOOP", "loop-filter valid must equal ted_valid AND NOT FSM acc_reset");

    // ------------------------------------------------------------------
    // Loop filter: use actual block input TED value, gain, valid, reset and
    // speed. Verify its combinational P/I outputs and registered I/P state.
    // ------------------------------------------------------------------
    ted_s = $signed(vif.cb_ref.ted_value);
    loop_limit = (vif.cb_ref.speed == 2'b00) ? CDR_STEP_LS_LIM : CDR_STEP_FS_LIM;
    p_raw = -(ted_s <<< (vif.cb_ref.cdr_gain_sel ? 10 : 9));
    p_sat = clamp_loop_value(p_raw, loop_limit);
    i_raw = -(ted_s <<< (vif.cb_ref.cdr_gain_sel ? 9 : 8));
    expected_p_term = p_sat[17:0];
    expected_i_delta = i_raw[17:0];
    loop_sum = cdr_p_hold_ref + cdr_i_state_ref;
    loop_sum = clamp_loop_value(loop_sum, loop_limit);
    expected_loop_delta = loop_sum[17:0];
    if (vif.cb_ref.p_term !== expected_p_term)
      report_check_error("CDR_LOOP", $sformatf(
        "P term mismatch: TED=%0d gain=%0b expected=%0d observed=%0d",
        ted_s, vif.cb_ref.cdr_gain_sel, expected_p_term, vif.cb_ref.p_term));
    if (vif.cb_ref.i_delta !== expected_i_delta)
      report_check_error("CDR_LOOP", $sformatf(
        "I delta mismatch: TED=%0d gain=%0b expected=%0d observed=%0d",
        ted_s, vif.cb_ref.cdr_gain_sel, expected_i_delta, vif.cb_ref.i_delta));
    if (vif.cb_ref.i_state !== cdr_i_state_ref[17:0])
      report_check_error("CDR_LOOP", $sformatf(
        "integrator state mismatch: expected=%0d observed=%0d",
        cdr_i_state_ref, vif.cb_ref.i_state));
    if (vif.cb_ref.loop_delta !== expected_loop_delta)
      report_check_error("CDR_LOOP", $sformatf(
        "loop delta mismatch: P_hold=%0d I_state=%0d expected=%0d observed=%0d",
        cdr_p_hold_ref, cdr_i_state_ref, expected_loop_delta, vif.cb_ref.loop_delta));

    // ------------------------------------------------------------------
    // NCO: compute the NCO step from its actual loop_delta input and check
    // the phase/carry state independently from the loop-filter reference.
    // ------------------------------------------------------------------
    step_min = CDR_STEP_NOM - loop_limit;
    step_max = CDR_STEP_NOM + loop_limit;
    step_calc = CDR_STEP_NOM + $signed(vif.cb_ref.loop_delta);
    if (step_calc < step_min) step_calc = step_min;
    if (step_calc > step_max) step_calc = step_max;
    expected_step = step_calc[23:0];
    if (vif.cb_ref.step_eff !== expected_step)
      report_check_error("CDR_NCO", $sformatf(
        "step mismatch from DUT loop_delta=%0d: expected=%0d observed=%0d allowed=[%0d,%0d]",
        vif.cb_ref.loop_delta, expected_step, vif.cb_ref.step_eff, step_min, step_max));
    if (vif.cb_ref.phase !== cdr_phase_ref)
      report_check_error("CDR_NCO", $sformatf(
        "phase mismatch: expected=0x%06x observed=0x%06x",
        cdr_phase_ref, vif.cb_ref.phase));
    if (vif.cb_ref.bit_strobe !== cdr_bit_strobe_ref)
      report_check_error("CDR_NCO", "NCO carry/strobe mismatch against independent accumulator");
    if (vif.cb_ref.phase_idx !== vif.cb_ref.phase[23:18])
      report_check_error("CDR_NCO", "phase_idx is not phase[23:18]");
    if (vif.cb_ref.phase_frac !== vif.cb_ref.phase[17])
      report_check_error("CDR_NCO", "phase_frac is not phase[17]");

    // ------------------------------------------------------------------
    // Sampler: calculate the combinational tap from the actual sampler
    // inputs, then predict its registered recovered_data/rx_bit_valid.
    // MAJORITY=0 in usb2_cdr_top.
    // ------------------------------------------------------------------
    expected_phase_index = vif.cb_ref.phase_idx;
    sample_index = expected_phase_index + (vif.cb_ref.phase_frac ? 1 : 0);
    if (sample_index > 39) sample_index = 39;
    expected_sample_tap = vif.cb_ref.sample_window[sample_index];
    if ((^vif.cb_ref.sample_window !== 1'bx) &&
        (vif.cb_ref.sample_tap !== expected_sample_tap))
      report_check_error("CDR_SAMPLER", $sformatf(
        "sample tap mismatch: phase_idx=%0d frac=%0b selected_index=%0d expected=%0b observed=%0b",
        expected_phase_index, vif.cb_ref.phase_frac, sample_index,
        expected_sample_tap, vif.cb_ref.sample_tap));
    if (vif.cb_ref.recovered_bit_clk !== (vif.cb_ref.bit_strobe && vif.cb_ref.cdr_ce))
      report_check_error("CDR_SAMPLER", "recovered_bit_clk does not match bit_strobe AND ce");
    if (vif.cb_ref.rx_bit_valid !== cdr_rx_bit_valid_ref)
      report_check_error("CDR_SAMPLER", $sformatf(
        "registered rx_bit_valid mismatch: expected=%0b observed=%0b",
        cdr_rx_bit_valid_ref, vif.cb_ref.rx_bit_valid));
    if (vif.cb_ref.recovered_data !== cdr_recovered_data_ref)
      report_check_error("CDR_SAMPLER", $sformatf(
        "registered recovered_data mismatch: expected=%0b observed=%0b",
        cdr_recovered_data_ref, vif.cb_ref.recovered_data));
    cdr_phase_checks++;

    // ------------------------------------------------------------------
    // Advance each independent reference model using that sub-block's
    // sampled inputs. All current-cycle comparisons above use pre-edge state.
    // ------------------------------------------------------------------
    // Deglitch next state (W=2).
    if ((vif.cb_ref.rx_sync ^ cdr_rx_s_ref) === 1'b0) begin
      cdr_dg_count = 0;
    end
    else if (cdr_dg_count == 1) begin
      cdr_rx_s_ref = vif.cb_ref.rx_sync;
      cdr_dg_count = 0;
    end
    else begin
      cdr_dg_count++;
    end

    // Two-flop synchronizer next state.
    cdr_sync_ref_initialized = 1;
    cdr_rx_ff1_ref = cdr_rx_ff0_ref;
    cdr_rx_ff0_ref = vif.cb_ref.rx_serial;
    cdr_dp_ff1_ref = cdr_dp_ff0_ref;
    cdr_dp_ff0_ref = vif.cb_ref.afe_dp;
    cdr_dn_ff1_ref = cdr_dn_ff0_ref;
    cdr_dn_ff0_ref = vif.cb_ref.afe_dm;

    // Oversampler next state from the observed rx_s input and observed ce.
    if (vif.cb_ref.cdr_ce) begin
      cdr_window_ref = cdr_shift_ref;
      cdr_shift_ref = {cdr_shift_ref[38:0], vif.cb_ref.rx_s};
      cdr_rx_s_d_ref = vif.cb_ref.rx_s;
    end

    // TED next state from observed TED inputs. The phase-center accumulator
    // advances every system clock; edge_q and phase capture are CE-qualified.
    if (vif.cb_ref.cdr_ce) begin
      cdr_ted_edge_q_ref = expected_edge;
      if (expected_edge)
        cdr_ted_phase_value_ref = vif.cb_ref.phase;
    end
    cdr_ted_bit_center_ref = cdr_ted_phase_acc_ref[31] && !cdr_ted_phase_msb_ref;
    cdr_ted_phase_msb_ref = cdr_ted_phase_acc_ref[31];
    cdr_ted_phase_acc_ref = cdr_ted_phase_acc_ref + CDR_TED_FCW;

    // Loop filter next state from the block's observed control inputs.
    if (vif.cb_ref.cdr_loop_reset) begin
      cdr_i_state_ref = 0;
      cdr_p_hold_ref = 0;
    end
    else if (vif.cb_ref.cdr_ce && vif.cb_ref.cdr_lf_valid) begin
      cdr_i_state_ref = clamp_loop_value(cdr_i_state_ref + i_raw, loop_limit);
      cdr_p_hold_ref = p_sat;
    end

    // Sampler output register next state from the observed strobe/CE and the
    // independently selected sample tap.
    if (vif.cb_ref.bit_strobe && vif.cb_ref.cdr_ce) begin
      cdr_recovered_data_ref = expected_sample_tap;
      cdr_rx_bit_valid_ref = 1'b1;
    end
    else begin
      cdr_rx_bit_valid_ref = 1'b0;
    end

    // NCO phase/carry next state from the independently calculated step and
    // the observed reset/CE inputs to the NCO instance.
    if (vif.cb_ref.cdr_acc_reset) begin
      cdr_phase_ref = CDR_RESET_PHASE;
      cdr_bit_strobe_ref = 0;
    end
    else if (vif.cb_ref.cdr_ce) begin
      nco_sum = {1'b0, cdr_phase_ref} + {1'b0, expected_step};
      cdr_phase_ref = nco_sum[23:0];
      cdr_bit_strobe_ref = nco_sum[24];
    end

    // FSM qualifier counters use observed line qualifiers and actual ce.
    se0_ok = (cdr_se0_count_ref >= 40);
    idle_ok = (cdr_idle_count_ref >= 6);
    ted_s = $signed(vif.cb_ref.ted_value);
    ted_abs = (ted_s < 0) ? -ted_s : ted_s;
    err_small = (ted_abs <= 8);
    err_large = (ted_abs > 24);
    timeout_ev = (cdr_fsm_state_ref == 1) && (cdr_timeout_count_ref == 319);
    lock_ev = (vif.cb_ref.ted_valid && err_small &&
               (cdr_edge_count_ref >= 3) && (cdr_good_count_ref >= 2));
    drop_ev = (vif.cb_ref.ted_valid && err_large &&
               (cdr_bad_count_ref >= 2));

    if (vif.cb_ref.cdr_ce) begin
      if (!(vif.cb_ref.cdr_se0 || vif.cb_ref.cdr_se1))
        cdr_se0_count_ref = 0;
      else if (cdr_se0_count_ref < 40)
        cdr_se0_count_ref++;
      if (!vif.cb_ref.cdr_idle)
        cdr_idle_count_ref = 0;
      else if (cdr_idle_count_ref < 6)
        cdr_idle_count_ref++;
    end

    if (!expected_en_eff) begin
      cdr_fsm_state_ref = 0;
      cdr_edge_count_ref = 0;
      cdr_good_count_ref = 0;
      cdr_bad_count_ref = 0;
      cdr_timeout_count_ref = 0;
    end
    else if (vif.cb_ref.cdr_ce) begin
      case (cdr_fsm_state_ref)
        0: begin
          cdr_edge_count_ref = 0;
          cdr_good_count_ref = 0;
          cdr_bad_count_ref = 0;
          cdr_timeout_count_ref = 0;
          if (vif.cb_ref.ted_valid) begin
            cdr_edge_count_ref = 1;
            cdr_fsm_state_ref = 1;
          end
        end
        1: begin
          cdr_timeout_count_ref++;
          if (vif.cb_ref.ted_valid) begin
            if (cdr_edge_count_ref != 7) cdr_edge_count_ref++;
            if (err_small) begin
              if (cdr_good_count_ref != 3) cdr_good_count_ref++;
            end
            else cdr_good_count_ref = 0;
          end
          if (se0_ok)
            cdr_fsm_state_ref = 3;
          else if (lock_ev) begin
            cdr_fsm_state_ref = 2;
            cdr_bad_count_ref = 0;
          end
          else if (timeout_ev)
            cdr_fsm_state_ref = 0;
        end
        2: begin
          if (vif.cb_ref.ted_valid) begin
            if (err_large) cdr_bad_count_ref = (cdr_bad_count_ref + 1) & 3;
            else cdr_bad_count_ref = 0;
          end
          if (se0_ok)
            cdr_fsm_state_ref = 3;
          else if (drop_ev)
            cdr_fsm_state_ref = 0;
        end
        3: begin
          if (idle_ok)
            cdr_fsm_state_ref = 0;
        end
        default: begin
          cdr_fsm_state_ref = 0;
          cdr_edge_count_ref = 0;
          cdr_good_count_ref = 0;
          cdr_bad_count_ref = 0;
          cdr_timeout_count_ref = 0;
        end
      endcase
    end

    // The instantiated LS/FS CDR has no native HS recovered-clock path.
    // HS integration remains mandatory: enabling HS receive without a valid
    // 480-Mbit/s sample strobe is still a required DUT failure.
    if ((vif.cb_ref.speed == 2'b10) && (vif.cb_ref.analog_enable === 1'b1) &&
        (vif.cb_ref.sample_valid !== 1'b1) && !cdr_hs_failure_reported) begin
      report_check_error("CDR_HS_RX", "HS receiver enabled but no recovered/sample-valid strobe is provided for 480-Mbit/s operation");
      cdr_hs_failure_reported = 1;
    end
    if ((vif.cb_ref.speed != 2'b10) || (vif.cb_ref.analog_enable !== 1'b1))
      cdr_hs_failure_reported = 0;
  endtask

  task automatic capture_tx_events();
    forever begin
      @(vif.cb_ref);
      pending_sie_hs = (vif.cb_ref.rst_n === 1'b1) &&
                       (vif.cb_ref.sie_valid === 1'b1) &&
                       (vif.cb_ref.sie_ready === 1'b1);
      pending_sie_data = vif.cb_ref.sie_data;
      pending_sie_sop = vif.cb_ref.sie_sop;
      pending_sie_eop = vif.cb_ref.sie_eop;
      pending_fifo_pop = (vif.cb_ref.rst_n === 1'b1) &&
                         (vif.cb_ref.fifo_pop === 1'b1) &&
                         (vif.cb_ref.fifo_valid === 1'b1);
    end
  endtask

  task run_phase(uvm_phase phase);
    error_count = 0;
    error_count_by_id.delete();
    first_error_by_id.delete();
    error_reported_by_id.delete();
    tx_piso_checks = 0;
    tx_stuff_checks = 0;
    tx_nrzi_checks = 0;
    tx_line_checks = 0;
    tx_eop_checks = 0;
    rx_line_checks = 0;
    rx_sync_eop_checks = 0;
    rx_reset_checks = 0;
    rx_nrzi_checks = 0;
    rx_unstuff_checks = 0;
    rx_sipo_checks = 0;
    rx_ctrl_checks = 0;
    cdr_oversample_checks = 0;
    cdr_phase_checks = 0;
    tx_piso_errors = 0;
    tx_stuff_errors = 0;
    tx_nrzi_errors = 0;
    tx_line_errors = 0;
    tx_eop_errors = 0;
    rx_line_errors = 0;
    rx_sync_eop_errors = 0;
    rx_nrzi_errors = 0;
    rx_unstuff_errors = 0;
    rx_sipo_errors = 0;
    rx_ctrl_errors = 0;
    rx_reset_errors = 0;
    cdr_errors = 0;
    tx_fifo_checks = 0;
    tx_fifo_errors = 0;
    rx_analog_checks = 0;
    rx_analog_errors = 0;

    vif.tx_piso_checks = 0;
    vif.tx_stuff_checks = 0;
    vif.tx_nrzi_checks = 0;
    vif.tx_line_checks = 0;
    vif.tx_eop_checks = 0;
    vif.rx_line_checks = 0;
    vif.rx_sync_eop_checks = 0;
    vif.rx_reset_checks = 0;
    vif.rx_nrzi_checks = 0;
    vif.rx_unstuff_checks = 0;
    vif.rx_sipo_checks = 0;
    vif.rx_ctrl_checks = 0;
    vif.cdr_oversample_checks = 0;
    vif.cdr_phase_checks = 0;
    vif.internal_error_count = 0;
    vif.tx_fifo_checks = 0;
    vif.tx_fifo_errors = 0;
    vif.rx_analog_checks = 0;
    vif.rx_analog_errors = 0;
    vif.tx_piso_errors = 0;
    vif.tx_stuff_errors = 0;
    vif.tx_nrzi_errors = 0;
    vif.tx_line_errors = 0;
    vif.tx_eop_errors = 0;
    vif.rx_line_errors = 0;
    vif.rx_sync_eop_errors = 0;
    vif.rx_nrzi_errors = 0;
    vif.rx_unstuff_errors = 0;
    vif.rx_sipo_errors = 0;
    vif.rx_ctrl_errors = 0;
    vif.rx_reset_errors = 0;
    vif.cdr_errors = 0;

    reset_reference_models();
    fork
      capture_tx_events();
      begin : checker_sampling_loop
        forever begin
          @(negedge vif.clk);
          if (vif.cb_ref.rst_n !== 1'b1) begin
            // cb_ref is the pre-edge snapshot captured by the posedge
            // clocking block. Each reference block models the value that its
            // own RTL sequential block samples on this edge. The synchronizer
            // references continue shifting because those flops have no reset.
            reset_reference_models();
            // Predict the post-edge state of the resettable CDR sub-blocks
            // from the same pre-edge inputs that their RTL flops consume.
            cdr_rx_s_ref = vif.cb_ref.rx_sync;
            cdr_dg_count = 0;
            cdr_shift_ref = {40{vif.cb_ref.rx_s}};
            cdr_window_ref = {40{vif.cb_ref.rx_s}};
            cdr_rx_s_d_ref = vif.cb_ref.rx_s;
            cdr_oversample_ref_initialized = 1;
            // The raw 2FF synchronizers intentionally have no reset.
            cdr_rx_ff1_ref = cdr_rx_ff0_ref;
            cdr_rx_ff0_ref = vif.cb_ref.rx_serial;
            cdr_dp_ff1_ref = cdr_dp_ff0_ref;
            cdr_dp_ff0_ref = vif.cb_ref.afe_dp;
            cdr_dn_ff1_ref = cdr_dn_ff0_ref;
            cdr_dn_ff0_ref = vif.cb_ref.afe_dm;
            cdr_sync_ref_initialized = 1;
          end
          else begin
            check_tx_path();
            check_rx_path();
            check_cdr_path();
            vif.tx_piso_checks = tx_piso_checks;
            vif.tx_stuff_checks = tx_stuff_checks;
            vif.tx_nrzi_checks = tx_nrzi_checks;
            vif.tx_line_checks = tx_line_checks;
            vif.tx_eop_checks = tx_eop_checks;
            vif.rx_line_checks = rx_line_checks;
            vif.rx_sync_eop_checks = rx_sync_eop_checks;
            vif.rx_reset_checks = rx_reset_checks;
            vif.rx_nrzi_checks = rx_nrzi_checks;
            vif.rx_unstuff_checks = rx_unstuff_checks;
            vif.rx_sipo_checks = rx_sipo_checks;
            vif.rx_ctrl_checks = rx_ctrl_checks;
            vif.cdr_oversample_checks = cdr_oversample_checks;
            vif.cdr_phase_checks = cdr_phase_checks;
            vif.internal_error_count = error_count;
            vif.tx_piso_errors = tx_piso_errors;
            vif.tx_stuff_errors = tx_stuff_errors;
            vif.tx_nrzi_errors = tx_nrzi_errors;
            vif.tx_line_errors = tx_line_errors;
            vif.tx_eop_errors = tx_eop_errors;
            vif.rx_line_errors = rx_line_errors;
            vif.rx_sync_eop_errors = rx_sync_eop_errors;
            vif.rx_nrzi_errors = rx_nrzi_errors;
            vif.rx_unstuff_errors = rx_unstuff_errors;
            vif.rx_sipo_errors = rx_sipo_errors;
            vif.rx_ctrl_errors = rx_ctrl_errors;
            vif.rx_reset_errors = rx_reset_errors;
            vif.cdr_errors = cdr_errors;
            vif.tx_fifo_checks = tx_fifo_checks;
            vif.tx_fifo_errors = tx_fifo_errors;
            vif.rx_analog_checks = rx_analog_checks;
            vif.rx_analog_errors = rx_analog_errors;
          end
        end
      end
    join
  endtask

  function void report_phase(uvm_phase phase);
    super.report_phase(phase);
    `uvm_info("USB_INT_CHK", $sformatf("Internal checker summary: errors=%0d TX_FIFO=%0d TX_PISO=%0d TX_STUFF=%0d TX_NRZI=%0d TX_LINE/MUX=%0d TX_EOP=%0d RX_ANALOG=%0d RX_LINE=%0d RX_SYNC_EOP=%0d RX_NRZI=%0d RX_UNSTUFF=%0d RX_SIPO=%0d RX_CTRL=%0d RX_RESET=%0d CDR_OS=%0d CDR_FULL=%0d",
      error_count, tx_fifo_checks, tx_piso_checks, tx_stuff_checks, tx_nrzi_checks, tx_line_checks, tx_eop_checks,
      rx_analog_checks, rx_line_checks, rx_sync_eop_checks, rx_nrzi_checks, rx_unstuff_checks, rx_sipo_checks, rx_ctrl_checks,
      rx_reset_checks, cdr_oversample_checks, cdr_phase_checks), UVM_NONE)
    `uvm_info("USB_INT_CHK", $sformatf("Mismatch counts by block: TX_FIFO=%0d TX_PISO=%0d TX_STUFF=%0d TX_NRZI=%0d TX_LINE/MUX=%0d TX_EOP=%0d RX_ANALOG=%0d RX_LINE=%0d RX_SYNC_EOP=%0d RX_NRZI=%0d RX_UNSTUFF=%0d RX_SIPO=%0d RX_CTRL=%0d RX_RESET=%0d CDR=%0d",
      tx_fifo_errors, tx_piso_errors, tx_stuff_errors, tx_nrzi_errors, tx_line_errors, tx_eop_errors,
      rx_analog_errors, rx_line_errors, rx_sync_eop_errors, rx_nrzi_errors, rx_unstuff_errors, rx_sipo_errors,
      rx_ctrl_errors, rx_reset_errors, cdr_errors), UVM_NONE)
    foreach (error_count_by_id[id]) begin
      `uvm_info("USB_INT_CHK", $sformatf("CHECK_ID=%s mismatches=%0d first_failure=%s", id, error_count_by_id[id], first_error_by_id[id]), UVM_NONE)
    end
    if (error_count != 0)
      `uvm_error("USB_INT_CHK", $sformatf("Internal reference checking detected %0d DUT mismatches", error_count))
    else
      `uvm_info("USB_INT_CHK", "No mismatches were detected by the implemented internal reference checks", UVM_NONE)
  endfunction
endclass
