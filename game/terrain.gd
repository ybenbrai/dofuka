extends Node3D
## Streams the world around a point. Ground, scenery placement and height are computed on worker threads.

const W := preload("res://game/world.gd")
const RADIUS := 3
const SUB := 3 # ground vertices per tile where there is a shoreline
const GROUND_COL := [Color("7fa945"), Color("c98a55"), Color("e6d3a4"), Color("6d5a5e")]
const GRASS_COL := [Color("a9d45c"), Color("f0a25c"), Color("e9dc9c"), Color("b06a58")]
const ROCK_COL := [Color("b9b0a2"), Color("c98a74"), Color("e2dfda"), Color("75687c")]
const FLOWER_COL := [Color("ffffff"), Color("fff0c4"), Color("bfe6f0"), Color("ffb060")]
const SHADOWLESS := ["tuft", "flower"]

var loaded := {}    # Vector2i -> Node3D
var maps := {}      # Vector2i -> ImageTexture, for the minimap
var _busy := {}
var _done: Array = []
var _lock := Mutex.new()
var _tasks: Array = []
var _mesh := {}
var _mats := {}
var _jitter := FastNoiseLite.new()
var _ground: Shader = preload("res://game/ground.gdshader")
var _noise_tex: Texture2D = preload("res://art/noise.png")
var _cobble: Texture2D = preload("res://art/cobble.png")
var _water := MeshInstance3D.new()

func _ready() -> void:
	W.setup()
	_jitter.frequency = 0.45; _jitter.seed = 5
	var plane := PlaneMesh.new(); plane.size = Vector2(160, 160)
	var wm := ShaderMaterial.new(); wm.shader = preload("res://game/water.gdshader"); wm.set_shader_parameter("noise_tex", _noise_tex)
	_water.mesh = plane; _water.material_override = wm; _water.position.y = -0.24
	_water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_water)
	for m in [["leaf", 0.022, 1.0], ["grass", 0.16, 0.0], ["solid", 0.0, 0.0], ["house", 0.0, 1.0]]:
		var s := ShaderMaterial.new(); s.shader = preload("res://game/prop.gdshader")
		s.set_shader_parameter("wind", m[1]); s.set_shader_parameter("see_through", m[2]); _mats[m[0]] = s
	for n in ["tuft", "flower", "reeds", "cliff_a", "cliff_b", "rock_a", "rock_b", "stone", "bush_0", "bush_1", "bush_2", "bush_3", "tree_0a", "tree_0b", "tree_1a", "tree_1b", "tree_2a", "tree_2b", "tree_3a", "tree_3b"]: _mesh[n] = mesh_of(n)
	_town()

func _exit_tree() -> void:
	for t in _tasks: WorkerThreadPool.wait_for_task_completion(t)

static func mesh_of(asset: String) -> Mesh:
	var s: Node = load("res://art/%s.glb" % asset).instantiate()
	var m: Mesh = s.find_children("*", "MeshInstance3D", true, false)[0].mesh
	s.free()
	return m

func set_hero(p: Vector3) -> void:
	for k in ["leaf", "house"]: _mats[k].set_shader_parameter("hero", p)

func update_around(p: Vector2) -> void:
	_water.position.x = p.x; _water.position.z = p.y
	var c := Vector2i((p / W.CHUNK).floor())
	var want := []
	for z in range(-RADIUS, RADIUS + 1):
		for x in range(-RADIUS, RADIUS + 1):
			var k := c + Vector2i(x, z)
			if not loaded.has(k) and not _busy.has(k): want.append(k)
	want.sort_custom(func(a, b): return (a - c).length_squared() < (b - c).length_squared())
	for k in want:
		if _busy.size() >= 6: break
		_busy[k] = true
		_tasks.append(WorkerThreadPool.add_task(_build.bind(k)))
	_tasks = _tasks.filter(func(t):
		if not WorkerThreadPool.is_task_completed(t): return true
		WorkerThreadPool.wait_for_task_completion(t); return false)
	_lock.lock()
	var ready := _done.slice(0, 1); _done = _done.slice(1)
	_lock.unlock()
	for r in ready: _place(r)
	for k in loaded.keys():
		if maxi(absi(k.x - c.x), absi(k.y - c.y)) > RADIUS + 1: loaded[k].queue_free(); loaded.erase(k); maps.erase(k)

func _place(r: Dictionary) -> void:
	_busy.erase(r.key)
	if not W._chunks.has(r.key): W._chunks[r.key] = r.chunk
	var root := Node3D.new(); root.position = Vector3(r.key.x * 16, 0, r.key.y * 16)
	var am := ArrayMesh.new(); am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, r.ground)
	var mat := ShaderMaterial.new(); mat.shader = _ground
	mat.set_shader_parameter("tint", ImageTexture.create_from_image(r.tint)); mat.set_shader_parameter("ctrl", ImageTexture.create_from_image(r.ctrl))
	mat.set_shader_parameter("noise_tex", _noise_tex); mat.set_shader_parameter("cobble", _cobble); mat.set_shader_parameter("origin", Vector2(r.key) * 16.0)
	var g := MeshInstance3D.new(); g.mesh = am; g.material_override = mat; g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; root.add_child(g)
	for n in r.items:
		var mm := MultiMesh.new(); mm.transform_format = MultiMesh.TRANSFORM_3D; mm.use_colors = true; mm.mesh = _mesh[n]
		mm.instance_count = r.items[n].size() / 16; mm.buffer = r.items[n]
		var mi := MultiMeshInstance3D.new(); mi.multimesh = mm
		mi.material_override = _mats["grass" if n in ["tuft", "flower", "reeds"] else "leaf" if n.begins_with("tree") or n.begins_with("bush") else "solid"]
		if n in SHADOWLESS: mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(mi)
	add_child(root); loaded[r.key] = root
	maps[r.key] = ImageTexture.create_from_image(r.map)

static func _put(items: Dictionary, n: String, x: float, y: float, z: float, turn: float, s: Vector3, c := Color.WHITE) -> void:
	if not items.has(n): items[n] = PackedFloat32Array()
	var a := cos(turn); var b := sin(turn); var l := c.srgb_to_linear()
	items[n].append_array(PackedFloat32Array([a * s.x, 0, b * s.z, x, 0, s.y, 0, y, -b * s.x, 0, a * s.z, z, l.r, l.g, l.b, 1]))

func _build(key: Vector2i) -> void: # worker thread
	var ch = W.generate(key.x, key.y)
	var map := Image.create(16, 16, false, Image.FORMAT_RGB8)
	var tint := Image.create(20, 20, false, Image.FORMAT_RGB8); var ctrl := Image.create(20, 20, false, Image.FORMAT_RGBA8)
	var wet := PackedFloat32Array(); wet.resize(400); var any := false; var types := PackedByteArray(); types.resize(400)
	for j in 20:
		for i in 20:
			var q := Vector2i(key.x * 16 + i - 2, key.y * 16 + j - 2)
			var t := W.tile_type(q.x, q.y)
			types[j * 20 + i] = t
			tint.set_pixel(i, j, GROUND_COL[W.biome_at(q.x, q.y)])
			ctrl.set_pixel(i, j, Color(float(t == W.ROAD), float(t == W.PLAZA), float(t == W.WATER), float(t == W.ROCK)))
			if t == W.WATER: wet[j * 20 + i] = 1.0; any = true
	var items := {}
	for j in 16:
		for i in 16:
			var k := j * 16 + i; var t: int = ch.type[k]; var b: int = ch.biome[k]; var x := key.x * 16 + i; var z := key.y * 16 + j
			var col: Color = Color("3f97a6") if t == W.WATER else Color("d8b980") if t == W.ROAD else Color("dccba4") if t == W.PLAZA else ROCK_COL[b].darkened(0.3) if t == W.ROCK else GROUND_COL[b]
			map.set_pixel(i, j, col.darkened(0.3) if ch.solid[k] and t == W.GROUND else col)
			var v := W.rnd(x, z, 21); var u := W.rnd(x, z, 22)
			if t == W.ROCK: _put(items, "cliff_a" if v < 0.5 else "cliff_b", i + 0.5, -0.1, j + 0.5, v * TAU, Vector3(1.15, 0.55 + W.height(x, z, t) * 0.5, 1.15), ROCK_COL[b].lightened(u * 0.12))
			if t != W.GROUND or ch.solid[k]: continue
			var c := (j + 2) * 20 + i + 2
			if wet[c - 1] + wet[c + 1] + wet[c - 20] + wet[c + 20] > 0.0 and v < 0.45: _put(items, "reeds", i + 0.2 + u * 0.6, -0.08, j + 0.2 + v, v * 40.0, Vector3.ONE * (0.8 + u * 0.4), [Color.WHITE, Color("ffd9a8"), Color("f4f0d0"), Color("c9a0a0")][b])
			var lush := _jitter.get_noise_2d(x * 0.28, z * 0.28) # grass grows in drifts, not evenly
			var n := int([3.2, 1.8, 1.0, 1.3][b] * (1.0 + lush * 1.6) + v)
			for g in n:
				var a := W.rnd(x, z, 30 + g); var e := W.rnd(x, z, 40 + g)
				_put(items, "tuft", i + a, 0, j + e, a * 60.0, Vector3.ONE * (0.55 + e * 0.6), GRASS_COL[b].darkened(a * 0.3))
			if lush > 0.12 and u < 0.35: _put(items, "flower", i + v, 0, j + fposmod(u * 9.0, 1.0), v * 50.0, Vector3.ONE * (0.8 + v * 0.5), [Color("fff6e0"), Color("ffd45e"), Color("f59ac0"), Color("a9b8ff")][int(absf(lush) * 40.0) % 4] if b == 0 else FLOWER_COL[b])
	for p in ch.props:
		var v: float = p.v; var x: float = p.x - key.x * 16 + 0.5; var z: float = p.z - key.y * 16 + 0.5; var s := 0.85 + v * 0.4
		match p.kind:
			"tree": _put(items, "tree_%d%s" % [p.biome, "a" if v < 0.5 else "b"], x, 0, z, v * 90.0, Vector3(s, s, s), Color(1, 1, 1).darkened(fposmod(v * 13.0, 1.0) * 0.16))
			"boulder":
				if fposmod(v * 7.0, 1.0) < 0.5: _put(items, "bush_%d" % p.biome, x, 0, z, v * 90.0, Vector3.ONE * (s + 0.15))
				else: _put(items, "rock_a" if v < 0.5 else "rock_b", x, -0.05, z, v * 90.0, Vector3.ONE * s, ROCK_COL[p.biome])
			"stone":
				var out: Vector2 = Vector2(p.x + 0.5, p.z + 0.5)
				var best: Vector2 = W.lairs()[0].pos
				for l in W.lairs(): if l.pos.distance_to(out) < best.distance_to(out): best = l.pos
				_put(items, "stone", x, 0, z, -(best - out).angle() + PI / 2, Vector3.ONE * (1.0 + v * 0.25))
	var r := {"key": key, "chunk": ch, "map": map, "tint": tint, "ctrl": ctrl, "items": items, "ground": _surface(key, wet, any)}
	_lock.lock(); _done.append(r); _lock.unlock()

func _surface(key: Vector2i, wet: PackedFloat32Array, any: bool) -> Array:
	var step := 1.0 / SUB if any else 16.0; var n := 16 * SUB + 1 if any else 2; var m := n + 2
	var h := PackedFloat32Array(); h.resize(m * m)
	if any:
		for j in m:
			for i in m:
				var x := (i - 1) * step + 1.5; var z := (j - 1) * step + 1.5; var xi := int(x); var zi := int(z); var fx := x - xi; var fz := z - zi; var o := zi * 20 + xi
				var w := lerpf(lerpf(wet[o], wet[o + 1], fx), lerpf(wet[o + 20], wet[o + 21], fx), fz)
				if w > 0.0: h[j * m + i] = -1.15 * smoothstep(0.4, 1.0, w + _jitter.get_noise_2d(key.x * 16 + x, key.y * 16 + z) * 0.22)
	var v := PackedVector3Array(); var nn := PackedVector3Array(); var idx := PackedInt32Array()
	for j in n:
		for i in n:
			var c := (j + 1) * m + i + 1
			v.append(Vector3(i * step, h[c], j * step)); nn.append(Vector3(h[c - 1] - h[c + 1], 2.0 * step, h[c - m] - h[c + m]).normalized())
			if i < n - 1 and j < n - 1: var a := j * n + i; idx.append_array([a, a + 1, a + n + 1, a, a + n + 1, a + n])
	var arr := []; arr.resize(Mesh.ARRAY_MAX); arr[Mesh.ARRAY_VERTEX] = v; arr[Mesh.ARRAY_NORMAL] = nn; arr[Mesh.ARRAY_INDEX] = idx
	return arr

func _solo(n: String, p: Vector3, turn := 0.0, mat := "solid", s := 1.0) -> void:
	var mi := MeshInstance3D.new(); mi.mesh = mesh_of(n); mi.material_override = _mats[mat]; mi.position = p; mi.rotation.y = turn; mi.scale = Vector3.ONE * s; add_child(mi)

## The whole world as one small picture, for the map screen.
const MAP_HALF := 240
var world_map: ImageTexture
func _atlas() -> void: # worker thread
	var img := Image.create(240, 240, false, Image.FORMAT_RGB8)
	for j in 240:
		for i in 240:
			var x := i * 2 - MAP_HALF; var z := j * 2 - MAP_HALF; var t := W.tile_type(x, z); var b := W.biome_at(x, z)
			img.set_pixel(i, j, Color("3f97a6") if t == W.WATER else Color("ecd09a") if t == W.ROAD or t == W.PLAZA else ROCK_COL[b].darkened(0.35) if t == W.ROCK else GROUND_COL[b])
	(func(): world_map = ImageTexture.create_from_image(img)).call_deferred()

func _town() -> void:
	for i in 4:
		var h: Vector2i = W.HOUSES[i]
		_solo("house_%d" % i, Vector3(h.x + 0.5, 0, h.y + 0.5), PI if h.y > 0 else 0.0, "house")
	_solo("spring", Vector3.ZERO, -PI / 4)
	for w in W.ways(): _solo("waystone", Vector3(w.pos.x, 0, w.pos.y), -PI / 4)
	_tasks.append(WorkerThreadPool.add_task(_atlas))
	for k in 8:
		var a := (k + 0.5) * TAU / 8.0; _solo("lantern", Vector3(cos(a) * 10.4, 0, sin(a) * 10.4), PI - a)
	_solo("barrels", Vector3(-5.9, 0, -7.2), 0.4); _solo("barrels", Vector3(12.4, 0, 8.2), 1.9); _solo("barrels", Vector3(-6.6, 0, 7.0), 2.6)
