-- Replays stim.txt into i8251_async.vhd, writes outputs per clock
library ieee; use ieee.std_logic_1164.all; use std.textio.all; use ieee.std_logic_textio.all;
entity tb_equiv is end;
architecture sim of tb_equiv is
  signal clk, reset, cs, a0, wr, rd, txc, rxc, rxd, cts_n, dsr_n : std_logic := '0';
  signal din, dout : std_logic_vector(7 downto 0) := (others => '0');
  signal txd, rts_n, dtr_n : std_logic;
begin
  dut: entity work.i8251_async port map(clk => clk, reset => reset, cs => cs, a0 => a0, wr => wr, rd => rd, din => din, dout => dout,
    txc => txc, rxc => rxc, txd => txd, rxd => rxd, rts_n => rts_n, dtr_n => dtr_n, cts_n => cts_n, dsr_n => dsr_n,
    tx_empty_buf => open, tx_en => open, rx_rdy_o => open, rx_en => open, tx_empty => open);
  process
    file fi : text open read_mode is "stim.txt"; file fo : text open write_mode is "out_vhdl.txt";
    variable li, lo : line; variable i : integer; variable h : std_logic_vector(7 downto 0);
    function b(x : integer) return std_logic is begin if x = 1 then return '1'; else return '0'; end if; end;
    function c(x : std_logic) return character is begin if x = '1' then return '1'; elsif x = '0' then return '0'; else return 'x'; end if; end;
  begin
    while not endfile(fi) loop
      readline(fi, li);
      read(li, i); reset <= b(i); read(li, i); cs <= b(i); read(li, i); a0 <= b(i);
      read(li, i); wr <= b(i); read(li, i); rd <= b(i); hread(li, h); din <= h;
      read(li, i); txc <= b(i); read(li, i); rxc <= b(i); read(li, i); rxd <= b(i);
      read(li, i); cts_n <= b(i); read(li, i); dsr_n <= b(i);
      wait for 1 ns;
      hwrite(lo, dout); write(lo, ' '); write(lo, c(txd)); write(lo, ' ');
      write(lo, c(rts_n)); write(lo, ' '); write(lo, c(dtr_n));
      writeline(fo, lo);
      clk <= '1'; wait for 1 ns; clk <= '0';
    end loop;
    wait;
  end process;
end;
