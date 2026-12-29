extends Control
## Checks for a newer game pack, downloads and verifies it, then starts the game.
## Never reference res://game/ scripts here: they must load after the update pack is mounted.

const DIR := "user://updates"
const RECORD := "user://updates/installed.json"

var bundled: String = ProjectSettings.get_setting("application/config/version")
var installed := {}       # {version, file, sha256}
var manifest := {}
var http := HTTPRequest.new()
var status := Label.new()
var notes := Label.new()
var bar := ProgressBar.new()
var play := Button.new()
var downloading := false

func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)
	if FileAccess.file_exists(RECORD):
		var r = JSON.parse_string(FileAccess.get_file_as_string(RECORD))
		if valid_manifest(r) and newer(r.version, bundled): installed = r
	_ui()
	add_child(http)
	http.use_threads = true
	if "--play" in OS.get_cmdline_user_args(): start.call_deferred(); return
	check()
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--launcher-shot="):
			await get_tree().create_timer(1.0).timeout
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png(a.trim_prefix("--launcher-shot=")); get_tree().quit()

func current() -> String: return installed.get("version", bundled)

static func newer(a: String, b: String) -> bool:
	var x := a.split("."); var y := b.split(".")
	for i in 3:
		var p := int(x[i]) if i < x.size() else 0
		var q := int(y[i]) if i < y.size() else 0
		if p != q: return p > q
	return false

static func valid_manifest(m) -> bool:
	return m is Dictionary and m.get("version") is String and m.get("sha256") is String and RegEx.create_from_string("^\\d+\\.\\d+\\.\\d+$").search(m.version) != null and m.sha256.length() == 64

static func safe_url(u: String) -> bool: return u.begins_with("https://") or u.begins_with("http://127.0.0.1:")

func manifest_url() -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--manifest="): return a.trim_prefix("--manifest=")
	var c := ConfigFile.new(); c.load("res://launcher/launcher.cfg")
	return c.get_value("updates", "manifest_url", "")

func check() -> void:
	var url := manifest_url()
	if url == "": say("Version %s. Online updates are not set up yet." % current()); return
	if not safe_url(url): say("The update address must start with https."); return
	say("Checking for updates...")
	http.timeout = 10.0
	http.request_completed.connect(_on_manifest, CONNECT_ONE_SHOT)
	if http.request(url) != OK: say("Could not check for updates. You can still play version %s." % current())

func _on_manifest(result: int, code: int, _h: PackedStringArray, body: PackedByteArray) -> void:
	var m = JSON.parse_string(body.get_string_from_utf8()) if result == OK and code == 200 else null
	if not valid_manifest(m) or not safe_url(str(m.get("url", ""))): say("Could not check for updates. You can still play version %s." % current()); return
	manifest = m
	notes.text = str(m.get("notes", ""))
	if not newer(m.version, current()): say("Version %s is up to date." % current()); return
	downloading = true; play.disabled = true; bar.visible = true
	say("Downloading version %s..." % m.version)
	http.timeout = 0.0
	http.download_file = "%s/game-%s.pck" % [DIR, m.version]
	http.request_completed.connect(_on_pack, CONNECT_ONE_SHOT)
	if http.request(m.url) != OK: _on_pack(FAILED, 0, [], [])

func _on_pack(result: int, code: int, _h: PackedStringArray, _b: PackedByteArray) -> void:
	downloading = false; play.disabled = session.is_empty(); bar.visible = false
	var file := http.download_file
	if result != OK or code != 200 or FileAccess.get_sha256(file) != manifest.sha256.to_lower():
		DirAccess.remove_absolute(file)
		say("The update did not download correctly, so it was discarded. You can still play version %s." % current()); return
	var old: String = installed.get("file", "")
	installed = {"version": manifest.version, "file": file, "sha256": manifest.sha256.to_lower()}
	var f := FileAccess.open(RECORD, FileAccess.WRITE); f.store_string(JSON.stringify(installed)); f.close()
	if old != "" and old != file: DirAccess.remove_absolute(old)
	say("Updated to version %s." % installed.version)
	if "--quit-after-update" in OS.get_cmdline_user_args(): start()

func start() -> void:
	if installed.has("file"):
		if FileAccess.get_sha256(installed.file) != installed.sha256 or not ProjectSettings.load_resource_pack(installed.file):
			installed = {}; DirAccess.remove_absolute(RECORD)
			say("The downloaded update is damaged. Restart to download it again, or press Play for version %s." % bundled); return
	if session.size(): Engine.set_meta("account", session)
	get_tree().change_scene_to_file("res://game/game.tscn")

func _process(_d: float) -> void:
	if downloading and http.get_body_size() > 0: bar.value = 100.0 * http.get_downloaded_bytes() / http.get_body_size()

func say(t: String) -> void: status.text = t; print("[launcher] ", t)

# ---------------------------------------------------------------- account
# There is no central server. This file only remembers who uses this computer; each world checks logins itself.
const ACCOUNTS := "user://accounts.json"
const SESSION := "user://session.json"
var session := {}  # {user, key}
var card := VBoxContainer.new()
var user_edit := LineEdit.new()
var pass_edit := LineEdit.new()
var stay := CheckBox.new()
var hint := Label.new()

func _read(p: String) -> Dictionary:
	var d = JSON.parse_string(FileAccess.get_file_as_string(p)) if FileAccess.file_exists(p) else null
	return d if d is Dictionary else {}
func _write(p: String, d: Dictionary) -> void:
	var f := FileAccess.open(p, FileAccess.WRITE)
	if f: f.store_string(JSON.stringify(d)); f.close()
## Slow on purpose, so guessing passwords from a stolen file takes long.
static func derive(user: String, password: String) -> PackedByteArray:
	var salt := ("thornwake:" + user.to_lower()).to_utf8_buffer(); var k := password.to_utf8_buffer(); var c := Crypto.new(); var u := c.hmac_digest(HashingContext.HASH_SHA256, k, salt); var out := u.duplicate()
	for i in 20000:
		u = c.hmac_digest(HashingContext.HASH_SHA256, k, u)
		for j in range(0, 32, 8): out.encode_u64(j, out.decode_u64(j) ^ u.decode_u64(j))
	return out
static func proof(key: PackedByteArray) -> String: return Crypto.new().hmac_digest(HashingContext.HASH_SHA256, key, "this computer".to_utf8_buffer()).hex_encode()

func sign_in(create: bool) -> void:
	var user := user_edit.text.strip_edges(); var all := _read(ACCOUNTS); var id := user.to_lower()
	if RegEx.create_from_string("^[A-Za-z0-9_-]{3,16}$").search(user) == null: hint.text = "Account names use 3 to 16 letters, numbers, - or _."; return
	if pass_edit.text.length() < 6: hint.text = "Use a password of at least 6 characters."; return
	if create and all.has(id): hint.text = "That account already exists here. Sign in instead."; return
	if not create and not all.has(id): hint.text = "No account called %s on this computer yet. Create it, using the same password as on your other computer if you have one." % user; return
	var key := derive(user, pass_edit.text)
	if create: all[id] = {"name": user, "check": proof(key)}; _write(ACCOUNTS, all)
	elif all[id].check != proof(key): hint.text = "Wrong password."; return
	session = {"user": all[id].name, "key": key}; pass_edit.text = ""; hint.text = ""
	if stay.button_pressed: _write(SESSION, {"user": session.user, "key": key.hex_encode()})
	_card()

func sign_out() -> void:
	session = {}
	if FileAccess.file_exists(SESSION): DirAccess.remove_absolute(SESSION)
	_card()

func _button(parent: Node, t: String, f: Callable) -> Button:
	var b := Button.new(); b.text = t; b.custom_minimum_size.y = 42; b.pressed.connect(f); parent.add_child(b)
	for s in [["normal", "2c4450"], ["hover", "3a5a68"], ["pressed", "223640"]]: b.add_theme_stylebox_override(s[0], _flat(s[1]))
	return b
func _flat(c: String, a := 1.0) -> StyleBoxFlat:
	var s := StyleBoxFlat.new(); s.bg_color = Color(Color(c), a); s.set_corner_radius_all(8); s.set_content_margin_all(12); return s
func _text(parent: Node, l: Label, t: String, size_: int, c: String) -> void:
	l.text = t; l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART; l.add_theme_font_size_override("font_size", size_); l.add_theme_color_override("font_color", Color(c)); parent.add_child(l)

func _card() -> void:
	for c in card.get_children(): card.remove_child(c); if not c in [user_edit, pass_edit, stay, hint]: c.queue_free()
	play.disabled = session.is_empty() or downloading
	if session.is_empty():
		_text(card, Label.new(), "Sign in", 28, "f6e7c8")
		card.add_child(user_edit); card.add_child(pass_edit); card.add_child(stay)
		_button(card, "Sign in", sign_in.bind(false)); _button(card, "Create account", sign_in.bind(true))
		_text(card, hint, hint.text, 15, "ffb08a")
	else:
		_text(card, Label.new(), "Welcome, " + session.user, 28, "f6e7c8")
		_text(card, Label.new(), "Press Play to choose a server and a character.", 16, "9fc4bf")
		_button(card, "Use another account", sign_out)

func _ui() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var bg := TextureRect.new(); bg.texture = load("res://launcher/background.jpg"); bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE; bg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED; bg.set_anchors_preset(PRESET_FULL_RECT); add_child(bg)
	var side := PanelContainer.new(); side.add_theme_stylebox_override("panel", _flat("14222b", 0.93)); side.set_anchors_preset(PRESET_RIGHT_WIDE); side.offset_left = -420; add_child(side)
	var pad := MarginContainer.new(); side.add_child(pad)
	for m in ["left", "right", "top", "bottom"]: pad.add_theme_constant_override("margin_" + m, 26)
	card.alignment = BoxContainer.ALIGNMENT_CENTER; card.add_theme_constant_override("separation", 14); pad.add_child(card)
	var top := VBoxContainer.new(); top.position = Vector2(56, 44); top.custom_minimum_size.x = 640; add_child(top)
	var title := Label.new(); _text(top, title, "Thornwake", 80, "fff3d6"); title.add_theme_constant_override("outline_size", 14); title.add_theme_color_override("font_outline_color", Color("14222b"))
	_text(top, notes, "Version 0.2: named regions, waystones, town services, accounts and character creation.", 18, "fff3d6"); notes.add_theme_constant_override("outline_size", 8); notes.add_theme_color_override("font_outline_color", Color("14222b"))
	var foot := PanelContainer.new(); foot.add_theme_stylebox_override("panel", _flat("14222b", 0.93)); foot.set_anchors_preset(PRESET_BOTTOM_WIDE); foot.offset_top = -120; foot.offset_right = -420; add_child(foot)
	var row := HBoxContainer.new(); row.add_theme_constant_override("separation", 24); foot.add_child(row)
	var left := VBoxContainer.new(); left.size_flags_horizontal = SIZE_EXPAND_FILL; left.alignment = BoxContainer.ALIGNMENT_CENTER; row.add_child(left)
	_text(left, status, "", 16, "c9d8d4"); bar.visible = false; bar.custom_minimum_size.y = 16; left.add_child(bar)
	play.text = "Play"; play.custom_minimum_size = Vector2(240, 72); play.size_flags_vertical = SIZE_SHRINK_CENTER; play.add_theme_font_size_override("font_size", 30); play.pressed.connect(start); row.add_child(play)
	for s in [["normal", "d9653f"], ["hover", "ee7a50"], ["pressed", "b84f2d"], ["disabled", "4a5560"]]: play.add_theme_stylebox_override(s[0], _flat(s[1]))
	user_edit.placeholder_text = "Account name"; pass_edit.placeholder_text = "Password"; pass_edit.secret = true; stay.text = "Stay signed in on this computer"
	for e in [user_edit, pass_edit]: e.add_theme_stylebox_override("normal", _flat("20313a")); e.custom_minimum_size.y = 44
	pass_edit.text_submitted.connect(func(_t): sign_in(false))
	var old := _read(SESSION)
	if old.get("user") is String and old.get("key") is String and _read(ACCOUNTS).get(old.user.to_lower(), {}).get("check", "") == proof(old.key.hex_decode()): session = {"user": old.user, "key": old.key.hex_decode()}
	_card()
