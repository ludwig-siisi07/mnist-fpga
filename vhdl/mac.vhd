-- The single multiply-accumulate unit.
--   load = '1' : acc <= bias
--   en   = '1' : acc <= acc + w * a   (w signed 4-bit, a unsigned 8-bit)
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity mac is
    port (
        clk  : in  std_logic;
        load : in  std_logic;
        en   : in  std_logic;
        bias : in  signed(19 downto 0);
        w    : in  signed(3 downto 0);
        a    : in  unsigned(7 downto 0);
        acc  : out signed(19 downto 0)
    );
end entity;

architecture rtl of mac is
    signal total : signed(19 downto 0) := (others => '0');
    attribute use_dsp : string;
    attribute use_dsp of total : signal is "yes";
begin
    process (clk)
    begin
        if rising_edge(clk) then
            if load = '1' then
                total <= bias;
            elsif en = '1' then
                total <= total + resize(w * signed('0' & a), total'length);
            end if;
        end if;
    end process;

    acc <= total;
end architecture;
