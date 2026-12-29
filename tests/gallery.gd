extends SceneTree
## Takes pictures of the art in the real game. Use a throwaway HOME, as with test_input.gd.
var out := "."
func shot(n: String) -> void:
	await create_timer(0.7).timeout
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(out + "/" + n + ".png")
func _initialize() -> void:
	for a in OS.get_cmdline_user_args(): if a.begins_with("--out="): out = a.trim_prefix("--out=")
	var front = load("res://launcher/launcher.tscn").instantiate(); root.add_child(front); await shot("l_launcher"); front.queue_free()
	Engine.set_meta("account", {"user": "Gallery", "key": "Gallery".sha256_buffer()})
	var g = load("res://game/game.tscn").instantiate(); root.add_child(g)
	await create_timer(0.5).timeout
	await shot("l_servers"); g.host_world(false); g.lobby.draft = {"cls": "brinekeeper", "dye": 4}; g.lobby.create(); await shot("l_create")
	g.ask("create", ["Marrow", "rootwarden", 0]); g.ask("create", ["Pell", "cinderwright", 2]); await shot("l_chars"); g.to_servers()
	if "--lobby-only" in OS.get_cmdline_user_args(): quit(); return
	g.begin("solo", "Gallery", "cinderwright", ""); g.sim._spawn_t = INF
	var me = g.sim.ents[g.my_id]
	await create_timer(3.0).timeout
	g.zoom = 32.0; me.pos = Vector2(0.5, 3.0); await shot("g_town")
	me.pos = Vector2(-6.0, -3.5); g.zoom = 20.0; await shot("g_house")
	me.pos = Vector2(0.6, 9.5); g.zoom = 17.0; me.save.ways = [0, 1, 2]; me.dirty = true; await create_timer(0.3).timeout; g.hud.open_place(g.W.places()[0]); await shot("g_way")
	g.hud.place.visible = false; g.hud.map.visible = true; await shot("g_map"); g.hud.map.visible = false
	me.pos = Vector2(1.0, 6.5); g.zoom = 14.0
	g.hud.visible = false; me.pos = Vector2(47, g.W.road_z(47)); g.zoom = 26.0; await create_timer(2.5).timeout; await shot("background"); g.hud.visible = true; me.pos = Vector2(1.0, 6.5); g.zoom = 14.0; await create_timer(1.5).timeout
	var i := 0
	for c in ["rootwarden", "galestring", "brinekeeper"]:
		var p = g.sim.add_player(c.capitalize(), g.Sim.new_save(c)); p.pos = me.pos + Vector2(1.4, -1.4) * (i + 1) * 0.8; p.face = 0.8; i += 1
	me.face = 0.8; await shot("g_cast")
	var b := Vector2(48, g.W.road_z(48)); me.pos = b; g.zoom = 17.0; i = 0
	for e in g.sim.ents.values(): if e.player and e != me: e.pos = Vector2(0, 5)
	for k in ["dripling", "lampwing", "thistlejack", "shardback"]:
		var m = g.sim.spawn_mob(k, b, 3, Vector2i(900, i)); m.pos = b + Vector2(-2.7 + i * 1.8, 2.7 - i * 1.8) + Vector2(1.3, 1.3); m.stun = 99.0; m.face = 0.8; i += 1
	await create_timer(2.5).timeout; await shot("g_mobs")
	var l: Vector2 = g.W.lairs()[0].pos; me.pos = l + Vector2(3, 3); g.zoom = 23.0
	var t = g.sim.spawn_mob("tollmaw", l, 5, Vector2i(901, 0)); t.target = me.id; t.aa_cd = 2.2
	await create_timer(2.2).timeout; await shot("g_boss")
	quit()
