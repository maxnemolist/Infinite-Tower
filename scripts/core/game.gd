extends Control

const Battle = preload("res://scripts/combat/battle_manager.gd")
const BattleRulesLoader = preload("res://scripts/infrastructure/battle_rules_loader.gd")
const GameSession = preload("res://scripts/application/game_session.gd")
const InputAdapter = preload("res://scripts/input/input_adapter.gd")
const SaveManager = preload("res://scripts/core/save_manager.gd")

var battle: Battle
var session := GameSession.new()
var input_adapter := InputAdapter.new()
var battle_rules_loader := BattleRulesLoader.new()
var battle_rules: Dictionary = {}
var battle_running := false
var battle_speed := 1.0

var save_manager: SaveManager:
	get:
		return session.save_manager
var heroes: Array[Dictionary]:
	get:
		return session.heroes
var floor_number: int:
	get:
		return session.floor_number
	set(value):
		session.floor_number = value
var gold: int:
	get:
		return session.gold
	set(value):
		session.gold = value

var status_label: Label
var log_box: RichTextLabel
var hero_container: VBoxContainer
var enemy_container: VBoxContainer
var start_button: Button
var focus_button: Button
var pause_button: Button
var speed_button: Button

func _ready() -> void:
	battle_rules = battle_rules_loader.load_rules()
	input_adapter.command_requested.connect(_on_command_requested)
	session.load_or_create()
	_build_ui()
	_refresh_ui()
	if not session.load_notice.is_empty():
		_append_log(session.load_notice)

func _notification(what: int) -> void:
	if what != NOTIFICATION_WM_CLOSE_REQUEST and what != NOTIFICATION_APPLICATION_PAUSED and what != NOTIFICATION_WM_GO_BACK_REQUEST:
		return
	if status_label == null or not is_inside_tree() or heroes.is_empty():
		return
	_on_save()

func _build_ui() -> void:
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 24)
	margin.add_theme_constant_override("margin_right", 24)
	margin.add_theme_constant_override("margin_top", 18)
	margin.add_theme_constant_override("margin_bottom", 18)
	add_child(margin)

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 12)
	margin.add_child(root)

	var header := HBoxContainer.new()
	root.add_child(header)
	var title := Label.new()
	title.text = "INFINITE TOWER  /  SUMMONER'S PATH"
	title.add_theme_font_size_override("font_size", 26)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	status_label = Label.new()
	status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	header.add_child(status_label)

	var subtitle := Label.new()
	subtitle.text = "ПЕРВЫЙ ПРОТОТИП  •  ОТРЯД ПРИЗЫВАТЕЛЯ"
	subtitle.add_theme_color_override("font_color", Color("8ea2c8"))
	root.add_child(subtitle)

	var columns := HBoxContainer.new()
	columns.size_flags_vertical = Control.SIZE_EXPAND_FILL
	columns.add_theme_constant_override("separation", 16)
	root.add_child(columns)

	var party_panel := _make_panel("ВАШ ОТРЯД")
	party_panel.custom_minimum_size.x = 300
	columns.add_child(party_panel)
	var hero_scroll := ScrollContainer.new()
	hero_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	hero_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	party_panel.add_child(hero_scroll)
	hero_container = VBoxContainer.new()
	hero_container.add_theme_constant_override("separation", 8)
	hero_container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hero_scroll.add_child(hero_container)

	var center_panel := _make_panel("ПОЛЕ СРАЖЕНИЯ")
	center_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	columns.add_child(center_panel)
	var hint := Label.new()
	hint.text = "Отряд автоматически выбирает цели и атакует. Во время боя можно вмешаться тактическим приказом."
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	center_panel.add_child(hint)
	enemy_container = VBoxContainer.new()
	enemy_container.add_theme_constant_override("separation", 8)
	center_panel.add_child(enemy_container)
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	center_panel.add_child(spacer)
	log_box = RichTextLabel.new()
	log_box.custom_minimum_size.y = 145
	log_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	log_box.bbcode_enabled = true
	log_box.scroll_following = true
	center_panel.add_child(log_box)

	var controls := _make_panel("УПРАВЛЕНИЕ")
	controls.custom_minimum_size.x = 230
	columns.add_child(controls)
	start_button = _make_button("Начать бой", InputAdapter.CMD_START_BATTLE)
	controls.add_child(start_button)
	pause_button = _make_button("Пауза", InputAdapter.CMD_TOGGLE_PAUSE)
	controls.add_child(pause_button)
	speed_button = _make_button("Скорость: x1", InputAdapter.CMD_TOGGLE_SPEED)
	controls.add_child(speed_button)
	focus_button = _make_button("Тактический приказ", InputAdapter.CMD_FOCUS_TARGET)
	controls.add_child(focus_button)
	var save_button := _make_button("Сохранить", InputAdapter.CMD_SAVE)
	controls.add_child(save_button)

func _make_panel(panel_title: String) -> VBoxContainer:
	var panel := VBoxContainer.new()
	panel.add_theme_constant_override("separation", 12)
	var heading := Label.new()
	heading.text = panel_title
	heading.add_theme_font_size_override("font_size", 16)
	heading.add_theme_color_override("font_color", Color("7ed8e8"))
	panel.add_child(heading)
	return panel

func _make_button(caption: String, command: String) -> Button:
	var button := Button.new()
	button.text = caption
	button.custom_minimum_size.y = 48
	input_adapter.bind_button(button, command)
	return button

func _on_command_requested(command: String, _payload: Dictionary = {}) -> void:
	match command:
		InputAdapter.CMD_START_BATTLE:
			_on_start_battle()
		InputAdapter.CMD_TOGGLE_PAUSE:
			_on_pause()
		InputAdapter.CMD_TOGGLE_SPEED:
			_on_speed()
		InputAdapter.CMD_FOCUS_TARGET:
			_on_focus_order()
		InputAdapter.CMD_SAVE:
			_on_save()

func _clear_children(container: Container) -> void:
	for child in container.get_children():
		container.remove_child(child)
		child.queue_free()

func _refresh_ui() -> void:
	status_label.text = "Этаж %d   •   Золото %d" % [floor_number, gold]
	if battle != null and battle_running:
		_refresh_hero_cards(battle.party)
		_update_enemies(battle.enemies)
	else:
		_refresh_hero_cards(heroes)
		_update_enemies([])
	_refresh_controls()

func _refresh_controls() -> void:
	start_button.disabled = battle_running
	pause_button.disabled = not battle_running
	speed_button.disabled = not battle_running
	focus_button.disabled = not battle_running or (battle != null and battle.focus_order)

func _refresh_hero_cards(display_heroes: Array[Dictionary]) -> void:
	_clear_children(hero_container)
	for hero in display_heroes:
		var card := Label.new()
		var alive_text := "В строю" if bool(hero.get("alive", true)) else "Выведен из строя"
		card.text = "%s · %s\nУР. %d   HP %d/%d   ATK %d   DEF %d\n%s" % [hero.name, hero.get("class", "Герой"), hero.level, hero.hp, hero.max_hp, hero.attack, hero.defense, alive_text]
		card.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		hero_container.add_child(card)

func _update_enemies(enemies: Array) -> void:
	_clear_children(enemy_container)
	if enemies.is_empty():
		var empty := Label.new()
		empty.text = "Впереди пока тихо. Начните испытание, чтобы встретить противников."
		empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		enemy_container.add_child(empty)
		return
	for enemy in enemies:
		var line := Label.new()
		line.text = "%s   HP %d/%d   ATK %d" % [enemy.name, maxi(0, int(enemy.hp)), int(enemy.max_hp), int(enemy.attack)]
		enemy_container.add_child(line)

func _on_start_battle() -> void:
	if battle_running:
		return
	battle = Battle.new()
	battle.setup(heroes, floor_number, battle_rules)
	battle.battle_event.connect(_on_battle_event)
	battle.state_changed.connect(_on_battle_state_changed)
	battle.battle_finished.connect(_on_battle_finished)
	battle_running = true
	focus_button.text = "Тактический приказ"
	pause_button.text = "Пауза"
	log_box.clear()
	battle.start()
	_refresh_ui()

func _process(delta: float) -> void:
	if battle_running and battle != null and not battle.paused:
		battle.advance(delta * battle_speed)

func _on_pause() -> void:
	if battle == null or not battle_running:
		return
	battle.paused = not battle.paused
	pause_button.text = "Продолжить" if battle.paused else "Пауза"

func _on_speed() -> void:
	battle_speed = 2.0 if is_equal_approx(battle_speed, 1.0) else 1.0
	speed_button.text = "Скорость: x%d" % int(battle_speed)

func _on_focus_order() -> void:
	if battle == null or not battle_running:
		return
	battle.issue_focus_order()
	focus_button.text = "Приказ активен"
	_refresh_controls()

func _on_battle_event(event: Dictionary) -> void:
	var message := _format_battle_event(event)
	if not message.is_empty():
		_append_log(message)

func _format_battle_event(event: Dictionary) -> String:
	match String(event.get("type", "")):
		"battle_started":
			return "Испытание этажа %d началось." % int(event.get("floor", 1))
		"hero_attack":
			var attack_line := "[color=#9ed8ff]%s[/color] наносит %d урона: %s." % [String(event.get("actor", "")), int(event.get("damage", 0)), String(event.get("target", ""))]
			var reason_label := _decision_reason_label(String(event.get("decision_reason", "")))
			if reason_label.is_empty():
				return attack_line
			return "%s (%s)" % [attack_line, reason_label]
		"enemy_defeated":
			return "[color=#f6cf83]%s повержен.[/color]" % String(event.get("target", ""))
		"enemy_attack":
			return "%s атакует %s: %d урона." % [String(event.get("actor", "")), String(event.get("target", "")), int(event.get("damage", 0))]
		"hero_defeated":
			return "[color=#ff9d9d]%s выведен из строя![/color]" % String(event.get("target", ""))
		"focus_order":
			return "[color=#7ed8e8]Приказ: сосредоточить атаки на первой доступной цели![/color]"
	return ""

func _decision_reason_label(reason: String) -> String:
	match reason:
		"finish_target":
			return "добивает цель"
		"protect_allies":
			return "защищает раненого союзника"
		"counter_threat":
			return "устраняет главную угрозу"
		"exploit_weakness":
			return "использует слабость цели"
		"commander_focus_order":
			return "выполняет приказ"
	return ""

func _on_battle_state_changed() -> void:
	if battle != null:
		_update_enemies(battle.enemies)
		_refresh_hero_cards(battle.party)

func _on_battle_finished(victory: bool) -> void:
	battle_running = false
	var result: Dictionary = session.apply_battle_result(victory, battle_rules)
	pause_button.text = "Пауза"
	focus_button.text = "Тактический приказ"
	if victory:
		var reward := int(result.get("gold_reward", 0))
		_append_log("Победа! Получено золото: %d. Открыт следующий этаж." % reward)
	else:
		_append_log("Отряд не смог завершить испытание. Попробуйте снова.")
	_refresh_ui()
	_on_save()

func _append_log(message: String) -> void:
	log_box.append_text(message + "\n")

func _on_save() -> void:
	var saved_ok: bool = session.save_progress()
	if saved_ok:
		_append_log("Прогресс сохранён.")
	else:
		_append_log("[color=#ff9d9d]Не удалось сохранить прогресс: %s[/color]" % save_manager.last_save_error)
	_refresh_ui()
