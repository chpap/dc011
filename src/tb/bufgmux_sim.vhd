-- ============================================================================
-- Behavioural simulation model of the Xilinx BUFGMUX primitive, for GHDL.
--
-- Simulation only. Do not add this file to synthesis: there, BUFGMUX must stay
-- a black box so that Vivado / yosys map it to the real primitive. Vivado's
-- batch script only reads top-level *.vhd files, so this file (in tb/) is not
-- picked up, and Vivado simulation uses the UNISIM model instead.
--
-- Behaviour (BUFGMUX, IGNORE = 0, starts on I0):
--   * O follows I0 when S = '0' and I1 when S = '1'.
--   * When S changes, O keeps following the old clock until that clock is
--     low, then holds low until the next falling edge of the new clock, then
--     follows the new clock. So a select change never produces a runt pulse
--     on O.
-- ============================================================================
library ieee;
use ieee.std_logic_1164.all;

entity BUFGMUX is
  port (
    O  : out std_ulogic;
    I0 : in  std_ulogic;
    I1 : in  std_ulogic;
    S  : in  std_ulogic
  );
end entity;

architecture sim of BUFGMUX is
  signal cur  : std_ulogic := '0';   -- input currently driving O
  signal hold : boolean    := false; -- old clock is low: O held low
begin
  switch: process (I0, I1, S)
    function low(c : std_ulogic; a, b : std_ulogic) return boolean is
    begin
      if c = '0' then return a = '0'; else return b = '0'; end if;
    end function;
  begin
    if (S = '0' or S = '1') and S /= cur then
      if not hold then
        if low(cur, I0, I1) then
          hold <= true;               -- old clock is low: freeze O low
        end if;
      elsif (S = '0' and I0'event and I0 = '0') or
            (S = '1' and I1'event and I1 = '0') then
        -- falling edge of the new clock: switch to it. Waiting for the edge,
        -- not just a low level, gives O a full low phase even when the old
        -- clock's falling edge and the new clock's rising edge coincide.
        cur  <= S;
        hold <= false;
      end if;
    end if;
  end process;

  O <= '0' when hold else I0 when cur = '0' else I1;
end architecture;
