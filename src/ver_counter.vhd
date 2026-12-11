-- Copyright (c) 2026 Christos Papachristou <tsoupap@gmail.com>
--
--   Licensed under the Apache License, Version 2.0 (the "License");
--   you may not use this file except in compliance with the License.
--   You may obtain a copy of the License at
--
--     http://www.apache.org/licenses/LICENSE-2.0
--
--   Unless required by applicable law or agreed to in writing, software
--   distributed under the License is distributed on an "AS IS" BASIS,
--   WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
--   See the License for the specific language governing permissions and
--   limitations under the License.

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.math_real.all;
use work.dc0112_pkg.all;


entity ver_counter is
    port (
        clock_2hf_i: in  std_ulogic; -- input clock signal
        clock_h5_i: in  std_ulogic; -- input clock signal
        hcdiv_i : in std_ulogic_vector(8 downto 0);
        rst_i : in  std_ulogic; -- reset signal
        interlaced_i: in  std_ulogic;
        hertz60_i: in  std_ulogic;
        n_vrst_o : out  std_ulogic;
        div_o : out std_ulogic_vector(9 downto 0 )
    );
end entity ver_counter;


architecture rtl of ver_counter is
    signal div: std_ulogic_vector(9 downto 0) := (others => '0'); 
    signal vt: vtiming_t;
begin
    -- per-mode constants (field length etc.), see vtiming_t in dc0112_pkg
    vt <= vtiming_sel(hertz60_i, interlaced_i);
    vert_div: process(clock_2hf_i,rst_i)
    begin
	if rst_i = '1' then
	  div <= (others => '0');
        elsif rising_edge(clock_2hf_i) then
	  if unsigned(div) >= vt.field_len - 1 then
	     div <= (others => '0');
          else
	     div <= std_ulogic_vector(unsigned(div) + 1);
    	  end if;
       end if;
    end process vert_div;

    div_o(9 downto 0) <= div;
    -- low at the start of the vertical reset window, while the horizontal
    -- counter is in the (mode independent) line position decoded below
    n_vrst_o <= '0' when ((nor hcdiv_i(6 downto 4)) and (hcdiv_i(7) xor hcdiv_i(8))) = '1'
                         and in_window(div, vt.vrst_first, vt.vrst_last)
                else '1';

end architecture rtl;
