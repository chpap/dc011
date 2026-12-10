-- Self-checking test of the keyboard test button in kb_uart.vhd.
--
-- The testbench plays the terminal side (the keyboard UART on BV6): it sends
-- the status byte with the "start scan" bit (bit 6) and collects the key
-- addresses the keyboard returns, up to the 0x7F end-of-scan marker.
--
--   no press         -> 7F
--   press 1 (held)   -> 00 7F   (first press types address 0x00)
--   after release    -> 7F      (once the minimum hold time is over)
--   press 2 (short)  -> 01 7F   (a short press is still held down for the
--                                minimum hold time, so a scan sees it)
--   press 3 bouncy   -> 02 7F   (contact bounce does not count as presses)
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.vt100_pkg.all;

entity kb_uart_tb is
end entity kb_uart_tb;

architecture sim of kb_uart_tb is
   constant CLK_PERIOD : time := 10 ns;      -- 100 MHz system clock
   constant KBD_PERIOD : time := 7945 ns;    -- LBA4, keyboard UART clock
   constant DEBOUNCE   : positive := 1000;   -- 10 us (shortened for sim)
   constant MIN_HOLD   : natural  := 500_000; -- 5 ms (shortened for sim)

   signal clk, kbd_clk : std_ulogic := '0';
   signal btn : std_ulogic := '0';
   signal rx_kbd, tx_kbd : std_ulogic;
   signal ps2_clk, ps2_data : std_logic := 'H';
   signal leds : std_ulogic_vector(5 downto 0);
   signal debug : std_ulogic_vector(31 downto 0);

   -- terminal side UART
   signal h_rr : std_ulogic_vector(7 downto 0);
   signal h_dr, h_thre : std_ulogic;
   signal h_n_drr : std_ulogic := '1';
   signal h_n_thrl : std_ulogic := '1';
   signal h_tr : std_ulogic_vector(7 downto 0) := (others => '0');
   signal done : boolean := false;

   type byte_list is array (natural range <>) of std_ulogic_vector(7 downto 0);
begin
   clk <= not clk after CLK_PERIOD / 2 when not done;
   kbd_clk <= not kbd_clk after KBD_PERIOD / 2 when not done;

   dut: entity work.kb_uart
      generic map (btn_debounce_cycles => DEBOUNCE, btn_min_hold_cycles => MIN_HOLD,
                   btn_first_key => "0000000")
      port map (
         clk_i => clk, RX_KBD_o => rx_kbd, TX_KBD_i => tx_kbd,
         KBD_CLK_i => kbd_clk, btn1_i => btn,
         ps2_clk => ps2_clk, ps2_data => ps2_data,
         LEDs => leds, DEBUG => debug);

   host: entity work.TR1602
      port map (
         rrd_i => '0', rr_o => h_rr, pe_o => open, fe_o => open, oe_o => open,
         sfd_i => '0', rrc_i => kbd_clk, n_drr_i => h_n_drr, dr_o => h_dr,
         r_i => rx_kbd, mr_i => '0', thre_o => h_thre, n_thrl_i => h_n_thrl,
         tre_o => open, tro_o => tx_kbd, tr_i => h_tr, crl_i => '1',
         pi_i => '1', sbs_i => '0', wls_i => "11", epe_i => '1',
         trc_i => kbd_clk);

   stim: process
      -- One scan: send the start-scan status byte, collect the reply.
      procedure scan(expected : byte_list; name : string) is
         variable got : byte_list(0 to 15);
         variable n : natural := 0;
         variable ok : boolean;
      begin
         wait until rising_edge(clk) and h_thre = '1';
         h_tr <= x"40";                       -- bit 6: start scan
         h_n_thrl <= '0';
         wait for 2 * KBD_PERIOD;
         h_n_thrl <= '1';
         loop
            wait until h_dr = '1' for 20 ms;
            assert h_dr = '1' report name & ": no reply from keyboard" severity failure;
            got(n) := h_rr;
            n := n + 1;
            h_n_drr <= '0';
            wait for 100 ns;
            h_n_drr <= '1';
            wait for 100 ns;
            exit when got(n - 1) = x"7F" or n = got'length;
         end loop;
         ok := n = expected'length;
         for i in 0 to n - 1 loop
            report name & ": got 0x" & to_hstring(got(i));
            if ok then
               ok := got(i) = expected(i);
            end if;
         end loop;
         assert ok report name & ": wrong key addresses" severity failure;
      end procedure;
   begin
      -- The keyboard UART sends one byte (0x00) at power-up, before any
      -- scan: its transmit strobe flip-flop starts low. Drop it.
      wait for 3 ms;
      if h_dr = '1' then
         report "power-up byte 0x" & to_hstring(h_rr);
         h_n_drr <= '0'; wait for 100 ns; h_n_drr <= '1';
      end if;

      scan((0 => x"7F"), "idle");

      -- press 1, held through the scan
      btn <= '1';
      wait for 100 us;
      assert debug(7) = '1' and debug(6 downto 0) = "0000000"
         report "press 1: key 0x00 not down" severity failure;
      scan((x"00", x"7F"), "press 1 held");
      btn <= '0';
      wait for 6 ms;                          -- past the minimum hold
      scan((0 => x"7F"), "after release");

      -- press 2: shorter than a scan
      btn <= '1';
      wait for 50 us;
      btn <= '0';
      wait for 50 us;
      assert debug(7) = '1' report "press 2: key not held after release" severity failure;
      scan((x"01", x"7F"), "press 2 short");
      wait for 6 ms;

      -- press 3: contact bounce (pulses shorter than the debounce time)
      for i in 1 to 5 loop
         btn <= '1'; wait for 3 us;
         btn <= '0'; wait for 3 us;
      end loop;
      btn <= '1';
      wait for 100 us;
      scan((x"02", x"7F"), "press 3 bouncy");
      btn <= '0';
      wait for 6 ms;
      scan((0 => x"7F"), "idle again");

      report "kb_uart_tb: PASS";
      done <= true;
      wait;
   end process;
end architecture sim;
