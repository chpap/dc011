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
use ieee.std_logic_unsigned.all;
--use work.xilinx_block_ram_pkg.all;


entity er1400 is
	port
	(
		data_i	: in std_logic;
		data_o	: out std_logic;
		clk_i	: in std_logic  := '1';
		c_i     : in std_logic_vector (2 downto 0)
	);
end er1400;


architecture syn of er1400 is
   -- Model of the GI ER1400 (E24 on the BV2 sheet): 100 words x 14 bits.
   --
   -- c_i is wired as on the BV2 sheet: NVR latch D3 -> C3, D2 -> C2,
   -- D1 -> C1 through non-inverting 7417s, so c_i = (C3, C2, C1) and a
   -- latch bit of '1' is a high line. Commands from TM 4.5.3:
   --   111 Standby          001 Accept Address   101 Erase
   --   000 Accept Data      100 Write            110 Read
   --   010 Shift Data Out   011 Not Used
   -- The VT100 firmware writes these as latch values 2F (standby/idle
   -- between steps), 23/22 (address bits), 2D (read), 25 (shift out),
   -- 2B (erase), 29 (write), 40/41 (data bits), 30 (accept data, idle).
   --
   -- data_i and data_o are in the chip's logical sense (a stored 1). The
   -- board inverts both ways (see BV2): the firmware sends a 1 bit as
   -- latch D0 = 0 and reads it back as NVR DATA H = 0.
   --
   -- Timing as the firmware uses it: it changes the command just after
   -- LBA 7 falls and samples NVR DATA while LBA 7 is high. clk_i is
   -- not LBA 7, so the chip acts on the next LBA 7 falling edge, sampling
   -- the command and the data bit on that same edge (no extra command
   -- register stage). In Shift Data Out the current MSB is on data_o as
   -- soon as the command is applied; each clock shifts the next bit up.
   -- Erase and write complete in one clock (the firmware holds them for
   -- about 20 ms).
   type nvram_type is array (0 to 99) of std_ulogic_vector(13 downto 0);
   shared variable nvram : nvram_type := (others => (others => '0'));
   signal data_buf : std_ulogic_vector(13 downto 0) := (others => '0');
   signal address_buf : std_ulogic_vector(19 downto 0) := (others => '0');
   signal valid10, valid1 : boolean := false;
   signal address : integer range 0 to 99 := 0;

   function onehot(v : std_ulogic_vector(9 downto 0)) return integer is
   begin
     for i in 0 to 9 loop
       if v = std_ulogic_vector(to_unsigned(2**i, 10)) then
         return i;
       end if;
     end loop;
     return -1;
   end function;
begin

process(clk_i)
begin
  if rising_edge(clk_i) then
    case c_i is
      -- Accept Address: two 1-of-10 codes shifted in, first group ends
      -- up in bits 19..10.
      when "001" => address_buf <= address_buf(18 downto 0) & data_i;
      -- Read: copy the addressed word into the data register.
      when "110" =>
        if valid10 and valid1 then
          data_buf <= nvram(address);
        else
          data_buf <= (others => '0');
        end if;
      -- Shift Data Out: MSB first; data_o shows data_buf(13).
      when "010" => data_buf <= data_buf(12 downto 0) & '0';
      -- Erase: the addressed word becomes all zeros (TM 4.5.3).
      when "101" =>
        if valid10 and valid1 then
          nvram(address) := (others => '0');
        end if;
      -- Accept Data: serial data into the data register, MSB first.
      when "000" => data_buf <= data_buf(12 downto 0) & data_i;
      -- Write: a write can only set bits, so it is done after an erase.
      when "100" =>
        if valid10 and valid1 then
          nvram(address) := nvram(address) or data_buf;
        end if;
      -- Standby ("111") and Not Used ("011"): nothing.
      when others => null;
    end case;
  end if;
end process;

  -- Each group must hold exactly one 1; otherwise no word is selected
  -- (read gives zeros, erase and write do nothing).
  decode: process(address_buf)
    variable t, u : integer range -1 to 9;
  begin
    t := onehot(address_buf(19 downto 10));
    u := onehot(address_buf(9 downto 0));
    valid10 <= t >= 0;
    valid1  <= u >= 0;
    if t >= 0 and u >= 0 then
      address <= t * 10 + u;
    else
      address <= 0;
    end if;
  end process;

  -- The output driver is only on in Shift Data Out.
  data_o <= data_buf(13) when c_i = "010" else '0';

end syn;

