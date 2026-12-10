-- i8251A_mister: the MiSTer-derived i8251_async core behind the same port
-- list as i8251a.vhd (entity i8251A), so BV3 can use either one by changing
-- only the instantiated entity name.
--
-- Licence: i8251_async.vhd is a translation of GPL-2.0 code (see its header),
-- so a build that includes this wrapper includes GPL-2.0 code.
--
-- Adaptation:
--   * CPU bus: active-low CS/RD/WR become the core's active-high levels; the
--     core takes one event per access itself (rising edge of cs and wr/rd).
--   * TxC/RxC: the core wants one clk_i pulse per serial clock cycle. The
--     8251A shifts TxD out on the falling edge of TxC and samples RxD on the
--     rising edge of RxC, so the pulses are made from those edges.
--   * Pins: TxRDY = buffer empty and TxEN and CTS (8251A data sheet: the
--     status bit is not gated, the pin is); RxRDY = RxRDY flag and RxE, as in
--     i8251a.vhd; TxEMPTY = status bit 2.
--   * D_o is driven only while the chip is read, as in i8251a.vhd.
library ieee;
use ieee.std_logic_1164.all;

entity i8251A_mister is
    Port (
        clk_i         : in    STD_LOGIC;
        reset_i       : in    STD_LOGIC;
        D_i           : in    STD_LOGIC_VECTOR(7 downto 0);
        D_o           : out   STD_LOGIC_VECTOR(7 downto 0);
        n_cs_i        : in    STD_LOGIC;
        c_d_i         : in    STD_LOGIC;
        rd_n_i        : in    STD_LOGIC;
        wr_n_i        : in    STD_LOGIC;
        txd_i         : out   STD_LOGIC := '1';
        txc_n_i       : in    STD_LOGIC;
        txrdy_o       : out   STD_LOGIC;
        txempty_o     : out   STD_LOGIC;
        rxd_i         : in    STD_LOGIC;
        rxc_n_i       : in    STD_LOGIC;
        rxrdy_o       : out   STD_LOGIC;
        n_dsr_i       : in    STD_LOGIC := '1';
        n_dtr_o       : out   STD_LOGIC := '1';
        n_rts_o       : out   STD_LOGIC := '1';
        n_cts_i       : in    STD_LOGIC := '0'
    );
end i8251A_mister;

architecture rtl of i8251A_mister is
   signal txc_d, rxc_d     : std_logic := '1';
   signal txc_p, rxc_p     : std_logic;
   signal dout             : std_logic_vector(7 downto 0);
   signal buf_empty, tx_en : std_logic;
   signal rx_rdy, rx_en    : std_logic;
begin
   process (clk_i)
   begin
      if rising_edge(clk_i) then
         txc_d <= txc_n_i;
         rxc_d <= rxc_n_i;
      end if;
   end process;
   -- txc_n_i/rxc_n_i carry the TxC/RxC level (the "_n" is i8251a.vhd's
   -- naming; BV3 connects the COM5016 FT/FR outputs to them directly)
   txc_p <= txc_d and not txc_n_i;   -- TxC falling edge
   rxc_p <= rxc_n_i and not rxc_d;   -- RxC rising edge

   core: entity work.i8251_async
      port map (
         clk   => clk_i,
         reset => reset_i,
         cs    => not n_cs_i,
         a0    => c_d_i,
         wr    => not wr_n_i,
         rd    => not rd_n_i,
         din   => D_i,
         dout  => dout,
         txc   => txc_p,
         rxc   => rxc_p,
         txd   => txd_i,
         rxd   => rxd_i,
         rts_n => n_rts_o,
         dtr_n => n_dtr_o,
         cts_n => n_cts_i,
         dsr_n => n_dsr_i,
         tx_empty_buf => buf_empty,
         tx_en        => tx_en,
         rx_rdy_o     => rx_rdy,
         rx_en        => rx_en,
         tx_empty     => txempty_o
      );

   txrdy_o <= buf_empty and tx_en and not n_cts_i;
   rxrdy_o <= rx_rdy and rx_en;
   D_o     <= dout when (n_cs_i = '0' and rd_n_i = '0') else (others => 'Z');
end rtl;
