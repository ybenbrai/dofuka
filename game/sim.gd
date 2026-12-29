extends RefCounted
## The authoritative game. Runs only on the host; knows nothing about rendering or sockets.

const D := preload("res://game/data.gd")
const W := preload("res://game/world.gd")

class Ent:
	var id := 0
	var player := false
	var kind := ""        # class id or monster id
	var name := ""
	var pos := Vector2.ZERO
	var face := 0.0
	var r := 0.3
	var level := 1
	var hp := 1.0
	var max_hp := 1.0
	var speed := 4.0
	var shield := 0.0
	var shield_t := 0.0
	var stun := 0.0
	var slow := 0.0
	var push := Vector2.ZERO # remaining displacement
	var push_speed := 16.0
	var push_src := 0
	var push_dash := {}   # set while a dash moves this entity
	var path := PackedVector2Array()
	var target := 0
	var aa_cd := 0.0
	var cast := {}
	var dead := false
	var moving := false
	var repath := 0.0
	# monsters
	var home := Vector2.ZERO
	var pack := Vector2i.ZERO
	var lair := -1
	var returning := false
	var wander := 2.0
	var step := 0
	# players
	var save := {}
	var ap := 8.0
	var cds := [0.0, 0.0, 0.0, 0.0]
	var respawn := 0.0
	var recall := 0.0
	var potion_cd := 0.0
	var bonus := {}
	var dirty := true

var ents := {}
var events: Array = []  # [kind, position, ...]
var bolts: Array = []
var zones: Array = []
var packs := {}         # chunk -> time it may spawn again (INF while alive)
var lair_t := [0.0, 0.0, 0.0, 0.0]
var time := 0.0
var rng := RandomNumberGenerator.new()
var _next := 1
var _spawn_t := 0.0

func _init() -> void:
	W.setup()
	rng.randomize()

func emit(kind: String, pos: Vector2, data: Array = []) -> void:
	events.append([kind, pos] + data)

# ---------------------------------------------------------------- players

static func new_save(cls: String) -> Dictionary:
	return {"name": "", "dye": 0, "cls": cls, "level": 5, "xp": 0, "gold": 200, "points": 16, "potions": 6, # strong enough for the first boss
		 "stats": {"vigor": 0, "might": 0, "focus": 0, "stride": 0},
		"bag": [], "gear": {}, "quest": 0, "progress": 0, "accepted": false, "ways": [0], "x": W.SPAWN.x, "z": W.SPAWN.y}

func add_player(pname: String, save: Dictionary) -> Ent:
	var e := Ent.new()
	e.id = _next; _next += 1
	e.player = true; e.name = pname; e.save = save; e.kind = save.cls
	e.pos = Vector2(save.x, save.z)
	if W.solid_at(e.pos): e.pos = W.SPAWN
	ents[e.id] = e
	refresh(e)
	e.hp = e.max_hp
	return e

func refresh(e: Ent) -> void:
	var c: Dictionary = D.CLASSES[e.kind]
	e.bonus = {}
	for s in D.STATS:
		var v: float = e.save.stats[s]
		for slot in e.save.gear: v += e.save.gear[slot].stats.get(s, 0)
		e.bonus[s] = v
	e.level = e.save.level
	var frac := e.hp / e.max_hp
	e.max_hp = c.hp + 26.0 * (e.level - 1) + 9.0 * e.bonus.vigor
	e.hp = minf(e.max_hp, frac * e.max_hp)
	e.speed = c.speed * (1.0 + 0.01 * minf(e.bonus.stride, 40))
	e.dirty = true

func power(e: Ent) -> float:
	if e.player: return (1.0 + 0.12 * (e.level - 1)) * (1.0 + 0.03 * e.bonus.might)
	return 1.0 + 0.15 * (e.level - 1)

func command(id: int, op: String, a: Array) -> void:
	var e: Ent = ents.get(id)
	if e == null or not e.player: return
	match op:
		"move":
			if a.size() == 1 and a[0] is Vector2 and a[0].is_finite() and not e.dead:
				e.target = 0; e.recall = 0.0; e.path = W.path(e.pos, a[0])
		"attack":
			if a.size() == 1 and a[0] is int and not e.dead:
				var t: Ent = ents.get(a[0])
				if t and not t.player and not t.dead: e.target = t.id; e.recall = 0.0; e.repath = 0.0
		"stop": e.path.clear(); e.target = 0
		"cast":
			if a.size() == 2 and a[0] is int and a[0] >= 0 and a[0] < 4 and a[1] is Vector2 and a[1].is_finite(): begin_cast(e, a[0], a[1])
		"stat":
			if a.size() == 1 and a[0] in D.STATS and e.save.points > 0:
				e.save.points -= 1; e.save.stats[a[0]] += 1; refresh(e)
		"equip":
			if a.size() == 1 and a[0] is int and a[0] >= 0 and a[0] < e.save.bag.size():
				var it: Dictionary = e.save.bag[a[0]]
				e.save.bag.remove_at(a[0])
				if e.save.gear.has(it.slot): e.save.bag.append(e.save.gear[it.slot])
				e.save.gear[it.slot] = it; refresh(e)
		"sell":
			if a.size() == 1 and a[0] is int and a[0] >= 0 and a[0] < e.save.bag.size():
				e.save.gold += e.save.bag[a[0]].price; e.save.bag.remove_at(a[0]); e.dirty = true
		"buy":
			if (near_npc(e, 1) or near_place(e, "brewery")) and e.save.gold >= 15: e.save.gold -= 15; e.save.potions += 1; e.dirty = true
		"trade": # a surprise piece of gear for your level
			var cost := trade_cost(e.level)
			if near_place(e, "market") and e.save.gold >= cost and e.save.bag.size() < 20:
				var it := roll_item(e.level + 1, false)
				e.save.gold -= cost; e.save.bag.append(it); e.dirty = true; emit("loot", e.pos, [e.id, it.name, it.rarity])
		"improve":
			if a.size() == 1 and a[0] is String and e.save.gear.has(a[0]) and near_place(e, "foundry" if a[0] in ["weapon", "ring"] else "loom"):
				var it: Dictionary = e.save.gear[a[0]]; var cost := improve_cost(it)
				if it.get("plus", 0) < 10 and e.save.gold >= cost:
					var best: String = it.stats.keys()[0]
					for k in it.stats: if it.stats[k] > it.stats[best]: best = k
					e.save.gold -= cost; it.plus = int(it.get("plus", 0)) + 1; it.stats[best] += 1 + it.rarity; it.price += 5; refresh(e); emit("improve", e.pos, [e.id, it.name, it.plus])
		"travel":
			if a.size() == 1 and a[0] is int and a[0] in e.save.ways and not e.dead and e.cast.is_empty() and near_place(e, "way"):
				var to: Vector2 = W.collide(W.ways()[a[0]].pos + Vector2(1.2, 1.2))[0]
				emit("blink", e.pos, [e.id, to, "gale"]); e.pos = to; e.path.clear(); e.target = 0; e.push = Vector2.ZERO
		"potion":
			if not e.dead and e.save.potions > 0 and e.potion_cd <= 0.0 and e.hp < e.max_hp:
				e.save.potions -= 1; e.potion_cd = 12.0; heal(e, e.max_hp * 0.4); e.dirty = true
		"recall":
			if not e.dead and e.cast.is_empty(): e.path.clear(); e.target = 0; e.recall = 4.0; emit("recall", e.pos, [e.id])
		"quest":
			if near_npc(e, 0): quest_talk(e)
		"class":
			if a.size() == 1 and a[0] is String and D.CLASSES.has(a[0]) and W.in_town(e.pos) and not e.dead:
				e.kind = a[0]; e.save.cls = a[0]; e.cds = [0.0, 0.0, 0.0, 0.0]; e.cast = {}; refresh(e); emit("class", e.pos, [e.id, e.kind])

func near_npc(e: Ent, i: int) -> bool: return e.pos.distance_to(W.NPCS[i].pos) < 4.0

func near_place(e: Ent, kind: String) -> bool: return W.places().any(func(p): return p.kind == kind and p.pos.distance_to(e.pos) < 4.0)
static func trade_cost(level: int) -> int: return 40 + 20 * level
static func improve_cost(it: Dictionary) -> int: return 25 * (int(it.get("plus", 0)) + 1) * (int(it.rarity) + 1)

func quest_talk(e: Ent) -> void:
	var s := e.save
	var q: Dictionary = D.QUESTS[mini(s.quest, D.QUESTS.size() - 1)]
	if not s.accepted: s.accepted = true; s.progress = 0
	elif s.progress >= q.n:
		s.gold += q.gold; s.accepted = false; s.progress = 0
		if s.quest < D.QUESTS.size() - 1: s.quest += 1
		emit("quest", e.pos, [e.id, q.title])
		gain_xp(e, q.xp)
	e.dirty = true

func gain_xp(e: Ent, n: int) -> void:
	e.save.xp += n; e.dirty = true
	while e.save.xp >= D.xp_need(e.save.level):
		e.save.xp -= D.xp_need(e.save.level)
		e.save.level += 1; e.save.points += 4
		refresh(e); e.hp = e.max_hp
		emit("level", e.pos, [e.id, e.save.level])

func roll_item(level: int, boss: bool) -> Dictionary:
	var q := rng.randf() + (0.35 if boss else 0.0)
	var rar := 3 if q > 0.985 else 2 if q > 0.88 else 1 if q > 0.6 else 0
	var slot: String = D.SLOTS[rng.randi() % 4]
	var budget := int(ceilf((2.0 + level * 0.7) * D.RARITY[rar][2]))
	var stats := {}
	for i in budget:
		var s: String = D.STATS[rng.randi() % 4]
		if stats.size() >= 1 + rar and not stats.has(s): s = stats.keys()[0]
		stats[s] = stats.get(s, 0) + 1
	return {"name": D.ITEM_NAMES[slot][rng.randi() % 4], "slot": slot, "rarity": rar, "stats": stats, "price": budget * 3}

# ---------------------------------------------------------------- spells

func begin_cast(e: Ent, i: int, at: Vector2) -> void:
	if e.dead or e.stun > 0.0 or not e.cast.is_empty() or e.push != Vector2.ZERO: return
	var s: Dictionary = D.CLASSES[e.kind].spells[i]
	if e.cds[i] > 0.0: emit("deny", e.pos, [e.id, "Not ready"]); return
	if e.ap < s.ap: emit("deny", e.pos, [e.id, "Not enough AP"]); return
	e.ap -= s.ap
	e.cds[i] = s.cd
	e.recall = 0.0
	if at.distance_to(e.pos) > 0.05: e.face = (at - e.pos).angle()
	e.cast = {"s": s, "at": at, "t": 0.16}
	e.dirty = true
	emit("cast", e.pos, [e.id, i])

func release(e: Ent, s: Dictionary, at: Vector2) -> void:
	var dir := (at - e.pos).normalized() if at.distance_to(e.pos) > 0.05 else Vector2.from_angle(e.face)
	var elem: String = D.CLASSES[e.kind].elem
	match s.type:
		"bolt":
			var n: int = s.get("count", 1)
			for k in n: fire(e, s, dir.rotated((k - (n - 1) / 2.0) * s.get("spread", 0.0)), elem)
		"zone":
			var c := e.pos + (at - e.pos).limit_length(s.range)
			add_zone(e, s, Vector2i(c.floor()), elem)
		"cone":
			emit("cone", e.pos, [dir.angle(), s.range, s.angle, elem])
			for t in foes(e):
				var d: Vector2 = t.pos - e.pos
				if d.length() < s.range + t.r and absf(dir.angle_to(d)) < s.angle: strike(e, t, s, s.dmg, dir, elem)
		"dash":
			var v: Vector2 = (-dir if s.get("back", false) else dir) * minf(s.range, s.range if s.get("back", false) else maxf(1.5, at.distance_to(e.pos)))
			if s.has("leave"): add_zone(e, s.leave, Vector2i(e.pos.floor()), elem)
			e.path.clear(); e.push = v; e.push_speed = s.speed; e.push_dash = {"s": s, "hit": {}, "dir": v.normalized()}
		"blink":
			var goal := e.pos + (at - e.pos).limit_length(s.range)
			var from := e.pos
			while W.solid_at(goal) and goal.distance_to(from) > 0.4: goal = goal.move_toward(from, 0.25)
			e.pos = W.collide(goal)[0]; e.path.clear()
			emit("blink", from, [e.id, e.pos, elem])
			add_zone(e, {"shape": "diamond", "size": s.nova, "dmg": s.dmg, "push": s.push, "delay": 0.0}, Vector2i(e.pos.floor()), elem)

func fire(e: Ent, s: Dictionary, dir: Vector2, elem: String) -> void:
	var b := {"id": _next, "src": e.id, "pos": e.pos + dir * 0.4, "dir": dir, "left": float(s.range), "s": s, "hit": {}, "elem": elem}
	_next += 1
	bolts.append(b)
	emit("bolt", b.pos, [b.id, dir, s.speed, s.range, s.width, elem])

func add_zone(e: Ent, s: Dictionary, c: Vector2i, elem: String) -> void:
	var z := {"src": e.id, "s": s, "cells": W.cells(s.shape, s.size, c), "c": Vector2(c) + Vector2(0.5, 0.5), "t": float(s.get("delay", 0.0)), "ticks": s.get("ticks", 0), "burst": true, "elem": elem}
	zones.append(z)
	emit("zone", z.c, [z.cells, z.t, z.ticks * s.get("every", 0.0), elem, not e.player])

func foes(e: Ent) -> Array: return ents.values().filter(func(o): return o.player != e.player and not o.dead)
func allies(e: Ent) -> Array: return ents.values().filter(func(o): return o.player == e.player and not o.dead)

func strike(src: Ent, t: Ent, s: Dictionary, dmg: float, dir: Vector2, elem: String) -> void:
	if t.dead: return
	var boss: bool = not t.player and D.MOBS[t.kind].has("boss")
	var k := 0.3 if boss else 1.0
	if s.get("stun", 0.0) > 0.0: t.stun = maxf(t.stun, s.stun * k)
	if s.get("slow", 0.0) > 0.0: t.slow = maxf(t.slow, s.slow)
	var p: float = s.get("push", 0.0)
	if p != 0.0 and not boss:
		if p < 0.0: dir = (src.pos - t.pos).normalized(); p = minf(-p, maxf(0.0, src.pos.distance_to(t.pos) - 1.1))
		t.push = dir * p; t.push_speed = 16.0; t.push_src = src.id; t.push_dash = {}; t.path.clear()
		if not t.player: t.cast = {}
	if dmg > 0.0: damage(src, t, dmg * power(src), elem)

func damage(src: Ent, t: Ent, n: float, elem: String, impact := false) -> void:
	if t.dead or t.returning: return
	var crit := src.player and not impact and rng.randf() < 0.1
	if crit: n *= 1.5
	if not t.player and D.MOBS[t.kind].weak == elem: n *= 1.3
	n = roundf(n * rng.randf_range(0.93, 1.07))
	var soak := minf(t.shield, n)
	t.shield -= soak
	t.hp -= n - soak
	t.recall = 0.0
	emit("dmg", t.pos, [t.id, int(n), elem, crit, impact])
	if not t.player:
		for o in ents.values():
			if not o.player and not o.dead and o.target == 0 and not o.returning and ((o.pack == t.pack and o.lair == t.lair) or o == t): o.target = src.id
	if t.hp <= 0.0: die(t, src)

func heal(t: Ent, n: float) -> void:
	n = roundf(minf(n, t.max_hp - t.hp))
	if n < 1.0 or t.dead: return
	t.hp += n
	emit("heal", t.pos, [t.id, int(n)])

func die(t: Ent, _src: Ent) -> void:
	t.hp = 0.0; t.dead = true; t.path.clear(); t.cast = {}; t.push = Vector2.ZERO
	emit("die", t.pos, [t.id])
	if t.player:
		t.respawn = 5.0; t.dirty = true
		return
	var m: Dictionary = D.MOBS[t.kind]
	var boss: bool = m.has("boss")
	# Everyone nearby gets full experience and their own loot, so playing together never costs you.
	for p in ents.values():
		if not p.player or p.pos.distance_to(t.pos) > 28.0: continue
		p.save.gold += int(m.gold * (1.0 + 0.2 * (t.level - 1)) * rng.randf_range(0.8, 1.3))
		var q: Dictionary = D.QUESTS[mini(p.save.quest, D.QUESTS.size() - 1)]
		if p.save.accepted and p.save.progress < q.n and (q.what == "" or q.what == t.kind): p.save.progress += 1
		for k in (2 if boss else 1):
			if (boss or rng.randf() < 0.16) and p.save.bag.size() < 20:
				var it := roll_item(t.level, boss)
				p.save.bag.append(it)
				emit("loot", t.pos, [p.id, it.name, it.rarity])
		gain_xp(p, int(m.xp * (1.0 + 0.25 * (t.level - 1))))
	if t.lair >= 0: lair_t[t.lair] = time + 120.0
	ents.erase(t.id)
	if t.lair < 0 and not ents.values().any(func(o): return not o.player and o.lair < 0 and o.pack == t.pack): packs[t.pack] = time + 90.0

# ---------------------------------------------------------------- monsters

func spawn_mob(kind: String, pos: Vector2, level: int, pack: Vector2i, lair := -1) -> Ent:
	var m: Dictionary = D.MOBS[kind]
	var e := Ent.new()
	e.id = _next; _next += 1
	e.kind = kind; e.name = m.name; e.level = level; e.r = m.r; e.speed = m.speed
	e.pos = W.collide(pos, minf(m.r, 0.45))[0]; e.home = e.pos; e.pack = pack; e.lair = lair
	if lair >= 0: e.name = W.lairs()[lair].name
	var helpers := ents.values().filter(func(o): return o.player and o.pos.distance_to(pos) < 45.0).size()
	e.max_hp = m.hp * (1.0 + 0.28 * (level - 1)) * (1.0 + 0.5 * maxi(0, helpers - 1))
	e.hp = e.max_hp; e.wander = rng.randf_range(1, 5); e.aa_cd = rng.randf_range(0, 1); e.face = rng.randf() * TAU
	ents[e.id] = e
	return e

func populate() -> void:
	var ps := ents.values().filter(func(o): return o.player)
	for p in ps:
		var c := Vector2i((p.pos / W.CHUNK).floor())
		for z in range(c.y - 2, c.y + 3):
			for x in range(c.x - 2, c.x + 3):
				var key := Vector2i(x, z)
				if packs.get(key, 0.0) > time: continue
				var at := Vector2(x + 0.5, z + 0.5) * W.CHUNK
				if at.length() < 26.0 or W.rnd(x, z, 40) > 0.62: continue
				if ps.any(func(o): return o.pos.distance_to(at) < 15.0): continue
				at += Vector2(W.rnd(x, z, 41) - 0.5, W.rnd(x, z, 42) - 0.5) * 7.0
				var i := Vector2i(at.floor())
				if W.lairs().any(func(l): return l.pos.distance_to(at) < 14.0) or W.solid(i.x, i.y): continue
				packs[key] = INF
				var table: Array = D.PACKS[W.biome_at(i.x, i.y)]
				for k in 2 + int(W.rnd(x, z, 43) * 3.0):
					var spot := at + Vector2.from_angle(k * 2.1) * 1.6
					if not W.solid_at(spot): spawn_mob(table[rng.randi() % table.size()], spot, W.level_at(at), key)
		for i in 4: # a welcome pack on each road, in sight of town
			var key := Vector2i(2000 + i, 0)
			var gate: Vector2 = [Vector2(25, W.road_z(25)), Vector2(W.road_x(25), 25), Vector2(-25, W.road_z(-25)), Vector2(W.road_x(-25), -25)][i]
			if packs.get(key, 0.0) > time or p.pos.distance_to(gate) > 40.0 or ps.any(func(o): return o.pos.distance_to(gate) < 9.0): continue
			packs[key] = INF
			for k in 4: spawn_mob(["dripling", "lampwing", "dripling", "thistlejack"][k], gate + Vector2.from_angle(k * TAU / 4.0) * 1.1, 3, key)
		for l in 4:
			if lair_t[l] <= time and p.pos.distance_to(W.lairs()[l].pos) < 34.0:
				lair_t[l] = INF
				spawn_mob("tollmaw", W.lairs()[l].pos, W.lairs()[l].level, Vector2i(9999, l), l)
	for e in ents.values():
		if e.player or ps.any(func(o): return o.pos.distance_to(e.pos) < 52.0): continue
		ents.erase(e.id)
		if e.lair >= 0: lair_t[e.lair] = 0.0
		else: packs[e.pack] = 0.0

func think(e: Ent, dt: float) -> void:
	var m: Dictionary = D.MOBS[e.kind]
	e.aa_cd -= dt
	if e.returning:
		if e.path.is_empty() or e.pos.distance_to(e.home) < 0.6: e.returning = false; e.hp = e.max_hp; e.path.clear()
		return
	var t: Ent = ents.get(e.target)
	if t == null or t.dead or t.pos.distance_to(e.pos) > 18.0 or e.pos.distance_to(e.home) > 20.0 or W.in_town(e.pos):
		if e.target != 0: e.target = 0; e.path = W.path(e.pos, e.home); e.returning = true; return
		var near := 6.0
		for p in ents.values():
			if p.player and not p.dead and not W.in_town(p.pos) and p.pos.distance_to(e.pos) < near: near = p.pos.distance_to(e.pos); t = p
		if t and not t.dead and near < 6.0:
			for o in ents.values():
				if not o.player and o.pack == e.pack and o.lair == e.lair and o.target == 0: o.target = t.id
			emit("aggro", e.pos, [e.id])
			return
		e.wander -= dt
		if e.wander < 0.0:
			e.wander = rng.randf_range(2.5, 7.0)
			var g := e.home + Vector2.from_angle(rng.randf() * TAU) * rng.randf() * 3.0
			if W.clear_line(e.pos, g): e.path = PackedVector2Array([g])
		return
	var d := e.pos.distance_to(t.pos)
	var reach: float = m.range + (t.r if m.attack == "melee" else 0.0)
	if d <= reach and (m.attack == "melee" or m.attack == "lob" or W.clear_line(e.pos, t.pos, 0.1)):
		e.path.clear()
		e.face = (t.pos - e.pos).angle()
		if e.aa_cd <= 0.0: mob_attack(e, t, m)
	else:
		e.repath -= dt
		if e.repath <= 0.0: e.repath = rng.randf_range(0.35, 0.6); e.path = W.path(e.pos, t.pos)

func mob_attack(e: Ent, t: Ent, m: Dictionary) -> void:
	e.aa_cd = m.cd * rng.randf_range(0.9, 1.2)
	var dir := (t.pos - e.pos).normalized()
	var s := {}
	match m.attack:
		"melee": s = {"type": "melee", "dmg": m.dmg}
		"bolt": s = {"type": "bolt", "dmg": m.dmg, "range": 8.0, "speed": 7.5, "width": 0.3}
		"lob": # the warning tiles are the windup
			add_zone(e, {"shape": "cross", "size": 2, "delay": m.windup, "dmg": m.dmg}, Vector2i(t.pos.floor()), m.elem)
			e.cast = {"s": {"type": "none"}, "at": t.pos, "t": 0.4}; emit("cast", e.pos, [e.id, 0]); return
		"charge":
			s = {"type": "dash", "range": 6.0, "speed": 13.0, "dmg": m.dmg, "push": 2.5}
			emit("line", e.pos, [dir.angle(), 6.0, 0.8, m.windup])
		"boss":
			e.step += 1
			match e.step % 4:
				1: add_zone(e, {"shape": "cross", "size": 7, "delay": 1.0, "dmg": m.dmg}, Vector2i(e.pos.floor()), m.elem)
				2: add_zone(e, {"shape": "diamond", "size": 2, "delay": 0.9, "dmg": m.dmg * 1.1, "push": 3.0}, Vector2i(t.pos.floor()), m.elem)
				3: add_zone(e, {"shape": "ring", "size": 6, "delay": 1.1, "dmg": m.dmg}, Vector2i(e.pos.floor()), m.elem)
				0:
					for k in 2: spawn_mob("dripling", e.pos + Vector2.from_angle(rng.randf() * TAU) * 2.5, maxi(1, e.level - 2), e.pack, -1).target = t.id
			e.cast = {"s": {"type": "none"}, "at": t.pos, "t": 0.9}; emit("cast", e.pos, [e.id, 0]); return
	e.cast = {"s": s, "at": e.pos + dir * m.range, "t": m.windup, "mob": true, "victim": t.id}
	emit("cast", e.pos, [e.id, 0])

# ---------------------------------------------------------------- tick

func tick(dt: float) -> void:
	time += dt
	_spawn_t -= dt
	if _spawn_t <= 0.0: _spawn_t = 0.5; populate()
	for e in ents.values():
		if e.dead and not e.player: continue
		if e.player and not tick_player(e, dt): continue
		e.stun = maxf(0.0, e.stun - dt); e.slow = maxf(0.0, e.slow - dt)
		e.shield_t -= dt
		if e.shield_t <= 0.0: e.shield = 0.0
		e.moving = false
		if e.push != Vector2.ZERO: tick_push(e, dt); continue
		if e.stun > 0.0: continue
		if not e.cast.is_empty(): tick_cast(e, dt); continue
		if e.player: chase(e, dt)
		else: think(e, dt)
		if e.cast.is_empty(): walk(e, dt)
	separate()
	tick_bolts(dt)
	tick_zones(dt)

func tick_player(e: Ent, dt: float) -> bool:
	if e.dead:
		e.respawn -= dt
		if e.respawn <= 0.0: e.dead = false; e.pos = W.SPAWN; e.hp = e.max_hp; e.ap = D.AP_MAX; e.dirty = true; emit("spawn", e.pos, [e.id])
		return false
	e.ap = minf(D.AP_MAX, e.ap + dt * D.AP_REGEN * (1.0 + 0.03 * e.bonus.focus))
	for i in 4: e.cds[i] = maxf(0.0, e.cds[i] - dt)
	e.potion_cd = maxf(0.0, e.potion_cd - dt); e.aa_cd -= dt
	e.hp = minf(e.max_hp, e.hp + dt * e.max_hp * (0.12 if W.in_town(e.pos) else 0.004))
	if e.recall > 0.0:
		e.recall -= dt
		if e.recall <= 0.0: emit("blink", e.pos, [e.id, W.SPAWN, "gale"]); e.pos = W.SPAWN
	e.save.x = e.pos.x; e.save.z = e.pos.y
	for i in 5:
		if e.pos.distance_to(W.ways()[i].pos) < 5.0 and not i in e.save.ways: e.save.ways.append(i); e.dirty = true; emit("found", e.pos, [e.id, W.ways()[i].name])
	return true

func chase(e: Ent, dt: float) -> void:
	var t: Ent = ents.get(e.target)
	if t == null: e.target = 0; return
	var c: Dictionary = D.CLASSES[e.kind]
	if e.pos.distance_to(t.pos) <= c.aa_range + t.r:
		e.path.clear()
		e.face = (t.pos - e.pos).angle()
		if e.aa_cd <= 0.0:
			e.aa_cd = c.aa_time
			emit("swing", e.pos, [e.id, t.id, c.aa_range > 3.0, c.elem])
			e.ap = minf(D.AP_MAX, e.ap + 0.5) # weaving attacks between spells pays for them
			damage(e, t, c.aa_dmg * power(e), c.elem)
	else:
		e.repath -= dt
		if e.repath <= 0.0: e.repath = 0.25; e.path = W.path(e.pos, t.pos)

func walk(e: Ent, dt: float) -> void:
	var left := e.speed * dt * (0.55 if e.slow > 0.0 else 1.0) * (1.6 if e.returning else 1.0)
	var from := e.pos
	while left > 0.0 and not e.path.is_empty():
		var d := e.pos.distance_to(e.path[0])
		if d <= left: e.pos = e.path[0]; e.path.remove_at(0); left -= d
		else: e.pos = e.pos.move_toward(e.path[0], left); left = 0.0
	if e.pos == from: return
	e.moving = true
	e.face = (e.pos - from).angle()
	e.pos = W.collide(e.pos)[0]
	if e.pos.distance_to(from) < 0.002: e.path.clear()

func tick_push(e: Ent, dt: float) -> void:
	var d := minf(e.push.length(), e.push_speed * dt)
	var u := e.push.normalized()
	var res := W.collide(e.pos + u * d)
	var hit: bool = res[1] and (res[0] - e.pos).dot(u) < d * 0.5
	e.pos = res[0]
	var rest := e.push.length() - d
	e.push = u * rest if rest > 0.01 else Vector2.ZERO
	if not e.push_dash.is_empty():
		var s: Dictionary = e.push_dash.s
		if s.has("dmg"):
			for t in foes(e):
				if e.push_dash.hit.has(t.id) or t.pos.distance_to(e.pos) > t.r + 0.7: continue
				e.push_dash.hit[t.id] = true
				strike(e, t, s, s.dmg, e.push_dash.dir, D.CLASSES[e.kind].elem if e.player else D.MOBS[e.kind].elem)
		if hit: e.push = Vector2.ZERO
		if e.push == Vector2.ZERO: e.push_dash = {}
	elif hit: # shoved into something solid: hurts more the more distance was left
		e.push = Vector2.ZERO
		e.stun = maxf(e.stun, 0.6)
		var src: Ent = ents.get(e.push_src)
		if src: damage(src, e, (10.0 + 6.0 * rest) * power(src), "blunt", true)

func tick_cast(e: Ent, dt: float) -> void:
	e.cast.t -= dt
	if e.cast.t > 0.0: return
	var c := e.cast
	e.cast = {}
	if not c.has("mob"):
		if c.s.type != "none": release(e, c.s, c.at)
		return
	var m: Dictionary = D.MOBS[e.kind]
	var dir: Vector2 = (c.at - e.pos).normalized()
	match c.s.type:
		"melee":
			var t: Ent = ents.get(c.victim)
			if t and t.pos.distance_to(e.pos) < m.range + t.r + 0.5: strike(e, t, c.s, c.s.dmg, dir, m.elem)
		"bolt": fire(e, c.s, dir, m.elem)
		"dash": e.push = dir * c.s.range; e.push_speed = c.s.speed; e.push_dash = {"s": c.s, "hit": {}, "dir": dir}

func separate() -> void:
	var mobs := ents.values().filter(func(o): return not o.player and o.push == Vector2.ZERO)
	for i in mobs.size():
		for j in range(i + 1, mobs.size()):
			var d: Vector2 = mobs[j].pos - mobs[i].pos
			var need: float = mobs[i].r + mobs[j].r
			var l := d.length()
			if l >= need or l < 0.001: continue
			var v := d / l * (need - l) * 0.25
			mobs[i].pos = W.collide(mobs[i].pos - v)[0]; mobs[j].pos = W.collide(mobs[j].pos + v)[0]

func tick_bolts(dt: float) -> void:
	for b in bolts:
		var src: Ent = ents.get(b.src)
		if src == null: b.left = 0.0; continue
		var step: float = minf(b.left, b.s.speed * dt)
		var a: Vector2 = b.pos
		b.pos += b.dir * step; b.left -= step
		for t in ents.values():
			if t.dead or t == src or b.hit.has(t.id): continue
			if Geometry2D.get_closest_point_to_segment(t.pos, a, b.pos).distance_to(t.pos) > t.r + b.s.width: continue
			if t.player == src.player:
				if b.s.has("heal"): b.hit[t.id] = true; heal(t, b.s.heal * power(src))
				continue
			b.hit[t.id] = true
			strike(src, t, b.s, b.s.dmg, b.dir, b.elem)
			if not b.s.get("pierce", false): b.left = 0.0; break
		var i := Vector2i(b.pos.floor())
		if W.solid(i.x, i.y) and W.tile_type(i.x, i.y) != W.WATER: b.left = 0.0
		if b.left <= 0.0: emit("bolt_end", b.pos, [b.id, b.elem])
	bolts = bolts.filter(func(b): return b.left > 0.0)

func tick_zones(dt: float) -> void:
	for z in zones.duplicate():
		z.t -= dt
		if z.t > 0.0: continue
		var src: Ent = ents.get(z.src)
		if src == null: z.ticks = -1; continue
		var s: Dictionary = z.s
		var dmg: float = s.get("dmg", 0.0) if z.burst else s.get("tick_dmg", 0.0)
		var mend: float = s.get("heal", 0.0) if z.burst else s.get("tick_heal", 0.0)
		if z.burst: emit("burst", z.c, [z.cells, z.elem])
		for t in foes(src):
			if dmg > 0.0 and W.in_cells(z.cells, t.pos): strike(src, t, s, dmg, (t.pos - z.c).normalized(), z.elem)
		for t in allies(src):
			if not W.in_cells(z.cells, t.pos): continue
			if mend > 0.0: heal(t, mend * power(src))
			if z.burst and s.has("shield"): t.shield = s.shield * power(src); t.shield_t = 5.0; emit("shield", t.pos, [t.id])
		z.burst = false; z.ticks -= 1; z.t = s.get("every", 0.0)
	zones = zones.filter(func(z): return z.ticks >= 0)
