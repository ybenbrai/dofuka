extends Node3D
## Client: input, camera, effects and networking. When hosting, it also ticks the simulation.

const D := preload("res://game/data.gd")
const W := preload("res://game/world.gd")
const Sim := preload("res://game/sim.gd")
const Models := preload("res://game/models.gd")
const Terrain := preload("res://game/terrain.gd")
const Hud := preload("res://game/hud.gd")
const Lobby := preload("res://game/lobby.gd")
const Sfx := preload("res://game/sfx.gd")
const PORT := 24680
const WORLD := "user://world.json"
const SAVES := "user://saves.json" # before accounts existed
const MAX_CHARS := 5
const SETTINGS := "user://settings.json"
const VIEW_DIST := 45.0

# host
var sim: Sim
var peers := {}      # peer id -> {ent, known}
var conns := {}      # peer id -> login state
var world := {}      # {id, name, accounts, chars}
var _beacon: PacketPeerUDP
var _save_t := 10.0
var _tick := 0
# client
var playing := false
var my_id := 0
var me := {}
var my_pos := W.SPAWN
var infos := {}
var views := {}
var bolts := {}
var homing: Array = []
var zones: Array = []
var bits: Array = []  # particles
var settings := {}
var host_note := ""
var hover := 0
var aiming := -1
var hold := -1.0
var locked := true
var focus := W.SPAWN
var zoom := 23.0
var shake := 0.0
var debug := false
var place := ""
var terrain: Node3D
var cam := Camera3D.new()
var env: Environment
var heading := {} # the place we are walking to, opened on arrival
var hud: Control
var lobby: Control
var account := {}    # {user, key}, handed over by the launcher
var auto := {}
var _verifier := PackedByteArray()
var sfx: Node
var tiles: MultiMesh
var dots: MultiMesh
var line := MeshInstance3D.new()
var args := OS.get_cmdline_user_args()
var bot_t := 0.0
var bot_dmg := 0

class View:
	var node: Node3D
	var kind := ""
	var name := ""
	var player := false
	var level := 1
	var from := Vector2.ZERO
	var to := Vector2.ZERO
	var t := 0.0
	var face := 0.0
	var hp := 1.0
	var max_hp := 1.0
	var shield := 0.0
	var moving := false
	var stun := false
	var dead := false
	var action := 0.0
	var phase := randf() * 10.0

func _ready() -> void:
	settings = _load(SETTINGS)
	terrain = Terrain.new(); add_child(terrain)
	_scene()
	for n in W.NPCS:
		var m := Models.build(n.id); m.position = Vector3(n.pos.x, 0, n.pos.y); m.rotation.y = PI * 0.75 if n.id == "isk" else -PI * 0.75; add_child(m)
	sfx = Sfx.new(); add_child(sfx)
	var layer := CanvasLayer.new(); add_child(layer)
	hud = Hud.new(); layer.add_child(hud); hud.setup(self)
	account = Engine.get_meta("account", {})
	lobby = Lobby.new(); layer.add_child(lobby); lobby.setup(self, hud)
	multiplayer.peer_disconnected.connect(_left)
	multiplayer.connected_to_server.connect(func(): ask("hello", [D.VERSION]))
	multiplayer.connection_failed.connect(func(): to_servers("Could not reach that computer. Check the address and that the host has started."))
	multiplayer.server_disconnected.connect(func(): to_servers("The host closed the game."))
	for a in args: # used by the automated tests
		if a.begins_with("--auto="): var p := a.trim_prefix("--auto=").split(","); begin(p[0], p[1], p[2], "127.0.0.1")
	get_tree().auto_accept_quit = false

func _scene() -> void:
	env = Environment.new()
	env.background_mode = Environment.BG_COLOR; env.background_color = Color("9fb6c4")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR; env.ambient_light_color = Color("a5b4e0"); env.ambient_light_energy = 0.48
	env.fog_enabled = true; env.fog_light_color = Color("a3b8c6"); env.fog_mode = Environment.FOG_MODE_DEPTH; env.fog_depth_begin = 26; env.fog_depth_end = 62; env.fog_density = 0.85
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC; env.tonemap_white = 1.6
	env.glow_enabled = true; env.glow_intensity = 0.35; env.glow_bloom = 0.04; env.glow_hdr_threshold = 1.0
	env.adjustment_enabled = true; env.adjustment_saturation = 1.12; env.adjustment_contrast = 1.05
	var we := WorldEnvironment.new(); we.environment = env; add_child(we)
	var sun := DirectionalLight3D.new(); sun.rotation = Vector3(-0.88, -0.35, 0); sun.light_color = Color("ffe0ab"); sun.light_energy = 1.12
	sun.shadow_enabled = true; sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL; sun.directional_shadow_max_distance = 58; sun.shadow_blur = 1.6; sun.shadow_opacity = 0.85; add_child(sun)
	cam.fov = 28; cam.far = 120; add_child(cam); cam.current = true
	var mk := func(mesh: Mesh, count: int, alpha: bool) -> MultiMesh:
		var mm := MultiMesh.new(); mm.transform_format = MultiMesh.TRANSFORM_3D; mm.use_colors = true; mm.mesh = mesh; mm.instance_count = count; mm.visible_instance_count = 0
		var mt := StandardMaterial3D.new(); mt.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; mt.vertex_color_use_as_albedo = true; mt.vertex_color_is_srgb = true
		if alpha: mt.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		var mi := MultiMeshInstance3D.new(); mi.multimesh = mm; mi.material_override = mt; mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.custom_aabb = AABB(Vector3(-1e5, -10, -1e5), Vector3(2e5, 40, 2e5)); add_child(mi); return mm
	var q := PlaneMesh.new(); q.size = Vector2.ONE; tiles = mk.call(q, 900, true)
	var b := SphereMesh.new(); b.radius = 0.5; b.height = 1.0; b.radial_segments = 6; b.rings = 3; dots = mk.call(b, 600, false)

static func _load(p: String) -> Dictionary:
	var d = JSON.parse_string(FileAccess.get_file_as_string(p)) if FileAccess.file_exists(p) else null
	return d if d is Dictionary else {}
static func _store(p: String, d: Dictionary) -> void: # write then rename, so a crash cannot truncate a save
	var f := FileAccess.open(p + ".tmp", FileAccess.WRITE)
	if f: f.store_string(JSON.stringify(d)); f.close(); DirAccess.rename_absolute(p + ".tmp", p)

# ---------------------------------------------------------------- session

## Skips the screens. Used by tests: signs in, creates the character if needed and enters.
func begin(mode: String, pname: String, cls: String, ip: String) -> void:
	account = {"user": pname, "key": pname.sha256_buffer()}; auto = {"name": pname, "cls": cls}
	var e := join_world(ip) if mode == "join" else host_world(mode == "host")
	if e != "": lobby.say(e)

func host_world(open: bool) -> String:
	if open:
		var peer := ENetMultiplayerPeer.new()
		if peer.create_server(PORT, 7) != OK: return "Could not open the world. Is it already open on this computer?"
		multiplayer.multiplayer_peer = peer
		var ips := Array(IP.get_local_addresses()).filter(func(a): return a.begins_with("192.168.") or a.begins_with("10.") or a.begins_with("172."))
		host_note = "Your address: " + (", ".join(ips) if ips.size() else "unknown")
		_beacon = PacketPeerUDP.new(); _beacon.set_broadcast_enabled(true); _beacon.set_dest_address("255.255.255.255", Lobby.BEACON)
	world = {} if "--test" in args else _load(WORLD)
	if not world.has("id"):
		world = {"id": Crypto.new().generate_random_bytes(16).hex_encode(), "name": account.user + "'s world", "accounts": {}, "chars": {}}
		if not "--test" in args: # characters from before accounts existed go to the first person who signs in here
			var old := _load(SAVES)
			for k in old: old[k].name = k.capitalize(); world.chars[k] = old[k]
			world.accounts[account.user.to_lower()] = {"verifier": "", "chars": old.keys()}
	sim = Sim.new()
	_lobby_in(1, "hello", [D.VERSION])
	return ""

func join_world(ip: String) -> String:
	ip = ip.strip_edges()
	if ip == "": return "Type the host's address first."
	var peer := ENetMultiplayerPeer.new()
	if peer.create_client(ip, PORT) != OK: return "That address does not look right."
	multiplayer.multiplayer_peer = peer
	if not "--test" in args: settings.ip = ip; _store(SETTINGS, settings)
	return ""

static func clean_name(s: String, n := 16) -> String:
	return RegEx.create_from_string("[^\\p{L}\\p{N} '_-]").sub(s, "", true).strip_edges().left(n)
static func hmac(key: PackedByteArray, msg: PackedByteArray) -> PackedByteArray: return Crypto.new().hmac_digest(HashingContext.HASH_SHA256, key, msg)

func ask(op: String, a: Array = []) -> void: # player -> host
	if sim: _lobby_in(1, op, a)
	else: c_lobby.rpc_id(1, op, a)
@rpc("any_peer", "reliable") func c_lobby(op: String, a: Array) -> void: _lobby_in(multiplayer.get_remote_sender_id(), op, a)

## Host side of the login and character screens. Everything in `a` comes from the network: check it all.
func _lobby_in(peer: int, op: String, a: Array) -> void:
	if sim == null: return
	if op == "hello":
		if a.size() != 1 or not a[0] is String or a[0] != D.VERSION: _to(peer, "s_reject", ["The host has version %s and you have %s. Update both from the launcher." % [D.VERSION, str(a[0]).left(12) if a.size() else "?"]]); return
		conns[peer] = {"user": "", "tries": 0, "nonce": Crypto.new().generate_random_bytes(32)}
		_to(peer, "s_lobby", ["hello", [world.id, conns[peer].nonce]]); return
	var c = conns.get(peer)
	if c == null: return
	if c.user == "":
		if a.size() != 2 or not a[0] is String or not a[1] is PackedByteArray or a[1].size() != 32: return
		var user: String = a[0].to_lower()
		if user.length() < 1 or a[0] != clean_name(a[0]): _to(peer, "s_reject", ["That account name cannot be used."]); return
		var acc = world.accounts.get(user)
		var fresh: bool = acc == null or acc.verifier == "" and peer == 1
		if op == "login":
			if fresh: _to(peer, "s_lobby", ["register", []]); return
			var want := hmac(acc.verifier.hex_decode(), c.nonce) if acc.verifier != "" else PackedByteArray()
			if want.is_empty() or not Crypto.new().constant_time_compare(want, a[1]):
				_to(peer, "s_reject", ["Wrong password for %s in this world." % a[0]]); conns.erase(peer); return
		elif op == "register" and fresh:
			if acc == null: acc = {"chars": []}; world.accounts[user] = acc
			acc.verifier = a[1].hex_encode(); _save()
		else: return
		c.user = user; _send_chars(peer); return
	var mine: Array = world.accounts[c.user].chars
	var key: String = clean_name(a[0]).to_lower() if a.size() and a[0] is String else ""
	match op:
		"create":
			if a.size() != 3 or not a[1] is String or not a[2] is int or not D.CLASSES.has(a[1]) or a[2] < 0 or a[2] >= Lobby.DYES: return
			var err := ""
			if key.length() < 2: err = "Use at least two letters for the name."
			elif world.chars.has(key): err = "Someone here is already called that. Try another name."
			elif mine.size() >= MAX_CHARS: err = "You already have %d characters here." % MAX_CHARS
			if err != "": _to(peer, "s_lobby", ["error", [err]]); return
			var s := Sim.new_save(a[1]); s.name = clean_name(a[0]); s.dye = a[2]
			world.chars[key] = s; mine.append(key); _save(); _send_chars(peer)
		"delete":
			if key in mine and not peers.has(peer) and not _in_use(key): mine.erase(key); world.chars.erase(key); _save(); _send_chars(peer)
		"play":
			if not key in mine or peers.has(peer): return
			if _in_use(key): _to(peer, "s_lobby", ["error", ["That character is already in the world."]]); return
			_admit(peer, key)
		"leave":
			if peers.has(peer): _depart(peer); _send_chars(peer)

func _in_use(key: String) -> bool: return peers.values().any(func(p): return p.key == key)
func _send_chars(peer: int) -> void:
	var out := []
	for k in world.accounts[conns[peer].user].chars: var s: Dictionary = world.chars[k]; out.append({"name": s.name, "cls": s.cls, "level": int(s.level), "dye": int(s.get("dye", 0))})
	_to(peer, "s_lobby", ["chars", [world.name, out]])

@rpc("authority", "reliable") func s_lobby(op: String, a: Array) -> void:
	match op:
		"hello": _verifier = hmac(account.key, a[0].to_utf8_buffer()); ask("login", [account.user, hmac(_verifier, a[1])])
		"register": ask("register", [account.user, _verifier])
		"error": lobby.say(a[0])
		"chars":
			_end_play()
			if auto.size():
				var t := auto; auto = {}
				if not a[1].any(func(c): return c.name == t.name): ask("create", [t.name, t.cls, 0])
				ask("play", [t.name])
			else: lobby.characters(a[0], a[1])

func _admit(peer: int, key: String) -> void: # host
	var s: Dictionary = Sim.new_save(world.chars[key].cls); s.merge(world.chars[key], true)
	for k in ["level", "xp", "gold", "points", "potions", "quest", "progress", "dye"]: s[k] = int(s[k]) # JSON turns ints into floats
	s.ways = s.ways.map(func(w): return int(w))
	for it in s.bag + s.gear.values(): it.rarity = int(it.rarity); it.price = int(it.price)
	world.chars[key] = s
	var e := sim.add_player(s.name, s)
	peers[peer] = {"ent": e, "known": {}, "key": key}
	_to(peer, "s_start", [e.id, s.name])
	for p in peers: _to(p, "s_note", [s.name + " has arrived."])

func _to(peer: int, method: String, a: Array) -> void:
	if peer == 1: callv(method, a)
	else: Callable(self, method).rpc_id.callv([peer] + a)

func _depart(peer: int) -> void:
	var e = peers[peer].ent
	sim.ents.erase(e.id); peers.erase(peer)
	for p in peers: _to(p, "s_note", [e.name + " has left."])
	_save()
func _left(peer: int) -> void:
	conns.erase(peer)
	if sim and peers.has(peer): _depart(peer)

func _save() -> void:
	if sim and not "--test" in args: _store(WORLD, world)

func _end_play() -> void:
	playing = false; me = {}; my_id = 0; infos.clear(); zones.clear(); homing.clear(); heading = {}; aiming = -1; hover = 0; hold = -1.0; place = ""; my_pos = W.SPAWN; locked = true
	for v in views.values(): v.node.queue_free()
	for b in bolts.values(): b.node.queue_free()
	views.clear(); bolts.clear()
	for w in [hud.bag, hud.help, hud.map, hud.place]: w.visible = false

func to_servers(msg := "") -> void:
	_save()
	if multiplayer.multiplayer_peer: multiplayer.multiplayer_peer.close(); multiplayer.multiplayer_peer = null
	sim = null; peers.clear(); conns.clear(); world = {}; host_note = ""; _beacon = null; auto = {}
	_end_play(); lobby.servers(msg)

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST: _save(); get_tree().quit()

@rpc("any_peer", "reliable") func c_cmd(op: String, a: Array) -> void:
	var id := multiplayer.get_remote_sender_id()
	if sim and peers.has(id): sim.command(peers[id].ent.id, op, a)

func send(op: String, a: Array = []) -> void:
	if sim: sim.command(my_id, op, a)
	else: c_cmd.rpc_id(1, op, a)

@rpc("authority", "reliable") func s_reject(why: String) -> void: to_servers.call_deferred(why)
@rpc("authority", "reliable") func s_note(t: String) -> void: hud.toast(t, Color("8fd0c8"))
@rpc("authority", "reliable") func s_start(id: int, pname: String) -> void: lobby.close(); my_id = id; settings.name = pname; playing = true
@rpc("authority", "reliable") func s_info(list: Array) -> void:
	for i in list: infos[i.id] = i
@rpc("authority", "reliable") func s_me(d: Dictionary) -> void:
	var full := d.has("save")
	me.merge(d, true)
	if full: hud.refresh_bag(); hud.refresh_place()
@rpc("authority", "unreliable_ordered") func s_snap(a: PackedFloat32Array) -> void:
	if not playing: return
	var seen := {}
	for i in range(0, a.size(), 8):
		var id := int(a[i]); seen[id] = true
		if not infos.has(id): continue
		var v: View = views.get(id)
		var p := Vector2(a[i + 1], a[i + 2])
		if v == null: v = _view(infos[id], p); views[id] = v
		v.from = Vector2(v.node.position.x, v.node.position.z); v.to = p; v.t = 0.0
		if v.from.distance_to(p) > 4.0: v.from = p
		v.face = a[i + 3]; v.hp = a[i + 4]; v.max_hp = a[i + 5]; v.shield = a[i + 6]
		var f := int(a[i + 7]); v.moving = f & 1; v.stun = f & 2; v.dead = f & 4
	for id in views.keys():
		if not seen.has(id): views[id].node.queue_free(); views.erase(id)
@rpc("authority", "reliable") func s_events(list: Array) -> void:
	if playing:
		for e in list: _event(e)

func _view(i: Dictionary, p: Vector2) -> View:
	var v := View.new()
	v.kind = i.kind; v.name = i.name; v.player = i.player; v.level = i.level
	v.node = Models.build(v.kind, i.get("dye", 0)); v.node.position = Vector3(p.x, 0, p.y); v.from = p; v.to = p
	add_child(v.node)
	return v

func _physics_process(dt: float) -> void:
	if sim == null: return
	sim.tick(dt)
	_tick += 1
	var party := []
	for p in peers: party.append([peers[p].ent.name, peers[p].ent.pos])
	for p in peers:
		var info: Dictionary = peers[p]; var e = info.ent
		var fresh := []; var a := PackedFloat32Array()
		for o in sim.ents.values():
			if o.pos.distance_to(e.pos) > VIEW_DIST: continue
			if info.known.get(o.id) != o.kind: info.known[o.id] = o.kind; fresh.append({"id": o.id, "kind": o.kind, "name": o.name, "player": o.player, "level": o.level, "dye": o.save.get("dye", 0)})
			a.append_array([o.id, o.pos.x, o.pos.y, o.face, o.hp, o.max_hp, o.shield, (1 if o.moving else 0) | (2 if o.stun > 0.0 else 0) | (4 if o.dead else 0)])
		if fresh.size(): _to(p, "s_info", [fresh])
		_to(p, "s_snap", [a])
		var ev := sim.events.filter(func(x): return x[1].distance_to(e.pos) < VIEW_DIST)
		if ev.size(): _to(p, "s_events", [ev])
		if e.dirty: e.dirty = false; _to(p, "s_me", [{"save": e.save.duplicate(true), "bonus": e.bonus, "party": party, "ap": e.ap, "cds": e.cds.duplicate(), "respawn": e.respawn, "recall": e.recall}])
		elif _tick % 3 == 0: _to(p, "s_me", [{"party": party, "ap": e.ap, "cds": e.cds.duplicate(), "respawn": e.respawn, "recall": e.recall}])
	sim.events.clear()
	_save_t -= dt
	if _beacon and _tick % 30 == 0: _beacon.put_packet(JSON.stringify({"game": "thornwake", "name": world.name, "version": D.VERSION, "players": peers.size()}).to_utf8_buffer())
	if _save_t < 0.0: _save_t = 10.0; _save()

# ---------------------------------------------------------------- effects

func _burst(p: Vector3, c: Color, n: int, power := 3.0, size := 0.16) -> void:
	for i in n:
		if bits.size() >= 600: return
		var d := Vector3(randf_range(-1, 1), randf_range(0.2, 1.4), randf_range(-1, 1)).normalized()
		bits.append([p, d * power * randf_range(0.4, 1.0), 0.0, randf_range(0.3, 0.65), c.lightened(randf() * 0.25), size * randf_range(0.6, 1.3)])

func _event(e: Array) -> void:
	var p := Vector3(e[1].x, 0.6, e[1].y)
	var v: View = views.get(e[2]) if e.size() > 2 and e[2] is int else null
	match e[0]:
		"dmg":
			var c: Color = D.COL[e[4]]
			hud.float_text(p, ("Impact " if e[6] else "") + str(e[3]) + ("!" if e[5] else ""), Color("ff7a6b") if e[2] == my_id else c, 28 if e[5] or e[6] else 20)
			_burst(p, c, 6); sfx.play("hurt" if e[2] == my_id else "hit"); bot_dmg += 1
			if v: v.node.scale = Vector3(1.18, 0.82, 1.18)
			if e[6] or e[2] == my_id: shake = maxf(shake, 0.12)
		"heal": hud.float_text(p, "+%d" % e[3], Color("8ff0a0")); _burst(p, Color("8ff0a0"), 5, 1.6); sfx.play("heal")
		"swing":
			if v: v.action = 1.0
			if e[4] and views.has(e[3]): homing.append([p, e[3], 0.0, D.COL[e[5]]])
		"cast":
			if v: v.action = 1.0; if v.player: sfx.play("cast")
		"bolt":
			var n := Node3D.new(); add_child(n); n.position = p
			Models.part(n, Models.ball(), D.COL[e[7]], Vector3.ZERO, Vector3(0.55, 0.32, 0.32) * maxf(1.0, e[6] * 2.0), Vector3.ZERO, true)
			n.rotation.y = -e[3].angle(); bolts[e[2]] = {"node": n, "v": Vector3(e[3].x, 0, e[3].y) * e[4], "left": e[5] / e[4], "c": D.COL[e[7]]}
		"bolt_end":
			if bolts.has(e[2]): bolts[e[2]].node.queue_free(); bolts.erase(e[2])
			_burst(p, D.COL[e[3]], 8)
		"zone": zones.append({"cells": e[2], "t": 0.0, "delay": e[3], "life": e[3] + maxf(e[4], 0.25), "c": Color("ff5a48") if e[6] else D.COL[e[5]], "linger": e[4] > 0.0})
		"burst":
			for c in e[2]: _burst(Vector3(c.x + 0.5, 0.1, c.y + 0.5), D.COL[e[3]], 3, 4.0)
			sfx.play("burst"); shake = maxf(shake, 0.1)
		"line":
			var list := []; var d := Vector2.from_angle(e[2])
			for k in int(e[3] * 2.0) + 1:
				var c := Vector2i((e[1] + d * k * 0.5).floor())
				if not list.has(c): list.append(c)
			zones.append({"cells": list, "t": 0.0, "delay": e[5], "life": e[5] + 0.2, "c": Color("ff5a48"), "linger": false})
		"cone":
			for k in 26: var a: float = e[2] + randf_range(-e[4], e[4]); _burst(p + Vector3(cos(a), 0, sin(a)) * randf() * e[3], D.COL[e[5]], 1, 2.5, 0.24)
		"blink": _burst(p, D.COL[e[4]], 16); _burst(Vector3(e[3].x, 0.6, e[3].y), D.COL[e[4]], 16)
		"shield": _burst(p, Color("f0ead8"), 14)
		"die": _burst(p, PAPER_DUST, 18, 4.0, 0.2); sfx.play("die")
		"spawn", "recall": _burst(p, D.COL.gale, 20, 2.0)
		"class":
			infos[e[2]].kind = e[3]
			if v: v.node.queue_free(); views.erase(e[2])
		"aggro": hud.float_text(p, "!", Color("ffd45e"), 30)
		"deny": if e[2] == my_id: hud.float_text(p, e[3], Color("c9d2d6"), 16); sfx.play("deny")
		"loot": if e[2] == my_id: hud.toast("Found: %s %s" % [D.RARITY[e[4]][0], e[3]], D.RARITY[e[4]][1]); sfx.play("loot")
		"found": if e[2] == my_id: hud.banner = ["Waystone found: " + e[3], 3.0]; sfx.play("level")
		"improve": if e[2] == my_id: hud.toast("%s is now +%d" % [e[3], e[4]], Color("ffd45e")); sfx.play("loot"); _burst(p, Color("ffd45e"), 20)
		"quest": if e[2] == my_id: hud.toast("Quest complete: " + e[3], Color("ffd45e"))
		"level":
			_burst(p, Color("ffd45e"), 40, 5.0); sfx.play("level")
			if e[2] == my_id: hud.banner = ["Level %d" % e[3], 2.5]
const PAPER_DUST := Color("e8dcc0")

# ---------------------------------------------------------------- input

func mouse_ground() -> Vector2:
	var m := get_viewport().get_mouse_position()
	var o := cam.project_ray_origin(m); var d := cam.project_ray_normal(m)
	if d.y > -0.01: return my_pos
	var p := o - d * (o.y / d.y)
	return Vector2(p.x, p.z)

func quest() -> Dictionary: return D.QUESTS[mini(me.save.quest, D.QUESTS.size() - 1)]

func _unhandled_input(ev: InputEvent) -> void:
	if not playing: return
	if ev is InputEventMouseButton:
		if ev.pressed and ev.button_index == MOUSE_BUTTON_WHEEL_UP: zoom = maxf(14.0, zoom - 1.5)
		elif ev.pressed and ev.button_index == MOUSE_BUTTON_WHEEL_DOWN: zoom = minf(32.0, zoom + 1.5)
		elif ev.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
			hold = -1.0
			if not ev.pressed: return
			if aiming >= 0 and ev.button_index == MOUSE_BUTTON_RIGHT: aiming = -1; return
			var g := mouse_ground()
			heading = {}; hud.place.visible = false
			if hover: send("attack", [hover]); return
			for i in 2:
				if g.distance_to(W.NPCS[i].pos) < 1.0: _talk(i); return
			for pl in W.places():
				if g.distance_to(pl.pos) < 1.5: visit(pl); return
			send("move", [g]); hold = 0.2
			_burst(Vector3(g.x, 0.05, g.y), Color("fff0c0"), 5, 1.5, 0.1)
	elif ev is InputEventPanGesture: zoom = clampf(zoom + ev.delta.y, 14.0, 32.0)
	elif ev is InputEventMagnifyGesture: zoom = clampf(zoom / ev.factor, 14.0, 32.0)
	elif ev is InputEventKey and not ev.echo:
		var i := [KEY_Q, KEY_W, KEY_E, KEY_R].find(ev.physical_keycode)
		if i >= 0:
			if ev.pressed: aiming = i
			elif aiming == i: aiming = -1; send("cast", [i, mouse_ground()])
			return
		if not ev.pressed: return
		match ev.physical_keycode:
			KEY_1: send("potion")
			KEY_B: send("recall")
			KEY_S: send("stop")
			KEY_I, KEY_C: hud.bag.visible = not hud.bag.visible; hud.refresh_bag()
			KEY_H: hud.help.visible = not hud.help.visible
			KEY_Y: locked = not locked; hud.toast("Camera follows you" if locked else "Free camera: push the screen edges")
			KEY_SPACE: focus = my_pos
			KEY_M: hud.map.visible = not hud.map.visible
			KEY_F:
				for pl in W.places(): if pl.pos.distance_to(my_pos) < 3.8: visit(pl)
			KEY_K: AudioServer.set_bus_mute(0, not AudioServer.is_bus_mute(0))
			KEY_F3: debug = not debug
			KEY_ESCAPE:
				if hud.bag.visible or hud.help.visible or hud.map.visible or hud.place.visible:
					for w in [hud.bag, hud.help, hud.map, hud.place]: w.visible = false
				else: ask("leave")

func visit(pl: Dictionary) -> void:
	if my_pos.distance_to(pl.pos) < 3.5: hud.open_place(pl); return
	heading = pl; send("move", [pl.pos + (my_pos - pl.pos).normalized() * 1.3])

func _talk(i: int) -> void:
	if my_pos.distance_to(W.NPCS[i].pos) > 3.8: send("move", [W.NPCS[i].pos + (my_pos - W.NPCS[i].pos).normalized() * 1.5]); return
	if i == 1:
		if me.save.gold >= 15: send("buy"); hud.toast("Isk: One potion, fifteen gold. Mind the cork.")
		else: hud.toast("Isk: Potions are fifteen gold each. Come back when you have it.")
		return
	var q := quest()
	if me.save.accepted and me.save.progress < q.n: hud.toast("Odile: Not finished yet. %d of %d." % [me.save.progress, q.n])
	else:
		if not me.save.accepted: hud.toast("Odile: " + q.text)
		send("quest")

# ---------------------------------------------------------------- frame

func _tile(i: int, x: float, z: float, s: float, y: float, c: Color) -> int:
	if i >= 900: return i
	tiles.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3(s, 1, s)), Vector3(x + 0.5, y, z + 0.5))); tiles.set_instance_color(i, c)
	return i + 1

func _process(dt: float) -> void:
	hover = 0
	var g := mouse_ground()
	var near := 0.8
	for id in views:
		var v: View = views[id]
		v.t = minf(1.0, v.t + dt * 30.0)
		var p := v.from.lerp(v.to, v.t)
		v.node.position = Vector3(p.x, 0, p.y)
		v.node.rotation.y = lerp_angle(v.node.rotation.y, -v.face, 1.0 - exp(-dt * 16.0))
		v.node.scale = v.node.scale.lerp(Vector3.ONE, 1.0 - exp(-dt * 12.0))
		v.node.visible = not v.dead
		v.action = maxf(0.0, v.action - dt * 4.0); v.phase += dt
		Models.animate(v.node, v.kind, v.phase, v.moving, v.action)
		if v.stun and randf() < dt * 14.0: _burst(v.node.position + Vector3(0, 1.7, 0), Color("ffe27a"), 1, 1.2, 0.1)
		if id == my_id: my_pos = p
		elif not v.player and p.distance_to(g) < near + (0.6 if v.kind == "tollmaw" else 0.0): near = p.distance_to(g); hover = id
	if not playing: pass
	elif locked: focus = focus.lerp(my_pos, 1.0 - exp(-dt * 14.0)) if focus.distance_to(my_pos) < 12.0 else my_pos
	elif playing:
		var m := get_viewport().get_mouse_position(); var s := get_viewport().get_visible_rect().size
		var e := Vector2(float(m.x > s.x - 12) - float(m.x < 12), float(m.y > s.y - 12) - float(m.y < 12))
		focus = my_pos + (focus + e.rotated(-PI / 4) * dt * 18.0 - my_pos).limit_length(30.0)
	shake = maxf(0.0, shake - dt * 0.5)
	var at := Vector3(focus.x, 0.6, focus.y)
	cam.position = at + Basis.from_euler(Vector3(deg_to_rad(-48), PI / 4, 0)) * Vector3(0, 0, zoom)
	cam.look_at(at)
	env.fog_depth_begin = zoom + 9.0; env.fog_depth_end = zoom + 44.0
	cam.position += Vector3(randf_range(-1, 1), randf_range(-1, 1), 0) * shake
	terrain.update_around(focus)
	terrain.set_hero(Vector3(my_pos.x, 0.9, my_pos.y) if playing else Vector3(0, -99, 0))
	if hold >= 0.0 and playing:
		hold -= dt
		if hold < 0.0: hold = 0.12; send("move", [g])
	_fx(dt, g)
	if playing:
		if heading.size() and my_pos.distance_to(heading.pos) < 2.6: hud.open_place(heading); heading = {}
		if hud.place.visible and my_pos.distance_to(hud.at.pos) > 5.0: hud.place.visible = false
		var here: String = W.place_name(my_pos)
		if here != place: place = here; hud.banner = [here, 2.5]
	if "--test" in args: _bot(dt)

func _fx(dt: float, g: Vector2) -> void:
	var n := 0
	for z in zones:
		z.t += dt
		var k: float = clampf(z.t / maxf(z.delay, 0.01), 0, 1)
		var after: float = clampf((z.life - z.t) / 0.25, 0, 1)
		for c in z.cells:
			if z.t < z.delay: n = _tile(n, c.x, c.y, 0.94, 0.02, Color(z.c, 0.28)); n = _tile(n, c.x, c.y, 0.94 * k, 0.03, Color(z.c, 0.45))
			else:
				n = _tile(n, c.x, c.y, 0.94, 0.03, Color(z.c, (0.4 if z.linger else 0.7) * after))
				if z.linger and randf() < dt * 1.6: _burst(Vector3(c.x + randf(), 0.05, c.y + randf()), z.c, 1, 1.6, 0.12)
	zones = zones.filter(func(z): return z.t < z.life)
	if aiming >= 0 and not me.is_empty():
		var s: Dictionary = D.CLASSES[me.save.cls].spells[aiming]; var col: Color = D.COL[D.CLASSES[me.save.cls].elem]
		var d := (g - my_pos).normalized()
		if s.range > 0:
			var r := ceili(s.range); var c := Vector2i(my_pos.floor())
			for z in range(-r, r + 1):
				for x in range(-r, r + 1):
					var q := Vector2(c.x + x + 0.5, c.y + z + 0.5) - my_pos
					if q.length() > s.range or W.solid(c.x + x, c.y + z): continue
					var on := false
					if s.type == "bolt":
						for k in s.get("count", 1):
							var u := d.rotated((k - (s.get("count", 1) - 1) / 2.0) * s.get("spread", 0.0))
							if q.dot(u) > 0 and absf(q.cross(u)) < s.width + 0.35: on = true
					elif s.type == "cone": on = absf(d.angle_to(q)) < s.angle
					elif s.type == "dash": var u2 := -d if s.get("back", false) else d; on = q.dot(u2) > 0 and absf(q.cross(u2)) < 0.6
					n = _tile(n, c.x + x, c.y + z, 0.94, 0.04, Color(col, 0.6) if on else Color(1, 1, 1, 0.1))
		if s.type in ["zone", "blink"]:
			var t := my_pos + (g - my_pos).limit_length(s.range)
			for c in W.cells(s.get("shape", "diamond"), s.get("size", 0), Vector2i(t.floor())): n = _tile(n, c.x, c.y, 0.94, 0.05, Color(col, 0.65))
	if hover and views.has(hover): var h: Vector3 = views[hover].node.position; n = _tile(n, h.x - 0.5, h.z - 0.5, 1.2, 0.035, Color(1, 0.35, 0.28, 0.45))
	tiles.visible_instance_count = n
	for id in bolts.keys():
		var b: Dictionary = bolts[id]; b.node.position += b.v * dt; b.left -= dt
		if randf() < dt * 45.0: _burst(b.node.position, b.c, 1, 0.8, 0.18)
		if b.left < -0.3: b.node.queue_free(); bolts.erase(id)
	for h in homing:
		h[2] += dt / 0.14
		if views.has(h[1]): _burst(h[0].lerp(views[h[1]].node.position + Vector3(0, 0.6, 0), minf(1.0, h[2])), h[3], 1, 0.3, 0.26)
	homing = homing.filter(func(h): return h[2] < 1.0)
	var live := []
	for b in bits:
		b[2] += dt
		if b[2] >= b[3]: continue
		b[1].y -= 7.0 * dt; b[0] += b[1] * dt
		if b[0].y < 0.04: b[0].y = 0.04; b[1] *= 0.5
		dots.set_instance_transform(live.size(), Transform3D(Basis.from_scale(Vector3.ONE * b[5] * (1.0 - b[2] / b[3])), b[0])); dots.set_instance_color(live.size(), b[4])
		live.append(b)
	bits = live; dots.visible_instance_count = live.size()

# ---------------------------------------------------------------- automated play for tests

var _shots := {}
func _bot(dt: float) -> void:
	bot_t += dt
	if not playing: 
		if bot_t > 20.0: print("BOT never joined: ", lobby.note.text); get_tree().quit(1)
		return
	if sim and bot_t > 4.0 and not _shots.has("tp"):
		_shots.tp = true
		for p in peers.values(): p.ent.pos = Vector2(48, W.road_z(48)); p.ent.save.level = 6; sim.refresh(p.ent); p.ent.hp = p.ent.max_hp
	if bot_t > 4.5 and fmod(bot_t, 0.5) < dt and not me.is_empty():
		var best := 0; var d := 16.0
		for id in views:
			if not views[id].player and views[id].to.distance_to(my_pos) < d: d = views[id].to.distance_to(my_pos); best = id
		if best: send("attack", [best]); send("cast", [randi() % 4, views[best].to])
		else: var x := my_pos.x + 8.0; send("move", [Vector2(x, W.road_z(x))])
	for a in args:
		if a.begins_with("--shot="):
			for t in [1.5, 5.0, 8.0, 12.0]:
				if bot_t > t and not _shots.has(t):
					_shots[t] = true
					if t == 8.0: aiming = 1
					if t == 12.0: aiming = -1; hud.bag.visible = true; hud.refresh_bag()
					await RenderingServer.frame_post_draw
					await RenderingServer.frame_post_draw
					get_viewport().get_texture().get_image().save_png("%s-%d.png" % [a.trim_prefix("--shot="), int(t)])
	if bot_t > (19.0 if peers.size() > 1 else 14.0):
		var others := views.values().filter(func(v): return v.player).size()
		print("BOT v" + D.VERSION + " %s fps=%d players=%d views=%d hits=%d pos=%s level=%d" % [settings.name, Engine.get_frames_per_second(), others, views.size(), bot_dmg, my_pos.round(), me.save.level])
		get_tree().quit(0)
