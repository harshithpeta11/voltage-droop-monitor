"""Transistor-level characterisation of the droop sensor with ngspice.

    python3 spice/characterize.py chain    inverter delay against supply, five corners
    python3 spice/characterize.py sensor   delay code of the complete sensor against supply

Needs ngspice, and PDK_PR and PDK_HD pointing at clones of
google/skywater-pdk-libs-sky130_fd_pr and google/skywater-pdk-libs-sky130_fd_sc_hd.
"""
import csv, os, re, subprocess, sys, tempfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

HERE = Path(__file__).parent
PR, HD = os.environ["PDK_PR"], os.environ["PDK_HD"]
WIRE = 1.5    # fF on every net: an estimate for short wires
FLOP = 1.75   # fF: input of the sampling flop on every second fine inverter
SUPPLIES = [1.0, 1.1, 1.2, 1.3, 1.4, 1.5, 1.6, 1.65, 1.7, 1.75, 1.8, 1.85, 1.9, 1.95]
CORNERS = [("tt", 25), ("ss", 100), ("ss", -40), ("ff", -40), ("ff", 100)]

# sky130_fd_sc_hd__inv_1, with source and drain areas, which the cell netlist leaves out.
INV = """.subckt inv A Y VDD
X0 0 A Y 0 sky130_fd_pr__nfet_01v8 w=0.65 l=0.15 ad=0.169 pd=1.82 as=0.169 ps=1.82
X1 VDD A Y VDD sky130_fd_pr__pfet_01v8_hvt w=1.0 l=0.15 ad=0.26 pd=2.52 as=0.26 ps=2.52
.ends
"""


def models(corner):
    s = ".param mc_mm_switch=0\n.param mc_pr_switch=0\n.option scale=1e-6 klu\n"
    for d in ("nfet_01v8", "pfet_01v8_hvt"):
        for kind in ("mismatch", corner):
            s += f'.include "{PR}/cells/{d}/sky130_fd_pr__{d}__{kind}.corner.spice"\n'
    return s


def cell(folder, name):
    s = Path(f"{HD}/cells/{folder}/sky130_fd_sc_hd__{name}.spice").read_text()
    return re.sub(r"w=(\S+?)u l=150000u", lambda m: f"w={float(m[1]) / 1e6:g} l=0.15", s)


def ngspice(deck):
    with tempfile.TemporaryDirectory() as tmp:
        f = Path(tmp, "deck.sp")
        f.write_text("* droop sensor\n" + deck + ".end\n")
        r = subprocess.run(["ngspice", "-b", str(f)], capture_output=True, text=True, cwd=tmp)
    return {k: float(v) for k, v in re.findall(r"^(\w+)\s*=\s*([-\d.eE+]+)", r.stdout, re.M)}


def chain(job):
    """Mean delay of one inverter in ps: one edge through 8 of 16 loaded inverters."""
    corner, temp, v = job
    time = 0.8 + 16 * 0.045 * (4 if corner == "ss" else 1.3) * (1.8 / v) ** (5 if v < 1.4 else 2.5)
    d = models(corner) + INV + f".temp {temp}\nVd vdd 0 {v}\nVa a0 0 pwl(0 0 0.1n 0 0.15n {v})\n"
    for i in range(16):
        d += f"X{i} a{i} a{i+1} vdd inv\nC{i} a{i+1} 0 {WIRE + (FLOP if i % 2 else 0)}f\n"
    d += f".tran 5p {time}n\n.meas tran r trig v(a4) val={v/2} rise=1 targ v(a12) val={v/2} rise=1\n"
    r = ngspice(d).get("r")
    return round(r / 8 * 1e12, 1) if r else ""


def sensor(job):
    """Taps reached 10 ns after the launching clock edge, for one edge direction."""
    v, coarse, edge = job
    n = 48 + 16 * coarse
    a, b = (0, v) if edge == "rise" else (v, 0)
    d = models("tt") + INV + cell("mux4", "mux4_1") + cell("dfxtp", "dfxtp_1")
    d += f".temp 25\nVd vdd 0 {v}\n"
    # The clock edge at 1 ns loads the old level and the one at 3 ns launches the new one.
    d += f"Vk ck 0 pwl(0 0 1n 0 1.05n {v} 2n {v} 2.05n 0 3n 0 3.05n {v})\n"
    d += f"Vi d 0 pwl(0 {a} 1.9n {a} 1.95n {b})\nXff ck d 0 0 vdd vdd c0 sky130_fd_sc_hd__dfxtp_1\n"
    for i in range(n):
        d += f"Xc{i} c{i} c{i+1} vdd inv\nCc{i} c{i+1} 0 {WIRE}f\n"
    for i in range(4):
        d += f"Vs{i} s{i} 0 {v if coarse >> i & 1 else 0}\n"
    pins = lambda k, net: " ".join(net if j == k else "0" for j in range(4))
    d += f"Xm0 {pins(coarse & 3, f'c{n}')} s0 s1 0 0 vdd vdd m sky130_fd_sc_hd__mux4_1\nCm m 0 {WIRE}f\n"
    d += f"Xm1 {pins(coarse >> 2, 'm')} s2 s3 0 0 vdd vdd f0 sky130_fd_sc_hd__mux4_1\nCf f0 0 {WIRE}f\n"
    for i in range(64):
        d += f"Xf{i} f{i} f{i+1} vdd inv\nCf{i} f{i+1} 0 {WIRE + (FLOP if i % 2 else 0)}f\n"
    d += ".tran 6p 13.4n\n"
    for i in range(32):
        d += f".meas tran t{i} when v(f{2*i+2})={v/2} {edge}=last\n"
    m = ngspice(d)
    return sum(m.get(f"t{i}", 1) - 3.025e-9 < 10e-9 for i in range(32))


def save(name, header, rows):
    with open(HERE / name, "w", newline="") as f:
        csv.writer(f, lineterminator="\n").writerows([header] + rows)


if __name__ == "__main__":
    pool = ThreadPoolExecutor(os.cpu_count())
    if sys.argv[1] == "chain":
        jobs = [(c, t, v) for v in SUPPLIES for c, t in CORNERS]
        r = iter(pool.map(chain, jobs))
        save("stage_delay.csv", ["vdd_v"] + [f"{c}_{t}C_ps" for c, t in CORNERS],
             [[v] + [next(r) for _ in CORNERS] for v in SUPPLIES])
    else:
        supplies = [1.9, 1.8, 1.75, 1.7, 1.65, 1.6]
        r = iter(pool.map(sensor, [(v, 8, e) for v in supplies for e in ("rise", "fall")]))
        rows = [[v, next(r), next(r)] for v in supplies]
        save("sensor_code.csv", ["vdd_v", "code_rise", "code_fall", "code"],
             [row + [min(row[1:])] for row in rows])
