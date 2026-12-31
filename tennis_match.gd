extends Node2D

enum Phase { READY, RALLY, POINT, FINISHED }
enum Shot { DRIVE, SLICE }

const Network = preload("res://tennis_network.gd")
const Settings = preload("res://tennis_settings.gd")
const COURT_HALF_WIDTH := 146.0
const BASELINE := 188.0
const APRON_HALF_WIDTH := 194.0
const APRON_END := 234.0
const MAX_PLAYER_X := 180.0
const MAX_PLAYER_Y := 221.0
const PLAYER_RADIUS := 15.0
const PLAYER_SPEED := 237.0
const HIT_REACH := 33.0
const PERFECT_REACH := 17.0
const CONTACT_HEIGHT := 43.0
const SHOT_BUFFER := 0.105
const WIN_SCORE := 7
const STAMINA_MAX := 100
const STAMINA_GAIN := 25
const SLOW_COST := 50
const SLOW_DURATION := 1.10
const SLOW_WORLD_SPEED := 0.28
const SLOW_PLAYER_SPEED := 0.86
const DASH_SPEED := 680.0
const DASH_DURATION := 0.11
const DASH_COOLDOWN := 0.60
const POINT_BANNER_DURATION := 2.3
# The server lets go of the ball at TOSS_RELEASE and strikes it at TOSS_DURATION.
const TOSS_RELEASE := 0.14
const TOSS_DURATION := 0.44
const SERVE_CONTACT_HEIGHT := 62.0

const DUEL_STATE_PROPERTIES := [
	&"phase", &"score", &"server", &"point_winner", &"point_scorer", &"point_banner_left", &"rally_hits", &"best_rally",
	&"ball", &"ball_height", &"shot_target", &"shot_hitter", &"shot_type", &"bounce_count",
	&"impact_pos", &"impact_time", &"hit_time", &"hit_label", &"trail", &"slow_left", &"slow_player", &"world_time",
	&"_start", &"_start_height", &"_bounce_velocity", &"_flight_time", &"_flight_duration",
	&"_arc", &"_bounce_duration", &"_phase_time", &"_trail_tick",
	&"serve_toss", &"_serve_kind", &"_serve_aim",
]
const PLAYER_STATE_PROPERTIES := [
	&"feet", &"direction", &"buffered_shot", &"shot_aim", &"buffer_left", &"recovery",
	&"swing", &"swing_perfect", &"stamina", &"dash_direction", &"dash_left", &"dash_cooldown",
	&"animation_time",
]

class Player:
	var feet := Vector2.ZERO
	var direction := Vector2.ZERO
	var buffered_shot := Shot.DRIVE
	var shot_aim := Vector2.ZERO
	var buffer_left := 0.0
	var recovery := 0.0
	var swing := 0.0
	var swing_perfect := false
	var stamina := 0
	var dash_direction := Vector2.ZERO
	var dash_left := 0.0
	var dash_cooldown := 0.0
	var animation_time := 0.0

	func reset(at: Vector2) -> void:
		feet = at
		direction = Vector2.ZERO
		buffer_left = 0.0
		recovery = 0.0
		swing = 0.0
		swing_perfect = false
		dash_left = 0.0
		dash_cooldown = 0.0
		animation_time = 0.0

var players: Array[Player] = [Player.new(), Player.new()]
var score := [0, 0]
var phase := Phase.READY
var in_menu := true
var paused := false
var sound_enabled := true
var settings := Settings.new()
var server := 0
var point_winner := -1
var point_scorer := -1
var point_banner_left := 0.0
var rally_hits := 0
var best_rally := 0

var ball := Vector2.ZERO
var ball_height := 0.0
var shot_target := Vector2.ZERO
var shot_hitter := -1
var shot_type := Shot.DRIVE
var bounce_count := 0
var impact_pos := Vector2.ZERO
var impact_time := 0.0
var hit_time := 0.0
var hit_label := ""
var trail: PackedVector3Array = []
var slow_left := 0.0
var slow_player := -1
var world_time := 0.0
# Seconds since the toss began, or -1 while the server is still holding the ball.
var serve_toss := -1.0

var _start := Vector2.ZERO
var _start_height := 0.0
var _bounce_velocity := Vector2.ZERO
var _flight_time := 0.0
var _flight_duration := 0.0
var _arc := 0.0
var _bounce_duration := 0.0
var _phase_time := 0.0
var _trail_tick := 0
var _serve_kind := Shot.DRIVE
var _serve_aim := Vector2.ZERO
var _bot_reaction := 0.0
var _bot_risk := 0.0
var _rng := RandomNumberGenerator.new()

@onready var view = $View
@onready var sfx = $Effects
@onready var network: Network = $Network
@onready var lobby = $Lobby
@onready var settings_panel = $Settings


func _ready() -> void:
	settings.load_from_disk()
	_rng.randomize()
	network.changed.connect(_on_network_changed)
	reset_match()


func start_solo() -> void:
	in_menu = false
	reset_match()
	_play(&"select")


func return_to_menu() -> void:
	if network.state != Network.State.OFFLINE:
		network.leave()
	in_menu = true
	reset_match()


func _on_network_changed() -> void:
	in_menu = network.state != Network.State.PLAYING


func side(player: int) -> float:
	return 1.0 if team_of(player) == 0 else -1.0


func team_of(player: int) -> int:
	# The lobby alternates team slots so the serve can rotate through them in order.
	return player % 2


func is_receiving(player: int) -> bool:
	return shot_hitter >= 0 and team_of(player) != team_of(shot_hitter)


func local_player() -> int:
	return network.local_slot()


func player_name(player: int) -> String:
	if player == local_player():
		return settings.nickname
	if network.state == Network.State.PLAYING:
		return network.roster[network.match_peers[player]]["nickname"]
	return "Бот"


func player_shirt(player: int, fallback: Color) -> Color:
	if player == local_player():
		return settings.shirt_color
	if network.state == Network.State.PLAYING:
		var color: Color = network.roster[network.match_peers[player]]["shirt_color"]
		if color.a > 0.0:
			return color
	return fallback


func configure_players(count: int) -> void:
	players.clear()
	for i in count:
		players.append(Player.new())
	reset_match()


func reset_match() -> void:
	score = [0, 0]
	server = 0
	point_winner = -1
	point_scorer = -1
	point_banner_left = 0.0
	best_rally = 0
	paused = false
	world_time = 0.0
	for player in players:
		player.stamina = 0
	_prepare_serve()


func _prepare_serve() -> void:
	phase = Phase.READY
	_phase_time = 0.0
	serve_toss = -1.0
	rally_hits = 0
	shot_hitter = -1
	bounce_count = 0
	impact_time = 0.0
	hit_time = 0.0
	slow_left = 0.0
	slow_player = -1
	trail.clear()
	for i in players.size():
		var depth := BASELINE - 16.0 if i == server else BASELINE - 12.0
		var lane := 0.0
		if players.size() == Network.MAX_PLAYERS:
			lane = (-71.0 if i < 2 else 71.0) * side(i)
			if i != server and team_of(i) == team_of(server):
				depth -= 40.0
		players[i].reset(Vector2(lane, depth * side(i)))
	_place_held_ball()


func toggle_pause() -> void:
	if network.state != Network.State.OFFLINE:
		lobby.toggle_panel()
		return
	if phase == Phase.FINISHED:
		return_to_menu()
		return
	paused = not paused
	_play(&"select")


func toggle_sound() -> void:
	sound_enabled = not sound_enabled
	_play(&"select")


func primary_action() -> void:
	if paused:
		toggle_pause()
	elif phase == Phase.FINISHED:
		if network.state == Network.State.PLAYING:
			network.send_action(Network.Action.REMATCH, Vector2.ZERO)
		else:
			reset_match()
	elif phase == Phase.READY and server == local_player():
		press_shot(Shot.DRIVE)


func _unhandled_input(event: InputEvent) -> void:
	if lobby.visible or settings_panel.visible:
		return
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		view.click(event.position)
		return
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	var key := Settings.physical_key(event)
	var action := settings.action_for(key)
	if action == &"sound":
		toggle_sound()
		return
	if in_menu:
		view.menu_key(key, action)
		return

	match action:
		&"pause":
			toggle_pause()
		&"restart":
			if paused:
				reset_match()
			elif phase == Phase.FINISHED:
				primary_action()
		&"confirm":
			primary_action()
		&"drive":
			if paused or phase == Phase.FINISHED:
				primary_action()
			else:
				press_shot(Shot.DRIVE)
		&"slice":
			press_shot(Shot.SLICE)
		&"dash":
			press_dash(local_move())


func local_move() -> Vector2:
	if lobby.visible or settings_panel.visible:
		return Vector2.ZERO
	return Vector2(
		int(_movement_pressed(&"move_right")) - int(_movement_pressed(&"move_left")),
		int(_movement_pressed(&"move_down")) - int(_movement_pressed(&"move_up"))
	).limit_length() * side(local_player())


func _movement_pressed(action: StringName) -> bool:
	return Input.is_physical_key_pressed(settings.bindings[action])


func press_shot(kind: Shot) -> void:
	var direction := local_move()
	if network.state == Network.State.PLAYING:
		var action := Network.Action.DRIVE if kind == Shot.DRIVE else Network.Action.SLICE
		network.send_action(action, direction)
	else:
		_press_shot_for(0, kind, direction)


func _press_shot_for(player_index: int, kind: Shot, direction: Vector2) -> void:
	if paused:
		return
	var player := players[player_index]
	if phase == Phase.READY and server == player_index:
		_begin_serve(kind, direction)
	elif phase == Phase.RALLY and is_receiving(player_index) and player.recovery <= 0.0:
		player.buffered_shot = kind
		player.buffer_left = SHOT_BUFFER
		player.shot_aim = direction


func _begin_serve(kind: Shot, aim: Vector2) -> void:
	if serve_toss >= 0.0:
		return
	serve_toss = 0.0
	_serve_kind = kind
	_serve_aim = aim


func press_dash(direction: Vector2) -> void:
	if network.state == Network.State.PLAYING:
		network.send_action(Network.Action.DASH, direction)
	else:
		_press_dash_for(0, direction)


func _press_dash_for(player_index: int, direction: Vector2) -> void:
	var player := players[player_index]
	if paused or phase != Phase.RALLY or player.dash_cooldown > 0.0:
		return

	var aim := direction.normalized()
	var receiving := is_receiving(player_index)
	if aim.is_zero_approx():
		var target := Vector2(0.0, player.feet.y)
		if receiving:
			var intercept_time := minf(
				maxf(_flight_duration, _flight_time + DASH_DURATION), _flight_duration + _bounce_duration
			)
			var sample := _sample_ball(intercept_time)
			target = _limit_feet(Vector2(sample.x, sample.y), player_index)
		aim = player.feet.direction_to(target)
		if aim.is_zero_approx():
			return

	var use_slow := receiving and slow_left <= 0.0 and player.stamina >= SLOW_COST \
		and not can_contact(player_index) and not _can_intercept_at_normal_speed(player_index, aim)
	player.dash_direction = aim
	player.dash_left = DASH_DURATION
	player.dash_cooldown = DASH_COOLDOWN
	if use_slow:
		player.stamina -= SLOW_COST
		slow_left = SLOW_DURATION
		slow_player = player_index
	_play(&"slow" if use_slow else &"dash")


func _limit_feet(feet: Vector2, player: int) -> Vector2:
	var serving := phase == Phase.READY and player == server
	var x_limit := 118.0 if serving else MAX_PLAYER_X
	var min_depth := BASELINE - 25.0 if serving else 23.0
	return Vector2(
		clampf(feet.x, -x_limit, x_limit),
		clampf(feet.y * side(player), min_depth, MAX_PLAYER_Y) * side(player)
	)


func _resolve_player_collisions() -> void:
	# Players push each other apart so they can't stand inside one another.
	# The separation is re-clamped to the court, so it stays deterministic for rollback.
	var radius := PLAYER_RADIUS * (2.0 if players.size() == Network.MAX_PLAYERS else 1.0)
	for iteration in 2:
		for i in players.size():
			for j in range(i + 1, players.size()):
				var a := players[i]
				var b := players[j]
				var offset := b.feet - a.feet
				var distance := offset.length()
				if distance >= radius:
					continue
				var push := Vector2.UP * radius if distance < 0.001 else offset / distance * (radius - distance) * 0.5
				a.feet = _limit_feet(a.feet - push, i)
				b.feet = _limit_feet(b.feet + push, j)


func _scaled_time(elapsed: float, slow_duration: float, speed_factor: float) -> float:
	return elapsed - minf(elapsed, slow_duration) * (1.0 - speed_factor)


func _can_intercept_at_normal_speed(player_index: int, direction: Vector2) -> bool:
	var origin := players[player_index].feet
	var dash_end := _limit_feet(origin + direction * DASH_SPEED * DASH_DURATION, player_index)
	var step := 1.0 / Engine.physics_ticks_per_second
	var flight_remaining := _flight_duration + _bounce_duration - _flight_time
	var max_steps := ceili(flight_remaining / step)
	for tick in range(1, max_steps + 1):
		var elapsed := tick * step
		var flight := _flight_time + elapsed
		var sample := _sample_ball(flight)
		var ground := Vector2(sample.x, sample.y)
		if _point_ended(flight, ground):
			return false

		# Once the dash ends, the player can steer toward the interception.
		var feet := _limit_feet(origin + direction * DASH_SPEED * elapsed, player_index)
		if elapsed > DASH_DURATION:
			var legal_target := _limit_feet(ground, player_index)
			feet = dash_end.move_toward(legal_target, PLAYER_SPEED * (elapsed - DASH_DURATION))
		if _within_reach(player_index, feet, ground, sample.z):
			return true
	return false


func _physics_process(delta: float) -> void:
	if in_menu or network.state != Network.State.OFFLINE or paused or lobby.visible:
		return
	_simulate_match(delta, false)


func simulate_duel(delta: float) -> void:
	_simulate_match(delta, true)


func _simulate_match(delta: float, duel: bool) -> void:
	if phase == Phase.FINISHED:
		return
	var world_delta := _scaled_time(delta, slow_left, SLOW_WORLD_SPEED)
	var receiver_delta := _scaled_time(delta, slow_left, SLOW_PLAYER_SPEED)
	world_time += world_delta
	_phase_time += delta
	point_banner_left = maxf(0.0, point_banner_left - delta)
	impact_time = maxf(0.0, impact_time - world_delta)
	hit_time = maxf(0.0, hit_time - world_delta)

	if phase == Phase.POINT:
		if _phase_time >= 0.88:
			if score[point_winner] >= WIN_SCORE and score[point_winner] - score[1 - point_winner] >= 2:
				phase = Phase.FINISHED
				_play(&"win")
			else:
				server = (server + 1) % players.size()
				_prepare_serve()
		return

	_bot_reaction = maxf(0.0, _bot_reaction - world_delta)
	for i in players.size():
		var player := players[i]
		var player_delta := receiver_delta if is_receiving(i) else world_delta
		player.animation_time += player_delta
		player.recovery = maxf(0.0, player.recovery - player_delta)
		player.swing = maxf(0.0, player.swing - player_delta)
		player.dash_cooldown = maxf(0.0, player.dash_cooldown - player_delta)
		if not duel:
			player.direction = local_move() if i == 0 else _bot_move()
		var speed := PLAYER_SPEED if duel or i == 0 else 192.0
		if player.recovery > 0.0:
			speed *= 0.83
		if i == server and phase == Phase.READY and serve_toss >= 0.0:
			speed = 0.0
		var dash_time := minf(player_delta, player.dash_left)
		player.dash_left -= dash_time
		var dash_move := player.dash_direction * DASH_SPEED * dash_time
		var walk_move := player.direction * speed * (player_delta - dash_time)
		player.feet = _limit_feet(player.feet + dash_move + walk_move, i)
	_resolve_player_collisions()

	if phase == Phase.READY:
		if serve_toss >= 0.0:
			serve_toss += delta
		_place_held_ball()
		if serve_toss >= TOSS_DURATION:
			launch_ball(server, _serve_kind, _serve_aim, true)
		elif server == 1 and not duel and _phase_time >= 0.95:
			_bot_shot(true)
		return

	slow_left = maxf(0.0, slow_left - delta)
	_advance_ball(world_delta)
	if phase != Phase.RALLY:
		return

	if not duel and is_receiving(1):
		if _bot_reaction <= 0.0 and can_contact(1):
			var bot_distance := contact_distance(1)
			if bot_distance < 23.0 or bounce_count > 0 or ball_height < 11.0:
				_bot_shot(false)
		return

	var returning_player := -1
	var closest_distance := INF
	for i in players.size():
		var defender := players[i]
		if not is_receiving(i) or defender.buffer_left <= 0.0:
			continue
		defender.buffer_left -= receiver_delta
		var distance := contact_distance(i)
		if can_contact(i):
			if distance < closest_distance:
				returning_player = i
				closest_distance = distance
		elif defender.buffer_left <= 0.0:
			defender.swing = 0.13
			defender.swing_perfect = false
			defender.recovery = 0.14
			_play(&"miss")
	if returning_player >= 0:
		var defender := players[returning_player]
		var aim := defender.shot_aim if duel else defender.direction
		launch_ball(returning_player, defender.buffered_shot, aim)


func _place_held_ball() -> void:
	# The toss carries the ball from the free hand over to the raised racket.
	var toss := clampf(inverse_lerp(TOSS_RELEASE, TOSS_DURATION, serve_toss), 0.0, 1.0)
	ball = players[server].feet + Vector2(lerpf(-15.0, 8.0, toss), -3.0) * side(server)
	ball_height = lerpf(12.0, SERVE_CONTACT_HEIGHT, toss)


func contact_distance(player: int) -> float:
	return players[player].feet.distance_to(ball)


func _within_reach(player: int, feet: Vector2, ground: Vector2, height: float) -> bool:
	return ground.y * side(player) > 12.0 and height <= CONTACT_HEIGHT \
		and feet.distance_squared_to(ground) <= HIT_REACH * HIT_REACH


func can_contact(player: int) -> bool:
	return phase == Phase.RALLY and is_receiving(player) \
		and _within_reach(player, players[player].feet, ball, ball_height)


func perfect_contact(player: int) -> bool:
	return can_contact(player) and contact_distance(player) <= PERFECT_REACH \
		and ball_height >= 5.0 and ball_height <= 33.0


func launch_ball(hitter: int, kind: Shot, aim: Vector2, serving := false) -> void:
	var player := players[hitter]
	var perfect := not serving and perfect_contact(hitter)
	var aim_x := signf(aim.x) if absf(aim.x) > 0.35 else 0.0
	var forward := -aim.y * side(hitter)
	var target_x := aim_x * 120.0 if aim_x != 0.0 else clampf(ball.x * 0.24, -29.0, 29.0)
	var target_y := 123.0 if kind == Shot.DRIVE else 103.0
	if not serving:
		if forward > 0.35:
			target_y -= 36.0
		elif forward < -0.35:
			target_y += 30.0

	_start = ball
	_start_height = maxf(9.0, ball_height)
	shot_target = Vector2(target_x, -side(hitter) * target_y)
	var speed := 400.0 if kind == Shot.DRIVE else 331.0
	if serving:
		speed = 364.0
	elif perfect:
		speed += 121.0
	speed += minf(84.0, maxf(0.0, float(rally_hits - 1) * 10.0))
	_flight_duration = clampf(_start.distance_to(shot_target) / speed, 0.25, 1.19)
	var bounce_retention := 0.72 if kind == Shot.DRIVE else 0.60
	_bounce_velocity = (shot_target - _start) / _flight_duration * bounce_retention
	_flight_time = 0.0
	_bounce_duration = 0.53 if kind == Shot.DRIVE else 0.44
	_arc = 39.0 if kind == Shot.DRIVE else 31.0
	var net_fraction := absf(_start.y) / absf(shot_target.y - _start.y)
	var net_base_height := lerpf(_start_height, 0.0, net_fraction)
	var net_arc_factor := 4.0 * net_fraction * (1.0 - net_fraction)
	if net_arc_factor > 0.0:
		_arc = maxf(_arc, (25.0 - net_base_height) / net_arc_factor)

	phase = Phase.RALLY
	serve_toss = -1.0
	shot_type = kind
	shot_hitter = hitter
	slow_left = 0.0
	bounce_count = 0
	trail.clear()
	_trail_tick = 0
	rally_hits += 1
	best_rally = maxi(best_rally, rally_hits)
	if network.state == Network.State.OFFLINE:
		_bot_reaction = _rng.randf_range(0.13, 0.21)
		_bot_risk = _rng.randf()
	for teammate in players:
		teammate.buffer_left = 0.0
	player.dash_left = 0.0
	player.recovery = 0.15 if kind == Shot.DRIVE else 0.12
	player.swing = 0.17
	player.swing_perfect = perfect
	if perfect and (hitter == 0 or network.state == Network.State.PLAYING):
		player.stamina = mini(STAMINA_MAX, player.stamina + STAMINA_GAIN)
	hit_label = "ТОЧНО!" if perfect else ("СЛАЙС" if kind == Shot.SLICE else "")
	hit_time = 0.47 if perfect else (0.31 if not hit_label.is_empty() else 0.0)
	_play(&"perfect" if perfect else (&"slice" if kind == Shot.SLICE else &"hit"))


func _sample_ball(flight: float) -> Vector3:
	var ground: Vector2
	var height: float
	if flight < _flight_duration:
		var t := flight / _flight_duration
		ground = _start.lerp(shot_target, t)
		height = lerpf(_start_height, 0.0, t) + _arc * 4.0 * t * (1.0 - t)
	else:
		var after_bounce := flight - _flight_duration
		ground = shot_target + _bounce_velocity * after_bounce
		var t := clampf(after_bounce / _bounce_duration, 0.0, 1.0)
		var bounce_height := 28.0 if shot_type == Shot.DRIVE else 17.0
		height = bounce_height * 4.0 * t * (1.0 - t)
	return Vector3(ground.x, ground.y, height)


func _point_ended(flight: float, ground: Vector2) -> bool:
	return flight >= _flight_duration + _bounce_duration or (
		flight >= _flight_duration and (absf(ground.x) > APRON_HALF_WIDTH + 7.0 \
		or absf(ground.y) > APRON_END + 6.0)
	)


func _advance_ball(delta: float) -> void:
	_flight_time += delta
	if bounce_count == 0 and _flight_time >= _flight_duration:
		bounce_count = 1
		impact_pos = shot_target
		impact_time = 0.26
		_play(&"bounce")

	var sample := _sample_ball(_flight_time)
	ball = Vector2(sample.x, sample.y)
	ball_height = sample.z
	if _point_ended(_flight_time, ball):
		_award_point()

	_trail_tick += 1
	if _trail_tick % 3 == 0:
		trail.append(Vector3(ball.x, ball.y, ball_height))
		if trail.size() > 7:
			trail.remove_at(0)


func _award_point() -> void:
	point_scorer = shot_hitter
	point_winner = team_of(point_scorer)
	score[point_winner] += 1
	point_banner_left = POINT_BANNER_DURATION
	phase = Phase.POINT
	_phase_time = 0.0
	hit_time = 0.0
	slow_left = 0.0
	for player in players:
		player.dash_left = 0.0
	_play(&"point")


func _bot_move() -> Vector2:
	var feet := players[1].feet
	var destination := Vector2(0, -137)
	if phase == Phase.READY:
		destination = Vector2(0, -172)
	elif shot_hitter == 0 and _bot_reaction <= 0.0:
		if bounce_count == 0:
			var follow_through := _bounce_velocity.normalized() * (17.0 + _bot_risk * 18.0)
			destination = shot_target + follow_through
		else:
			destination = ball + _bounce_velocity * 0.095
		destination.y = clampf(destination.y, -MAX_PLAYER_Y, -24.0)
		destination.x = clampf(destination.x, -MAX_PLAYER_X, MAX_PLAYER_X)

	var offset := destination - feet
	return offset / maxf(12.0, offset.length())


func _bot_shot(serving: bool) -> void:
	var aim := Vector2.ZERO
	var kind := Shot.DRIVE
	var chance := _rng.randf()
	if chance < 0.68:
		var open_side := -signf(players[0].feet.x)
		if absf(players[0].feet.x) < 20.0 or chance < 0.23:
			open_side = -1.0 if _rng.randf() < 0.5 else 1.0
		aim.x = open_side
	if not serving and _rng.randf() < 0.28:
		kind = Shot.SLICE
		aim.y = 1.0
	if serving:
		_begin_serve(kind, aim)
	else:
		launch_ball(1, kind, aim)


func _play(cue: StringName) -> void:
	if network.duel != null and network.duel.collecting_audio:
		network.duel.queue_sound(cue)
	else:
		play_sound(cue)


func play_sound(cue: StringName) -> void:
	if sound_enabled:
		sfx.play_cue(cue)


func duel_action(player: int, action: int, direction: Vector2) -> void:
	match action:
		Network.Action.DRIVE:
			_press_shot_for(player, Shot.DRIVE, direction)
		Network.Action.SLICE:
			_press_shot_for(player, Shot.SLICE, direction)
		Network.Action.DASH:
			_press_dash_for(player, direction)
		Network.Action.REMATCH:
			if phase == Phase.FINISHED:
				reset_match()


func capture_duel_state() -> Array:
	var state := _capture_properties(self, DUEL_STATE_PROPERTIES)
	for player in players:
		state.append(_capture_properties(player, PLAYER_STATE_PROPERTIES))
	return state


func restore_duel_state(state: Array) -> void:
	_restore_properties(self, DUEL_STATE_PROPERTIES, state)
	for i in players.size():
		_restore_properties(players[i], PLAYER_STATE_PROPERTIES, state[DUEL_STATE_PROPERTIES.size() + i])


func _capture_properties(source: Object, properties: Array) -> Array:
	var values := []
	for property in properties:
		var value: Variant = source.get(property)
		values.append(value.duplicate() if value is Array or value is PackedVector3Array else value)
	return values


func _restore_properties(target: Object, properties: Array, values: Array) -> void:
	for i in properties.size():
		var value: Variant = values[i]
		target.set(properties[i], value.duplicate() if value is Array or value is PackedVector3Array else value)
