class_name ServerCore
extends Node
## Room server. The same code runs
##   * headless on a VPS / container:  godot --headless --path . -- --server [--port=47777] [--ws-port=47780]
##   * inside a phone that taps "Host on Wi-Fi".
## ENet (UDP) and WebSocket clients can share a room. The server owns rooms, countdown clock, finish order and takedown checks;
## each client simulates its own car, and the server validates ownership and plausibility before relaying.

const PORT := 47777
const WS_PORT := 47780
const DISCOVERY := 47778
const MAX_ROOMS := 60
const MAX_PLAYERS := 8
const HOLD := 20000 ## ms a dropped player's place in a running race is kept
const SILENT := 6000 ## ms without a packet before a racing player counts as dropped
const BODY := 28 ## bytes per car state
const MAX_V := 135.0
const NAMES := ["Blaze", "Viper", "Nova", "Ghost", "Raptor", "Storm", "Falcon", "Onyx"]

var peers: Array[MultiplayerPeer] = []
var clients := {}   ## key -> {name, car, color, room, bucket, seen}
var rooms := {}     ## code -> room
var udp: UDPServer
var acc := 0.0
var slow := 0.0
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
	clients[key] = {name = "Racer", car = 0, color = -1, pid = "", room = "", bucket = 60.0, seen = now()}
	send(key, {t = "hi", id = str(key), v = 1})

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
		slow = 0.0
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
			c.pid = str(d.get("pid", "")).left(24)
			c.car = clampi(int(d.get("car", 0)), 0, Cars.LIST.size() - 1)
			c.color = clampi(int(d.get("color", -1)), -1, Cars.PAINTS.size() - 1)
			if not r.is_empty() and r.state == "lobby":
				r.players[k].merge({name = c.name, car = c.car, color = c.color}, true)
				_push(r)
		"list":
			var out := []
			for q in rooms.values():
				if q.public and out.size() < 30:
					out.append({code = q.code, name = q.name, n = q.players.size(), max = q.max, map = q.map, laps = q.laps, state = q.state})
			send(k, {t = "rooms", rooms = out})
		"create":
			if rooms.size() >= MAX_ROOMS: send(k, {t = "err", m = "Server is full"}); return
			_leave(k)
			var code := ""
			while code == "" or rooms.has(code):
				code = ""
				for i in 4: code += "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"[rng.randi() % 32]
			var q := {code = code, name = clean(d.get("name"), 20, c.name + "'s room"), host = k, players = {}, map = _map(d.get("map", 0)), laps = clampi(int(d.get("laps", 2)), 1, 5), bots = clampi(int(d.get("bots", 0)), 0, 7), max = clampi(int(d.get("max", 8)), 2, MAX_PLAYERS), public = bool(d.get("public", true)), state = "lobby", go = 0, t = now(), states = {}, slots = [], results = [], held = {}, last = []}
			rooms[code] = q
			_enter(k, q)
		"join":
			var q: Dictionary = rooms.get(str(d.get("code", "")).to_upper().strip_edges(), {})
			if q.is_empty(): send(k, {t = "err", m = "Room not found"})
			elif q.state != "lobby": send(k, {t = "err", m = "That race has already started"})
			elif q.players.size() >= q.max: send(k, {t = "err", m = "Room is full"})
			else:
				_leave(k); _enter(k, q)
		"leave": _leave(k)
		"rejoin":
			var q: Dictionary = rooms.get(str(d.get("code", "")), {})
			if q.is_empty(): send(k, {t = "err", m = "That race is over"})
			else: _rejoin(k, q)
		"ready":
			if not r.is_empty() and r.state == "lobby":
				r.players[k].ready = bool(d.get("on", false)); _push(r)
		"opts":
			if not r.is_empty() and r.host == k and r.state == "lobby":
				r.map = _map(d.get("map", r.map)); r.laps = clampi(int(d.get("laps", r.laps)), 1, 5); r.bots = clampi(int(d.get("bots", r.bots)), 0, 7); _push(r)
		"start":
			if not r.is_empty() and r.host == k and r.state == "lobby":
				for q in r.players:
					if q != k and not r.players[q].ready: send(k, {t = "err", m = "Waiting for players to be ready"}); return
				_start(r)
		"loaded":
			if not r.is_empty() and r.state == "loading": r.players[k].loaded = true; _check_loaded(r)
		"finish": if not r.is_empty(): _finish(r, k, int(d.get("slot", -1)), int(d.get("ms", 0)))
		"hit": if not r.is_empty(): _hit(r, k, int(d.get("by", -1)), int(d.get("slot", -1)))
		"emote": if not r.is_empty(): cast(r, {t = "emote", name = c.name, e = clampi(int(d.get("e", 0)), 0, 5)})
		"ping": send(k, {t = "pong", c = int(d.get("c", 0)), s = now()})

func _map(v: Variant) -> int:
	var i := int(v)
	return i if i >= 0 and i < Maps.LIST.size() else clampi(i, 1000, 999999)

func _enter(k: int, r: Dictionary) -> void:
	var c: Dictionary = clients[k]
	for q in r.players.keys(): # same phone coming back on a new connection
		if q != k and c.pid != "" and clients[q].pid == c.pid:
			if r.host == q: r.host = k
			r.players.erase(q); clients[q].room = ""
			_kick(q)
	if r.players.is_empty(): r.host = k
	c.room = r.code
	r.players[k] = {name = c.name, car = c.car, color = c.color, ready = false, loaded = false, slot = -1}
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
		for s in r.slots:
			if s.slot == slot or (alone and s.bot): s.lost = maxi(now() - int(r.go), 1)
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
	_push(r)

func _mark_gone(r: Dictionary, slot: int) -> void:
	r.states.erase(slot)
	for s in r.slots:
		if s.slot == slot: s.gone = true
	if r.players.is_empty(): return
	cast(r, {t = "gone", slot = slot})
	if r.state == "loading": _check_loaded(r)
	elif r.state == "race" and r.first > 0: _maybe_end(r)

## A player whose connection died mid-race is back on a new connection.
func _rejoin(k: int, r: Dictionary) -> void:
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
	send(k, {t = "back", at = r.go if r.state == "race" else 0, host = r.host == k, away = away,
		done = r.results.map(func(e: Dictionary) -> Dictionary: return {slot = e.slot, time = e.time}),
		gone = r.slots.filter(func(s: Dictionary) -> bool: return s.gone).map(func(s: Dictionary) -> int: return s.slot)})
	cast(r, {t = "away", slot = h.slot, on = false}, k)
	_push(r)

func _push(r: Dictionary) -> void:
	var pl := []
	for k in r.players:
		var p: Dictionary = r.players[k]
		pl.append({id = str(k), name = p.name, car = p.car, color = p.color, ready = p.ready, host = k == r.host})
	cast(r, {t = "room", code = r.code, name = r.name, players = pl, map = r.map, laps = r.laps, bots = r.bots, max = r.max, state = r.state})

func _start(r: Dictionary) -> void:
	r.slots = []; r.states = {}; r.results = []; r.dist = {}; r.at = {}; r.held = {}
	var s := 0
	for k in r.players:
		var p: Dictionary = r.players[k]
		p.loaded = false; p.slot = s
		r.slots.append({slot = s, id = str(k), name = p.name, car = p.car, color = p.color, bot = false, gone = false, done = false})
		s += 1
	for i in mini(r.bots, MAX_PLAYERS - s):
		r.slots.append({slot = s, id = "", name = NAMES[i], car = rng.randi() % Cars.LIST.size(), color = rng.randi() % Cars.PAINTS.size(), bot = true, gone = false, done = false})
		s += 1
	r.state = "loading"; r.t = now()
	cast(r, {t = "load", map = r.map, laps = r.laps, slots = r.slots})
	_push(r)

func _check_loaded(r: Dictionary) -> void:
	for k in r.players:
		if not r.players[k].loaded: return
	_go(r)

func _go(r: Dictionary) -> void:
	r.state = "race"; r.go = now() + 4000; r.first = 0
	cast(r, {t = "go", at = r.go})

func _tick_room(r: Dictionary) -> void:
	if r.state == "loading" and now() - r.t > 60000: _go(r)
	elif r.state == "race" and r.first > 0 and now() - r.first > 30000: _end(r)

func _slot(r: Dictionary, i: int) -> Dictionary:
	for s in r.slots:
		if s.slot == i: return s
	return {}

func _owns(r: Dictionary, k: int, s: Dictionary) -> bool:
	return not s.is_empty() and (s.id == str(k) or (s.bot and r.host == k))

func _finish(r: Dictionary, k: int, slot: int, claimed := 0) -> void:
	var s := _slot(r, slot)
	if r.state != "race" or not _owns(r, k, s) or s.done: return
	var tm: int = now() - int(r.go)
	if s.get("lost", 0) > 0 and claimed >= s.lost and claimed < tm: tm = claimed # crossed the line while offline
	if tm < 15000: return # nobody can finish that fast
	s.done = true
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
	r.state = "lobby"; r.last = r.results; r.held = {}; r.t = now()
	for k in r.players: r.players[k].ready = false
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
	for i in b[1]:
		var o := 2 + i * BODY
		var s := _slot(r, b[o])
		if not _owns(r, k, s): continue
		var d := b.decode_float(o + 5)
		var x := b.decode_float(o + 9)
		var v := b.decode_half(o + 17)
		if not is_finite(d) or not is_finite(x) or absf(x) > 12.0 or absf(v) > MAX_V: continue
		var gap: float = (now() - int(r.at.get(s.slot, now()))) * 0.001
		if r.dist.has(s.slot) and d - r.dist[s.slot] > 90.0 + MAX_V * gap: continue # teleport
		r.dist[s.slot] = d; r.at[s.slot] = now()
		r.states[s.slot] = b.slice(o, o + BODY)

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
