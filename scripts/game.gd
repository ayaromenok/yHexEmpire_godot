extends Node
## Core game state for Hex Empire (Civ-like 4X turn-based strategy).
## Autoload singleton named "Game".
##
## All static game data (terrains, unit types, technology tree, game config)
## lives in YAML files under res://data/ and is exposed through the "Data"
## autoload singleton. This file contains only game logic: no game data.

const HexUtil = preload("res://scripts/hex.gd")
const NoiseUtil = preload("res://scripts/noise.gd")
const YamlUtil = preload("res://scripts/yaml.gd")

signal state_changed()
signal log_message(text: String)

# ---------- static data (YAML-backed, via the "Data" autoload) ----------
func terrain_def(id: int) -> Dictionary:
	return Data.terrain(id)

func terrain_id(key: String) -> int:
	return Data.terrain_id(key)

func unit_def(unit_type: String) -> Dictionary:
	return Data.unit(unit_type)

func tech_list() -> Array:
	return Data.techs

func city_names() -> Array:
	return Data.config.get("city_names", [])

func founding_cost() -> int:
	return int(Data.config.get("founding_cost", 30))

func max_pop() -> int:
	return int(Data.config.get("max_pop", 15))

func max_cities() -> int:
	return int(Data.config.get("max_cities", 9))

func claim_radius() -> int:
	return int(Data.config.get("claim_radius", 2))

func vision_radius() -> int:
	return int(Data.config.get("city_vision_radius", 4))

func unit_vision_radius() -> int:
	return int(Data.config.get("unit_vision_radius", 3))

# ---------- state ----------
var tiles: Dictionary = {}          # Vector2i -> {q,r,terrain,owner,explored,visible,seed}
var players: Array = []
var current_index := 0
var turn_number := 1
var game_over := false
var winner_id := -1
var log_messages: Array[String] = []
var founding_mode := false
var selection: Dictionary = {}      # {kind, id?, q, r}
var ui_locked := false
var seed := 0
var unit_counter := 1
var city_counter := 1

# =====================================================================
# Init
# =====================================================================
func init_game(new_seed := -1) -> void:
	if new_seed < 0:
		new_seed = randi() % 1000000000
	seed = new_seed
	NoiseUtil.init(seed)
	turn_number = 1
	current_index = 0
	game_over = false
	winner_id = -1
	founding_mode = false
	selection = {}
	ui_locked = false
	log_messages.clear()
	unit_counter = 1
	city_counter = 1

	# --- generate map (tuning from data/config.yaml) ---
	var map_radius: int = Data.config.get("map_radius", 13)
	var gen: Dictionary = Data.config.get("generation", {})
	var water_id: int = terrain_id("water")
	var grass_id: int = terrain_id("grass")
	var forest_id: int = terrain_id("forest")
	var hills_id: int = terrain_id("hills")
	var mountain_id: int = terrain_id("mountain")
	var desert_id: int = terrain_id("desert")
	var elev_scale: float = float(gen.get("elev_scale", 0.20))
	var elev_offset: float = float(gen.get("elev_offset", 100.0))
	var moist_scale: float = float(gen.get("moist_scale", 0.24))
	var moist_offset: float = float(gen.get("moist_offset", 500.0))
	var elev_octaves: int = int(gen.get("elev_octaves", 4))
	var moist_octaves: int = int(gen.get("moist_octaves", 3))
	var seed_scale: float = float(gen.get("seed_scale", 3.7))
	var seed_offset: float = float(gen.get("seed_offset", 700.0))
	tiles.clear()
	for q in range(-map_radius, map_radius + 1):
		var r_min: int = max(-map_radius, -q - map_radius)
		var r_max: int = min(map_radius, -q + map_radius)
		for r in range(r_min, r_max + 1):
			var dq: int = q
			var dr: int = r
			var dist: int = (abs(dq) + abs(dr) + abs(dq + dr)) / 2
			if dist > map_radius:
				continue
			var elev: float = NoiseUtil.fbm(q * elev_scale + elev_offset, r * elev_scale + elev_offset, elev_octaves)
			var moist: float = NoiseUtil.fbm(q * moist_scale + moist_offset, r * moist_scale + moist_offset, moist_octaves)
			var terrain: int
			if elev < float(gen.get("elev_water_max", 0.33)):
				terrain = water_id
			elif elev > float(gen.get("elev_mountain_min", 0.70)):
				terrain = mountain_id
			elif elev > float(gen.get("elev_hills_min", 0.56)):
				terrain = hills_id
			elif moist > float(gen.get("moist_desert_min", 0.62)):
				terrain = desert_id
			elif moist > float(gen.get("moist_forest_min", 0.40)):
				terrain = forest_id
			else:
				terrain = grass_id
			tiles[Vector2i(q, r)] = {
				"q": q, "r": r, "terrain": terrain, "owner": -1,
				"explored": false, "visible": false,
				"seed": NoiseUtil.value_noise(q * seed_scale + seed_offset, r * seed_scale + seed_offset),
			}

	# --- spawn positions: well-separated playable tiles ---
	var roster: Array = Data.config.get("players", [])
	var playable: Array = []
	for key in tiles:
		var t = tiles[key]
		if t.terrain == water_id or t.terrain == mountain_id:
			continue
		playable.append(key)
	# Safety net: if the seed produced (nearly) nothing playable, carve a
	# grassland hub at the center so spawn selection can never crash.
	if playable.size() < roster.size():
		for key in tiles:
			var t = tiles[key]
			if HexUtil.distance(Vector2i(0, 0), key) <= 6:
				t.terrain = grass_id
		playable.clear()
		for key in tiles:
			var t2 = tiles[key]
			if t2.terrain != water_id and t2.terrain != mountain_id:
				playable.append(key)
	var chosen: Array[Vector2i] = []
	var min_spawn_distance: float = float(gen.get("min_spawn_distance", 5.0))
	while chosen.size() < roster.size():
		var best: Vector2i = Vector2i(0, 0)
		var best_score := -1.0
		for trial in range(40):
			var cand: Vector2i = playable.pick_random()
			var score := 999.0
			for c in chosen:
				var d_: int = HexUtil.distance(cand, c)
				score = min(score, float(d_))
			if score > best_score:
				best_score = score
				best = cand
		if best_score < min_spawn_distance and chosen.size() > 0:
			# fallback: deterministic octants
			var octants: Array[Vector2i] = [Vector2i(-8, -8), Vector2i(8, -8), Vector2i(-8, 8), Vector2i(8, 8)]
			best = octants[chosen.size() % octants.size()]
			if not tiles.has(best) or tiles[best].terrain == water_id or tiles[best].terrain == mountain_id:
				best = playable.pick_random()
		chosen.append(best)

	# carve spawn areas into grassland
	var spawn_carve_radius: int = int(gen.get("spawn_carve_radius", 2))
	for st in chosen:
		for n in HexUtil.around(st, spawn_carve_radius):
			var t = tiles.get(n)
			if t == null:
				continue
			var d := HexUtil.distance(st, n)
			if t.terrain == water_id or t.terrain == mountain_id or d == 0:
				t.terrain = grass_id
			elif d <= spawn_carve_radius and randi() % 3 == 0:
				t.terrain = grass_id

	# --- players (roster from data/config.yaml) ---
	players.clear()
	for i in range(roster.size()):
		var st: Vector2i = chosen[i]
		var roster_entry: Dictionary = roster[i]
		var p = {
			"id": i,
			"name": String(roster_entry.get("name", "")),
			"color": roster_entry.get("color", Color(0.5, 0.5, 0.5)),
			"is_human": bool(roster_entry.get("is_human", i == 0)),
			"alive": true,
			"cities": [],
			"units": [],
			"techs": [],
			"science_stored": 0,
			"current_tech": "",
			"prod_bank": 10,
			"culture": 0,
		}
		players.append(p)
		_create_city(p, st)
		var founder := _add_founder_unit(p, st)
		for t in HexUtil.around(st, claim_radius()):
			var tile = tiles.get(t)
			if tile == null:
				continue
			if tile.terrain != water_id and tile.terrain != mountain_id:
				tile.owner = p.id

	_claim_territories()
	update_fog()
	_ensure_current_tech(players[0])
	_log("World generated. Turn 1 — %s awaken." % players[0].name, false)
	state_changed.emit()

func _create_city(player: Dictionary, at: Vector2i) -> Dictionary:
	var c = {
		"id": city_counter,
		"player": player.id,
		"q": at.x,
		"r": at.y,
		"name": city_names()[(city_counter * 3) % city_names().size()],
		"pop": 1,
		"food_stored": 0,
		"hp": 10,
	}
	city_counter += 1
	player.cities.append(c)
	return c

func _add_founder_unit(player: Dictionary, at: Vector2i) -> Dictionary:
	# found on an adjacent passable tile if possible; else on the city tile
	var spawn: Vector2i = at
	for n in HexUtil.neighbors(at):
		var t = tiles.get(n)
		if t == null:
			continue
		if t.terrain == Data.terrain_id("water") or t.terrain == Data.terrain_id("mountain"):
			continue
		if unit_at(n.x, n.y) != null:
			continue
		spawn = n
		break
	var u = _add_unit_at(player, "warrior", spawn)
	return u

func _add_unit_at(player: Dictionary, type: String, at: Vector2i) -> Dictionary:
	var def = unit_def(type)
	var u = {
		"id": unit_counter,
		"player": player.id,
		"q": at.x,
		"r": at.y,
		"type": type,
		"hp": def.hp,
		"max_hp": def.hp,
		"moves_left": def.move,
		"attacked": false,
	}
	unit_counter += 1
	player.units.append(u)
	return u

# =====================================================================
# Helpers
# =====================================================================
func current_player() -> Dictionary:
	return players[current_index]

func toggle_founding_mode() -> void:
	if game_over or ui_locked:
		return
	founding_mode = not founding_mode
	selection = {}
	state_changed.emit()

func alive_players() -> Array:
	var out := []
	for p in players:
		if p.alive:
			out.append(p)
	return out

func city_at(q: int, r: int):
	for p in players:
		for c in p.cities:
			if c.q == q and c.r == r:
				return c
	return null

func unit_at(q: int, r: int):
	for p in players:
		for u in p.units:
			if u.q == q and u.r == r:
				return u
	return null

func unit_by_id(id: int):
	for p in players:
		for u in p.units:
			if u.id == id:
				return u
	return null

func city_by_id(id: int):
	for p in players:
		for c in p.cities:
			if c.id == id:
				return c
	return null

func tile_at(coords: Vector2i):
	return tiles.get(coords)

func player_has_tech(player: Dictionary, name: String) -> bool:
	return player.techs.has(name)

func tech_bonus(player: Dictionary, key: String) -> int:
	var total := 0
	for tech in tech_list():
		if player.techs.has(tech.name):
			var v = tech.get(key)
			if v is int:
				total += v
			elif v is float:
				total += int(v)
	return total

func current_tech_dict(player: Dictionary) -> Dictionary:
	for tech in tech_list():
		if tech.name == player.current_tech:
			return tech
	return {}

func available_techs(player: Dictionary) -> Array:
	var out := []
	for tech in tech_list():
		if player.techs.has(tech.name):
			continue
		var ok := true
		for prereq in tech.prereq:
			if not player.techs.has(prereq):
				ok = false
				break
		if ok:
			out.append(tech)
	return out

func _ensure_current_tech(player: Dictionary) -> void:
	var avail := available_techs(player)
	if avail.is_empty():
		player.current_tech = ""
		return
	var current: Dictionary = current_tech_dict(player)
	var ok := false
	for t in avail:
		if t.name == player.current_tech:
			ok = true
			break
	if not ok:
		player.current_tech = avail[0].name

func unit_power(player: Dictionary, unit_type: String) -> int:
	return unit_def(unit_type).power + tech_bonus(player, "unit_power")

func city_yields(player: Dictionary, city: Dictionary) -> Dictionary:
	var t = tiles.get(Vector2i(city.q, city.r))
	var terrain: int = t.terrain if t != null else Data.terrain_id("grass")
	var pop: int = city.pop
	var food: int = Data.terrain(terrain).base_food + tech_bonus(player, "food") + floori(float(pop) / 3.0)
	var prod: int = Data.terrain(terrain).base_prod + tech_bonus(player, "prod") + floori(float(pop) / 3.0)
	var culture: int = Data.terrain(terrain).base_culture + tech_bonus(player, "culture") + 1 + floori(float(pop) / 2.0)
	var science: int = tech_bonus(player, "science") + 1 + floori(float(pop) / 2.0)
	return {"food": food, "prod": prod, "culture": culture, "science": science}

func science_per_turn(player: Dictionary) -> int:
	var total := 0
	for c in player.cities:
		total += city_yields(player, c).science
	return total

func city_food_need(city: Dictionary) -> int:
	return 8 + 6 * city.pop

func unit_moves_left_value(unit: Dictionary) -> int:
	return unit.moves_left

func unit_alive(unit: Dictionary) -> bool:
	if unit == null:
		return false
	var owner = players[unit.player]
	return owner != null and owner.units.has(unit)

## Does this unit have any legal action available in the current turn?
## (move, attack; extended to other action types as they are added)
func unit_can_act(unit: Dictionary) -> bool:
	if not unit_alive(unit):
		return false
	if unit.attacked:
		return false
	if unit.moves_left > 0:
		var reach := reachable_tiles(unit)
		if not reach.is_empty():
			return true
	if not attackable_targets(unit).is_empty():
		return true
	return false

func _hex_str(coords: Vector2i) -> String:
	return "(%d,%d)" % [coords.x, coords.y]

# =====================================================================
# Fog & claims
# =====================================================================
func _claim_territories() -> void:
	for p in players:
		if not p.alive:
			continue
		for c in p.cities:
			var cc := Vector2i(c.q, c.r)
			for n in HexUtil.around(cc, claim_radius()):
				var tile = tiles.get(n)
				if tile == null:
					continue
				if tile.terrain == Data.terrain_id("water") or tile.terrain == Data.terrain_id("mountain"):
					continue
				if tile.owner == -1 or tile.owner == p.id:
					tile.owner = p.id

func update_fog() -> void:
	for key in tiles:
		tiles[key].visible = false
	for p in players:
		if not p.alive:
			continue
		for c in p.cities:
			var cc := Vector2i(c.q, c.r)
			for n in HexUtil.around(cc, vision_radius()):
				var t = tiles.get(n)
				if t != null:
					t.visible = true
		for u in p.units:
			var uu := Vector2i(u.q, u.r)
			for n in HexUtil.around(uu, unit_vision_radius()):
				var t = tiles.get(n)
				if t != null:
					t.visible = true
	for key in tiles:
		var t = tiles[key]
		if t.visible:
			t.explored = true

# =====================================================================
# Reachable tiles & attacks
# =====================================================================
func reachable_tiles(unit: Dictionary) -> Dictionary:
	var budget: int = unit.moves_left
	if budget <= 0:
		return {}
	var start := Vector2i(unit.q, unit.r)
	var cost := {start: 0}
	var queue: Array[Vector2i] = [start]
	var head := 0
	while head < queue.size():
		var cur: Vector2i = queue[head]
		head += 1
		var cur_cost: int = cost[cur]
		for nb in HexUtil.neighbors(cur):
			var t = tiles.get(nb)
			if t == null or t.terrain == Data.terrain_id("water") or t.terrain == Data.terrain_id("mountain"):
				continue
			var occ: Variant = unit_at(nb.x, nb.y)
			var is_enemy_occupied: bool = occ != null and occ.player != unit.player
			if is_enemy_occupied:
				continue
			var new_cost: int = cur_cost + Data.terrain(t.terrain).move_cost
			if new_cost > budget:
				continue
			if cost.has(nb) and cost[nb] <= new_cost:
				continue
			cost[nb] = new_cost
			queue.append(nb)
	var out := {}
	for key in cost:
		if key == start:
			continue
		if unit_at(key.x, key.y) != null:
			continue
		out[key] = cost[key]
	return out

func attackable_targets(unit: Dictionary) -> Array:
	var def = unit_def(unit.type)
	var range: int = def.range
	var me := Vector2i(unit.q, unit.r)
	var out: Array = []
	for t in tiles.values():
		var t_coords := Vector2i(t.q, t.r)
		var d := HexUtil.distance(me, t_coords)
		if d < 1 or d > range:
			continue
		var u = unit_at(t.q, t.r)
		if u != null and u.player != unit.player:
			out.append({"kind": "unit", "target": u})
			continue
		var c = city_at(t.q, t.r)
		if c != null and c.player != unit.player:
			out.append({"kind": "city", "target": c})
	return out

func can_attack(unit: Dictionary, kind: String, target: Dictionary) -> bool:
	if unit.attacked:
		return false
	var def = unit_def(unit.type)
	var range: int = def.range
	var me := Vector2i(unit.q, unit.r)
	var t_coords := Vector2i(target.q, target.r)
	var d := HexUtil.distance(me, t_coords)
	if kind == "unit":
		return d >= 1 and d <= range
	if kind == "city":
		return d >= 1 and d <= range
	return false

# =====================================================================
# Human / AI actions
# =====================================================================
func move_unit(unit: Dictionary, dest: Vector2i) -> bool:
	if unit.moves_left <= 0 or unit.attacked:
		return false
	var reach := reachable_tiles(unit)
	if not reach.has(dest):
		return false
	var cost = reach[dest]
	unit.q = dest.x
	unit.r = dest.y
	unit.moves_left -= cost
	update_fog()
	state_changed.emit()
	return true

# =====================================================================
# Multi-turn move plans
# =====================================================================
func _unit_move_path(unit: Dictionary, target: Vector2i) -> Array:
	var start := Vector2i(unit.q, unit.r)
	if start == target or not tiles.has(target):
		return []
	var dist := {start: 0}
	var parent := {}
	var queue: Array[Vector2i] = [start]
	var head := 0
	while head < queue.size():
		var cur: Vector2i = queue[head]
		head += 1
		var cur_dist: int = dist[cur]
		for nb in HexUtil.neighbors(cur):
			var t = tiles.get(nb)
			if t == null or t.terrain == Data.terrain_id("water") or t.terrain == Data.terrain_id("mountain"):
				continue
			if unit_at(nb.x, nb.y) != null:
				continue
			var new_dist: int = cur_dist + Data.terrain(t.terrain).move_cost
			if dist.has(nb) and dist[nb] <= new_dist:
				continue
			dist[nb] = new_dist
			parent[nb] = cur
			queue.append(nb)
	if not dist.has(target):
		return []
	var path := []
	var cur2: Vector2i = target
	while cur2 != start:
		path.append(cur2)
		if not parent.has(cur2):
			return []
		cur2 = parent[cur2]
	path.reverse()
	return path

## How many turns until the unit reaches the target tile (via multi-turn move plans).
## Returns 0 if already there, -1 if there is no path to the target.
func turns_to_target(unit: Dictionary, target: Vector2i) -> int:
	if unit == null or target == null or not tiles.has(target):
		return -1
	var start := Vector2i(unit.q, unit.r)
	if start == target:
		return 0
	var path := _unit_move_path(unit, target)
	if path.is_empty():
		return -1
	var head := 0
	var budget: int = unit.moves_left
	var move_per_turn: int = unit_def(unit.type).move
	var turns := 0
	while head < path.size():
		if budget <= 0:
			turns += 1
			budget = move_per_turn
		var step: Vector2i = path[head]
		var t = tiles.get(step)
		if t == null:
			return -1
		var cost: int = Data.terrain(t.terrain).move_cost
		if cost > budget:
			# this step can't be reached this turn; start a new one with full budget
			budget = 0
			continue
		head += 1
		budget -= cost
	return turns

func set_move_target(unit: Dictionary, target: Vector2i) -> void:
	if unit == null or not tiles.has(target):
		return
	unit.move_target = target

func clear_move_target(unit: Dictionary) -> void:
	if unit == null:
		return
	unit.move_target = null

func walk_unit_toward_target(unit: Dictionary) -> bool:
	var target = unit.get("move_target", null)
	if target == null:
		return false
	if not tiles.has(target):
		unit.move_target = null
		return false
	var start := Vector2i(unit.q, unit.r)
	if start == target:
		unit.move_target = null
		return false
	var path := _unit_move_path(unit, target)
	if path.is_empty():
		return false
	var moved := false
	for step in path:
		if Vector2i(unit.q, unit.r) == target:
			break
		var t = tiles.get(step)
		var cost: int = Data.terrain(t.terrain).move_cost
		if cost > unit.moves_left:
			break
		unit.q = step.x
		unit.r = step.y
		unit.moves_left -= cost
		moved = true
	if Vector2i(unit.q, unit.r) == target:
		unit.move_target = null
	if moved:
		update_fog()
	return moved

func execute_move_plans(player: Dictionary) -> void:
	var changed := false
	for u in player.units:
		if u.get("move_target", null) == null:
			continue
		if walk_unit_toward_target(u):
			changed = true
	if changed:
		state_changed.emit()

func attack_unit(attacker: Dictionary, target: Dictionary) -> bool:
	if not can_attack(attacker, "unit", target):
		return false
	return _resolve_attack(attacker, "unit", target)

func attack_city(attacker: Dictionary, city: Dictionary) -> bool:
	if not can_attack(attacker, "city", city):
		return false
	return _resolve_attack(attacker, "city", city)

func _resolve_attack(attacker: Dictionary, kind: String, target: Dictionary) -> bool:
	var atp = players[attacker.player]
	var pwr := unit_power(atp, attacker.type)
	var me := Vector2i(attacker.q, attacker.r)
	var t_coords := Vector2i(target.q, target.r)
	var dist := HexUtil.distance(me, t_coords)
	if kind == "unit":
		var def_bonus: int = Data.terrain(int(tiles[t_coords].terrain)).defense
		var dmg: int = max(1, pwr - def_bonus)
		target.hp -= dmg
		_log("%s strikes %s (-%d hp)" % [atp.name, unit_def(target.type).name, dmg])
		if target.hp <= 0:
			_remove_unit(target)
			_log("%s eliminates %s" % [atp.name, unit_def(target.type).name])
		elif dist == 1 and target.hp > 0:
			var tp = players[target.player]
			var tpwr := unit_power(tp, target.type)
			var retal: int = max(0, tpwr - 2)
			if retal > 0:
				attacker.hp -= retal
				_log("%s retaliates for -%d hp" % [unit_def(target.type).name, retal])
				if attacker.hp <= 0:
					_remove_unit(attacker)
					_log("%s is destroyed" % unit_def(attacker.type).name)
	elif kind == "city":
		target.hp -= pwr
		_log("%s shells %s (-%d hp)" % [atp.name, target.name, pwr])
		if target.hp <= 0:
			_destroy_city(target, attacker.player)
			_log("%s captures %s!" % [atp.name, target.name])
	attacker.attacked = true
	attacker.moves_left = 0
	_claim_territories()
	update_fog()
	check_eliminations()
	state_changed.emit()
	return true

func _remove_unit(unit: Dictionary) -> void:
	var p = players[unit.player]
	if p.units.has(unit):
		p.units.erase(unit)
	# selection safety for human UI
	if selection.get("id") == unit.id:
		selection = {}

func _destroy_city(city: Dictionary, destroyer_id: int) -> void:
	var p = players[city.player]
	p.cities.erase(city)
	var center := Vector2i(city.q, city.r)
	for n in HexUtil.around(center, claim_radius()):
		var tile = tiles.get(n)
		if tile == null:
			continue
		if tile.terrain == Data.terrain_id("water") or tile.terrain == Data.terrain_id("mountain"):
			continue
		tile.owner = destroyer_id
	if selection.get("id") == city.id:
		selection = {}

func check_eliminations() -> void:
	for p in players:
		if p.alive and p.cities.size() == 0 and p.units.size() == 0:
			p.alive = false
			_log("%s has been eliminated!" % p.name)
			# clear their territory
			for tile in tiles.values():
				if tile.owner == p.id:
					tile.owner = -1
	var alive = alive_players()
	if alive.size() <= 1 and not game_over:
		game_over = true
		winner_id = alive[0].id if alive.size() == 1 else -1
		if winner_id >= 0:
			_log("Game over — %s wins!" % players[winner_id].name)
		else:
			_log("Game over — it is a draw!")
		state_changed.emit()

# =====================================================================
# Economy
# =====================================================================
func process_economy(player: Dictionary) -> void:
	var total_prod := 0
	var total_culture := 0
	var total_science := 0
	for c in player.cities:
		var yields = city_yields(player, c)
		c.food_stored += yields.food
		total_culture += yields.culture
		total_science += yields.science
		var need := city_food_need(c)
		while c.food_stored >= need and c.pop < max_pop():
			c.food_stored -= need
			c.pop += 1
			need = city_food_need(c)
			_log("%s grows to pop %d!" % [c.name, c.pop])
		total_prod += yields.prod
	player.prod_bank += total_prod
	player.culture += total_culture
	player.science_stored += total_science
	# research
	var tech_dict: Dictionary = current_tech_dict(player)
	if not tech_dict.is_empty():
		var ok := true
		for prereq in tech_dict.prereq:
			if not player.techs.has(prereq):
				ok = false
				break
		if ok and player.science_stored >= tech_dict.cost:
			player.science_stored -= tech_dict.cost
			player.techs.append(tech_dict.name)
			_log("%s learns %s!" % [player.name, tech_dict.name])
	_ensure_current_tech(player)
	# science victory
	if player.techs.size() >= tech_list().size() and not game_over:
		game_over = true
		winner_id = player.id
		_log("%s completes all technology and wins!" % player.name)
	state_changed.emit()

func train_unit(city: Dictionary, unit_type: String) -> bool:
	var player = players[city.player]
	var def = unit_def(unit_type)
	if not def is Dictionary:
		return false
	if player.prod_bank < def.cost:
		_log("Not enough production bank (%d / %d)" % [player.prod_bank, def.cost])
		return false
	if def.req != "" and not player.techs.has(def.req):
		_log("%s requires %s" % [def.name, def.req])
		return false
	# find spawn tile
	var spawn: Vector2i
	var found := false
	for n in HexUtil.neighbors(Vector2i(city.q, city.r)):
		var t = tiles.get(n)
		if t == null:
			continue
		if t.terrain == Data.terrain_id("water") or t.terrain == Data.terrain_id("mountain"):
			continue
		if unit_at(n.x, n.y) != null:
			continue
		spawn = n
		found = true
		break
	if not found:
		var city_unit = unit_at(city.q, city.r)
		if city_unit == null:
			spawn = Vector2i(city.q, city.r)
			found = true
		else:
			_log("No room to train a unit!")
			return false
	player.prod_bank -= def.cost
	var u = _add_unit_at(player, unit_type, spawn)
	u.moves_left = 0
	_log("%s trains a %s @ %s" % [player.name, def.name, city.name])
	update_fog()
	state_changed.emit()
	return true

func founding_reason(player: Dictionary, tile_coords: Vector2i) -> String:
	var tile = tiles.get(tile_coords)
	if tile == null:
		return "Invalid tile"
	if tile.terrain == Data.terrain_id("water"):
		return "Cannot found a city on water"
	if tile.terrain == Data.terrain_id("mountain"):
		return "Cannot found a city on mountains"
	if city_at(tile_coords.x, tile_coords.y) != null:
		return "A city is already here"
	if unit_at(tile_coords.x, tile_coords.y) != null:
		return "Tile is occupied"
	if player.prod_bank < founding_cost():
		return "Need %d production bank (have %d)" % [founding_cost(), player.prod_bank]
	if player.cities.size() >= max_cities():
		return "City limit reached"
	for p in players:
		if not p.alive:
			continue
		for c in p.cities:
			if HexUtil.distance(tile_coords, Vector2i(c.q, c.r)) <= 2:
				if p.id == player.id:
					return "Too close to your other city"
				else:
					return "Too close to an enemy city"
	return ""

func found_city(player: Dictionary, tile_coords: Vector2i) -> bool:
	var reason = founding_reason(player, tile_coords)
	if reason != "":
		_log(reason)
		return false
	player.prod_bank -= founding_cost()
	var city = _create_city(player, tile_coords)
	# claim area immediately
	for n in HexUtil.around(tile_coords, claim_radius()):
		var t = tiles.get(n)
		if t == null:
			continue
		if t.terrain == Data.terrain_id("water") or t.terrain == Data.terrain_id("mountain"):
			continue
		t.owner = player.id
	var u = _add_unit_at(player, "warrior", tile_coords)
	u.moves_left = 0
	_log("%s founds %s!" % [player.name, city.name])
	update_fog()
	state_changed.emit()
	return true

# =====================================================================
# Turn flow
# =====================================================================
func human_end_turn() -> void:
	if game_over or ui_locked:
		return
	ui_locked = true
	founding_mode = false
	var player := current_player()
	selection = {}
	process_economy(player)
	if not game_over:
		await _advance_turn()
	ui_locked = false
	state_changed.emit()

func _advance_turn() -> void:
	var start_idx := current_index
	var idx := current_index
	var found := false
	for _i in range(players.size()):
		idx = (idx + 1) % players.size()
		if players[idx].alive:
			found = true
			break
	if not found:
		state_changed.emit()
		return
	current_index = idx
	if current_index == 0:
		turn_number += 1
	_claim_territories()
	update_fog()
	var player: Dictionary = players[current_index]
	for u in player.units:
		u.moves_left = unit_def(u.type).move
		u.attacked = false
	_ensure_current_tech(player)
	_log("— Turn %d: %s —" % [turn_number, player.name])
	if player.is_human:
		execute_move_plans(player)
		state_changed.emit()
		return
	await _run_ai(player)
	state_changed.emit()

func _run_ai(player: Dictionary) -> void:
	await get_tree().create_timer(0.55).timeout
	while not game_over:
		var action_taken := false
		for unit in player.units.duplicate():
			if not _unit_alive(unit):
				continue
			if unit.moves_left <= 0 and unit.attacked:
				continue
			var act = ai_act_unit(unit)
			if act != null:
				action_taken = true
				state_changed.emit()
				await get_tree().create_timer(0.16).timeout
		if not action_taken:
			break
	if game_over:
		return
	_ai_found_city(player)
	_ai_build(player)
	await get_tree().create_timer(0.25).timeout
	process_economy(player)
	if game_over:
		return
	await _advance_turn()

func _unit_alive(unit: Dictionary) -> bool:
	var owner_players = players[unit.player]
	return owner_players.units.has(unit)

func _ai_found_city(player: Dictionary) -> void:
	if player.prod_bank < founding_cost():
		return
	if player.cities.size() >= max_cities():
		return
	var candidates: Array[Vector2i] = []
	var own_cities = player.cities
	for tile in tiles.values():
		if tile.terrain == Data.terrain_id("water") or tile.terrain == Data.terrain_id("mountain"):
			continue
		var coords := Vector2i(tile.q, tile.r)
		if city_at(coords.x, coords.y) != null:
			continue
		if unit_at(coords.x, coords.y) != null:
			continue
		var reason := founding_reason(player, coords)
		if reason != "":
			continue
		var min_dist := 999
		for c in own_cities:
			min_dist = min(min_dist, HexUtil.distance(coords, Vector2i(c.q, c.r)))
		if min_dist < 3:
			continue
		candidates.append(coords)
	if candidates.is_empty():
		return
	var best_tile: Vector2i = candidates[0]
	var best_score := -999.0
	for cand in candidates:
		var score := 0.0
		for n in HexUtil.around(cand, 1):
			var t = tiles.get(n)
			if t != null and t.owner == player.id:
				score += 1.0
		score += 2.0 - float(HexUtil.distance(cand, Vector2i(player.cities[0].q, player.cities[0].r))) * 0.4
		if score > best_score:
			best_score = score
			best_tile = cand
	found_city(player, best_tile)

func _ai_build(player: Dictionary) -> void:
	if player.cities.is_empty():
		return
	var best_city: Dictionary = player.cities[0]
	for c in player.cities:
		if c.pop > best_city.pop:
			best_city = c
	# choose unit type (tuning from data/config.yaml)
	var ai: Dictionary = Data.config.get("ai", {})
	var type: String = String(ai.get("start_unit_type", "warrior"))
	var heavy_unit: String = String(ai.get("heavy_unit", "knight"))
	var heavy_req: String = String(ai.get("heavy_unit_req", ""))
	if player.prod_bank >= int(ai.get("heavy_min_bank", 45)) and (heavy_req == "" or player.techs.has(heavy_req)):
		type = heavy_unit
	elif player.prod_bank >= int(ai.get("ranged_min_bank", 25)) and turn_number >= int(ai.get("ranged_min_turn", 4)):
		type = String(ai.get("ranged_unit", "archer"))
	if train_unit(best_city, type):
		pass

func ai_act_unit(unit: Dictionary):
	# 1) attack first
	var targets = attackable_targets(unit)
	if not targets.is_empty():
		var best_target = null
		for entry in targets:
			if entry["kind"] == "unit":
				best_target = entry
				break
		if best_target == null:
			best_target = targets[0]
		if best_target["kind"] == "unit":
			attack_unit(unit, best_target["target"])
		elif best_target["kind"] == "city":
			attack_city(unit, best_target["target"])
		return "attack"
	# 2) move toward nearest enemy city or unit
	var target_tile: Vector2i = Vector2i(0, 0)
	var target_dist := -1
	for p in players:
		if not p.alive or p.id == unit.player:
			continue
		for c in p.cities:
			var d := HexUtil.distance(Vector2i(unit.q, unit.r), Vector2i(c.q, c.r))
			if target_dist == -1 or d < target_dist:
				target_dist = d
				target_tile = Vector2i(c.q, c.r)
		for u in p.units:
			var d2 := HexUtil.distance(Vector2i(unit.q, unit.r), Vector2i(u.q, u.r))
			if target_dist == -1 or d2 < target_dist:
				target_dist = d2
				target_tile = Vector2i(u.q, u.r)
	if target_dist == -1:
		# no enemy found — wander to a random reachable tile
		var reach = reachable_tiles(unit)
		if reach.is_empty():
			return null
		var options := reach.keys()
		return_act_move(unit, options[randi() % options.size()])
		return "move"
	var reach = reachable_tiles(unit)
	if reach.is_empty():
		return null
	var best_tile: Vector2i = Vector2i(unit.q, unit.r)
	var best_score := target_dist
	for key in reach:
		var d := HexUtil.distance(key, target_tile)
		if d < best_score:
			best_score = d
			best_tile = key
	if best_tile != Vector2i(unit.q, unit.r):
		move_unit(unit, best_tile)
		# after moving, attack again if possible
		var new_targets = attackable_targets(unit)
		if not new_targets.is_empty() and not unit.attacked:
			var t = new_targets[0]
			if t["kind"] == "unit":
				attack_unit(unit, t["target"])
			elif t["kind"] == "city":
				attack_city(unit, t["target"])
			return "attack"
		return "move"
	return null

func return_act_move(unit: Dictionary, tile: Vector2i) -> void:
	move_unit(unit, tile)

# =====================================================================
# Log
# =====================================================================
func _log(text: String, flush := true) -> void:
	log_messages.insert(0, text)
	if log_messages.size() > 20:
		log_messages.resize(20)
	log_message.emit(text)
	if flush:
		state_changed.emit()

# =====================================================================
# Save / Load (.heb binary + .hea YAML formats)
# =====================================================================
const HEB_MAGIC := "HEB1"
const HEB_VERSION := 1

func _tile_dict(t: Dictionary) -> Dictionary:
	return {
		"q": t.q, "r": t.r, "terrain": t.terrain, "owner": t.owner,
		"explored": t.explored, "visible": t.visible, "seed": t.seed,
	}

func _player_dict(p: Dictionary) -> Dictionary:
	var cities := []
	for c in p.cities:
		cities.append({
			"id": c.id, "player": c.player, "q": c.q, "r": c.r,
			"name": c.name, "pop": c.pop, "food_stored": c.food_stored, "hp": c.hp,
		})
	var units := []
	for u in p.units:
		var mt = u.get("move_target", null)
		var mt_arr = null
		if mt != null:
			mt_arr = [mt.x, mt.y]
		units.append({
			"id": u.id, "player": u.player, "q": u.q, "r": u.r,
			"type": u.type, "hp": u.hp, "max_hp": u.max_hp,
			"moves_left": u.moves_left, "attacked": u.attacked,
			"move_target": mt_arr,
		})
	return {
		"id": p.id, "name": p.name,
		"color": [p.color.r, p.color.g, p.color.b, p.color.a],
		"is_human": p.is_human, "alive": p.alive,
		"cities": cities, "units": units,
		"techs": p.techs.duplicate(),
		"science_stored": p.science_stored,
		"current_tech": p.current_tech,
		"prod_bank": p.prod_bank,
		"culture": p.culture,
	}

func _build_payload() -> Dictionary:
	var tile_arr := []
	for key in tiles:
		tile_arr.append(_tile_dict(tiles[key]))
	var player_arr := []
	for p in players:
		player_arr.append(_player_dict(p))
	return {
		"version": HEB_VERSION,
		"seed": seed,
		"turn_number": turn_number,
		"current_index": current_index,
		"game_over": game_over,
		"winner_id": winner_id,
		"unit_counter": unit_counter,
		"city_counter": city_counter,
		"log_messages": log_messages.duplicate(),
		"tiles": tile_arr,
		"players": player_arr,
	}

func save_to_file(path: String) -> bool:
	if path == "":
		return false
	var ext := path.get_extension().to_lower()
	if ext == "hea":
		return _save_yaml_to_file(path)
	if ext == "heb":
		return _save_binary_to_file(path)
	return false

func _save_binary_to_file(path: String) -> bool:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(HEB_MAGIC)
	f.store_var(_build_payload())
	f.close()
	_log("Game saved to %s" % path.get_file())
	return true

func _save_yaml_to_file(path: String) -> bool:
	var text := "# Hex Empire Ascii save (.hea) - format version %d\n" % HEB_VERSION
	text += YamlUtil.write(_build_payload())
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(text)
	f.close()
	_log("Game saved to %s" % path.get_file())
	return true

func load_from_file(path: String) -> bool:
	if path == "":
		return false
	var ext := path.get_extension().to_lower()
	if ext == "hea":
		return _load_yaml_from_file(path)
	if ext == "heb":
		return _load_binary_from_file(path)
	return false

func _load_binary_from_file(path: String) -> bool:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return false
	var magic := f.get_buffer(4).get_string_from_ascii()
	if magic != HEB_MAGIC:
		f.close()
		return false
	var payload = f.get_var()
	f.close()
	return _commit_payload(payload)

func _load_yaml_from_file(path: String) -> bool:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return false
	var text := f.get_as_text()
	f.close()
	var payload = YamlUtil.parse(text)
	if payload == null:
		return false
	return _commit_payload(payload)

func _commit_payload(payload) -> bool:
	if not (payload is Dictionary):
		return false
	if int(payload.get("version", -1)) != HEB_VERSION:
		return false
	var raw_tiles = payload.get("tiles", null)
	var raw_players = payload.get("players", null)
	if not (raw_tiles is Array) or not (raw_players is Array):
		return false
	var new_tiles := {}
	for t in raw_tiles:
		if not (t is Dictionary):
			return false
		var q := int(t.get("q", 0))
		var r := int(t.get("r", 0))
		new_tiles[Vector2i(q, r)] = {
			"q": q, "r": r,
			"terrain": int(t.get("terrain", 1)),
			"owner": int(t.get("owner", -1)),
			"explored": bool(t.get("explored", false)),
			"visible": bool(t.get("visible", false)),
			"seed": float(t.get("seed", 0.0)),
		}
	var new_players := []
	for p in raw_players:
		if not (p is Dictionary):
			return false
		var col = p.get("color", [0.5, 0.5, 0.5, 1.0])
		var cities := []
		for c in p.get("cities", []):
			if not (c is Dictionary):
				return false
			cities.append({
				"id": int(c.get("id", 0)), "player": int(c.get("player", 0)),
				"q": int(c.get("q", 0)), "r": int(c.get("r", 0)),
				"name": String(c.get("name", "")),
				"pop": int(c.get("pop", 1)),
				"food_stored": int(c.get("food_stored", 0)),
				"hp": int(c.get("hp", 10)),
			})
		var units := []
		for u in p.get("units", []):
			if not (u is Dictionary):
				return false
			var raw_mt = u.get("move_target", null)
			var move_target = null
			if raw_mt is Array and raw_mt.size() == 2:
				var cand := Vector2i(int(raw_mt[0]), int(raw_mt[1]))
				if new_tiles.has(cand):
					move_target = cand
			units.append({
				"id": int(u.get("id", 0)), "player": int(u.get("player", 0)),
				"q": int(u.get("q", 0)), "r": int(u.get("r", 0)),
				"type": String(u.get("type", "warrior")),
				"hp": int(u.get("hp", 1)),
				"max_hp": int(u.get("max_hp", 10)),
				"moves_left": int(u.get("moves_left", 0)),
				"attacked": bool(u.get("attacked", false)),
				"move_target": move_target,
			})
		var techs := []
		for tname in p.get("techs", []):
			techs.append(String(tname))
		new_players.append({
			"id": int(p.get("id", 0)),
			"name": String(p.get("name", "")),
			"color": Color(float(col[0]), float(col[1]), float(col[2]), float(col[3])),
			"is_human": bool(p.get("is_human", false)),
			"alive": bool(p.get("alive", true)),
			"cities": cities, "units": units,
			"techs": techs,
			"science_stored": int(p.get("science_stored", 0)),
			"current_tech": String(p.get("current_tech", "")),
			"prod_bank": int(p.get("prod_bank", 10)),
			"culture": int(p.get("culture", 0)),
		})
	if new_players.is_empty():
		return false
	# commit loaded state
	tiles = new_tiles
	players = new_players
	seed = int(payload.get("seed", 0))
	turn_number = int(payload.get("turn_number", 1))
	current_index = int(payload.get("current_index", 0))
	if current_index < 0 or current_index >= players.size():
		current_index = 0
	game_over = bool(payload.get("game_over", false))
	winner_id = int(payload.get("winner_id", -1))
	unit_counter = int(payload.get("unit_counter", 1))
	city_counter = int(payload.get("city_counter", 1))
	var raw_log = payload.get("log_messages", [])
	log_messages = []
	for m in raw_log:
		log_messages.append(String(m))
	NoiseUtil.init(seed)
	founding_mode = false
	selection = {}
	ui_locked = false
	update_fog()
	_log("Game loaded — Turn %d." % turn_number)
	return true
