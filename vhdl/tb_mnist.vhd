-- Self-checking testbench. Compares all 10 scores and the digit of each image
-- with the Python integer model (files written by scripts/make_vectors.py).
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.textio.all;
use std.env.finish;

entity tb_mnist is
    generic (N_IMAGES : positive := 10);
end entity;

architecture sim of tb_mnist is
    signal clk         : std_logic := '0';
    signal rst         : std_logic := '1';
    signal pix_we      : std_logic := '0';
    signal pix_addr    : std_logic_vector(9 downto 0) := (others => '0');
    signal pix_data    : std_logic_vector(7 downto 0) := (others => '0');
    signal start       : std_logic := '0';
    signal busy        : std_logic;
    signal score_valid : std_logic;
    signal score_idx   : std_logic_vector(3 downto 0);
    signal score       : std_logic_vector(19 downto 0);
    signal done        : std_logic;
    signal digit       : std_logic_vector(3 downto 0);
begin
    clk <= not clk after 5 ns;

    dut : entity work.mnist_top
        port map (clk => clk, rst => rst, pix_we => pix_we, pix_addr => pix_addr,
                  pix_data => pix_data, start => start, busy => busy,
                  score_valid => score_valid, score_idx => score_idx,
                  score => score, done => done, digit => digit);

    -- Inputs change and outputs are sampled on the falling edge.
    stimulus : process
        file images  : text open read_mode is "tb_images.mem";
        file scores  : text open read_mode is "tb_scores.mem";
        file digits  : text open read_mode is "tb_digits.mem";
        variable l   : line;
        variable b8  : std_logic_vector(7 downto 0);
        variable b32 : std_logic_vector(31 downto 0);
        variable b4  : std_logic_vector(3 downto 0);
        type score_array is array (0 to 9) of integer;
        variable expected : score_array;
        variable got      : natural;
        variable cycles   : natural;
        variable errors   : natural := 0;
        variable checked  : natural := 0;
    begin
        for i in 1 to 20 loop
            wait until falling_edge(clk);
        end loop;
        rst <= '0';

        for img in 0 to N_IMAGES - 1 loop
            for p in 0 to 783 loop
                readline(images, l);
                hread(l, b8);
                wait until falling_edge(clk);
                pix_we   <= '1';
                pix_addr <= std_logic_vector(to_unsigned(p, 10));
                pix_data <= b8;
            end loop;
            wait until falling_edge(clk);
            pix_we <= '0';
            for k in 0 to 9 loop
                readline(scores, l);
                hread(l, b32);
                expected(k) := to_integer(signed(b32));
            end loop;
            readline(digits, l);
            hread(l, b4);

            start <= '1';
            wait until falling_edge(clk);
            start <= '0';

            got    := 0;
            cycles := 1;
            while done /= '1' loop
                if score_valid = '1' then
                    if got > 9 or to_integer(unsigned(score_idx)) /= got then
                        report "image " & integer'image(img) & ": unexpected score index" severity error;
                        errors := errors + 1;
                    else
                        checked := checked + 1;
                        if to_integer(signed(score)) /= expected(got) then
                            report "image " & integer'image(img) & " score " & integer'image(got)
                                & ": got " & integer'image(to_integer(signed(score)))
                                & ", expected " & integer'image(expected(got)) severity error;
                            errors := errors + 1;
                        end if;
                    end if;
                    got := got + 1;
                end if;
                wait until falling_edge(clk);
                cycles := cycles + 1;
                assert cycles < 1000000 report "FAIL: timeout waiting for done" severity failure;
            end loop;

            if got /= 10 then
                report "image " & integer'image(img) & ": " & integer'image(got) & " scores" severity error;
                errors := errors + 1;
            end if;
            if digit /= b4 then
                report "image " & integer'image(img) & ": got digit " & integer'image(to_integer(unsigned(digit)))
                    & ", expected " & integer'image(to_integer(unsigned(b4))) severity error;
                errors := errors + 1;
            end if;
            report "image " & integer'image(img) & ": digit " & integer'image(to_integer(unsigned(digit)))
                & ", " & integer'image(cycles) & " cycles";
        end loop;

        if errors = 0 and checked = 10 * N_IMAGES then
            report "PASS: " & integer'image(N_IMAGES) & " images, " & integer'image(checked)
                & " scores and all digits match Python";
        else
            report "FAIL: " & integer'image(errors) & " mismatches" severity error;
        end if;
        finish;
    end process;
end architecture;
