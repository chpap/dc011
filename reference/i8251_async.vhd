-- i8251_async: VHDL translation of i8251_async.sv from the MiSTer
-- TatungEinstein core
--   https://github.com/MiSTer-devel/TatungEinstein_MiSTer
--   rtl/serial/i8251_async.sv (master, fetched 2026-12-10)
-- That repository is licensed under the GNU General Public License,
-- version 2. This translation is a derived work and is under the same
-- licence.
--
-- The translation is line-for-line: same registers, same priorities (a later
-- assignment in the process wins, as a later non-blocking assignment does in
-- the original), same reset values. Five extra output ports at the end of the
-- port list expose internal flags for the 8251A pins; nothing else is added. tb/i8251_async_equiv.sh runs the original
-- (Icarus Verilog) and this file (GHDL) on the same random stimulus and
-- compares every output on every clock.
--
-- Original header:
--
-- uPD8251A USART (Einstein I060, ports 10h data / 11h mode-command-status),
-- asynchronous mode only, with real serial lines (MiSTer UART).
--
-- TxC and RxC are the CTC's channel 0 and 1 ZC/TO outputs (MAME
-- einstein.cpp zc_callback<0>/<1>; service manual: CTC CLK/TRG 2 MHz, so
-- time constant 13 with factor 16 is 9600 baud). They arrive here as one
-- clk pulse per TxC/RxC cycle.
--
--   mode (first write to 11h after reset or internal reset):
--     7-6 stop bits (01 1, 10 1.5, 11 2), 5 even parity, 4 parity enable,
--     3-2 character length (5 + n bits), 1-0 baud factor (01 x1, 10 x16,
--     11 x64; 00 = sync, not modelled: treated as x1)
--   command: 6 internal reset, 5 RTS, 4 error reset, 3 send break,
--     2 RxE, 1 DTR, 0 TxEN
--   status: 7 DSR, 6 SYNDET/BRKDET, 5 FE, 4 OE, 3 PE, 2 TxEMPTY, 1 RxRDY,
--     0 TxRDY
-- Sources: NEC uPD8251A data sheet; MAME i8251.cpp.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity i8251_async is
   port (
      clk    : in  std_logic;
      reset  : in  std_logic;
      cs     : in  std_logic;                     -- held for the access
      a0     : in  std_logic;                     -- 0 data, 1 control/status
      wr     : in  std_logic;                     -- write strobe (level, with cs)
      rd     : in  std_logic;                     -- read strobe (level, with cs)
      din    : in  std_logic_vector(7 downto 0);
      dout   : out std_logic_vector(7 downto 0);

      txc    : in  std_logic;                     -- one-clk pulses
      rxc    : in  std_logic;

      txd    : out std_logic;
      rxd    : in  std_logic;
      rts_n  : out std_logic;
      dtr_n  : out std_logic;
      cts_n  : in  std_logic;
      dsr_n  : in  std_logic;

      -- Added in the translation (not in the original): the status flags and
      -- command bits the 8251A pins are made from, so that a wrapper can
      -- build TxRDY, RxRDY and TxEMPTY. They change nothing above.
      tx_empty_buf : out std_logic;              -- status bit 0 (buffer empty)
      tx_en        : out std_logic;              -- command bit 0 (TxEN)
      rx_rdy_o     : out std_logic;              -- status bit 1
      rx_en        : out std_logic;              -- command bit 2 (RxE)
      tx_empty     : out std_logic               -- status bit 2 (TxEMPTY)
   );
end entity i8251_async;

architecture rtl of i8251_async is
   signal mode      : std_logic_vector(7 downto 0) := (others => '0');
   signal command   : std_logic_vector(7 downto 0) := (others => '0');
   signal mode_next : std_logic := '1';

   -- one event per access
   signal old_wr, old_rd : std_logic := '0';
   signal wr_e, rd_e, rd_end : std_logic;

   signal nbits  : unsigned(3 downto 0);
   signal factor : unsigned(6 downto 0);

   -- transmit
   signal tx_buf   : std_logic_vector(7 downto 0) := (others => '0');
   signal tx_full  : std_logic := '0';               -- a byte waits in the buffer
   signal tx_sh    : std_logic_vector(11 downto 0) := (others => '1');
   signal tx_left  : unsigned(3 downto 0) := (others => '0');  -- bits still to send
   signal tx_div   : unsigned(6 downto 0) := (others => '0');
   signal tx_busy  : std_logic;
   signal txrdy_st : std_logic;
   signal txempty  : std_logic;
   signal tx_len   : unsigned(3 downto 0);
   signal tx_stop  : unsigned(3 downto 0);
   signal txd_r    : std_logic := '1';

   -- receive
   signal rxd_s   : std_logic_vector(1 downto 0) := "11";
   signal rx_in   : std_logic;
   signal rx_data : std_logic_vector(7 downto 0) := (others => '0');
   signal rx_rdy, oe, fe, pe : std_logic := '0';
   signal rx_act  : std_logic := '0';
   signal rx_div  : unsigned(6 downto 0) := (others => '0');
   signal rx_bit  : unsigned(3 downto 0) := (others => '0');  -- 0 start, 1..nbits data, then parity, stop
   signal rx_sh   : std_logic_vector(7 downto 0) := (others => '0');
   signal rx_par  : std_logic := '0';

   -- start, data, parity and stop bits, LSB first, idle (1) above them
   function frame(d : std_logic_vector(7 downto 0); n : unsigned(3 downto 0);
                  m : std_logic_vector(7 downto 0)) return std_logic_vector is
      variable f : std_logic_vector(11 downto 0) := (others => '1');
      variable p : std_logic := not m(5);           -- even: xor, odd: xnor
   begin
      f(0) := '0';
      for i in 0 to 7 loop
         if i < to_integer(n) then
            f(1 + i) := d(i);
            p := p xor d(i);
         end if;
      end loop;
      if m(4) = '1' then
         f(1 + to_integer(n)) := p;
      end if;
      return f;
   end function;
begin
   rts_n <= not command(5);
   dtr_n <= not command(1);
   txd   <= txd_r;

   tx_empty_buf <= txrdy_st;
   tx_en        <= command(0);
   rx_rdy_o     <= rx_rdy;
   rx_en        <= command(2);
   tx_empty     <= txempty;

   wr_e   <= cs and wr and not old_wr;
   rd_e   <= cs and rd and not old_rd;   -- start of a read
   rd_end <= not (cs and rd) and old_rd;

   nbits  <= 5 + unsigned("00" & mode(3 downto 2));
   factor <= to_unsigned(64, 7) when mode(1 downto 0) = "11" else
             to_unsigned(16, 7) when mode(1 downto 0) = "10" else
             to_unsigned(1, 7);

   tx_busy  <= '1' when tx_left /= 0 else '0';
   txrdy_st <= not tx_full;
   -- TxEMPTY: nothing in the shift register (a byte waiting in the buffer with
   -- the transmitter disabled still reads TxEMPTY)
   txempty  <= not tx_busy;
   -- start, data, parity, stop bits; 1.5 stop bits are sent as 2
   tx_stop  <= to_unsigned(1, 4) when mode(7 downto 6) = "01" else to_unsigned(2, 4);
   tx_len   <= 1 + nbits + unsigned'("000" & mode(4)) + tx_stop;

   rx_in <= rxd_s(1);

   dout <= (not dsr_n) & '0' & fe & oe & pe & txempty & rx_rdy & txrdy_st when a0 = '1'
           else rx_data;

   process (clk)
      variable f : std_logic_vector(11 downto 0);
   begin
      if rising_edge(clk) then
         old_wr <= cs and wr;
         old_rd <= cs and rd;
         rxd_s  <= rxd_s(0) & rxd;

         if reset = '1' then
            mode_next <= '1';
            mode      <= (others => '0');
            command   <= (others => '0');
            tx_full   <= '0';
            tx_left   <= (others => '0');
            txd_r     <= '1';
            rx_rdy <= '0'; oe <= '0'; fe <= '0'; pe <= '0'; rx_act <= '0';
         else
            -- ---- CPU
            if wr_e = '1' then
               if a0 = '0' then
                  tx_buf  <= din;
                  tx_full <= '1';
               elsif mode_next = '1' then
                  mode      <= din;
                  mode_next <= '0';
               else
                  command <= din;
                  if din(4) = '1' then
                     oe <= '0'; fe <= '0'; pe <= '0';
                  end if;
                  if din(6) = '1' then
                     mode_next <= '1';
                     command   <= (others => '0');
                     tx_full   <= '0';
                  end if;
               end if;
            end if;
            if rd_end = '1' and a0 = '0' then
               rx_rdy <= '0';
            end if;

            -- ---- transmitter
            if txc = '1' then
               if tx_busy = '1' then
                  if tx_div = factor - 1 then
                     tx_div  <= (others => '0');
                     txd_r   <= tx_sh(0);
                     tx_sh   <= '1' & tx_sh(11 downto 1);
                     tx_left <= tx_left - 1;
                  else
                     tx_div <= tx_div + 1;
                  end if;
               elsif tx_full = '1' and command(0) = '1' and cts_n = '0' then
                  -- the start bit goes out now; the last of tx_len shifts
                  -- ends the final stop bit
                  f       := frame(tx_buf, nbits, mode);
                  tx_sh   <= '1' & f(11 downto 1);
                  txd_r   <= '0';
                  tx_left <= tx_len;
                  tx_div  <= (others => '0');
                  tx_full <= '0';
               else
                  txd_r <= not command(3);   -- idle mark, or send break
               end if;
            end if;

            -- ---- receiver
            if rxc = '1' and command(2) = '1' then
               if rx_act = '0' then
                  if rx_in = '0' then
                     rx_act <= '1';
                     rx_bit <= (others => '0');
                     -- sample mid-bit: half a bit for the start bit
                     if factor = 1 then
                        rx_div <= (others => '0');
                     else
                        rx_div <= '0' & factor(6 downto 1);
                     end if;
                  end if;
               elsif rx_div /= 0 then
                  rx_div <= rx_div - 1;
               else
                  rx_div <= factor - 1;
                  if rx_bit = 0 then
                     if rx_in = '1' then
                        rx_act <= '0';   -- false start
                     end if;
                     rx_sh  <= (others => '0');
                     rx_par <= not mode(5);
                  elsif rx_bit <= nbits then
                     rx_sh(to_integer(rx_bit) - 1) <= rx_in;
                     rx_par <= rx_par xor rx_in;
                  elsif mode(4) = '1' and rx_bit = nbits + 1 then
                     rx_par <= rx_par xor rx_in;
                  else
                     -- first stop bit
                     rx_act  <= '0';
                     rx_data <= rx_sh;
                     if rx_rdy = '1' then
                        oe <= '1';
                     end if;
                     rx_rdy <= '1';
                     if rx_in = '0' then
                        fe <= '1';
                     end if;
                     if mode(4) = '1' and rx_par = '1' then
                        pe <= '1';
                     end if;
                  end if;
                  rx_bit <= rx_bit + 1;
               end if;
            end if;
         end if;
      end if;
   end process;
end architecture rtl;
