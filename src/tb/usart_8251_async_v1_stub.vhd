-- Stand-in for tb/ref/usart_8251_async_v1.vhd (not in the repository), so
-- tb_i8251_compare elaborates without it. Selecting IMPL=2 with this stub
-- stops the run.
library ieee; use ieee.std_logic_1164.all;
entity usart_8251_async_v1 is
   port (clk, reset, cs_n, c_d_n, rd_n, wr_n : in std_logic;
         d_in : in std_logic_vector(7 downto 0); d_out : out std_logic_vector(7 downto 0);
         txd : out std_logic; txc_n : in std_logic; txrdy, txempty : out std_logic;
         rxd, rxc_n : in std_logic; rxrdy, syndet_bd : out std_logic;
         dsr_n : in std_logic; dtr_n : out std_logic; cts_n : in std_logic; rts_n : out std_logic);
end;
architecture stub of usart_8251_async_v1 is
begin
   assert false report "usart_8251_async_v1 is not in the repository" severity failure;
end;
