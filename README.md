# 8×8 Wallace Tree Multiplier — RTL to GDSII (SkyWater 130nm)

Synthesizable **8×8 unsigned combinational Wallace Tree Multiplier** (`wallace_tree_multiplier`) with a **16-bit Carry-Lookahead Adder** (`cla_16bit`), verified exhaustively across all **65,536** input pairs in Verilator and implemented from RTL to tapeout-ready **GDSII** on **SkyWater `sky130A` (`sky130_fd_sc_hd`)** using OpenLane v1.1.1.

- **Full Report (PDF):** [`docs/wallace_tree_multiplier_rtl_to_gds_report.pdf`](docs/wallace_tree_multiplier_rtl_to_gds_report.pdf)

---

## Architecture Overview

```text
                a[7:0]           b[7:0]
                  │                │
                  └───────┬────────┘
                          ▼
            ┌───────────────────────────┐
            │   64 Partial Products     │  a[i] & b[j]
            └─────────────┬─────────────┘
                          ▼
            ┌───────────────────────────┐
            │  6-Stage CSA Wallace Tree │  38 Full Adders + 15 Half Adders
            └─────────────┬─────────────┘
                     sum_6│      │carry_6
                          ▼      ▼
            ┌───────────────────────────┐
            │   16-bit CLA Final Adder  │  cla_16bit
            └─────────────┬─────────────┘
                          ▼
                    mul_out[15:0]
```

---

## Implementation Summary

| Stage | Metric / Check | Result |
| --- | --- | --- |
| **RTL Verification** | Verilator 5.048 (`tb_wallace.v`) | 65,536 / 65,536 test vectors passed (`0` errors) |
| **Technology / Flow** | PDK & Stdcell Library | `sky130A` / `sky130_fd_sc_hd` (OpenLane v1.1.1) |
| **Synthesis** | Yosys Mapped Cells & Area | 337 cells, 3,102.98 µm², 15 logic levels |
| **Floorplan** | Die & Core Area | Die 89.815 × 100.535 µm (9,029.55 µm²), Core 5,990.75 µm² |
| **Placement** | Post-PNR Utilization | 46.12% (453 logic cells, 956 total physical cells) |
| **Routing** | TritonRoute (`met1`–`met5`) | 6,137 µm wirelength, 2,473 vias, 0 DRC errors |
| **Timing (Typical)** | OpenSTA + RCX SPEF | `a[7] -> mul_out[14]`: 3.75 ns internal delay (Setup `+2.00 ns`, Hold `+4.46 ns`) |
| **Power (Typical)** | OpenSTA Power Analysis | 286 µW total (120 µW internal, 166 µW switching, 2.13 nW leakage) |
| **IR Drop (Typical)** | OpenROAD PSM | `VPWR` worst 31.0 µV, `VGND` worst 26.5 µV (0.00%) |
| **Signoff** | Magic DRC / KLayout DRC / XOR / LVS / ARC | All 0 errors (396 nets LVS clean) |

---

## Layout & Physical Design Stages

| Floorplan & PDN Mesh | IO Optimization & Detailed Placement |
| :---: | :---: |
| ![Floorplan and PDN](docs/images/01_floorplan_pdn.png) | ![Placement](docs/images/02_placement.png) |

| Detailed Signal Routing + PDN | Metal Routing Stack Only (`met1`–`met5`) |
| :---: | :---: |
| ![Detailed Routing](docs/images/03_routing_def.png) | ![Metal Routing Only](docs/images/05_metal_routing_only.png) |

### Final Tapeout GDSII (`results/final/gds/wallace_tree_multiplier.gds`)

<p align="center">
  <img src="docs/images/04_final_gds.png" width="580" alt="Final GDSII Layout">
</p>

---

## Repository Structure

```text
.
├── config.json                                        # OpenLane configuration
├── src/wallace_tree_multiplier.v                      # Verilog RTL
├── tb/tb_wallace.v                                    # Exhaustive 65,536-case testbench
├── docs/
│   ├── wallace_tree_multiplier_rtl_to_gds_report.pdf  # Full PDF report
│   └── images/                                        # Layout stage PNGs
├── reports/                                           # Synthesis, STA, power, DRC/LVS reports
└── results/final/                                     # GDSII, DEF, LEF, LIB, SPEF, SDF, SPI, GL Verilog
```

---

## Running Locally

### 1. Exhaustive RTL Simulation (Verilator 5.048)
```bash
verilator --binary -Wno-TIMESCALEMOD --top-module tb_wallace -j 0 \
  src/wallace_tree_multiplier.v tb/tb_wallace.v --Mdir obj_dir
./obj_dir/Vtb_wallace
```

### 2. RTL-to-GDSII Flow (OpenLane v1.1.1 + `sky130A`)
```bash
docker run --rm \
  -v "$(pwd):/design" \
  -v "/path/to/sky130A_pdk_root:/pdks:ro" \
  -e PDK_ROOT=/pdks -e PDK=sky130A -w /design \
  efabless/openlane@sha256:26719ced90c315b8b4ad7b9dc3e9a176991cea4c3f3282660d8d60d0f0cae229 \
  flow.tcl -design /design -tag rtl2gds -ignore_mismatches
```

### 3. View Final GDSII in KLayout
```bash
klayout -l /path/to/sky130A/libs.tech/klayout/tech/sky130A.lyp \
  results/final/gds/wallace_tree_multiplier.gds
```
