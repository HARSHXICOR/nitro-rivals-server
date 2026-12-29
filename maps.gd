class_name Maps
## Map themes. Every map is generated from its seed; the built-in ones are also pre-baked by tools/bake_tracks.gd.

const LIST := [
	{id = "neon", name = "Neon Bay", place = "Midnight city", seed = 1107, radius = 430.0, wiggle = 0.30, hill = 7.0, amp = 6.0, wall = 0.0, sea = false, night = 1.0, city = true, lamps = true,
		sun = Color(0.10, 0.13, 0.26), amb = Color(0.13, 0.12, 0.27), lamp = Color(1.0, 0.46, 0.75), top = Color(0.012, 0.014, 0.06), hor = Color(0.24, 0.07, 0.30), sun_dir = Vector3(0.4, 0.55, -0.5), fog = 0.0016, clouds = 0.3, stars = 0.6,
		road = Color(0.07, 0.07, 0.085), wet = 1.0, ga = Color(0.17, 0.18, 0.21), gb = Color(0.24, 0.24, 0.28), rock = Color(0.2, 0.2, 0.22), peak_y = 999.0, trees = [["palm", 260]], rocks = 0, tunnels = 2, bridges = 1, rail = "neon", glow = 1.5},
	{id = "alpine", name = "Alpine Rush", place = "Snowy mountain pass", seed = 2214, radius = 440.0, wiggle = 0.34, hill = 26.0, amp = 95.0, wall = 0.0, sea = false, night = 0.0, city = false, lamps = false,
		sun = Color(1.0, 0.93, 0.82), amb = Color(0.42, 0.54, 0.76), lamp = Color(1.0, 0.7, 0.4), top = Color(0.10, 0.28, 0.66), hor = Color(0.72, 0.83, 0.94), sun_dir = Vector3(-0.55, 0.42, 0.4), fog = 0.0011, clouds = 0.45, stars = 0.0,
		road = Color(0.17, 0.175, 0.19), wet = 0.5, ga = Color(0.80, 0.85, 0.92), gb = Color(0.66, 0.74, 0.84), rock = Color(0.30, 0.31, 0.35), peak_y = 25.0, trees = [["snowpine", 1500], ["pine", 350]], rocks = 160, tunnels = 2, bridges = 2, rail = "metal", glow = 0.7},
	{id = "canyon", name = "Canyon Blaze", place = "Desert gorge", seed = 3318, radius = 470.0, wiggle = 0.28, hill = 16.0, amp = 22.0, wall = 52.0, sea = false, night = 0.0, city = false, lamps = false,
		sun = Color(1.15, 0.86, 0.58), amb = Color(0.44, 0.40, 0.46), lamp = Color(1.0, 0.7, 0.4), top = Color(0.13, 0.32, 0.62), hor = Color(0.95, 0.74, 0.52), sun_dir = Vector3(0.5, 0.5, 0.45), fog = 0.0010, clouds = 0.15, stars = 0.0,
		road = Color(0.20, 0.175, 0.16), wet = 0.12, ga = Color(0.62, 0.37, 0.19), gb = Color(0.72, 0.47, 0.26), rock = Color(0.66, 0.29, 0.14), peak_y = 999.0, strata = 1.0, trees = [["cactus", 420], ["dead", 160]], rocks = 420, tunnels = 1, bridges = 3, rail = "metal", glow = 0.7},
	{id = "coast", name = "Riviera Coast", place = "Sunset by the sea", seed = 4421, radius = 450.0, wiggle = 0.32, hill = 12.0, amp = 55.0, wall = 0.0, sea = true, night = 0.0, city = false, lamps = true,
		sun = Color(1.25, 0.66, 0.34), amb = Color(0.42, 0.36, 0.50), lamp = Color(1.0, 0.72, 0.42), top = Color(0.08, 0.12, 0.40), hor = Color(0.90, 0.36, 0.15), sun_dir = Vector3(-0.75, 0.24, -0.45), fog = 0.0008, clouds = 0.6, stars = 0.0,
		road = Color(0.16, 0.155, 0.165), wet = 0.55, ga = Color(0.26, 0.33, 0.11), gb = Color(0.45, 0.39, 0.19), rock = Color(0.55, 0.45, 0.36), peak_y = 999.0, trees = [["palm", 700], ["oak", 500]], rocks = 200, tunnels = 1, bridges = 2, rail = "wall", glow = 0.8},
	{id = "sakura", name = "Sakura Pass", place = "Spring hill climb", seed = 5530, radius = 420.0, wiggle = 0.37, hill = 24.0, amp = 60.0, wall = 0.0, sea = false, night = 0.0, city = false, lamps = false,
		sun = Color(1.05, 0.92, 0.80), amb = Color(0.50, 0.50, 0.64), lamp = Color(1.0, 0.7, 0.5), top = Color(0.28, 0.50, 0.82), hor = Color(0.96, 0.84, 0.86), sun_dir = Vector3(0.45, 0.62, -0.4), fog = 0.0013, clouds = 0.5, stars = 0.0,
		road = Color(0.17, 0.17, 0.18), wet = 0.3, ga = Color(0.26, 0.42, 0.13), gb = Color(0.50, 0.44, 0.24), rock = Color(0.40, 0.38, 0.36), peak_y = 999.0, trees = [["sakura", 1500], ["pine", 300]], rocks = 150, tunnels = 1, bridges = 2, rail = "metal", glow = 0.7},
	{id = "autumn", name = "Autumn Ridge", place = "Golden forest", seed = 6642, radius = 450.0, wiggle = 0.33, hill = 18.0, amp = 45.0, wall = 0.0, sea = false, night = 0.0, city = false, lamps = false,
		sun = Color(1.2, 0.86, 0.55), amb = Color(0.42, 0.42, 0.50), lamp = Color(1.0, 0.7, 0.4), top = Color(0.20, 0.38, 0.66), hor = Color(0.94, 0.78, 0.58), sun_dir = Vector3(0.62, 0.36, 0.3), fog = 0.0015, clouds = 0.55, stars = 0.0,
		road = Color(0.16, 0.155, 0.15), wet = 0.4, ga = Color(0.42, 0.27, 0.09), gb = Color(0.33, 0.35, 0.11), rock = Color(0.36, 0.33, 0.29), peak_y = 999.0, trees = [["autumn", 1300], ["oak", 250], ["pine", 350]], rocks = 180, tunnels = 1, bridges = 2, rail = "metal", glow = 0.7},
	{id = "volcano", name = "Volcano Core", place = "Lava fields at dusk", seed = 7751, radius = 440.0, wiggle = 0.31, hill = 20.0, amp = 70.0, wall = 14.0, sea = true, night = 0.7, city = false, lamps = true,
		sun = Color(0.62, 0.28, 0.17), amb = Color(0.25, 0.19, 0.24), lamp = Color(1.0, 0.45, 0.14), top = Color(0.045, 0.03, 0.07), hor = Color(0.55, 0.16, 0.06), sun_dir = Vector3(-0.6, 0.35, 0.5), fog = 0.0017, clouds = 0.85, stars = 0.0,
		road = Color(0.10, 0.09, 0.095), wet = 0.45, ga = Color(0.10, 0.085, 0.085), gb = Color(0.15, 0.12, 0.11), rock = Color(0.17, 0.13, 0.12), peak_y = 999.0, lava = 1.0, trees = [["dead", 420]], rocks = 420, tunnels = 2, bridges = 3, rail = "neon", glow = 1.3},
	{id = "jungle", name = "Emerald Jungle", place = "Tropical river road", seed = 8863, radius = 430.0, wiggle = 0.36, hill = 15.0, amp = 50.0, wall = 0.0, sea = true, night = 0.0, city = false, lamps = false,
		sun = Color(1.0, 0.96, 0.76), amb = Color(0.38, 0.50, 0.50), lamp = Color(1.0, 0.8, 0.5), top = Color(0.14, 0.40, 0.72), hor = Color(0.72, 0.88, 0.84), sun_dir = Vector3(0.35, 0.72, 0.35), fog = 0.0018, clouds = 0.5, stars = 0.0,
		road = Color(0.15, 0.155, 0.15), wet = 0.7, ga = Color(0.10, 0.27, 0.06), gb = Color(0.20, 0.34, 0.09), rock = Color(0.32, 0.33, 0.27), peak_y = 999.0, trees = [["jungle", 1200], ["palm", 900]], rocks = 180, tunnels = 1, bridges = 3, rail = "wood", glow = 0.7},
]

## index 0..7 built-in; index >= 1000 means "random track", where the number itself is the seed.
static func get_map(i: int) -> Dictionary:
	if i < LIST.size():
		return LIST[maxi(i, 0)]
	var m: Dictionary = LIST[i % LIST.size()].duplicate(true)
	m.seed = i
	m.id = "random"
	m.name = "Random #%d" % i
	return m
