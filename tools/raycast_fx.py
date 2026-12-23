# ============================================================
# Fixed-point format parameters (sweep these in Step 4)
# ============================================================
POS_FRAC       = 12                      # UQ4.12  (16-bit unsigned)
DIR_FRAC       = 14                      # Q2.14   (16-bit signed)
DIST_FRAC      = 12                      # UQ6.12  (18-bit unsigned)
INV_DIST_FRAC  = 14                      # UQ4.14  (18-bit unsigned)
LUT_INDEX_BITS = 8                       # 256-entry reciprocal LUT
LUT_FRAC       = 15                      # UQ1.15  (16-bit unsigned)

DIST_MAX     = (1 << (6 + DIST_FRAC)) - 1
INV_DIST_MAX = (1 << (4 + INV_DIST_FRAC)) - 1


# ============================================================
# Build-time helpers (NEVER called inside the render path)
# ============================================================
def to_fixed(val, frac_bits):
    return int(round(val * (1 << frac_bits)))

def build_recip_lut(index_bits):
    size = 1 << index_bits
    return [
        int(round((1.0 / (1.0 + (idx + 0.5) / size)) * (1 << LUT_FRAC)))
        for idx in range(size)
    ]

def build_cam_x_lut(screen_width):
    return [
        to_fixed(2.0 * x / screen_width - 1.0, DIR_FRAC)
        for x in range(screen_width)
    ]


# ============================================================
# Hardware-safe render path (add, sub, mul, shift, LUT only)
# ============================================================
def rshift_round(val, shift):
    """Round-to-nearest right shift."""
    return (val + (1 << (shift - 1))) >> shift

def recip_fx(x_int, in_frac, out_frac, out_max, lut, index_bits):
    if x_int <= 0:
        return out_max

    k = x_int.bit_length() - 1
    mask = (1 << index_bits) - 1
    if k >= index_bits:
        idx = (x_int >> (k - index_bits)) & mask
    else:
        idx = (x_int << (index_bits - k)) & mask

    lut_val = lut[idx]
    shift = in_frac + out_frac - LUT_FRAC - k
    if shift >= 0:
        res = lut_val << shift
    else:
        res = rshift_round(lut_val, -shift)

    return out_max if res > out_max else res

def cast_ray_fx(world_map, pos_fx, ray_dir_fx, recip_lut, index_bits, max_steps=32):
    pos_x, pos_y = pos_fx
    ray_dx, ray_dy = ray_dir_fx

    # Extract integer cell and fractional offset via bit-slicing
    map_x = pos_x >> POS_FRAC
    map_y = pos_y >> POS_FRAC
    frac_mask = (1 << POS_FRAC) - 1
    frac_x = pos_x & frac_mask
    frac_y = pos_y & frac_mask
    one_pos = 1 << POS_FRAC

    # --- Sign handling & initial side_dist (X axis) ---
    if ray_dx == 0:
        step_x = 1
        delta_x = DIST_MAX
        side_x = DIST_MAX
    else:
        if ray_dx < 0:
            step_x = -1
            abs_dx = -ray_dx
            dist_edge_x = frac_x
        else:
            step_x = 1
            abs_dx = ray_dx
            dist_edge_x = one_pos - frac_x
        delta_x = recip_fx(abs_dx, DIR_FRAC, DIST_FRAC, DIST_MAX, recip_lut, index_bits)
        side_x = rshift_round(dist_edge_x * delta_x, POS_FRAC)

    # --- Sign handling & initial side_dist (Y axis) ---
    if ray_dy == 0:
        step_y = 1
        delta_y = DIST_MAX
        side_y = DIST_MAX
    else:
        if ray_dy < 0:
            step_y = -1
            abs_dy = -ray_dy
            dist_edge_y = frac_y
        else:
            step_y = 1
            abs_dy = ray_dy
            dist_edge_y = one_pos - frac_y
        delta_y = recip_fx(abs_dy, DIR_FRAC, DIST_FRAC, DIST_MAX, recip_lut, index_bits)
        side_y = rshift_round(dist_edge_y * delta_y, POS_FRAC)

    # --- DDA loop ---
    for _ in range(max_steps):
        if side_x < side_y:
            side_x += delta_x
            map_x += step_x
            side = 0
        else:
            side_y += delta_y
            map_y += step_y
            side = 1

        if world_map[map_y][map_x] != 0:
            perp_dist = (side_x - delta_x) if side == 0 else (side_y - delta_y)
            return perp_dist, side, map_x, map_y

    return DIST_MAX, 0, map_x, map_y

def raycast_fx(world_map, pos_fx, dir_fx, plane_fx,
               screen_width, screen_height, recip_lut, cam_x_lut, index_bits):
    dir_x, dir_y = dir_fx
    plane_x, plane_y = plane_fx
    results = []

    for x in range(screen_width):
        cam_x = cam_x_lut[x]

        # ray_dir = dir + plane * cam_x  (Q2.14 * Q2.14 >> 14 -> Q2.14)
        ray_dx = dir_x + rshift_round(plane_x * cam_x, DIR_FRAC)
        ray_dy = dir_y + rshift_round(plane_y * cam_x, DIR_FRAC)

        perp_dist, side, map_x, map_y = cast_ray_fx(
            world_map, pos_fx, (ray_dx, ray_dy), recip_lut, index_bits
        )

        # height = screen_height * (1 / perp_dist), clamped to screen_height
        inv_dist = recip_fx(
            perp_dist, DIST_FRAC, INV_DIST_FRAC, INV_DIST_MAX, recip_lut, index_bits
        )
        height = rshift_round(screen_height * inv_dist, INV_DIST_FRAC)
        if height > screen_height:
            height = screen_height

        results.append((height, side, map_x, map_y, perp_dist))

    return results


# ============================================================
# Quick side-by-side check against raycast.py
# ============================================================
if __name__ == "__main__":
    from raycast import raycast

    with open("maze.mem") as f:
        tokens = [int(t, 16) for t in f.read().split()]
    maze = [tokens[r * 16 : (r + 1) * 16] for r in range(16)]

    W, H = 640, 480
    pos   = (1.5, 1.5)
    direc = (1.0, 0.0)
    plane = (0.0, 0.66)

    recip_lut = build_recip_lut(LUT_INDEX_BITS)
    cam_x_lut = build_cam_x_lut(W)

    ref = raycast(maze, pos, direc, plane, W, H)
    fx  = raycast_fx(
        maze,
        (to_fixed(pos[0], POS_FRAC), to_fixed(pos[1], POS_FRAC)),
        (to_fixed(direc[0], DIR_FRAC), to_fixed(direc[1], DIR_FRAC)),
        (to_fixed(plane[0], DIR_FRAC), to_fixed(plane[1], DIR_FRAC)),
        W, H, recip_lut, cam_x_lut, LUT_INDEX_BITS
    )

    errs = []
    side_mismatches = 0
    for (h_ref, s_ref), (h_fx, s_fx, _, _, _) in zip(ref, fx):
        h_ref_clamped = min(h_ref, H)
        errs.append(abs(h_fx - h_ref_clamped))
        if s_ref != s_fx:
            side_mismatches += 1

    print(f"Max height error : {max(errs)} px")
    print(f"Mean height error: {sum(errs)/len(errs):.4f} px")
    print(f"Side mismatches  : {side_mismatches} / {W}")