import math
import random
import raycast_fx as fx

# Lock in final parameters
fx.LUT_INDEX_BITS = 10
fx.DIST_FRAC = 12
fx.DIST_MAX = (1 << (6 + fx.DIST_FRAC)) - 1

W, H = 640, 480

with open("maze.mem") as f:
    tokens = [int(t, 16) for t in f.read().split()]
maze = [tokens[r * 16 : (r + 1) * 16] for r in range(16)]

recip_lut = fx.build_recip_lut(fx.LUT_INDEX_BITS)
cam_x_lut = fx.build_cam_x_lut(W)

def hex16(val):
    """16-bit two's complement hex (safe for Verilog $readmemh/$fscanf)."""
    return f"{val & 0xFFFF:04x}"

# 1. Export hardware LUT .mem files
with open("recip_lut.mem", "w") as f:
    for v in recip_lut:
        f.write(f"{v:04x}\n")

with open("cam_x_lut.mem", "w") as f:
    for v in cam_x_lut:
        f.write(f"{hex16(v)}\n")

# 2. Build edge-case + random poses
empty_cells = [(x, y) for y in range(16) for x in range(16) if maze[y][x] == 0]
cx, cy = empty_cells[0]  # First open cell (typically 1, 1)

def make_pose(px, py, angle_deg):
    rad = math.radians(angle_deg)
    dx, dy = math.cos(rad), math.sin(rad)
    return (px, py), (dx, dy), (-dy * 0.66, dx * 0.66)

poses = [
    make_pose(cx + 0.5,  cy + 0.5, 0.0),    # Edge 1: Facing straight along +X axis
    make_pose(cx + 0.5,  cy + 0.5, 90.0),   # Edge 2: Facing straight along +Y axis
    make_pose(cx + 0.05, cy + 0.5, 180.0),  # Edge 3: Standing right next to a wall
    make_pose(cx + 0.5,  cy + 0.5, 45.0),   # Edge 4: Aimed directly at a 45-deg corner
    make_pose(cx + 0.0,  cy + 0.5, 30.0),   # Edge 5: Standing exactly on an X grid line
]

rng = random.Random(123)
for _ in range(5):
    rx, ry = rng.choice(empty_cells)
    poses.append(make_pose(rx + rng.uniform(0.15, 0.85), ry + rng.uniform(0.15, 0.85), rng.uniform(0, 360)))

# 3. Export poses.mem and expected.mem
with open("poses.mem", "w") as fp, open("expected.mem", "w") as fe:
    for pos, direc, plane in poses:
        px_fx = fx.to_fixed(pos[0], fx.POS_FRAC)
        py_fx = fx.to_fixed(pos[1], fx.POS_FRAC)
        dx_fx = fx.to_fixed(direc[0], fx.DIR_FRAC)
        dy_fx = fx.to_fixed(direc[1], fx.DIR_FRAC)
        plx_fx = fx.to_fixed(plane[0], fx.DIR_FRAC)
        ply_fx = fx.to_fixed(plane[1], fx.DIR_FRAC)

        # Format: pos_x pos_y dir_x dir_y plane_x plane_y
        fp.write(f"{hex16(px_fx)} {hex16(py_fx)} {hex16(dx_fx)} {hex16(dy_fx)} {hex16(plx_fx)} {hex16(ply_fx)}\n")

        cols = fx.raycast_fx(
            maze, (px_fx, py_fx), (dx_fx, dy_fx), (plx_fx, ply_fx),
            W, H, recip_lut, cam_x_lut, fx.LUT_INDEX_BITS
        )
        for h, side, mx, my, pdist in cols:
            # Format: height(12b) side(1b) map_x(4b) map_y(4b) perp_dist(18b)
            fe.write(f"{h:03x} {side:x} {mx:x} {my:x} {pdist:05x}\n")

print(f"Exported {len(poses)} poses ({len(poses) * W} columns) + LUT .mem files.")