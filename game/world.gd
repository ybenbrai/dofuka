extends RefCounted
## World generation, collision and pathfinding. No rendering.

const CHUNK := 16
const SEED := 7431
enum { GROUND, WATER, ROAD, ROCK, PLAZA }
const BIOMES := ["Tealmead", "Coralwood", "Palesalt Flats", "Cinderfen"]
const TOWN_R := 15.0
const SPAWN := Vector2(2.5, 2.5)
const HOUSES := [Vector2i(-9, -8), Vector2i(9, -9), Vector2i(-10, 8), Vector2i(9, 9)]
const NPCS := [{"id": "odile", "name": "Odile, Roadwarden", "pos": Vector2(3.5, -3.5)}, {"id": "isk", "name": "Isk, Tinker", "pos": Vector2(-4.5, 4.5)}]

class Chunk:
	var type := PackedByteArray()
	var biome := PackedByteArray()
	var solid := PackedByteArray()
	var props: Array = []

static var _noise: Array = []
static var _chunks: Dictionary = {}
static var _lairs: Array = []
static var _ways: Array = []
static var _places: Array = []
## What each house is for. pos is the doorstep.
const SERVICES := [
	{"kind": "market", "i": 0, "name": "Market", "pos": Vector2(-8.5, -4.4)}, {"kind": "loom", "i": 1, "name": "Weaver", "pos": Vector2(9.5, -5.4)},
	{"kind": "brewery", "i": 2, "name": "Brewery", "pos": Vector2(-9.5, 5.4)}, {"kind": "foundry", "i": 3, "name": "Foundry", "pos": Vector2(9.5, 6.4)}]

static func setup() -> void:
	if _noise.size(): return
	for f in [0.011, 0.011, 0.035, 0.07]:
		var n := FastNoiseLite.new()
		n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		n.seed = SEED + _noise.size() * 97
		n.frequency = f
		n.fractal_octaves = 3
		_noise.append(n)
	_lairs = [
		{"pos": Vector2(84.5, road_z(84)), "level": 5, "name": "Old Tollmaw"},
		{"pos": Vector2(road_x(125), 125.5), "level": 9, "name": "Tollmaw the Drowned"},
		{"pos": Vector2(-164.5, road_z(-165)), "level": 13, "name": "Tollmaw Ashtongue"},
		{"pos": Vector2(road_x(-210), -209.5), "level": 18, "name": "The First Bell"}]

	_ways = [{"name": "Lantern Cross", "pos": Vector2(-1.5, 8.5)}, {"name": "Emberleaf Causeway", "pos": Vector2(58.5, road_z(58.5) + 1.6)},
		{"name": "Southmere", "pos": Vector2(road_x(98.5) + 1.6, 98.5)}, {"name": "Westmarch", "pos": Vector2(-136.5, road_z(-136.5) + 1.6)}, {"name": "Northern Toll", "pos": Vector2(road_x(-180.5) + 1.6, -180.5)}]
	for i in 5: _places.append({"kind": "way", "i": i, "name": _ways[i].name, "pos": _ways[i].pos})
	_places.append_array(SERVICES)

static func ways() -> Array: return _ways
static func places() -> Array: return _places
static func lairs() -> Array: return _lairs
## Standing stones around a boss arena, with gaps where the roads pass.
static func stones(l: Dictionary) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for k in 12: out.append(Vector2i((l.pos + Vector2.from_angle((k + 0.5) * TAU / 12.0) * 8.0).floor()))
	return out
static func road_z(x: float) -> float: return 7.0 * sin(x * 0.045) + 3.0 * sin(x * 0.11)
static func road_x(z: float) -> float: return 8.0 * sin(z * 0.04) + 2.5 * sin(z * 0.13)

static func rnd(x: int, z: int, s := 0) -> float:
	var n := (x * 374761393 + z * 668265263 + s * 1274126177 + SEED) & 0xffffffff
	n = ((n ^ (n >> 13)) * 1274126177) & 0xffffffff
	n = ((n ^ (n >> 16)) * 2246822519) & 0xffffffff
	return float(n ^ (n >> 14)) / 4294967296.0

## The hand-placed regions of the world: name, centre, biome. Every spot belongs to the nearest centre,
## with borders bent by noise so they look natural.
const REGIONS := [
	["Lantern Vale", Vector2(0, 0), 0], ["Emberleaf Wood", Vector2(82, -8), 1], ["Bellmoss Downs", Vector2(12, -92), 0], ["Saltglass Shore", Vector2(-10, 100), 2],
	["Mothwing Hollow", Vector2(-86, 12), 1], ["Sootfen", Vector2(-172, -8), 3], ["Paleroot Steppe", Vector2(-98, -112), 2], ["The Quiet Kiln", Vector2(14, -196), 3],
	["Thistlemere", Vector2(-104, 122), 0], ["Coppercrown", Vector2(116, -128), 1], ["Rimewhistle", Vector2(196, -44), 2], ["Ashbloom Reach", Vector2(112, 104), 3],
	["Far Tamsin", Vector2(196, 92), 0], ["Drownbell Coast", Vector2(24, 196), 2], ["Old Quarrel", Vector2(-196, -190), 0], ["Cindermaw", Vector2(-190, 190), 3], ["Last Orchard", Vector2(190, -196), 1], ["Tollers' Rest", Vector2(180, 196), 1]]

static func region_at(x: int, z: int, among: Array = REGIONS) -> Array:
	var p := Vector2(x, z)
	if p.length() > 34.0: p += Vector2(_noise[0].get_noise_2d(x, z), _noise[1].get_noise_2d(x, z)) * 34.0 + Vector2(rnd(x, z, 90) - 0.5, rnd(x, z, 91) - 0.5) * 1.6
	var best: Array = among[0]; var d := INF
	for r in among:
		var e := p.distance_squared_to(r[1])
		if e < d: d = e; best = r
	return best
static func biome_at(x: int, z: int) -> int: return region_at(x, z)[2]
## Only the regions that could reach this chunk, so tiles have less to compare.
static func regions_near(c: Vector2) -> Array:
	var d := INF
	for r in REGIONS: d = minf(d, c.distance_to(r[1]))
	return REGIONS.filter(func(r): return c.distance_to(r[1]) < d + 110.0)
static func place_name(p: Vector2) -> String: return "Lantern Cross" if in_town(p) else region_at(floori(p.x), floori(p.y))[0]

static func tile_type(x: int, z: int) -> int:
	var p := Vector2(x + 0.5, z + 0.5)
	var r := p.length()
	if r < TOWN_R - 4.0: return PLAZA
	for l in _lairs:
		if p.distance_to(l.pos) < 9.0: return PLAZA
	for w in _ways:
		if p.distance_to(w.pos) < 2.6: return ROAD
	if absf(p.y - road_z(p.x)) < 1.6 or absf(p.x - road_x(p.y)) < 1.6: return ROAD
	if r > TOWN_R + 4.0:
		if _noise[2].get_noise_2d(x, z) < -0.27: return WATER
		if _noise[3].get_noise_2d(x, z) > 0.36: return ROCK
	return GROUND

static func height(x: int, z: int, t: int) -> float:
	if t == WATER: return -0.8
	if t == ROCK: return 0.7 + floorf((_noise[3].get_noise_2d(x, z) - 0.36) * 14.0) * 0.5 + rnd(x, z, 3) * 0.25
	return 0.0

## Pure function: safe to call from worker threads.
static func generate(cx: int, cz: int) -> Chunk:
	var c := Chunk.new()
	var n := CHUNK * CHUNK
	var near := regions_near(Vector2(cx + 0.5, cz + 0.5) * CHUNK)
	c.type.resize(n); c.biome.resize(n); c.solid.resize(n)
	for j in CHUNK:
		for i in CHUNK:
			var x := cx * CHUNK + i
			var z := cz * CHUNK + j
			var k := j * CHUNK + i
			var t := tile_type(x, z)
			var b: int = region_at(x, z, near)[2]
			var solid := t == WATER or t == ROCK
			for h in HOUSES:
				if absi(x - h.x) <= 2 and absi(z - h.y) <= 2: solid = true
			if x >= -1 and x <= 0 and z >= -1 and z <= 0: solid = true
			for w in _ways:
				if Vector2i(w.pos.floor()) == Vector2i(x, z): solid = true
			if t == PLAZA:
				for l in _lairs:
					if l.pos.distance_squared_to(Vector2(x, z)) < 120.0 and stones(l).has(Vector2i(x, z)):
						solid = true; c.props.append({"kind": "stone", "x": x, "z": z, "biome": b, "v": rnd(x, z, 6)})
			if t == GROUND and not solid:
				var q := rnd(x, z, 5)
				var tree: float = [0.035, 0.1, 0.018, 0.045][b]
				var kind := ""
				if q < tree: kind = "tree"
				elif q < tree + 0.012: kind = "boulder"
				elif q < tree + 0.13: kind = "tuft"
				if kind != "":
					c.props.append({"kind": kind, "x": x, "z": z, "biome": b, "v": rnd(x, z, 6)})
					solid = kind != "tuft"
			c.type[k] = t; c.biome[k] = b; c.solid[k] = 1 if solid else 0
	return c

static func chunk(cx: int, cz: int) -> Chunk:
	var key := Vector2i(cx, cz)
	var c: Chunk = _chunks.get(key)
	if c == null:
		c = generate(cx, cz)
		_chunks[key] = c
	return c

static func solid(x: int, z: int) -> bool:
	return chunk(x >> 4, z >> 4).solid[(z & 15) * 16 + (x & 15)] == 1
static func solid_at(p: Vector2) -> bool: return solid(floori(p.x), floori(p.y))
static func level_at(p: Vector2) -> int: return maxi(1, 1 + int((p.length() - 20.0) / 14.0))
static func in_town(p: Vector2) -> bool: return p.length() < TOWN_R

## Push a circle out of solid tiles. Returns [position, touched].
static func collide(p: Vector2, r := 0.28) -> Array:
	var hit := false
	for _pass in 2:
		var f := Vector2i(floori(p.x), floori(p.y))
		for z in range(f.y - 1, f.y + 2):
			for x in range(f.x - 1, f.x + 2):
				if not solid(x, z): continue
				var q := Vector2(clampf(p.x, x, x + 1), clampf(p.y, z, z + 1))
				var d := p.distance_to(q)
				if d >= r: continue
				hit = true
				if d > 0.0001: p = q + (p - q) / d * r
				else:
					var best := INF
					var out := p
					for o in [[Vector2(x - r, p.y), Vector2i(x - 1, z)], [Vector2(x + 1 + r, p.y), Vector2i(x + 1, z)], [Vector2(p.x, z - r), Vector2i(x, z - 1)], [Vector2(p.x, z + 1 + r), Vector2i(x, z + 1)]]:
						var e: float = p.distance_to(o[0])
						if e < best and not solid(o[1].x, o[1].y): best = e; out = o[0]
					p = out
	return [p, hit]

static func clear_line(a: Vector2, b: Vector2, r := 0.3) -> bool:
	var d := a.distance_to(b)
	if d < 0.001: return true
	var u := (b - a) / d
	var side := Vector2(-u.y, u.x) * r
	var n := ceili(d / 0.2)
	for i in n + 1:
		var p := a + u * (d * i / n)
		if solid_at(p + side) or solid_at(p - side): return false
	return true

## Path as points. Ends at the closest reachable spot when the goal is blocked.
static func path(a: Vector2, b: Vector2) -> PackedVector2Array:
	if a.distance_to(b) > 40.0: b = a + (b - a).limit_length(40.0)
	if not solid_at(b) and clear_line(a, b): return PackedVector2Array([b])
	var s := Vector2i(a.floor())
	var g := Vector2i(b.floor())
	var grid := AStarGrid2D.new()
	grid.region = Rect2i(s, Vector2i.ONE).merge(Rect2i(g, Vector2i.ONE)).grow(10)
	grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	grid.update()
	for z in range(grid.region.position.y, grid.region.end.y):
		for x in range(grid.region.position.x, grid.region.end.x):
			if solid(x, z): grid.set_point_solid(Vector2i(x, z))
	grid.set_point_solid(s, false)
	var ids := grid.get_id_path(s, g, true)
	var pts := PackedVector2Array()
	for i in range(1, ids.size()): pts.append(Vector2(ids[i]) + Vector2(0.5, 0.5))
	if pts.size() and ids[-1] == g: pts[-1] = b
	var out := PackedVector2Array()
	var cur := a
	var i := 0
	while i < pts.size():
		var j := mini(pts.size() - 1, i + 24)
		while j > i and not clear_line(cur, pts[j]): j -= 1
		cur = pts[j]; out.append(cur); i = j + 1
	return out

static func cells(shape: String, size: int, c: Vector2i) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for z in range(-size, size + 1):
		for x in range(-size, size + 1):
			var m := absi(x) + absi(z)
			if m > size: continue
			if shape == "cross" and x != 0 and z != 0: continue
			if shape == "ring" and m <= size - 2: continue
			out.append(c + Vector2i(x, z))
	return out

static func in_cells(list: Array, p: Vector2, r := 0.25) -> bool:
	for c in list:
		if p.x > c.x - r and p.x < c.x + 1 + r and p.y > c.y - r and p.y < c.y + 1 + r: return true
	return false
