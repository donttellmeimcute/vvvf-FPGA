-- =============================================================================
-- vvvf_pattern
-- Planificador de modulación ("sonido" del inversor).
--
-- A partir de la frecuencia fundamental decide qué portadora usar:
--   * sync_n = 0  -> PWM ASÍNCRONO con portadora de carrier_hz Hz
--   * sync_n = N  -> PWM SÍNCRONO de N pulsos por ciclo (portadora = N * f1,
--                    enganchada en fase con la fundamental)
--
-- Perfiles (entrada profile):
--   0 "Lineal NM-02/TS" : asíncrono, portadora 1.5 kHz -> 3.5 kHz (diseño original)
--   1 "GTO clásico"     : asíncrono 400 Hz y luego 27P, 15P, 9P, 5P, 3P síncronos
--   2 "IGBT con sinc."  : asíncrono 1 kHz y luego 9P, 5P, 3P síncronos
--   3 "IGBT silencioso" : asíncrono fijo 2 kHz
--
-- Los cambios de modo tienen histéresis (HYST, en 0.1 Hz) al desacelerar para
-- que el patrón no oscile si la frecuencia se queda justo en una frontera.
-- Las salidas son registradas.
-- =============================================================================
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.vvvf_inverter_pkg.all;

entity vvvf_pattern is
    generic (
        HYST : natural := 10                                   -- 1.0 Hz
    );
    port (
        clk        : in  std_logic;
        reset      : in  std_logic;
        profile    : in  std_logic_vector(1 downto 0);
        freq_ref   : in  std_logic_vector(FREQ_REF_BITS - 1 downto 0);  -- 0.1 Hz/LSB
        sync_n     : out std_logic_vector(SYNC_N_BITS - 1 downto 0);
        carrier_hz : out std_logic_vector(CARRIER_HZ_BITS - 1 downto 0);
        mode_index : out std_logic_vector(2 downto 0)          -- tramo activo (telemetría/display)
    );
end entity vvvf_pattern;

architecture rtl of vvvf_pattern is

    constant N_SEGMENTS : integer := 6;

    -- Un tramo: hasta qué frecuencia (exclusiva, 0.1 Hz) aplica, qué N y qué portadora asíncrona.
    -- carrier_hz < 0 indica "rampa lineal del perfil 0".
    type segment_t is record
        f_upper : integer;     -- límite superior del tramo (0.1 Hz); el último tramo usa un valor enorme
        n       : integer;     -- 0 = asíncrono
        hz      : integer;     -- portadora asíncrona (Hz); -1 = rampa lineal
    end record;
    type segment_array_t is array (0 to N_SEGMENTS - 1) of segment_t;
    type profile_array_t is array (0 to 3) of segment_array_t;

    constant INF : integer := 1_000_000;

    constant PROFILES : profile_array_t := (
        -- 0: lineal (un solo tramo)
        0 => ((INF,  0, -1), (INF, 0, -1), (INF, 0, -1),
              (INF,  0, -1), (INF, 0, -1), (INF, 0, -1)),
        -- 1: GTO clásico
        1 => ((100,  0, 400), (200, 27, 0), (300, 15, 0),
              (400,  9,   0), (550,  5, 0), (INF,  3, 0)),
        -- 2: IGBT con sincronización final
        2 => ((380,  0, 1000), (500, 9, 0), (620, 5, 0),
              (INF,  3,    0), (INF, 3, 0), (INF, 3, 0)),
        -- 3: IGBT silencioso
        3 => ((INF,  0, 2000), (INF, 0, 2000), (INF, 0, 2000),
              (INF,  0, 2000), (INF, 0, 2000), (INF, 0, 2000))
    );

    signal seg_idx   : integer range 0 to N_SEGMENTS - 1 := 0;
    signal sync_r    : unsigned(SYNC_N_BITS - 1 downto 0) := (others => '0');
    signal hz_r      : unsigned(CARRIER_HZ_BITS - 1 downto 0) := to_unsigned(PWM_FREQ_MIN, CARRIER_HZ_BITS);

    -- Pendiente de la rampa lineal en Q10: (MAX-MIN)/MAX_FREQ_REF Hz por 0.1 Hz
    constant LIN_SLOPE_Q10 : integer := ((PWM_FREQ_MAX - PWM_FREQ_MIN) * 1024 + MAX_FREQ_REF / 2) / MAX_FREQ_REF;

begin

    process(clk, reset)
        variable p   : integer range 0 to 3;
        variable f   : integer range 0 to 2 ** FREQ_REF_BITS - 1;
        variable idx : integer range 0 to N_SEGMENTS - 1;
        variable seg : segment_t;
        variable lin : integer;
    begin
        if reset = '1' then
            seg_idx <= 0;
            sync_r  <= (others => '0');
            hz_r    <= to_unsigned(PWM_FREQ_MIN, CARRIER_HZ_BITS);
        elsif rising_edge(clk) then
            p   := to_integer(unsigned(profile));
            f   := to_integer(unsigned(freq_ref));
            idx := seg_idx;

            -- Subir de tramo: sin histéresis
            if idx < N_SEGMENTS - 1 and f >= PROFILES(p)(idx).f_upper then
                idx := idx + 1;
            -- Bajar de tramo: con histéresis
            elsif idx > 0 and f + HYST < PROFILES(p)(idx - 1).f_upper then
                idx := idx - 1;
            end if;
            seg_idx <= idx;

            seg := PROFILES(p)(idx);
            sync_r <= to_unsigned(seg.n, SYNC_N_BITS);
            if seg.hz < 0 then
                lin := PWM_FREQ_MIN + (f * LIN_SLOPE_Q10) / 1024;
                if lin > PWM_FREQ_MAX then
                    lin := PWM_FREQ_MAX;
                end if;
                hz_r <= to_unsigned(lin, CARRIER_HZ_BITS);
            else
                hz_r <= to_unsigned(seg.hz, CARRIER_HZ_BITS);
            end if;
        end if;
    end process;

    sync_n     <= std_logic_vector(sync_r);
    carrier_hz <= std_logic_vector(hz_r);
    mode_index <= std_logic_vector(to_unsigned(seg_idx, 3));

end architecture rtl;
