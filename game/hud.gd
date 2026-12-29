extends Control
## Everything drawn on the glass: bars, damage numbers, spells, minimap, bag and menus.

const D := preload("res://game/data.gd")
const W := preload("res://game/world.gd")
const PAPER := Color("f6e7c8")
const DARK := Color(0.08, 0.13, 0.17, 0.88)

var g # the Game node
var floats: Array = []
var toasts: Array = []
var banner := ["", 0.0]
var tip := ""
var font: Font
var bag := PanelContainer.new()
var bag_box := VBoxContainer.new()
var place := PanelContainer.new()
var place_box := VBoxContainer.new()
var at := {}
var map := Control.new()
var help := PanelContainer.new()
var keys := ["Q", "W", "E", "R"]

func setup(game) -> void:
	g = game
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_IGNORE
	font = ThemeDB.fallback_font
	theme = _theme()
	for i in 4: # show the real key caps, so AZERTY keyboards read A Z E R
		var k := DisplayServer.keyboard_get_label_from_physical([KEY_Q, KEY_W, KEY_E, KEY_R][i]) if DisplayServer.get_name() != "headless" else KEY_NONE
		if k != KEY_NONE: keys[i] = OS.get_keycode_string(k)
	map.set_anchors_and_offsets_preset(PRESET_FULL_RECT); map.mouse_filter = MOUSE_FILTER_IGNORE; map.visible = false; add_child(map); map.draw.connect(_draw_map)
	_center(place); place.visible = false; place_box.custom_minimum_size.x = 420; place_box.add_theme_constant_override("separation", 8); place.add_child(place_box)
	_build_bag(); _build_help()

func _theme() -> Theme:
	var t := Theme.new()
	var box := func(c: Color, pad := 10) -> StyleBoxFlat:
		var s := StyleBoxFlat.new(); s.bg_color = c; s.set_corner_radius_all(8); s.set_content_margin_all(pad); return s
	t.set_stylebox("panel", "PanelContainer", box.call(Color(0.08, 0.13, 0.17, 0.96), 22))
	t.set_stylebox("normal", "Button", box.call(Color("2c4450"))); t.set_stylebox("hover", "Button", box.call(Color("3a5a68")))
	t.set_stylebox("pressed", "Button", box.call(Color("d9653f"))); t.set_stylebox("disabled", "Button", box.call(Color("202d35")))
	t.set_stylebox("normal", "LineEdit", box.call(Color("20313a"))); t.set_color("font_color", "Label", PAPER); t.set_color("font_color", "Button", PAPER)
	return t

func _label(parent: Node, text: String, size := 16, c := PAPER) -> Label:
	var l := Label.new(); l.text = text; l.add_theme_font_size_override("font_size", size); l.add_theme_color_override("font_color", c); parent.add_child(l); return l
func _button(parent: Node, text: String, f: Callable) -> Button:
	var b := Button.new(); b.text = text; b.focus_mode = FOCUS_NONE; b.pressed.connect(f); parent.add_child(b); return b
func _center(p: Control) -> void:
	p.set_anchors_preset(PRESET_CENTER); p.grow_horizontal = GROW_DIRECTION_BOTH; p.grow_vertical = GROW_DIRECTION_BOTH; add_child(p)

func accent() -> StyleBoxFlat:
	var s := StyleBoxFlat.new(); s.bg_color = Color("d9653f"); s.set_corner_radius_all(8); s.set_content_margin_all(10); return s

func _build_bag() -> void:
	bag.set_anchors_and_offsets_preset(PRESET_CENTER_LEFT, PRESET_MODE_MINSIZE, 20); bag.grow_horizontal = GROW_DIRECTION_END; bag.grow_vertical = GROW_DIRECTION_BOTH
	add_child(bag); bag.visible = false; bag_box.custom_minimum_size.x = 400; bag.add_child(bag_box)

func _build_help() -> void:
	_center(help); help.visible = false
	var v := VBoxContainer.new(); help.add_child(v); _label(v, "Controls", 28)
	for l in ["Click the ground to walk, hold to keep walking. Click a monster to attack it.",
		"%s %s %s %s   hold to aim, release to cast. Right click cancels." % keys,
		"Spells cost action points (AP). Basic attacks give some back.", "Shove monsters into walls, trees or water for bonus damage and a stun.",
		"1 potion     B return to town     S stop", "I bag and stats     Y free camera     Space centre camera     Wheel zoom", "M world map     F use the nearest service or waystone", "Click villagers for quests, and house doors for services.", "K mute     H close this     Esc change character"]: _label(v, l)

func refresh_bag() -> void:
	if not bag.visible or g.me.is_empty(): return
	for c in bag_box.get_children(): c.queue_free()
	var s: Dictionary = g.me.save
	_label(bag_box, "%s, level %d" % [D.CLASSES[s.cls].name, s.level], 22)
	_label(bag_box, "%d gold, %d stat points to spend" % [s.gold, s.points], 15, Color("f2b84b"))
	for k in D.STATS:
		var h := HBoxContainer.new(); bag_box.add_child(h)
		var l := _label(h, "%s %d   (%s each)" % [k.capitalize(), int(g.me.bonus[k]), D.STAT_HELP[k]], 15); l.size_flags_horizontal = SIZE_EXPAND_FILL
		if s.points > 0: _button(h, "+", func(): g.send("stat", [k]))
	_label(bag_box, "Worn", 18)
	for slot in D.SLOTS: _label(bag_box, "%s: %s" % [slot.capitalize(), item_text(s.gear[slot]) if s.gear.has(slot) else "empty"], 14, D.RARITY[s.gear[slot].rarity][1] if s.gear.has(slot) else Color("7c8f97"))
	_label(bag_box, "Bag %d/20" % s.bag.size(), 18)
	var sc := ScrollContainer.new(); sc.custom_minimum_size.y = 220; bag_box.add_child(sc)
	var v := VBoxContainer.new(); v.size_flags_horizontal = SIZE_EXPAND_FILL; sc.add_child(v)
	for i in s.bag.size():
		var h := HBoxContainer.new(); v.add_child(h)
		var l := _label(h, item_text(s.bag[i]), 14, D.RARITY[s.bag[i].rarity][1]); l.size_flags_horizontal = SIZE_EXPAND_FILL; l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_button(h, "Wear", func(): g.send("equip", [i])); _button(h, "Sell %d" % s.bag[i].price, func(): g.send("sell", [i]))
	if W.in_town(g.my_pos):
		_label(bag_box, "Change class (town only)", 18)
		var h := HBoxContainer.new(); bag_box.add_child(h)
		for id in D.CLASSES: _button(h, D.CLASSES[id].name, func(): g.send("class", [id])).add_theme_font_size_override("font_size", 12)

func item_text(it: Dictionary) -> String:
	var a := []
	for k in it.stats: a.append("+%d %s" % [int(it.stats[k]), k])
	return "%s %s%s (%s)  %s" % [D.RARITY[it.rarity][0], it.name, " +%d" % it.plus if it.get("plus", 0) else "", it.slot, ", ".join(a)]

const PLACE_COL := {"way": Color("8ff0e4"), "market": Color("ff9a78"), "loom": Color("7fd0c8"), "brewery": Color("f0bc58"), "foundry": Color("c9a6e8")}

func open_place(pl: Dictionary) -> void: at = pl; place.visible = true; refresh_place()
func refresh_place() -> void:
	if not place.visible or g.me.is_empty(): return
	for c in place_box.get_children(): place_box.remove_child(c); c.queue_free()
	var s: Dictionary = g.me.save
	_label(place_box, at.name, 28, PLACE_COL[at.kind])
	if at.kind != "way": _label(place_box, "You have %d gold" % s.gold, 15, Color("f2b84b"))
	match at.kind:
		"way":
			_label(place_box, "Travel to a waystone you have found.")
			for i in 5:
				var known: bool = i in s.ways
				var b := _button(place_box, W.ways()[i].name if known else "Not found yet: follow the %s road" % ["", "east", "south", "west", "north"][i], func(): g.send("travel", [i]); place.visible = false)
				b.disabled = not known or i == at.i
		"market":
			var cost: int = g.Sim.trade_cost(s.level)
			_label(place_box, "A wrapped piece of gear for your level. Sell yours from the bag (I).")
			var b := _button(place_box, "Buy for %d gold" % cost, func(): g.send("trade")); b.disabled = s.gold < cost or s.bag.size() >= 20
		"brewery":
			_label(place_box, "You carry %d potions. Each restores 40% of your health.".replace("40% ", "40%% ") % int(s.potions))
			var b := _button(place_box, "Buy a potion for 15 gold", func(): g.send("buy")); b.disabled = s.gold < 15
		_:
			_label(place_box, "Improve what you are wearing, up to +10.")
			for slot in (["weapon", "ring"] if at.kind == "foundry" else ["hood", "cloak"]):
				if not s.gear.has(slot): _label(place_box, "You are not wearing a %s." % slot, 15, Color("7c8f97")); continue
				var it: Dictionary = s.gear[slot]; var cost: int = g.Sim.improve_cost(it)
				_label(place_box, item_text(it), 15, D.RARITY[it.rarity][1])
				var b := _button(place_box, "Improve for %d gold" % cost if it.get("plus", 0) < 10 else "Fully improved", func(): g.send("improve", [slot])); b.disabled = s.gold < cost or it.get("plus", 0) >= 10

func _draw_map() -> void:
	var side := minf(size.x, size.y) - 90.0; var o := (size - Vector2(side, side)) / 2; var k := side / 480.0
	map.draw_rect(Rect2(Vector2.ZERO, size), Color(0.05, 0.08, 0.1, 0.75)); map.draw_rect(Rect2(o, Vector2(side, side)).grow(6), Color("e9d8b0"))
	if g.terrain.world_map: map.draw_texture_rect(g.terrain.world_map, Rect2(o, Vector2(side, side)), false)
	var taken: Array[Rect2] = []
	var write := func(q: Vector2, t: String, c: Color, fs: int) -> void: # q is the top centre; slides down past other labels
		var w := font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		var r := Rect2(clampf(q.x - w / 2, o.x + 6, o.x + side - w - 6), q.y, w, fs + 3)
		for _i in 12:
			var hit := taken.filter(func(x): return x.intersects(r))
			if hit.is_empty(): break
			r.position.y = hit[0].end.y + 1
		taken.append(r)
		var tp := r.position + Vector2(0, fs)
		map.draw_string_outline(font, tp, t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 6, Color("14222b")); map.draw_string(font, tp, t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, c)
	var marks := [] # position, text, colour, radius
	for f in g.me.get("party", []): marks.append([f[1], "You" if f[0] == g.settings.name else f[0], Color.WHITE if f[0] == g.settings.name else Color("6db4f2"), 5.0])
	for l in W.lairs(): marks.append([l.pos, "%s, level %d" % [l.name, l.level], Color("d79bff"), 7.0])
	for i in 5:
		var known: bool = i in g.me.save.ways
		marks.append([W.ways()[i].pos, W.ways()[i].name if known else "Unknown waystone", PLACE_COL.way if known else Color("b4c3c7"), 6.0])
	for m in marks: taken.append(Rect2(o + (m[0] + Vector2(240, 240)) * k - Vector2(8, 8), Vector2(16, 16)))
	for m in marks: write.call(o + (m[0] + Vector2(240, 240)) * k + Vector2(0, 9), m[1], m[2], 14)
	for r in W.REGIONS: write.call(o + (r[1] + Vector2(240, 205)) * k, r[0], Color("fff3d6"), 19)
	marks.reverse()
	for m in marks: var q: Vector2 = o + (m[0] + Vector2(240, 240)) * k; map.draw_circle(q, m[3] + 2, Color("14222b")); map.draw_circle(q, m[3], m[2])

func toast(t: String, c := PAPER) -> void:
	toasts.append([t, c, 4.0])
	if toasts.size() > 5: toasts.pop_front()
func float_text(p: Vector3, t: String, c: Color, size := 20) -> void:
	floats.append([p + Vector3(randf_range(-0.3, 0.3), 0, randf_range(-0.3, 0.3)), t, c, size, 0.0])

func _process(dt: float) -> void:
	for f in floats: f[4] += dt
	floats = floats.filter(func(f): return f[4] < 0.9)
	for t in toasts: t[2] -= dt
	toasts = toasts.filter(func(t): return t[2] > 0.0)
	banner[1] -= dt
	if map.visible: map.queue_redraw()
	queue_redraw()

func _text(p: Vector2, t: String, size: int, c: Color, align := 1) -> void: # 0 left, 1 centre, 2 right
	var w := font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	p.x -= w * align * 0.5
	draw_string_outline(font, p, t, HORIZONTAL_ALIGNMENT_LEFT, -1, size, 5, Color(0.07, 0.1, 0.14, c.a * 0.9))
	draw_string(font, p, t, HORIZONTAL_ALIGNMENT_LEFT, -1, size, c)

func _draw() -> void:
	if g == null or not g.playing: return
	var cam: Camera3D = g.cam
	for id in g.views:
		var v = g.views[id]
		if v.dead: continue
		var top: float = 3.5 if v.kind == "tollmaw" else 2.0 if v.player else 1.6
		var p := cam.unproject_position(v.node.position + Vector3(0, top, 0))
		var w := 110.0 if v.kind == "tollmaw" else 62.0
		var full: float = maxf(v.max_hp, v.hp + v.shield)
		draw_rect(Rect2(p.x - w / 2 - 2, p.y - 2, w + 4, 10), Color(0.07, 0.1, 0.14, 0.9))
		draw_rect(Rect2(p.x - w / 2, p.y, w * v.hp / full, 6), Color("6fcf7a") if id == g.my_id else Color("6db4f2") if v.player else Color("e2574c"))
		if v.shield > 0: draw_rect(Rect2(p.x - w / 2 + w * v.hp / full, p.y, w * v.shield / full, 6), Color("f0ead8"))
		if v.player or id == g.hover or v.kind == "tollmaw": _text(p + Vector2(0, -7), v.name if v.player else "%s, level %d" % [v.name, v.level], 14, PAPER)
	for n in W.NPCS:
		var p := cam.unproject_position(Vector3(n.pos.x, 2.1, n.pos.y))
		_text(p, n.name, 15, Color("f2b84b"))
		if n.id == "odile" and not g.me.is_empty():
			var s: Dictionary = g.me.save; var done: bool = s.accepted and s.progress >= g.quest().n
			if not s.accepted or done: _text(p + Vector2(0, -20), "?" if done else "!", 34, Color("ffd45e"))
	for pl in W.places():
		if pl.pos.distance_to(g.my_pos) < 18.0: _text(cam.unproject_position(Vector3(pl.pos.x, 2.9, pl.pos.y)), pl.name, 17, PLACE_COL[pl.kind])
	for f in floats:
		var k: float = f[4] / 0.9
		_text(cam.unproject_position(f[0] + Vector3(0, 1.3 + k * 1.1, 0)), f[1], f[3], Color(f[2], 1.0 - k * k))
	if g.me.is_empty(): return
	_bar(); _minimap(); _quest()
	var y := size.y * 0.62
	for t in toasts: _text(Vector2(24, y), t[0], 17, Color(t[1], minf(1.0, t[2])), 0); y += 24
	if banner[1] > 0: _text(Vector2(size.x / 2, size.y * 0.2), banner[0], 40, Color(PAPER, minf(1.0, banner[1])))
	if g.me.respawn > 0.0: _text(size / 2, "You fell. Waking at the spring in %d" % ceili(g.me.respawn), 30, PAPER)
	elif g.me.recall > 0.0: _text(Vector2(size.x / 2, size.y * 0.68), "Returning to town %.1f" % g.me.recall, 20, PAPER)
	if g.debug: _text(Vector2(24, 24), "%d fps" % Engine.get_frames_per_second(), 14, PAPER, 0)

func _bar() -> void:
	var s: Dictionary = g.me.save; var c: Dictionary = D.CLASSES[s.cls]; var col: Color = D.COL[c.elem]
	var o := Vector2(size.x / 2 - 205, size.y - 128)
	draw_style_box(_panel(), Rect2(o, Vector2(410, 118)))
	var v = g.views.get(g.my_id)
	if v:
		draw_rect(Rect2(o + Vector2(14, 78), Vector2(382, 14)), Color("24343c")); draw_rect(Rect2(o + Vector2(14, 78), Vector2(382 * clampf(v.hp / v.max_hp, 0, 1), 14)), Color("6fcf7a"))
		_text(o + Vector2(205, 90), "%d / %d" % [v.hp, v.max_hp], 12, PAPER)
	draw_rect(Rect2(o + Vector2(14, 108), Vector2(382, 4)), Color("24343c")); draw_rect(Rect2(o + Vector2(14, 108), Vector2(382.0 * s.xp / D.xp_need(s.level), 4)), Color("f2b84b"))
	for i in 8: # action points
		var r := Rect2(o + Vector2(14 + i * 48, 96), Vector2(45, 8))
		draw_rect(r, Color("24343c")); r.size.x *= clampf(g.me.ap - i, 0, 1); draw_rect(r, Color("6db4f2") if r.size.x >= 45 else Color("41698a"))
	tip = ""
	for i in 4:
		var sp: Dictionary = c.spells[i]; var r := Rect2(o + Vector2(14 + i * 66, 10), Vector2(60, 60))
		var ok: bool = g.me.ap >= sp.ap and g.me.cds[i] <= 0.0
		draw_rect(r, Color("22333c")); _glyph(r.get_center(), sp, col if ok else Color("5d6d74"))
		if g.me.cds[i] > 0.0:
			draw_rect(Rect2(r.position, Vector2(60, 60 * g.me.cds[i] / sp.cd)), Color(0, 0, 0, 0.55)); _text(r.get_center() + Vector2(0, 8), "%d" % ceili(g.me.cds[i]), 22, PAPER)
		if g.aiming == i: draw_rect(r, PAPER, false, 3)
		_text(r.position + Vector2(5, 16), keys[i], 14, PAPER, 0); _text(r.end - Vector2(5, 5), str(sp.ap), 14, Color("8fc8f5"), 2)
		if r.has_point(get_local_mouse_position()): tip = "%s. %s  %d AP, %s s" % [sp.name, sp.desc, sp.ap, sp.cd]
	var q := Rect2(o + Vector2(284, 10), Vector2(50, 60)); draw_rect(q, Color("22333c"))
	draw_circle(q.get_center() + Vector2(0, 5), 13, Color("d9574c")); draw_rect(Rect2(q.get_center() + Vector2(-4, -17), Vector2(8, 12)), PAPER)
	_text(q.position + Vector2(5, 16), "1", 14, PAPER, 0); _text(q.end - Vector2(5, 5), str(int(s.potions)), 14, PAPER, 2)
	_text(o + Vector2(366, 36), "Lv %d" % s.level, 18, PAPER); _text(o + Vector2(366, 58), "%d gold" % s.gold, 13, Color("f2b84b"))
	if s.points > 0: _text(o + Vector2(205, -10), "%d stat points to spend: press I" % s.points, 15, Color("ffd45e"))
	elif tip != "": _text(o + Vector2(205, -10), tip, 15, PAPER)

func _panel() -> StyleBoxFlat:
	var s := StyleBoxFlat.new(); s.bg_color = DARK; s.set_corner_radius_all(10); return s

func _glyph(c: Vector2, s: Dictionary, col: Color) -> void:
	match s.type:
		"bolt":
			for k in s.get("count", 1):
				var a: float = -PI / 4 + (k - (s.get("count", 1) - 1) / 2.0) * 0.35
				var d := Vector2.from_angle(a) * 18.0
				draw_line(c - d, c + d, col, 8.0 if s.width > 1.0 else 4.0); draw_circle(c + d, 9.0 if s.width > 1.0 else 5.0, col)
		"zone":
			if s.has("shield"): draw_arc(c, 17, 0, TAU, 24, col, 5); draw_circle(c, 6, col)
			else:
				for k in W.cells(s.shape, mini(s.size, 2), Vector2i.ZERO): draw_rect(Rect2(c + Vector2(k) * 8.5 - Vector2(3.5, 3.5), Vector2(7, 7)), col)
		"cone":
			for k in 3: draw_arc(c + Vector2(-12, 12), 10 + k * 9, -PI / 2, 0, 12, col, 4)
		"dash":
			var f := -1.0 if s.get("back", false) else 1.0
			for k in 3: draw_polyline([c + Vector2(f * (k * 11 - 16), -11), c + Vector2(f * (k * 11 - 6), 0), c + Vector2(f * (k * 11 - 16), 11)], col, 4)
		"blink": draw_arc(c + Vector2(-9, 7), 8, 0, TAU, 16, Color(col, 0.5), 3); draw_dashed_line(c + Vector2(-4, 2), c + Vector2(6, -5), col, 3, 4); draw_circle(c + Vector2(10, -9), 9, col)

func _minimap() -> void:
	var r := Rect2(size.x - 200, 16, 184, 184); var p: Vector2 = g.my_pos; var z := 2.0; var mid := r.get_center()
	draw_rect(r.grow(4), DARK)
	for k in g.terrain.maps:
		var t := Rect2(mid + (Vector2(k) * 16 - p) * z, Vector2(32, 32)); var cut := t.intersection(r)
		if cut.has_area(): draw_texture_rect_region(g.terrain.maps[k], cut, Rect2((cut.position - t.position) / z, cut.size / z))
	for id in g.views:
		var v = g.views[id]; var q := mid + (Vector2(v.node.position.x, v.node.position.z) - p) * z
		if r.has_point(q) and not v.dead: draw_circle(q, 4.0 if v.player else 2.5, PAPER if id == g.my_id else Color("6db4f2") if v.player else Color("e2574c"))
	var marks := [[Vector2.ZERO, Color("ffd45e")]]
	for w in W.places(): if w.kind == "way" and w.i > 0: marks.append([w.pos, PLACE_COL.way])
	for f in g.me.get("party", []): if f[0] != g.settings.name: marks.append([f[1], Color("6db4f2")])
	for l in W.lairs(): marks.append([l.pos, Color("c06bff")])
	for m in marks: # off-map places stick to the edge as a compass
		var d: Vector2 = (m[0] - p) * z; var lim := maxf(absf(d.x), absf(d.y)) / 86.0
		if lim > 1.0: d /= lim
		draw_rect(Rect2(mid + d - Vector2(4, 4), Vector2(8, 8)), Color("14222b")); draw_rect(Rect2(mid + d - Vector2(3, 3), Vector2(6, 6)), m[1])
	_text(Vector2(mid.x, r.end.y + 24), "%s (%d, %d)" % [W.place_name(p), roundi(p.x), roundi(p.y)], 15, PAPER)

func _quest() -> void:
	var s: Dictionary = g.me.save; var x := size.x - 16; var q: Dictionary = g.quest()
	_text(Vector2(x, 258), q.title if s.accepted else "Talk to Odile in town", 17, Color("ffd45e"), 2)
	if s.accepted: _text(Vector2(x, 280), "Return to Odile" if s.progress >= q.n else "%d / %d %s" % [s.progress, q.n, D.MOBS[q.what].name if q.what != "" else "monsters"], 15, PAPER, 2)
	_text(Vector2(x, size.y - 16), "H for controls", 14, Color("9fb3b8"), 2)
	if g.host_note != "": _text(Vector2(x, size.y - 38), g.host_note, 14, Color("9fb3b8"), 2)
