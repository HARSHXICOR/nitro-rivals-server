class_name ServerCore
extends Node
## Room server. The same code runs
##   * headless on a VPS / container:  godot --headless --path . -- --server [--port=47777] [--ws-port=47780]
##   * inside a phone that taps "Host on Wi-Fi".
## ENet (UDP) and WebSocket clients can share a room. The server owns rooms, countdown clock, finishing times and takedown checks;
## each client simulates its own car, and RaceJudge checks every position before it counts or is relayed.

const PORT := 47777
const WS_PORT := 47780
const DISCOVERY := 47778
const MAX_ROOMS := 60
const MAX_PLAYERS := 8
const SESSION := 1800000 ## ms an unused session token stays valid
const HOLD := 45000 ## ms a dropped player's place in a running race is kept
const START := 8500 ## ms from everybody loaded to GO: the show on the starting grid (scripts/grid_cam.gd)
const SILENT := 6000 ## ms without a packet before a racing player counts as dropped
const BODY := 28 ## bytes per car state
const QUICK := 15000 ## ms a quick race waits for more players
const QUICK_CARS := 6 ## AI drivers fill a quick race up to this many
const NAMES := ["Blaze", "Viper", "Nova", "Ghost", "Raptor", "Storm", "Falcon", "Onyx"]

var peers: Array[MultiplayerPeer] = []
var clients := {}   ## key -> {name, car, color, room, bucket, seen}
var rooms := {}     ## code -> room
var sessions := {}  ## sha256(token) -> {id, exp}; the token itself is never stored
var tracks := {}    ## map -> TrackData, generated on a worker thread
var jobs := {}      ## map -> task id
var boxes := {}     ## map -> where the task puts its result
var crypto := Crypto.new()
var udp: UDPServer
var acc := 0.0
var slow := 0.0
var dnf := 30000 ## ms the others may still finish after the first player
var purge := 0.0
var rng := RandomNumberGenerator.new()

static func now() -> int:
	return Time.get_ticks_msec()

func start(port := PORT, ws_port := WS_PORT, enet := true, ws := true) -> Error:
	rng.randomize()
	if enet:
		var e := ENetMultiplayerPeer.new()
		var err := e.create_server(port, 200)
		if err != OK: return err
		peers.append(e)
	if ws:
		var w := WebSocketMultiplayerPeer.new()
		w.handshake_timeout = 15.0
		if w.create_server(ws_port) == OK: peers.append(w)
		elif not enet: return ERR_CANT_CREATE
	for i in peers.size():
		peers[i].peer_connected.connect(func(id: int) -> void:
			if peers[i] is WebSocketMultiplayerPeer: peers[i].get_peer(id).set_no_delay(true)
			_join_server(_key(i, id)))
		peers[i].peer_disconnected.connect(func(id: int) -> void: _drop(_key(i, id)))
	udp = UDPServer.new()
	if udp.listen(DISCOVERY) != OK: udp = null
	return OK

func stop() -> void:
	for p in peers: p.close()
	peers.clear()
	if udp: udp.stop()

func _exit_tree() -> void:
	for j in jobs.values(): WorkerThreadPool.wait_for_task_completion(j)

## Generates the track in the background so that running races are not held up. The judge needs its length and curves.
func want_track(m: int) -> void:
	if tracks.has(m) or jobs.has(m): return
	if tracks.size() > 40:
		for q in tracks.keys():
			if q >= 1000 and not rooms.values().any(func(r: Dictionary) -> bool: return r.map == q): tracks.erase(q)
	var box := []
	boxes[m] = box
	jobs[m] = WorkerThreadPool.add_task(func() -> void: box.append(TrackGen.generate(Maps.get_map(m))))

func _collect() -> void:
	for m in jobs.keys():
		if WorkerThreadPool.is_task_completed(jobs[m]):
			WorkerThreadPool.wait_for_task_completion(jobs[m])
			tracks[m] = boxes[m][0]; jobs.erase(m); boxes.erase(m)

# ---------------------------------------------------------------- sessions

func _issue(k: int) -> void:
	var token := crypto.generate_random_bytes(24).hex_encode()
	var c: Dictionary = clients[k]
	c.pid = crypto.generate_random_bytes(8).hex_encode()
	c.ses = token.sha256_text()
	sessions[c.ses] = {id = c.pid, exp = now() + SESSION}
	send(k, {t = "session", token = token})

func _session(k: int, token: String) -> void:
	var h := token.sha256_text()
	var s: Dictionary = sessions.get(h, {})
	if s.is_empty() or now() > int(s.exp): _issue(k); return
	clients[k].pid = s.id; clients[k].ses = h

func _key(i: int, id: int) -> int:
	return (i << 40) | id

func _send(key: int, bytes: PackedByteArray, reliable := true) -> void:
	var p := peers[key >> 40]
	if p.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED: return
	p.set_target_peer(key & 0xffffffff)
	p.transfer_mode = MultiplayerPeer.TRANSFER_MODE_RELIABLE if reliable else MultiplayerPeer.TRANSFER_MODE_UNRELIABLE
	p.put_packet(bytes)

func send(key: int, d: Dictionary) -> void:
	var b := PackedByteArray([0])
	b.append_array(JSON.stringify(d).to_utf8_buffer())
	_send(key, b)

func cast(r: Dictionary, d: Dictionary, except := -1) -> void:
	for k in r.players:
		if k != except: send(k, d)

func _join_server(key: int) -> void:
	clients[key] = {name = "Racer", car = 0, color = -1, cars = Cars.OLD, pid = "", ses = "", fid = "", room = "", bucket = 60.0, seen = now(), rtt = [], ping_at = 0, ping_n = 0}
	send(key, {t = "hi", id = str(key), v = 2, now = Time.get_unix_time_from_system()})

func _drop(key: int) -> void:
	if not clients.has(key): return
	_leave(key, true)
	clients.erase(key)

func _process(dt: float) -> void:
	for i in peers.size():
		var p := peers[i]
		p.poll()
		while p.get_available_packet_count() > 0:
			var id := p.get_packet_peer()
			var b := p.get_packet()
			var k := _key(i, id)
			if clients.has(k): _packet(k, b)
	if udp:
		udp.poll()
		while udp.is_connection_available():
			var c := udp.take_connection()
			if c.get_packet().get_string_from_utf8() == "NITRO?":
				c.put_packet(("NITRO!%d|%d|%s" % [PORT, clients.size(), ",".join(rooms.keys().slice(0, 5))]).to_utf8_buffer())
	acc += dt
	if acc >= 0.05:
		acc = fmod(acc, 0.05)
		for c in rooms: _relay(rooms[c])
	slow += dt
	if slow >= 0.25:
		for k in clients: clients[k].bucket = minf(clients[k].bucket + slow * 40.0, 80.0)
		purge += slow; slow = 0.0
		_collect()
		if purge > 20.0:
			purge = 0.0
			for k in clients:
				if sessions.has(clients[k].ses): sessions[clients[k].ses].exp = now() + SESSION
			for h in sessions.keys():
				if now() > int(sessions[h].exp): sessions.erase(h)
		for c in rooms.keys():
			var r: Dictionary = rooms[c]
			for pid in r.held.keys():
				if now() > int(r.held[pid].until):
					var sl: int = r.held[pid].slot
					r.held.erase(pid); _mark_gone(r, sl)
			if r.players.is_empty() and r.held.is_empty():
				if r.state != "lobby" or now() - int(r.t) > 120000: rooms.erase(c)
			else: _tick_room(r)
		for k in clients.keys(): # connection is dead but was never closed
			var racing: bool = rooms.get(clients[k].room, {}).get("state", "") == "race"
			if now() - int(clients[k].seen) > (SILENT if racing else 180000): _kick(k)
			elif rooms.has(clients[k].room) and now() - int(clients[k].ping_at) > (1000 if racing else 3000): _ping(k)

## The server measures the round trip itself. The number must come back, so a client can only ever make its delay look longer.
func _ping(k: int) -> void:
	var c: Dictionary = clients[k]
	c.ping_at = now(); c.ping_n = rng.randi_range(1, 0xffffff)
	send(k, {t = "sp", n = c.ping_n})

func _pong(k: int, n: int, r: Dictionary) -> void:
	var c: Dictionary = clients[k]
	if n == 0 or n != c.ping_n: return
	c.ping_n = 0
	c.rtt.append(now() - int(c.ping_at))
	if c.rtt.size() > 10: c.rtt.pop_front()
	if r.get("judge"): r.judge.set_rtt(_who(k), c.rtt)

func _who(k: int) -> String:
	return clients[k].pid if clients[k].pid != "" else str(k)

func _packet(k: int, b: PackedByteArray) -> void:
	if b.size() < 2 or b.size() > 4096: return
	clients[k].seen = now()
	if b[0] == 1:
		_state(k, b)
		return
	clients[k].bucket -= 1.0 # rate limit for control messages
	if clients[k].bucket < 0.0: return
	var d: Variant = JSON.parse_string(b.slice(1).get_string_from_utf8())
	if d is Dictionary: _msg(k, d)

func _kick(k: int) -> void:
	_drop(k)
	peers[k >> 40].disconnect_peer(k & 0xffffffff)

# ---------------------------------------------------------------- rooms

static func clean(s: Variant, n: int, fallback: String) -> String:
	var o := ""
	for ch in str(s).strip_edges():
		if ch.unicode_at(0) >= 32 and not ch in "<>[]{}\\": o += ch
	return o.left(n) if o.length() > 0 else fallback

func _msg(k: int, d: Dictionary) -> void:
	var c: Dictionary = clients[k]
	var r: Dictionary = rooms.get(c.room, {})
	match str(d.get("t", "")):
		"me":
			c.name = clean(d.get("name"), 14, "Racer")
			if int(d.get("sv", 0)) >= 2: # session tokens issued here; older apps send an id of their own
				if c.ses == "": _session(k, str(d.get("token", "")).left(64))
			else: c.pid = ("old:" + str(d.get("pid", "")).left(24)) if str(d.get("pid", "")) != "" else ""
			var fk := str(d.get("key", "")) # private to that phone; only its hash is ever passed on
			c.fid = ("friend:" + fk).sha256_text().left(16) if fk.length() >= 32 and fk.length() <= 64 else ""
			c.cars = clampi(int(d.get("cars", Cars.OLD)), Cars.OLD, Cars.LIST.size())
			c.car = clampi(int(d.get("car", 0)), 0, Cars.LIST.size() - 1)
			c.color = clampi(int(d.get("color", -1)), -1, Cars.PAINTS.size() - 1)
			if not r.is_empty() and r.state == "lobby":
				r.players[k].merge({name = c.name, car = c.car, color = c.color, fid = c.fid}, true)
				_push(r)
		"list":
			var out := []
			for q in rooms.values():
				if q.public and out.size() < 30:
					out.append({code = q.code, name = q.name, n = q.players.size(), max = q.max, map = q.map, laps = q.laps, state = q.state})
			send(k, {t = "rooms", rooms = out})
		"create":
			if rooms.size() >= MAX_ROOMS: send(k, {t = "err", m = "Server is full"}); return
			d.erase("quick"); _leave(k); _enter(k, _create(c, d))
		"quick": # join a quick race that is still waiting, or open one
			for q in rooms.values():
				if q.quick and q.state == "lobby" and not q.players.is_empty() and q.players.size() < q.max and not q.players.has(k):
					_leave(k); _enter(k, q, true); return
			if rooms.size() >= MAX_ROOMS: send(k, {t = "err", m = "Server is full"}); return
			_leave(k); _enter(k, _create(c, {name = "Quick race", map = rng.randi() % Maps.LIST.size(), laps = 1, quick = true}), true)
		"join":
			var q: Dictionary = rooms.get(str(d.get("code", "")).to_upper().strip_edges(), {})
			if q.is_empty(): send(k, {t = "err", m = "Room not found"})
			elif q.state != "lobby": send(k, {t = "err", m = "That race has already started"})
			elif q.players.size() >= q.max: send(k, {t = "err", m = "Room is full"})
			else:
				_leave(k); _enter(k, q, bool(d.get("ready", false)))
		"leave":
			_leave(k)
			if c.ses != "": sessions.erase(c.ses); _issue(k) # the old token is worthless from now on
		"sp": _pong(k, int(d.get("n", 0)), r)
		"rejoin":
			var q: Dictionary = rooms.get(str(d.get("code", "")), {})
			if q.is_empty(): send(k, {t = "err", m = "That race is over"})
			else: _rejoin(k, q, bool(d.get("fresh", false)))
		"ready":
			if not r.is_empty() and r.state == "lobby":
				r.players[k].ready = bool(d.get("on", false))
				if not r.players[k].ready: r.players[k].again = false
				_push(r); _vote(r)
		"again": # wants a rematch
			if not r.is_empty() and r.state == "lobby":
				r.players[k].ready = true; r.players[k].again = true; _push(r); _vote(r)
		"opts":
			if not r.is_empty() and r.host == k and r.state == "lobby" and not r.quick:
				r.map = _map(d.get("map", r.map)); r.laps = clampi(int(d.get("laps", r.laps)), 1, 5); r.bots = clampi(int(d.get("bots", r.bots)), 0, 7); want_track(r.map); _push(r)
		"start":
			if not r.is_empty() and r.host == k and r.state == "lobby":
				for q in r.players:
					if q != k and not r.players[q].ready: send(k, {t = "err", m = "Waiting for players to be ready"}); return
				_start(r)
		"loaded":
			if not r.is_empty() and r.state == "loading": r.players[k].loaded = true; _check_loaded(r)
		"finish": pass # sent by older apps; only the judge decides who finished
		"hit": if not r.is_empty(): _hit(r, k, int(d.get("by", -1)), int(d.get("slot", -1)))
		"emote": if not r.is_empty(): cast(r, {t = "emote", name = c.name, e = clampi(int(d.get("e", 0)), 0, 5)})
		"ping": send(k, {t = "pong", c = int(d.get("c", 0)), s = now()})

func _create(c: Dictionary, d: Dictionary) -> Dictionary:
	var code := ""
	while code == "" or rooms.has(code):
		code = ""
		for i in 4: code += "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"[rng.randi() % 32]
	var q := {code = code, name = clean(d.get("name"), 20, c.name + "'s room"), host = 0, players = {}, map = _map(d.get("map", 0)), laps = clampi(int(d.get("laps", 2)), 1, 5), bots = clampi(int(d.get("bots", 0)), 0, 7), max = clampi(int(d.get("max", 8)), 2, MAX_PLAYERS), public = bool(d.get("public", true)), state = "lobby", go = 0, t = now(), states = {}, slots = [], results = [], held = {}, last = [], quick = bool(d.get("quick", false)), at = 0}
	rooms[code] = q; want_track(q.map)
	return q

func _map(v: Variant) -> int:
	var i := int(v)
	return i if i >= 0 and i < Maps.LIST.size() else clampi(i, 1000, 999999)

func _enter(k: int, r: Dictionary, ready := false) -> void:
	var c: Dictionary = clients[k]
	for q in r.players.keys(): # same phone coming back on a new connection
		if q != k and c.pid != "" and clients[q].pid == c.pid:
			if r.host == q: r.host = k
			r.players.erase(q); clients[q].room = ""
			_kick(q)
	if r.players.is_empty(): r.host = k
	c.room = r.code
	r.players[k] = {name = c.name, car = c.car, color = c.color, fid = c.fid, ready = ready, again = false, loaded = false, slot = -1}
	_push(r)

func _leave(k: int, dropped := false) -> void:
	var c: Dictionary = clients[k]
	var r: Dictionary = rooms.get(c.room, {})
	c.room = ""
	if r.is_empty(): return
	var slot: int = r.players[k].slot
	if dropped and slot >= 0 and c.pid != "" and r.state in ["race", "loading"]: # keep the place for a while
		r.held[c.pid] = {slot = slot, until = now() + HOLD, p = r.players[k]}
		var alone: bool = r.players.size() == 1
		r.players.erase(k); r.states.erase(slot)
		if alone: return
		if r.host == k: r.host = r.players.keys()[0]
		cast(r, {t = "away", slot = slot, on = true})
		if r.state == "loading": _check_loaded(r)
		_push(r)
		return
	r.players.erase(k)
	if r.players.is_empty():
		if dropped and r.state == "lobby": r.t = now() # keep the code alive while the host reconnects
		elif r.held.is_empty(): rooms.erase(r.code)
		return
	if r.host == k: r.host = r.players.keys()[0] # the new host also takes over the bots
	if r.state != "lobby" and slot >= 0: _mark_gone(r, slot)
	_push(r); _vote(r, true)

func _mark_gone(r: Dictionary, slot: int) -> void:
	r.states.erase(slot)
	for s in r.slots:
		if s.slot == slot: s.gone = true
	if r.players.is_empty(): return
	cast(r, {t = "gone", slot = slot})
	if r.state == "loading": _check_loaded(r)
	elif r.state == "race" and r.first > 0: _maybe_end(r)

## A player whose connection died mid-race is back on a new connection.
## fresh = the app itself was restarted and needs the whole race description again.
func _rejoin(k: int, r: Dictionary, fresh := false) -> void:
	var c: Dictionary = clients[k]
	if c.pid == "": return
	for q in r.players.keys(): # the old connection has not timed out yet
		if q != k and clients[q].pid == c.pid: _kick(q)
	var h: Dictionary = r.held.get(c.pid, {})
	if h.is_empty():
		if r.state != "lobby": send(k, {t = "err", m = "You were away too long"}); return
		_leave(k); _enter(k, r) # the race ended meanwhile
		if not r.last.is_empty(): send(k, {t = "results", list = r.last})
		return
	r.held.erase(c.pid)
	c.room = r.code
	h.p.loaded = false
	r.players[k] = h.p
	if r.players.size() == 1: r.host = k
	_slot(r, h.slot).id = str(k)
	var away := []
	for q in r.held.values(): away.append(q.slot)
	if fresh: send(k, {t = "load", map = r.map, laps = r.laps, slots = r.slots})
	var cars := {} # last position the judge accepted; the client sends what it drove since then, or restarts from here
	if r.get("judge"):
		for i in r.judge.cars: cars[str(i)] = {d = r.judge.cars[i].d, x = r.judge.cars[i].x, t = r.judge.cars[i].t}
	send(k, {t = "back", cars = cars, at = r.go if r.state == "race" else 0, host = r.host == k, away = away,
		done = r.results.map(func(e: Dictionary) -> Dictionary: return {slot = e.slot, time = e.time}),
		gone = r.slots.filter(func(s: Dictionary) -> bool: return s.gone).map(func(s: Dictionary) -> int: return s.slot)})
	cast(r, {t = "away", slot = h.slot, on = false}, k)
	_push(r)

## Starts the rematch once someone asked for one and everybody still here is ready.
func _vote(r: Dictionary, left := false) -> void:
	var ps: Array = r.players.values()
	if r.state != "lobby" or not ps.any(func(p: Dictionary) -> bool: return p.again): return
	if ps.size() == 1 and (r.bots == 0 or left): return # the others went away: do not start without asking
	if ps.all(func(p: Dictionary) -> bool: return p.ready): _start(r)

## Quick races start by themselves. Whoever is not ready by then (still reading the last results) loses the seat.
func _tick_quick(r: Dictionary) -> void:
	var ps: Array = r.players.values()
	if not ps.any(func(p: Dictionary) -> bool: return p.ready):
		if r.at > 0: r.at = 0; _push(r)
	elif r.at == 0: r.at = now() + QUICK; _push(r)
	elif now() > r.at or (ps.size() == r.max and ps.all(func(p: Dictionary) -> bool: return p.ready)):
		for k in r.players.keys():
			if not r.players[k].ready: send(k, {t = "out", m = "The next race started without you"}); _leave(k, false)
		if r.state == "lobby": _start(r)

func _push(r: Dictionary) -> void:
	if r.quick and r.state == "lobby": r.bots = maxi(QUICK_CARS - r.players.size(), 0)
	var pl := []
	for k in r.players:
		var p: Dictionary = r.players[k]
		pl.append({id = str(k), name = p.name, car = p.car, color = p.color, fid = p.fid, ready = p.ready, again = p.again, host = k == r.host})
	cast(r, {t = "room", code = r.code, name = r.name, players = pl, map = r.map, laps = r.laps, bots = r.bots, max = r.max, state = r.state, quick = r.quick, public = r.public, wait = maxi(r.at - now(), 0) if r.at > 0 else -1})

func _start(r: Dictionary) -> void:
	r.slots = []; r.states = {}; r.results = []; r.dist = {}; r.held = {}
	var s := 0
	for k in r.players:
		var p: Dictionary = r.players[k]
		p.loaded = false; p.again = false; p.slot = s
		r.slots.append({slot = s, id = str(k), name = p.name, car = p.car, color = p.color, fid = p.fid, bot = false, gone = false, done = false})
		s += 1
	var known: int = r.players.keys().map(func(k: int) -> int: return clients[k].cars).min() # bots are driven by an app, so all must know the car
	for i in mini(r.bots, MAX_PLAYERS - s):
		r.slots.append({slot = s, id = "", name = NAMES[i], car = rng.randi() % known, color = rng.randi() % Cars.PAINTS.size(), bot = true, gone = false, done = false})
		s += 1
	r.state = "loading"; r.at = 0; r.t = now(); r.judge = null; want_track(r.map)
	cast(r, {t = "load", map = r.map, laps = r.laps, slots = r.slots})
	_push(r)

func _check_loaded(r: Dictionary) -> void:
	for k in r.players:
		if not r.players[k].loaded: return
	_go(r)

func _go(r: Dictionary) -> void:
	if not tracks.has(r.map): return # still being generated; _tick_room asks again
	r.judge = RaceJudge.new()
	r.judge.setup(tracks[r.map], r.laps, r.slots)
	for k in r.players: r.judge.set_rtt(_who(k), clients[k].rtt)
	r.state = "race"; r.go = now() + START; r.first = 0
	cast(r, {t = "go", at = r.go})

func _tick_room(r: Dictionary) -> void:
	if r.state == "lobby" and r.quick: _tick_quick(r)
	elif r.state == "loading":
		if now() - r.t > 60000: _go(r)
		elif not r.players.is_empty(): _check_loaded(r)
	elif r.state == "race" and r.first > 0 and now() - r.first > dnf: _end(r)

func _slot(r: Dictionary, i: int) -> Dictionary:
	for s in r.slots:
		if s.slot == i: return s
	return {}

func _owns(r: Dictionary, k: int, s: Dictionary) -> bool:
	return not s.is_empty() and (s.id == str(k) or (s.bot and r.host == k))

## The judge saw this car cross the line.
func _finish(r: Dictionary, slot: int, tm: int) -> void:
	var s := _slot(r, slot)
	if s.is_empty() or s.done: return
	s.done = true
	print("race %s slot %d finished %d, seen %d ms later" % [r.code, slot, tm, now() - int(r.go) - tm])
	r.results.append({slot = slot, name = s.name, car = s.car, time = tm, bot = s.bot})
	cast(r, {t = "fin", slot = slot, time = tm, pos = 1 + r.results.filter(func(e: Dictionary) -> bool: return e.time < tm).size()})
	if not s.bot and r.first == 0: r.first = now()
	_maybe_end(r)

func _maybe_end(r: Dictionary) -> void:
	for q in r.slots:
		if not q.bot and not q.gone and not q.done: return
	_end(r)

func _end(r: Dictionary) -> void:
	r.results.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.time < b.time)
	var rest: Array = r.slots.filter(func(s: Dictionary) -> bool: return not s.done and not s.gone)
	rest.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return r.dist.get(a.slot, 0.0) > r.dist.get(b.slot, 0.0))
	for s in rest: r.results.append({slot = s.slot, name = s.name, car = s.car, time = 0, bot = s.bot})
	for i in r.judge.cars:
		var q: Dictionary = r.judge.cars[i]
		if q.bad > 0: print("race %s slot %d refused %s" % [r.code, i, q.why])
	r.state = "lobby"; r.last = r.results; r.held = {}; r.t = now()
	for k in r.players: r.players[k].ready = false; r.players[k].again = false
	cast(r, {t = "results", list = r.results})
	_push(r)

func _hit(r: Dictionary, k: int, by: int, slot: int) -> void:
	var a := _slot(r, by)
	var v := _slot(r, slot)
	if r.state != "race" or not _owns(r, k, a) or v.is_empty() or by == slot: return
	if absf(r.dist.get(by, 0.0) - r.dist.get(slot, 9999.0)) > 25.0: return # must actually be close
	cast(r, {t = "ko", by = by, slot = slot})

# ---------------------------------------------------------------- car states (binary, 20 Hz)

func _state(k: int, b: PackedByteArray) -> void:
	var r: Dictionary = rooms.get(clients[k].room, {})
	if r.is_empty() or r.state != "race" or b.size() != 2 + b[1] * BODY: return
	var id := _who(k)
	var at: int = now() - int(r.go)
	if at < 0: return
	r.judge.heard(id, at)
	for i in b[1]:
		if r.state != "race": return
		var o := 2 + i * BODY
		var s := _slot(r, b[o])
		if not _owns(r, k, s): continue
		var d := b.decode_float(o + 5)
		var x := b.decode_float(o + 9)
		if r.judge.sample(s.slot, id, b.decode_u32(o + 1), d, x, b.decode_half(o + 17), at) != "": continue
		r.dist[s.slot] = d
		r.states[s.slot] = b.slice(o, o + BODY)
		if not s.done and r.judge.cars[s.slot].fin > 0: _finish(r, s.slot, r.judge.cars[s.slot].fin)

func _relay(r: Dictionary) -> void:
	if r.states.is_empty(): return
	if r.state != "race": r.states = {}; return
	for k in r.players:
		var n := 0
		var body := PackedByteArray()
		for s in r.states:
			if _owns(r, k, _slot(r, s)): continue
			body.append_array(r.states[s]); n += 1
		if n > 0:
			var h := PackedByteArray([1, n]); h.append_array(body)
			_send(k, h, false)
	r.states = {}
