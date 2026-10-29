#!/usr/bin/env python3
"""
vvvf_control.py - Control y telemetría del inversor VVVF de la CycloFlex por USB.

El FT220X de la placa aparece en el PC como un puerto serie virtual (driver VCP
de FTDI): COMx en Windows, /dev/ttyUSBx en Linux, /dev/tty.usbserial-* en macOS.

Ejemplos:
    python tools/vvvf_control.py --list
    python tools/vvvf_control.py -p COM5 freq 45.5
    python tools/vvvf_control.py -p /dev/ttyUSB0 profile 1
    python tools/vvvf_control.py -p /dev/ttyUSB0 ramp 0 80 --rate 3
    python tools/vvvf_control.py -p /dev/ttyUSB0 monitor
    python tools/vvvf_control.py -p /dev/ttyUSB0 stop

Protocolo (ver vvvf_cycloflex_top.vhdl):
    PC -> FPGA   AA nn      frecuencia = nn * 0.3 Hz   (formato original)
                 AB hh ll   frecuencia = (hh:ll) * 0.1 Hz, 0..900
                 AC pp      perfil de modulación 0..3
                 AD         parar (rampa a 0 Hz)
    FPGA -> PC   FF ff pp   a 1 kHz; ff = f[0.1 Hz] * 73 / 256, pp = fase U (0..254)

El control por USB caduca a los 500 ms sin comandos; los comandos 'hold' y
'ramp' reenvían la consigna periódicamente para mantenerlo.

Requiere: pip install pyserial
"""
import argparse
import sys
import time

try:
    import serial
    import serial.tools.list_ports
except ImportError:  # pragma: no cover
    sys.exit("Falta pyserial: pip install pyserial")

PROFILES = {
    0: "Lineal NM-02/TS (asíncrono 1.5 -> 3.5 kHz)",
    1: "GTO clásico (400 Hz async, 27P, 15P, 9P, 5P, 3P)",
    2: "IGBT con sincronización (1 kHz async, 9P, 5P, 3P)",
    3: "IGBT silencioso (async fijo 2 kHz)",
}
MAX_FREQ_HZ = 90.0
KEEPALIVE_S = 0.2   # bastante menos que el timeout de 500 ms


def cmd_freq(hz: float) -> bytes:
    raw = max(0, min(int(round(hz * 10)), int(MAX_FREQ_HZ * 10)))
    return bytes([0xAB, raw >> 8, raw & 0xFF])


def cmd_profile(p: int) -> bytes:
    if p not in PROFILES:
        raise ValueError("perfil debe ser 0..3")
    return bytes([0xAC, p])


CMD_STOP = bytes([0xAD])


class Telemetry:
    """Decodifica tramas FF ff pp del flujo serie."""

    def __init__(self):
        self.buf = bytearray()
        self.freq_hz = None
        self.phase = None
        self.frames = 0

    def feed(self, data: bytes):
        self.buf.extend(data)
        while True:
            try:
                i = self.buf.index(0xFF)
            except ValueError:
                self.buf.clear()
                return
            if len(self.buf) - i < 3:
                del self.buf[:i]
                return
            f, p = self.buf[i + 1], self.buf[i + 2]
            if f == 0xFF or p == 0xFF:      # trama corrupta: resincronizar
                del self.buf[:i + 1]
                continue
            # ff = f_ref * 73 / 256  ->  f_ref ~= ff * 256 / 73 (resolución ~0.35 Hz)
            self.freq_hz = f * 256 / 73 / 10
            self.phase = p
            self.frames += 1
            del self.buf[:i + 3]


def open_port(name: str):
    return serial.Serial(name, baudrate=3_000_000, timeout=0.05)


def drain(port, telem: Telemetry):
    n = port.in_waiting
    if n:
        telem.feed(port.read(n))


def hold(port, telem, hz, seconds, quiet=False):
    t_end = time.monotonic() + seconds if seconds else None
    next_tx = 0.0
    while t_end is None or time.monotonic() < t_end:
        now = time.monotonic()
        if now >= next_tx:
            port.write(cmd_freq(hz))
            next_tx = now + KEEPALIVE_S
        drain(port, telem)
        if not quiet and telem.freq_hz is not None:
            print(f"\r consigna {hz:5.1f} Hz | inversor {telem.freq_hz:5.1f} Hz | "
                  f"fase {telem.phase * 360 / 256:5.1f}° ", end="", flush=True)
        time.sleep(0.02)


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("-p", "--port", help="puerto serie del FT220X")
    ap.add_argument("--list", action="store_true", help="listar puertos serie")
    sub = ap.add_subparsers(dest="cmd")

    s = sub.add_parser("freq", help="fijar frecuencia (Hz) una vez")
    s.add_argument("hz", type=float)
    s = sub.add_parser("hold", help="fijar y mantener frecuencia (Ctrl+C para salir)")
    s.add_argument("hz", type=float)
    s.add_argument("--seconds", type=float, default=0)
    s = sub.add_parser("ramp", help="rampa de A a B Hz")
    s.add_argument("start", type=float)
    s.add_argument("end", type=float)
    s.add_argument("--rate", type=float, default=2.0, help="Hz/s (por defecto 2)")
    s.add_argument("--dwell", type=float, default=2.0, help="segundos al final")
    s = sub.add_parser("profile", help="seleccionar perfil de modulación")
    s.add_argument("n", type=int, choices=sorted(PROFILES))
    sub.add_parser("stop", help="parar (rampa a 0 Hz)")
    sub.add_parser("monitor", help="mostrar telemetría")
    args = ap.parse_args()

    if args.list or not args.cmd:
        for p in serial.tools.list_ports.comports():
            tag = "  <- FTDI" if (p.vid == 0x0403) else ""
            print(f"{p.device:20s} {p.description}{tag}")
        if not args.cmd:
            print("\nPerfiles:")
            for k, v in PROFILES.items():
                print(f"  {k}: {v}")
        return
    if not args.port:
        ap.error("falta --port (use --list para ver los puertos)")

    telem = Telemetry()
    with open_port(args.port) as port:
        try:
            if args.cmd == "freq":
                port.write(cmd_freq(args.hz))
            elif args.cmd == "profile":
                port.write(cmd_profile(args.n))
                print(f"Perfil {args.n}: {PROFILES[args.n]}")
            elif args.cmd == "stop":
                port.write(CMD_STOP)
            elif args.cmd == "hold":
                hold(port, telem, args.hz, args.seconds)
            elif args.cmd == "ramp":
                step = 0.1 if args.end >= args.start else -0.1
                f = args.start
                dt = 0.1 / max(args.rate, 0.01)
                while (step > 0 and f <= args.end) or (step < 0 and f >= args.end):
                    hold(port, telem, f, dt)
                    f = round(f + step, 1)
                hold(port, telem, args.end, args.dwell)
            elif args.cmd == "monitor":
                while True:
                    drain(port, telem)
                    if telem.freq_hz is not None:
                        print(f"\r {telem.freq_hz:5.1f} Hz | fase {telem.phase * 360 / 256:5.1f}° | "
                              f"tramas {telem.frames}", end="", flush=True)
                    time.sleep(0.05)
        except KeyboardInterrupt:
            pass
        finally:
            print()


if __name__ == "__main__":
    main()
