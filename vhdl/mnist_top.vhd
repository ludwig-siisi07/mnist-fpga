-- 784 -> 512 -> 256 -> 10 network computed with one multiply-accumulate unit.
--
-- Use: while busy = '0', write the 784 pixels (pix_we, pix_addr, pix_data),
-- then pulse start. The 10 scores come out one at a time (score_valid), then
-- done pulses with the predicted digit.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity mnist_top is
    port (
        clk         : in  std_logic;
        rst         : in  std_logic;
        pix_we      : in  std_logic;
        pix_addr    : in  std_logic_vector(9 downto 0);
        pix_data    : in  std_logic_vector(7 downto 0);
        start       : in  std_logic;
        busy        : out std_logic;
        score_valid : out std_logic;
        score_idx   : out std_logic_vector(3 downto 0);
        score       : out std_logic_vector(19 downto 0);
        done        : out std_logic;
        digit       : out std_logic_vector(3 downto 0)
    );
end entity;

architecture rtl of mnist_top is
    type int_array is array (0 to 2) of natural;
    constant N_IN  : int_array := (784, 512, 256);
    constant N_OUT : int_array := (512, 256, 10);
    constant SHIFT : int_array := (8, 6, 0);   -- mem/shifts.txt; last layer unused

    type state_t is (IDLE, FETCH_BIAS, WAIT_BIAS, LOAD_BIAS, RUN, DRAIN, STORE, FINISH);
    signal state  : state_t := IDLE;
    signal layer  : natural range 0 to 2 := 0;
    signal neuron : natural range 0 to 511 := 0;
    signal input  : natural range 0 to 783 := 0;
    signal waddr  : unsigned(18 downto 0) := (others => '0');

    signal issue      : std_logic;              -- a weight/input pair is read
    signal v1, v2, v3 : std_logic := '0';       -- follows it down the pipeline

    signal en0, en1, en2    : std_logic;        -- weight ROM enables
    signal ben0, ben1, ben2 : std_logic;        -- bias ROM enables
    signal wq0, wq1, wq2    : std_logic_vector(3 downto 0);
    signal bq0, bq1, bq2    : std_logic_vector(31 downto 0);
    signal nidx             : unsigned(8 downto 0);

    signal a_we, b_we       : std_logic;
    signal a_waddr          : unsigned(9 downto 0);
    signal a_wdata          : unsigned(7 downto 0);
    signal raddr            : unsigned(9 downto 0);
    signal a_rdata, b_rdata : unsigned(7 downto 0);

    signal w_reg   : signed(3 downto 0) := (others => '0');
    signal x_reg   : unsigned(7 downto 0) := (others => '0');
    signal bias    : signed(19 downto 0);
    signal acc     : signed(19 downto 0);
    signal mac_load : std_logic;
    signal act     : unsigned(7 downto 0);      -- acc after ReLU, shift, cap
    signal best    : signed(19 downto 0) := (others => '0');
    signal best_i  : natural range 0 to 9 := 0;

    function on_if(c : boolean) return std_logic is
    begin
        if c then return '1'; else return '0'; end if;
    end function;
begin
    ---------------------------------------------------------------- memories
    issue <= on_if(state = RUN);
    en0   <= issue and on_if(layer = 0);
    en1   <= issue and on_if(layer = 1);
    en2   <= issue and on_if(layer = 2);
    ben0  <= on_if(state = FETCH_BIAS and layer = 0);
    ben1  <= on_if(state = FETCH_BIAS and layer = 1);
    ben2  <= on_if(state = FETCH_BIAS and layer = 2);
    nidx  <= to_unsigned(neuron, 9);

    weights0 : entity work.rom
        generic map (WIDTH => 4, DEPTH => 401408, ADDR_W => 19, INIT_FILE => "layer0_weights.mem")
        port map (clk => clk, en => en0, addr => waddr, data => wq0);
    weights1 : entity work.rom
        generic map (WIDTH => 4, DEPTH => 131072, ADDR_W => 17, INIT_FILE => "layer1_weights.mem")
        port map (clk => clk, en => en1, addr => waddr(16 downto 0), data => wq1);
    weights2 : entity work.rom
        generic map (WIDTH => 4, DEPTH => 2560, ADDR_W => 12, INIT_FILE => "layer2_weights.mem")
        port map (clk => clk, en => en2, addr => waddr(11 downto 0), data => wq2);

    biases0 : entity work.rom
        generic map (WIDTH => 32, DEPTH => 512, ADDR_W => 9, INIT_FILE => "layer0_biases.mem")
        port map (clk => clk, en => ben0, addr => nidx, data => bq0);
    biases1 : entity work.rom
        generic map (WIDTH => 32, DEPTH => 256, ADDR_W => 8, INIT_FILE => "layer1_biases.mem")
        port map (clk => clk, en => ben1, addr => nidx(7 downto 0), data => bq1);
    biases2 : entity work.rom
        generic map (WIDTH => 32, DEPTH => 10, ADDR_W => 4, INIT_FILE => "layer2_biases.mem")
        port map (clk => clk, en => ben2, addr => nidx(3 downto 0), data => bq2);

    -- Buffer A holds the pixels, then layer 1's output. Buffer B holds layer 0's.
    a_we    <= pix_we when state = IDLE else on_if(state = STORE and layer = 1);
    a_waddr <= unsigned(pix_addr) when state = IDLE else resize(nidx, 10);
    a_wdata <= unsigned(pix_data) when state = IDLE else act;
    b_we    <= on_if(state = STORE and layer = 0);
    raddr   <= to_unsigned(input, 10);

    buffer_a : entity work.ram
        port map (clk => clk, we => a_we, waddr => a_waddr, wdata => a_wdata,
                  raddr => raddr, rdata => a_rdata);
    buffer_b : entity work.ram
        port map (clk => clk, we => b_we, waddr => resize(nidx, 10), wdata => act,
                  raddr => raddr, rdata => b_rdata);

    ---------------------------------------------------------------- datapath
    with layer select bias <=
        signed(bq0(19 downto 0)) when 0,
        signed(bq1(19 downto 0)) when 1,
        signed(bq2(19 downto 0)) when others;

    process (clk)
    begin
        if rising_edge(clk) then
            case layer is
                when 0      => w_reg <= signed(wq0); x_reg <= a_rdata;
                when 1      => w_reg <= signed(wq1); x_reg <= b_rdata;
                when others => w_reg <= signed(wq2); x_reg <= a_rdata;
            end case;
        end if;
    end process;

    mac_load <= on_if(state = LOAD_BIAS);

    mac0 : entity work.mac
        port map (clk => clk, load => mac_load, en => v3, bias => bias,
                  w => w_reg, a => x_reg, acc => acc);

    -- Same as requantise() in scripts/quantize.py.
    process (all)
        variable shifted : signed(20 downto 0);
    begin
        if layer = 0 then
            shifted := shift_right(resize(acc, 21) + 2 ** (SHIFT(0) - 1), SHIFT(0));
        else
            shifted := shift_right(resize(acc, 21) + 2 ** (SHIFT(1) - 1), SHIFT(1));
        end if;
        if acc < 0 then
            act <= (others => '0');
        elsif shifted > 255 then
            act <= (others => '1');
        else
            act <= unsigned(shifted(7 downto 0));
        end if;
    end process;

    ---------------------------------------------------------------- control
    busy        <= on_if(state /= IDLE);
    score_valid <= on_if(state = STORE and layer = 2);
    score_idx   <= std_logic_vector(nidx(3 downto 0));
    score       <= std_logic_vector(acc);
    done        <= on_if(state = FINISH);
    digit       <= std_logic_vector(to_unsigned(best_i, 4));

    process (clk)
    begin
        if rising_edge(clk) then
            v1 <= issue;
            v2 <= v1;
            v3 <= v2;

            case state is
                when IDLE =>
                    if start = '1' then
                        layer  <= 0;
                        neuron <= 0;
                        waddr  <= (others => '0');
                        state  <= FETCH_BIAS;
                    end if;

                when FETCH_BIAS => state <= WAIT_BIAS;
                when WAIT_BIAS  => state <= LOAD_BIAS;

                when LOAD_BIAS =>
                    input <= 0;
                    state <= RUN;

                when RUN =>
                    waddr <= waddr + 1;   -- weights are stored in this order
                    if input = N_IN(layer) - 1 then
                        state <= DRAIN;
                    else
                        input <= input + 1;
                    end if;

                when DRAIN =>
                    if v1 = '0' and v2 = '0' and v3 = '0' then
                        state <= STORE;
                    end if;

                when STORE =>
                    -- Keep the first largest score, as np.argmax does.
                    if layer = 2 and (neuron = 0 or acc > best) then
                        best   <= acc;
                        best_i <= neuron;
                    end if;
                    state <= FETCH_BIAS;
                    if neuron /= N_OUT(layer) - 1 then
                        neuron <= neuron + 1;
                    elsif layer /= 2 then
                        neuron <= 0;
                        layer  <= layer + 1;
                        waddr  <= (others => '0');
                    else
                        state <= FINISH;
                    end if;

                when FINISH => state <= IDLE;
            end case;

            if rst = '1' then
                state <= IDLE;
                v1    <= '0';
                v2    <= '0';
                v3    <= '0';
            end if;
        end if;
    end process;
end architecture;
