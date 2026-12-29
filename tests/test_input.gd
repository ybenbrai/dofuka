extends SceneTree
## Mouse and keyboard events through the real menu. Run headless: with a window, Godot
## reads the position of the physical mouse instead of the simulated one.
## Run with a throwaway HOME so it cannot touch your saves:
##   HOME=$(mktemp -d) godot --headless --path . -s tests/test_input.gd
var fails := 0
func check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok: fails += 1
func wait(s: float) -> void: await create_timer(s).timeout
func mouse(p: Vector2, b := 0, down := false) -> void:
	p = root.get_final_transform() * p
	var m := InputEventMouseMotion.new(); m.position = p; m.global_position = p; Input.parse_input_event(m)
	if b: var c := InputEventMouseButton.new(); c.position = p; c.global_position = p; c.button_index = b; c.pressed = down; Input.parse_input_event(c)
func click(p: Vector2, b := MOUSE_BUTTON_LEFT) -> void:
	mouse(p); await wait(0.1); mouse(p, b, true); await wait(0.08); mouse(p, b, false); await wait(0.1)
func key(k: Key, down: bool) -> void:
	var e := InputEventKey.new(); e.physical_keycode = k; e.keycode = k; e.pressed = down; Input.parse_input_event(e)
func shot(n: String) -> void:
	if DisplayServer.get_name() == "headless": return
	await RenderingServer.frame_post_draw
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="): root.get_texture().get_image().save_png(a.trim_prefix("--out=") + "/" + n + ".png")
func button(n: Node, text: String) -> Button:
	if n is Button and n.text.begins_with(text): return n
	for c in n.get_children(): var r := button(c, text); if r: return r
	return null
func _initialize() -> void:
	change_scene_to_file("res://launcher/launcher.tscn"); await wait(0.6)
	var l = current_scene
	check(l.play.disabled, "Play waits for a sign in")
	l.user_edit.text = "Mouse"; l.pass_edit.text = "secret1"; await click(button(l, "Create account").get_global_rect().get_center()); await wait(0.6)
	check(l.session.size() == 2 and not l.play.disabled, "account is created"); await shot("launcher2")
	l.sign_out(); l.user_edit.text = "mouse"; l.pass_edit.text = "wrong-one"; l.sign_in(false); check(l.session.is_empty(), "wrong password is refused")
	l.pass_edit.text = "secret1"; l.sign_in(false); check(l.session.size() == 2, "right password signs in"); await wait(0.1)
	var l_session: Dictionary = l.session
	await click(l.play.get_global_rect().get_center()); await wait(1.5)
	var g = current_scene
	check(g.lobby.screen == "servers", "Play opens the server list"); await shot("servers")
	await click(button(g.lobby, "Play privately").get_global_rect().get_center()); await wait(0.4)
	check(g.lobby.screen == "create", "a new account goes to character creation")
	await click(button(g.lobby, "Galestring").get_global_rect().get_center()); await wait(0.2)
	g.lobby.draft.dye = 3; g.lobby.create(); await shot("create"); g.lobby.name_edit.text = "Reed"; await wait(0.3)
	await click(button(g.lobby, "Create").get_global_rect().get_center()); await wait(0.4)
	check(g.lobby.screen == "characters", "the character is listed"); await shot("characters")
	g.ask("create", ["Reed", "galestring", 0]); await wait(0.2); check(g.lobby.chars.size() == 1, "names are unique")
	g.ask("play", ["Nobody"]); check(not g.playing, "cannot play a character that is not yours")
	await click(button(g.lobby, "Enter the world").get_global_rect().get_center()); await wait(0.5)
	check(g.playing, "entering starts the game"); if not g.playing: quit(1); return
	check(g.me.save.cls == "galestring" and g.me.save.dye == 3, "class and dye are kept")
	key(KEY_ESCAPE, true); key(KEY_ESCAPE, false); await wait(0.3); check(not g.playing and g.lobby.screen == "characters", "Escape returns to characters")
	g.to_servers(); g.account = {"user": "Mouse", "key": "x".sha256_buffer()}; g.host_world(false); await wait(0.3); check(g.lobby.screen == "servers", "a world refuses the wrong password")
	g.account = l_session; g.host_world(false); await wait(0.3); check(g.lobby.chars.size() == 1, "characters survive leaving the server")
	g.ask("play", ["Reed"]); await wait(0.5)
	var p: Vector2 = g.my_pos
	await click(root.get_visible_rect().size / 2 + Vector2(0, 170), MOUSE_BUTTON_RIGHT); await wait(1.0)
	check(g.my_pos.distance_to(p) > 0.8, "right click walks (%s to %s)" % [p, g.my_pos])
	p = g.my_pos
	await click(root.get_visible_rect().size / 2 + Vector2(-200, 0)); await wait(0.8)
	check(g.my_pos.distance_to(p) > 1.5, "left click walks")
	g.sim._spawn_t = INF
	var m = g.sim.spawn_mob("tollmaw", g.my_pos + Vector2(3, -3), 1, Vector2i(700, 0)); m.stun = 999.0
	await wait(0.4)
	mouse(g.cam.unproject_position(Vector3(m.pos.x, 0, m.pos.y))); await wait(0.2)
	key(KEY_Q, true); await wait(0.25); check(g.aiming == 0, "holding Q aims"); await shot("aim")
	var hp: float = m.hp; key(KEY_Q, false); await wait(0.8)
	check(m.hp < hp, "releasing Q hits the target")
	hp = m.hp; await click(g.cam.unproject_position(Vector3(m.pos.x, 0, m.pos.y))); await wait(1.5)
	check(m.hp < hp, "clicking a monster attacks it")
	g.sim.ents.erase(m.id); g.sim.ents[g.my_id].pos = Vector2(3.5, -2.0); await wait(0.8)
	await click(g.cam.unproject_position(Vector3(3.5, 0, -3.5))); await wait(0.4)
	check(g.me.save.accepted, "clicking Odile accepts a quest")
	await click(g.cam.unproject_position(Vector3(-1.5, 0, 8.5))); await wait(3.5); check(g.hud.place.visible, "clicking a waystone walks there and opens it")
	key(KEY_M, true); key(KEY_M, false); await wait(0.3); check(g.hud.map.visible, "M opens the map"); key(KEY_M, true); key(KEY_M, false)
	key(KEY_I, true); key(KEY_I, false); await wait(0.3); check(g.hud.bag.visible, "I opens the bag"); await shot("bag")
	print("FAILED: %d" % fails if fails else "ALL PASSED")
	quit(1 if fails else 0)
