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

library work;
-- use work.utils_pkg.all;

package xilinx_block_ram_pkg is
   
   component xilinx_block_ram_dual_port
      generic (
         ADDR_A_WIDTH : positive := 8;
         ADDR_B_WIDTH : positive := 8;
         DATA_A_WIDTH : positive := 10;
         DATA_B_WIDTH : positive := 10);
      port (
         addr_a : in  std_logic_vector(ADDR_A_WIDTH-1 downto 0);
         addr_b : in  std_logic_vector(ADDR_B_WIDTH-1 downto 0);
         din_a  : in  std_logic_vector(DATA_A_WIDTH-1 downto 0);
         din_b  : in  std_logic_vector(DATA_B_WIDTH-1 downto 0);
         dout_a : out std_logic_vector(DATA_A_WIDTH-1 downto 0);
         dout_b : out std_logic_vector(DATA_B_WIDTH-1 downto 0);
         we_a   : in  std_logic;
         we_b   : in  std_logic;
         en_a   : in  std_logic;
         en_b   : in  std_logic;
         ssr_a  : in  std_logic;
         ssr_b  : in  std_logic;
         clk_a  : in  std_logic;
         clk_b  : in  std_logic);
   end component;
   
end xilinx_block_ram_pkg;
