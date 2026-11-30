# UART-style USB slave model

`usb_slave_model.sv` extends the active bus agent and contains two directions:

- `send_packet(bytes, se0_bits, hs_sof_eop)` and `respond_after_tx(bytes)` use the physical-line driver to send LS/FS/HS USB SYNC, NRZI data, stuffed zeros and EOP into the DUT RX pins through the resolved D+/D- bus. `send_fault_packet(bytes, fault_kind)` also generates malformed PHY traffic. At LS/FS/HS the model publishes expected received bytes on `rxd_sent_ap`; an absent or incorrect DUT RX result is a scoreboard failure.
- Its `tx_wire_checker` listens to DUT `dp`, `dm`, and `tx_valid`. It checks every symbol against accepted SIE bytes, then independently decodes the observed symbols back into bytes, removes stuffing, and publishes them on `txd_rcvd_ap`. The environment connects both ports to the scoreboard, which compares decoded TX bytes against accepted SIE bytes and expected RX bytes against `DataOut`.

The peer sends and checks line traffic at LS, FS and HS, including the HS SOF EOP and a response after DUT TX. The peer sends scored RX packets at LS, FS and HS. The testbench does not waive HS receive: if the DUT fails to recover an HS packet, the RX scoreboard must report FAIL. The independent CDR/HS timing and internal-block monitors remain mandatory before sign-off.
