extends Node

signal changed

enum State { OFFLINE, CONNECTING, ROOM, PLAYING }
enum Action { DRIVE, SLICE, DASH, REMATCH }

const Duel = preload("res://tennis_duel.gd")
const Settings = preload("res://tennis_settings.gd")
const PORT := 24567
const SERVER_ID := 1
const TEAM_SIZE := 2
const MAX_PLAYERS := TEAM_SIZE * 2
const NO_TEAM := -1
const CONNECT_TIMEOUT_MS := 8000
const START_LEAD_TICKS := 12

var state := State.OFFLINE
var message := ""
var duel: Duel
var roster := {}
var match_peers := PackedInt32Array()

var _peer: ENetMultiplayerPeer
var _hosting := false
var _connect_deadline := 0
var _match_number := 0

@onready var game = get_parent()


func _ready() -> void:
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)
	NetworkTime.after_client_sync.connect(_on_client_synced)


func _exit_tree() -> void:
	if _peer != null:
		_peer.close()


static func team_name(team: int) -> String:
	return "Мятные" if team == 0 else "Синие"


func start_host() -> void:
	if state != State.OFFLINE:
		return
	var peer := ENetMultiplayerPeer.new()
	if peer.create_server(PORT, MAX_PLAYERS - 1) != OK:
		_set_state(State.OFFLINE, "Не удалось открыть комнату. Проверь UDP-порт %d." % PORT)
		return
	_peer = peer
	_hosting = true
	roster[SERVER_ID] = _profile(game.settings.nickname, game.settings.shirt_color, 0)
	multiplayer.multiplayer_peer = _peer
	_set_state(State.ROOM, "")


func join(address: String) -> void:
	if state != State.OFFLINE:
		return
	address = address.strip_edges()
	if address.is_empty():
		_set_state(State.OFFLINE, "Введи IP компьютера, который создал матч.")
		return
	var peer := ENetMultiplayerPeer.new()
	if peer.create_client(address, PORT) != OK:
		_set_state(State.OFFLINE, "Не удалось подключиться. Проверь адрес.")
		return
	_peer = peer
	_connect_deadline = Time.get_ticks_msec() + CONNECT_TIMEOUT_MS
	multiplayer.multiplayer_peer = _peer
	_set_state(State.CONNECTING, "Подключение к %s…" % address)


func leave(status := "") -> void:
	var old_peer := _peer
	state = State.OFFLINE
	_end_match()
	_peer = null
	roster.clear()
	if old_peer != null:
		NetworkTime.stop()
		for id: int in multiplayer.get_peers():
			if _hosting or id == SERVER_ID:
				old_peer.disconnect_peer(id)
		old_peer.close()
		multiplayer.multiplayer_peer = null
	_hosting = false
	_set_state(State.OFFLINE, status)


func is_host() -> bool:
	return _hosting


func is_waiting() -> bool:
	return state == State.ROOM or state == State.CONNECTING


func local_slot() -> int:
	return 0 if match_peers.is_empty() else match_peers.find(multiplayer.get_unique_id())


func local_team() -> int:
	return roster.get(multiplayer.get_unique_id(), {}).get("team", NO_TEAM)


func team_members(team: int) -> PackedInt32Array:
	var members := PackedInt32Array()
	for id: int in roster:
		if roster[id]["team"] == team:
			members.append(id)
	members.sort()
	return members


func choose_team(team: int) -> void:
	if state != State.ROOM:
		return
	if _hosting:
		_set_team(SERVER_ID, team)
	else:
		_request_team.rpc_id(SERVER_ID, team)


func can_start_match() -> bool:
	if not _hosting or state != State.ROOM:
		return false
	var mint_count := team_members(0).size()
	var coral_count := team_members(1).size()
	if mint_count == 0 or mint_count != coral_count or mint_count + coral_count != roster.size():
		return false
	var peers := multiplayer.get_peers()
	if peers.size() + 1 != roster.size():
		return false
	for id: int in peers:
		if not NetworkTime.is_client_synced(id):
			return false
	return true


func start_match() -> void:
	if not can_start_match():
		return
	var mint := team_members(0)
	var coral := team_members(1)
	var slots := PackedInt32Array()
	for i in mint.size():
		slots.append(mint[i])
		slots.append(coral[i])

	_peer.refuse_new_connections = true
	_match_number += 1
	var start_tick := NetworkTime.tick + START_LEAD_TICKS
	_activate_match(slots, start_tick, _match_number)
	_begin_match.rpc(slots, start_tick, _match_number)


func local_addresses() -> PackedStringArray:
	var addresses := PackedStringArray()
	for address in IP.get_local_addresses():
		if not address.contains(":") and not address.begins_with("127.") and not address.begins_with("169.254."):
			addresses.append(address)
	if addresses.is_empty():
		addresses.append("127.0.0.1")
	return addresses


func send_action(action: Action, direction: Vector2) -> void:
	if duel != null and state == State.PLAYING:
		duel.queue_action(action, direction)


func broadcast_sound(cue: StringName) -> void:
	game.play_sound(cue)
	_receive_sound.rpc(cue)


func _physics_process(_delta: float) -> void:
	if state == State.CONNECTING and Time.get_ticks_msec() >= _connect_deadline:
		leave("Хост не ответил. Проверь IP и версию игры.")


func _set_state(next: State, status: String) -> void:
	state = next
	message = status
	changed.emit()


func _activate_match(slots: PackedInt32Array, start_tick: int, match_number: int) -> void:
	match_peers = slots
	game.configure_players(slots.size())
	duel = Duel.new()
	duel.name = "Match%d" % match_number
	duel.game = game
	add_child(duel)
	duel.begin(slots, start_tick)
	_set_state(State.PLAYING, "")


func _end_match() -> void:
	if duel == null:
		return
	remove_child(duel)
	duel.queue_free()
	duel = null
	match_peers.clear()
	game.configure_players(2)


func _on_connected_to_server() -> void:
	if state == State.CONNECTING:
		_register_player.rpc_id(SERVER_ID, game.settings.nickname, game.settings.shirt_color)


func _on_peer_connected(id: int) -> void:
	if not _hosting:
		return
	if state == State.PLAYING:
		_peer.disconnect_peer(id)
	elif state == State.ROOM:
		changed.emit()


func _on_client_synced(_id: int) -> void:
	if _hosting and state == State.ROOM:
		changed.emit()


func _on_peer_disconnected(id: int) -> void:
	if not _hosting or state == State.OFFLINE:
		return
	var was_playing := match_peers.has(id)
	if state == State.PLAYING and not was_playing:
		return
	roster.erase(id)
	if was_playing:
		_end_match()
		_peer.refuse_new_connections = false
	_publish_room("Игрок вышел. Матч завершён." if was_playing else "")


func _on_connection_failed() -> void:
	if state == State.CONNECTING:
		leave("Подключение не удалось. Проверь IP хоста.")


func _on_server_disconnected() -> void:
	if state != State.OFFLINE and not _hosting:
		leave("Соединение с хостом закрыто.")


func _publish_room(status := "") -> void:
	_set_state(State.ROOM, status)
	_receive_room.rpc(roster, status)


func _set_team(id: int, team: int) -> void:
	if state != State.ROOM or not roster.has(id) or team < 0 or team > 1:
		return
	if roster[id]["team"] == team or team_members(team).size() >= TEAM_SIZE:
		return
	roster[id]["team"] = team
	_publish_room()


func _profile(nickname: String, shirt_color: Color, team: int) -> Dictionary:
	var color := Color.TRANSPARENT
	if is_finite(shirt_color.r) and is_finite(shirt_color.g) and is_finite(shirt_color.b):
		color = Color(shirt_color.clamp(), 1.0)
	return {"nickname": Settings.clean_nickname(nickname), "shirt_color": color, "team": team}


@rpc("any_peer", "call_remote", "reliable")
func _register_player(nickname: String, shirt_color: Color) -> void:
	var id := multiplayer.get_remote_sender_id()
	if not _hosting or state != State.ROOM or roster.has(id) or not multiplayer.get_peers().has(id):
		return
	roster[id] = _profile(nickname, shirt_color, NO_TEAM)
	_publish_room()


@rpc("any_peer", "call_remote", "reliable")
func _request_team(team: int) -> void:
	if _hosting:
		_set_team(multiplayer.get_remote_sender_id(), team)


@rpc("authority", "call_remote", "reliable")
func _receive_room(players_in_room: Dictionary, status: String) -> void:
	if state == State.OFFLINE or not players_in_room.has(multiplayer.get_unique_id()):
		return
	_end_match()
	roster = players_in_room
	_set_state(State.ROOM, status)


@rpc("authority", "call_remote", "reliable")
func _begin_match(slots: PackedInt32Array, start_tick: int, match_number: int) -> void:
	if state == State.ROOM and slots.has(multiplayer.get_unique_id()):
		_activate_match(slots, start_tick, match_number)


@rpc("authority", "call_remote", "reliable")
func _receive_sound(cue: StringName) -> void:
	if state == State.PLAYING:
		game.play_sound(cue)
