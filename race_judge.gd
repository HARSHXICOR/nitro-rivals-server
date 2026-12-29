class_name RaceJudge
extends RefCounted
## Decides, on the server, how far every car has really driven and when it crossed the line.
## Clients only send position samples (20 Hz). Each one must fit what that car can physically do since the last accepted
## sample; the finish is the interpolated moment between two accepted samples, moved to server time.
## A client's own "I finished" message has no effect.

const SECTORS := 8            ## checkpoints per lap
const FUTURE := 250           ## ms a client's race clock may run ahead of the server
const LEAD := 9.0             ## metres of frame jitter tolerated in total (not per sample)
const AVG := 1.25             ## best possible average speed over a race, x the car's top speed
const BURST := 1.51           ## shockwave (1.30) x boost pad (1.15), plus rounding
const GAP := 500              ## ms between samples that counts as silence
const LONG := 1.25            ## speed allowed through silence, x top speed
const REFUSED := 0.9          ## speed credited while samples are being refused
const SHOVE := 40.0           ## extra m/s after contact with a faster car
const MAX_ONEWAY := 150       ## ms; a client cannot claim a slower line than this
const MARGIN := 100           ## ms of jitter accepted on top of the measured one-way delay
const UNSEEN := 12000         ## ms of silence per race that may be driven at LONG; the rest counts as REFUSED

var track: TrackData
var goal := 0.0
var cars := {}    ## slot -> state
var clocks := {}  ## client -> latency estimate

func setup(t: TrackData, laps: int, slots: Array) -> void:
	track = t
	goal = t.length * laps
	for s: Dictionary in slots:
		var top := Cars.vmax(int(s.car)) * (1.08 if s.bot else 1.0) # bots get a small catch-up boost
		cars[int(s.slot)] = {d = -9.0 - 7.5 * int(s.slot), x = 0.0, v = 0.0, t = 0, seen = 0, top = top, lead = 0.0, room = 0.0, refused = false, shoved = 0, sector = -1, unseen = 0, fin = 0, bad = 0, why = {}}

# ---------------------------------------------------------------- latency

func clock(id: String) -> Dictionary:
	if not clocks.has(id): clocks[id] = {rtt = [], lag = [], last = 0, stall_from = 0, stall_to = 0}
	return clocks[id]

## All recent round trips of a client, measured by the server.
func set_rtt(id: String, list: Array) -> void:
	if not list.is_empty(): clock(id).rtt = list.duplicate()

## Round trip of a ping the server itself sent.
func ping(id: String, ms: int) -> void:
	var c := clock(id)
	c.rtt.append(ms)
	if c.rtt.size() > 10: c.rtt.pop_front()

func one_way(id: String) -> float:
	var c := clock(id)
	return minf(float(c.rtt.min()) * 0.5, MAX_ONEWAY) if c.rtt.size() > 0 else 30.0

## Any packet from this client reached the server at race time `now`. Silence is remembered: it is the only thing that
## makes a late sample believable.
func heard(id: String, now: int) -> void:
	var c := clock(id)
	if now - c.last > 200: c.stall_from = c.last; c.stall_to = now
	c.last = now

## Client race time -> server race time. Uses the client's clock only for spacing: the fastest recent sample is assumed to
## have taken exactly the measured one-way delay.
func _official(c: Dictionary, one: float, t: float, now: int) -> int:
	var lag: float = c.lag.min() if c.lag.size() > 0 else one
	var o := minf(t + lag - one, now)
	var cap := one + MARGIN
	if now - o > cap and not (now - c.stall_to < 3000 and o >= c.stall_from - cap): o = now - cap
	return int(round(o))

# ---------------------------------------------------------------- samples

## Returns "" when the sample is accepted, otherwise why it was refused. now = server race clock (ms).
func sample(slot: int, id: String, t: int, d: float, x: float, v: float, now: int) -> String:
	var c: Dictionary = cars.get(slot, {})
	if c.is_empty(): return "slot"
	var why := _check(c, t, d, x, v, now)
	if why != "":
		if why != "old": c.refused = true; c.bad += 1; c.why[why] = c.why.get(why, 0) + 1
		return why
	var k := clock(id)
	if now - k.stall_to > 1000 or now - t < 500: # live samples only; a backlog says nothing about latency
		k.lag.append(float(now - t))
		if k.lag.size() > 40: k.lag.pop_front()
	var dt: int = t - c.t
	if c.fin == 0 and d >= goal and c.d < goal:
		var f: float = (goal - c.d) / maxf(d - c.d, 0.001)
		c.fin = maxi(int(_official(k, one_way(id), t, now) - dt * (1.0 - f)), 1)
	c.refused = false
	for o: Dictionary in cars.values(): # another car close by may push this one beyond its own top speed
		if not is_same(o, c) and absf(fposmod(o.d - d + track.length * 0.5, track.length) - track.length * 0.5) < 25.0: c.shoved = t + 3000
	c.sector = maxi(c.sector, int(floorf(d / (track.length / SECTORS))))
	c.d = d; c.x = x; c.v = v; c.t = t
	return ""

func _check(c: Dictionary, t: int, d: float, x: float, v: float, now: int) -> String:
	if not (is_finite(d) and is_finite(x) and is_finite(v)) or absf(x) > 12.0 or v < -1.0: return "values"
	if t <= c.seen: return "old"
	if t > now + FUTURE: return "clock"
	var ms: int = t - c.seen
	c.seen = t
	# distance this car may have gained since its last accepted sample
	if ms > GAP: # silence
		var free := mini(ms, maxi(UNSEEN - c.unseen, 0))
		c.unseen += ms
		c.room += c.top * (LONG * free + REFUSED * (ms - free)) * 0.001
	elif c.refused: c.room += c.top * REFUSED * ms * 0.001 # refused samples earn time slowly, so insisting never pays
	else: # it must match the reported speed; the inside of a corner is shorter than the centre line
		var bend := maxf(1.0, maxf(1.0 / maxf(1.0 - track.curv(c.d) * c.x, 0.3), 1.0 / maxf(1.0 - track.curv(d) * x, 0.3)))
		c.room += maxf(c.v, minf(v, c.top * BURST)) * bend * 1.02 * ms * 0.001
	if v > c.top * BURST + 1.0 + (SHOVE if t < c.shoved else 0.0): return "speed"
	if d > c.top * AVG * t * 0.001 + 40.0: return "average" # faster than any car could have got here
	var lead: float = c.lead + d - c.d - c.room
	if lead > LEAD: return "jump"
	# checkpoints come in order; more than one at once only after silence
	if int(floorf(d / (track.length / SECTORS))) > c.sector + 1 and ms <= GAP and not c.refused: return "checkpoint"
	c.lead = maxf(lead, 0.0); c.room = 0.0
	return ""
