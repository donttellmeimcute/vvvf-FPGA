-- =============================================================================
-- vvvf_inverter_pkg
-- Constantes globales, tipos y funciones de apoyo del inversor VVVF.
--
-- Todo lo que depende de la frecuencia de reloj se calcula aquí en tiempo de
-- elaboración (math_real sólo se usa para constantes; Quartus y GHDL lo
-- soportan sin generar hardware).
-- =============================================================================
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.math_real.all;

package vvvf_inverter_pkg is

    -- -------------------------------------------------------------------------
    -- Reloj
    -- -------------------------------------------------------------------------
    constant CLK_FREQ       : integer := 50_000_000;   -- Oscilador nativo CycloFlex

    -- -------------------------------------------------------------------------
    -- Unidades de las referencias
    --   freq_ref    : 0.1 Hz por LSB  (900 = 90.0 Hz)
    --   voltage_ref : 0..4095 = índice de modulación 0..1 (lineal SPWM)
    -- -------------------------------------------------------------------------
    constant FREQ_REF_BITS  : integer := 10;
    constant MAX_FREQ_REF   : integer := 900;          -- 90.0 Hz
    constant MAX_VOLTAGE    : integer := 4095;         -- 12 bits

    -- -------------------------------------------------------------------------
    -- Portadora (valores del perfil "lineal" original NM-02/TS)
    -- -------------------------------------------------------------------------
    constant PWM_FREQ_MIN   : integer := 1500;         -- Hz con freq_ref = 0
    constant PWM_FREQ_MAX   : integer := 3500;         -- Hz con freq_ref = MAX_FREQ_REF
    constant CARRIER_HZ_BITS: integer := 13;           -- hasta 8191 Hz
    constant SYNC_N_BITS    : integer := 7;            -- hasta 127 pulsos/ciclo

    -- -------------------------------------------------------------------------
    -- Protección IGBT
    -- -------------------------------------------------------------------------
    constant DEADTIME_NS    : integer := 4000;         -- 4 µs (estándar IGBT)
    constant DEADTIME_CLKS  : integer := DEADTIME_NS / (1_000_000_000 / CLK_FREQ);
    constant MIN_PULSE_CLKS : integer := DEADTIME_CLKS; -- ancho mínimo de pulso de compuerta

    -- -------------------------------------------------------------------------
    -- Tabla seno: 1024 puntos, con signo, ±2047 (12 bits)
    -- s(i) = round(2047 * sin(2*pi*i/1024))
    -- -------------------------------------------------------------------------
    constant SINE_ADDR_BITS : integer := 10;
    constant SINE_POINTS    : integer := 2 ** SINE_ADDR_BITS;
    constant SINE_AMPL      : integer := 2047;
    type sine_table_type is array (0 to SINE_POINTS - 1) of signed(11 downto 0);
    function make_sine_table return sine_table_type;

    -- -------------------------------------------------------------------------
    -- Escalas DDS (acumuladores de fase de 30 bits, tipo integer: el producto y
    -- la suma caben en 31 bits, lo que además acelera mucho la simulación)
    --   inc_fund    = freq_ref   * FREQ_INC_MULT    >> 18   (freq_ref en 0.1 Hz)
    --   inc_carrier = carrier_hz * CARRIER_INC_MULT >> 12   (carrier_hz en Hz)
    -- Resolución de frecuencia: 50 MHz / 2^30 = 0.047 Hz
    -- -------------------------------------------------------------------------
    constant PHASE_BITS       : integer := 30;
    constant PHASE_MOD        : integer := 2 ** PHASE_BITS;
    subtype  phase_t is integer range 0 to PHASE_MOD - 1;
    constant FREQ_INC_MULT    : integer := integer(round(2.0 ** (PHASE_BITS + 18) / (10.0 * real(CLK_FREQ))));
    constant CARRIER_INC_MULT : integer := integer(round(2.0 ** (PHASE_BITS + 12) / real(CLK_FREQ)));
    -- 120° en el espacio del acumulador: round(2^30 / 3) (error < 1e-9 grados)
    constant PHASE_120        : phase_t := integer(round(real(PHASE_MOD) / 3.0));

    -- Factor SVPWM 2/sqrt(3) en Q12 (4096 = 1.0)
    constant SVPWM_GAIN_Q12   : integer := integer(round(4096.0 * 2.0 / sqrt(3.0)));

    -- -------------------------------------------------------------------------
    -- Utilidades
    -- -------------------------------------------------------------------------
    function clog2(n : positive) return natural;
    function ns_to_clks(ns : natural; clk_hz : positive) return natural;

end package vvvf_inverter_pkg;

package body vvvf_inverter_pkg is

    function make_sine_table return sine_table_type is
        variable t : sine_table_type;
    begin
        for i in 0 to SINE_POINTS - 1 loop
            t(i) := to_signed(integer(round(real(SINE_AMPL) *
                    sin(2.0 * MATH_PI * real(i) / real(SINE_POINTS)))), 12);
        end loop;
        return t;
    end function;

    function clog2(n : positive) return natural is
        variable r : natural := 0;
        variable v : natural := 1;
    begin
        while v < n loop
            v := v * 2;
            r := r + 1;
        end loop;
        return r;
    end function;

    function ns_to_clks(ns : natural; clk_hz : positive) return natural is
    begin
        return integer(round(real(ns) * real(clk_hz) / 1.0e9));
    end function;

end package body vvvf_inverter_pkg;
