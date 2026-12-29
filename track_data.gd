class_name TrackData
extends Resource
## Centre line of a closed track plus gameplay features. Cars live in track space: s (along), x (right), y (above road).

const HW := 9.0 ## half road width

@export var length := 0.0
@export var step := 4.0
@export var p: PackedVector3Array
@export var r: PackedVector3Array
@export var u: PackedVector3Array
@export var k: PackedFloat32Array ## curvature, + = right turn
@export var shade: PackedFloat32Array ## baked light for the cars, 0..1
@export var tunnel: PackedFloat32Array
@export var bridge: PackedFloat32Array
@export var ramps: Array ## {s, x, len, h, hw, spin}
@export var pickups: PackedVector2Array ## (s, x)
@export var pads: PackedVector2Array ## boost pads (s, x)
@export var scene: PackedScene
@export var stats: Dictionary
var live: Node3D ## set instead of `scene` for tracks generated at runtime

func make_world() -> Node3D:
	if live:
		var w := live
		live = null
		return w
	return scene.instantiate()

func n() -> int:
	return p.size()

func wrap_s(s: float) -> float:
	return fposmod(s, length)

func curv(s: float) -> float:
	var f := fposmod(s, length) / step
	var i := int(f) % n()
	return lerpf(k[i], k[(i + 1) % n()], f - floorf(f))

func shade_at(s: float) -> float:
	var f := fposmod(s, length) / step
	var i := int(f) % n()
	return lerpf(shade[i], shade[(i + 1) % n()], f - floorf(f))

func in_tunnel(s: float) -> bool:
	return tunnel[int(fposmod(s, length) / step) % n()] > 0.5

## Road frame: basis.x = right, basis.y = up, -basis.z = forward.
func frame(s: float) -> Transform3D:
	var f := fposmod(s, length) / step
	var i := int(f) % n()
	var j := (i + 1) % n()
	var t := f - floorf(f)
	var a := p[(i - 1 + n()) % n()]
	var d := p[(j + 1) % n()]
	var pos := p[i].cubic_interpolate(p[j], a, d, t)
	var rr := r[i].lerp(r[j], t).normalized()
	var bk := rr.cross(u[i].lerp(u[j], t)).normalized()
	return Transform3D(Basis(rr, bk.cross(rr), bk), pos)

## Ramp surface height at (s, x), or 0 on plain road.
func ramp_height(s: float, x: float) -> float:
	for q in ramps:
		var d := fposmod(s - q.s, length)
		if d < q.len and absf(x - q.x) < q.hw:
			return d / q.len * q.h
	return 0.0
