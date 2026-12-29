extends RefCounted
## All tunable content: classes, spells, monsters, gear, quests. Add things here first.

const VERSION := "0.2.0"
const AP_MAX := 8.0
const AP_REGEN := 0.85
const STATS := ["vigor", "might", "focus", "stride"]
const STAT_HELP := {"vigor": "+9 health", "might": "+3% damage and healing", "focus": "+3% action point regen", "stride": "+1% move speed"}

const COL := {
	"ember": Color("ff8a4c"), "root": Color("8fce5a"), "gale": Color("bfe8dc"), "brine": Color("59b9e6"), "blunt": Color("f0e2c0")}

## Spell types: bolt, zone, cone, dash, blink. push > 0 shoves away, push < 0 pulls in (tiles).
const CLASSES := {
	"cinderwright": {
		"name": "Cinderwright", "role": "Ranged burst", "elem": "ember", "hp": 200, "speed": 4.7, "aa_range": 5.5, "aa_dmg": 13, "aa_time": 0.95,
		"spells": [
			{"name": "Kiln Spike", "type": "bolt", "ap": 2, "cd": 1.2, "range": 9, "speed": 15, "width": 0.4, "dmg": 34, "desc": "A bolt that hits the first enemy in its way."},
			{"name": "Banked Coals", "type": "zone", "ap": 3, "cd": 5, "range": 8, "shape": "diamond", "size": 2, "delay": 0.65, "dmg": 30, "ticks": 4, "every": 0.6, "tick_dmg": 9, "desc": "Coals burst, then keep burning the tiles."},
			{"name": "Soot Step", "type": "blink", "ap": 2, "cd": 9, "range": 5, "nova": 1, "dmg": 20, "push": 1.5, "desc": "Vanish and reappear, shoving enemies nearby."},
			{"name": "Open the Furnace", "type": "zone", "ap": 6, "cd": 38, "range": 9, "shape": "diamond", "size": 3, "delay": 1.0, "dmg": 120, "stun": 1.0, "desc": "A huge delayed blast that stuns."}]},
	"rootwarden": {
		"name": "Rootwarden", "role": "Tough protector", "elem": "root", "hp": 290, "speed": 4.6, "aa_range": 1.7, "aa_dmg": 17, "aa_time": 0.9,
		"spells": [
			{"name": "Bramble Line", "type": "bolt", "ap": 2, "cd": 6, "range": 7, "speed": 14, "width": 0.5, "dmg": 24, "push": -5, "slow": 1.5, "desc": "Drags the first enemy hit towards you."},
			{"name": "Shared Bark", "type": "zone", "ap": 3, "cd": 10, "range": 0, "shape": "diamond", "size": 3, "delay": 0.0, "shield": 60, "desc": "Shields you and every ally close by."},
			{"name": "Shoulder the Hill", "type": "dash", "ap": 2, "cd": 8, "range": 5, "speed": 17, "dmg": 26, "push": 3, "desc": "Charge, shoving enemies. Into a wall hurts more."},
			{"name": "Old Roots Wake", "type": "zone", "ap": 5, "cd": 32, "range": 0, "shape": "cross", "size": 6, "delay": 0.7, "dmg": 80, "stun": 1.6, "desc": "Roots erupt in a long cross and stun."}]},
	"galestring": {
		"name": "Galestring", "role": "Swift archer", "elem": "gale", "hp": 205, "speed": 5.0, "aa_range": 6.5, "aa_dmg": 14, "aa_time": 0.75,
		"spells": [
			{"name": "Threading Shot", "type": "bolt", "ap": 2, "cd": 2.2, "range": 11, "speed": 20, "width": 0.35, "dmg": 27, "pierce": true, "desc": "Pierces every enemy in the line."},
			{"name": "Scattered Flock", "type": "bolt", "ap": 3, "cd": 5, "range": 6, "speed": 16, "width": 0.35, "dmg": 17, "count": 5, "spread": 0.18, "desc": "Five arrows in a fan. Strong up close."},
			{"name": "Backwind", "type": "dash", "ap": 2, "cd": 8, "range": 4.5, "speed": 18, "back": true, "leave": {"shape": "diamond", "size": 2, "dmg": 16, "slow": 2.5, "delay": 0.25}, "desc": "Leap away from the cursor, leaving a slowing gust."},
			{"name": "The Long Exhale", "type": "bolt", "ap": 5, "cd": 34, "range": 16, "speed": 17, "width": 1.1, "dmg": 95, "pierce": true, "push": 5, "desc": "A wide storm that carries enemies away."}]},
	"brinekeeper": {
		"name": "Brinekeeper", "role": "Healer", "elem": "brine", "hp": 220, "speed": 4.7, "aa_range": 5.0, "aa_dmg": 12, "aa_time": 0.95,
		"spells": [
			{"name": "Give and Take", "type": "bolt", "ap": 2, "cd": 1.8, "range": 9, "speed": 13, "width": 0.5, "dmg": 24, "heal": 24, "pierce": true, "desc": "Hurts enemies and heals allies it passes."},
			{"name": "Tidepool", "type": "zone", "ap": 3, "cd": 9, "range": 7, "shape": "diamond", "size": 2, "delay": 0.2, "ticks": 6, "every": 0.6, "tick_heal": 11, "tick_dmg": 5, "slow": 0.8, "desc": "Water that heals allies and slows enemies."},
			{"name": "Undertow", "type": "cone", "ap": 2, "cd": 7, "range": 4.5, "angle": 0.7, "dmg": 20, "push": 3.5, "desc": "A wave that shoves everything in front."},
			{"name": "High Water", "type": "zone", "ap": 6, "cd": 40, "range": 8, "shape": "diamond", "size": 4, "delay": 0.8, "dmg": 65, "heal": 90, "stun": 0.8, "desc": "A flood that heals allies and stuns enemies."}]},
}

const MOBS := {
	"dripling": {"name": "Dripling", "elem": "brine", "weak": "gale", "hp": 62, "dmg": 9, "speed": 3.0, "r": 0.35, "xp": 10, "gold": 3, "attack": "melee", "range": 1.3, "windup": 0.45, "cd": 1.5},
	"lampwing": {"name": "Lampwing", "elem": "ember", "weak": "brine", "hp": 48, "dmg": 11, "speed": 3.4, "r": 0.3, "xp": 12, "gold": 4, "attack": "bolt", "range": 6.0, "windup": 0.6, "cd": 2.2},
	"thistlejack": {"name": "Thistlejack", "elem": "root", "weak": "ember", "hp": 70, "dmg": 16, "speed": 2.6, "r": 0.35, "xp": 14, "gold": 5, "attack": "lob", "range": 7.0, "windup": 1.0, "cd": 3.2},
	"shardback": {"name": "Shardback", "elem": "gale", "weak": "root", "hp": 150, "dmg": 22, "speed": 2.2, "r": 0.5, "xp": 24, "gold": 9, "attack": "charge", "range": 5.5, "windup": 0.9, "cd": 4.0},
	"tollmaw": {"name": "Tollmaw", "elem": "blunt", "weak": "", "hp": 900, "dmg": 30, "speed": 2.4, "r": 0.9, "xp": 260, "gold": 90, "attack": "boss", "range": 6.0, "windup": 1.0, "cd": 2.6, "boss": true},
}
## Which monsters live in each biome.
const PACKS := [["dripling", "dripling", "lampwing"], ["lampwing", "thistlejack", "thistlejack"], ["shardback", "dripling", "lampwing"], ["shardback", "thistlejack", "lampwing"]]

const SLOTS := ["weapon", "hood", "cloak", "ring"]
const RARITY := [["Worn", Color("c9c4b4"), 1.0], ["Fine", Color("7fd08a"), 1.5], ["Storied", Color("6db4f2"), 2.2], ["Wakebound", Color("f2b84b"), 3.2]]
const ITEM_NAMES := {
	"weapon": ["Lantern Hook", "Split Oar", "Tuning Fork", "Reed Whistle"], "hood": ["Rain Hood", "Bark Mask", "Moth Veil", "Salt Cap"],
	"cloak": ["Ferry Cloak", "Leaf Mantle", "Ash Shawl", "Road Coat"], "ring": ["Knot Ring", "Pebble Band", "Bell Shard", "Seed Loop"]}

const QUESTS := [
	{"title": "Wet Boots", "text": "Driplings are puddling over the road. Pop six of them.", "kind": "kill", "what": "dripling", "n": 6, "xp": 90, "gold": 40},
	{"title": "Lights Out", "text": "Lampwings lead travellers off the path at night. Bring down six.", "kind": "kill", "what": "lampwing", "n": 6, "xp": 150, "gold": 60},
	{"title": "The Bell in the East", "text": "Follow the east road to the standing stones. Something there rings by itself. Silence it.", "kind": "kill", "what": "tollmaw", "n": 1, "xp": 400, "gold": 150},
	{"title": "Roadwarden's Bounty", "text": "The roads always need clearing. Defeat fifteen monsters of any kind.", "kind": "kill", "what": "", "n": 15, "xp": 380, "gold": 160}]

static func xp_need(level: int) -> int:
	return int(60.0 * pow(level, 1.5))
