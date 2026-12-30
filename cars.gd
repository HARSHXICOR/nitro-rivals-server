class_name Cars
## Car roster. top = real-world top speed in km/h (shown in the garage); the 0..1 stats drive the arcade physics.

const LIST := [
	{id = "f80", maker = "Ferrari", name = "F80", cls = "S", top = 350, speed = 0.97, accel = 1.0, grip = 0.90, nitro = 0.80, col = Color(0.78, 0.02, 0.02)},
	{id = "valkyrie", maker = "Aston Martin", name = "Valkyrie", cls = "S", top = 355, speed = 1.0, accel = 0.95, grip = 1.0, nitro = 0.70, col = Color(0.02, 0.22, 0.16)},
	{id = "r8", maker = "Audi", name = "R8 V10", cls = "A", top = 330, speed = 0.86, accel = 0.85, grip = 0.85, nitro = 0.75, col = Color(0.75, 0.24, 0.02)},
	{id = "vantage", maker = "Aston Martin", name = "Vantage Roadster", cls = "A", top = 323, speed = 0.84, accel = 0.80, grip = 0.80, nitro = 0.80, col = Color(0.55, 0.58, 0.62)},
	{id = "db11", maker = "Aston Martin", name = "DB11", cls = "A", top = 322, speed = 0.85, accel = 0.74, grip = 0.74, nitro = 0.85, col = Color(0.42, 0.26, 0.05)},
	{id = "gt500", maker = "Ford", name = "Mustang Shelby GT500", cls = "A", top = 290, speed = 0.80, accel = 0.88, grip = 0.62, nitro = 1.0, col = Color(0.01, 0.10, 0.42)},
	{id = "taycan", maker = "Porsche", name = "Taycan Cross Turismo", cls = "A", top = 250, speed = 0.72, accel = 0.98, grip = 0.78, nitro = 0.90, col = Color(0.62, 0.64, 0.66)},
	{id = "m4", maker = "BMW", name = "M4 (F82)", cls = "B", top = 280, speed = 0.74, accel = 0.76, grip = 0.82, nitro = 0.85, col = Color(0.03, 0.22, 0.62)},
	{id = "wraith", maker = "Rolls-Royce", name = "Wraith", cls = "B", top = 250, speed = 0.72, accel = 0.62, grip = 0.52, nitro = 1.0, col = Color(0.20, 0.02, 0.05)},
	{id = "i7", maker = "BMW", name = "i7", cls = "B", top = 240, speed = 0.68, accel = 0.80, grip = 0.60, nitro = 0.95, col = Color(0.03, 0.04, 0.06)},
	{id = "evo6", maker = "Mitsubishi", name = "Lancer Evolution VI", cls = "C", top = 240, speed = 0.62, accel = 0.78, grip = 0.96, nitro = 0.85, col = Color(0.72, 0.03, 0.03)},
	{id = "m3e30", maker = "BMW", name = "M3 (E30)", cls = "C", top = 235, speed = 0.60, accel = 0.62, grip = 0.94, nitro = 0.90, col = Color(0.80, 0.80, 0.78)},
	{id = "civic", maker = "Honda", name = "Civic Type R", cls = "C", top = 225, speed = 0.57, accel = 0.60, grip = 1.0, nitro = 0.95, col = Color(0.80, 0.62, 0.02)},
	{id = "golf1", maker = "Volkswagen", name = "Golf Mk1", cls = "C", top = 185, speed = 0.52, accel = 0.55, grip = 0.98, nitro = 1.0, col = Color(0.12, 0.42, 0.24)},
	# reward cars (see Unlock); new cars go to the end, because apps and server name a car by its number
	{id = "revuelto", maker = "Lamborghini", name = "Revuelto", cls = "S", top = 350, speed = 0.98, accel = 1.0, grip = 0.94, nitro = 0.85, col = Color(0.80, 0.20, 0.01), lock = "races"},
	{id = "amggt", maker = "Mercedes-AMG", name = "GT", cls = "A", top = 304, speed = 0.86, accel = 0.88, grip = 0.86, nitro = 0.78, col = Color(0.0, 0.42, 0.55), lock = "days"},
]
const OLD := 14 ## how many cars the apps before the reward cars know
const PAINTS := [Color(0.78, 0.02, 0.02), Color(0.80, 0.22, 0.01), Color(0.82, 0.60, 0.02), Color(0.10, 0.45, 0.08), Color(0.02, 0.22, 0.16), Color(0.0, 0.42, 0.55), Color(0.02, 0.12, 0.55), Color(0.30, 0.04, 0.55), Color(0.80, 0.08, 0.35), Color(0.82, 0.83, 0.84), Color(0.30, 0.32, 0.34), Color(0.012, 0.012, 0.016)]

static func get_car(i: int) -> Dictionary:
	return LIST[posmod(i, LIST.size())]

## Car numbers from class S to C, as shown in the garage.
static func order() -> Array:
	var o := range(LIST.size())
	o.sort_custom(func(a: int, b: int) -> bool:
		var x := "SABC".find(LIST[a].cls); var y := "SABC".find(LIST[b].cls)
		return x < y if x != y else (a < b))
	return o

## Top speed in game units (m/s) without nitro.
static func vmax(i: int) -> float:
	return lerpf(62.0, 90.0, (get_car(i).speed - 0.5) * 2.0)

## One number for the menus, 0-1000.
static func rating(i: int) -> int:
	var c := get_car(i)
	return int(round((c.speed * 0.35 + c.accel * 0.25 + c.grip * 0.2 + c.nitro * 0.2) * 1000.0))

## Side view for the menus; UI.car_pic() paints it.
static func thumb(i: int) -> Texture2D:
	var t := AtlasTexture.new(); t.atlas = load("res://assets/ui/paint_%s.png" % get_car(i).id); t.region = Rect2(0, 0, 480, 220)
	return t

static func paint(car: int, c: int) -> Color:
	return PAINTS[c] if c >= 0 and c < PAINTS.size() else get_car(car).col

## Paint as a flat button colour: a little brighter than the raw value, as the lit car is.
static func swatch(car: int, c: int) -> Color:
	var p := paint(car, c); return Color(minf(p.r * 1.2, 1.0), minf(p.g * 1.2, 1.0), minf(p.b * 1.2, 1.0))

static func meta(id: String) -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string("res://assets/cars/%s.json" % id))
