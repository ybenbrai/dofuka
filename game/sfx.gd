extends Node
## Small synthesised sounds, generated at startup.

var _s := {}
var _p: Array[AudioStreamPlayer] = []
var _i := 0

func _ready() -> void:
	if DisplayServer.get_name() == "headless": return
	_s = {"hit": _make(240, 90, 0.09, 0.5), "cast": _make(420, 760, 0.12, 0.12), "burst": _make(150, 40, 0.3, 0.75), "hurt": _make(170, 110, 0.14, 0.3),
		"heal": _make(520, 880, 0.22, 0.0), "loot": _make(880, 1320, 0.16, 0.0), "level": _make(440, 1320, 0.5, 0.0), "deny": _make(150, 140, 0.08, 0.0), "die": _make(300, 50, 0.25, 0.4)}
	for i in 10: var a := AudioStreamPlayer.new(); a.volume_db = -14; add_child(a); _p.append(a)

func _make(f0: float, f1: float, dur: float, noise: float) -> AudioStreamWAV:
	var n := int(22050 * dur); var d := PackedByteArray(); d.resize(n * 2); var ph := 0.0; var low := 0.0
	for i in n:
		var t := float(i) / n
		ph += TAU * lerpf(f0, f1, t) / 22050.0
		low = lerpf(low, randf_range(-1, 1), 0.35)
		d.encode_s16(i * 2, int(clampf(lerpf(sin(ph) + 0.25 * sin(ph * 2), low * 1.6, noise) * pow(1.0 - t, 1.8) * minf(1.0, i / 60.0), -1, 1) * 26000))
	var w := AudioStreamWAV.new(); w.format = AudioStreamWAV.FORMAT_16_BITS; w.mix_rate = 22050; w.data = d
	return w

func play(k: String) -> void:
	if _p.is_empty(): return
	_i = (_i + 1) % _p.size(); _p[_i].stream = _s[k]; _p[_i].pitch_scale = randf_range(0.93, 1.07); _p[_i].play()
