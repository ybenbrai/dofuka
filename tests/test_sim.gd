extends SceneTree
## Run: godot --headless --path . -s tests/test_sim.gd
const Sim := preload("res://game/sim.gd")
const W := preload("res://game/world.gd")
const D := preload("res://game/data.gd")
var fails := 0

func check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok: fails += 1

func run_for(s: Sim, sec: float) -> Array:
	var ev := []
	for i in int(sec * 30.0): s.tick(1.0 / 30.0); ev.append_array(s.events); s.events.clear()
	return ev

func arena(cls: String) -> Array: # a quiet sim with one player and one dummy
	var s := Sim.new()
	s._spawn_t = INF
	var p = s.add_player("A", Sim.new_save(cls))
	p.pos = Vector2(4.5, 0.5)
	var m = s.spawn_mob("shardback", Vector2(7.5, 0.5), 1, Vector2i(500, 0))
	m.hp = 9999.0; m.max_hp = 9999.0; m.stun = 999.0
	return [s, p, m]

func _init() -> void:
	W.setup()
	print("World")
	var count := {}; var bio := {}
	for z in range(-240, 240, 4):
		for x in range(-240, 240, 4):
			count[W.tile_type(x, z)] = count.get(W.tile_type(x, z), 0) + 1
			bio[W.biome_at(x, z)] = bio.get(W.biome_at(x, z), 0) + 1
	print("  tiles ", count, "  biomes ", bio, " of 14400")
	for i in 4: check(bio.get(i, 0) > 700, "biome %s is common enough" % W.BIOMES[i])
	check(count.get(W.WATER, 0) > 400 and count.get(W.ROCK, 0) > 200, "water and rock exist")
	for l in W.lairs():
		var s := Sim.new(); s._spawn_t = INF
		var p = s.add_player("W", Sim.new_save("galestring"))
		p.speed = 40.0
		var ew: bool = absf(l.pos.x) > absf(l.pos.y)
		for i in range(1, 25):
			var a: float = (l.pos.x if ew else l.pos.y) * i / 24.0
			if absf(a) < 4.0: continue
			s.command(p.id, "move", [Vector2(a, W.road_z(a)) if ew else Vector2(W.road_x(a), a)])
			run_for(s, 1.5)
		check(p.pos.distance_to(l.pos) < 3.0, "can walk to " + l.name)
	var t0 := Time.get_ticks_usec()
	for i in 12: W.generate(300 + i, 300)
	print("  chunk generation: %.1f ms" % ((Time.get_ticks_usec() - t0) / 12000.0))

	print("Spells")
	for cls in D.CLASSES:
		for i in 4:
			var r := arena(cls); var s: Sim = r[0]; var p = r[1]; var m = r[2]
			var sp: Dictionary = D.CLASSES[cls].spells[i]
			p.hp = 50.0
			if sp.type == "dash" and not sp.get("back", false): m.pos = Vector2(6.5, 0.5)
			var aim: Vector2 = m.pos
			if sp.get("back", false): m.pos = Vector2(5.5, 0.5)
			if sp.type == "blink": aim = m.pos + Vector2(-0.6, 0)
			var was: Vector2 = p.pos
			s.command(p.id, "cast", [i, aim])
			run_for(s, 2.0)
			var works: bool = m.hp < 9999.0 or (sp.has("shield") and p.shield > 0.0)
			if sp.type in ["dash", "blink"]: works = works and p.pos.distance_to(was) > 0.8
			check(works and p.cds[i] > 0.0 or works and sp.cd < 2.1, "%s: %s" % [cls, sp.name])

	print("Rules")
	var r := arena("brinekeeper"); var s: Sim = r[0]; var p = r[1]; var m = r[2]
	p.pos = Vector2(6.0, -9.0); m.pos = Vector2(6.65, -9.0); m.r = 0.3 # the house starts at x = 7
	s.command(p.id, "cast", [2, m.pos])
	check(run_for(s, 1.0).any(func(e): return e[0] == "dmg" and e[6]), "push into a wall deals impact damage")
	r = arena("cinderwright"); s = r[0]; p = r[1]; m = r[2]
	var pal = s.add_player("B", Sim.new_save("brinekeeper")); pal.pos = p.pos
	p.save.accepted = true; p.save.quest = 3
	m.hp = 1.0; s.command(p.id, "attack", [m.id]); run_for(s, 1.0)
	check(p.save.xp > 0 and pal.save.xp == p.save.xp, "both players earn full experience")
	check(p.save.progress == 1, "quest progress counts")
	p.pos = Vector2(3.5, -2.5); p.save.progress = 15; s.command(p.id, "quest", [])
	check(p.save.level > 1 and p.save.points > 0, "quest reward levels up")
	s.command(p.id, "stat", ["vigor"]); check(p.bonus.vigor == 1.0, "stat point spent")
	p.save.bag.clear(); p.save.bag.append(s.roll_item(5, true)); s.command(p.id, "equip", [0]); check(p.save.gear.size() == 1 and p.save.bag.is_empty(), "gear equips")
	s.command(p.id, "cast", ["x", null]); s.command(p.id, "move", [Vector2(NAN, 0)]); s.command(p.id, "sell", [-4]); s.command(p.id, "stat", ["hp"])
	check(p.pos.is_finite(), "malformed commands are ignored")
	p.pos = Vector2(40, 40); s.command(p.id, "recall", []); run_for(s, 4.5); check(p.pos.distance_to(W.SPAWN) < 1.0, "recall returns to town")

	p.save.gold = 5000; p.pos = Vector2(-8.5, -3.6); p.save.bag.clear(); s.command(p.id, "trade", []); check(p.save.bag.size() == 1, "market sells gear")
	p.save.gear = {"weapon": {"name": "T", "slot": "weapon", "rarity": 0, "stats": {"might": 2}, "price": 3}}
	s.command(p.id, "improve", ["weapon"]); check(p.save.gear.weapon.stats.might == 2, "improving needs the foundry")
	p.pos = Vector2(9.5, 5.6); s.command(p.id, "improve", ["weapon"]); check(p.save.gear.weapon.stats.might == 3 and p.save.gear.weapon.plus == 1, "foundry improves a weapon")
	p.pos = W.ways()[0].pos + Vector2(1.5, 0); s.command(p.id, "travel", [1]); check(W.in_town(p.pos), "cannot travel to an unknown waystone")
	for i in range(1, 5): p.pos = W.collide(W.ways()[i].pos + Vector2(1.5, 0))[0]; run_for(s, 0.1)
	check(p.save.ways.size() == 5, "waystones are discovered"); s.command(p.id, "travel", [0]); check(W.in_town(p.pos), "waystones travel")

	s = Sim.new(); p = s.add_player("New", Sim.new_save("cinderwright")); run_for(s, 1.0)
	check(s.ents.values().filter(func(o): return o.pack.x >= 2000).size() == 16, "monsters wait outside all four gates")

	print("Fights and load")
	s = Sim.new()
	var a = s.add_player("A", Sim.new_save("rootwarden")); var b = s.add_player("B", Sim.new_save("cinderwright"))
	var spikes := []; var worst := 0; var total := 0; var kills := 0; var hurt := 0; var most := 0; var n := 0
	for step in 30 * 240:
		if step % 20 == 0:
			for q in [a, b]:
				q.save.level = 8; if step == 0: s.refresh(q); q.hp = q.max_hp
				var near = null
				for o in s.ents.values():
					if not o.player and (near == null or o.pos.distance_to(q.pos) < near.pos.distance_to(q.pos)): near = o
				if near and near.pos.distance_to(q.pos) < 14.0:
					s.command(q.id, "attack", [near.id])
					s.command(q.id, "cast", [s.rng.randi() % 4, near.pos])
				else:
					var x: float = q.pos.x + 9.0
					s.command(q.id, "move", [Vector2(x, W.road_z(x))])
		var t := Time.get_ticks_usec()
		s.tick(1.0 / 30.0)
		t = Time.get_ticks_usec() - t
		if t > 20000: spikes.append([step, t / 1000])
		worst = maxi(worst, t); total += t; n += 1; most = maxi(most, s.ents.size())
		for e in s.events:
			if e[0] == "die": kills += 1
			if e[0] == "dmg" and e[2] in [a.id, b.id]: hurt += 1
		s.events.clear()
	print("  4 simulated minutes: %d deaths, players hit %d times, reached x=%d, up to %d entities, tick avg %.2f ms, worst %.1f ms" % [kills, hurt, a.pos.x, most, total / 1000.0 / n, worst / 1000.0])
	print("  ticks over 20 ms [tick, ms]: ", spikes)
	check(kills > 10 and hurt > 10, "monsters fight and die")
	check(total / 1000.0 / n < 6.0, "simulation is fast enough")
	print("FAILED: %d" % fails if fails else "ALL PASSED")
	quit(1 if fails else 0)
