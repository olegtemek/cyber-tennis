extends Control

const Network = preload("res://tennis_network.gd")
const Settings = preload("res://tennis_settings.gd")

const CARD := Rect2(174, 90, 612, 420)
const TEAM_BOXES := [Rect2(200, 231, 273, 157), Rect2(487, 231, 273, 157)]
const INK := Color("#101324")
const PANEL := Color("#191d32")
const LINE := Color("#424b68")
const TEXT := Color("#f4efff")
const MUTED := Color("#a4a8c6")
const MINT := Color("#76f4cd")
const CORAL := Color("#ff997e")
const BLUE := Color("#5b8def")

var _detail: Label
var _status: Label
var _address: LineEdit
var _addresses: OptionButton
var _host: Button
var _join: Button
var _copy: Button
var _leave: Button
var _back: Button
var _start: Button
var _teams: Array[Label] = []
var _members: Array[Label] = []
var _choose: Array[Button] = []

@onready var network: Network = $"../Network"


func _ready() -> void:
	var font := SystemFont.new()
	font.font_names = ["Arial", "Liberation Sans", "DejaVu Sans"]
	theme = Theme.new()
	theme.default_font = font
	theme.default_font_size = 14
	_label("СЕТЕВАЯ ИГРА", Rect2(200, 112, 560, 40), 28, TEXT)
	_detail = _label("", Rect2(200, 156, 560, 26), 14, MUTED)
	_status = _label("", Rect2(200, 397, 560, 42), 14, MUTED)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

	_address = LineEdit.new()
	_address.placeholder_text = "IP хоста, например 192.168.1.20"
	_address.max_length = 253
	_address.add_theme_stylebox_override("normal", _style(INK, LINE))
	_address.add_theme_stylebox_override("focus", _style(Color.TRANSPARENT, MINT))
	_place(_address, Rect2(200, 192, 560, 34))
	_address.text_submitted.connect(network.join)

	_addresses = OptionButton.new()
	_addresses.add_theme_stylebox_override("normal", _style(INK, LINE))
	_addresses.add_theme_stylebox_override("hover", _style(PANEL, MINT))
	_place(_addresses, Rect2(200, 192, 414, 34))
	_copy = _button("КОПИРОВАТЬ IP", Rect2(627, 192, 133, 34), MINT)
	_copy.pressed.connect(_copy_address)

	_host = _button("СОЗДАТЬ ЛОББИ", Rect2(200, 244, 273, 39), MINT)
	_host.pressed.connect(network.start_host)
	_join = _button("ПОДКЛЮЧИТЬСЯ", Rect2(487, 244, 273, 39), MINT)
	_join.pressed.connect(func(): network.join(_address.text))

	for team in TEAM_BOXES.size():
		var box: Rect2 = TEAM_BOXES[team]
		var accent := MINT if team == 0 else BLUE
		var title := _label("", Rect2(box.position + Vector2(12, 9), Vector2(249, 24)), 19, accent)
		_teams.append(title)
		var members := _label("", Rect2(box.position + Vector2(12, 42), Vector2(249, 52)), 15, TEXT)
		members.vertical_alignment = VERTICAL_ALIGNMENT_TOP
		members.add_theme_constant_override("line_spacing", 5)
		members.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		_members.append(members)
		var choose := _button("", Rect2(box.position + Vector2(12, 107), Vector2(249, 36)), accent)
		choose.pressed.connect(network.choose_team.bind(team))
		_choose.append(choose)

	_start = _button("НАЧАТЬ МАТЧ", Rect2(487, 447, 273, 38), MINT)
	_start.pressed.connect(network.start_match)
	_leave = _button("ВЫЙТИ ИЗ МАТЧА", Rect2(487, 447, 273, 38), CORAL)
	_leave.pressed.connect(func(): network.leave())
	_back = _button("НАЗАД", Rect2(200, 447, 273, 38), MUTED)
	_back.pressed.connect(close_panel)

	network.changed.connect(_network_changed)
	get_viewport().size_changed.connect(_fit_viewport)
	_fit_viewport()
	hide()


func _fit_viewport() -> void:
	size = get_viewport_rect().size
	queue_redraw()


func _input(event: InputEvent) -> void:
	if visible and event is InputEventKey and event.pressed and Settings.physical_key(event) == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		if not event.echo:
			close_panel()


func _unhandled_key_input(event: InputEvent) -> void:
	if not visible or not event is InputEventKey or not event.pressed or event.echo:
		return
	if network.game.settings.action_for(Settings.physical_key(event)) == &"pause":
		get_viewport().set_input_as_handled()
		close_panel()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("#0b0d1bd4"))
	draw_rect(CARD, PANEL)
	draw_rect(CARD, LINE, false)
	draw_rect(Rect2(CARD.position, Vector2(CARD.size.x, 3)), MINT)
	if network.state == Network.State.ROOM:
		for team in TEAM_BOXES.size():
			var box: Rect2 = TEAM_BOXES[team]
			var accent := MINT if team == 0 else BLUE
			draw_rect(box, INK)
			draw_rect(box, accent.darkened(0.55), false)


func toggle_panel() -> void:
	if visible:
		close_panel()
	else:
		show()
		_refresh()


func close_panel() -> void:
	if network.is_waiting():
		network.leave()
	hide()


func _network_changed() -> void:
	if network.state == Network.State.PLAYING:
		hide()
	elif network.is_waiting() or not network.message.is_empty():
		show()
	_refresh()


func _refresh() -> void:
	var offline := network.state == Network.State.OFFLINE
	var room := network.state == Network.State.ROOM
	var playing := network.state == Network.State.PLAYING
	var host_room := room and network.is_host()
	_address.visible = offline
	_host.visible = offline
	_join.visible = offline
	_addresses.visible = host_room
	_copy.visible = host_room
	_start.visible = host_room
	_start.disabled = not network.can_start_match()
	_leave.visible = playing
	_status.text = network.message
	_status.add_theme_color_override("font_color", CORAL if offline else MUTED)

	for team in TEAM_BOXES.size():
		_teams[team].visible = room
		_members[team].visible = room
		_choose[team].visible = room
		if room:
			_refresh_team(team)

	match network.state:
		Network.State.OFFLINE:
			_addresses.clear()
			_detail.text = "До четырёх игроков в одной сети"
			_back.text = "НАЗАД"
		Network.State.CONNECTING:
			_detail.text = "Ожидание ответа от хоста"
			_back.text = "ОТМЕНА"
		Network.State.ROOM:
			_detail.text = "Выбери команду  ·  игроков в лобби %d/%d" % [network.roster.size(), Network.MAX_PLAYERS]
			_back.text = "ВЫЙТИ ИЗ ЛОББИ"
			if host_room and _addresses.item_count == 0:
				for address in network.local_addresses():
					_addresses.add_item(address)
			if _status.text.is_empty():
				_status.text = _room_status()
			if host_room and network.can_start_match():
				var count := network.team_members(0).size()
				_start.text = "НАЧАТЬ МАТЧ %d×%d" % [count, count]
			else:
				_start.text = "НАЧАТЬ МАТЧ"
		Network.State.PLAYING:
			_detail.text = "Матч продолжается"
			_back.text = "ВЕРНУТЬСЯ В МАТЧ"
	queue_redraw()


func _room_status() -> String:
	if network.local_team() == Network.NO_TEAM:
		return "Выбери команду, чтобы участвовать."
	if not network.is_host():
		return "Ждём, пока хост запустит матч."
	var mint_count := network.team_members(0).size()
	var coral_count := network.team_members(1).size()
	if mint_count + coral_count != network.roster.size():
		return "Ждём, пока все игроки выберут команду."
	if mint_count != coral_count:
		return "Для старта нужны равные составы. Можно играть 1×1 или 2×2."
	if not network.can_start_match():
		return "Синхронизация с игроками…"
	return ""


func _refresh_team(team: int) -> void:
	var peers := network.team_members(team)
	var names := PackedStringArray()
	var my_id := multiplayer.get_unique_id()
	for id: int in peers:
		var nickname: String = network.roster[id]["nickname"]
		names.append("%s (ты)" % nickname if id == my_id else nickname)
	if names.is_empty():
		names.append("Свободно")
	_teams[team].text = "%s  %d/%d" % [Network.team_name(team), peers.size(), Network.TEAM_SIZE]
	_members[team].text = "\n".join(names)
	var selected := network.local_team() == team
	var full := peers.size() >= Network.TEAM_SIZE
	_choose[team].disabled = selected or full
	_choose[team].text = "ТВОЯ КОМАНДА" if selected else ("КОМАНДА ПОЛНА" if full else "ВЫБРАТЬ КОМАНДУ")


func _copy_address() -> void:
	var address := _addresses.get_item_text(_addresses.selected)
	DisplayServer.clipboard_set(address)
	_status.text = "IP скопирован: %s" % address


func _label(value: String, box: Rect2, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = value
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	_place(label, box)
	return label


func _button(value: String, box: Rect2, color: Color) -> Button:
	var button := Button.new()
	button.text = value
	button.add_theme_stylebox_override("normal", _style(Color("#20283b"), LINE))
	button.add_theme_stylebox_override("hover", _style(Color("#2a344b"), color))
	button.add_theme_stylebox_override("pressed", _style(PANEL, color))
	button.add_theme_stylebox_override("disabled", _style(INK, LINE.darkened(0.32)))
	button.add_theme_stylebox_override("focus", _style(Color.TRANSPARENT, color))
	button.add_theme_color_override("font_color", color)
	button.add_theme_color_override("font_disabled_color", MUTED)
	_place(button, box)
	return button


func _place(control: Control, box: Rect2) -> void:
	add_child(control)
	control.position = box.position
	control.size = box.size


func _style(fill: Color, border: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = border
	style.set_border_width_all(1)
	style.content_margin_left = 10
	style.content_margin_right = 10
	return style
