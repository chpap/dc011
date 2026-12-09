-- ============================================================================
-- Self-checking DC011 line buffer write test.
--
-- BV5 latches the character from screen RAM on the rising edge of char_clk
-- and writes it into the line buffer RAM at LBA while n_write_lb is low. The
-- line buffer is a block RAM clocked by the 100 MHz system clock, which
-- samples LBA and n_write_lb without synchronising them, so the address and
-- the data must be stable for the whole write and for a margin on either
-- side of it.
--
-- The testbench plays BV5: each character gets a sequence number ("tag"),
-- latched on char_clk rising like the screen RAM latch. It checks:
--   * LBA does not change during a write, nor within MARGIN of its start
--     or end
--   * the tag (the data) does not change during a write, nor within MARGIN
--     of its start or end
--   * sampled at 100 MHz like the block RAM, each tag is written to one
--     address only
--
-- It also counts (without failing) characters written to the same address
-- as the character before. That comes from the LBA decode in hor_counter,
-- not from the write timing: in 132 columns, when bits 7 and 1 of the
-- horizontal count are both set, bit 0 is masked out of LBA, so two
-- neighbouring characters share an address twice per line.
--
-- Generics: COLS132 (1 = 132 columns), DW (1 = double width on every other
-- line, forced on the DC011 double_width flip-flop during horizontal
-- blanking).
--
-- Run all modes with:  make dc011_linebuf
-- ============================================================================
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.dc0112_pkg.all;

entity dc011_linebuf_tb is
  generic (
    COLS132 : integer := 0;
    DW      : integer := 0
  );
end entity;

architecture sim of dc011_linebuf_tb is
  constant T24    : time := 41.53962 ns;           -- 24.0734 MHz crystal
  constant MARGIN : time := 20 ns;                 -- two 100 MHz periods
  constant T_RUN  : time := 2 ms;

  signal clk100, clk24, clk16 : std_ulogic := '0';
  signal d0, d1        : std_ulogic := '0';
  signal n_vid_wr      : std_ulogic := '1';
  signal LBA           : std_ulogic_vector(7 downto 0);
  signal dot, cclk, nwlb, vsr, nald, nhd, hbl, vrst, vdr, nvbl, csync, acnt : std_ulogic;
  signal tag           : natural := 0;
  signal done          : boolean := false;
begin
  clk24  <= not clk24  after T24 / 2 when not done;
  clk100 <= not clk100 after 5 ns    when not done;

  -- 80-column dot clock: 2/3 of clk24, rising edges on clk24 rising edges,
  -- like the clk_dot_mmcm output on the FPGA.
  dot16: process
  begin
    wait for T24 / 2;
    while not done loop
      clk16 <= '1'; wait for T24 * 3 / 4;
      clk16 <= '0'; wait for T24 * 3 / 4;
    end loop;
    wait;
  end process;

  dut: dc011 port map (
    clk_i => clk100, clk24_i => clk24, clk16_i => clk16, n_rst_i => '1', d0_i => d0, d1_i => d1,
    n_vid_wr_i => n_vid_wr, dw_i => '0', hold_req_i => '1', LBA_o => LBA,
    dot_clock_o => dot, char_clk_o => cclk, n_write_lb_o => nwlb, vsr_ld_o => vsr,
    n_addr_ld_o => nald, n_hdrive_o => nhd, hblank_o => hbl, vrst_o => vrst,
    vdrive_o => vdr, n_vblank_o => nvbl, comp_sync_o => csync, addr_count_o => acnt);

  -- mode: 80 or 132 columns, then 60 Hz non-interlaced
  stim: process
  begin
    wait for 100 ns;
    d1 <= '0'; if COLS132 = 1 then d0 <= '1'; else d0 <= '0'; end if; n_vid_wr <= '0';
    wait for 400 ns; n_vid_wr <= '1';
    wait for 500 ns;
    d1 <= '1'; d0 <= '0'; n_vid_wr <= '0';
    wait for 400 ns; n_vid_wr <= '1';
    wait;
  end process;

  -- double width on every other line (DW = 1)
  dw_drive: process
    alias dwsig is << signal .dc011_linebuf_tb.dut.double_width : std_ulogic >>;
    variable dw_on : boolean := false;
  begin
    if DW = 0 then wait; end if;
    wait for 2 us;
    while not done loop
      wait until nhd = '0' or done;
      dw_on := not dw_on;
      if dw_on then dwsig <= force '1'; else dwsig <= force '0'; end if;
    end loop;
    wait;
  end process;

  -- BV5 screen RAM latch: a new character on every char_clk rising edge
  tag_latch: process (cclk)
  begin
    if rising_edge(cclk) then
      tag <= tag + 1;
    end if;
  end process;

  -- event-based checks
  check: process
    variable t_lba, t_tag, t_ws, t_we : time := 0 ns;
    variable lba_w, last_lba          : std_ulogic_vector(7 downto 0);
    variable tag_w                    : natural;
    variable in_write                 : boolean := false;
    variable have_last                : boolean := false;
    variable n_w, errors, n_same      : integer := 0;
    variable reported                 : integer := 0;

    procedure fail(msg : string) is
    begin
      errors := errors + 1;
      if reported < 10 then
        report msg severity error;
        reported := reported + 1;
      end if;
    end procedure;
  begin
    wait for 50 us;                                  -- after the mode writes
    while now < T_RUN loop
      wait on LBA, tag, nwlb for T_RUN - now;

      if LBA'event then
        if in_write then
          fail("LBA changed during a line buffer write, " & time'image(now - t_ws) & " after it started");
        elsif t_we > 0 ns and now - t_we < MARGIN then
          fail("LBA changed " & time'image(now - t_we) & " after a line buffer write ended");
        end if;
        t_lba := now;
      end if;

      if tag'event then
        if in_write then
          fail("data changed during a line buffer write, " & time'image(now - t_ws) & " after it started");
        elsif t_we > 0 ns and now - t_we < MARGIN then
          fail("data changed " & time'image(now - t_we) & " after a line buffer write ended");
        end if;
        t_tag := now;
      end if;

      if nwlb'event and nwlb = '0' then
        if now - t_lba < MARGIN then
          fail("line buffer write started " & time'image(now - t_lba) & " after LBA changed");
        end if;
        if now - t_tag < MARGIN then
          fail("line buffer write started " & time'image(now - t_tag) & " after the data changed");
        end if;
        if have_last and LBA = last_lba then
          n_same := n_same + 1;
        end if;
        in_write := true; t_ws := now; lba_w := LBA; tag_w := tag;
      end if;

      if nwlb'event and nwlb = '1' and in_write then
        in_write := false; t_we := now; n_w := n_w + 1;
        last_lba := lba_w; have_last := true;
      end if;
    end loop;

    if n_w = 0 then
      fail("no line buffer writes seen");
    end if;
    if errors = 0 then
      report "DC011 LINE BUFFER PASSED (132=" & integer'image(COLS132) & " dw=" & integer'image(DW)
        & ", " & integer'image(n_w) & " writes, " & integer'image(n_same)
        & " written to the same address as the previous character)";
    else
      report "DC011 LINE BUFFER FAILED with " & integer'image(errors) & " error(s) in "
        & integer'image(n_w) & " writes (132=" & integer'image(COLS132) & " dw=" & integer'image(DW) & ")"
        severity failure;
    end if;
    done <= true;
    wait;
  end process;

  -- sampled at 100 MHz like the block RAM: one address per character
  ram_view: process (clk100)
    variable cur_tag  : integer := -1;
    variable cur_lba  : std_ulogic_vector(7 downto 0);
    variable n_bad    : integer := 0;
  begin
    if rising_edge(clk100) and now > 50 us and not done then
      if nwlb = '0' then
        if tag = cur_tag and LBA /= cur_lba then
          n_bad := n_bad + 1;
          if n_bad <= 5 then
            report "block RAM view: character " & integer'image(tag) & " written to two addresses ("
              & integer'image(to_integer(unsigned(cur_lba))) & " and "
              & integer'image(to_integer(unsigned(LBA))) & ")" severity error;
          end if;
        end if;
        cur_tag := tag; cur_lba := LBA;
      end if;
    end if;
  end process;
end architecture;
