-- ============================================================================
-- DC011 dot clock switching test.
--
-- Switches the DC011 between 80 and 132 columns 400 times (DC011 writes of
-- 0 and 1), each at a different phase of the clocks, and checks that the
-- dot clock output never has a high or low pulse shorter than half a 24 MHz
-- period. That is what the BUFGMUX clock multiplexers in dc011.vhd guarantee;
-- the previous fabric multiplexers produced runt pulses here.
--
-- Needs the BUFGMUX simulation model (tb/bufgmux_sim.vhd). Run with:
--   make dc011_clkswitch
-- ============================================================================
library ieee; use ieee.std_logic_1164.all; use work.dc0112_pkg.all;
entity dc011_clkswitch_tb is end;
architecture sim of dc011_clkswitch_tb is
  constant T24 : time := 41.53962 ns;
  signal clk100, clk24, clk16 : std_ulogic := '0';
  signal d0 : std_ulogic := '0'; signal n_vid_wr : std_ulogic := '1';
  signal LBA : std_ulogic_vector(7 downto 0);
  signal dot, cclk, nwlb, vsr, nald, nhd, hbl, vrst, vdr, nvbl, csync, acnt : std_ulogic;
  signal done : boolean := false;
begin
  clk24  <= not clk24  after T24 / 2 when not done;
  clk100 <= not clk100 after 5 ns    when not done;
  dot16: process begin
    wait for T24 / 2;
    while not done loop clk16 <= '1'; wait for T24*3/4; clk16 <= '0'; wait for T24*3/4; end loop; wait;
  end process;
  dut: dc011 port map (clk_i => clk100, clk24_i => clk24, clk16_i => clk16, n_rst_i => '1',
    d0_i => d0, d1_i => '0', n_vid_wr_i => n_vid_wr, dw_i => '0', hold_req_i => '0', LBA_o => LBA,
    dot_clock_o => dot, char_clk_o => cclk, n_write_lb_o => nwlb, vsr_ld_o => vsr,
    n_addr_ld_o => nald, n_hdrive_o => nhd, hblank_o => hbl, vrst_o => vrst,
    vdrive_o => vdr, n_vblank_o => nvbl, comp_sync_o => csync, addr_count_o => acnt);
  stim: process begin
    for i in 1 to 400 loop
      wait for 1003.7 ns;                -- steps through every clock phase
      if i mod 2 = 1 then d0 <= '1'; else d0 <= '0'; end if;  -- 132 col / 80 col
      n_vid_wr <= '0'; wait for 400 ns; n_vid_wr <= '1';
    end loop;
    done <= true; wait;
  end process;
  meas: process
    variable tr, tf : time := 0 ns; variable min_hi, min_lo : time := 1 sec;
  begin
    wait for 500 ns;
    loop
      wait on dot, done until true;
      exit when done;
      if dot = '1' then if tf > 0 ns and now - tf < min_lo then min_lo := now - tf; end if; tr := now;
      elsif dot = '0' then if tr > 0 ns and now - tr < min_hi then min_hi := now - tr; end if; tf := now; end if;
    end loop;
    report "dot_clock shortest high " & time'image(min_hi) & ", shortest low " & time'image(min_lo);
    -- No pulse may be shorter than half a 24 MHz period (the shortest normal
    -- phase of any dot clock), less 1 ns of margin.
    assert min_hi >= T24 / 2 - 1 ns and min_lo >= T24 / 2 - 1 ns
      report "DC011 CLOCK SWITCH FAILED: runt pulse on dot_clock" severity failure;
    report "DC011 CLOCK SWITCH PASSED";
    wait;
  end process;
end;
