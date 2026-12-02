## Technology tree drawn as connected nodes.
## Emits research_requested(tech_name) when an available node is clicked.
extends Control

signal research_requested(tech_name: String)

const NODE_W := 176.0
const NODE_H := 60.0
const COL_GAP := 30.0
const ROW_GAP := 14.0
const PAD := 18.0
const MIN_HEIGHT := 240.0

var _player_techs: Array = []
var _player: Dictionary = {}
var _techs: Array = []
var _nodes: Dictionary = {}        # name -> Button
var _rects: Dictionary = {}        # name -> Rect2

func _ready() -> void:
	resized.connect(_on_resized)

func _draw() -> void:
	for tech_name in _rects:
		var tech = Data.tech(tech_name)
		if tech.is_empty():
			continue
		var child_rect = _rects.get(tech.name, null)
		if child_rect == null:
			continue
		for prereq in tech.get("prereq", []):
			var parent_rect = _rects.get(prereq, null)
			if parent_rect == null:
				continue
			var start := Vector2(parent_rect.position.x + parent_rect.size.x, parent_rect.position.y + parent_rect.size.y * 0.5)
			var end := Vector2(child_rect.position.x, child_rect.position.y + child_rect.size.y * 0.5)
			var researched := _player_techs.has(prereq)
			var color := Color(0.35, 0.80, 0.42, 0.85) if researched else Color(0.45, 0.48, 0.55, 0.75)
			draw_line(start, end, color, 2.5, true)

func _on_resized() -> void:
	if _techs.is_empty():
		return
	_layout()
	queue_redraw()

func refresh(techs: Array, player: Dictionary) -> void:
	_techs = techs
	_player = player
	_player_techs = player.techs.duplicate() if "techs" in player else []
	# clear old nodes
	for btn in _nodes.values():
		btn.queue_free()
	_nodes = {}
	_rects = {}
	# compute stages
	var stages := {}
	var memo := {}
	var guard := {}
	for tech in techs:
		var stage := _stage_of(tech, memo, guard)
		if not stages.has(stage):
			stages[stage] = []
		stages[stage].append(tech)
	# create node buttons
	for stage in stages.values():
		for tech in stage:
			_add_node(tech, player)
	_layout()
	queue_redraw()

func _stage_of(tech: Dictionary, memo: Dictionary, guard: Dictionary) -> int:
	if memo.has(tech.name):
		return memo[tech.name]
	if guard.has(tech.name):
		return 0
	guard[tech.name] = true
	var max_parent_stage := -1
	for prereq in tech.get("prereq", []):
		var parent = Data.tech(prereq)
		if parent.is_empty():
			continue
		max_parent_stage = max(max_parent_stage, _stage_of(parent, memo, guard))
	guard.erase(tech.name)
	var stage := max_parent_stage + 1 if max_parent_stage >= 0 else 0
	memo[tech.name] = stage
	return stage

func _layout() -> void:
	var stages := {}
	var memo := {}
	var guard := {}
	for tech in _techs:
		var stage := _stage_of(tech, memo, guard)
		if not stages.has(stage):
			stages[stage] = []
		stages[stage].append(tech)

	var stage_keys: Array = stages.keys()
	stage_keys.sort()
	var max_rows: int = 1
	for key in stage_keys:
		max_rows = max(max_rows, stages[key].size())
	var total_width := stage_keys.size() * NODE_W + (stage_keys.size() - 1) * COL_GAP + PAD * 2
	var total_height := max_rows * NODE_H + (max_rows - 1) * ROW_GAP + PAD * 2
	custom_minimum_size = Vector2(total_width, max(total_height, MIN_HEIGHT))

	var area_height := get_size().y if get_size().y > 0.0 else total_height
	if area_height < total_height:
		area_height = total_height

	for stage_index in range(stage_keys.size()):
		var column: Array = stages[stage_keys[stage_index]]
		var col_height := column.size() * NODE_H + (column.size() - 1) * ROW_GAP
		var x := PAD + stage_index * (NODE_W + COL_GAP)
		var y := (area_height - col_height) * 0.5
		for i in range(column.size()):
			var tech: Dictionary = column[i]
			var rect := Rect2(Vector2(x, y + i * (NODE_H + ROW_GAP)), Vector2(NODE_W, NODE_H))
			_rects[tech.name] = rect
			var btn = _nodes.get(tech.name)
			if btn != null:
				btn.position = rect.position
				btn.size = rect.size

func _status_of(tech: Dictionary, player: Dictionary) -> String:
	if player.techs.has(tech.name):
		return "researched"
	if player.current_tech == tech.name:
		return "researching"
	for prereq in tech.get("prereq", []):
		if not player.techs.has(prereq):
			return "locked"
	return "available"

func _node_text(tech: Dictionary, status: String, player: Dictionary) -> String:
	match status:
		"researched":
			return "✓ %s" % tech.name
		"researching":
			return "%s\n%d / %d" % [tech.name, player.science_stored, tech.cost]
		"available":
			return "%s\n⚙ %d" % [tech.name, tech.cost]
		_:
			return "%s" % tech.name

func _add_node(tech: Dictionary, player: Dictionary) -> void:
	var status := _status_of(tech, player)
	var btn := Button.new()
	btn.text = _node_text(tech, status, player)
	btn.tooltip_text = String(tech.get("desc", ""))
	btn.focus_mode = Control.FOCUS_NONE
	btn.clip_text = true
	btn.autowrap_mode = TextServer.AUTOWRAP_WORD
	btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER

	var normal_style := StyleBoxFlat.new()
	normal_style.set_border_width_all(1)
	normal_style.set_corner_radius_all(6)
	normal_style.set_content_margin_all(6)
	var font_color := Color(0.93, 0.92, 0.87)
	match status:
		"researched":
			normal_style.bg_color = Color(0.14, 0.28, 0.19)
			font_color = Color(0.35, 0.80, 0.42)
			normal_style.border_color = Color(0.35, 0.80, 0.42, 0.6)
			btn.disabled = true
		"researching":
			normal_style.bg_color = Color(0.26, 0.22, 0.10)
			font_color = Color(0.90, 0.66, 0.25)
			normal_style.border_color = Color(0.90, 0.66, 0.25, 0.7)
			btn.disabled = true
		"available":
			normal_style.bg_color = Color(0.105, 0.125, 0.163)
			font_color = Color(0.93, 0.92, 0.87)
			normal_style.border_color = Color(0.90, 0.66, 0.25, 0.55)
			btn.disabled = false
		_:
			normal_style.bg_color = Color(0.06, 0.07, 0.09)
			font_color = Color(0.45, 0.46, 0.50)
			normal_style.border_color = Color(0.12, 0.14, 0.18)
			btn.disabled = true
	btn.add_theme_stylebox_override("normal", normal_style)
	btn.add_theme_color_override("font_color", font_color)

	btn.pressed.connect(func(): research_requested.emit(tech.name))

	_nodes[tech.name] = btn
	add_child(btn)
