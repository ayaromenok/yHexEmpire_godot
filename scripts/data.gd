## Data loader: reads game data from YAML files in res://data/.
##
## This is the single source of truth for all static game data:
##   - terrains (landscape tiles)  -> data/terrains.yaml
##   - unit types                  -> data/units.yaml
##   - technology tree             -> data/techs.yaml
##   - game config / balance       -> data/config.yaml
##
## Game logic (game.gd) and UI (map_view.gd, main.gd) read this singleton;
## no game data lives in the logic or UI scripts.
extends Node

const YamlUtil = preload("res://scripts/yaml.gd")

var terrains_by_id: Array = []          # indexed by terrain id
var terrains: Array = []                # all terrain definitions (~in id order)
var terrains_by_name: Dictionary = {}
var units: Dictionary = {}              # key -> unit definition
var techs: Array = []                   # ordered technology definitions
var techs_by_name: Dictionary = {}
var config: Dictionary = {}

signal loaded()

const DATA_DIR := "res://data/"

func _ready() -> void:
	_load_all()

# ---------------------------------------------------------------
# Loading
# ---------------------------------------------------------------
func _load_all() -> void:
	terrains = _load_terrains(_read_yaml("terrains.yaml"))
	terrains_by_name = {}
	terrains_by_id = []
	var max_id := -1
	for t in terrains:
		terrains_by_name[t.key] = t
		max_id = max(max_id, t.id)
	terrains_by_id.resize(max_id + 1)
	for t in terrains:
		terrains_by_id[t.id] = t
	units = _load_units(_read_yaml("units.yaml"))
	var techs_raw = _read_yaml("techs.yaml")
	techs = _load_techs(techs_raw)
	techs_by_name = {}
	for t in techs:
		techs_by_name[t.name] = t
	config = _load_config(_read_yaml("config.yaml"))
	loaded.emit()

func _read_yaml(filename: String):
	var path := DATA_DIR + filename
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		push_error("Data: cannot open %s" % path)
		return {}
	var text := f.get_as_text()
	f.close()
	var parsed = YamlUtil.parse(text)
	if parsed == null:
		push_error("Data: failed to parse %s" % path)
		return {}
	return parsed

func _load_terrains(raw: Dictionary) -> Array:
	var out: Array = []
	for key in raw.get("terrains", {}):
		var t: Dictionary = raw["terrains"][key]
		var col = t.get("color", [0.5, 0.5, 0.5])
		if not (col is Array) or col.size() < 3:
			col = [0.5, 0.5, 0.5]
		var def := {
			"key": key,
			"id": int(t.get("id", -1)),
			"name": String(t.get("name", key)),
			"color": Color(float(col[0]), float(col[1]), float(col[2])),
			"defense": int(t.get("defense", 0)),
			"move_cost": int(t.get("move_cost", 1)),
			"base_food": int(t.get("base_food", 0)),
			"base_prod": int(t.get("base_prod", 0)),
			"base_culture": int(t.get("base_culture", 0)),
		}
		out.append(def)
	out.sort_custom(func(a, b): return a.id < b.id)
	return out

func _load_units(raw: Dictionary) -> Dictionary:
	var out := {}
	for key in raw.get("units", {}):
		var u: Dictionary = raw["units"][key]
		var def := {}
		for k in u:
			var v = u[k]
			match k:
				"cost": def[k] = int(v)
				"power", "hp", "move", "range": def[k] = int(v)
				"req": def[k] = String(v) if v != null else ""
				"name": def[k] = String(v)
				"desc": def[k] = String(v) if v != null else ""
				_: def[k] = v
		out[key] = def
	return out

func _load_techs(raw: Dictionary) -> Array:
	var out: Array = []
	for item in raw.get("techs", []):
		if not (item is Dictionary):
			continue
		var def := {}
		for k in item:
			var v = item[k]
			match k:
				"name": def["name"] = String(v)
				"cost": def["cost"] = int(v)
				"prereq":
					var plist: Array = []
					if v is Array:
						for p in v:
							if p != null:
								plist.append(String(p))
					def["prereq"] = plist
				"desc": def["desc"] = String(v) if v != null else ""
				_:
					if v is float:
						def[k] = int(v)
					elif v is int:
						def[k] = v
					elif v is String:
						def[k] = String(v)
					elif v is Dictionary or v is Array:
						continue
					elif v == null:
						continue
					else:
						def[k] = v
		def["name"] = String(def.get("name", ""))
		def["cost"] = int(def.get("cost", 0))
		def["prereq"] = def.get("prereq", [])
		def["desc"] = String(def.get("desc", ""))
		out.append(def)
	return out

func _load_config(raw: Dictionary) -> Dictionary:
	var cfg := {}
	for k in raw:
		var v = raw[k]
		match k:
			"hex_size": cfg[k] = float(v)
			"players":
				var players: Array = []
				for p in v as Array:
					if not (p is Dictionary):
						continue
					var col = p.get("color", [0.5, 0.5, 0.5])
					if not (col is Array) or col.size() < 3:
						col = [0.5, 0.5, 0.5]
					players.append({
						"name": String(p.get("name", "")),
						"color": Color(float(col[0]), float(col[1]), float(col[2])),
						"is_human": bool(p.get("is_human", false)),
					})
				cfg["players"] = players
			"city_names":
				var names: Array = []
				for n in v as Array:
					if n != null:
						names.append(String(n))
				cfg[k] = names
			"generation":
				var gen := {}
				if v is Dictionary:
					for gk in v:
						var gv = v[gk]
						if gv is float:
							gen[gk] = gv
						elif gv is int:
							gen[gk] = gv
				cfg[k] = gen
			"ai":
				var ai := {}
				if v is Dictionary:
					for ak in v:
						var av = v[ak]
						if av is String:
							ai[ak] = av
						elif av is int:
							ai[ak] = av
						elif av is float:
							ai[ak] = int(av)
				cfg[k] = ai
			_:
				if k == "map_radius" or k == "city_vision_radius" or k == "unit_vision_radius" or k == "claim_radius" or k == "founding_cost" or k == "max_pop" or k == "max_cities":
					cfg[k] = int(v)
				elif v is float:
					cfg[k] = v
				elif v is int:
					cfg[k] = v
				elif v is String:
					cfg[k] = String(v)
	return cfg

# ---------------------------------------------------------------
# Accessors
# ---------------------------------------------------------------
func terrain(id: int) -> Dictionary:
	if id < 0 or id >= terrains_by_id.size():
		return {}
	return terrains_by_id[id]

func terrain_id(key: String) -> int:
	var t = terrains_by_name.get(key, null)
	if t == null:
		return -1
	return int(t.id)

func terrain_name(id: int) -> String:
	var t := terrain(id)
	return String(t.get("name", ""))

func unit(unit_type: String) -> Dictionary:
	return units.get(unit_type, {})

func tech(tech_name: String) -> Dictionary:
	return techs_by_name.get(tech_name, {})

func is_water(terrain_id_value: int) -> bool:
	var t := terrain(terrain_id_value)
	return String(t.get("key", "")) == "water"
