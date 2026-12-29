extends RefCounted
## Characters and monsters: loading and procedural animation.

const D := preload("res://game/data.gd")
static var _mats := {}
static var _skins := {}

static func mat(c: Color, glow := false) -> StandardMaterial3D:
	var key := [c, glow]
	if _mats.has(key): return _mats[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = c; m.roughness = 1.0
	m.diffuse_mode = BaseMaterial3D.DIFFUSE_TOON; m.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	if glow: m.emission_enabled = true; m.emission = c; m.emission_energy_multiplier = 0.8
	_mats[key] = m
	return m

static func part(parent: Node3D, mesh: Mesh, c: Color, pos: Vector3, scl := Vector3.ONE, rot := Vector3.ZERO, glow := false) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh; mi.material_override = mat(c, glow)
	mi.position = pos; mi.scale = scl; mi.rotation = rot
	parent.add_child(mi)
	return mi

static func ball() -> SphereMesh:
	var m := SphereMesh.new(); m.radius = 0.5; m.height = 1.0; m.radial_segments = 16; m.rings = 8; return m
static func cyl(top: float, bottom: float, h: float) -> CylinderMesh:
	var m := CylinderMesh.new(); m.top_radius = top; m.bottom_radius = bottom; m.height = h; m.radial_segments = 14; m.rings = 1; return m
## Models come from art/src/build_art.py and face +X. Named nodes (body, legl, arml, wings) are what animate() moves.
const PREVIEW := {"cinderwright": Color("a03c3c"), "rootwarden": Color("4d7348"), "galestring": Color("3f9a9c"), "brinekeeper": Color("3a75a8")}
static func build(kind: String, dye := 0) -> Node3D:
	var root: Node3D = load("res://art/%s.glb" % kind).instantiate()
	if not _skins.has(dye):
		var s := ShaderMaterial.new(); s.shader = preload("res://game/prop.gdshader"); s.set_shader_parameter("dye", dye / 6.0); _skins[dye] = s
	for m in root.find_children("*", "MeshInstance3D", true, false): m.material_override = _skins[dye]
	return root

static func animate(m: Node3D, kind: String, t: float, moving: bool, action: float) -> void:
	var b: Node3D = m.get_node("body")
	var walk := t * 11.0
	var legs := m.get_node_or_null("legl")
	if legs:
		var a := sin(walk) * 0.75 if moving else 0.0
		legs.rotation.z = a; m.get_node("legr").rotation.z = -a
	match kind:
		"dripling":
			var h := absf(sin(t * 7.0)) if moving else 0.12 * sin(t * 2.5) + 0.12
			b.position.y = h * 0.25; b.scale = Vector3(1.1 - h * 0.2, 0.85 + h * 0.3, 1.1 - h * 0.2)
		"lampwing":
			b.position.y = sin(t * 3.0) * 0.12
			b.get_node("wingl").rotation.x = sin(t * 16.0) * 0.7; b.get_node("wingr").rotation.x = -sin(t * 16.0) * 0.7
		"shardback": b.rotation.x = sin(walk * 0.6) * 0.06 if moving else 0.0
		"tollmaw":
			b.rotation.x = sin(walk * 0.4) * 0.12 if moving else sin(t * 1.4) * 0.03
			b.get_node("tongue").rotation.x = sin(t * 3.0) * 0.5
		_:
			b.position.y = absf(sin(walk)) * 0.06 if moving else sin(t * 2.2) * 0.015
			if b.has_node("arml"):
				b.get_node("arml").rotation.z = -sin(walk) * 0.5 if moving else 0.0
				b.get_node("armr").rotation.z = (sin(walk) * 0.35 if moving else 0.0) + action * 1.7
	b.rotation.z = -action * (0.12 if b.has_node("arml") else 0.35)
