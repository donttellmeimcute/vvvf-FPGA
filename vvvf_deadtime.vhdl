-- =============================================================================
-- vvvf_deadtime
-- Generador de compuertas para UNA rama del puente (IGBT alto + IGBT bajo).
--
-- Garantías (verificadas en tb/tb_vvvf_inverter.vhdl):
--   * gate_h y gate_l nunca valen '1' simultáneamente.
--   * Entre el apagado de un IGBT y el encendido del complementario hay al
--     menos DEADTIME_CLKS ciclos con ambos apagados.
--   * Un IGBT, una vez encendido, permanece encendido al menos MIN_ON_CLKS
--     ciclos (evita pulsos de compuerta más cortos que el tiempo de conmutación).
--   * enable = '0' apaga ambos IGBTs de inmediato; al re-habilitar se respeta
--     de nuevo el tiempo muerto antes de encender cualquiera.
-- =============================================================================
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity vvvf_deadtime is
    generic (
        DEADTIME_CLKS : positive := 200;   -- 4 µs @ 50 MHz
        MIN_ON_CLKS   : natural  := 200
    );
    port (
        clk     : in  std_logic;
        reset   : in  std_logic;
        enable  : in  std_logic;
        want_h  : in  std_logic;           -- '1' = se desea la salida de fase en +Vdc
        gate_h  : out std_logic;
        gate_l  : out std_logic
    );
end entity vvvf_deadtime;

architecture rtl of vvvf_deadtime is

    type state_t is (S_DEAD, S_HIGH, S_LOW);
    signal state   : state_t := S_DEAD;
    signal cnt     : integer range 0 to DEADTIME_CLKS + MIN_ON_CLKS := DEADTIME_CLKS;
    signal gh, gl  : std_logic := '0';

begin

    process(clk, reset)
    begin
        if reset = '1' then
            state <= S_DEAD;
            cnt   <= DEADTIME_CLKS;
            gh    <= '0';
            gl    <= '0';
        elsif rising_edge(clk) then
            if enable = '0' then
                state <= S_DEAD;
                cnt   <= DEADTIME_CLKS;
                gh    <= '0';
                gl    <= '0';
            else
                case state is
                    when S_DEAD =>
                        gh <= '0';
                        gl <= '0';
                        if cnt > 1 then
                            cnt <= cnt - 1;
                        else
                            -- Fin del tiempo muerto: encender el lado deseado ahora
                            cnt <= MIN_ON_CLKS;
                            if want_h = '1' then
                                state <= S_HIGH;
                                gh    <= '1';
                            else
                                state <= S_LOW;
                                gl    <= '1';
                            end if;
                        end if;

                    when S_HIGH =>
                        if cnt > 0 then
                            cnt <= cnt - 1;
                        end if;
                        if want_h = '0' and cnt = 0 then
                            gh    <= '0';
                            state <= S_DEAD;
                            cnt   <= DEADTIME_CLKS;
                        end if;

                    when S_LOW =>
                        if cnt > 0 then
                            cnt <= cnt - 1;
                        end if;
                        if want_h = '1' and cnt = 0 then
                            gl    <= '0';
                            state <= S_DEAD;
                            cnt   <= DEADTIME_CLKS;
                        end if;
                end case;
            end if;
        end if;
    end process;

    gate_h <= gh;
    gate_l <= gl;

end architecture rtl;
