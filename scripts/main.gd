extends Node2D
## Main game scene: builds map view + UI, connects game events.

# color palette
const PANEL_BG := Color(0.075, 0.093, 0.123)          # #131724-ish
const PANEL_EDGE := Color(0.19, 0.23, 0.30)
const PANEL_ALT := Color(0.105, 0.125, 0.163)
const TEXT_MAIN := Color(0.93, 0.92, 0.87)
const TEXT_DIM := Color(0.62, 0.65, 0.72)
const GOLD := Color(0.90, 0.66, 0.25)
const GOOD := Color(0.35, 0.80, 0.42)
const BAD := Color(0.90, 0.32, 0.28)

const MapView = preload("res://scripts/map_view.gd")
const TechGraph = preload("res://scripts/tech_graph.gd")
var map_view: MapView
var ui_canvas: Control
var exit_button: Button
var top_left_label: Label
var top_center_label: Label
var end_turn_button: Button
var founding_button: Button
var restart_button: Button
var selected_box: VBoxContainer
var tech_toggle_button: Button
var tech_window: PanelContainer
var tech_graph: TechGraph
var current_tech_panel: PanelContainer
var current_tech_label: Label
var current_tech_bar: ProgressBar
var log_box: VBoxContainer
var overlay: ColorRect
var overlay_label: Label
var overlay_restart_button: Button
var summary_label: Label
var hint_label: Label
var tooltip_panel: PanelContainer
var tooltip_label: Label
var tooltip_tech_name := ""
var status_label: Label
var save_button: Button
var open_button: Button
var save_dialog: FileDialog
var open_dialog: FileDialog
var error_dialog: AcceptDialog
var app_version := ""

func _ready() -> void:
	app_version = _version_string()
	_build_map_view()
	_build_ui()
	Game.init_game()
	map_view._fit_to_screen()
	map_view.tile_hovered.connect(_on_tile_hovered)
	map_view.hover_cleared.connect(_hide_tooltip)
	Game.state_changed.connect(_on_state_changed)
	_refresh_all()

func _version_string() -> String:
	var d := Time.get_datetime_dict_from_system()
	var ts := "%02d%02d%02d%02d%02d" % [d.year % 100, d.month, d.day, d.hour, d.minute]
	return "%s-%s" % [ts, _short_git_hash()]

func _short_git_hash() -> String:
	var f := FileAccess.open("res://.git/HEAD", FileAccess.READ)
	if f == null:
		return "unknown"
	var head := f.get_as_text().strip_edges()
	f.close()
	var sha := ""
	if head.begins_with("ref: "):
		var ref := head.substr(5).strip_edges()
		var rf := FileAccess.open("res://.git/" + ref, FileAccess.READ)
		if rf != null:
			sha = rf.get_as_text().strip_edges()
			rf.close()
		else:
			# packed refs fallback (refs packed under .git/packed-refs)
			var pf := FileAccess.open("res://.git/packed-refs", FileAccess.READ)
			if pf != null:
				var lines := pf.get_as_text().split("\n")
				pf.close()
				for line in lines:
					var plain := line.strip_edges()
					if plain.is_empty() or plain.begins_with("#"):
						continue
					var parts := plain.split(" ")
					if parts.size() == 2 and parts[1] == ref:
						sha = parts[0].strip_edges()
						break
	else:
		# detached HEAD — HEAD itself contains the sha
		sha = head
	if sha.length() >= 7:
		return sha.substr(0, 7)
	if not sha.is_empty():
		return sha
	return "unknown"

# ---------------- scene construction ----------------
func _build_map_view() -> void:
	map_view = MapView.new()
	map_view.name = "MapView"
	add_child(map_view)
	map_view.tile_clicked.connect(_on_tile_clicked)

func _build_ui() -> void:
	var ui_layer := CanvasLayer.new()
	ui_layer.name = "UILayer"
	ui_layer.layer = 10
	add_child(ui_layer)
	ui_canvas = Control.new()
	ui_canvas.name = "UI"
	ui_canvas.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	ui_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui_layer.add_child(ui_canvas)

	# ---------- top bar ----------
	var top_bar := ColorRect.new()
	top_bar.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	top_bar.offset_top = 0
	top_bar.offset_bottom = 56
	top_bar.color = PANEL_BG
	top_bar.mouse_filter = Control.MOUSE_FILTER_STOP
	top_bar.mouse_entered.connect(_hide_tooltip)
	ui_canvas.add_child(top_bar)
	var top_edge := ColorRect.new()
	top_edge.mouse_filter = Control.MOUSE_FILTER_STOP
	top_edge.mouse_entered.connect(_hide_tooltip)
	top_edge.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	top_edge.offset_top = 55
	top_edge.offset_bottom = 57
	top_edge.color = GOLD
	top_edge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui_canvas.add_child(top_edge)

	exit_button = _make_button("Exit", 72, 38, PANEL_ALT, TEXT_DIM)
	exit_button.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	exit_button.offset_left = 10
	exit_button.offset_top = 9
	exit_button.offset_right = 82
	exit_button.offset_bottom = 47
	exit_button.pressed.connect(_on_exit_pressed)
	ui_canvas.add_child(exit_button)

	# floating toolbar under the Exit button
	var tech_toolbar := VBoxContainer.new()
	tech_toolbar.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	tech_toolbar.offset_left = 10
	tech_toolbar.offset_top = 56
	tech_toolbar.offset_right = 10 + 150
	tech_toolbar.offset_bottom = 56 + 110
	tech_toolbar.mouse_filter = Control.MOUSE_FILTER_STOP
	tech_toolbar.mouse_entered.connect(_on_toolbar_entered)
	tech_toolbar.add_theme_constant_override("separation", 6)
	ui_canvas.add_child(tech_toolbar)
	tech_toggle_button = _make_button("Tech", 72, 38, PANEL_ALT, TEXT_MAIN)
	tech_toggle_button.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	tech_toggle_button.pressed.connect(_on_tech_toggle_pressed)
	tech_toolbar.add_child(tech_toggle_button)

	# current-technology status card
	current_tech_panel = PanelContainer.new()
	current_tech_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var current_tech_style := StyleBoxFlat.new()
	current_tech_style.bg_color = PANEL_BG
	current_tech_style.border_color = PANEL_EDGE
	current_tech_style.set_border_width_all(1)
	current_tech_style.set_corner_radius_all(8)
	current_tech_style.set_content_margin_all(8)
	current_tech_panel.add_theme_stylebox_override("panel", current_tech_style)
	tech_toolbar.add_child(current_tech_panel)
	var current_tech_vbox := VBoxContainer.new()
	current_tech_vbox.add_theme_constant_override("separation", 4)
	current_tech_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	current_tech_panel.add_child(current_tech_vbox)
	current_tech_label = Label.new()
	current_tech_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	current_tech_label.add_theme_font_size_override("font_size", 12)
	current_tech_label.add_theme_color_override("font_color", GOLD)
	current_tech_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	current_tech_vbox.add_child(current_tech_label)
	current_tech_bar = ProgressBar.new()
	current_tech_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	current_tech_bar.custom_minimum_size = Vector2(0, 8)
	current_tech_bar.min_value = 0
	current_tech_bar.show_percentage = false
	_style_progress_gold(current_tech_bar)
	current_tech_vbox.add_child(current_tech_bar)
	current_tech_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	current_tech_panel.mouse_entered.connect(_on_current_tech_panel_entered)
	current_tech_panel.mouse_exited.connect(_hide_tooltip)

	top_left_label = Label.new()
	top_left_label.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	top_left_label.offset_left = 92
	top_left_label.offset_top = 14
	top_left_label.offset_right = 360
	top_left_label.offset_bottom = 46
	top_left_label.add_theme_font_size_override("font_size", 20)
	top_left_label.add_theme_color_override("font_color", GOLD)
	top_left_label.text = "HEX EMPIRE"
	top_left_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui_canvas.add_child(top_left_label)

	# open/save buttons, right of the "Hex Empire" title
	var open_save_buttons := HBoxContainer.new()
	open_save_buttons.set_anchors_preset(Control.PRESET_TOP_LEFT)
	open_save_buttons.offset_left = 372
	open_save_buttons.offset_right = 372 + 160
	open_save_buttons.offset_top = 9
	open_save_buttons.offset_bottom = 47
	open_save_buttons.mouse_filter = Control.MOUSE_FILTER_STOP
	open_save_buttons.mouse_entered.connect(_hide_tooltip)
	open_save_buttons.add_theme_constant_override("separation", 8)
	ui_canvas.add_child(open_save_buttons)
	save_button = _make_button("Save", 72, 38, PANEL_ALT, TEXT_MAIN)
	save_button.pressed.connect(_on_save_pressed)
	open_save_buttons.add_child(save_button)
	open_button = _make_button("Open", 72, 38, PANEL_ALT, TEXT_MAIN)
	open_button.pressed.connect(_on_open_pressed)
	open_save_buttons.add_child(open_button)

	top_center_label = Label.new()
	top_center_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	top_center_label.offset_left = -290
	top_center_label.offset_right = 290
	top_center_label.offset_top = 14
	top_center_label.offset_bottom = 46
	top_center_label.add_theme_font_size_override("font_size", 18)
	top_center_label.add_theme_color_override("font_color", TEXT_MAIN)
	top_center_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	top_center_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui_canvas.add_child(top_center_label)

	# right buttons: top-right anchored HBox so they stay inside the screen
	var top_right_buttons := HBoxContainer.new()
	top_right_buttons.mouse_filter = Control.MOUSE_FILTER_STOP
	top_right_buttons.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	top_right_buttons.offset_left = -538
	top_right_buttons.offset_right = -8
	top_right_buttons.offset_top = 9
	top_right_buttons.offset_bottom = 47
	top_right_buttons.mouse_entered.connect(_hide_tooltip)
	top_right_buttons.add_theme_constant_override("separation", 8)
	ui_canvas.add_child(top_right_buttons)

	end_turn_button = _make_button("End Turn", 150, 38, GOLD, Color(0.10, 0.07, 0.03))
	end_turn_button.pressed.connect(_on_end_turn_pressed)
	top_right_buttons.add_child(end_turn_button)

	founding_button = _make_button("Found City  (%d)" % Data.config.founding_cost, 160, 38, Color(0.18, 0.42, 0.30), TEXT_MAIN)
	founding_button.pressed.connect(_on_founding_toggled)
	top_right_buttons.add_child(founding_button)

	restart_button = _make_button("Restart", 100, 38, PANEL_ALT, TEXT_DIM)
	restart_button.pressed.connect(_on_restart_pressed)
	top_right_buttons.add_child(restart_button)

	# ---------- sidebar ----------
	var sidebar := Control.new()
	sidebar.set_anchors_and_offsets_preset(Control.PRESET_RIGHT_WIDE)
	sidebar.offset_left = -400
	sidebar.offset_right = -8
	sidebar.offset_top = 64
	sidebar.offset_bottom = -8
	sidebar.mouse_filter = Control.MOUSE_FILTER_STOP
	ui_canvas.add_child(sidebar)

	var sidebar_bg := ColorRect.new()
	sidebar_bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	sidebar_bg.color = PANEL_BG
	sidebar_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sidebar.add_child(sidebar_bg)
	var sidebar_edge := ColorRect.new()
	sidebar_edge.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	sidebar_edge.offset_left = 0
	sidebar_edge.offset_right = 2
	sidebar_edge.offset_top = 0
	sidebar_edge.offset_bottom = 0
	sidebar_edge.color = PANEL_EDGE
	sidebar_edge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sidebar.add_child(sidebar_edge)

	var sidebar_scroll := ScrollContainer.new()
	sidebar_scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	sidebar_scroll.offset_left = 2
	sidebar_scroll.offset_right = 0
	sidebar_scroll.offset_top = 0
	sidebar_scroll.offset_bottom = -40
	sidebar_scroll.mouse_filter = Control.MOUSE_FILTER_STOP
	sidebar.add_child(sidebar_scroll)
	var sidebar_vbox := VBoxContainer.new()
	sidebar_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sidebar_vbox.add_theme_constant_override("separation", 8)
	sidebar_scroll.add_child(sidebar_vbox)

	# player summary
	var summary_box := VBoxContainer.new()
	summary_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	summary_box.add_theme_constant_override("separation", 4)
	sidebar_vbox.add_child(summary_box)
	_add_text_box(summary_box, "PLAYER", 12, TEXT_DIM)
	summary_label = Label.new()
	summary_label.autowrap_mode = TextServer.AUTOWRAP_WORD
	summary_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	summary_label.add_theme_font_size_override("font_size", 14)
	summary_label.add_theme_color_override("font_color", TEXT_MAIN)
	summary_box.add_child(summary_label)

	_add_separator(sidebar_vbox)
	# selected panel
	_add_text_box(sidebar_vbox, "SELECTION", 12, TEXT_DIM)
	selected_box = VBoxContainer.new()
	selected_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	selected_box.add_theme_constant_override("separation", 8)
	sidebar_vbox.add_child(selected_box)

	_add_separator(sidebar_vbox)
	hint_label = Label.new()
	hint_label.autowrap_mode = TextServer.AUTOWRAP_WORD
	hint_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hint_label.add_theme_font_size_override("font_size", 12)
	hint_label.add_theme_color_override("font_color", TEXT_DIM)
	hint_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sidebar_vbox.add_child(hint_label)

	# status bar at bottom of the sidebar
	var status_bar := PanelContainer.new()
	status_bar.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	status_bar.offset_left = 0
	status_bar.offset_right = 0
	status_bar.offset_top = -38
	status_bar.offset_bottom = 0
	status_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var status_style := StyleBoxFlat.new()
	status_style.bg_color = Color(0.085, 0.10, 0.135, 1.0)
	status_style.border_color = PANEL_EDGE
	status_style.set_border_width_all(1)
	status_style.set_content_margin_all(6)
	status_bar.add_theme_stylebox_override("panel", status_style)
	status_label = Label.new()
	status_label.add_theme_font_size_override("font_size", 12)
	status_label.add_theme_color_override("font_color", TEXT_DIM)
	status_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	status_label.text = ""
	status_bar.add_child(status_label)
	sidebar.add_child(status_bar)
	_refresh_status()

	sidebar.mouse_entered.connect(_hide_tooltip)

	# ---------- hover tooltip (follows the mouse, over the map) ------
	tooltip_panel = PanelContainer.new()
	tooltip_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tooltip_panel.visible = false
	tooltip_panel.position = Vector2(-1000, -1000)
	var tooltip_style := StyleBoxFlat.new()
	tooltip_style.bg_color = Color(0.075, 0.09, 0.125, 0.95)
	tooltip_style.border_color = PANEL_EDGE
	tooltip_style.set_border_width_all(1)
	tooltip_style.set_corner_radius_all(8)
	tooltip_style.set_content_margin_all(10)
	tooltip_panel.add_theme_stylebox_override("panel", tooltip_style)
	tooltip_label = Label.new()
	tooltip_label.autowrap_mode = TextServer.AUTOWRAP_WORD
	tooltip_label.add_theme_font_size_override("font_size", 13)
	tooltip_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tooltip_label.custom_minimum_size = Vector2(230, 0)
	tooltip_label.text = ""
	tooltip_panel.add_child(tooltip_label)
	ui_canvas.add_child(tooltip_panel)

	# ---------- log ----------
	var log_panel := PanelContainer.new()
	log_panel.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	log_panel.offset_left = 8
	log_panel.offset_right = 350
	log_panel.offset_top = -178
	log_panel.offset_bottom = -8
	log_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	log_panel.mouse_entered.connect(_hide_tooltip)
	_add_panel_style(log_panel, 0.88)
	ui_canvas.add_child(log_panel)
	log_box = VBoxContainer.new()
	log_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	log_box.add_theme_constant_override("separation", 2)
	log_panel.add_child(log_box)

	# ---------- technology window (floating, hidden by default) ----------
	tech_window = PanelContainer.new()
	tech_window.visible = false
	tech_window.mouse_filter = Control.MOUSE_FILTER_STOP
	tech_window.mouse_entered.connect(_hide_tooltip)
	tech_window.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	tech_window.anchor_right = 1.0
	tech_window.anchor_bottom = 1.0
	tech_window.offset_left = 8
	tech_window.offset_right = -412
	tech_window.offset_top = 100
	tech_window.offset_bottom = -64
	tech_window.custom_minimum_size = Vector2(680, 460)
	var tech_window_style := StyleBoxFlat.new()
	tech_window_style.bg_color = PANEL_BG
	tech_window_style.border_color = PANEL_EDGE
	tech_window_style.set_border_width_all(1)
	tech_window_style.set_corner_radius_all(8)
	tech_window_style.set_content_margin_all(10)
	tech_window.add_theme_stylebox_override("panel", tech_window_style)
	var tech_window_vbox := VBoxContainer.new()
	tech_window_vbox.add_theme_constant_override("separation", 0)
	tech_window_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tech_window.add_child(tech_window_vbox)
	var tech_header := HBoxContainer.new()
	tech_header.custom_minimum_size = Vector2(0, 42)
	tech_header.add_theme_constant_override("separation", 8)
	tech_window_vbox.add_child(tech_header)
	var tech_header_label := Label.new()
	tech_header_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tech_header_label.add_theme_font_size_override("font_size", 12)
	tech_header_label.add_theme_color_override("font_color", TEXT_DIM)
	tech_header_label.text = "TECHNOLOGY"
	tech_header_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tech_header.add_child(tech_header_label)
	var tech_close_button := _make_button("✕", 28, 28, PANEL_ALT, TEXT_DIM)
	tech_close_button.pressed.connect(_on_tech_window_closed)
	tech_header.add_child(tech_close_button)
	var tech_scroll := ScrollContainer.new()
	tech_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	tech_scroll.mouse_filter = Control.MOUSE_FILTER_STOP
	tech_window_vbox.add_child(tech_scroll)
	tech_graph = TechGraph.new()
	tech_graph.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tech_graph.size_flags_vertical = Control.SIZE_EXPAND_FILL
	tech_scroll.add_child(tech_graph)
	tech_graph.research_requested.connect(_on_tech_pressed)
	ui_canvas.add_child(tech_window)

	# ---------- overlay ----------
	overlay = ColorRect.new()
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.color = Color(0.0, 0.0, 0.0, 0.72)
	overlay.visible = false
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	ui_canvas.add_child(overlay)
	var overlay_center := Control.new()
	overlay_center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.add_child(overlay_center)
	overlay_label = Label.new()
	overlay_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	overlay_label.offset_left = -260
	overlay_label.offset_right = 260
	overlay_label.offset_top = -150
	overlay_label.offset_bottom = 30
	overlay_label.add_theme_font_size_override("font_size", 34)
	overlay_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	overlay_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	overlay_label.add_theme_color_override("font_color", GOLD)
	overlay_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay_center.add_child(overlay_label)
	overlay_restart_button = _make_button("Play Again", 200, 44, GOLD, Color(0.10, 0.07, 0.03))
	overlay_restart_button.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	overlay_restart_button.offset_left = -100
	overlay_restart_button.offset_right = 100
	overlay_restart_button.offset_top = 44
	overlay_restart_button.offset_bottom = 88
	overlay_restart_button.pressed.connect(_on_restart_pressed)
	overlay_center.add_child(overlay_restart_button)

	# ---------- open/save file dialogs + error dialog ----------
	save_dialog = FileDialog.new()
	save_dialog.title = "Save Game"
	save_dialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE
	save_dialog.filters = PackedStringArray(["*.heb ; HEB binary save", "*.hea ; HEA ascii save"])
	save_dialog.current_file = "hex-empire.heb"
	save_dialog.file_selected.connect(_on_save_file_selected)
	add_child(save_dialog)
	open_dialog = FileDialog.new()
	open_dialog.title = "Open Game"
	open_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	open_dialog.filters = PackedStringArray(["*.heb ; HEB binary save", "*.hea ; HEA ascii save"])
	open_dialog.file_selected.connect(_on_open_file_selected)
	add_child(open_dialog)
	error_dialog = AcceptDialog.new()
	error_dialog.title = "Hex Empire"
	error_dialog.dialog_text = ""
	add_child(error_dialog)

func _add_panel_style(panel: Control, alpha: float) -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.07, 0.085, 0.11, alpha)
	style.border_color = Color(0.20, 0.24, 0.31, alpha)
	style.set_border_width_all(1)
	style.set_corner_radius_all(8)
	style.set_content_margin_all(10)
	panel.add_theme_stylebox_override("panel", style)

func _add_separator(parent: VBoxContainer) -> void:
	var line := ColorRect.new()
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.custom_minimum_size = Vector2(0, 1)
	line.color = PANEL_EDGE
	parent.add_child(line)

func _add_text_box(parent: VBoxContainer, text: String, font_size: int, color: Color) -> void:
	var l := Label.new()
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	l.text = text
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(l)

func _make_button(text: String, w: int, h: int, bg: Color, fg: Color) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(w, h)
	b.size = Vector2(w, h)
	b.text = text
	b.add_theme_font_size_override("font_size", 14)
	b.focus_mode = Control.FOCUS_NONE
	var style := StyleBoxFlat.new()
	style.bg_color = bg
	style.border_color = Color(0.0, 0.0, 0.0, 0.55)
	style.set_border_width_all(1)
	style.set_corner_radius_all(6)
	b.add_theme_stylebox_override("normal", style)
	var style_h := StyleBoxFlat.new()
	style_h.bg_color = bg.lightened(0.12)
	style_h.border_color = Color(0.0, 0.0, 0.0, 0.55)
	style_h.set_border_width_all(1)
	style_h.set_corner_radius_all(6)
	b.add_theme_stylebox_override("hover", style_h)
	var style_pressed := StyleBoxFlat.new()
	style_pressed.bg_color = bg.darkened(0.18)
	style_pressed.border_color = Color(0.0, 0.0, 0.0, 0.55)
	style_pressed.set_border_width_all(1)
	style_pressed.set_corner_radius_all(6)
	b.add_theme_stylebox_override("pressed", style_pressed)
	b.add_theme_color_override("font_color", fg)
	b.add_theme_color_override("font_hover_color", fg.lightened(0.1))
	b.add_theme_color_override("font_pressed_color", fg.darkened(0.1))
	b.add_theme_stylebox_override("disabled", StyleBoxFlat.new())
	b.add_theme_color_override("font_disabled_color", TEXT_DIM)
	return b

# ---------------- selection drawing ----------------
func _refresh_all() -> void:
	_refresh_top()
	_refresh_summary()
	_refresh_selected()
	_refresh_techs()
	_refresh_log()
	_refresh_status()
	_refresh_overlay()
	if map_view != null:
		map_view.queue_redraw()

func _refresh_status() -> void:
	if status_label == null:
		return
	status_label.text = "Hex Empire · v%s" % app_version

# -------------- hover tooltip --------------
func _hide_tooltip() -> void:
	tooltip_tech_name = ""
	if tooltip_panel != null:
		tooltip_panel.visible = false

func _on_tile_hovered(coords: Vector2i, screen_pos: Vector2) -> void:
	if Game.game_over:
		_hide_tooltip()
		return
	var text := _build_hover_text(coords)
	if text == "":
		_hide_tooltip()
		return
	tooltip_tech_name = ""
	tooltip_label.text = text
	tooltip_panel.visible = true
	_position_tooltip(screen_pos)

func _position_tooltip(screen_pos: Vector2) -> void:
	var vp := get_viewport_rect().size
	var sz := tooltip_panel.get_combined_minimum_size()
	var x: float = clamp(screen_pos.x + 18.0, 8.0, max(8.0, vp.x - sz.x - 8.0))
	var y: float = clamp(screen_pos.y + 20.0, 8.0, max(8.0, vp.y - sz.y - 8.0))
	tooltip_panel.position = Vector2(x, y)

func _build_hover_text(coords: Vector2i) -> String:
	var tile = Game.tiles.get(coords)
	if tile == null:
		return ""
	var lines := ["[color=#ffd27a]%s[/color] [color=#8a93a5](%d,%d)[/color]" % [Data.terrain(tile.terrain).name, coords.x, coords.y]]
	if not tile.explored:
		lines.append("[color=#8a93a5]Undiscovered tile[/color]")
		return "\n".join(lines)
	if not tile.visible:
		lines.append("[color=#8a93a5]explored — not visible[/color]")
	var owner_name := "Neutral"
	if tile.owner >= 0 and tile.owner < Game.players.size():
		owner_name = Game.players[tile.owner].name
	var move_cost = Data.terrain(tile.terrain).move_cost
	var move_text := "Impassable" if move_cost < 0 else "%d" % move_cost
	lines.append("Owner: %s  Def: +%d  Move: %s" % [owner_name, Data.terrain(tile.terrain).defense, move_text])
	var city = Game.city_at(coords.x, coords.y)
	if city != null and tile.visible:
		var cp = Game.players[city.player]
		lines.append("[color=%s]City[/color] %s — pop %d, HP %d (%s)" % [cp.color.to_html(), city.name, city.pop, city.hp, cp.name])
	var unit = Game.unit_at(coords.x, coords.y)
	if unit != null and tile.visible:
		var up = Game.players[unit.player]
		var def = Data.unit(unit.type)
		lines.append("[color=%s]%s[/color] HP %d/%d · P%d (%s)" % [up.color.to_html(), def.name, unit.hp, unit.max_hp, Game.unit_power(up, unit.type), up.name])
		if unit.player == 0:
			lines.append("[color=#8a93a5]Moves left: %d[/color]" % unit.moves_left)
	return "\n".join(lines)

func _refresh_top() -> void:
	var p := Game.current_player()
	if Game.game_over:
		top_center_label.text = "GAME OVER"
		return
	if p.is_human:
		top_center_label.text = "Turn %d  •  Your Turn" % Game.turn_number
	else:
		top_center_label.text = "Turn %d  •  %s" % [Game.turn_number, p.name]
	end_turn_button.disabled = Game.ui_locked or not p.is_human or Game.game_over
	founding_button.disabled = Game.ui_locked or not p.is_human or Game.game_over or p.prod_bank < Data.config.founding_cost
	founding_button.text = "Cancel Founding" if Game.founding_mode else "Found City  (%d)" % Data.config.founding_cost

func _refresh_summary() -> void:
	var p := Game.current_player()
	var cities_count = p.cities.size()
	var unit_count = p.units.size()
	var techs = p.techs.size()
	summary_label.text = "%s\nBank: %d  •  Pop: %d\nUnits: %d  •  Cities: %d\nScience: +%d/turn  •  Culture: %d\nTechs: %d / %d" % [
		p.name,
		p.prod_bank,
		_player_pop(p),
		unit_count,
		cities_count,
		Game.science_per_turn(p),
		p.culture,
		techs,
		Data.techs.size()
	]

func _player_pop(p: Dictionary) -> int:
	var total := 0
	for c in p.cities:
		total += c.pop
	return total

func _refresh_log() -> void:
	_clear_children(log_box)
	var max_lines = 8
	for i in range(min(Game.log_messages.size(), max_lines)):
		var msg := Game.log_messages[i]
		var l := Label.new()
		l.autowrap_mode = TextServer.AUTOWRAP_WORD
		l.add_theme_font_size_override("font_size", 12)
		var d = i == 0
		l.add_theme_color_override("font_color", TEXT_MAIN if d else TEXT_DIM)
		l.text = msg
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		log_box.add_child(l)

func _clear_children(parent: Node) -> void:
	for child in parent.get_children():
		parent.remove_child(child)
		child.queue_free()

func _refresh_overlay() -> void:
	if Game.game_over:
		overlay.visible = true
		_hide_tooltip()
		if Game.winner_id == 0:
			overlay_label.text = "VICTORY!\n\n%s\n\nYou are the glory\nof the hex empire." % Game.players[0].name
		elif Game.winner_id >= 0:
			overlay_label.text = "DEFEAT\n\n%s wins.\n\nTurn %d" % [Game.players[Game.winner_id].name, Game.turn_number]
		else:
			overlay_label.text = "DRAW\n\nTurn %d" % Game.turn_number
	else:
		overlay.visible = false

# ---------------- selected panel ----------------
func _refresh_selected() -> void:
	_clear_children(selected_box)
	var sel = Game.selection
	if sel.is_empty():
		var hint := Label.new()
		hint.add_theme_font_size_override("font_size", 13)
		hint.add_theme_color_override("font_color", TEXT_DIM)
		hint.text = "Click a tile, city or unit.\nEnd Turn to advance the world."
		hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
		selected_box.add_child(hint)
		return
	var kind = sel.get("kind")
	if kind == "unit":
		_build_unit_panel(sel)
	elif kind == "city":
		_build_city_panel(sel)
	elif kind == "tile":
		_build_tile_panel(sel)

func _build_unit_panel(sel: Dictionary) -> void:
	var unit = Game.unit_by_id(sel.get("id", -1))
	if unit == null:
		var l = Label.new()
		l.text = "(unit destroyed)"
		selected_box.add_child(l)
		return
	var p = Game.players[unit.player]
	var def = Data.unit(unit.type)
	var name_label = Label.new()
	name_label.add_theme_font_size_override("font_size", 18)
	name_label.add_theme_color_override("font_color", p.color)
	name_label.text = def.name
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	selected_box.add_child(name_label)

	var hp_frac := float(unit.hp) / float(unit.max_hp)
	var hp = ProgressBar.new()
	hp.min_value = 0
	hp.max_value = unit.max_hp
	hp.value = unit.hp
	hp.show_percentage = false
	hp.custom_minimum_size = Vector2(0, 14)
	_style_progress_green(hp)
	selected_box.add_child(hp)

	var stats = Label.new()
	stats.add_theme_font_size_override("font_size", 13)
	stats.add_theme_color_override("font_color", TEXT_MAIN)
	stats.autowrap_mode = TextServer.AUTOWRAP_WORD
	stats.text = "HP: %d / %d\nPower: %d   Range: %d\nMoves left: %d" % [
		unit.hp, unit.max_hp, Game.unit_power(p, unit.type), def.range, unit.moves_left
	]
	stats.mouse_filter = Control.MOUSE_FILTER_IGNORE
	selected_box.add_child(stats)

	var terrain_name = Data.terrain(Game.tiles[Vector2i(unit.q, unit.r)].terrain).name
	var terrain_label = Label.new()
	terrain_label.add_theme_font_size_override("font_size", 12)
	terrain_label.add_theme_color_override("font_color", TEXT_DIM)
	terrain_label.text = "On: %s @ (%d,%d)" % [terrain_name, unit.q, unit.r]
	terrain_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	selected_box.add_child(terrain_label)

	var mt = unit.get("move_target", null)
	if mt != null:
		var heading = Label.new()
		heading.add_theme_font_size_override("font_size", 13)
		heading.add_theme_color_override("font_color", Color(0.35, 0.9, 0.95))
		heading.text = "➤ Heading to (%d,%d)" % [mt.x, mt.y]
		heading.mouse_filter = Control.MOUSE_FILTER_IGNORE
		selected_box.add_child(heading)

func _build_city_panel(sel: Dictionary) -> void:
	var city = Game.city_by_id(sel.get("id", -1))
	if city == null:
		var l = Label.new()
		l.text = "(city captured)"
		selected_box.add_child(l)
		return
	var p = Game.players[city.player]
	var name_label = Label.new()
	name_label.add_theme_font_size_override("font_size", 18)
	name_label.add_theme_color_override("font_color", p.color)
	name_label.text = city.name
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	selected_box.add_child(name_label)

	var pop_label = Label.new()
	pop_label.add_theme_font_size_override("font_size", 13)
	pop_label.add_theme_color_override("font_color", TEXT_MAIN)
	pop_label.text = "Population: %d   HP: %d" % [city.pop, city.hp]
	pop_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	selected_box.add_child(pop_label)

	var yields = Game.city_yields(p, city)
	var need = Game.city_food_need(city)
	var yields_label = Label.new()
	yields_label.add_theme_font_size_override("font_size", 13)
	yields_label.autowrap_mode = TextServer.AUTOWRAP_WORD
	yields_label.add_theme_color_override("font_color", TEXT_MAIN)
	yields_label.text = "Food: %d  (grow in %d more)\nProduction: %d  ->  Bank\nScience: %d\nCulture: %d" % [
		yields.food, max(0, need - city.food_stored), yields.prod, yields.science, yields.culture
	]
	yields_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	selected_box.add_child(yields_label)

	var food_bar := ProgressBar.new()
	food_bar.min_value = 0
	food_bar.max_value = need
	food_bar.value = min(city.food_stored, need)
	food_bar.show_percentage = false
	food_bar.custom_minimum_size = Vector2(0, 12)
	_style_progress_green(food_bar)
	selected_box.add_child(food_bar)

	# unit training
	var train_header := Label.new()
	train_header.add_theme_font_size_override("font_size", 11)
	train_header.add_theme_color_override("font_color", TEXT_DIM)
	train_header.text = "TRAIN   (bank: %d)" % p.prod_bank
	train_header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	selected_box.add_child(train_header)

	for key in Data.units:
		var def = Data.units[key]
		var b = _make_button("%s  ·  %d  (P%d)" % [def.name, def.cost, def.power], 320, 30, PANEL_ALT, TEXT_MAIN)
		var owned = Game.available_techs(p)
		var tech_ok = def.req == "" or p.techs.has(def.req)
		var affordable = p.prod_bank >= def.cost
		b.disabled = not (tech_ok and affordable)
		if not tech_ok:
			b.text = "%s  ·  %d  (needs %s)" % [def.name, def.cost, def.req]
		b.tooltip_text = def.desc
		var unit_type_key = key
		var city_ref = city
		b.pressed.connect(func(): _on_train_pressed(city_ref, unit_type_key))
		selected_box.add_child(b)

func _build_tile_panel(sel: Dictionary) -> void:
	var q = sel.get("q", 0)
	var r = sel.get("r", 0)
	var tile = Game.tiles.get(Vector2i(q, r))
	if tile == null:
		var l = Label.new()
		l.text = "Out of bounds"
		selected_box.add_child(l)
		return
	var terrain_name = Data.terrain(tile.terrain).name
	var owner_name = "Neutral"
	if tile.owner >= 0 and tile.owner < Game.players.size():
		owner_name = Game.players[tile.owner].name
	var header = Label.new()
	header.add_theme_font_size_override("font_size", 18)
	header.add_theme_color_override("font_color", TEXT_MAIN)
	header.text = "%s" % terrain_name
	header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	selected_box.add_child(header)
	var info = Label.new()
	info.add_theme_font_size_override("font_size", 14)
	info.add_theme_color_override("font_color", TEXT_DIM)
	var movc = Data.terrain(tile.terrain).move_cost
	var mov_text = "Impassable" if movc < 0 else "%d" % movc
	var owner_color = Game.players[tile.owner].color if tile.owner >= 0 and tile.owner < Game.players.size() else TEXT_DIM
	info.text = "Owner: %s\nDefense: +%d  •  Move cost: %s" % [owner_name, Data.terrain(tile.terrain).defense, mov_text]
	info.mouse_filter = Control.MOUSE_FILTER_IGNORE
	selected_box.add_child(info)
	# find city/unit on the tile
	var city = Game.city_at(q, r)
	var unit = Game.unit_at(q, r)
	if city != null:
		var c_label = Label.new()
		c_label.add_theme_font_size_override("font_size", 14)
		c_label.add_theme_color_override("font_color", Game.players[city.player].color)
		c_label.text = "⚔ %s (pop %d, HP %d)" % [city.name, city.pop, city.hp]
		c_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		selected_box.add_child(c_label)
	if unit != null:
		var u_label = Label.new()
		var def = Data.unit(unit.type)
		u_label.add_theme_font_size_override("font_size", 14)
		u_label.add_theme_color_override("font_color", Game.players[unit.player].color)
		u_label.text = "🛡 %s  HP %d/%d  (P%d)" % [def.name, unit.hp, unit.max_hp, Game.unit_power(Game.players[unit.player], unit.type)]
		u_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		selected_box.add_child(u_label)
	if Game.founding_mode:
		var reason = Game.founding_reason(Game.current_player(), Vector2i(q, r))
		var hint := Label.new()
		hint.add_theme_font_size_override("font_size", 12)
		hint.add_theme_color_override("font_color", GOOD if reason == "" else BAD)
		hint.text = "Found city here ✓" if reason == "" else "Cannot found: %s" % reason
		hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
		selected_box.add_child(hint)

func _style_progress_gold(bar: ProgressBar) -> void:
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.12, 0.14, 0.18)
	bg.set_corner_radius_all(4)
	bg.set_content_margin_all(1)
	bar.add_theme_stylebox_override("background", bg)
	var fg := StyleBoxFlat.new()
	fg.bg_color = GOLD
	fg.set_corner_radius_all(4)
	bar.add_theme_stylebox_override("fill", fg)

func _style_progress_green(bar: ProgressBar) -> void:
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.10, 0.11, 0.14)
	bg.set_corner_radius_all(6)
	bar.add_theme_stylebox_override("background", bg)
	var fg := StyleBoxFlat.new()
	fg.bg_color = Color(0.35, 0.80, 0.42)
	fg.set_corner_radius_all(6)
	bar.add_theme_stylebox_override("fill", fg)

# ---------------- techs ----------------
func _refresh_techs() -> void:
	if tech_graph == null:
		return
	var player := Game.current_player()
	tech_graph.refresh(Data.techs, player)
	_refresh_tech_toggle()
	_refresh_current_tech_panel(player)

func _refresh_current_tech_panel(player: Dictionary) -> void:
	if current_tech_panel == null:
		return
	var tech = Data.tech(player.current_tech)
	if Game.game_over or tech.is_empty():
		current_tech_panel.visible = false
		tooltip_tech_name = ""
		_hide_tooltip()
		return
	current_tech_panel.visible = true
	var stored: int = min(int(player.science_stored), int(tech.cost))
	current_tech_label.text = "%s  %d/%d" % [tech.name, stored, tech.cost]
	current_tech_bar.min_value = 0
	current_tech_bar.max_value = tech.cost
	current_tech_bar.value = stored
	if tooltip_tech_name == str(tech.name):
		tooltip_label.text = _tech_benefit_text(tech)
	else:
		_hide_tooltip()

# ---------------- callbacks ----------------
func _on_toolbar_entered() -> void:
	if tooltip_tech_name == "":
		_hide_tooltip()

func _on_current_tech_panel_entered() -> void:
	var p := Game.current_player()
	var tech = Data.tech(p.current_tech)
	if tech.is_empty():
		_hide_tooltip()
		return
	tooltip_tech_name = str(tech.name)
	_show_tech_benefits_tooltip(tech)

func _tech_benefit_text(tech: Dictionary) -> String:
	var lines := ["[color=#ffd27a]%s[/color]" % tech.name]
	var desc := String(tech.get("desc", ""))
	if desc != "":
		lines.append(desc)
	return "\n".join(lines)

func _show_tech_benefits_tooltip(tech: Dictionary) -> void:
	tooltip_label.text = _tech_benefit_text(tech)
	tooltip_panel.visible = true
	_position_tooltip_below(current_tech_panel.get_global_rect())

func _position_tooltip_below(rect: Rect2) -> void:
	var vp := get_viewport_rect().size
	var sz := tooltip_panel.get_combined_minimum_size()
	var x: float = clamp(rect.position.x, 8.0, max(8.0, vp.x - sz.x - 8.0))
	var y: float = clamp(rect.position.y + rect.size.y + 6.0, 8.0, max(8.0, vp.y - sz.y - 8.0))
	tooltip_panel.position = Vector2(x, y)

func _on_state_changed() -> void:
	_refresh_all()

func _on_tile_clicked(coords: Vector2i) -> void:
	if Game.game_over or Game.ui_locked:
		return
	var player = Game.current_player()
	if not player.is_human:
		return

	# founding mode
	if Game.founding_mode:
		if Game.found_city(player, coords):
			Game.founding_mode = false
			Game.selection = {}
			Game.state_changed.emit()
		else:
			Game.state_changed.emit()
		return

	var sel = Game.selection
	var sel_unit = null
	if sel.get("kind") == "unit" and sel.get("player") == player.id:
		sel_unit = Game.unit_by_id(sel.get("id", -1))
	# attack after move
	if sel_unit != null:
		var target_unit = Game.unit_at(coords.x, coords.y)
		if target_unit != null and target_unit.player != player.id:
			if Game.attack_unit(sel_unit, target_unit):
				_refresh_all()
				return
		var target_city = Game.city_at(coords.x, coords.y)
		if target_city != null and target_city.player != player.id:
			if Game.attack_city(sel_unit, target_city):
				_refresh_all()
				return
		var reach = Game.reachable_tiles(sel_unit)
		if reach.has(coords):
			Game.move_unit(sel_unit, coords)
			Game.selection = {"kind": "unit", "id": sel_unit.id, "player": player.id, "q": coords.x, "r": coords.y}
			Game.state_changed.emit()
			return
		# move plan: head to selected tile over multiple turns
		var dest_occupied := Game.unit_at(coords.x, coords.y) != null or Game.city_at(coords.x, coords.y) != null
		if not dest_occupied:
			if coords == Vector2i(sel_unit.q, sel_unit.r):
				Game.clear_move_target(sel_unit)
			else:
				Game.set_move_target(sel_unit, coords)
				Game.walk_unit_toward_target(sel_unit)
			Game.selection = {"kind": "unit", "id": sel_unit.id, "player": player.id, "q": sel_unit.q, "r": sel_unit.r}
			Game.state_changed.emit()
			return
	# reselect
	var my_unit = Game.unit_at(coords.x, coords.y)
	var my_city = Game.city_at(coords.x, coords.y)
	if my_unit != null and my_unit.player == player.id:
		Game.selection = {"kind": "unit", "id": my_unit.id, "player": player.id, "q": coords.x, "r": coords.y}
	elif my_city != null and my_city.player == player.id:
		Game.selection = {"kind": "city", "id": my_city.id, "player": player.id, "q": coords.x, "r": coords.y}
	else:
		Game.selection = {"kind": "tile", "q": coords.x, "r": coords.y}
	Game.state_changed.emit()

func _on_end_turn_pressed() -> void:
	if Game.game_over or Game.ui_locked:
		return
	if not Game.current_player().is_human:
		return
	Game.human_end_turn()

func _on_founding_toggled() -> void:
	Game.toggle_founding_mode()

func _on_exit_pressed() -> void:
	get_tree().quit()

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ENTER or event.keycode == KEY_KP_ENTER:
			_on_end_turn_pressed()

func _on_restart_pressed() -> void:
	_hide_tooltip()
	Game.init_game()
	Game.selection = {}
	map_view._fit_to_screen()
	Game.state_changed.emit()

func _on_train_pressed(city: Dictionary, unit_type: String) -> void:
	Game.train_unit(city, unit_type)
	Game.state_changed.emit()

func _on_tech_pressed(tech_name: String) -> void:
	var p = Game.current_player()
	if Game.game_over or not p.is_human:
		return
	var avail = Game.available_techs(p)
	var found := false
	for t in avail:
		if t["name"] == tech_name:
			found = true
			break
	if found:
		p.current_tech = tech_name
		Game.state_changed.emit()

func _on_tech_toggle_pressed() -> void:
	tech_window.visible = not tech_window.visible
	_refresh_tech_toggle()

func _on_tech_window_closed() -> void:
	tech_window.visible = false
	_refresh_tech_toggle()

func _refresh_tech_toggle() -> void:
	if tech_toggle_button == null or tech_window == null:
		return
	var open := tech_window.visible
	tech_toggle_button.text = "Tech ✕" if open else "Tech"
	tech_toggle_button.add_theme_color_override("font_color", Color(0.10, 0.07, 0.03) if open else TEXT_MAIN)
	var normal_style := StyleBoxFlat.new()
	normal_style.bg_color = GOLD if open else PANEL_ALT
	tech_toggle_button.add_theme_stylebox_override("normal", normal_style)

func _on_save_pressed() -> void:
	if Game.ui_locked:
		_show_error("Turn in progress — wait for the current turn to finish.")
		return
	save_dialog.popup_centered()

func _on_save_file_selected(path: String) -> void:
	if not Game.save_to_file(path):
		_show_error("Could not save to:\n%s" % path)

func _on_open_pressed() -> void:
	if Game.ui_locked:
		_show_error("Turn in progress — wait for the current turn to finish.")
		return
	open_dialog.popup_centered()

func _on_open_file_selected(path: String) -> void:
	if Game.load_from_file(path):
		map_view._fit_to_screen()
	else:
		_show_error("Could not load save file:\n%s" % path)

func _show_error(text: String) -> void:
	error_dialog.dialog_text = text
	error_dialog.popup_centered()
