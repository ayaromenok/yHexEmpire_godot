extends Node2D
## Headless data validation scene.
## Run: godot --headless --path . scenes/data_test.tscn --quit-after 1200
##
## Verifies that the YAML data files load, that the terrain/unit/tech data is
## complete and coherent, and that the .hea save/load round-trips through the
## shared YAML writer/parser used by Game.

const YamlUtil = preload("res://scripts/yaml.gd")

var failures := 0

func _ready() -> void:
	print("=== DATA TEST START ===")
	_check_terrains()
	_check_units()
	_check_techs()
	_check_config()
	_check_yaml_roundtrip()
	_check_save_load()
	print("=== DATA TEST DONE ===")
	if failures > 0:
		print("RESULT: FAIL (%d problems)" % failures)
		get_tree().quit(1)
	else:
		print("RESULT: PASS")
		get_tree().quit(0)

func _fail(message: String) -> void:
	failures += 1
	printerr("  FAIL: %s" % message)

func _check_terrains() -> void:
	print("-- terrains --")
	if Data.terrains.size() != 6:
		_fail("expected 6 terrains, got %d" % Data.terrains.size())
	var ids := {}
	for t in Data.terrains:
		if ids.has(t.id):
			_fail("duplicate terrain id %d" % t.id)
		ids[t.id] = true
		for key in ["name", "color", "defense", "move_cost", "base_food", "base_prod", "base_culture"]:
			if not t.has(key):
				_fail("terrain %s missing %s" % [t.key, key])
		if not (t.get("color") is Color):
			_fail("terrain %s color is not a Color" % t.key)
		if t.move_cost < 0:
			# water and mountain are impassable by design
			if t.name not in ["Water", "Mountain"]:
				_fail("terrain %s has impassable move_cost %s" % [t.key, t.move_cost])
	for key in ["water", "grass", "forest", "hills", "mountain", "desert"]:
		if not Data.terrains_by_name.has(key):
			_fail("missing terrain %s" % key)

func _check_units() -> void:
	print("-- units --")
	for key in ["warrior", "archer", "knight"]:
		var def = Data.unit(key)
		if def.is_empty():
			_fail("unit %s missing" % key)
			continue
		for k in ["name", "cost", "power", "hp", "move", "range", "req", "desc"]:
			if not def.has(k):
				_fail("unit %s missing %s" % [key, k])

func _check_techs() -> void:
	print("-- techs --")
	if Data.techs.size() != 8:
		_fail("expected 8 techs, got %d" % Data.techs.size())
	var names := {}
	for t in Data.techs:
		names[t.name] = true
		if not t.has("cost") or not t.has("prereq") or not t.has("desc"):
			_fail("tech %s missing cost/prereq/desc" % t.name)
		if not (t.prereq is Array):
			_fail("tech %s prereq is not an array" % t.name)
	for t in Data.techs:
		for prereq in t.prereq:
			if not names.has(prereq):
				_fail("tech %s requires unknown tech %s" % [t.name, prereq])

func _check_config() -> void:
	print("-- config --")
	var cfg = Data.config
	if cfg.is_empty():
		_fail("config did not load")
		return
	for key in ["map_radius", "hex_size", "city_vision_radius", "unit_vision_radius",
			"claim_radius", "founding_cost", "max_pop", "max_cities",
			"city_names", "players", "generation", "ai"]:
		if not cfg.has(key):
			_fail("config missing %s" % key)
	var players = cfg.get("players", [])
	if players.size() < 2:
		_fail("config players roster too small: %d" % players.size())
	if players.size() > 0 and not players[0].get("is_human", false):
		_fail("config players[0] must be the human player")
	for p in players:
		if not p.has("name") or not p.has("color"):
			_fail("player missing name/color: %s" % str(p))
	var gen = cfg.get("generation", {})
	for key in ["elev_water_max", "elev_mountain_min", "elev_hills_min",
			"moist_desert_min", "moist_forest_min", "min_spawn_distance"]:
		if not gen.has(key):
			_fail("generation missing %s" % key)
	var ai = cfg.get("ai", {})
	for key in ["start_unit_type", "heavy_unit", "ranged_unit"]:
		if not ai.has(key):
			_fail("ai missing %s" % key)

func _check_yaml_roundtrip() -> void:
	print("-- yaml round-trip --")
	var payload := {
		"version": 1,
		"name": "round trip",
		"nested": {"count": 3, "flags": {"a": true, "b": false, "c": null}},
		"tags": ["one", "two", "three"],
		"inline": [1, 2, 3],
		"list_of_maps": [
			{"name": "alpha", "cost": 2, "prereq": ["beta"]},
			{"name": "beta", "cost": 4, "prereq": []},
		],
		"float_value": 0.086,
		"negative": -7,
		"null_value": null,
	}
	var text := YamlUtil.write(payload)
	var parsed = YamlUtil.parse(text)
	if parsed == null:
		_fail("YAML round-trip failed to parse")
		return
	if parsed.version != 1:
		_fail("version mismatch: %s" % str(parsed.get("version")))
	if parsed.name != "round trip":
		_fail("name mismatch: %s" % str(parsed.get("name")))
	if parsed.nested.count != 3:
		_fail("nested count mismatch")
	if parsed.nested.flags.a != true:
		_fail("nested bool mismatch")
	if parsed.nested.flags.c != null:
		_fail("nested null mismatch")
	if parsed.tags.size() != 3 or parsed.tags[0] != "one" or parsed.tags[2] != "three":
		_fail("inline array mismatch")
	if parsed.inline != [1, 2, 3]:
		_fail("inline int array mismatch: %s" % str(parsed.get("inline")))
	if parsed.list_of_maps.size() != 2 or parsed.list_of_maps[0].name != "alpha":
		_fail("list of maps mismatch")
	if parsed.list_of_maps[0].get("prereq", []).size() != 1:
		_fail("nested inline prereq mismatch")
	if parsed.float_value != 0.086:
		_fail("float mismatch: %s" % str(parsed.get("float_value")))
	if parsed.negative != -7:
		_fail("negative int mismatch")
	if parsed.get("null_value") != null:
		_fail("null mismatch")

func _check_save_load() -> void:
	print("-- save/load round-trip --")
	var gm := preload("res://scripts/game.gd").new()
	add_child(gm)
	gm.init_game(42)
	var before_players: int = gm.players.size()
	var before_cities: int = gm.players[0].cities.size()
	var save_path := "user://data_test_save.hea"
	if not gm.save_to_file(save_path):
		_fail("save failed")
		return
	var gm2 := preload("res://scripts/game.gd").new()
	add_child(gm2)
	if not gm2.load_from_file(save_path):
		_fail("load failed")
		return
	if gm2.players.size() != before_players:
		_fail("loaded player count mismatch: %d" % gm2.players.size())
	if gm2.players[0].cities.size() != before_cities:
		_fail("loaded city count mismatch")
	if gm2.seed != 42:
		_fail("loaded seed mismatch: %d" % gm2.seed)
	if gm2.turn_number != 1:
		_fail("loaded turn mismatch")
	if gm2.tiles.size() != gm.tiles.size():
		_fail("loaded tile count mismatch")
	print("  save/load round-trip OK (seed=%d, turn=%d)" % [gm2.seed, gm2.turn_number])
