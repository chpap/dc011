-- Side-by-side test of the two 8251 cores against 8251A data sheet behaviour
-- and what the VT100 firmware uses.
--   IMPL = 0: i8251a.vhd        (entity i8251A, used by BV3)
--   IMPL = 1: i8251a_mister.vhd (entity i8251A_mister, MiSTer core + wrapper)
--   IMPL = 2: tb/ref/usart_8251_async_v1.vhd (another 8251 VHDL core, not in
--             the repository; analyse it into work first)
-- Every check prints "CHECK <name>: PASS|FAIL <detail>" and the run carries
-- on, so one run gives the whole table. `make i8251_compare` runs both.
--
-- Timing is close to BV3: 100 MHz clk_i, one-clock write strobes, 400 ns
-- read strobes, TxC = RxC = 3.2 us (x16 -> 19531 baud, about the VT100's
-- 19200 setting).
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity tb_i8251_compare is
   generic (IMPL : integer := 0);
end;

architecture sim of tb_i8251_compare is
   constant TCLK : time := 10 ns;
   constant TCK  : time := 3200 ns;   -- TxC/RxC period

   signal clk, rst            : std_logic := '0';
   signal d_i, d_o            : std_logic_vector(7 downto 0) := (others => '0');
   signal n_cs, c_d, rd_n, wr_n : std_logic := '1';
   signal txd, rxd            : std_logic := '1';
   signal rxd_m, rxd_s        : std_logic := '1';  -- test process / stream generator
   signal stream_go           : boolean := false;
   signal txc, rxc            : std_logic := '1';
   signal txrdy, txempty, rxrdy : std_logic;
   signal n_dtr, n_rts        : std_logic;
   signal n_cts               : std_logic := '0';
   signal done                : boolean := false;

   -- transmit line decoder setup (set by the test process)
   signal mon_bit   : time := 16 * TCK;
   signal mon_nbits : integer := 8;
   signal mon_par   : integer := 0;   -- 0 none, 1 odd, 2 even
   -- decoded characters
   type byte_arr is array (0 to 63) of std_logic_vector(7 downto 0);
   type time_arr is array (0 to 63) of time;
   signal mon_cnt   : integer := 0;
   signal mon_data  : byte_arr := (others => x"00");
   signal mon_start : time_arr := (others => 0 ns);
   signal mon_bad   : integer := 0;   -- frames with bad parity or stop bit

   signal fails : integer := 0;

   -- component, so the bench analyses without this core in the library
   component usart_8251_async_v1 is
      port (clk, reset, cs_n, c_d_n, rd_n, wr_n : in std_logic;
            d_in : in std_logic_vector(7 downto 0); d_out : out std_logic_vector(7 downto 0);
            txd : out std_logic; txc_n : in std_logic; txrdy, txempty : out std_logic;
            rxd, rxc_n : in std_logic; rxrdy, syndet_bd : out std_logic;
            dsr_n : in std_logic; dtr_n : out std_logic; cts_n : in std_logic; rts_n : out std_logic);
   end component;
begin
   clk <= not clk after TCLK / 2 when not done;
   rxd <= rxd_m and rxd_s;
   txc <= not txc after TCK / 2 when not done;
   rxc <= not rxc after TCK / 2 when not done;

   g0: if IMPL = 0 generate
      dut: entity work.i8251A port map(
         clk_i => clk, reset_i => rst, D_i => d_i, D_o => d_o,
         n_cs_i => n_cs, c_d_i => c_d, rd_n_i => rd_n, wr_n_i => wr_n,
         txd_i => txd, txc_n_i => txc, txrdy_o => txrdy, txempty_o => txempty,
         rxd_i => rxd, rxc_n_i => rxc, rxrdy_o => rxrdy,
         n_dsr_i => '0', n_dtr_o => n_dtr, n_rts_o => n_rts, n_cts_i => n_cts);
   end generate;
   g2: if IMPL = 2 generate
      dut: usart_8251_async_v1 port map(
         clk => clk, reset => rst, cs_n => n_cs, c_d_n => c_d, rd_n => rd_n, wr_n => wr_n,
         d_in => d_i, d_out => d_o, txd => txd, txc_n => txc, txrdy => txrdy, txempty => txempty,
         rxd => rxd, rxc_n => rxc, rxrdy => rxrdy, syndet_bd => open,
         dsr_n => '0', dtr_n => n_dtr, cts_n => n_cts, rts_n => n_rts);
   end generate;
   g1: if IMPL = 1 generate
      dut: entity work.i8251A_mister port map(
         clk_i => clk, reset_i => rst, D_i => d_i, D_o => d_o,
         n_cs_i => n_cs, c_d_i => c_d, rd_n_i => rd_n, wr_n_i => wr_n,
         txd_i => txd, txc_n_i => txc, txrdy_o => txrdy, txempty_o => txempty,
         rxd_i => rxd, rxc_n_i => rxc, rxrdy_o => rxrdy,
         n_dsr_i => '0', n_dtr_o => n_dtr, n_rts_o => n_rts, n_cts_i => n_cts);
   end generate;

   -- TxD decoder: start bit, data, optional parity, one stop bit checked
   monitor: process
      variable v : std_logic_vector(7 downto 0);
      variable p : std_logic;
      variable t0 : time;
      variable ok : boolean;
   begin
      wait until falling_edge(txd);
      t0 := now;
      wait for mon_bit / 2;
      if txd = '0' then
         v := (others => '0');
         p := '0';
         for i in 0 to mon_nbits - 1 loop
            wait for mon_bit;
            v(i) := txd;
            p := p xor txd;
         end loop;
         ok := true;
         if mon_par /= 0 then
            wait for mon_bit;
            p := p xor txd;
            if (mon_par = 2 and p /= '0') or (mon_par = 1 and p /= '1') then
               ok := false;
            end if;
         end if;
         wait for mon_bit;
         if txd /= '1' then ok := false; end if;
         if not ok then mon_bad <= mon_bad + 1; end if;
         if mon_cnt <= 63 then
            mon_data(mon_cnt)  <= v;
            mon_start(mon_cnt) <= t0;
         end if;
         mon_cnt <= mon_cnt + 1;
         wait for 0 ns;
      end if;
   end process;

   stim: process
      variable s : std_logic_vector(7 downto 0);
      variable n0 : integer;
      variable t : time;

      procedure check(name : string; cond : boolean; detail : string := "") is
      begin
         if cond then
            report "CHECK " & name & ": PASS " & detail;
         else
            report "CHECK " & name & ": FAIL " & detail;
            fails <= fails + 1;
         end if;
      end procedure;

      procedure clks(n : integer) is
      begin
         for i in 1 to n loop wait until rising_edge(clk); end loop;
      end procedure;

      -- one-clock write strobe, as BV3 produces, then 200 ns before the
      -- next access (an 8080 instruction takes well over 1 us)
      procedure wr(cd : std_logic; v : std_logic_vector(7 downto 0)) is
      begin
         wait until rising_edge(clk);
         d_i <= v; c_d <= cd; n_cs <= '0'; wr_n <= '0';
         wait until rising_edge(clk);
         wr_n <= '1'; n_cs <= '1';
         clks(20);
      end procedure;

      -- 400 ns read strobe, data taken at its end, then 200 ns before the
      -- next access
      procedure rd(cd : std_logic; v : out std_logic_vector(7 downto 0)) is
      begin
         wait until rising_edge(clk);
         c_d <= cd; n_cs <= '0'; rd_n <= '0';
         clks(40);
         v := d_o;
         rd_n <= '1';
         wait until rising_edge(clk);
         n_cs <= '1';
         clks(20);
      end procedure;

      procedure setup(mode, cmd : std_logic_vector(7 downto 0)) is
      begin
         rst <= '1'; clks(4); rst <= '0'; clks(4);
         wr('1', mode);
         wr('1', cmd);
      end procedure;

      procedure monitor_fmt(bitt : time; nb, par : integer) is
      begin
         mon_bit <= bitt; mon_nbits <= nb; mon_par <= par;
         wait for 0 ns;
      end procedure;

      -- drive one character on RxD, bits of length bitt, asynchronously
      procedure rx_char(v : std_logic_vector(7 downto 0); nb : integer;
                        par : integer; bad_par : boolean; stop : std_logic;
                        bitt : time) is
         variable p : std_logic := '0';
      begin
         rxd_m <= '0'; wait for bitt;
         for i in 0 to nb - 1 loop
            rxd_m <= v(i); p := p xor v(i); wait for bitt;
         end loop;
         if par /= 0 then
            if par = 1 then p := not p; end if;
            if bad_par then p := not p; end if;
            rxd_m <= p; wait for bitt;
         end if;
         rxd_m <= stop; wait for bitt;
         rxd_m <= '1';
      end procedure;

      procedure wait_chars(n : integer; tmo : time) is
      begin
         if mon_cnt < n then
            wait until mon_cnt >= n for tmo;
         end if;
      end procedure;

      -- wait for a pin level (returns at once if it is already there)
      procedure wait_txrdy(v : std_logic; tmo : time := 40 * 16 * TCK) is
      begin
         if txrdy /= v then wait until txrdy = v for tmo; end if;
      end procedure;

      function hex(v : std_logic_vector(7 downto 0)) return string is
      begin
         return to_hstring(v);
      end function;

      function ticks(d : time) return string is
      begin
         return real'image(real(d / 1 ns) / real(TCK / 1 ns)) & " TxC";
      end function;
   begin
      ---------------------------------------------------------------------
      -- Status after reset, mode and command (VT100: mode then 25h/27h)
      ---------------------------------------------------------------------
      setup(x"4E", x"27");   -- x16, 8 bits, no parity, 1 stop; RTS DTR RxE TxEN
      clks(10);
      rd('1', s);
      check("status_after_init", s = x"85", "status=" & hex(s) & " (want 85: DSR, TxEMPTY, TxRDY)");
      check("pins_after_init", txrdy = '1' and rxrdy = '0' and n_rts = '0' and n_dtr = '0');

      ---------------------------------------------------------------------
      -- Transmit one character 8N1 x16
      ---------------------------------------------------------------------
      monitor_fmt(16 * TCK, 8, 0);
      n0 := mon_cnt;
      wr('0', x"A5");
      wait for 4 * TCK;
      check("txempty_low_while_sending", txempty = '0');
      wait_chars(n0 + 1, 20 * 16 * TCK);
      check("tx_8N1", mon_cnt = n0 + 1 and mon_data(n0) = x"A5" and mon_bad = 0,
            "got " & integer'image(mon_cnt - n0) & " char(s), first=" & hex(mon_data(n0)));
      wait for 2 * 16 * TCK;
      check("txempty_high_after", txempty = '1' and txrdy = '1');

      ---------------------------------------------------------------------
      -- CPU writes the next byte as soon as TxRDY rises: at once, half a
      -- TxC later, two TxC later. All bytes must go out.
      ---------------------------------------------------------------------
      for k in 0 to 2 loop
         n0 := mon_cnt;
         wr('0', x"11");
         -- the write may already have been taken: TxRDY can be low for
         -- only a clock or two
         wait_txrdy('1');
         case k is
            when 0 => clks(3);
            when 1 => wait for TCK / 2;
            when others => wait for 2 * TCK;
         end case;
         wr('0', x"22");
         wait_txrdy('1');
         wr('0', x"33");
         wait_chars(n0 + 3, 50 * 16 * TCK);
         wait for 16 * 16 * TCK;
         check("tx_write_on_txrdy_" & integer'image(k),
               mon_cnt = n0 + 3 and mon_data(n0) = x"11" and mon_data(n0 + 1) = x"22" and mon_data(n0 + 2) = x"33",
               integer'image(mon_cnt - n0) & " of 3 chars sent: " & hex(mon_data(n0)) & " " & hex(mon_data(n0 + 1)) & " " & hex(mon_data(n0 + 2)));
      end loop;

      ---------------------------------------------------------------------
      -- Character spacing with the buffer kept full: the 8251A sends
      -- back to back, 10 bit times (160 TxC) apart for 8N1
      ---------------------------------------------------------------------
      n0 := mon_cnt;
      for i in 0 to 3 loop
         wait_txrdy('1');
         wr('0', std_logic_vector(to_unsigned(16#40# + i, 8)));
      end loop;
      wait_chars(n0 + 4, 80 * 16 * TCK);
      wait for 0 ns;
      t := mon_start(n0 + 3) - mon_start(n0 + 2);
      check("tx_back_to_back_spacing", t >= 160 * TCK - 2 * TCLK and t <= 160 * TCK + 2 * TCLK,
            "start to start " & ticks(t) & " (want 160)");

      ---------------------------------------------------------------------
      -- Other formats, transmit side
      ---------------------------------------------------------------------
      setup(x"7A", x"27");   -- 7 bits, even parity, 1 stop
      monitor_fmt(16 * TCK, 7, 2); n0 := mon_cnt; wait for 0 ns;
      wr('0', x"41"); wait_txrdy('1'); wr('0', x"43");
      wait_chars(n0 + 2, 50 * 16 * TCK);
      check("tx_7E1", mon_cnt = n0 + 2 and mon_bad = 0 and mon_data(n0) = x"41" and mon_data(n0 + 1) = x"43",
            "bad frames=" & integer'image(mon_bad));
      setup(x"5A", x"27");   -- 7 bits, odd parity, 1 stop
      monitor_fmt(16 * TCK, 7, 1); n0 := mon_cnt; wait for 0 ns;
      wr('0', x"41");
      wait_chars(n0 + 1, 30 * 16 * TCK);
      check("tx_7O1", mon_cnt = n0 + 1 and mon_bad = 0 and mon_data(n0) = x"41",
            "bad frames=" & integer'image(mon_bad));
      wait for 2 * 16 * TCK;

      -- stop bit length, from start-to-start spacing with the buffer full
      for st in 0 to 1 loop
         if st = 0 then setup(x"CE", x"27"); else setup(x"8E", x"27"); end if;  -- 2 / 1.5 stop
         monitor_fmt(16 * TCK, 8, 0); n0 := mon_cnt; wait for 0 ns;
         for i in 0 to 2 loop
            wait_txrdy('1');
            wr('0', x"FF");  -- all ones: the next start bit is the only edge
         end loop;
         wait_chars(n0 + 3, 80 * 16 * TCK);
         wait for 0 ns;
         t := mon_start(n0 + 2) - mon_start(n0 + 1);
         if st = 0 then
            check("tx_2_stop", t >= 176 * TCK - 2 * TCLK and t <= 176 * TCK + 2 * TCLK,
                  "start to start " & ticks(t) & " (want 176)");
         else
            check("tx_1.5_stop", t >= 168 * TCK - 2 * TCLK and t <= 168 * TCK + 2 * TCLK,
                  "start to start " & ticks(t) & " (want 168)");
         end if;
         wait for 2 * 16 * TCK;
      end loop;

      ---------------------------------------------------------------------
      -- Send break (command bit 3) forces TxD low; clearing it frees TxD
      ---------------------------------------------------------------------
      setup(x"4E", x"2F");
      wait for 2 * TCK;
      check("send_break_low", txd = '0');
      wr('1', x"27");
      wait for 2 * TCK;
      check("send_break_released", txd = '1');

      ---------------------------------------------------------------------
      -- Receive 8N1 x16
      ---------------------------------------------------------------------
      setup(x"4E", x"27");
      wait for 7.3 * TCK;
      rx_char(x"3C", 8, 0, false, '1', 16 * TCK);
      wait for 16 * TCK;
      rd('1', s);
      check("rx_8N1_status", rxrdy = '1' and s(1) = '1' and s(5 downto 3) = "000", "status=" & hex(s));
      rd('0', s);
      check("rx_8N1_data", s = x"3C", "data=" & hex(s));
      clks(4);
      check("rx_read_clears_rxrdy", rxrdy = '0');

      -- baud rate off by +-3 %
      for k in 0 to 1 loop
         if k = 0 then rx_char(x"C9", 8, 0, false, '1', 16 * TCK * 1.03);
         else rx_char(x"C9", 8, 0, false, '1', 16 * TCK * 0.97); end if;
         wait for 16 * TCK;
         rd('0', s);
         check("rx_rate_" & integer'image(3 - 6 * k) & "pct", s = x"C9" and rxrdy = '0', "data=" & hex(s));
      end loop;

      -- a 1/4-bit glitch is not a start bit
      rxd_m <= '0'; wait for 4 * TCK; rxd_m <= '1';
      wait for 12 * 16 * TCK;
      check("rx_false_start_ignored", rxrdy = '0');

      -- framing error, then error reset
      rx_char(x"55", 8, 0, false, '0', 16 * TCK);
      wait for 2 * 16 * TCK;
      rd('1', s);
      check("rx_framing_error", s(5) = '1', "status=" & hex(s));
      rd('0', s);
      wr('1', x"37");
      rd('1', s);
      check("error_reset", s(5 downto 3) = "000", "status=" & hex(s));

      -- overrun: two characters, no read in between
      rx_char(x"01", 8, 0, false, '1', 16 * TCK);
      wait for 2 * 16 * TCK;
      rx_char(x"02", 8, 0, false, '1', 16 * TCK);
      wait for 2 * 16 * TCK;
      rd('1', s);
      check("rx_overrun_flag", s(4) = '1', "status=" & hex(s));
      rd('0', s);
      check("rx_overrun_keeps_newest", s = x"02", "data=" & hex(s));
      wr('1', x"37");

      -- parity error, 7E1
      setup(x"7A", x"27");
      rx_char(x"41", 7, 2, true, '1', 16 * TCK);
      wait for 2 * 16 * TCK;
      rd('1', s);
      check("rx_parity_error", s(3) = '1' and s(1) = '1', "status=" & hex(s));
      rd('0', s);
      rx_char(x"41", 7, 2, false, '1', 16 * TCK);
      wait for 2 * 16 * TCK;
      wr('1', x"37");
      rd('1', s);
      rd('0', s);
      check("rx_7E1_good", s(6 downto 0) = "1000001", "data=" & hex(s));

      ---------------------------------------------------------------------
      -- Stream of 16 characters at full rate, read 1/2 character after each
      -- RxRDY (an interrupt routine): no overrun, all data right
      ---------------------------------------------------------------------
      setup(x"4E", x"27");
      stream_go <= true;
      n0 := 0;
      for i in 0 to 15 loop
         if rxrdy /= '1' then wait until rxrdy = '1' for 40 * 16 * TCK; end if;
         exit when rxrdy /= '1';
         wait for 5 * 16 * TCK;
         rd('0', s);
         if s = std_logic_vector(to_unsigned(16#61# + i, 8)) then n0 := n0 + 1; end if;
      end loop;
      rd('1', s);
      check("rx_stream_16_chars", n0 = 16 and s(5 downto 3) = "000",
            integer'image(n0) & " of 16 right, status=" & hex(s));
      stream_go <= false;
      wait for 2 * 16 * TCK;

      ---------------------------------------------------------------------
      -- Internal reset (40h) then a new mode is used
      ---------------------------------------------------------------------
      wr('1', x"40");
      wr('1', x"7A");
      wr('1', x"27");
      monitor_fmt(16 * TCK, 7, 2); n0 := mon_cnt; wait for 0 ns;
      wr('0', x"5A");
      wait_chars(n0 + 1, 30 * 16 * TCK);
      check("internal_reset_new_mode", mon_cnt = n0 + 1 and mon_data(n0) = x"5A",
            "bad frames=" & integer'image(mon_bad));
      wait for 2 * 16 * TCK;

      ---------------------------------------------------------------------
      -- Break detect (status bit 6): RxD low for two characters
      ---------------------------------------------------------------------
      setup(x"4E", x"27");
      rxd_m <= '0'; wait for 25 * 16 * TCK;
      rd('1', s);
      check("break_detect", s(6) = '1', "status=" & hex(s) & " (VT100 firmware never reads bit 6)");
      rxd_m <= '1'; wait for 2 * 16 * TCK;

      ---------------------------------------------------------------------
      -- x1 mode (not used by the VT100): a transmitter on the same clock
      -- changes RxD on the falling edge of RxC, one bit per RxC period
      ---------------------------------------------------------------------
      setup(x"4D", x"27");
      monitor_fmt(TCK, 8, 0); n0 := mon_cnt; wait for 0 ns;
      wr('0', x"96");
      wait_chars(n0 + 1, 30 * TCK);
      check("x1_tx", mon_cnt = n0 + 1 and mon_data(n0) = x"96" and mon_bad = 0,
            "first=" & hex(mon_data(n0)));
      wait for 4 * TCK;
      wait until falling_edge(rxc);
      rx_char(x"96", 8, 0, false, '1', TCK);
      wait for 4 * TCK;
      rd('0', s);
      check("x1_rx", s = x"96", "data=" & hex(s));

      wait for 10 * TCK;
      report "SUMMARY IMPL=" & integer'image(IMPL) & " failures=" & integer'image(fails);
      done <= true;
      wait;
   end process;

   -- Back-to-back 8N1 stream of 16 characters (61h..70h) at full rate,
   -- with the receiver's clock 2 % slow against the sender
   rxgen: process
      variable v : std_logic_vector(7 downto 0);
   begin
      wait until stream_go;
      wait for 3.7 * TCK;
      for i in 0 to 15 loop
         v := std_logic_vector(to_unsigned(16#61# + i, 8));
         rxd_s <= '0'; wait for 16 * TCK * 0.98;
         for b in 0 to 7 loop rxd_s <= v(b); wait for 16 * TCK * 0.98; end loop;
         rxd_s <= '1'; wait for 16 * TCK * 0.98;
      end loop;
      wait until not stream_go;
   end process;
end architecture;
