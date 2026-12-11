// Replays stim.txt into the original i8251_async.sv, prints outputs per clock
module tb;
  reg clk=0, reset, cs, a0, wr, rd, txc, rxc, rxd, cts_n, dsr_n; reg [7:0] din;
  wire [7:0] dout; wire txd, rts_n, dtr_n;
  integer fi, fo, c;
  i8251_async dut(.clk(clk),.reset(reset),.cs(cs),.a0(a0),.wr(wr),.rd(rd),.din(din),.dout(dout),
    .txc(txc),.rxc(rxc),.txd(txd),.rxd(rxd),.rts_n(rts_n),.dtr_n(dtr_n),.cts_n(cts_n),.dsr_n(dsr_n));
  initial begin
    fi=$fopen("stim.txt","r"); fo=$fopen("out_sv.txt","w");
    while (!$feof(fi)) begin
      c=$fscanf(fi,"%d %d %d %d %d %h %d %d %d %d %d\n",reset,cs,a0,wr,rd,din,txc,rxc,rxd,cts_n,dsr_n);
      #1; $fwrite(fo,"%02h %b %b %b\n",dout,txd,rts_n,dtr_n);
      clk=1; #1 clk=0;
    end
    $fclose(fo); $finish;
  end
endmodule
