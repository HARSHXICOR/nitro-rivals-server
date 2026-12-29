class_name TrackGen
extends RefCounted
## Procedural centre line: a closed star-shaped loop with elevation, banking, tunnels, bridges, ramps and pickups.

static func generate(m: Dictionary) -> TrackData:
	var rng := RandomNumberGenerator.new()
	rng.seed = m.seed
	var t := TrackData.new()
	var am := []
	var ph := []
	var tot := 0.0
	for h in range(2, 8):
		var a := rng.randf_range(0.35, 1.0) / pow(h - 1.0, 0.62)
		am.append(a); ph.append(rng.randf() * TAU); tot += a
	var sx := rng.randf_range(1.05, 1.35)
	var amp: float = m.wiggle / tot * 1.9
	var pts := PackedVector2Array()
	var K := PackedFloat32Array()
	for attempt in 40:
		# dense polar curve -> resample at equal arc length
		var dense := PackedVector2Array()
		for i in 3000:
			var th := TAU * i / 3000.0
			var rr := 1.0
			for h in am.size():
				rr += amp * am[h] * cos((h + 2) * th + ph[h])
			dense.append(Vector2(sin(th) * sx, -cos(th)) * m.radius * maxf(rr, 0.25))
		var L := 0.0
		for i in 3000:
			L += dense[i].distance_to(dense[(i + 1) % 3000])
		var cnt := int(round(L / 80.0)) * 20 # whole 80 m chunks
		t.step = L / cnt
		t.length = L
		pts.clear()
		var acc := 0.0
		var nxt := 0.0
		for i in 3000:
			var a := dense[i]
			var b := dense[(i + 1) % 3000]
			var d := a.distance_to(b)
			while nxt < acc + d and pts.size() < cnt:
				pts.append(a.lerp(b, (nxt - acc) / d))
				nxt += t.step
			acc += d
		while pts.size() < cnt:
			pts.append(dense[0])
		K.resize(cnt)
		for i in cnt:
			var a := pts[(i - 2 + cnt) % cnt]
			var b := pts[i]
			var c := pts[(i + 2) % cnt]
			K[i] = (b - a).angle_to(c - b) / (2.0 * t.step)
		for q in 2:
			K = _smooth(K, 2)
		var mx := 0.0
		for v in K:
			mx = maxf(mx, absf(v))
		if mx < 1.0 / 62.0:
			break
		amp *= 0.94
	var n := pts.size()
	# elevation
	var y := PackedFloat32Array(); y.resize(n)
	var hp := []
	for h in 5:
		hp.append([rng.randf_range(0.4, 1.0) / (h + 1.0), rng.randf() * TAU])
	for i in n:
		var v := 0.0
		for h in 5:
			v += hp[h][0] * sin(TAU * (h + 1) * i / n + hp[h][1])
		y[i] = v * m.hill
	var lo := 1e9
	for v in y:
		lo = minf(lo, v)
	for i in n:
		y[i] += -lo + 9.0
	# banking + frames
	var bank := PackedFloat32Array(); bank.resize(n)
	for i in n:
		bank[i] = clampf(K[i] * 13.0, -0.16, 0.16)
	for q in 3:
		bank = _smooth(bank, 4)
	t.k = K
	for i in n:
		t.p.append(Vector3(pts[i].x, y[i], pts[i].y))
	for i in n:
		var tan := (t.p[(i + 1) % n] - t.p[(i - 1 + n) % n]).normalized()
		var right := tan.cross(Vector3.UP).normalized().rotated(tan, bank[i])
		t.r.append(right)
		t.u.append(right.cross(tan).normalized())
	t.shade.resize(n); t.shade.fill(1.0)
	t.tunnel.resize(n); t.tunnel.fill(0.0)
	t.bridge.resize(n); t.bridge.fill(0.0)
	# features on separate parts of the lap
	var used := PackedByteArray(); used.resize(n)
	for i in 30:
		used[i] = 1; used[n - 1 - i] = 1
	for q in m.tunnels:
		var ln := rng.randi_range(36, 56)
		var at := _find(rng, K, used, ln, 0.011)
		if at >= 0:
			for i in ln:
				t.tunnel[at + i] = 1.0
	for q in m.bridges:
		var ln := rng.randi_range(30, 46)
		var at := _find(rng, K, used, ln, 0.009)
		if at >= 0:
			for i in ln:
				t.bridge[at + i] = smoothstep(0.0, 7.0, minf(i, ln - 1 - i))
	var spins := [0, 1, 0, 2, 1]
	for q in 5:
		var at := _find(rng, K, used, 26, 0.0055)
		if at >= 0:
			var x: float = [-4.6, 0.0, 4.6][rng.randi() % 3]
			t.ramps.append({s = (at + 3) * t.step, x = x, len = 13.0, h = 2.3, hw = 3.1, spin = spins[q]})
	var s := 120.0
	while s < t.length - 60.0:
		var x := rng.randf_range(-5.5, 5.5)
		var on_ramp := false
		for q in t.ramps:
			if s > q.s - 30.0 and s < q.s + 90.0:
				on_ramp = true
		if not on_ramp:
			if rng.randf() < 0.24:
				t.pads.append(Vector2(s, clampf(x, -5.0, 5.0)))
			else:
				for j in 3:
					t.pickups.append(Vector2(s + j * 7.0, x))
		s += rng.randf_range(75.0, 125.0)
	return t

static func _smooth(a: PackedFloat32Array, w: int) -> PackedFloat32Array:
	var n := a.size()
	var o := PackedFloat32Array(); o.resize(n)
	for i in n:
		var v := 0.0
		for j in range(-w, w + 1):
			v += a[(i + j + n) % n]
		o[i] = v / (2 * w + 1)
	return o

static func _find(rng: RandomNumberGenerator, K: PackedFloat32Array, used: PackedByteArray, ln: int, max_k: float) -> int:
	var n := K.size()
	for attempt in 300:
		var a := rng.randi_range(30, n - 31 - ln)
		var ok := true
		for i in ln:
			if used[a + i] == 1 or absf(K[a + i]) > max_k:
				ok = false
				break
		if ok:
			for i in range(-3, ln + 3):
				used[clampi(a + i, 0, n - 1)] = 1
			return a
	return -1
