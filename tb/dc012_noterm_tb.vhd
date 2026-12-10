-- ============================================================================
-- DC012 DMA without a terminator (tb/dc012_noterm_tb.vhd).
--
-- DC011 and DC012 wired as on sheet BV4, as in dc012_dma_tb, but TERM L never
-- goes low: this is the screen RAM as the power-up RAM test leaves it (all
-- zeros), which the firmware DMAs while it runs its self-tests. TM 4.6.3.6:
-- without a terminator HOLD REQUEST is turned off by the next falling edge of
-- H CLK. The CPU must keep getting the bus.
--
-- Checks, over NSCAN scans after the first VERT RESET:
--   * HOLD REQ H never stays high for more than one scan plus a few
--     character clocks;
--   * after it falls it stays low for at least most of a scan (no
--     re-assertion in the same blank);
--   * exactly one ADDR LD L pulse per HOLD REQ H;
--   * HOLD REQ H keeps being requested (DMA is not simply switched off).
--
-- Generics: COLS132, DWLINE, DHLINE as in dc012_dma_tb. SCROLL = 1 sets the
-- scroll attribute (RV at ADDR LD) on every line; VERT RESET clears it, so
-- the scroll flip-flop changes at the first boundary of every field and the
-- new scroll zone flip-flop forces a DMA, the case that used to lock up.
-- Run with:  make dc012_noterm
-- ============================================================================
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.dc0112_pkg.all;

entity dc012_noterm_tb is
  generic (COLS132 : integer := 0; DWLINE : integer := 0; DHLINE : integer := 0; SCROLL : integer := 0);
end entity;

architecture sim of dc012_noterm_tb is
  constant T24   : time := 41.53962 ns;
  constant NSCAN : integer := 60;
  signal clk100, clk24, clk16 : std_ulogic := '0';
  signal d : std_ulogic_vector(7 downto 0) := (others => '0');
  signal n_vid_wr : std_ulogic := '1';
  signal LBA : std_ulogic_vector(7 downto 0);
  signal dot, cclk, nwlb, vsr, nald, nhd, hbl, vrst, vdr, nvbl, csync, acnt : std_ulogic;
  signal hold_req, vfi, v1, v2 : std_ulogic;
  signal sc : std_ulogic_vector(3 downto 0);
  signal n_dh, n_dw : std_ulogic := '1';
  signal dw_h : std_ulogic;
  signal scroll_attr : std_ulogic;
  signal done : boolean := false;
begin
  clk24  <= not clk24  after T24 / 2 when not done;
  clk100 <= not clk100 after 5 ns    when not done;
  dot16: process
  begin
    wait for T24 / 2;
    while not done loop
      clk16 <= '1'; wait for T24 * 3 / 4;
      clk16 <= '0'; wait for T24 * 3 / 4;
    end loop;
    wait;
  end process;

  n_dh <= '0' when DHLINE > 0 else '1';
  n_dw <= '0' when DWLINE = 1 or DHLINE = 2 else '1';
  dw_h <= n_dw nand n_dh;
  scroll_attr <= '1' when SCROLL = 1 else '0';

  u11: dc011 port map (clk_i => clk100, clk24_i => clk24, clk16_i => clk16, n_rst_i => '1',
    d0_i => d(4), d1_i => d(5), n_vid_wr_i => n_vid_wr, dw_i => dw_h, hold_req_i => hold_req,
    LBA_o => LBA, dot_clock_o => dot, char_clk_o => cclk, n_write_lb_o => nwlb, vsr_ld_o => vsr,
    n_addr_ld_o => nald, n_hdrive_o => nhd, hblank_o => hbl, vrst_o => vrst, vdrive_o => vdr,
    n_vblank_o => nvbl, comp_sync_o => csync, addr_count_o => acnt);
  u12: dc012 port map (clk_i => clk100, dot_clock_i => dot, n_rst_i => '1', data_i => d(3 downto 0),
    n_vid_w2_i => '1', vrst_i => vrst, vf_intr_o => vfi, revvid_i => scroll_attr, n_d_h_i => n_dh,
    n_d_w_i => n_dw, n_addr_ld_i => nald, hold_req_o => hold_req, char_clk_i => cclk,
    hblank_i => hbl, scan_cnt_o => sc, vid1out_o => v1, vid2out_o => v2, n_term_i => '1',
    n_underline_i => '1', n_blink_i => '1', n_bold_i => '1', vid_in_i => '0');

  stim: process
  begin
    wait for 100 ns;
    if COLS132 = 1 then d <= x"10"; else d <= x"00"; end if;
    n_vid_wr <= '0'; wait for 400 ns; n_vid_wr <= '1'; wait for 500 ns;
    d <= x"20"; n_vid_wr <= '0'; wait for 400 ns; n_vid_wr <= '1';
    wait;
  end process;

  check: process
    variable errors : integer := 0;
    variable scans, holds, lds : integer := 0;
    variable cc_line : integer := 0;     -- character clocks per scan
    variable ncc : integer := 0;
    variable hi : boolean := false;
  begin
    wait until falling_edge(vrst);
    -- measure the scan length in character clocks
    wait until rising_edge(hbl);
    while true loop
      wait until rising_edge(cclk) or rising_edge(hbl);
      if rising_edge(hbl) then exit; end if;
      cc_line := cc_line + 1;
    end loop;
    hi := hold_req = '1';
    ncc := 0;
    while scans < NSCAN loop
      wait until rising_edge(cclk) or rising_edge(hbl) or hold_req'event or falling_edge(nald);
      if rising_edge(hbl) then
        scans := scans + 1;
      elsif falling_edge(nald) then
        lds := lds + 1;
      elsif hold_req'event then
        if hold_req = '1' then
          holds := holds + 1;
          if holds > 1 and ncc < cc_line / 2 then
            report "HOLD REQ back after only " & integer'image(ncc) & " character clocks low"
              severity error;
            errors := errors + 1;
          end if;
        else
          -- one ADDR LD L follows each HOLD REQ (checked at the next rise)
          null;
        end if;
        hi := hold_req = '1';
        ncc := 0;
      elsif rising_edge(cclk) then
        ncc := ncc + 1;
        if hi and ncc = cc_line + 8 then
          report "HOLD REQ high for more than one scan (" & integer'image(ncc)
            & " character clocks)" severity error;
          errors := errors + 1;
        end if;
      end if;
    end loop;
    if holds < NSCAN / 10 then
      report "only " & integer'image(holds) & " HOLD REQs in " & integer'image(NSCAN) & " scans"
        severity error;
      errors := errors + 1;
    end if;
    if lds < holds - 1 or lds > holds then
      report integer'image(lds) & " ADDR LD pulses for " & integer'image(holds) & " HOLD REQs"
        severity error;
      errors := errors + 1;
    end if;
    if errors = 0 then
      report "DC012 NO-TERMINATOR PASSED (132=" & integer'image(COLS132) & " dw=" & integer'image(DWLINE)
        & " dh=" & integer'image(DHLINE) & " scroll=" & integer'image(SCROLL) & ", " & integer'image(NSCAN) & " scans, "
        & integer'image(holds) & " HOLD REQs, " & integer'image(lds) & " ADDR LDs)";
    else
      report "DC012 NO-TERMINATOR FAILED: " & integer'image(errors) & " errors" severity failure;
    end if;
    done <= true;
    wait;
  end process;
end architecture;
