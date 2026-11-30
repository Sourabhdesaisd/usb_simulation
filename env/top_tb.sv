
//`timescale 1ns/1fs
module top_tb #(
  // Digital modeling choices for the differential receiver output when the
  // single-ended detectors report SE0/SE1. These are not electrical models.
  parameter logic AFE_SE0_SERIAL = 1'b0,
  parameter logic AFE_SE1_SERIAL = 1'b0
);

  import uvm_pkg::*;
  import usb_phy_pkg::*;
  import usb_phy_tb_pkg::*;

  localparam int WIDTH = 8;

  logic clk;

  // --------------------------------------------------
  // USB speed configuration
  // --------------------------------------------------

  speed_t selected_usb_speed;
  int unsigned usb_speed_arg;

  // --------------------------------------------------
  // UVM configuration objects
  // --------------------------------------------------

  usb_phy_env_config env_cfg;
  phy_agent_config phy_cfg;
  usb_bfm_agent_config usb_bfm_cfg;


  // --------------------------------------------------
  // PHY interface
  // --------------------------------------------------

  usb_phy_if #(
    .WIDTH(WIDTH)
  ) phy_if (
    .clk(clk)
  );


  // --------------------------------------------------
  // Shared USB bus interface
  // --------------------------------------------------

  usb_bus_if bus_if (
    .clk(clk)
  );

  // Passive internal hierarchy observation. This interface is testbench-only.
  usb_internal_if internal_if (
    .clk(clk)
  );


  // --------------------------------------------------
  // DUT: USB 2.0 PHY top
  // --------------------------------------------------

  phy_top #(
    .WIDTH(WIDTH)
  ) dut (

    // Clock and reset
    .clk              (clk),
    .rst_n            (phy_if.rst_n),
    .usb_speed        (phy_if.usb_speed),

    // Analog driver outputs
    .dp               (phy_if.dp),
    .dm               (phy_if.dm),
    .tx_valid         (phy_if.tx_valid),

    // Analog receiver inputs
    .analog_d_plus    (phy_if.analog_d_plus),
    .analog_d_minus   (phy_if.analog_d_minus),
    .analog_enable    (phy_if.analog_enable),
    .analog_serial    (phy_if.analog_serial),

    // SIE transmit interface
    .sof_packet       (phy_if.sof_packet),
    .sie_data         (phy_if.sie_data),
    .sie_valid        (phy_if.sie_valid),
    .sie_sop          (phy_if.sie_sop),
    .sie_eop           (phy_if.sie_eop),
    .sie_ready        (phy_if.sie_ready),

    // SIE receive interface
    .DataOut          (phy_if.DataOut),
    .RxValid          (phy_if.RxValid),
    .RxActive         (phy_if.RxActive),
    .RxError          (phy_if.RxError),
    .LineState        (phy_if.LineState),

    // RX packet markers
    .rx_sop           (phy_if.rx_sop),
    .rx_eop           (phy_if.rx_eop),

    // RX status
    .rx_stuff_err     (phy_if.rx_stuff_err),
    .rx_align_err     (phy_if.rx_align_err),
    .rx_line_err      (phy_if.rx_line_err),
    .rx_sync_err      (phy_if.rx_sync_err),
    .rx_bus_reset     (phy_if.rx_bus_reset)

  );


// DUT TX outputs
assign bus_if.phy_dp       = phy_if.dp;
assign bus_if.phy_dm       = phy_if.dm;
assign bus_if.phy_tx_valid = phy_if.tx_valid;


// Shared bus to DUT RX
assign phy_if.analog_d_plus  = bus_if.bus_dp;
assign phy_if.analog_d_minus = bus_if.bus_dm;

// Abstract the differential receiver from the resolved bus. The CDR consumes
// J=1, K=0; SE0/SE1 are separately detected from the D+/D- inputs. The default
// SE0/SE1 levels preserve the original peer model and can be overridden at
// elaboration when the AFE contract specifies different non-differential levels.
// Unknown speed, unknown lines, or simultaneous bus owners yield X rather than
// hiding contention. HS uses the USB 2.0 high-speed differential J/K polarity.
// The internal observation checker treats missing HS sample/receive behavior
// as a DUT failure; this abstraction does not waive HS receiver requirements.
function automatic logic afe_serial_from_bus(
  input logic d_plus,
  input logic d_minus,
  input speed_t speed,
  input logic contention
);
  if (contention !== 1'b0)
    return 1'bx;
  case (speed)
    LS, FS, HS: begin
      case ({d_plus, d_minus})
        2'b10: return (speed == LS) ? 1'b0 : 1'b1;
        2'b01: return (speed == LS) ? 1'b1 : 1'b0;
        2'b00: return AFE_SE0_SERIAL;
        2'b11: return AFE_SE1_SERIAL;
        default: return 1'bx;
      endcase
    end
    default: return 1'bx;
  endcase
endfunction

assign phy_if.analog_serial = afe_serial_from_bus(
  bus_if.bus_dp, bus_if.bus_dm, phy_if.usb_speed, bus_if.bus_contention
);
// Model the external analog receiver's local-TX squelch.
assign phy_if.analog_enable = phy_if.analog_enable_req ;//&& !phy_if.tx_valid;


// Common reset
assign bus_if.rst_n = phy_if.rst_n;
assign bus_if.usb_speed = phy_if.usb_speed;


// DUT internal bit tick observation
assign bus_if.bit_tick = dut.dut_tx.bit_tick;

// -------------------------------------------------------------------------
// Passive internal observation connections for independent UVM checkers.
// No internal signal is driven by the testbench through this interface.
// -------------------------------------------------------------------------
assign internal_if.rst_n   = phy_if.rst_n;
assign internal_if.speed   = phy_if.usb_speed;
assign internal_if.sie_data  = phy_if.sie_data;
assign internal_if.sie_valid = phy_if.sie_valid;
assign internal_if.sie_ready = phy_if.sie_ready;
assign internal_if.sie_sop   = phy_if.sie_sop;
assign internal_if.sie_eop   = phy_if.sie_eop;
assign internal_if.sof_packet = phy_if.sof_packet;

// TX path
assign internal_if.bit_tick       = dut.dut_tx.bit_tick;
assign internal_if.fifo_data      = dut.dut_tx.fifo_data;
assign internal_if.fifo_valid     = dut.dut_tx.fifo_valid;
assign internal_if.fifo_sop       = dut.dut_tx.fifo_sop;
assign internal_if.fifo_eop       = dut.dut_tx.fifo_eop;
assign internal_if.fifo_pop       = dut.dut_tx.fifo_pop;
assign internal_if.fifo_full      = dut.dut_tx.fifo_full;
assign internal_if.fifo_empty     = dut.dut_tx.fifo_empty;
assign internal_if.serial_out     = dut.dut_tx.serial_out;
assign internal_if.serial_valid   = dut.dut_tx.serial_valid;
assign internal_if.serial_sop     = dut.dut_tx.serial_sop;
assign internal_if.serial_last    = dut.dut_tx.serial_last;
assign internal_if.tx_busy        = dut.dut_tx.tx_busy;
assign internal_if.tx_underrun    = dut.dut_tx.tx_underrun;
assign internal_if.stuff_ready    = dut.dut_tx.stuff_ready;
assign internal_if.stuffed_bit    = dut.dut_tx.stuffed_bit;
assign internal_if.stuffed_valid  = dut.dut_tx.stuffed_valid;
assign internal_if.stuffed_sop    = dut.dut_tx.stuffed_sop;
assign internal_if.stuffed_last   = dut.dut_tx.stuffed_last;
assign internal_if.nrzi_bit       = dut.dut_tx.nrzi_bit;
assign internal_if.nrzi_valid     = dut.dut_tx.nrzi_valid;
assign internal_if.nrzi_last      = dut.dut_tx.nrzi_last;
assign internal_if.data_line_state = dut.dut_tx.data_line_state;
assign internal_if.data_line_valid = dut.dut_tx.data_line_valid;
assign internal_if.eop_start      = dut.dut_tx.eop_start;
assign internal_if.eop_line_state = dut.dut_tx.eop_line_state;
assign internal_if.eop_valid      = dut.dut_tx.eop_valid;
assign internal_if.eop_done       = dut.dut_tx.eop_done;
assign internal_if.eop_busy       = dut.dut_tx.eop_busy;
assign internal_if.tx_line_state  = dut.dut_tx.tx_line_state;
assign internal_if.tx_valid       = phy_if.tx_valid;
assign internal_if.dp             = phy_if.dp;
assign internal_if.dm             = phy_if.dm;

// RX datapath and controller
assign internal_if.d_plus       = dut.d_plus;
assign internal_if.d_minus      = dut.d_minus;
assign internal_if.sample_valid  = dut.recovered_bit_clk;
assign internal_if.line_j       = dut.dut_rx.line_j;
assign internal_if.line_k       = dut.dut_rx.line_k;
assign internal_if.line_se0     = dut.dut_rx.line_se0;
assign internal_if.line_se1     = dut.dut_rx.line_se1;
assign internal_if.sop_det      = dut.dut_rx.sop_det;
assign internal_if.eop_det      = dut.dut_rx.eop_det;
assign internal_if.sync_error  = dut.dut_rx.sync_error;
assign internal_if.sync_search_en = dut.dut_rx.sync_search_en;
assign internal_if.sym_bit      = dut.dut_rx.sym_bit;
assign internal_if.sym_valid    = dut.dut_rx.sym_valid;
assign internal_if.dec_sop      = dut.dut_rx.dec_sop;
assign internal_if.dec_eop      = dut.dut_rx.dec_eop;
assign internal_if.unst_sop     = dut.dut_rx.unst_sop;
assign internal_if.unst_eop     = dut.dut_rx.unst_eop;
assign internal_if.sipo_clear   = dut.dut_rx.sipo_clear;
assign internal_if.rx_pkt_active = dut.dut_rx.u_ctrl.pkt_active;
assign internal_if.rx_drain      = dut.dut_rx.u_ctrl.drain;
assign internal_if.rx_sop_eff    = dut.dut_rx.u_ctrl.sop_eff;
assign internal_if.rx_eop_eff    = dut.dut_rx.u_ctrl.eop_eff;
assign internal_if.rx_sop_d1     = dut.dut_rx.u_ctrl.sop_d1;
assign internal_if.rx_sop_d2     = dut.dut_rx.u_ctrl.sop_d2;
assign internal_if.rx_eop_d1     = dut.dut_rx.u_ctrl.eop_d1;
assign internal_if.rx_eop_d2     = dut.dut_rx.u_ctrl.eop_d2;
assign internal_if.rx_fin        = dut.dut_rx.u_ctrl.fin;
assign internal_if.nrzi_dec_out  = dut.dut_rx.nrzi_dec_out;
assign internal_if.dec_valid     = dut.dut_rx.dec_valid;
assign internal_if.unst_bit      = dut.dut_rx.unst_bit;
assign internal_if.unst_valid    = dut.dut_rx.unst_valid;
assign internal_if.stuff_err     = dut.dut_rx.stuff_err;
assign internal_if.sipo_data     = dut.dut_rx.sipo_data;
assign internal_if.sipo_valid    = dut.dut_rx.sipo_valid;
assign internal_if.sipo_busy     = dut.dut_rx.sipo_busy;
assign internal_if.sipo_bit_count = dut.dut_rx.sipo_bit_count;
assign internal_if.DataOut       = phy_if.DataOut;
assign internal_if.RxValid       = phy_if.RxValid;
assign internal_if.RxActive      = phy_if.RxActive;
assign internal_if.RxError       = phy_if.RxError;
assign internal_if.LineState     = phy_if.LineState;
assign internal_if.rx_sop        = phy_if.rx_sop;
assign internal_if.rx_eop        = phy_if.rx_eop;
assign internal_if.rx_stuff_err  = phy_if.rx_stuff_err;
assign internal_if.rx_align_err  = phy_if.rx_align_err;
assign internal_if.rx_line_err   = phy_if.rx_line_err;
assign internal_if.rx_sync_err   = phy_if.rx_sync_err;
assign internal_if.rx_bus_reset  = phy_if.rx_bus_reset;
assign internal_if.bus_reset_internal = dut.dut_rx.bus_reset;

// CDR datapath
assign internal_if.analog_enable = phy_if.analog_enable;
assign internal_if.rx_serial     = phy_if.analog_serial;
assign internal_if.afe_dp        = phy_if.analog_d_plus;
assign internal_if.afe_dm        = phy_if.analog_d_minus;
assign internal_if.bus_contention = bus_if.bus_contention;
assign internal_if.afe_se0_serial = AFE_SE0_SERIAL;
assign internal_if.afe_se1_serial = AFE_SE1_SERIAL;
assign internal_if.rx_sync       = dut.dut_cdr.rx_sync;
assign internal_if.rx_s          = dut.dut_cdr.rx_s;
assign internal_if.d_p_sync      = dut.dut_cdr.d_p_sync;
assign internal_if.d_n_sync      = dut.dut_cdr.d_n_sync;
assign internal_if.cdr_se0       = dut.dut_cdr.se0;
assign internal_if.cdr_se1       = dut.dut_cdr.se1;
assign internal_if.cdr_idle      = dut.dut_cdr.idle;
assign internal_if.sample_shift  = dut.dut_cdr.sample_shift;
assign internal_if.sample_window = dut.dut_cdr.sample_window;
assign internal_if.rx_s_d        = dut.dut_cdr.rx_s_d;
assign internal_if.edge_w        = dut.dut_cdr.edge_w;
assign internal_if.ted_value     = dut.dut_cdr.ted_value;
assign internal_if.ted_valid     = dut.dut_cdr.ted_valid;
assign internal_if.ted_phase_value = dut.dut_cdr.u_ted.phase_value;
assign internal_if.ted_error     = dut.dut_cdr.u_ted.error;
assign internal_if.ted_edge_q    = dut.dut_cdr.u_ted.edge_q;
assign internal_if.ted_bit_center_tick = dut.dut_cdr.u_ted.bit_center_tick;
assign internal_if.ted_phase_acc = dut.dut_cdr.u_ted.phase_acc;
assign internal_if.ted_phase_msb_d = dut.dut_cdr.u_ted.phase_msb_d;
assign internal_if.loop_delta    = dut.dut_cdr.loop_delta;
assign internal_if.p_term        = dut.dut_cdr.p_term;
assign internal_if.i_delta       = dut.dut_cdr.i_delta;
assign internal_if.i_state       = dut.dut_cdr.i_state;
assign internal_if.cdr_acc_reset = dut.dut_cdr.acc_reset | ~dut.dut_cdr.en_eff;
assign internal_if.cdr_fsm_acc_reset = dut.dut_cdr.acc_reset;
assign internal_if.cdr_loop_reset = dut.dut_cdr.loop_reset;
assign internal_if.cdr_gain_sel  = dut.dut_cdr.gain_sel;
assign internal_if.cdr_lf_valid  = dut.dut_cdr.lf_valid;
assign internal_if.phase         = dut.dut_cdr.phase;
assign internal_if.step_eff      = dut.dut_cdr.step_eff;
assign internal_if.phase_idx     = dut.dut_cdr.phase_idx;
assign internal_if.phase_frac    = dut.dut_cdr.phase_frac;
assign internal_if.bit_strobe    = dut.dut_cdr.bit_strobe;
assign internal_if.sample_tap    = dut.dut_cdr.sample_tap;
assign internal_if.recovered_data = dut.dut_cdr.recovered_data;
assign internal_if.rx_bit_valid  = dut.dut_cdr.rx_bit_valid;
assign internal_if.recovered_bit_clk = dut.recovered_bit_clk;
assign internal_if.locked        = dut.dut_cdr.locked;
assign internal_if.quality       = dut.dut_cdr.quality;
assign internal_if.cdr_fsm_state = dut.dut_cdr.fsm_state;
assign internal_if.cdr_ce        = dut.dut_cdr.ce;
assign internal_if.cdr_en_eff    = dut.dut_cdr.en_eff;

  // --------------------------------------------------
  // 480 MHz system clock
  // --------------------------------------------------

  initial begin : CLOCK_GENERATION

    clk = 1'b0;

    forever #1.041666667 clk = ~clk;

  end


  // --------------------------------------------------
  // Reset generation
  // --------------------------------------------------

  initial begin : RESET_GENERATION

    // Assert reset at simulation time zero.
    phy_if.rst_n = 1'b0;

    // Hold reset for 10 clock cycles.
    repeat (10) @(posedge clk);

    // Release reset on falling edge.
    @(negedge clk);

    phy_if.rst_n = 1'b1;

    $display(
      "[TB_TOP] Reset released at time %0t",
      $time
    );

  end


  // --------------------------------------------------
  // USB speed selection and UVM initialization
  // --------------------------------------------------

  initial begin : TB_INITIALIZATION

    // ----------------------------------------------
    // Default USB speed: Full Speed
    // ----------------------------------------------

    usb_speed_arg = 1;
    selected_usb_speed = FS;

    if ($value$plusargs("USB_SPEED=%d", usb_speed_arg)) begin

      case (usb_speed_arg)

        0: selected_usb_speed = LS;
        1: selected_usb_speed = FS;
        2: selected_usb_speed = HS;

        default: begin

          $fatal(
            1,
            "[TB_TOP] Invalid USB_SPEED=%0d. Use 0=LS, 1=FS, 2=HS",
            usb_speed_arg
          );

        end

      endcase

    end
    else begin

      $display(
        "[TB_TOP] USB_SPEED not supplied. Defaulting to FS"
      );

    end


    // ----------------------------------------------
    // Initialize DUT input signals
    // ----------------------------------------------

    phy_if.usb_speed     = selected_usb_speed;

    phy_if.sof_packet    = 1'b0;
    phy_if.sie_data      = '0;
    phy_if.sie_valid     = 1'b0;
    phy_if.sie_sop       = 1'b0;
    phy_if.sie_eop       = 1'b0;

    phy_if.analog_enable_req = 1'b0;


    // ----------------------------------------------
    // Initialize external USB BFM driver
    // ----------------------------------------------

    bus_if.device_dp = 1'b1;
    bus_if.device_dm = 1'b0;
    bus_if.device_oe = 1'b0;


    // ----------------------------------------------
    // Create configuration objects
    // ----------------------------------------------

    env_cfg = usb_phy_env_config::type_id::create(
      "env_cfg"
    );

    phy_cfg = phy_agent_config::type_id::create(
      "phy_cfg"
    );

    usb_bfm_cfg = usb_bfm_agent_config::type_id::create(
      "usb_bfm_cfg"
    );


    // ----------------------------------------------
    // PHY agent configuration
    // ----------------------------------------------

    phy_cfg.vif = phy_if;

    phy_cfg.is_active      = UVM_ACTIVE;
    phy_cfg.enable_driver  = 1'b1;
    phy_cfg.enable_monitor = 1'b1;

    phy_cfg.set_speed(selected_usb_speed);


    // ----------------------------------------------
    // USB BFM agent configuration
    // ----------------------------------------------

    usb_bfm_cfg.bus_vif = bus_if;
    usb_bfm_cfg.phy_vif = phy_if;

    usb_bfm_cfg.is_active      = UVM_ACTIVE;
    usb_bfm_cfg.enable_driver  = 1'b1;
    usb_bfm_cfg.enable_monitor = 1'b1;

    usb_bfm_cfg.set_speed(selected_usb_speed);


    // ----------------------------------------------
    // Environment configuration
    // ----------------------------------------------

    env_cfg.phy_cfg     = phy_cfg;
    env_cfg.usb_bfm_cfg = usb_bfm_cfg;

    env_cfg.enable_phy_agent     = 1'b1;
    env_cfg.enable_usb_bfm_agent = 1'b1;
    env_cfg.enable_scoreboard    = 1'b1;

    env_cfg.set_speed(selected_usb_speed);


    // ----------------------------------------------
    // Configuration validation
    // ----------------------------------------------

    phy_cfg.check_config();
    usb_bfm_cfg.check_config();
    env_cfg.check_config();


    // ----------------------------------------------
    // Publish configuration objects
    // ----------------------------------------------

    uvm_config_db#(usb_phy_env_config)::set(
      null,
      "uvm_test_top",
      "env_cfg",
      env_cfg
    );

    // Publish the passive hierarchy observer interface to the UVM checker.
    uvm_config_db#(virtual usb_internal_if)::set(
      null,
      "uvm_test_top.env.internal_checker",
      "vif",
      internal_if
    );
    uvm_config_db#(virtual usb_internal_if)::set(
      null,
      "uvm_test_top.env.scoreboard",
      "internal_vif",
      internal_if
    );


    // ----------------------------------------------
    // Print selected configuration
    // ----------------------------------------------

    $display("");
    $display("==============================================");
    $display("         USB PHY UVM CONFIGURATION");
    $display("==============================================");

    case (selected_usb_speed)

      LS: $display("[TB_TOP] USB SPEED : LOW SPEED");
      FS: $display("[TB_TOP] USB SPEED : FULL SPEED");
      HS: $display("[TB_TOP] USB SPEED : HIGH SPEED");

      default: $display("[TB_TOP] USB SPEED : INVALID");

    endcase

    $display(
      "[TB_TOP] USB_SPEED argument : %0d",
      usb_speed_arg
    );

    $display(
      "[TB_TOP] PHY agent enabled   : %0b",
      env_cfg.enable_phy_agent
    );

    $display(
      "[TB_TOP] USB BFM enabled     : %0b",
      env_cfg.enable_usb_bfm_agent
    );

    $display(
      "[TB_TOP] Scoreboard enabled  : %0b",
      env_cfg.enable_scoreboard
    );

    $display("==============================================");
    $display("");


    // ----------------------------------------------
    // Start UVM at simulation time zero
    // ----------------------------------------------

    $display(
      "[TB_TOP] Calling run_test at time %0t",
      $time
    );

    run_test();

  end


  // --------------------------------------------------
  // SimVision waveform dump
  // --------------------------------------------------

  initial begin : WAVEFORM_DUMP

    $shm_open("wave.shm");
    $shm_probe("ACTMF");

  end


endmodule

