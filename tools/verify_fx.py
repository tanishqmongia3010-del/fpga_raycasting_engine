import math
import random
from raycast import raycast
import raycast_fx as fx

with open("maze.mem") as f:
    tokens = [int(t, 16) for t in f.read().split()]
maze = [tokens[r * 16 : (r + 1) * 16] for r in range(16)]

# Collect all empty cells for random pose generation
empty_cells = [
    (x, y) for y in range(16) for x in range(16) if maze[y][x] == 0
]

W, H = 640, 480
NUM_POSES = 200
rng = random.Random(42)

poses = []
for _ in range(NUM_POSES):
    cx, cy = rng.choice(empty_cells)
    # Keep 0.15 margin from walls so player isn't clipped into a corner
    px = cx + rng.uniform(0.15, 0.85)
    py = cy + rng.uniform(0.15, 0.85)
    ang = rng.uniform(0, 2 * math.pi)
    dx, dy = math.cos(ang), math.sin(ang)
    plx, ply = -dy * 0.66, dx * 0.66
    poses.append(((px, py), (dx, dy), (plx, ply)))

def run_sweep(lut_bits, dist_frac):
    fx.LUT_INDEX_BITS = lut_bits
    fx.DIST_FRAC = dist_frac
    fx.DIST_MAX = (1 << (6 + dist_frac)) - 1

    recip_lut = fx.build_recip_lut(lut_bits)
    cam_x_lut = fx.build_cam_x_lut(W)

    max_err = 0
    max_err_no_corner = 0
    total_err = 0
    total_rays = 0
    side_mismatches = 0
    worst_case = None

    for pos, direc, plane in poses:
        ref = raycast(maze, pos, direc, plane, W, H)
        out = fx.raycast_fx(
            maze,
            (fx.to_fixed(pos[0], fx.POS_FRAC), fx.to_fixed(pos[1], fx.POS_FRAC)),
            (fx.to_fixed(direc[0], fx.DIR_FRAC), fx.to_fixed(direc[1], fx.DIR_FRAC)),
            (fx.to_fixed(plane[0], fx.DIR_FRAC), fx.to_fixed(plane[1], fx.DIR_FRAC)),
            W, H, recip_lut, cam_x_lut, lut_bits
        )

        for col, ((h_ref, s_ref), (h_fx, s_fx, mx, my, pdist)) in enumerate(zip(ref, out)):
            h_ref_c = min(h_ref, H)
            err = abs(h_fx - h_ref_c)
            total_err += err
            total_rays += 1

            if s_ref != s_fx:
                side_mismatches += 1
            else:
                if err > max_err_no_corner:
                    max_err_no_corner = err

            if err > max_err:
                max_err = err
                worst_case = (col, h_ref_c, h_fx, s_ref, s_fx, pdist / (1 << dist_frac))

    mean_err = total_err / total_rays
    print(
        f"LUT={lut_bits:2d}b | DIST_FRAC={dist_frac:2d}b | "
        f"mean={mean_err:.4f}px | max(same-side)={max_err_no_corner:2d}px | "
        f"max(all)={max_err:3d}px | side_diff={side_mismatches}/{total_rays}"
    )
    return worst_case

print("Sweeping LUT_INDEX_BITS (with DIST_FRAC=12):")
for lb in [6, 8, 10]:
    worst = run_sweep(lb, 12)

print("\nSweeping DIST_FRAC (with LUT_INDEX_BITS=10):")
for df in [8, 10, 12]:
    worst = run_sweep(10, df)

print(f"\nWorst-case column (last run): col={worst[0]}, ref_h={worst[1]}, fx_h={worst[2]}, "
      f"ref_side={worst[3]}, fx_side={worst[4]}, dist={worst[5]:.3f}")