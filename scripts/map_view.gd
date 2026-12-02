class_name MapView
extends Node2D

const HexUtil = preload("res://scripts/hex.gd")

signal tile_clicked(coords: Vector2i)
signal tile_hovered(coords: Vector2i, screen_pos: Vector2)
signal hover_cleared()

var zoom := 1.0
var cam_pan := Vector2.ZERO
var _press_pos := Vector2.ZERO
var _press_time := 0.0
var _dragging := false

var move_turns_label: Label

func _ready() -> void:
	_fit_to_screen()
	move_turns_label = Label.new()
	move_turns_label.visible = false
	move_turns_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	move_turns_label.custom_minimum_size = Vector2(28, 28)
	move_turns_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	move_turns_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	move_turns_label.add_theme_font_size_override("font_size", 18)
	move_turns_label.add_theme_color_override("font_color", Color(0.85, 0.95, 1.0))
	add_child(move_turns_label)

func _fit_to_screen() -> void:
	var vp := get_viewport_rect().size
	var w := compute_world_bounds()
	var map_area := Vector2(vp.x - 420.0, vp.y - 110.0)  # leave room for sidebar
	if w.size.x > 0 and w.size.y > 0:
		zoom = min(map_area.x / w.size.x, map_area.y / w.size.y) * 0.96
		zoom = clamp(zoom, 0.3, 2.0)
		cam_pan = Vector2(map_area.x * 0.5 - (w.position.x + w.size.x * 0.5) * zoom,
			map_area.y * 0.5 - (w.position.y + w.size.y * 0.5) * zoom)
		cam_pan.y += 30.0
	queue_redraw()

func compute_world_bounds() -> Rect2:
	if tiles_empty():
		return Rect2(0, 0, 1, 1)
	var min_p := Vector2(1e9, 1e9)
	var max_p := Vector2(-1e9, -1e9)
	var size: float = Data.config.hex_size
	for key in Game.tiles:
		var p := HexUtil.hex_to_pixel(key.x, key.y, size)
		min_p = Vector2(min(min_p.x, p.x - size), min(min_p.y, p.y - size))
		max_p = Vector2(max(max_p.x, p.x + size), max(max_p.y, p.y + size))
	return Rect2(min_p, max_p - min_p)

func tiles_empty() -> bool:
	return Game.tiles.is_empty()

func world_to_screen(p: Vector2) -> Vector2:
	return p * zoom + cam_pan

func screen_to_world(p: Vector2) -> Vector2:
	return (p - cam_pan) / zoom

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.pressed:
			_press_pos = event.position
		if event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
			_press_time = Time.get_ticks_msec()
			_dragging = false
		elif event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
			var dist: float = event.position.distance_to(_press_pos)
			if dist < 8.0:
				_emit_click(event.position)
			_dragging = false
		elif event.button_index == MOUSE_BUTTON_WHEEL_UP or event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			# factor is not reliable for wheel events; derive direction from button_index
			var delta: float = 1.0 if event.button_index == MOUSE_BUTTON_WHEEL_UP else -1.0
			var factor: float = 1.0 + (delta * 0.12)
			var new_zoom: float = clamp(zoom * factor, 0.3, 3.0)
			_apply_zoom(new_zoom, event.position)
		elif event.button_index == MOUSE_BUTTON_MIDDLE and event.pressed:
			_dragging = false  # middle button: just pan
	if event is InputEventMouseMotion:
		_emit_hover(event.position)
		if _any_button_down():
			var drag_dist: float = event.position.distance_to(_press_pos)
			if drag_dist >= 4.0:
				_dragging = true
			if _dragging:
				cam_pan += event.relative
				queue_redraw()

func _any_button_down() -> bool:
	return Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) or Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT) or Input.is_mouse_button_pressed(MOUSE_BUTTON_MIDDLE)

func _apply_zoom(new_zoom: float, center: Vector2) -> void:
	var pos := screen_to_world(center)
	zoom = new_zoom
	cam_pan = center - pos * zoom
	queue_redraw()

func _emit_hover(screen_pos: Vector2) -> void:
	if Game.tiles.is_empty():
		hover_cleared.emit()
		return
	var world_pos := screen_to_world(screen_pos)
	var hover := HexUtil.pixel_to_hex(world_pos, Data.config.hex_size)
	if not Game.tiles.has(hover):
		hover_cleared.emit()
		return
	tile_hovered.emit(hover, screen_pos)

func _emit_click(screen_pos: Vector2) -> void:
	if Game.ui_locked:
		return
	var world_pos := screen_to_world(screen_pos)
	var hex = HexUtil.pixel_to_hex(world_pos, Data.config.hex_size)
	if not Game.tiles.has(hex):
		return
	tile_clicked.emit(hex)

# ---------- drawing helpers ----------
func _draw() -> void:
	var vp := get_viewport_rect().size
	draw_rect(Rect2(Vector2.ZERO, vp), Color(0.055, 0.065, 0.10))
	if Game.tiles.is_empty():
		return
	var size: float = Data.config.hex_size
	var sel = Game.selection
	var human_turn: bool = not Game.game_over and Game.current_player().is_human and not Game.ui_locked

	# gather selection-related sets
	var move_tiles := {}
	var attack_units := {}
	var attack_cities := {}
	var selected_unit = null
	var selected_city = null
	var selected_tile = null
	if human_turn:
		if sel.get("kind") == "unit":
			selected_unit = Game.unit_by_id(sel.get("id", -1))
			if selected_unit != null and selected_unit.player == Game.current_player().id:
				move_tiles = Game.reachable_tiles(selected_unit)
				for entry in Game.attackable_targets(selected_unit):
					if entry.kind == "unit":
						attack_units[Vector2i(entry.target.q, entry.target.r)] = true
					elif entry.kind == "city":
						attack_cities[Vector2i(entry.target.q, entry.target.r)] = true
		elif sel.get("kind") == "city":
			selected_city = Game.city_by_id(sel.get("id", -1))
			if selected_city != null and selected_city.player == Game.current_player().id:
				selected_tile = Vector2i(selected_city.q, selected_city.r)
	elif sel.get("kind") == "tile":
			selected_tile = Vector2i(sel.get("q", 0), sel.get("r", 0))

	# draw tiles
	for key in Game.tiles:
		var tile = Game.tiles[key]
		var world_center := HexUtil.hex_to_pixel(tile.q, tile.r, size)
		var center := world_to_screen(world_center)
		var radius := size * zoom
		var pts := PackedVector2Array()
		for i in range(6):
			var angle := deg_to_rad(30.0 + 60.0 * i)
			var ps := center + Vector2(cos(angle), sin(angle)) * radius
			# inset slightly
			ps = center + (ps - center) * 0.955
			pts.append(ps)
		var terrain: int = tile.terrain
		var base: Color = Data.terrain(terrain).color
		var vary: float = (tile.seed - 0.5) * 0.12
		var color := Color(base.r * (1.0 + vary), base.g * (1.0 + vary), base.b * (1.0 + vary))
		if terrain == Data.terrain_id("water"):
			color = Color(base.r * (0.92 + tile.seed * 0.16), base.g * (0.92 + tile.seed * 0.16), base.b * (0.94 + tile.seed * 0.12))
		draw_polygon(pts, PackedColorArray([color]))
		# grid stroke
		draw_polyline(pts, Color(0.0, 0.0, 0.0, 0.22), 1.5, true)
		# ownership tint
		var owner = tile.owner
		if owner >= 0 and owner < Game.players.size():
			var oc = Game.players[owner].color
			draw_polygon(pts, PackedColorArray([Color(oc.r, oc.g, oc.b, 0.20)]))
		# move highlights
		if move_tiles.has(key):
			var dot_pos := center
			draw_circle(dot_pos, 5.5 * zoom, Color(1.0, 1.0, 1.0, 0.45))
		# attack highlights
		if attack_units.has(key) or attack_cities.has(key):
			draw_polyline(pts, Color(1.0, 0.25, 0.2, 0.9), 2.5, true)
		# founding mode highlight
		if human_turn and Game.founding_mode:
			var rng = Game.founding_reason(Game.current_player(), key)
			if rng == "":
				draw_polygon(pts, PackedColorArray([Color(0.35, 0.95, 0.45, 0.28)]))

	# fog overlay
	for key in Game.tiles:
		var tile = Game.tiles[key]
		if tile.explored:
			if tile.visible:
				continue
			var world_center := HexUtil.hex_to_pixel(tile.q, tile.r, size)
			var center := world_to_screen(world_center)
			var radius := size * zoom
			var pts := PackedVector2Array()
			for i in range(6):
				var angle := deg_to_rad(30.0 + 60.0 * i)
				var ps := center + (Vector2(cos(angle), sin(angle)) * radius) * 0.96
				pts.append(ps)
			draw_polygon(pts, PackedColorArray([Color(0.02, 0.025, 0.05, 0.62)]))
		else:
			var world_center2 := HexUtil.hex_to_pixel(tile.q, tile.r, size)
			var center2 := world_to_screen(world_center2)
			var radius2 := size * zoom
			var pts2 := PackedVector2Array()
			for i in range(6):
				var angle := deg_to_rad(30.0 + 60.0 * i)
				var ps := center2 + (Vector2(cos(angle), sin(angle)) * radius2) * 0.96
				pts2.append(ps)
			draw_polygon(pts2, PackedColorArray([Color(0.0, 0.0, 0.02, 0.96)]))

	# selection ring
	if selected_tile != null and Game.tiles.has(selected_tile):
		var world_center3 := HexUtil.hex_to_pixel(selected_tile.x, selected_tile.y, size)
		var center3 := world_to_screen(world_center3)
		var radius3 := size * zoom * 1.02
		var pts3 := PackedVector2Array()
		for i in range(6):
			var angle := deg_to_rad(30.0 + 60.0 * i)
			var ps := center3 + Vector2(cos(angle), sin(angle)) * radius3
			pts3.append(ps)
		draw_polyline(pts3, Color(1.0, 0.85, 0.35, 0.95), 3.0, true)

	# move-plan: highlight target tile + draw path polyline + turn-count badge
	move_turns_label.visible = false
	if selected_unit != null:
		var mt = selected_unit.get("move_target", null)
		if mt != null and Game.tiles.has(mt):
			var tw := HexUtil.hex_to_pixel(mt.x, mt.y, size)
			var tc := world_to_screen(tw)
			var radius4 := size * zoom * 0.92
			var pts4 := PackedVector2Array()
			for i in range(6):
				var angle := deg_to_rad(30.0 + 60.0 * i)
				var ps4 := tc + Vector2(cos(angle), sin(angle)) * radius4
				ps4 = tc + (ps4 - tc) * 0.94
				pts4.append(ps4)
			draw_polyline(pts4, Color(0.35, 0.9, 0.95, 0.95), 2.5, true)
			var path := Game._unit_move_path(selected_unit, mt)
			if not path.is_empty():
				var pts5 := PackedVector2Array()
				var uc := world_to_screen(HexUtil.hex_to_pixel(selected_unit.q, selected_unit.r, size))
				pts5.append(uc)
				for step in path:
					pts5.append(world_to_screen(HexUtil.hex_to_pixel(step.x, step.y, size)))
				draw_polyline(pts5, Color(0.35, 0.9, 0.95, 0.8), 3.0, false)
			var turns := Game.turns_to_target(selected_unit, mt)
			if turns > 0 and not path.is_empty():
				var badge_radius := size * zoom * 0.42
				draw_circle(tc, badge_radius, Color(0.05, 0.10, 0.12, 0.85))
				draw_arc(tc, badge_radius, 0.0, TAU, 32, Color(0.35, 0.9, 0.95, 0.95), 2.5)
				move_turns_label.text = "%d" % turns
				move_turns_label.position = tc - Vector2(14.0, 14.0)
				move_turns_label.visible = true

	# cities
	for p in Game.players:
		if not p.alive:
			continue
		for c in p.cities:
			var world_center := HexUtil.hex_to_pixel(c.q, c.r, size)
			var center := world_to_screen(world_center)
			var radius := size * zoom
			var color = p.color
			var sel_city: bool = selected_city != null and selected_city.id == c.id
			var ring := radius * (0.46 if not sel_city else 0.5)
			draw_circle(center, ring + 2.0, Color(0.0, 0.0, 0.0, 0.35))
			draw_circle(center, ring, color)
			draw_circle(center, ring - 4.0, Color(1.0, 1.0, 1.0, 0.92))
			draw_rect(Rect2(center - Vector2(ring * 0.32, ring * 0.40), Vector2(ring * 0.64, ring * 0.80)), color)
			draw_rect(Rect2(center - Vector2(ring * 0.18, ring * 0.55), Vector2(ring * 0.36, ring * 0.30)), color)

	# units
	for p in Game.players:
		if not p.alive:
			continue
		for u in p.units:
			var world_center := HexUtil.hex_to_pixel(u.q, u.r, size)
			var center := world_to_screen(world_center)
			var radius := size * zoom
			var color = p.color
			var pr := radius * 0.36
			var sel_unit: bool = selected_unit != null and selected_unit.id == u.id
			var actionable: bool = human_turn and p.id == Game.current_player().id and Game.unit_can_act(u)
			if actionable:
				draw_circle(center, pr + 7.5, Color(0.35, 0.95, 0.45, 0.15))
				draw_arc(center, pr + 8.0, 0.0, TAU, 40, Color(0.45, 1.0, 0.5, 0.95), 2.5)
			draw_circle(center, pr + 2.5, Color(0.0, 0.0, 0.0, 0.4))
			draw_circle(center, pr, color)
			# glyph shape by type
			var glyph_color := Color(1.0, 1.0, 1.0, 0.95)
			if u.type == "warrior":
				var pts := PackedVector2Array()
				var ps := Vector2(center.x, center.y - pr * 0.62)
				var ps2 := Vector2(center.x + pr * 0.55, center.y + pr * 0.42)
				var ps3 := Vector2(center.x - pr * 0.55, center.y + pr * 0.42)
				pts.append(ps)
				pts.append(ps2)
				pts.append(ps3)
				draw_polygon(pts, PackedColorArray([glyph_color]))
			elif u.type == "archer":
				draw_circle(center, pr * 0.50, glyph_color)
				draw_circle(center, pr * 0.28, color)
			elif u.type == "knight":
				var pts := PackedVector2Array()
				var ps := Vector2(center.x, center.y - pr * 0.62)
				var ps2 := Vector2(center.x + pr * 0.62, center.y)
				var ps3 := Vector2(center.x, center.y + pr * 0.62)
				var ps4 := Vector2(center.x - pr * 0.62, center.y)
				pts.append(ps)
				pts.append(ps2)
				pts.append(ps3)
				pts.append(ps4)
				draw_polygon(pts, PackedColorArray([glyph_color]))
			# hp bar
			var hp_frac := float(u.hp) / float(u.max_hp)
			var bar_w := pr * 1.6
			var bar_h := 3.2
			var bar_pos := Vector2(center.x - bar_w * 0.5, center.y + pr + 4.5)
			draw_rect(Rect2(bar_pos, Vector2(bar_w, bar_h)), Color(0.05, 0.05, 0.06, 0.8))
			draw_rect(Rect2(bar_pos, Vector2(bar_w * hp_frac, bar_h)), Color(0.45, 0.95, 0.45, 0.95))
			# attacked indicator: dark dot
			if u.attacked:
				draw_circle(Vector2(center.x + pr * 0.62, center.y - pr * 0.62), 3.0 * zoom, Color(0.85, 0.2, 0.15, 0.9))
			# selected ring
			if sel_unit:
				draw_arc(center, pr + 6.0, 0.0, TAU, 32, Color(1.0, 0.85, 0.35, 0.95), 2.5)
