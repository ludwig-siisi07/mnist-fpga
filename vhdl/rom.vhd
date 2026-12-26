-- Block RAM ROM filled from a hex file (one value per line).
-- Data appears two clocks after en = '1' (memory register + output register).
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.textio.all;

entity rom is
    generic (
        WIDTH     : positive;
        DEPTH     : positive;
        ADDR_W    : positive;
        INIT_FILE : string
    );
    port (
        clk  : in  std_logic;
        en   : in  std_logic;
        addr : in  unsigned(ADDR_W - 1 downto 0);
        data : out std_logic_vector(WIDTH - 1 downto 0)
    );
end entity;

architecture rtl of rom is
    type mem_t is array (0 to DEPTH - 1) of std_logic_vector(WIDTH - 1 downto 0);

    -- Nested loops keep each loop below Vivado's iteration limit.
    impure function load_file return mem_t is
        file f     : text open read_mode is INIT_FILE;
        variable l : line;
        variable v : std_logic_vector(WIDTH - 1 downto 0);
        variable m : mem_t;
    begin
        for i in 0 to (DEPTH - 1) / 1024 loop
            for j in 0 to 1023 loop
                exit when i * 1024 + j >= DEPTH;
                readline(f, l);
                hread(l, v);
                m(i * 1024 + j) := v;
            end loop;
        end loop;
        return m;
    end function;

    constant MEM : mem_t := load_file;
    attribute rom_style : string;
    attribute rom_style of MEM : constant is "block";

    signal q : std_logic_vector(WIDTH - 1 downto 0) := (others => '0');
begin
    process (clk)
    begin
        if rising_edge(clk) then
            if en = '1' then
                q <= MEM(to_integer(addr));
            end if;
            data <= q;
        end if;
    end process;
end architecture;
