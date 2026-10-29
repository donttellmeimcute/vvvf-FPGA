-- =============================================================================
-- cycloflex_button
-- Botón activo en bajo: sincronizador de 3 FF, antirrebote y auto-repetición.
--
--   pressed : nivel limpio ('1' mientras el botón está presionado)
--   step    : pulso de 1 ciclo al presionar y, si se mantiene presionado más de
--             REPEAT_DELAY ciclos, un pulso cada REPEAT_PERIOD ciclos.
--             (REPEAT_PERIOD = 0 desactiva la auto-repetición)
-- =============================================================================
library ieee;
use ieee.std_logic_1164.all;

entity cycloflex_button is
    generic (
        DEBOUNCE_TICKS : positive := 500_000;        -- 10 ms @ 50 MHz
        REPEAT_DELAY   : positive := 25_000_000;     -- 500 ms
        REPEAT_PERIOD  : natural  := 5_000_000       -- 100 ms (10 pasos/s)
    );
    port (
        clk     : in  std_logic;
        reset   : in  std_logic;
        btn_n   : in  std_logic;
        pressed : out std_logic;
        step    : out std_logic
    );
end entity cycloflex_button;

architecture rtl of cycloflex_button is

    signal sync     : std_logic_vector(2 downto 0) := (others => '1');
    signal db       : std_logic := '1';                  -- nivel antirrebote (activo bajo)
    signal db_cnt   : integer range 0 to DEBOUNCE_TICKS := 0;
    signal db_prev  : std_logic := '1';
    signal rep_cnt  : integer range 0 to REPEAT_DELAY := 0;
    signal step_r   : std_logic := '0';

begin

    process(clk, reset)
    begin
        if reset = '1' then
            sync    <= (others => '1');
            db      <= '1';
            db_cnt  <= 0;
            db_prev <= '1';
            rep_cnt <= 0;
            step_r  <= '0';
        elsif rising_edge(clk) then
            sync <= sync(1 downto 0) & btn_n;

            -- Antirrebote: aceptar el cambio tras DEBOUNCE_TICKS ciclos estable
            if sync(2) /= db then
                if db_cnt = DEBOUNCE_TICKS - 1 then
                    db     <= sync(2);
                    db_cnt <= 0;
                else
                    db_cnt <= db_cnt + 1;
                end if;
            else
                db_cnt <= 0;
            end if;
            db_prev <= db;

            step_r <= '0';
            if db_prev = '1' and db = '0' then
                -- Flanco de presión
                step_r  <= '1';
                rep_cnt <= 0;
            elsif db = '0' and REPEAT_PERIOD > 0 then
                -- Mantener presionado: auto-repetición
                if rep_cnt = REPEAT_DELAY - 1 then
                    step_r  <= '1';
                    rep_cnt <= REPEAT_DELAY - REPEAT_PERIOD;
                else
                    rep_cnt <= rep_cnt + 1;
                end if;
            else
                rep_cnt <= 0;
            end if;
        end if;
    end process;

    pressed <= not db;
    step    <= step_r;

end architecture rtl;
