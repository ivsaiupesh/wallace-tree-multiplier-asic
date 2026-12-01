# 8×8 Wallace Tree Multiplier — RTL to GDSII (SkyWater 130nm)

## 1. Project Overview

This repository implements an **8×8 unsigned combinational Wallace Tree Multiplier** (`wallace_tree_multiplier`) in Verilog HDL and takes it through a complete open-source **RTL-to-GDSII** ASIC physical design flow targeting the **SkyWater 130nm (`sky130A` / `sky130_fd_sc_hd`)** process.

The design pairs a **6-stage Carry-Save Adder (CSA) Wallace reduction tree** with a **16-bit 4-bit-grouped Carry-Lookahead Adder (`cla_16bit`)**, verified exhaustively across all **65,536** input combinations and signed off cleanly with **0 DRC**, **0 LVS**, **0 XOR**, and **0 Antenna** violations.

- **Full Report (PDF):** [`docs/wallace_tree_multiplier_rtl_to_gds_report.pdf`](docs/wallace_tree_multiplier_rtl_to_gds_report.pdf)

---

## 2. Key Results / PPA Summary

| Metric / Check | Observed Value | Notes |
| --- | --- | --- |
| **Functional Verification** | **65,536 / 65,536 passed** | Exhaustive 8×8 testbench (`tb_wallace.v`) in Verilator 5.048 (`0.039 s`) |
| **Synthesized Std Cells** | **337 cells** (`3,102.98 µm²`) | `sky130_fd_sc_hd`, Yosys `AREA 0` strategy, max logic depth `15` |
| **Post-PNR Logic Cells** | **453 cells** (`2,762.65 µm²`) | `956` total physical cells (incl. `337` decap, `75` welltap, `166` fill) |
| **Die / Core Area** | **9,029.55 µm²** / **5,990.75 µm²** | Die `89.815 × 100.535 µm`, Core `78.66 × 76.16 µm`, `46.12%` utilization |
| **Routed Wirelength / Vias** | **6,137 µm** / **2,473 vias** | Converged in 4 TritonRoute iterations (`met2`: `23.66%`, `met3`: `21.96%`) |
| **Critical Path Delay (Post-RCX)** | **3.75 ns** (Typ) / **2.37 ns** (Fast) | `a[7] -> mul_out[14]` (`+2.00 ns` setup slack at Typ under `10 ns` virtual clock) |
| **Total Power (Typical Corner)** | **286 µW** | `120 µW` internal (`42.1%`), `166 µW` switching (`57.9%`), `2.13 nW` leakage |
| **IR Drop (Typical Corner)** | **31.0 µV** (`VPWR`), **26.5 µV** (`VGND`) | `0.00%` drop; all PDN shapes connected |
| **Physical Signoff** | **0 violations** | Magic DRC `0`, KLayout DRC `0`, GDS XOR `0`, Netgen LVS `0` (`396` nets), ARC `0` |

---

## 3. Architecture and Block Diagram

```text
                a[7:0]           b[7:0]
                  │                │
                  └───────┬────────┘
                          ▼
        ┌───────────────────────────────────┐
        │     Partial Product Generation    │  64 AND gates: pp[j][i] = a[i] & b[j]
        └─────────────────┬─────────────────┘
                          ▼
        ┌───────────────────────────────────┐
        │       Wallace Tree Reduction      │  6 CSA stages (38 Full Adders, 15 Half Adders)
        │     (Carry-Save Adder Network)    │  Reduces 8 partial-product rows to 2 vectors
        └─────────────────┬─────────────────┘
                 sum_6    │        carry_6
              (15 bits)   ▼        ▼ (11 bits)
        ┌───────────────────────────────────┐
        │  Final Operand Alignment & 16-bit │  final_sum   = {1'b0, sum_6}
        │     Carry-Lookahead Adder (CLA)   │  final_carry = {carry_6, 5'b00000}
        └─────────────────┬─────────────────┘
                          ▼
                    mul_out[15:0]
```

### How the Architecture Works
1. **Partial Product Generation:** Each bit of `a[7:0]` is ANDed with each bit of `b[7:0]` (`p_p1` through `p_p8`), forming 8 shifted 8-bit rows (64 partial-product bits spanning bit weights $2^0$ to $2^{14}$).
2. **Wallace Tree Reduction:** Instead of propagating carries across every row sequentially (as in an array multiplier), 3:2 compressors (`full_adder`) and 2:2 compressors (`half_adder`) add three bits of equal weight in parallel and pass the sum to the same bit column and the carry to the next higher column without horizontal carry propagation.
3. **Why a Final Carry-Propagate Adder Is Required:** Carry-save addition reduces 8 partial-product rows down to **two** final 16-bit vectors (`final_sum` and `final_carry`), whose bit-wise sum equals the final product. A fast carry-propagate adder is needed to resolve the remaining carries across bits `[15:0]`.
4. **Why a 16-bit CLA Was Selected:** A ripple-carry final adder would serialize carries across up to 16 bits and undo the latency benefit of the Wallace tree. `cla_16bit` computes propagate (`p = a ^ b`) and generate (`g = a & b`) signals in 4-bit lookahead blocks (`c[4]`, `c[8]`, `c[12]`, `c[16]`), keeping final addition delay low while remaining compact in area.

---

## 4. Design Methodology

The implementation follows a standard cell-based ASIC methodology from RTL to GDSII:

1. **Partial Product Generation (`src/wallace_tree_multiplier.v`):** Explicit bit-level `AND` matrix (`p_p1[7:0]` .. `p_p8[7:0]`).
2. **Wallace Tree Reduction (`csa-1` through `csa_6`):** Six carry-save reduction blocks compress the 8-row partial product pyramid into two vectors using **38 `full_adder`s** and **15 `half_adder`s**.
   - **Column Reduction Example (Bit Column 7, weight $2^7$, from `wallace_tree_multiplier.v`):**
     - **Initial partial products in column 7:** 8 operands (`p_p1[7]` through `p_p8[7]`).
     - **Parallel Level 1 (`csa-1`, `csa_2`):** `fa5` reduces `{p_p1[7], p_p2[6], p_p3[5]}` $\rightarrow$ `sum_1[7]` + carry; `fa11` reduces `{p_p4[7], p_p5[6], p_p6[5]}` $\rightarrow$ `sum_2[7]` + carry; `p_p7[1]` and `p_p8[0]` wait for the next level.
     - **Parallel Level 2 (`csa_3`, `csa_4`):** `fa16` reduces `{sum_1[7], carry_1[5], sum_2[4]}` $\rightarrow$ `sum_3[7]` + carry; `fa19` reduces `{p_p7[1], p_p8[0], carry_2[2]}` $\rightarrow$ `sum_4[2]` + carry.
     - **Level 3 (`csa_5`):** `fa27` reduces `{sum_3[7], carry_3[4], sum_4[2]}` $\rightarrow$ `sum_5[7]` + carry.
     - **Level 4 (`csa_6`):** `fa31` reduces `{sum_5[7], carry_5[3], carry_4[0]}` $\rightarrow$ final two bits `sum_6[7]` and `carry_6[3]` (weight $2^8$).
   - Across the full tree, maximum column height shrinks from **8 $\rightarrow$ 6 $\rightarrow$ 4 $\rightarrow$ 3 $\rightarrow$ 2** operands in logarithmic-depth CSA compression stages.
3. **Final 16-bit CLA (`cla_16bit`):** Adds `final_sum = {1'b0, sum_6}` and `final_carry = {carry_6, 5'b00000}` using 4-bit carry-lookahead groups.
4. **RTL Verification:** Exhaustive simulation across all $2^8 \times 2^8 = 65,536$ input combinations in Verilator.
5. **Logic Synthesis:** Yosys + ABC technology mapping onto `sky130_fd_sc_hd` (`AREA 0` strategy).
6. **Floorplanning & PDN:** Core utilization `50%`, 28 `unithd` standard-cell rows, tap/decap insertion, and scaled `met4`/`met5` power grid (`VPWR`/`VGND`).
7. **Placement & Resizer Optimization:** RePlAce global placement, IO pin distribution across all 4 die edges, timing/design resizer passes, and OpenDP legalization. (Because the design is purely combinational with `CLOCK_PORT: ""`, CTS builds no clock tree; resizer buffers/sizes combinational paths.)
8. **Detailed Routing:** FastRoute global routing followed by 4 iterations of TritonRoute detailed routing.
9. **Timing, Power & Physical Signoff:** OpenRCX parasitic extraction (`min`, `max`, `nom` SPEF), OpenSTA multi-corner timing/power, OpenROAD PSM IR drop, Magic + KLayout GDSII stream-out and XOR check, Netgen LVS, Magic/KLayout DRC, and OpenROAD Antenna Rule Check (ARC).

---

## 5. Functional Verification

Verification is performed exhaustively in [`tb/tb_wallace.v`](tb/tb_wallace.v) by driving every `(a, b)` pair from `(0, 0)` to `(255, 255)` and comparing `mul_out` against the reference `a * b` product:

- **Total vectors tested:** `65,536` (`100%` input-space coverage)
- **Mismatches:** `0` (`PASS: All 65536 (8x8) multiplication test cases matched!`)
- **Simulation runtime:** `0.039 s` wall time in Verilator `5.048`

---

## 6. RTL-to-GDSII Flow

OpenLane v1.1.1 executed **44 automated steps** in `0h 1m 18s`:

| Steps | Phase | Tools | Observed Outcome |
| --- | --- | --- | --- |
| `1–2` | Synthesis & Pre-PNR STA | Yosys, ABC, OpenSTA | 337 mapped cells (`3,102.98 µm²`), 0 lint/synth errors |
| `3–6` | Floorplan, IO, Tap/Decap, PDN | OpenROAD (`ifp`, `ppl`, `pdngen`) | `89.815 × 100.535 µm` die, 28 rows, `met4`/`met5` PDN |
| `7–14` | Placement & Resizer Opt | RePlAce, OpenDP, Resizer | 453 logic cells, `46.12%` util, HPWL `4,062.62 µm` |
| `15–26` | CTS (no-op), Global & Det Route | FastRoute, TritonRoute | 4 DRT iterations, `6,137 µm` wire, `2,473` vias, 0 DRC |
| `27–34` | RCX, Multi-Corner STA, IR Drop | OpenRCX, OpenSTA, PSM | `min`/`max`/`nom` SPEF, IR drop $\le 31.0\text{ µV}$ (`0.00%`) |
| `35–44` | GDSII, XOR, LVS, DRC, Antenna | Magic, KLayout, Netgen, ARC | 0 XOR, 0 LVS, 0 Magic/KLayout DRC, 0 Antenna |

---

## 7. PPA Analysis

| Metric | Observed Result | Engineering Explanation |
| --- | --- | --- |
| **Area** | `337` synth cells (`3,102.98 µm²`); `453` post-PNR cells (`2,762.65 µm²`) | Post-synthesis area is dominated by `102` AOI/OAI complex gates, `58` NANDs, `48` ANDs, `46` OR/NORs, and `39` XOR2/XNOR2 cells implementing the FA/HA compressor tree and CLA PG logic. Post-PNR resizer downsizing/remapping lowered active cell area to `2,762.65 µm²` even after adding IO/resizer buffers. |
| **Delay** | `3.75 ns` internal (Typ), `2.37 ns` (Fast), `7.23 ns` (Slow) | Delay is almost entirely cell delay (~`99%+`) across 17 gate stages (14 combinational cells + 3 IO/fanout buffers). Because die dimensions are under `101 µm`, wire RC parasitics contribute minimal delay (`~0.02 ns`). |
| **Power** | `286 µW` total at Typical (`100 MHz` virtual clock) | Dynamic power dominates: `166 µW` switching (`57.9%`) + `120 µW` internal (`42.1%`) due to high glitch/toggle activity inside the XOR-heavy CSA tree. Static leakage is negligible at `2.13 nW` (`0.0%`) at Typical (`1.76 µW` at Slowest). |
| **Utilization** | `50%` target $\rightarrow$ `46.12%` final (`4,062.62 µm` HPWL) | `FP_CORE_UTIL=50` and `PL_TARGET_DENSITY=0.60` leave routing channels for the dense non-planar interconnections of the Wallace tree. As a result, TritonRoute resolved all `126` initial DRC shorts to `0` in just 4 iterations. |
| **Wirelength** | `6,137 µm` routed (`2,473` vias) vs. `4,062.62 µm` HPWL | A `1.51×` routed-to-HPWL ratio reflects the irregular 2D crossover wiring characteristic of Wallace trees (`met2` `23.66%` horizontal, `met3` `21.96%` vertical), without causing congestion or antenna violations. |

---

## 8. Critical Path Analysis

Extracted directly from `runs/rtl2gds/reports/signoff/33-sta-rcx_nom/multi_corner_sta.max.rpt` (**Typical Corner**, nominal SPEF):

- **Startpoint:** `a[7]` (input port clocked by `__VIRTUAL_CLK__`)
- **Endpoint:** `mul_out[14]` (output port clocked by `__VIRTUAL_CLK__`)
- **Logic Depth:** `17` cell stages (`14` combinational gates + `3` input/output buffers)
- **Internal Combinational Delay:** **`3.75 ns`** (`5.75 ns` arrival $-$ `2.00 ns` input external delay)
- **Required Time:** **`7.75 ns`** (`10.00 ns` period $-$ `0.25 ns` uncertainty $-$ `2.00 ns` output external delay)
- **Setup Slack:** **`+2.00 ns`** (`+1.9989 ns`, **MET**)

| Stage | Instance | Standard Cell | Fanout | Cap (pF) | Slew (ns) | Stage Delay (ns) | Cumulative Time (ns) |
| --- | --- | --- | --- | --- | --- | --- | --- |
| IO | `input external delay` | — | — | — | — | `2.00` | `2.00` |
| 1 | `a[7]` + `input8` | `sky130_fd_sc_hd__buf_1` | 5 | 0.02 | 0.24 | `0.23` | `2.23` |
| 2 | `_321_` | `sky130_fd_sc_hd__buf_4` | 10 | 0.03 | 0.10 | `0.22` | `2.45` |
| 3 | `_405_` | `sky130_fd_sc_hd__a22oi_1` | 1 | 0.01 | 0.10 | `0.13` | `2.58` |
| 4 | `_407_` | `sky130_fd_sc_hd__nor2_2` | 4 | 0.02 | 0.20 | `0.23` | `2.81` |
| 5 | `_418_` | `sky130_fd_sc_hd__a211o_1` | 2 | 0.00 | 0.05 | `0.17` | `2.98` |
| 6 | `_428_` | `sky130_fd_sc_hd__or4b_4` | 3 | 0.01 | 0.09 | **`0.49`** | `3.46` |
| 7 | `_498_` | `sky130_fd_sc_hd__a21o_1` | 3 | 0.01 | 0.06 | `0.23` | `3.70` |
| 8 | `_499_` | `sky130_fd_sc_hd__o211a_1` | 2 | 0.01 | 0.05 | `0.13` | `3.83` |
| 9 | `_503_` | `sky130_fd_sc_hd__or3b_4` | 2 | 0.01 | 0.07 | **`0.41`** | `4.25` |
| 10 | `_504_` | `sky130_fd_sc_hd__o211a_1` | 3 | 0.01 | 0.07 | `0.16` | `4.40` |
| 11 | `_511_` | `sky130_fd_sc_hd__a21bo_1` | 2 | 0.01 | 0.06 | `0.24` | `4.64` |
| 12 | `_513_` | `sky130_fd_sc_hd__o21ai_2` | 2 | 0.01 | 0.14 | `0.18` | `4.83` |
| 13 | `_612_` | `sky130_fd_sc_hd__o211ai_2` | 2 | 0.01 | 0.09 | `0.14` | `4.96` |
| 14 | `_614_` | `sky130_fd_sc_hd__a31o_1` | 3 | 0.02 | 0.09 | `0.26` | `5.22` |
| 15 | `_619_` | `sky130_fd_sc_hd__o21bai_1` | 1 | 0.00 | 0.14 | `0.18` | `5.40` |
| 16 | `_620_` | `sky130_fd_sc_hd__xor2_1` | 1 | 0.00 | 0.11 | `0.16` | `5.56` |
| 17 | `output22` | `sky130_fd_sc_hd__buf_4` | 1 | 0.03 | 0.10 | `0.19` | `5.75` |

### Critical Path Takeaways & How to Optimize Delay
- **Cell-dominated delay:** Net RC wire delays along the critical path total `< 0.03 ns`; nearly all `3.75 ns` comes from standard-cell switching delays.
- **Largest delay contributors:** Multi-input inverted-input OR gates `_428_` (`or4b_4`: `0.49 ns`) and `_503_` (`or3b_4`: `0.41 ns`) alone account for `0.90 ns` (`24%` of internal path delay) because `AREA 0` synthesis favors compact multi-input AOI/OAI/OR4 cells.
- **How to improve delay:**
  1. Switch `SYNTH_STRATEGY` from `AREA 0` to `DELAY 0` / `DELAY 1` so ABC decomposes slow 4-input gates (`or4b_4`, `or3b_4`) into faster 2-input NAND/NOR/AOI stages.
  2. Use 4:2 compressors (or Booth Radix-4 partial products) to cut reduction stages from 6 CSA blocks down to 2–3 levels.
  3. Replace the 4-bit block-ripple CLA (`cla_16bit`) with a full parallel-prefix adder (Kogge-Stone or Brent-Kung) for the final carry-propagate stage.

---

## 9. Physical Design Results

### Layout Progression (Rendered from OpenLane DEF/LEF & Final GDSII in KLayout)

| Floorplan & PDN Mesh | IO Optimization & Detailed Placement |
| :---: | :---: |
| ![Floorplan and PDN](docs/images/01_floorplan_pdn.png) | ![Placement](docs/images/02_placement.png) |

| Detailed Signal Routing + PDN | Metal Routing Stack Only (`met1`–`met5`) |
| :---: | :---: |
| ![Detailed Routing](docs/images/03_routing_def.png) | ![Metal Routing Only](docs/images/05_metal_routing_only.png) |

### Final Signoff GDSII (`results/final/gds/wallace_tree_multiplier.gds`)

<p align="center">
  <img src="docs/images/04_final_gds.png" width="580" alt="Final GDSII Layout">
</p>

### Signoff Summary

| Verification Check | Tool | Errors / Violations | Details |
| --- | --- | --- | --- |
| **Magic DRC** | Magic VLSI | `0` | Clean after detailed routing and GDS stream-out |
| **KLayout DRC** | KLayout | `0` | `drc.klayout.xml` reported 0 items |
| **GDS XOR** | KLayout | `0` | Magic GDS and KLayout GDS match with 0 XOR differences |
| **LVS** | Netgen | `0` | 396 nets matched; 0 net, device, pin, or property mismatches |
| **Antenna Check** | OpenROAD ARC | `0` | 0 pin violations, 0 net violations |
| **ERC** | OpenLane CVC | `0` | All `VPWR`/`VGND` shapes connected |

---

## 10. Reproducing the Results

### Exact Toolchain & Environment
- **OpenLane Version:** `OpenLane v1.1.1`
- **Pinned Docker Image:** `efabless/openlane@sha256:26719ced90c315b8b4ad7b9dc3e9a176991cea4c3f3282660d8d60d0f0cae229`
- **Verilator Version:** `Verilator 5.048 2026-04-26 rev v5.048-56-gc233a3905`
- **PDK Variant & Commit:** `sky130A` (`open_pdks` commit `0fe599b2afb6708d281543108caf8310912f54af`)
- **Required Environment Variables:** `PDK_ROOT=/pdks`, `PDK=sky130A`
- **Runtime & Disk Requirements:** `~1m 18s` wall time, `~532 MB` peak RAM, `~150 MB` temporary `runs/` disk footprint (`~7.8 MB` for curated final deliverables)

### 1. Exhaustive RTL Simulation
```bash
verilator --binary -Wno-TIMESCALEMOD --top-module tb_wallace -j 0 \
  src/wallace_tree_multiplier.v tb/tb_wallace.v --Mdir obj_dir
./obj_dir/Vtb_wallace
```
Expected output: `PASS: All 65536 (8x8) multiplication test cases matched!`

### 2. RTL-to-GDSII Flow (Pinned Image Digest)
```bash
docker run --rm \
  -v "$(pwd):/design" \
  -v "/path/to/open_pdks/0fe599b2afb6708d281543108caf8310912f54af:/pdks:ro" \
  -e PDK_ROOT=/pdks -e PDK=sky130A -w /design \
  efabless/openlane@sha256:26719ced90c315b8b4ad7b9dc3e9a176991cea4c3f3282660d8d60d0f0cae229 \
  flow.tcl -design /design -tag rtl2gds -ignore_mismatches
```

> **Why `-ignore_mismatches` is passed:** OpenLane v1.1.1 checks for `open_pdks` commit `bdc9412b3e468c102d01b7cf6337be06ec6e9c9a`, while the installed `ciel` `sky130A` PDK is built from `0fe599b2afb6708d281543108caf8310912f54af`. Passing `-ignore_mismatches` bypasses the version-hash abort without altering DRC, LVS, timing, or parasitic rules, and all final signoff checks (Magic DRC, KLayout DRC, GDS XOR, and Netgen LVS) still run and pass with 0 errors.

### 3. Expected Outputs & Layout Inspection
Key generated outputs live in `runs/rtl2gds/results/final/` (mirrored in [`results/final/`](results/final/)):
- `results/final/gds/wallace_tree_multiplier.gds` (`1,350,226` bytes)
- `results/final/def/wallace_tree_multiplier.def`, `results/final/verilog/gl/wallace_tree_multiplier.v`, `results/final/spef/`

Inspect in KLayout:
```bash
klayout -l /path/to/sky130A/libs.tech/klayout/tech/sky130A.lyp \
  results/final/gds/wallace_tree_multiplier.gds
```

---

## 11. Repository Structure

```text
.
├── config.json                                        # OpenLane configuration
├── src/wallace_tree_multiplier.v                      # Verilog RTL (full_adder, half_adder, cla_16bit, top)
├── tb/tb_wallace.v                                    # Exhaustive 65,536-vector testbench
├── docs/
│   ├── wallace_tree_multiplier_rtl_to_gds_report.pdf  # 4-page PDF report
│   └── images/                                        # Rendered floorplan, placement, routing, and GDSII PNGs
├── reports/                                           # Curated synthesis, STA, power, manufacturability, metrics
└── results/final/                                     # Final GDSII, DEF, LEF, LIB, SPEF, SDF, SPI, GL Verilog
```

---

## 12. Challenges and Engineering Decisions

1. **Slowest-Corner Setup Slack Under Default Combinational SDC**
   - **Problem:** Multi-corner signoff reported `-1.48 ns` WNS (`-8.97 ns` TNS) at the **Slowest** corner despite `0` violations at **Typical** (`+2.00 ns` slack) and **Fastest** (`+3.38 ns` slack) corners.
   - **Root Cause:** Because `wallace_tree_multiplier` has no clock port (`CLOCK_PORT: ""`), OpenLane fell back to `base.sdc`, which assigns a `10.0 ns` virtual clock with `2.0 ns` input external delay and `2.0 ns` output external delay (plus `0.25 ns` uncertainty), leaving only `5.75 ns` for internal combinational logic vs. the Slowest-corner `7.23 ns` internal path delay.
   - **Solution:** Kept the default `10.0 ns` constraints consistent as a baseline, inspected `multi_corner_sta.max.rpt` to separate external IO budget (`4.00 ns`) from internal combinational delay (`3.75 ns` Typ / `7.23 ns` Slow), and documented the `11.48 ns` (`87.11 MHz`) Slowest-corner Fmax limit under `base.sdc`.
   - **Result:** Confirmed no actual timing bug in RTL/PNR and identified `DELAY`-targeted synthesis + `or4b_4`/`or3b_4` decomposition as the primary speedup lever.

2. **Compact Core Area vs. Default Power Grid (PDN) Pitch**
   - **Problem:** Initial floorplanning warned that the `78.66 × 76.16 µm` core area (`5,990.75 µm²`) was smaller than OpenLane's default `sky130A` PDN stripe pitch.
   - **Root Cause:** A standalone 8×8 combinational multiplier uses only `~337` synthesized cells, producing a small core footprint relative to chip-level PDN defaults.
   - **Solution:** Kept `FP_CORE_UTIL=50` and allowed OpenLane's automatic PDN scaling (offset `1/8`, pitch `1/4` of core width/height: `19.040 µm` H / `19.665 µm` V), then verified full rail continuity and IR drop in OpenROAD PSM.
   - **Result:** All `VPWR` and `VGND` shapes connected cleanly with `31.0 µV` / `26.5 µV` worst-case IR drop (`0.00%`) and `0` PDN-related DRC errors.

3. **PDK Revision Check Mismatch in OpenLane v1.1.1**
   - **Problem:** `flow.tcl` exited immediately with an `open_pdks` version mismatch error (`installed: 0fe599b2...`, `tested: bdc9412b...`).
   - **Root Cause:** The container enforces an exact `open_pdks` commit hash match against the OpenLane v1.1.1 release metadata unless overridden.
   - **Solution:** Ran `flow.tcl` with `-ignore_mismatches` and cross-checked layout validity independently across both Magic DRC and KLayout DRC + GDS XOR + Netgen LVS.
   - **Result:** Completed all 44 stages cleanly with `0` Magic DRC, `0` KLayout DRC, `0` XOR differences, and `0` LVS errors.

---

## 13. Limitations and Future Work

- **Conventional Array Multiplier Baseline:** Implement an 8×8 ripple-carry array multiplier and run it through the exact same `sky130A` OpenLane flow (`AREA 0`, `10 ns` virtual clock, `50%` utilization) to quantify area/delay/power trade-offs directly against the Wallace tree.
- **Timing-Driven Synthesis & Prefix Adder:** Re-run with `SYNTH_STRATEGY="DELAY 0"` and compare a full parallel-prefix final adder (Kogge-Stone / Brent-Kung) against `cla_16bit` to reduce the `3.75 ns` Typical / `7.23 ns` Slowest internal delay.
- **Custom SDC & Pipelining:** Add explicit `set_max_delay` constraints (or register inputs/outputs) to evaluate single-cycle vs. 2-stage pipelined Fmax without `base.sdc`'s `4.0 ns` virtual IO delay overhead.
- **Parameterized Width (`N×N`):** Generalize the partial-product and CSA reduction tree in SystemVerilog/Verilog to support 16×16 and 32×32 configurations.

---

## 14. References

1. C. S. Wallace, *"A Suggestion for a Fast Multiplier,"* IEEE Transactions on Electronic Computers, Vol. EC-13, No. 1, pp. 14–17, 1964.
2. OpenLane Documentation & Flow Scripts (v1.1.1): https://github.com/The-OpenROAD-Project/OpenLane
3. SkyWater Open Source PDK (`sky130A`): https://github.com/google/skywater-pdk
4. OpenROAD Project (Floorplanning, Placement, TritonRoute, OpenRCX, OpenSTA): https://github.com/The-OpenROAD-Project/OpenROAD
