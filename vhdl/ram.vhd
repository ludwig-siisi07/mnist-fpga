-- 1024 x 8 block RAM for activations: one write port, one read port.
-- Read data appears two clocks after the address.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity ram is
    port (
        clk   : in  std_logic;
        we    : in  std_logic;
        waddr : in  unsigned(9 downto 0);
        wdata : in  unsigned(7 downto 0);
        raddr : in  unsigned(9 downto 0);
        rdata : out unsigned(7 downto 0)
    );
end entity;

architecture rtl of ram is
    type mem_t is array (0 to 1023) of unsigned(7 downto 0);
    signal mem : mem_t := (others => (others => '0'));
    attribute ram_style : string;
    attribute ram_style of mem : signal is "block";

    signal q : unsigned(7 downto 0) := (others => '0');
begin
    process (clk)
    begin
        if rising_edge(clk) then
            if we = '1' then
                mem(to_integer(waddr)) <= wdata;
            end if;
            q     <= mem(to_integer(raddr));
            rdata <= q;
        end if;
    end process;
end architecture;
