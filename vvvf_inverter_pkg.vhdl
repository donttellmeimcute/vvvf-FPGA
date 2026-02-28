library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

package vvvf_inverter_pkg is

    -- Tabla seno de 256 valores (0-4095)
    -- Generada con: round(2048 + 2047*sin(2*pi*i/256)) para i=0..255
    type sine_table_type is array (0 to 255) of integer range 0 to 4095;
    constant sine_lut : sine_table_type := (
        2048, 2098, 2148, 2199, 2249, 2299, 2348, 2398,
        2447, 2497, 2545, 2594, 2642, 2690, 2738, 2785,
        2831, 2878, 2923, 2968, 3013, 3057, 3100, 3143,
        3185, 3227, 3267, 3307, 3347, 3385, 3423, 3459,
        3495, 3531, 3565, 3598, 3630, 3662, 3692, 3722,
        3750, 3777, 3804, 3829, 3853, 3876, 3898, 3919,
        3939, 3958, 3975, 3992, 4007, 4021, 4034, 4045,
        4056, 4065, 4073, 4080, 4085, 4089, 4093, 4094,
        4095, 4094, 4093, 4089, 4085, 4080, 4073, 4065,
        4056, 4045, 4034, 4021, 4007, 3992, 3975, 3958,
        3939, 3919, 3898, 3876, 3853, 3829, 3804, 3777,
        3750, 3722, 3692, 3662, 3630, 3598, 3565, 3531,
        3495, 3459, 3423, 3385, 3347, 3307, 3267, 3227,
        3185, 3143, 3100, 3057, 3013, 2968, 2923, 2878,
        2831, 2785, 2738, 2690, 2642, 2594, 2545, 2497,
        2447, 2398, 2348, 2299, 2249, 2199, 2148, 2098,
        2048, 1998, 1948, 1897, 1847, 1797, 1748, 1698,
        1649, 1599, 1551, 1502, 1454, 1406, 1358, 1311,
        1265, 1218, 1173, 1128, 1083, 1039,  996,  953,
         911,  869,  829,  789,  749,  711,  673,  637,
         601,  565,  531,  498,  466,  434,  404,  374,
         346,  319,  292,  267,  243,  220,  198,  177,
         157,  138,  121,  104,   89,   75,   62,   51,
          40,   31,   23,   16,   11,    7,    3,    2,
           1,    2,    3,    7,   11,   16,   23,   31,
          40,   51,   62,   75,   89,  104,  121,  138,
         157,  177,  198,  220,  243,  267,  292,  319,
         346,  374,  404,  434,  466,  498,  531,  565,
         601,  637,  673,  711,  749,  789,  829,  869,
         911,  953,  996, 1039, 1083, 1128, 1173, 1218,
        1265, 1311, 1358, 1406, 1454, 1502, 1551, 1599,
        1649, 1698, 1748, 1797, 1847, 1897, 1948, 1998
    );

    -- Constantes de configuración
    constant CLK_FREQ       : integer := 50_000_000;   -- 50 MHz (oscilador CycloFlex nativo)

    -- Frecuencias de portadora para el sonido VVVF (valores reales de trenes NM-02/TS)
    -- Rango típico de inversores IGBT modernos: 1.5 kHz a 3.5 kHz
    constant PWM_FREQ_MIN   : integer := 1500;         -- 1.5 kHz inicio (suave)
    constant PWM_FREQ_MAX   : integer := 3500;         -- 3.5 kHz máximo (IGBT)

    -- Parámetros de modulación
    constant SINE_POINTS    : integer := 256;          -- Puntos en tabla seno (360°/256 = 1.40625°/punto)
    constant MAX_VOLTAGE    : integer := 4095;         -- Rango de voltage_ref (12 bits)
    constant MAX_FREQ_REF   : integer := 900;          -- Rango máximo de freq_ref para 90 Hz

    -- Protección de IGBT (dead-time anti-cortocircuito)
    constant DEADTIME_NS    : integer := 4000;         -- 4 microsegundos (estándar IGBT)
    constant DEADTIME_CLKS  : integer := DEADTIME_NS / 20;  -- con CLK de 50MHz (periodo 20ns)

end package vvvf_inverter_pkg;

package body vvvf_inverter_pkg is
end package body vvvf_inverter_pkg;
