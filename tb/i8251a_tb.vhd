-- Receiver/status-flag test for i8251a.vhd. Run with:
--   ghdl -a --std=08 i8251a.vhd tb/i8251a_tb.vhd && ghdl -e --std=08 tb_i8251a && ghdl -r --std=08 tb_i8251a
library ieee; use ieee.std_logic_1164.all;
entity tb_i8251a is end;
architecture sim of tb_i8251a is
  signal clk, rst : std_logic := '0';
  signal d_i, d_o : std_logic_vector(7 downto 0) := (others=>'0');
  signal n_cs, c_d, rd_n, wr_n : std_logic := '1';
  signal rxd, rxc : std_logic := '1';
  signal txd, txrdy, txempty, rxrdy, dtr, rts : std_logic;
  signal done : boolean := false;
begin
  clk <= not clk after 5 ns when not done;
  dut: entity work.i8251A port map(clk_i=>clk, reset_i=>rst, D_i=>d_i, D_o=>d_o,
    n_cs_i=>n_cs, c_d_i=>c_d, rd_n_i=>rd_n, wr_n_i=>wr_n, txd_i=>txd, txc_n_i=>'1',
    txrdy_o=>txrdy, txempty_o=>txempty, rxd_i=>rxd, rxc_n_i=>rxc, rxrdy_o=>rxrdy,
    n_dsr_i=>'1', n_dtr_o=>dtr, n_rts_o=>rts, n_cts_i=>'0');
  process
    procedure wr(cd: std_logic; v: std_logic_vector(7 downto 0)) is begin
      d_i<=v; c_d<=cd; n_cs<='0'; wr_n<='0'; wait until rising_edge(clk);
      wr_n<='1'; n_cs<='1'; wait until rising_edge(clk); end;
    procedure rd(cd: std_logic; v: out std_logic_vector(7 downto 0)) is begin
      c_d<=cd; n_cs<='0'; rd_n<='0'; wait until rising_edge(clk); wait until rising_edge(clk);
      v:=d_o; rd_n<='1'; n_cs<='1'; wait until rising_edge(clk); end;
    procedure sbit(b: std_logic) is begin   -- x1 mode: one rxc period per bit
      rxd<=b; for i in 1 to 4 loop wait until rising_edge(clk); end loop;
      rxc<='0'; for i in 1 to 4 loop wait until rising_edge(clk); end loop; rxc<='1'; end;
    procedure send(v: std_logic_vector(7 downto 0); stop: std_logic) is begin
      sbit('0'); sbit('0');   -- idle->start, start->data transitions
      for i in 0 to 7 loop sbit(v(i)); end loop; sbit(stop); rxd<='1';
      for i in 1 to 10 loop wait until rising_edge(clk); end loop; end;
    variable v : std_logic_vector(7 downto 0);
  begin
    rst<='1'; wait for 30 ns; wait until rising_edge(clk); rst<='0';
    wr('1', x"4D");  -- mode: x1, 8 bits, no parity, 1 stop
    wr('1', x"04");  -- command: RxE
    send(x"A5",'1');
    assert rxrdy='1' report "rxrdy not set" severity failure;
    rd('1',v); assert v(1)='1' and v(5 downto 3)="000" report "status1 bad" severity failure;
    rd('0',v); assert v=x"A5" report "data bad" severity failure;
    wait until rising_edge(clk);
    assert rxrdy='0' report "rxrdy not cleared" severity failure;
    send(x"11",'1'); send(x"22",'1');           -- overrun
    rd('1',v); assert v(4)='1' report "OE not set" severity failure;
    rd('0',v); assert v=x"22" report "data2 bad" severity failure;
    wr('1', x"14");  -- error reset + RxE
    rd('1',v); assert v(5 downto 3)="000" report "ER did not clear" severity failure;
    send(x"3C",'0');                             -- framing error
    rd('1',v); assert v(5)='1' and v(1)='1' report "FE/rxrdy not set" severity failure;
    report "ALL TESTS PASSED"; done<=true; wait;
  end process;
end;
