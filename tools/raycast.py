
"""
raycast.py

Pure Python raycasting reference model.

Inputs:
    world_map : 2D list, 0 = empty, >0 = wall
    pos       : (pos_x, pos_y)
    direction : (dir_x, dir_y)
    plane     : (plane_x, plane_y)
    screen_width  : number of rays / columns
    screen_height : vertical screen resolution

Output:
    List of (height, side), one entry per screen column.

side:
    0 = X-side wall hit
    1 = Y-side wall hit

No graphics libraries or external dependencies.
"""

import math


def cast_ray(world_map, pos, ray_dir, max_steps=None):
    """
    Cast one ray using the DDA algorithm.
    Returns:
        (perpendicular_distance, side)

        Returns None if no wall is hit.
    """
    pos_x, pos_y = pos   #define positions
    ray_dir_x, ray_dir_y = ray_dir # define ray directions direction in which player looking

    map_height = len(world_map)
    map_width = len(world_map[0])
    # Currentcell
    map_x = math.floor(pos_x)
    map_y = math.floor(pos_y)

    # Check map dimensions
    if not (0 <= map_x < map_width and
            0 <= map_y < map_height):
        raise ValueError("Player position is outside the map")

    # Current cell must be empty
    if world_map[map_y][map_x] != 0:
        raise ValueError("Player starts inside a wall")

    # Distance between consecutive grid boundaries
    delta_dist_x = (
        abs(1.0 / ray_dir_x)
        if ray_dir_x != 0 else math.inf
    )

    delta_dist_y = (
        abs(1.0 / ray_dir_y)
        if ray_dir_y != 0 else math.inf
    )

    # Step direction and distance to first boundary
    #initial distances calculate kar rhe
    if ray_dir_x < 0:
        step_x = -1
        side_dist_x = (pos_x - map_x) * delta_dist_x
    else:
        step_x = 1
        side_dist_x = (map_x + 1.0 - pos_x) * delta_dist_x

    if ray_dir_y < 0:
        step_y = -1
        side_dist_y = (pos_y - map_y) * delta_dist_y
    else:
        step_y = 1
        side_dist_y = (map_y + 1.0 - pos_y) * delta_dist_y

    # DDA traversal
    if max_steps is None:
        max_steps = map_width * map_height

    for _ in range(max_steps):

        # Find the next grid boundary
        if side_dist_x < side_dist_y:
            side_dist_x += delta_dist_x
            map_x += step_x
            side = 0
        else:
            side_dist_y += delta_dist_y
            map_y += step_y
            side = 1

        # Outside the map
        if not (0 <= map_x < map_width and
                0 <= map_y < map_height):
            return None

        # Wall detected
        if world_map[map_y][map_x] != 0:
# PERPENDICULAR DISTANCE
            if side == 0:
                distance = side_dist_x - delta_dist_x
            else:
                distance = side_dist_y - delta_dist_y

            return distance, side

    return None


def raycast(world_map, pos, direction, plane,
            screen_width, screen_height):
    """
    Cast one ray per screen column.

    Returns:
        [(height, side), ...]

    height:
        Unclipped integer wall height in pixels.

    side:
        0 = X-side hit
        1 = Y-side hit

    No wall hit:
        (0, -1)
    """

    if screen_width <= 0 or screen_height <= 0:
        raise ValueError("Screen dimensions must be positive")

    if len(world_map) == 0 or len(world_map[0]) == 0:
        raise ValueError("Map cannot be empty")

    map_width = len(world_map[0])

    if any(len(row) != map_width for row in world_map):
        raise ValueError("Map must be rectangular")

    pos_x, pos_y = pos
    dir_x, dir_y = direction
    plane_x, plane_y = plane

    if dir_x == 0 and dir_y == 0:
        raise ValueError("Direction vector cannot be zero")

    results = []

    for x in range(screen_width):

        # Camera coordinate: approximately [-1, +1]
        camera_x = 2.0 * x / screen_width - 1.0

        # Ray direction
        ray_dir_x = dir_x + plane_x * camera_x
        ray_dir_y = dir_y + plane_y * camera_x

        # Cast ray using DDA
        hit = cast_ray(
            world_map,
            (pos_x, pos_y),
            (ray_dir_x, ray_dir_y)
        )

        if hit is None:
            results.append((0, -1))
            continue

        distance, side = hit

        # Perpendicular distance is already calculated by DDA.
        # Calculate projected wall height.
        distance = max(distance, 1e-12)

        height = int(screen_height / distance)

        results.append((height, side))

    return results


# ============================================================
# Example and basic test
# ============================================================

if __name__ == "__main__":

    WORLD_MAP = [
        [1, 1, 1, 1, 1, 1, 1, 1],
        [1, 0, 0, 0, 0, 0, 0, 1],
        [1, 0, 0, 0, 0, 0, 0, 1],
        [1, 0, 0, 1, 0, 0, 0, 1],
        [1, 0, 0, 0, 0, 0, 0, 1],
        [1, 0, 0, 0, 0, 0, 0, 1],
        [1, 0, 0, 0, 0, 0, 0, 1],
        [1, 1, 1, 1, 1, 1, 1, 1],
    ]

    position = (2.5, 2.5)
    direction = (1.0, 0.0)
    plane = (0.0, 0.66)

    WIDTH = 16
    HEIGHT = 600

    results = raycast(
        WORLD_MAP,
        position,
        direction,
        plane,
        WIDTH,
        HEIGHT
    )

    print("Column | Height | Side")
    print("----------------------")

    for column, (height, side) in enumerate(results):
        print(f"{column:6} | {height:6} | {side:4}")

    assert len(results) == WIDTH
    print("\nAll basic tests passed.")
# This is a very good question. You're asking:

# **How do we make sure DDA checks only the cells that the actual ray passes through, rather than checking random neighbouring cells?**

# The answer is: **We calculate the exact distances at which the ray intersects grid boundaries.**

# Let's see why this works.

# ## **1. The ray has a mathematical path**

# Suppose your ray starts at:

# \\[ P=(2.5,2.5) \\]

# And its direction is:

# \\[ D=(1,0.5) \\]

# Its path is:

# \\[ x=2.5+t \\]

# \\[ y=2.5+0.5t \\]

# Here, \\(t\\) represents distance along the ray's direction vector.

# [\[CG\] 레이캐스팅 (Ray casting) 이해 및 구현 — Second Step : 공부 블로그](https://images.openai.com/static-rsc-4/hiNTRfj00HEZnzmpkH6qwO-x5wMoZZ2IscVYxa8LpzIuy1FVuMF7-cE6iB1sZFXbhrrHmWbopJINhx0MWfzBrGPRFk_2bq77t0D_D8T9Jc10zTJoVxmOOgHPPRR5GVyZCu2Mw3DwarVTmVLNDUkDzyc1WbB4c8cKtTo8Zzr770E?purpose=inline)

# [sikpang.tistory.com](https://sikpang.tistory.com/32?utm_source=chatgpt.com)

# The ray passes through a specific sequence of cells.

# We want to visit exactly that sequence.

# ## **2. Calculate where the ray crosses boundaries**

# Initially, the player is inside cell `(2,2)`.

# The next vertical boundary is X = 3.

# Substitute into the ray equation:

# \\[ 3=2.5+t \\]

# \\[ t=0.5 \\]

# So the ray crosses the vertical boundary at:

# \\[ (3,\ 2.75) \\]

# The next horizontal boundary is Y = 3.

# \\[ 3=2.5+0.5t \\]

# \\[ t=1 \\]

# So the ray crosses the horizontal boundary at:

# \\[ (3.5,\ 3) \\]

# This tells us:

# - At \\(t=0.5\\), enter cell `(3,2)`.
# - At \\(t=1.0\\), enter cell `(3,3)`.

# We are following the actual mathematical ray, not approximating its path.

# ## **3. How DDA guarantees the correct next cell**

# At every iteration, we compare:

# ```
# if side_dist_x < side_dist_y:
# ```

# Why?

# Because the smaller value identifies the boundary the ray intersects first.

# We then move into the cell immediately across that boundary.

# For example:

# **Cell traversal**

# **Current cell**

# 2, 2

# Next crossing: X boundary at t = 0.5

# **Next cell**

# 3, 2

# Next crossing: Y boundary at t = 1.0

# **Next cell**

# 3, 3

# Next crossing: X boundary at t = 1.5

# We never jump diagonally into a cell that the ray hasn't entered.

# ## **4. The mathematical guarantee**

# The next crossing distances are:

# \\[ t_x,\quad t_y \\]

# The next actual crossing is always:

# \\[ t\_{\text{next}}=\min(t_x,t_y) \\]

# After crossing X:

# \\[ t_x \leftarrow t_x+\Delta t_x \\]

# After crossing Y:

# \\[ t_y \leftarrow t_y+\Delta t_y \\]

# This is why DDA visits cells in the order that the ray intersects them.

# **Important edge case:** If both distances are exactly equal, the ray passes exactly through a grid corner. You need to define a consistent corner policy, especially for your FPGA implementation.

# ## **5. One important distinction**

# DDA does not check every point on the ray. It checks every grid cell the ray enters, in order.

# That's why it is much more efficient than moving the ray forward by tiny increments and checking its position repeatedly.

# **Try this thought experiment:** If the ray crosses a vertical grid line first, can it enter a cell two columns away without crossing the cell in between?

# No. And that's precisely the property DDA uses to guarantee that it follows the ray's path.