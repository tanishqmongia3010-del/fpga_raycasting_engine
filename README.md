# FPGA Raycasting Engine

A real-time 2.5D raycaster written in Verilog for the Digilent Nexys A7-100T (Artix-7). The engine renders a first-person view of a 16 × 16 maze at 640 × 480 over VGA.

## Architecture

- A fixed-point DDA engine steps through the maze grid and calculates the wall height for each screen column. A ROM lookup supplies reciprocals.
- Two column buffers separate ray generation from VGA scanout. The renderer switches buffers during vertical blanking when a frame is ready.
- Button-driven movement uses position and direction lookup tables and checks the maze for wall collisions.

## Build and simulate

Use AMD Vivado 2025.2 with Artix-7 device support. From the repository root, run:

```sh
vivado -mode batch -source scripts/create_project.tcl
```

Open `build/fpga_raycasting_engine.xpr` in Vivado. The hardware top is `raycaster_top` and the constraint file targets the Nexys A7-100T. Run synthesis, implementation and bitstream generation from Vivado. Connect a VGA display to view the output. The target uses a 100 MHz system clock.

For behavioral simulation, select `tb_raycaster_engine` or `tb_recip_unit` as the simulation top and run to completion. The testbenches compare RTL results with the vectors under `mem/`. The Python fixed-point reference model is in `tools/`.

Vivado Simulator 2025.2 checked **10 camera poses and 6,400 columns with zero mismatches**. The reciprocal unit test also completed without reporting mismatches. To regenerate the raycaster vectors for the bundled maze, run `python ../tools/export_vectors.py` from `mem/`.

| Directory | Contents |
| --- | --- |
| `rtl/` | Raycasting, reciprocal lookup, player controls, and VGA RTL |
| `constraints/` | Nexys A7 pin assignments and clock constraint |
| `mem/` | Maze, lookup tables, sprite ROMs, and simulation vectors |
| `sim/` | Raycaster and reciprocal unit testbenches |
| `scripts/` | Vivado project setup |

## Implementation reference

The original routed maze-renderer build reported **+0.982 ns setup slack at 100 MHz**, with **650 slice LUTs** and **5 DSP blocks**. These figures are from the original Vivado timing and utilization reports and are a reference for the earlier build.
