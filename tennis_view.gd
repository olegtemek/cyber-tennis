extends Node2D

const Match = preload("res://tennis_match.gd")

const FOX_BASE := preload("res://assets/sprites/fox_base.png")
const FOX_SHIRT := preload("res://assets/sprites/fox_shirt.png")
const FOX_BAND := preload("res://assets/sprites/fox_band.png")
const BALL := preload("res://assets/sprites/ball.png")
const HIT := preload("res://assets/sprites/hit.png")
const DUST := preload("res://assets/sprites/dust.png")
const STADIUM := preload("res://assets/sprites/stadium.png")
const GRASS := preload("res://assets/sprites/court_texture.png")

const INK := Color("#2a201d")
const PANEL := Color("#3b2f2a")
const LINE := Color("#6b5444")
const TEXT := Color("#f3e6c8")
const MUTED := Color("#c9b594")
const FAINT := Color("#927c63")
const OUTLINE := Color("#1c1614")
const CREAM := Color("#f3e6c8")
const WOOD := Color("#9a6b43")
const MINT := Color("#76f4cd")
const BLUE := Color("#5b8def")
const YELLOW := Color("#ffe04a")
const ICE := Color("#a2e8ff")

# Rows of the fox atlas, see tools/build_sprites.gd.
const ROW_IDLE := 0
const ROW_RUN := 1
const ROW_SWING := 2
const ROW_SERVE := 3
const ROW_ROLL := 4
const ROW_HOLD := 5
const ROW_RUN_HOLD := 6
const ROW_TOSS := 7
const ROW_COUNT := 8
const FOX_CELL := 256
const FOX_FEET := Vector2(128, 236)
# Pixels inside a fox cell: the open hand at release and the racket at serve contact.
const TOSS_HAND_BACK := Vector2(68, 38)
const TOSS_HAND_FRONT := Vector2(71, 46)
const SERVE_RACKET_BACK := Vector2(165, 32)
const SERVE_RACKET_FRONT := Vector2(163, 28)
const TOSS_ARC := 75.0
const NEAR_SCALE := 0.285
const FAR_SCALE := 0.235
const BALL_SCALE := 0.17
const EFFECT_FPS := 16.0
# When each frame ends. A hit is only known at contact, so swings start on the contact frame.
const TOSS_TIMES := [0.07, Match.TOSS_RELEASE, 0.23, 0.31, 0.38, Match.TOSS_DURATION]
const ACTION_TIMES := {
	ROW_SWING: [0.08, 0.14, 0.20, 0.27],
	ROW_SERVE: [0.10, 0.19, 0.27],
	ROW_ROLL: [0.03, 0.07, 0.12, 0.18, 0.25, 0.31],
}
const ARENA := Rect2(22, 92, 916, 440)
const COURT_CENTER := Vector2(480, 326)
class Pose:
	var action := -1
	var action_time := 0.0
	var clock := 0.0
	var flipped := false
	var last_swing := 0.0
	var last_dash := 0.0

class Effect:
	var sheet: Texture2D
	var ground := Vector2.ZERO
	var height := 0.0
	var size := 1.0
	var tint := Color.WHITE
	var time := 0.0

const MATCH_FRAMING := Transform2D(Vector2(1.12, 0), Vector2(0, 1.04), Vector2(-57.6, -21))
const TITLE_COURT := Transform2D(Vector2(0.75, 0), Vector2(0, 0.92), Vector2(310, 13))
const SLOW_ZOOM := 0.07
const ZOOM_IN_TIME := 0.12
const ZOOM_OUT_TIME := 0.20
const SOLO_BUTTON := Rect2(56, 285, 302, 52)
const NETWORK_BUTTON := Rect2(56, 347, 302, 47)
const SETTINGS_BUTTON := Rect2(56, 404, 302, 47)
const TITLE_SOUND_BUTTON := Rect2(862, 65, 39, 37)
const PAUSE_BUTTON := Rect2(887, 30, 45, 38)
const SOUND_BUTTON := Rect2(834, 30, 45, 38)
const RESUME_BUTTON := Rect2(350, 305, 260, 39)
const RESET_BUTTON := Rect2(350, 352, 260, 36)
const HOME_BUTTON := Rect2(350, 396, 260, 36)

var _display := SystemFont.new()
var _regular := SystemFont.new()
var _mono := SystemFont.new()
var _zoom_progress := 0.0
var _camera_focus := COURT_CENTER
var _court_transform := MATCH_FRAMING
var _menu_selection := 0
var _menu_time := 0.0
var _framing := Transform2D.IDENTITY
var _poses: Array[Pose] = []
var _effects: Array[Effect] = []
var _last_impact := 0.0

@onready var game: Match = get_parent()


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
	_display.font_names = ["Avenir Next", "Arial", "DejaVu Sans"]
	_display.font_weight = 800
	_regular.font_names = ["Arial", "Liberation Sans", "DejaVu Sans"]
	_regular.font_weight = 600
	_mono.font_names = ["Menlo", "Consolas", "DejaVu Sans Mono"]
	_mono.font_weight = 700


func _process(delta: float) -> void:
	if game.in_menu:
		_menu_time += delta
		_zoom_progress = 0.0
		_camera_focus = COURT_CENTER
		_court_transform = MATCH_FRAMING
		_poses.clear()
		_effects.clear()
	elif not game.paused:
		_update_camera(delta)
		_update_poses(delta)
		_update_effects(delta)
	queue_redraw()


func _update_camera(delta: float) -> void:
	if game.slow_left > 0.0:
		var runner := MATCH_FRAMING * (_project(game.players[game.slow_player].feet) - Vector2(0, 16))
		var incoming := MATCH_FRAMING * _ball_screen(game.ball, game.ball_height)
		var focus := runner.lerp(incoming, 0.56)
		_camera_focus = _camera_focus.lerp(focus, 1.0 - exp(-delta * 18.0))
		_zoom_progress = move_toward(_zoom_progress, 1.0, delta / ZOOM_IN_TIME)
	else:
		_zoom_progress = move_toward(_zoom_progress, 0.0, delta / ZOOM_OUT_TIME)
		if _zoom_progress == 0.0:
			_camera_focus = COURT_CENTER

	var zoom := 1.0 + SLOW_ZOOM * smoothstep(0.0, 1.0, _zoom_progress)
	var offset := _camera_focus * (1.0 - zoom)
	var court_bottom := (MATCH_FRAMING * _project(Vector2(0, Match.APRON_END + 10.0))).y
	offset.y = minf(offset.y, ARENA.end.y - 2.0 - court_bottom * zoom)
	_court_transform = Transform2D(Vector2(zoom, 0), Vector2(0, zoom), offset) * MATCH_FRAMING


func menu_key(key: int, action: StringName) -> void:
	if action == &"confirm" or action == &"drive":
		_activate_menu_item()
	elif action == &"move_up" or (action == &"" and key == KEY_UP):
		_menu_selection = posmod(_menu_selection - 1, 3)
	elif action == &"move_down" or (action == &"" and key in [KEY_DOWN, KEY_TAB]):
		_menu_selection = posmod(_menu_selection + 1, 3)


func _activate_menu_item() -> void:
	match _menu_selection:
		0: game.start_solo()
		1: game.lobby.toggle_panel()
		2: game.settings_panel.open(game.settings)


func click(at: Vector2) -> void:
	if game.in_menu:
		if SOLO_BUTTON.has_point(at):
			_menu_selection = 0
			_activate_menu_item()
		elif NETWORK_BUTTON.has_point(at):
			_menu_selection = 1
			_activate_menu_item()
		elif SETTINGS_BUTTON.has_point(at):
			_menu_selection = 2
			_activate_menu_item()
		elif TITLE_SOUND_BUTTON.has_point(at):
			game.toggle_sound()
		return
	if game.paused or game.phase == Match.Phase.FINISHED:
		if RESUME_BUTTON.has_point(at):
			game.primary_action()
		elif RESET_BUTTON.has_point(at) and game.paused:
			game.reset_match()
		elif HOME_BUTTON.has_point(at):
			game.return_to_menu()
		return
	if SOUND_BUTTON.has_point(at):
		game.toggle_sound()
	elif PAUSE_BUTTON.has_point(at):
		game.toggle_pause()


func _draw() -> void:
	if not is_instance_valid(game):
		return
	draw_rect(Rect2(0, 0, 960, 600), INK)
	if game.in_menu:
		_draw_title_screen()
		return
	_draw_match_header()
	_draw_arena()
	_draw_match_meters()
	if game.point_banner_left > 0.0 and game.phase != Match.Phase.FINISHED:
		_draw_point_banner()
	if game.paused or game.phase == Match.Phase.FINISHED:
		_draw_overlay()


func _box(box: Rect2, fill: Color, border: Color = LINE) -> void:
	draw_rect(box, fill)
	draw_rect(box, border, false)


func _pixel(x: float, y: float, w: float, h: float, tone: Color) -> void:
	draw_rect(Rect2(roundf(x), roundf(y), w, h), tone)


func _text(value: String, at: Vector2, size: int, tone: Color = TEXT, font: Font = null) -> void:
	draw_string(_regular if font == null else font, at.round(), value, HORIZONTAL_ALIGNMENT_LEFT, -1, size, tone)


func _center(value: String, at: Vector2, size: int, tone: Color = TEXT, font: Font = null) -> void:
	var face := _regular if font == null else font
	var width := face.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	_text(value, at - Vector2(width * 0.5, 0), size, tone, face)


func _rule(a: Vector2, b: Vector2, tone: Color, thickness: float = 1.0) -> void:
	draw_line(a.round(), b.round(), tone, thickness)


func _key(value: String, at: Vector2, width: float, tone: Color = MUTED) -> void:
	var box := Rect2(at, Vector2(width, 21))
	_box(box, PANEL.lightened(0.06))
	_pixel(at.x + 1, at.y + 19, width - 2, 1, OUTLINE)
	draw_string(_mono, at + Vector2(4, 15), value, HORIZONTAL_ALIGNMENT_CENTER, width - 8.0, 11, tone)


func _key_width(value: String, max_width: float) -> float:
	return clampf(ceilf(_mono.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x) + 13.0, 27.0, max_width)


func _team(team: int) -> Color:
	return MINT if team == 0 else BLUE


func _draw_title_screen() -> void:
	_draw_title_court()
	_draw_logo(Vector2(56, 75))
	_text("CYBER", Vector2(51, 183), 77, TEXT, _display)
	_text("TENNIS", Vector2(51, 255), 77, MINT, _display)
	_menu_button(SOLO_BUTTON, "ИГРАТЬ С БОТОМ", _menu_selection == 0)
	_menu_button(NETWORK_BUTTON, "СЕТЕВАЯ ИГРА", _menu_selection == 1)
	_menu_button(SETTINGS_BUTTON, "НАСТРОЙКИ", _menu_selection == 2)
	_text("МАТЧ ДО 7 ОЧКОВ · ПРЕИМУЩЕСТВО В 2", Vector2(56, 478), 11, MUTED, _mono)
	_text("ТОЧНЫЙ УДАР +%d  /  ЗАМЕДЛЕНИЕ −%d" % [Match.STAMINA_GAIN, Match.SLOW_COST],
		Vector2(56, 500), 11, MUTED, _mono)

	_rule(Vector2(56, 526), Vector2(908, 526), LINE)
	var movement := PackedStringArray()
	for action: StringName in [&"move_up", &"move_left", &"move_down", &"move_right"]:
		movement.append(game.settings.key_label(action))
	_control_hint("/".join(movement), "Движение и прицел", Vector2(56, 549), 128)
	_control_hint(game.settings.key_label(&"drive"), "Подача и удар", Vector2(322, 549), 80)
	_control_hint(game.settings.key_label(&"slice"), "Слайс", Vector2(506, 549), 80)
	_control_hint(game.settings.key_label(&"dash"), "Рывок", Vector2(639, 549), 78)
	_control_hint(game.settings.key_label(&"pause"), "Меню", Vector2(770, 549), 78)
	_icon_button(TITLE_SOUND_BUTTON, true)


func _draw_title_court() -> void:
	var frame := Rect2(420, 53, 494, 445)
	_grass(PackedVector2Array([
		frame.position, Vector2(frame.end.x, frame.position.y), frame.end, Vector2(frame.position.x, frame.end.y),
	]), Color(0.62, 0.64, 0.58))

	_set_framing(TITLE_COURT)
	_draw_court()
	var idle := int(_menu_time * 9.0) % 6
	var far := _project(Vector2(0, -176))
	_shadow(far, 40.0)
	_draw_fox(Vector2i(idle, ROW_IDLE), false, far, 0.34, BLUE, BLUE)
	_draw_net()
	var near := _project(Vector2(0, 172))
	_shadow(near, 48.0)
	_draw_fox(Vector2i((idle + 3) % 6, ROW_IDLE), true, near, 0.42, game.player_shirt(0, MINT), MINT)
	var travel := fmod(_menu_time * 0.63 + 0.56, 1.0)
	for i in range(8, -1, -1):
		var t := maxf(0.0, travel - i * 0.03)
		var ground := Vector2(-89, 160).lerp(Vector2(119, -161), t)
		var at := _ball_screen(ground, 8.0 + 170.0 * t * (1.0 - t))
		if i > 0:
			draw_circle(at, 3.4 - i * 0.28, Color(YELLOW, 0.6 - i * 0.06), true, -1.0, true)
		else:
			_draw_ball_sprite(at, int(_menu_time * 12.0) % 4)
	_set_framing(Transform2D.IDENTITY)
	draw_rect(frame, OUTLINE, false, 5.0)
	draw_rect(frame, WOOD, false, 2.5)


func _draw_logo(at: Vector2) -> void:
	_sprite(BALL, Rect2(0, 0, 128, 128), at + Vector2(16, 4), 0.40, Vector2(64, 64))

func _draw_match_header() -> void:
	var local := game.local_player()
	var team := game.team_of(local)
	var left_name := game.player_name(local)
	var right_name := game.player_name(1 - team)
	if game.players.size() == Match.Network.MAX_PLAYERS:
		left_name = Match.Network.team_name(team)
		right_name = Match.Network.team_name(1 - team)
	_draw_score(team, Rect2(299, 18, 168, 65), left_name)
	_draw_score(1 - team, Rect2(493, 18, 168, 65), right_name)
	_pixel(478, 44, 4, 4, FAINT)
	_pixel(478, 54, 4, 4, FAINT)
	_icon_button(SOUND_BUTTON, true)
	_icon_button(PAUSE_BUTTON, false)


func _draw_score(team: int, box: Rect2, name_text: String) -> void:
	var color := _team(team)
	var won_point := game.phase == Match.Phase.POINT and game.point_winner == team
	var fill := PANEL.lerp(color, 0.18) if won_point else PANEL
	_box(box, fill, color if won_point else LINE)
	_pixel(box.position.x + 1, box.position.y + 1, box.size.x - 2, 2, color)
	draw_string(_regular, box.position + Vector2(7, 18), name_text, HORIZONTAL_ALIGNMENT_CENTER, box.size.x - 14, 12, TEXT)
	_center(str(game.score[team]), box.get_center() + Vector2(0, 15), 29, TEXT, _mono)
	if game.team_of(game.server) == team and game.phase == Match.Phase.READY:
		_pixel(box.get_center().x - 4, box.end.y - 8, 8, 3, color)


func _draw_point_banner() -> void:
	var box := Rect2(22, 18, 264, 65)
	var accent := _team(game.point_winner)
	_box(box, INK, accent)
	var team := game.team_of(game.local_player())
	var name_text := "Очко · %s" % game.player_name(game.point_scorer)
	var text_width := box.size.x - 20
	var natural_width := _regular.get_string_size(name_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x
	var font_size := floori(16.0 * minf(1.0, text_width / maxf(1.0, natural_width)))
	draw_string(_regular, box.position + Vector2(10, 23), name_text, HORIZONTAL_ALIGNMENT_CENTER, text_width, font_size, TEXT)
	_center("%d  :  %d" % [game.score[team], game.score[1 - team]], box.get_center() + Vector2(0, 20), 20, accent, _mono)


func _project(point: Vector2) -> Vector2:
	point *= game.side(game.local_player())
	var depth := (point.y + 244.0) / 488.0
	var width_scale := lerpf(0.99, 1.47, depth)
	var y := 148.0 + 374.0 * depth * (0.81 + 0.19 * depth)
	return Vector2(480.0 + point.x * width_scale, y)


func _plane(x1: float, y1: float, x2: float, y2: float, tone: Color) -> void:
	draw_colored_polygon(PackedVector2Array([
		_project(Vector2(x1, y1)).round(), _project(Vector2(x2, y1)).round(),
		_project(Vector2(x2, y2)).round(), _project(Vector2(x1, y2)).round(),
	]), tone)


func _court_line(a: Vector2, b: Vector2, tone: Color, thickness: float = 2.0) -> void:
	_rule(_project(a), _project(b), tone, thickness)


func _set_framing(framing: Transform2D) -> void:
	_framing = framing
	draw_set_transform_matrix(framing)


# Draws a cell without the framing's uneven stretch, so round things stay round.
func _sprite(sheet: Texture2D, region: Rect2, at: Vector2, scale_factor: float, pivot: Vector2,
		tint := Color.WHITE, flipped := false) -> void:
	var zoom := scale_factor * _framing.get_scale().y
	draw_set_transform_matrix(Transform2D(
		Vector2(-zoom if flipped else zoom, 0), Vector2(0, zoom), _framing * at
	))
	draw_texture_rect_region(sheet, Rect2(-pivot, region.size), region, tint)
	draw_set_transform_matrix(_framing)


func _shadow(at: Vector2, width: float) -> void:
	var points := PackedVector2Array()
	for i in 20:
		points.append(at + Vector2.from_angle(TAU * i / 20.0) * Vector2(width * 0.5, width * 0.11))
	draw_colored_polygon(points, Color(OUTLINE, 0.34))


func _draw_arena() -> void:
	draw_texture_rect(STADIUM, ARENA, false)
	# Grass verge between the painted stands and the court.
	_grass(PackedVector2Array([
		Vector2(238, 156), Vector2(722, 156), Vector2(759, 513), Vector2(201, 513),
	]), Color(0.66, 0.68, 0.62))
	_set_framing(_court_transform)
	_draw_court()
	_draw_landing()
	var local := game.local_player()
	var near_ball := game.ball.y * game.side(local) >= 0.0
	_draw_side_players(1 - game.team_of(local))
	_draw_effects(false)
	if not near_ball:
		_draw_ball()

	_draw_net()
	_draw_side_players(game.team_of(local))
	_draw_effects(true)
	if near_ball:
		_draw_ball()
	_set_framing(Transform2D.IDENTITY)
	draw_rect(ARENA, LINE, false, 2.0)

	if _zoom_progress > 0.0:
		_draw_slow_vignette()


func _draw_side_players(team: int) -> void:
	var indices: Array[int] = []
	for i in range(team, game.players.size(), 2):
		indices.append(i)
	var facing := game.side(game.local_player())
	indices.sort_custom(func(a: int, b: int) -> bool:
		return game.players[a].feet.y * facing < game.players[b].feet.y * facing
	)
	for i in indices:
		_draw_player(i)


func _draw_slow_vignette() -> void:
	var inner := ARENA
	for i in range(8):
		var falloff := 1.0 - float(i) / 8.0
		var shade := Color(INK, 0.34 * _zoom_progress * falloff * falloff)
		_pixel(inner.position.x + i * 21, inner.position.y, 21, inner.size.y, shade)
		_pixel(inner.end.x - (i + 1) * 21, inner.position.y, 21, inner.size.y, shade)
		_pixel(inner.position.x, inner.position.y + i * 7, inner.size.x, 7, shade)
		_pixel(inner.position.x, inner.end.y - (i + 1) * 7, inner.size.x, 7, shade)


func _grass(points: PackedVector2Array, tone: Color) -> void:
	var uvs := PackedVector2Array()
	for point in points:
		uvs.append(point / 256.0)
	draw_colored_polygon(points, tone, uvs, GRASS)


func _court_quad(half_width: float, from_y: float, to_y: float) -> PackedVector2Array:
	return PackedVector2Array([
		_project(Vector2(-half_width, from_y)), _project(Vector2(half_width, from_y)),
		_project(Vector2(half_width, to_y)), _project(Vector2(-half_width, to_y)),
	])


func _draw_court() -> void:
	var wing := Match.APRON_HALF_WIDTH
	var end := Match.APRON_END
	var edge := Match.COURT_HALF_WIDTH
	var base := Match.BASELINE
	_grass(_court_quad(wing, -end, end), Color(0.80, 0.83, 0.77))
	_grass(_court_quad(edge, -base, base), Color.WHITE)
	# Mown stripes.
	for i in range(0, 12, 2):
		var depth := -base + i * (base * 2.0 / 12.0)
		_plane(-edge, depth, edge, depth + base * 2.0 / 12.0, Color(CREAM, 0.055))

	for mark in [-1, 1]:
		var x: float = mark * edge
		var y: float = mark * base
		_court_line(Vector2(x, -base), Vector2(x, base), CREAM)
		_court_line(Vector2(-edge, y), Vector2(edge, y), CREAM)
		_court_line(Vector2(-edge, y * 0.57), Vector2(edge, y * 0.57), CREAM)
		_court_line(Vector2(0, y), Vector2(0, y - mark * 7), CREAM)
		# Corner marks show which side belongs to which team.
		var team_color := _team(0 if mark > 0 else 1)
		for corner in [-1, 1]:
			var mark_x: float = corner * (wing - 8.0)
			var mark_y: float = mark * (end - 8.0)
			_court_line(Vector2(mark_x, mark_y), Vector2(mark_x - corner * 23.0, mark_y), team_color)
			_court_line(Vector2(mark_x, mark_y), Vector2(mark_x, mark_y - mark * 12.0), team_color)
	_court_line(Vector2(0, -base * 0.57), Vector2(0, base * 0.57), CREAM)


func _draw_net() -> void:
	var facing := game.side(game.local_player())
	var left := _project(Vector2(-166 * facing, 0)).round()
	var right := _project(Vector2(166 * facing, 0)).round()
	var top := left.y - 17
	var width := right.x - left.x
	draw_rect(Rect2(left.x, left.y, width, 4), Color(OUTLINE, 0.25))
	draw_rect(Rect2(left.x, top, width, 17), Color(OUTLINE, 0.36))
	for x in range(int(left.x) + 6, int(right.x), 6):
		draw_line(Vector2(x, top + 3), Vector2(x, left.y), Color(CREAM, 0.42), 0.8, true)
	for y in range(int(top) + 6, int(left.y), 5):
		draw_line(Vector2(left.x, y), Vector2(right.x, y), Color(CREAM, 0.42), 0.8, true)
	draw_rect(Rect2(left.x, top - 2, width, 5), OUTLINE)
	draw_rect(Rect2(left.x, top - 1, width, 3), CREAM)
	for post in [left, right]:
		draw_rect(Rect2(post.x - 4, post.y - 23, 8, 27), OUTLINE)
		draw_rect(Rect2(post.x - 2.5, post.y - 22, 5, 25), WOOD)
		draw_circle(post - Vector2(0, 24), 4.6, OUTLINE, true, -1.0, true)
		draw_circle(post - Vector2(0, 24), 3.2, CREAM, true, -1.0, true)


func _draw_landing() -> void:
	if game.phase == Match.Phase.RALLY and game.bounce_count == 0:
		var at := _project(game.shot_target)
		var tint := YELLOW
		tint.a = 0.80 + sin(game.world_time * 14.0) * 0.18
		_landing_brackets(at, 13, 7, tint)
		draw_circle(at, 2.6, Color(OUTLINE, tint.a), true, -1.0, true)
		draw_circle(at, 1.6, tint, true, -1.0, true)
	if game.impact_time > 0.0:
		var pos := _project(game.impact_pos)
		var progress := 1.0 - game.impact_time / 0.26
		_landing_brackets(pos, 10 + progress * 13, 5 + progress * 7, Color(YELLOW, 1.0 - progress))


func _landing_brackets(at: Vector2, half_width: float, half_height: float, tint: Color) -> void:
	# The ink pass underneath keeps the marks readable on grass.
	for ink in [true, false]:
		var tone := Color(OUTLINE, tint.a * 0.85) if ink else tint
		var thickness := 3.6 if ink else 1.8
		for x_side in [-1, 1]:
			for y_side in [-1, 1]:
				var corner := at + Vector2(x_side * half_width, y_side * half_height)
				draw_polyline(PackedVector2Array([
					corner - Vector2(x_side * 5, 0), corner, corner - Vector2(0, y_side * 3),
				]), tone, thickness, true)


func _ball_screen(ground: Vector2, elevation: float) -> Vector2:
	return _project(ground) - Vector2(0, elevation * 0.85)


func _draw_ball_sprite(at: Vector2, frame: int, tint := Color.WHITE) -> void:
	_sprite(BALL, Rect2(frame * 128, 0, 128, 128), at, BALL_SCALE, Vector2(64, 64), tint)


func _draw_ball() -> void:
	if game.phase == Match.Phase.POINT and (absf(game.ball.x) > 190.0 or absf(game.ball.y) > 235.0):
		return
	if game.phase == Match.Phase.READY:
		_draw_tossed_ball()
		return
	var slow := game.slow_left > 0.0
	var tone := ICE if slow else YELLOW
	_shadow(_project(game.ball), 12.0)
	if game.phase == Match.Phase.RALLY:
		for i in game.trail.size():
			var sample: Vector3 = game.trail[i]
			var trail_at := _ball_screen(Vector2(sample.x, sample.y), sample.z)
			var strength := float(i + 1) / float(game.trail.size())
			draw_circle(trail_at, 1.2 + strength * 2.0, Color(tone, 0.15 + strength * 0.45), true, -1.0, true)

	var at := _ball_screen(game.ball, game.ball_height)
	if slow:
		var extent := 9.0 + 9.0 * game.slow_left / Match.SLOW_DURATION
		_landing_brackets(at, extent, extent, Color(ICE, 0.9))
	var frame := int(game.world_time * 16.0) % 4 if game.phase == Match.Phase.RALLY else 0
	_draw_ball_sprite(at, frame, Color("#c8f1ff") if slow else Color.WHITE)


# Until it is released the ball is part of the fox sprite, so the flight has to start
# from the hand drawn in the toss frame and end on the racket of the serve frame.
func _draw_tossed_ball() -> void:
	if game.serve_toss < Match.TOSS_RELEASE:
		return
	var near := game.side(game.server) == game.side(game.local_player())
	var hand: Vector2 = TOSS_HAND_BACK if near else TOSS_HAND_FRONT
	var racket: Vector2 = SERVE_RACKET_BACK if near else SERVE_RACKET_FRONT
	var t := clampf(inverse_lerp(Match.TOSS_RELEASE, Match.TOSS_DURATION, game.serve_toss), 0.0, 1.0)
	var offset := hand.lerp(racket, t) - FOX_FEET - Vector2(0, TOSS_ARC * 4.0 * t * (1.0 - t))
	offset *= NEAR_SCALE if near else FAR_SCALE
	if not near:
		offset.x = -offset.x
	_shadow(_project(game.ball), 12.0)
	_draw_ball_sprite(_project(game.players[game.server].feet) + offset, int(game.serve_toss * 16.0) % 4)


func _draw_player(player_index: int) -> void:
	var player := game.players[player_index]
	var pose := _pose(player_index)
	var at := _project(player.feet)
	var team := game.team_of(player_index)
	var color := _team(team)
	var near := team == game.team_of(game.local_player())
	var size := NEAR_SCALE if near else FAR_SCALE
	var focused := game.is_receiving(player_index) and game.slow_left > 0.0

	_shadow(at, 118.0 * size)
	if game.can_contact(player_index):
		_landing_brackets(at, 18, 7, YELLOW if game.perfect_contact(player_index) else color)
	elif focused:
		_landing_brackets(at, 18, 7, Color(ICE, 0.75))
	elif game.phase == Match.Phase.READY and game.server == player_index:
		_landing_brackets(at, 17, 6, Color(color, 0.66 + sin(game.world_time * 7.0) * 0.25))

	var cell := _pose_cell(player_index)
	if focused and player.dash_left > 0.0:
		var traveled := (Match.DASH_DURATION - player.dash_left) * Match.DASH_SPEED
		for i in range(3, 0, -1):
			var distance := i * 16.0
			if distance <= traveled:
				var mark := _project(player.feet - player.dash_direction * distance)
				_draw_fox_layer(FOX_BASE, cell, near, mark, size, Color(ICE, 0.55 - i * 0.13), pose.flipped)
	_draw_fox(cell, near, at, size, game.player_shirt(player_index, color), color, pose.flipped)

	if game.players.size() == Match.Network.MAX_PLAYERS:
		var nickname := game.player_name(player_index)
		var width := minf(140.0, _regular.get_string_size(nickname, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x + 12.0)
		var label_box := Rect2(at.x - width * 0.5, at.y - size * 192.0 - 19.0, width, 16)
		_box(label_box, Color(INK, 0.87), color)
		draw_string(_regular, label_box.position + Vector2(4, 12), nickname, HORIZONTAL_ALIGNMENT_CENTER, width - 8, 11, TEXT)


# cell is (frame, animation row); back and front views share the same row order.
func _draw_fox(cell: Vector2i, from_behind: bool, at: Vector2, size: float, shirt: Color, band: Color,
		flipped := false) -> void:
	_draw_fox_layer(FOX_BASE, cell, from_behind, at, size, Color.WHITE, flipped)
	_draw_fox_layer(FOX_SHIRT, cell, from_behind, at, size, shirt, flipped)
	_draw_fox_layer(FOX_BAND, cell, from_behind, at, size, band, flipped)


func _draw_fox_layer(sheet: Texture2D, cell: Vector2i, from_behind: bool, at: Vector2, size: float,
		tint: Color, flipped: bool) -> void:
	var row := cell.y + (0 if from_behind else ROW_COUNT)
	var region := Rect2(cell.x * FOX_CELL, row * FOX_CELL, FOX_CELL, FOX_CELL)
	_sprite(sheet, region, at, size, FOX_FEET, tint, flipped)


func _pose(player_index: int) -> Pose:
	while _poses.size() < game.players.size():
		_poses.append(Pose.new())
	return _poses[player_index]


# Animation is derived from the replicated match state and never feeds back into it.
func _update_poses(delta: float) -> void:
	var facing := game.side(game.local_player())
	for i in game.players.size():
		var player := game.players[i]
		var pose := _pose(i)
		var step := delta
		if game.slow_left > 0.0:
			step *= Match.SLOW_PLAYER_SPEED if game.is_receiving(i) else Match.SLOW_WORLD_SPEED
		pose.clock += step
		pose.action_time += step

		var ball_offset := (game.ball.x - player.feet.x) * facing
		if player.swing > pose.last_swing + 0.02:
			var hit := game.shot_hitter == i and game.phase == Match.Phase.RALLY
			pose.action = ROW_SERVE if hit and game.rally_hits == 1 else ROW_SWING
			pose.action_time = 0.0
			if pose.action == ROW_SWING and absf(ball_offset) > 3.0:
				pose.flipped = ball_offset < 0.0
			if hit:
				var size := 0.27 if player.swing_perfect else 0.15
				_add_effect(HIT, game.ball, game.ball_height, size, YELLOW if player.swing_perfect else Color.WHITE, 1)
		elif player.dash_left > pose.last_dash + 0.02:
			pose.action = ROW_ROLL
			pose.action_time = 0.0
			var across := player.dash_direction.x * facing
			if absf(across) > 0.1:
				pose.flipped = across < 0.0
			_add_effect(DUST, player.feet, 0.0, 0.15)
		elif pose.action >= 0 and pose.action_time >= ACTION_TIMES[pose.action][-1]:
			pose.action = -1
		if game.phase == Match.Phase.READY:
			if pose.action != ROW_SERVE:
				pose.action = -1
			# Keep the held ball by the free hand.
			pose.flipped = game.server == i and game.side(i) != facing
		elif pose.action < 0 and _winding_up(i) and absf(ball_offset) > 6.0:
			pose.flipped = ball_offset < 0.0
		pose.last_swing = player.swing
		pose.last_dash = player.dash_left

	if game.impact_time > _last_impact + 0.05:
		_add_effect(DUST, game.impact_pos, 0.0, 0.10)
	_last_impact = game.impact_time


func _winding_up(player_index: int) -> bool:
	return game.phase == Match.Phase.RALLY and game.is_receiving(player_index) \
		and game.contact_distance(player_index) < 80.0


func _pose_cell(player_index: int) -> Vector2i:
	var player := game.players[player_index]
	var pose := _pose(player_index)
	var serving := game.phase == Match.Phase.READY and game.server == player_index
	if serving and game.serve_toss >= 0.0:
		var toss_frame := 0
		while toss_frame < TOSS_TIMES.size() - 1 and game.serve_toss >= TOSS_TIMES[toss_frame]:
			toss_frame += 1
		return Vector2i(toss_frame, ROW_TOSS)
	if pose.action >= 0:
		var times: Array = ACTION_TIMES[pose.action]
		var frame := 0
		while frame < times.size() - 1 and pose.action_time >= times[frame]:
			frame += 1
		return Vector2i(frame + 6 - times.size(), pose.action)
	var playing := game.phase == Match.Phase.RALLY or game.phase == Match.Phase.READY
	if playing and player.direction.length() > 0.18:
		return Vector2i(int(pose.clock * 16.0) % 8, ROW_RUN_HOLD if serving else ROW_RUN)
	if _winding_up(player_index):
		return Vector2i(1 if game.contact_distance(player_index) < 50.0 else 0, ROW_SWING)
	return Vector2i(int(pose.clock * 9.0) % 6, ROW_HOLD if serving else ROW_IDLE)


func _add_effect(sheet: Texture2D, ground: Vector2, height: float, size: float,
		tint := Color.WHITE, first_frame := 0) -> void:
	var effect := Effect.new()
	effect.sheet = sheet
	effect.ground = ground
	effect.height = height
	effect.size = size
	effect.tint = tint
	effect.time = first_frame / EFFECT_FPS
	_effects.append(effect)


func _update_effects(delta: float) -> void:
	for effect in _effects:
		effect.time += delta
	_effects = _effects.filter(func(effect: Effect) -> bool: return effect.time * EFFECT_FPS < 6.0)


func _draw_effects(near: bool) -> void:
	var facing := game.side(game.local_player())
	for effect in _effects:
		if (effect.ground.y * facing >= 0.0) != near:
			continue
		var frame := mini(int(effect.time * EFFECT_FPS), 5)
		var pivot := FOX_FEET if effect.sheet == DUST else Vector2(128, 128)
		_sprite(effect.sheet, Rect2(frame * 256, 0, 256, 256), _ball_screen(effect.ground, effect.height),
			effect.size, pivot, effect.tint)


func _control_hint(key: String, hint: String, at: Vector2, max_width: float) -> void:
	var width := _key_width(key, max_width)
	_key(key, at, width, TEXT)
	_text(hint, at + Vector2(width + 8, 15), 12, MUTED)


func _menu_button(box: Rect2, label: String, selected: bool) -> void:
	var active := selected or box.has_point(get_global_mouse_position())
	var tone := INK if active else TEXT
	_box(box, MINT if active else PANEL, MINT if active else LINE)
	var center_y := box.get_center().y
	_pixel(box.position.x + 16, center_y - 4, 7, 7, tone if active else MINT)
	_text(label, Vector2(box.position.x + 34, center_y + 6), 16, tone, _mono)
	_rule(Vector2(box.end.x - 34, center_y), Vector2(box.end.x - 17, center_y), tone, 2)
	_rule(Vector2(box.end.x - 23, center_y - 6), Vector2(box.end.x - 17, center_y), tone, 2)
	_rule(Vector2(box.end.x - 17, center_y), Vector2(box.end.x - 23, center_y + 6), tone, 2)


func _icon_button(box: Rect2, speaker: bool) -> void:
	var hover := box.has_point(get_global_mouse_position())
	_box(box, PANEL.lightened(0.10) if hover else PANEL, MINT.darkened(0.4) if hover else LINE)
	var at := box.get_center()
	var tone := TEXT if hover else MUTED
	if speaker:
		_pixel(at.x - 9, at.y - 3, 4, 6, tone)
		_pixel(at.x - 5, at.y - 6, 4, 12, tone)
		if game.sound_enabled:
			_pixel(at.x + 2, at.y - 3, 2, 6, tone)
			_pixel(at.x + 6, at.y - 5, 2, 10, tone)
		else:
			_rule(at + Vector2(1, -4), at + Vector2(7, 4), tone)
			_rule(at + Vector2(7, -4), at + Vector2(1, 4), tone)
	else:
		_pixel(at.x - 6, at.y - 6, 4, 12, tone)
		_pixel(at.x + 2, at.y - 6, 4, 12, tone)


func _draw_match_meters() -> void:
	_rule(Vector2(22, 541), Vector2(938, 541), LINE)
	var local := game.local_player()
	if game.players.size() == Match.Network.MAX_PLAYERS:
		var team := game.team_of(local)
		var order := [local, (local + 2) % game.players.size(), 1 - team, 3 - team]
		for i in order.size():
			var player: int = order[i]
			var at := Vector2(31 + i * 228, 560)
			_text(game.player_name(player), at, 12, _team(game.team_of(player)))
			_draw_stamina(player, Rect2(at + Vector2(0, 7), Vector2(214, 18)))
	else:
		# In a netplay match only your own stamina bar is shown.
		_draw_stamina(local, Rect2(260, 555, 440, 30))


func _draw_stamina(player: int, meter: Rect2) -> void:
	var stamina := game.players[player].stamina
	var active := game.slow_left > 0.0 and game.is_receiving(player)
	var tone := ICE if active else _team(game.team_of(player))
	var segments := ceili(float(Match.STAMINA_MAX) / Match.STAMINA_GAIN)
	const GAP := 8
	var width := (meter.size.x - (segments - 1) * GAP) / segments
	if active:
		var timer_width := meter.size.x * game.slow_left / Match.SLOW_DURATION
		_pixel(meter.position.x, meter.position.y - 6, timer_width, 2, ICE)
	for i in range(segments):
		var box := Rect2(meter.position + Vector2(i * (width + GAP), 0), Vector2(width, meter.size.y))
		var charge := clampf(float(stamina - i * Match.STAMINA_GAIN) / Match.STAMINA_GAIN, 0.0, 1.0)
		var charged := charge > 0.0
		_box(box, PANEL, tone if charged else LINE)
		if charged:
			var fill_width := (width - 4) * charge
			_pixel(box.position.x + 2, box.position.y + 2, fill_width, box.size.y - 4, tone.darkened(0.17))
			_pixel(box.position.x + 2, box.position.y + 2, fill_width, 3, tone.lightened(0.32))
		else:
			_pixel(box.position.x + 2, box.end.y - 4, box.size.x - 4, 2, LINE.darkened(0.25))


func _button(box: Rect2, label: String, tone: Color, shortcut: String = "") -> void:
	var hovered := box.has_point(get_global_mouse_position())
	var fill := PANEL.lerp(tone.darkened(0.72), 0.39)
	if hovered:
		fill = fill.lightened(0.14)
	_box(box, fill, tone.darkened(0.57))
	if shortcut.is_empty():
		_center(label, box.get_center() + Vector2(0, 4), 11, tone, _mono)
	else:
		var width := _key_width(shortcut, 90.0)
		var label_width := _mono.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x
		var button_pos := box.get_center() - Vector2((width + 9 + label_width) * 0.5, 10.5)
		_key(shortcut, button_pos, width, tone)
		_text(label, button_pos + Vector2(width + 9, 15), 10, tone, _mono)


func _draw_overlay() -> void:
	draw_rect(Rect2(0, 0, 960, 600), Color(OUTLINE, 0.83))
	var box := Rect2(310, 159, 340, 297)
	var tint := MINT if game.paused else _team(game.point_winner)
	_box(box, PANEL, tint.darkened(0.42))
	_pixel(box.position.x, box.position.y, box.size.x, 3, tint)
	if game.paused:
		_center("ПАУЗА", Vector2(480, 236), 36, TEXT, _display)
		_center("%d  :  %d" % game.score, Vector2(480, 280), 26, tint, _mono)
		_button(RESUME_BUTTON, "ПРОДОЛЖИТЬ", tint, game.settings.key_label(&"pause"))
		_button(RESET_BUTTON, "НАЧАТЬ ЗАНОВО", MUTED, game.settings.key_label(&"restart"))
	else:
		var team := game.team_of(game.local_player())
		_center("ПОБЕДА" if game.point_winner == team else "ПОРАЖЕНИЕ", Vector2(480, 218), 35, TEXT, _display)
		var name_text := "Последнее очко · %s" % game.player_name(game.point_scorer)
		draw_string(_regular, Vector2(325, 246), name_text, HORIZONTAL_ALIGNMENT_CENTER, 310, 13, MUTED)
		_center("%d  :  %d" % [game.score[team], game.score[1 - team]], Vector2(480, 280), 27, tint, _mono)
		_button(RESUME_BUTTON, "НОВЫЙ МАТЧ", tint, game.settings.key_label(&"drive"))
		_center("ЛУЧШАЯ СЕРИЯ  ·  %d" % game.best_rally, Vector2(480, 376), 10, MUTED, _mono)
	_button(HOME_BUTTON, "ГЛАВНОЕ МЕНЮ", MUTED)
