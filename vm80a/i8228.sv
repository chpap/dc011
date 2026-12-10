`timescale 1ns/1ps
// ============================================================================
// i8228 system controller and bus driver, synchronous model.
//
// Everything runs on clk_i, the clock the vm80a core runs on, so there are no
// derived clocks, no edge-triggered toggles and no incomplete sensitivity
// lists (the earlier model ended the read strobes with logic that only worked
// in simulation; in synthesis MEMR/IOR/INTA stayed low into the next cycle).
//
// Status byte: the 8080 puts it on its data bus while SYNC is high. It is
// sampled on every clock while SYNC is high and the last sample is kept when
// SYNC falls (the 8228 latches it on STSTB, during the same window).
//
// Strobes (as on the 8228):
//   MEMR = status MEMR (D7) and DBIN      IOR  = status INP (D6) and DBIN
//   INTA = status INTA (D0) and DBIN
//   MEMW = WR and status WO (D1 low) and not OUT (D4)
//   IOW  = WR and status WO (D1 low) and OUT (D4)
// Read strobes start two clocks after DBIN rises and end with it, so they
// never outlast the cycle's address. Write strobes start one clock after the write
// data has been latched onto db_o, and db_o holds that value after the strobe
// ends (it only changes during the next write), so registers clocked by
// either edge of a write strobe see stable data.
//
// While HLDA is high the CPU sees the last read-bus value from before HOLD
// was acknowledged (the old model latched it on HLDA rising).
//
// n_stsb_i and n_busen_i are kept for port compatibility; n_busen_i (tied to
// HLDA) blocks the write strobes.
// ============================================================================
module i8228 #(
    parameter D_DELAY = 2   // clk_i cycles of delay on read data to the CPU
)(
    input           clk_i,
    input           dbin_i,
    input           n_wr_i,
    input           n_stsb_i,
    input           sync_i,
    input           hlda_i,
    input           n_busen_i,
    input [7:0]     d_i,  // from the 8080 (status, then write data)
    output [7:0]    d_o,  // to the 8080
    input [7:0]     db_i, // from the system bus
    output reg [7:0] db_o = 8'h00, // to the system bus
    output          n_memr_o,
    output reg      n_memw_o = 1'b1,
    output          n_ior_o,
    output reg      n_iow_o  = 1'b1,
    output          n_inta_o);

    reg [7:0] status_cap = 8'h00;
    reg [7:0] status     = 8'h02;   // WO high: no write until a real status
    reg       sync_q     = 1'b0;
    reg       dbin_q     = 1'b0;
    reg       dbin_qq    = 1'b0;
    reg       wr_q       = 1'b0;
    reg [7:0] db_held    = 8'h00;

    wire wr_act = ~n_wr_i & ~n_busen_i;

    always @(posedge clk_i) begin
        // status byte
        sync_q <= sync_i;
        if (sync_i)
            status_cap <= d_i;
        if (sync_q & ~sync_i)
            status <= status_cap;

        dbin_q  <= dbin_i;
        dbin_qq <= dbin_q;

        // write data, then write strobes one clock later
        if (wr_act)
            db_o <= d_i;
        wr_q     <= wr_act;
        n_memw_o <= ~(wr_act & wr_q & ~status[1] & ~status[4]);
        n_iow_o  <= ~(wr_act & wr_q & ~status[1] &  status[4]);

        // read bus as seen by the CPU while HOLD is acknowledged
        if (~hlda_i)
            db_held <= db_i;
    end

    // Read strobes. They start two clocks after DBIN rises, one clock after
    // the status register has settled, and end on the clock DBIN falls (on
    // that clock the 8080 may float the address for HOLD). At each change
    // only one input of these gates moves, so they do not glitch.
    wire rd_en = dbin_i & dbin_qq;
    assign n_memr_o = ~(status[7] & rd_en);
    assign n_ior_o  = ~(status[6] & rd_en);
    assign n_inta_o = ~(status[0] & rd_en);

    // Read data to the CPU goes through D_DELAY clk_i registers (as in
    // d1a3b23). This takes the address -> decode -> memory/IO mux path out
    // of the CPU's single-cycle timing; DBIN lasts tens of clocks, so the
    // CPU still samples settled data.
    reg [7:0] d_pipe [0:D_DELAY-1];
    integer k;
    always @(posedge clk_i) begin
        d_pipe[0] <= hlda_i ? db_held : db_i;
        for (k = 1; k < D_DELAY; k = k + 1)
            d_pipe[k] <= d_pipe[k-1];
    end
    assign d_o = d_pipe[D_DELAY-1];

endmodule
