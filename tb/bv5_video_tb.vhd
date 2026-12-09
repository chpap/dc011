-- ============================================================================
-- Self-checking video path testbench: BV4 (DC011 + DC012) and BV5 (address
-- counter, latches, line buffer, character ROM, video shift register) with a
-- screen RAM model, as wired on sheets BV4 and BV5.
--
-- Screen RAM at 2000H holds lines of NCOL characters, each followed by the
-- terminator (7FH) and the two address bytes of the next line (normal line
-- attributes), as the VT100 firmware lays them out. The CPU grants every
-- HOLD REQ at once (HLDA = HOLD REQ).
--
-- For several scans of several character lines, the serial video (BV5 SERIAL
-- VIDEO H, sampled on each DOT CLK falling edge from the moment the DC012
-- unblanks the video) must equal, for every character of the line, starting
-- with column 0 (TM 4.6.8):
--   the last dot of the previous character, ROM D7..D1, then ROM D0 for the
--   remaining 2 (80 columns) or 1 (132 columns) dots
-- where the ROM byte is the character generator ROM at (code, scan count).
-- Checked on the DMA scan (data through the tri-state buffer) and on scans
-- read back from the line buffer.
--
-- Generic: COLS132 = 1 for 132 columns.
-- Run with:  make bv5_video
-- ============================================================================
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.dc0112_pkg.all;
use work.vt100_pkg.all;

entity bv5_video_tb is
  generic (COLS132 : integer := 0);
end entity;

architecture sim of bv5_video_tb is
  constant T24   : time := 41.53962 ns;
  constant NCOL  : integer := 80;
  constant LLEN  : integer := NCOL + 3;
  constant DOTS  : integer := 10 - COLS132;   -- dots per character
  constant NLINE : integer := 3;              -- character lines checked
  signal clk100, clk24, clk16 : std_ulogic := '0';
  signal done : boolean := false;
  signal DB : std_ulogic_vector(7 downto 0) := (others => '0');
  signal A0 : std_ulogic_vector(15 downto 0);
  signal LBA : std_ulogic_vector(7 downto 0);
  signal sc : std_ulogic_vector(3 downto 0);
  signal wlb, hold, cclk, ald, acnt, dma_l, dma_h, dot, vsr, svid, hbl, vrst, rv, dh, dw, term : std_ulogic;
  signal vid_wr1 : std_ulogic := '1';
  signal mode_data : std_ulogic_vector(7 downto 0) := x"00";

  -- character code at (line, column): printable, never 7FH
  function code(line, col : integer) return integer is
  begin
    return 16#21# + ((line * 5 + col) mod 16#5C#);
  end function;
  function mem(a : integer) return std_ulogic_vector is
    variable off, line, col, nxt : integer;
  begin
    off := a - 16#2000#;
    if off < 0 then return x"00"; end if;
    line := off / LLEN; col := off mod LLEN;
    nxt := (line + 1) * LLEN;
    if col < NCOL then return std_ulogic_vector(to_unsigned(code(line, col), 8));
    elsif col = NCOL then return x"7F";
    -- high address byte: normal line (D HEIGHT L = D WIDTH L = 1), A13 set
    elsif col = NCOL + 1 then return std_ulogic_vector(to_unsigned(16#70# + nxt / 256, 8));
    else return std_ulogic_vector(to_unsigned(nxt mod 256, 8));
    end if;
  end function;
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

  -- data bus: screen RAM during DMA, DC011 mode writes otherwise
  DB <= mem(to_integer(unsigned(A0))) when dma_l = '0' and not is_x(A0) else mode_data;

  stim: process
  begin
    wait for 100 ns;
    if COLS132 = 1 then mode_data <= x"10"; else mode_data <= x"00"; end if;
    vid_wr1 <= '0'; wait for 400 ns; vid_wr1 <= '1'; wait for 500 ns;
    mode_data <= x"20";                              -- 60 Hz non-interlaced
    vid_wr1 <= '0'; wait for 400 ns; vid_wr1 <= '1';
    wait;
  end process;

  bv4_i: entity work.BV4 port map (clk_i => clk100, clk24_i => clk24, clk16_i => clk16, DO_0_i => DB,
    LBA_o => LBA, BV4_COMP_SYNC_L_o => open, BV1_GRAPHIC_1_IN_L_i => '1', BV4_VERT_BLANK_L_o => open,
    BV1_GRAPHIC_2_IN_L_i => '1', BV2_DA_WR_L_i => '1', BV4_INIT_H_o => open, BV4_HOLD_REQ_H_o => hold,
    BV4_T_HOLD_REQ_H_o => open, BV4_HS_CLK_H_o => open, BV6_HLDA_H_i => hold, BV4_DMA_ENA_H_o => dma_h,
    BV4_DMA_ENA_L_o => dma_l, BV5_DW_L_i => dw, BV5_DH_L_i => dh, BV5_TERM_L_i => term,
    BV5_SERIAL_VIDEO_H_i => svid, BV1_BLINK_L_i => '1', BV1_UNDERLINE_L_i => '1', BV1_BOLD_L_i => '1',
    BV2_VID_WR_1L_i => vid_wr1, BV2_VID_WR_2L_i => '1', BV4_HORIZ_BLK_H_o => hbl,
    BV4_VERT_RESET_H_o => vrst, BV4_CHAR_CLK_H_o => cclk, BV4_ADDR_LD_L_o => ald, BV4_DOT_CLK_H_o => dot,
    BV4_ADDR_CNT_H_o => acnt, BV4_VSR_LOAD_H_o => vsr, BV4_WRITE_LB_L_o => wlb, BV4_HORIZ_DRIVE_L_o => open,
    BV4_VERT_DRIVE_L_o => open, BV4_EVEN_FIELD_L_o => open, BV4_VERT_FREQ_INT_L_o => open, BV5_RV_H_i => rv,
    BV4_SC_H_o => sc, J9_COMP_o => open, DIRECT_DRIVE_VID_o => open, BV4_VIDEO_OUT_1_H_o => open,
    BV4_VIDEO_OUT_2_H_o => open, DEBUG => open);

  bv5_i: entity work.BV5 port map (clk_i => clk100, A0_H_o => A0, DO_0_i => DB, LBA_i => LBA,
    BV4_SC_H_i => sc, BV4_WRITE_LB_L_i => wlb, BV4_HOLD_REQ_H_i => hold, BV4_CHAR_CLK_H_i => cclk,
    BV4_ADDR_LD_L_i => ald, BV4_ADDR_CNT_H_i => acnt, BV4_DMA_ENA_L_i => dma_l, BV1_ALT_CHAR_SEL_L_i => '1',
    BV4_DOT_CLK_H_i => dot, BV4_VSR_LOAD_H_i => vsr, BV5_SERIAL_VIDEO_H_o => svid,
    BV4_HORIZ_BLK_H_i => hbl, BV4_VERT_RESET_H_i => vrst, BV5_RV_H_o => rv, BV5_DH_L_o => dh,
    BV5_DW_L_o => dw, BV5_TERM_L_o => term, DEBUG => open);

  check: process
    alias nbl is << signal .bv5_video_tb.bv4_i.DC012_INT.n_hblank_dc12 : std_ulogic >>;
    alias rom is << signal .bv5_video_tb.bv5_i.FONTROM_INST.ROM : fontrom_type >>;
    variable line, scan, nd, bad, errors, checked, first_bad : integer := 0;
    variable got : std_ulogic_vector(0 to NCOL * DOTS - 1);
    variable expd : std_ulogic_vector(0 to NCOL * DOTS - 1);
    variable rb : std_logic_vector(7 downto 0);
    variable lastd : std_ulogic;
  begin
    wait until falling_edge(vrst);
    for l in 1 to NLINE loop
      -- the DMA of the next character line: its first address gives the line
      wait until rising_edge(hold);
      wait until rising_edge(cclk) and dma_l = '0';
      line := (to_integer(unsigned(A0)) - 16#2000#) / LLEN;
      -- every scan of the line with dots in it: 15 (DMA scan), 0 .. 8
      for s in 0 to 9 loop
        wait until rising_edge(nbl);
        scan := to_integer(unsigned(sc));
        nd := 0; got := (others => '0');
        while nbl = '1' loop
          wait until falling_edge(nbl) or falling_edge(dot);
          if falling_edge(dot) and nbl = '1' then
            if nd < got'length then got(nd) := svid; end if;
            nd := nd + 1;
          end if;
        end loop;
        lastd := '0';
        for c in 0 to NCOL - 1 loop
          rb := rom(code(line, c) * 16 + scan);
          expd(c * DOTS) := lastd;
          for b in 7 downto 1 loop expd(c * DOTS + 8 - b) := rb(b); end loop;
          for k in 8 to DOTS - 1 loop expd(c * DOTS + k) := rb(0); end loop;
          lastd := rb(0);
        end loop;
        bad := 0; first_bad := -1;
        for i in got'range loop
          if got(i) /= expd(i) then
            bad := bad + 1;
            if first_bad < 0 then first_bad := i; end if;
          end if;
        end loop;
        if nd < NCOL * DOTS or bad /= 0 then
          report "line " & integer'image(line) & " scan " & integer'image(scan) & ": " &
            integer'image(nd) & " dots unblanked, " & integer'image(bad) &
            " wrong, first at column " & integer'image(first_bad / DOTS) & " dot " &
            integer'image(first_bad mod DOTS) severity error;
          errors := errors + 1;
        end if;
        checked := checked + 1;
      end loop;
    end loop;
    if errors = 0 then
      report "BV5 VIDEO PASSED (132=" & integer'image(COLS132) & ", " & integer'image(checked) &
        " scans of " & integer'image(NCOL) & " characters)";
    else
      report "BV5 VIDEO FAILED: " & integer'image(errors) & " of " & integer'image(checked) & " scans wrong"
        severity failure;
    end if;
    done <= true;
    wait;
  end process;
end architecture;
