extends Control
## Between the launcher and the world: pick a server, then pick or create a character.

const D := preload("res://game/data.gd")
const W := preload("res://game/world.gd")
const Models := preload("res://game/models.gd")
const DYES := 6
const BEACON := 24681
var g   # the Game node
var h   # the Hud, for its small widget helpers
var card := PanelContainer.new()
var box := VBoxContainer.new()
var note: Label
var screen := ""
var udp: PacketPeerUDP
var found := {}      # address -> {name, players, version, seen}
var list_box: VBoxContainer
var world_name := ""
var chars: Array = []
var chosen := {}     # {name, cls, dye, level}
var draft := {"cls": "cinderwright", "dye": 0}
var doomed := ""     # character waiting for a second click on Delete
var name_edit: LineEdit
var stand: Node3D
var clock := 0.0
var refresh_in := 0.0

func setup(game, hud) -> void:
	g = game; h = hud; theme = hud.theme
	set_anchors_and_offsets_preset(PRESET_FULL_RECT); mouse_filter = MOUSE_FILTER_IGNORE
	add_child(card); card.add_child(box); box.add_theme_constant_override("separation", 12)
	servers()

func _clear(name_: String, title: String, sub: String, width: int, left: bool) -> void:
	screen = name_; visible = true; doomed = ""
	for c in box.get_children(): box.remove_child(c); c.queue_free()
	box.custom_minimum_size.x = width
	card.set_anchors_and_offsets_preset(PRESET_CENTER_LEFT if left else PRESET_CENTER, PRESET_MODE_MINSIZE, 60 if left else 0)
	card.grow_vertical = GROW_DIRECTION_BOTH; card.grow_horizontal = GROW_DIRECTION_END if left else GROW_DIRECTION_BOTH
	h._label(box, title, 34); h._label(box, sub, 15, Color("9fc4bf"))
	_preview("", 0)

func _finish() -> void:
	note = h._label(box, "", 15, Color("ffb08a")); note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
func say(t: String) -> void: if note: note.text = t

# ---------------------------------------------------------------- servers
func servers(msg := "") -> void:
	var user: String = g.account.get("user", "")
	_clear("servers", "Choose a server", "Signed in as %s" % user if user != "" else "You are not signed in", 620, false)
	if user == "":
		h._button(box, "Go to the launcher", func(): get_tree().change_scene_to_file("res://launcher/launcher.tscn")); _finish(); say(msg); return
	h._label(box, "On this computer", 18)
	var row := HBoxContainer.new(); row.add_theme_constant_override("separation", 10); box.add_child(row)
	for m in [["Play privately", false], ["Open to friends", true]]:
		var b: Button = h._button(row, m[0], func(): say(g.host_world(m[1]))); b.size_flags_horizontal = SIZE_EXPAND_FILL; b.custom_minimum_size.y = 56
	h._label(box, "On your network", 18)
	list_box = VBoxContainer.new(); box.add_child(list_box)
	h._label(box, "By address", 18)
	var j := HBoxContainer.new(); j.add_theme_constant_override("separation", 10); box.add_child(j)
	var ip := LineEdit.new(); ip.placeholder_text = "Host's address, like 192.168.1.20"; ip.text = g.settings.get("ip", ""); ip.size_flags_horizontal = SIZE_EXPAND_FILL; j.add_child(ip)
	h._button(j, "Connect", func(): _connect(ip.text))
	_finish(); say(msg)
	if udp == null:
		udp = PacketPeerUDP.new()
		if udp.bind(BEACON) != OK: udp = null
	_list()

func _connect(ip: String) -> void: say("Connecting..."); var e: String = g.join_world(ip); if e != "": say(e)

func _list() -> void:
	for c in list_box.get_children(): list_box.remove_child(c); c.queue_free()
	for ip in found:
		var f: Dictionary = found[ip]; var ok: bool = f.version == D.VERSION
		var b: Button = h._button(list_box, "%s    %d playing%s" % [f.name, f.players, "" if ok else "    needs version " + f.version], func(): _connect(ip)); b.disabled = not ok
	if found.is_empty(): h._label(list_box, "Looking for open worlds. Your friend needs to choose Open to friends.", 15, Color("8aa0a8"))

func _listen() -> void:
	var before := found.size()
	while udp.get_available_packet_count() > 0:
		var raw := udp.get_packet(); var ip := udp.get_packet_ip()
		if raw.size() > 300 or found.size() >= 12 and not found.has(ip): continue
		var d = JSON.parse_string(raw.get_string_from_utf8())
		if not d is Dictionary or d.get("game") != "thornwake" or not d.get("name") is String or not d.get("version") is String or not d.get("players") is float: continue
		found[ip] = {"name": g.clean_name(d.name, 28), "version": d.version.left(12), "players": int(d.players), "seen": clock}
	for ip in found.keys(): if clock - found[ip].seen > 5.0: found.erase(ip)
	refresh_in -= get_process_delta_time()
	if found.size() != before or refresh_in <= 0.0 and found.size(): refresh_in = 2.0; _list()

# ---------------------------------------------------------------- characters
func characters(wname: String, list: Array) -> void:
	world_name = wname; chars = list
	if udp: udp.close(); udp = null
	if chars.is_empty(): create(); return
	var keep: Array = chars.filter(func(c): return c.name == chosen.get("name", ""))
	chosen = keep[0] if keep.size() else chars[0]
	_clear("characters", "Choose a character", world_name, 430, true)
	var group := ButtonGroup.new()
	for c in chars:
		var b: Button = h._button(box, "%s\nLevel %d %s" % [c.name, c.level, D.CLASSES[c.cls].name], func(): chosen = c; doomed = ""; _preview(c.cls, c.dye))
		b.toggle_mode = true; b.button_group = group; b.button_pressed = c.name == chosen.name; b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	var go: Button = h._button(box, "Enter the world", func(): g.ask("play", [chosen.name])); go.custom_minimum_size.y = 58; go.add_theme_font_size_override("font_size", 22); go.add_theme_stylebox_override("normal", h.accent())
	var row := HBoxContainer.new(); row.add_theme_constant_override("separation", 10); box.add_child(row)
	var n: Button = h._button(row, "New character", create); n.disabled = chars.size() >= g.MAX_CHARS
	h._button(row, "Delete", func():
		if doomed == chosen.name: g.ask("delete", [chosen.name])
		else: doomed = chosen.name; say("Press Delete again to erase %s for good." % chosen.name))
	h._button(row, "Change server", func(): g.to_servers())
	_finish(); _preview(chosen.cls, chosen.dye)

func create() -> void:
	var typed := name_edit.text if screen == "create" and is_instance_valid(name_edit) else ""
	_clear("create", "Create a character", world_name, 470, true)
	var grid := GridContainer.new(); grid.columns = 2; grid.add_theme_constant_override("h_separation", 10); grid.add_theme_constant_override("v_separation", 10); box.add_child(grid)
	var group := ButtonGroup.new()
	for id in D.CLASSES:
		var b: Button = h._button(grid, "%s\n%s" % [D.CLASSES[id].name, D.CLASSES[id].role], func(): draft.cls = id; create())
		b.toggle_mode = true; b.button_group = group; b.button_pressed = id == draft.cls; b.size_flags_horizontal = SIZE_EXPAND_FILL
	for s in D.CLASSES[draft.cls].spells:
		var l: Label = h._label(box, "%s: %s" % [s.name, s.desc], 14, Color("c9d8d4")); l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	h._label(box, "Clothing dye", 16)
	var dyes := HBoxContainer.new(); dyes.add_theme_constant_override("separation", 8); box.add_child(dyes)
	for i in DYES:
		var b: Button = h._button(dyes, "", func(): draft.dye = i; create()); b.custom_minimum_size = Vector2(46, 40); b.tooltip_text = "Dye %d" % (i + 1)
		var c := Models.PREVIEW[draft.cls] as Color; c.h = fposmod(c.h + float(i) / DYES, 1.0)
		for st in ["normal", "hover", "pressed"]:
			var sb := StyleBoxFlat.new(); sb.bg_color = c; sb.set_corner_radius_all(8); sb.set_border_width_all(4 if i == draft.dye else 0); sb.border_color = h.PAPER; b.add_theme_stylebox_override(st, sb)
	name_edit = LineEdit.new(); name_edit.placeholder_text = "Character name"; name_edit.max_length = 16; name_edit.text = typed; box.add_child(name_edit)
	var go: Button = h._button(box, "Create", func(): g.ask("create", [name_edit.text, draft.cls, draft.dye])); go.custom_minimum_size.y = 54; go.add_theme_stylebox_override("normal", h.accent())
	h._button(box, "Back", func(): if chars.is_empty(): g.to_servers() else: characters(world_name, chars))
	_finish(); _preview(draft.cls, draft.dye)

func _preview(cls: String, dye: int) -> void:
	if is_instance_valid(stand): stand.queue_free()
	stand = null
	if cls == "": g.zoom = 23.0; g.focus = W.SPAWN; return
	stand = Models.build(cls, dye); stand.set_meta("kind", cls)
	stand.position = Vector3(W.SPAWN.x, 0, W.SPAWN.y); stand.rotation.y = -0.85; g.add_child(stand)
	g.zoom = 7.5; g.focus = W.SPAWN - Vector2(0.7071, -0.7071) * 0.9

func close() -> void:
	visible = false; screen = ""; _preview("", 0)
	if udp: udp.close(); udp = null

func _process(dt: float) -> void:
	clock += dt
	if is_instance_valid(stand): Models.animate(stand, stand.get_meta("kind"), clock, false, 0.0)
	if udp and screen == "servers": _listen()
