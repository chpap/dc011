-- ============================================================================
-- Self-checking DMA testbench for the DC012 (dc012.vhd) driven by the DC011,
-- wired as on sheet BV4 of the VT100 print set.
--
-- The testbench plays the part of BV5: TERM L goes low for one character
-- NCH character clocks after HOLD REQ H rises, as the terminator byte does at
-- the end of a line. D WIDTH L / D HEIGHT L are fixed for every line.
--
-- Checks, after the first VERT RESET:
--   * scan count at each rising edge of HORIZ BLANK H follows TM Table 4-6-3
--     for normal lines: 15, 0, 1, ... 8, 15, 0, ...  (divide-by-10 counters)
--   * HOLD REQ H rises only on the scan whose scan count is 15 (the first scan
--     of a character line), so every 10 scans, and never anywhere else
--     (no glitch pulses)
--   * HOLD REQ H lasts until the terminator: NCH + 1 character clocks, plus 2
--     on double-width lines (TM 4.6.3.7)
--   * exactly one ADDR LD L pulse per HOLD REQ H
--   * DC011 ADDR CNT H: 3 pulses before HORIZ BLANK H falls on single-width
--     lines and 1 on double-width lines (every other pulse deleted, starting
--     with the first), in both column modes (TM Figure 4-6-8)
--   * DC011 double width: DW H stored by ADDR LD L takes effect at the next
--     HOLD REQ H (TM 4.6.2.12)
--
-- Generics: COLS132 = 1 for 132 columns, DWLINE = 1 for double-width lines.
-- Run with:  make dc012_dma
-- ============================================================================
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.dc0112_pkg.all;

entity dc012_dma_tb is
  generic (COLS132 : integer := 0; DWLINE : integer := 0);
end entity;

architecture sim of dc012_dma_tb is
  constant T24  : time := 41.53962 ns;   -- 24.0734 MHz crystal
  constant NCH  : integer := 83;         -- terminator position after HOLD REQ
  constant NROW : integer := 12;         -- character lines checked
  signal clk100, clk24, clk16 : std_ulogic := '0';
  signal d : std_ulogic_vector(7 downto 0) := (others => '0');
  signal n_vid_wr, n_vid_w2 : std_ulogic := '1';
  signal LBA : std_ulogic_vector(7 downto 0);
  signal dot, cclk, nwlb, vsr, nald, nhd, hbl, vrst, vdr, nvbl, csync, acnt : std_ulogic;
  signal hold_req, vfi, v1, v2 : std_ulogic;
  signal sc : std_ulogic_vector(3 downto 0);
  signal n_term, n_dh, n_dw : std_ulogic := '1';
  signal dw_h : std_ulogic;
  signal done : boolean := false;
begin
  clk24  <= not clk24  after T24 / 2 when not done;
  clk100 <= not clk100 after 5 ns    when not done;
  -- 80-column dot clock: 2/3 of clk24, rising edges on clk24 rising edges
  dot16: process
  begin
    wait for T24 / 2;
    while not done loop
      clk16 <= '1'; wait for T24 * 3 / 4;
      clk16 <= '0'; wait for T24 * 3 / 4;
    end loop;
    wait;
  end process;

  n_dw <= '0' when DWLINE = 1 else '1';
  dw_h <= n_dw nand n_dh;

  u11: dc011 port map (clk_i => clk100, clk24_i => clk24, clk16_i => clk16, n_rst_i => '1',
    d0_i => d(4), d1_i => d(5), n_vid_wr_i => n_vid_wr, dw_i => dw_h, hold_req_i => hold_req,
    LBA_o => LBA, dot_clock_o => dot, char_clk_o => cclk, n_write_lb_o => nwlb, vsr_ld_o => vsr,
    n_addr_ld_o => nald, n_hdrive_o => nhd, hblank_o => hbl, vrst_o => vrst, vdrive_o => vdr,
    n_vblank_o => nvbl, comp_sync_o => csync, addr_count_o => acnt);
  u12: dc012 port map (dot_clock_i => dot, n_rst_i => '1', data_i => d(3 downto 0),
    n_vid_w2_i => n_vid_w2, vrst_i => vrst, vf_intr_o => vfi, revvid_i => '0', n_d_h_i => n_dh,
    n_d_w_i => n_dw, n_addr_ld_i => nald, hold_req_o => hold_req, char_clk_i => cclk,
    hblank_i => hbl, scan_cnt_o => sc, vid1out_o => v1, vid2out_o => v2, n_term_i => n_term,
    n_underline_i => '1', n_blink_i => '1', n_bold_i => '1', vid_in_i => '0');

  -- DC011 mode writes: column mode, then 60 Hz non-interlaced
  stim: process
  begin
    wait for 100 ns;
    if COLS132 = 1 then d <= x"10"; else d <= x"00"; end if;
    n_vid_wr <= '0'; wait for 400 ns; n_vid_wr <= '1'; wait for 500 ns;
    d <= x"20"; n_vid_wr <= '0'; wait for 400 ns; n_vid_wr <= '1';
    wait;
  end process;

  -- terminator: TERM L low for one character, NCH characters after HOLD REQ
  term: process
    variable n : integer;
  begin
    wait until hold_req = '1';
    n := 0;
    while hold_req = '1' loop
      wait until rising_edge(cclk) or hold_req = '0';
      if rising_edge(cclk) then
        n := n + 1;
        if n = NCH then n_term <= '0' after 5 ns; end if;
        if n = NCH + 1 then n_term <= '1' after 5 ns; end if;
      end if;
    end loop;
    n_term <= '1';
  end process;

  check: process
    variable errors   : integer := 0;
    variable expect   : integer := 15;   -- expected scan count
    variable scnt     : integer;
    variable rows     : integer := 0;
    variable ncc, nld : integer;
    variable nac_blank : integer;
    variable dw_exp   : std_ulogic := '0';
    alias dwsig is << signal .dc012_dma_tb.u11.double_width : std_ulogic >>;
    variable hold_len : integer := NCH + 1 + 2 * DWLINE;
  begin
    wait until falling_edge(vrst);
    while rows < NROW loop
      wait until rising_edge(hbl) or rising_edge(hold_req);
      if rising_edge(hold_req) then
        report "HOLD REQ outside the scan-count-15 window" severity error;
        errors := errors + 1;
      else
        wait for 1 ns;
        scnt := to_integer(unsigned(sc));
        if scnt /= expect then
          report "scan count " & integer'image(scnt) & ", expected " & integer'image(expect) severity error;
          errors := errors + 1;
        end if;
        if scnt = 15 then
          -- first scan of a character line: HOLD REQ must come in this blank
          wait until rising_edge(hold_req) or falling_edge(hbl);
          if hold_req /= '1' then
            report "no HOLD REQ on the first scan of a line" severity error;
            errors := errors + 1;
          else
            ncc := 0; nld := 0; nac_blank := 0;
            if DWLINE = 1 then dw_exp := '1'; else dw_exp := '0'; end if;
            wait for 1 ns;
            if dwsig /= dw_exp then
              report "DC011 double_width is " & std_ulogic'image(dwsig) & ", expected "
                & std_ulogic'image(dw_exp) severity error;
              errors := errors + 1;
            end if;
            while hold_req = '1' loop
              wait until rising_edge(cclk) or falling_edge(nald) or falling_edge(hold_req) or rising_edge(acnt);
              if rising_edge(cclk) then ncc := ncc + 1; end if;
              if falling_edge(nald) then nld := nld + 1; end if;
              if rising_edge(acnt) and hbl = '1' then nac_blank := nac_blank + 1; end if;
            end loop;
            if nac_blank /= 3 - 2 * DWLINE then
              report integer'image(nac_blank) & " ADDR CNT pulses before HORIZ BLANK fell, expected "
                & integer'image(3 - 2 * DWLINE) severity error;
              errors := errors + 1;
            end if;
            -- ADDR LD L follows the end of HOLD REQ
            if nald /= '0' then
              wait until falling_edge(nald) or rising_edge(cclk);
            end if;
            if nald = '0' then nld := nld + 1; end if;
            if ncc /= hold_len then
              report "HOLD REQ lasted " & integer'image(ncc) & " character clocks, expected "
                & integer'image(hold_len) severity error;
              errors := errors + 1;
            end if;
            if nld /= 1 then
              report integer'image(nld) & " ADDR LD pulses for one HOLD REQ" severity error;
              errors := errors + 1;
            end if;
            rows := rows + 1;
          end if;
        end if;
        if expect = 15 then expect := 0; elsif expect = 8 then expect := 15; else expect := expect + 1; end if;
      end if;
    end loop;
    if errors = 0 then
      report "DC012 DMA PASSED (132=" & integer'image(COLS132) & " dw=" & integer'image(DWLINE)
        & ", " & integer'image(NROW) & " character lines)";
    else
      report "DC012 DMA FAILED: " & integer'image(errors) & " errors" severity failure;
    end if;
    done <= true;
    wait;
  end process;
end architecture;
