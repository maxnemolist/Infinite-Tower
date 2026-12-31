extends Control

const Battle = preload("res://scripts/combat/battle_manager.gd")
const BattleRulesLoader = preload("res://scripts/infrastructure/battle_rules_loader.gd")
const GameSession = preload("res://scripts/application/game_session.gd")
const InputAdapter = preload("res://scripts/input/input_adapter.gd")
const SaveManager = preload("res://scripts/core/save_manager.gd")

const STATE_LABELS := {
	"mood": "Настроение",
	"stress": "Стресс",
	"fatigue": "Усталость",
	"confidence": "Уверенность",
	"satisfaction": "Удовлетворённость",
	"trust_in_commander": "Доверие командиру",
	"motivation": "Мотивация"
}
const TRAIT_LABELS := {
	"courage": "Смелость",
	"caution": "Осторожность",
	"pride": "Гордость",
	"patience": "Терпение",
	"curiosity": "Любознательность",
	"empathy": "Эмпатия",
	"discipline": "Дисциплина",
	"ambition": "Честолюбие",
	"independence": "Самостоятельность"
}
const VALUE_LABELS := {
	"loyalty": "Верность",
	"justice": "Справедливость",
	"duty": "Долг",
	"freedom": "Свобода",
	"glory": "Слава",
	"security": "Безопасность",
	"mutual_aid": "Взаимопомощь"
}
const GOAL_STATUS_LABELS := {
	"active": "активна",
	"completed": "выполнена",
	"failed": "провалена"
}
const GUILD_FAILURE_LABELS := {
	"invalid_cycles": "недопустимое число дней",
	"no_heroes": "в отряде нет героев",
	"no_activities": "нет доступных занятий",
	"no_valid_activities": "нет допустимых занятий",
	"invalid_game_time": "некорректное игровое время",
	"invalid_heroes": "некорректные данные героев"
}

var battle: Battle
var session := GameSession.new()
var input_adapter := InputAdapter.new()
var battle_rules_loader := BattleRulesLoader.new()
var battle_rules: Dictionary = {}
var battle_running := false
var battle_speed := 1.0
var selected_hero_id := ""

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
var hero_detail_label: Label
var enemy_container: VBoxContainer
var start_button: Button
var focus_button: Button
var pause_button: Button
var speed_button: Button
var guild_day_button: Button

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
	party_panel.custom_minimum_size.x = 320
	columns.add_child(party_panel)
	var hero_scroll := ScrollContainer.new()
	hero_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	hero_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	party_panel.add_child(hero_scroll)
	var party_content := VBoxContainer.new()
	party_content.add_theme_constant_override("separation", 8)
	party_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hero_scroll.add_child(party_content)
	hero_container = VBoxContainer.new()
	hero_container.add_theme_constant_override("separation", 8)
	hero_container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	party_content.add_child(hero_container)
	var detail_heading := Label.new()
	detail_heading.text = "ЛИЧНОСТЬ ГЕРОЯ"
	detail_heading.add_theme_color_override("font_color", Color("7ed8e8"))
	party_content.add_child(detail_heading)
	hero_detail_label = Label.new()
	hero_detail_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hero_detail_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	party_content.add_child(hero_detail_label)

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
	guild_day_button = _make_button("День в гильдии", InputAdapter.CMD_GUILD_DAY)
	controls.add_child(guild_day_button)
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
		InputAdapter.CMD_GUILD_DAY:
			_on_guild_day()
		InputAdapter.CMD_SAVE:
			_on_save()

func _clear_children(container: Container) -> void:
	for child in container.get_children():
		container.remove_child(child)
		child.queue_free()

func _refresh_ui() -> void:
	_ensure_selected_hero()
	status_label.text = "Этаж %d   •   Золото %d   •   Гильдия: день %d" % [floor_number, gold, session.guild_time]
	if battle != null and battle_running:
		_refresh_hero_cards(battle.party)
		_update_enemies(battle.enemies)
	else:
		_refresh_hero_cards(heroes)
		_update_enemies([])
	_refresh_hero_detail()
	_refresh_controls()

func _refresh_controls() -> void:
	start_button.disabled = battle_running
	pause_button.disabled = not battle_running
	speed_button.disabled = not battle_running
	focus_button.disabled = not battle_running or (battle != null and battle.focus_order)
	guild_day_button.disabled = battle_running

func _refresh_hero_cards(display_heroes: Array[Dictionary]) -> void:
	_clear_children(hero_container)
	for hero in display_heroes:
		var card := Button.new()
		card.alignment = HORIZONTAL_ALIGNMENT_LEFT
		card.custom_minimum_size.y = 48
		card.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		var alive_text := "В строю" if bool(hero.get("alive", true)) else "Выведен из строя"
		card.text = "%s · %s\nУР. %d   HP %d/%d   ATK %d   DEF %d\n%s" % [hero.name, hero.get("class", "Герой"), hero.level, hero.hp, hero.max_hp, hero.attack, hero.defense, alive_text]
		var hero_id := String(hero.get("id", ""))
		card.pressed.connect(_select_hero.bind(hero_id))
		if hero_id == selected_hero_id:
			card.modulate = Color(0.85, 1.0, 0.95)
		hero_container.add_child(card)

func _select_hero(hero_id: String) -> void:
	if hero_id.is_empty():
		return
	selected_hero_id = hero_id
	_refresh_hero_detail()
	_apply_hero_selection_highlight()

func _apply_hero_selection_highlight() -> void:
	var display_heroes: Array = heroes
	if battle != null and battle_running:
		display_heroes = battle.party
	for index in range(display_heroes.size()):
		if index >= hero_container.get_child_count():
			break
		var card: Variant = hero_container.get_child(index)
		if card is Button:
			var is_selected := String((display_heroes[index] as Dictionary).get("id", "")) == selected_hero_id
			(card as Button).modulate = Color(0.85, 1.0, 0.95) if is_selected else Color(1, 1, 1)

func _ensure_selected_hero() -> void:
	for hero in heroes:
		if String(hero.get("id", "")) == selected_hero_id:
			return
	selected_hero_id = ""
	if not heroes.is_empty():
		selected_hero_id = String(heroes[0].get("id", ""))

func _refresh_hero_detail() -> void:
	if hero_detail_label == null:
		return
	var hero := _selected_hero()
	if hero.is_empty():
		hero_detail_label.text = "Нет героев."
		return
	hero_detail_label.text = _format_hero_life(hero)

func _selected_hero() -> Dictionary:
	for hero in heroes:
		if String(hero.get("id", "")) == selected_hero_id:
			return hero
	return {}

# Legacy saves get a neutral default life from SaveManager, so the placeholder below is only
# reached for in-memory heroes without life (for example the built-in fallback party).
func _format_hero_life(hero: Dictionary) -> String:
	var lines: Array[String] = []
	lines.append("%s — %s" % [String(hero.get("name", "Герой")), String(hero.get("class", ""))])
	var raw_life: Variant = hero.get("life", null)
	if typeof(raw_life) != TYPE_DICTIONARY:
		lines.append("Личность ещё не раскрыта.")
		return "\n".join(lines)
	var life: Dictionary = raw_life
	var raw_personality: Variant = life.get("personality", {})
	if typeof(raw_personality) == TYPE_DICTIONARY:
		var personality: Dictionary = raw_personality
		var bio := String(personality.get("bio", "")).strip_edges()
		if not bio.is_empty():
			lines.append(bio)
		var strengths := _join_string_list(personality.get("strengths", []))
		if not strengths.is_empty():
			lines.append("Сильные стороны: %s" % strengths)
		var weaknesses := _join_string_list(personality.get("weaknesses", []))
		if not weaknesses.is_empty():
			lines.append("Слабые стороны: %s" % weaknesses)
		var preferences := _join_string_list(personality.get("preferences", []))
		if not preferences.is_empty():
			lines.append("Предпочтения: %s" % preferences)
		var traits := _format_score_map(personality.get("traits", {}), TRAIT_LABELS)
		if not traits.is_empty():
			lines.append("Черты: %s" % traits)
		var values := _format_score_map(personality.get("values", {}), VALUE_LABELS)
		if not values.is_empty():
			lines.append("Ценности: %s" % values)
	var state := _format_score_map(life.get("state", {}), STATE_LABELS)
	if not state.is_empty():
		lines.append("Состояние: %s" % state)
	var raw_goals: Variant = life.get("goals", [])
	var goal_lines: Array[String] = []
	if typeof(raw_goals) == TYPE_ARRAY:
		for goal in (raw_goals as Array):
			if typeof(goal) != TYPE_DICTIONARY:
				continue
			var goal_data: Dictionary = goal
			var status_key := String(goal_data.get("status", "active"))
			var status_label := String(GOAL_STATUS_LABELS.get(status_key, status_key))
			var goal_title := String(goal_data.get("title", "")).strip_edges()
			if goal_title.is_empty():
				goal_title = String(goal_data.get("id", "")).strip_edges()
			if goal_title.is_empty():
				goal_title = "Без названия"
			goal_lines.append("• %s — %d%% (%s)" % [goal_title, int(goal_data.get("progress", 0)), status_label])
	if goal_lines.is_empty():
		lines.append("Личные цели: пока нет.")
	else:
		lines.append("Личные цели:")
		lines.append_array(goal_lines)
	return "\n".join(lines)

func _format_score_map(raw: Variant, labels: Dictionary) -> String:
	if typeof(raw) != TYPE_DICTIONARY:
		return ""
	var source: Dictionary = raw
	var parts: Array[String] = []
	for key in labels.keys():
		if source.has(key):
			parts.append("%s %d" % [String(labels[key]), int(source[key])])
	for key in source.keys():
		if labels.has(key):
			continue
		var value: Variant = source[key]
		if typeof(value) == TYPE_INT or typeof(value) == TYPE_FLOAT:
			parts.append("%s %s" % [String(key), str(value)])
	return " · ".join(parts)

func _join_string_list(raw: Variant, separator: String = ", ") -> String:
	if typeof(raw) != TYPE_ARRAY:
		return ""
	var parts: Array[String] = []
	for item in (raw as Array):
		if typeof(item) == TYPE_STRING and not String(item).strip_edges().is_empty():
			parts.append(String(item).strip_edges())
	return separator.join(parts)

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
	var progressed := int(result.get("goals_progressed", 0))
	var completed := int(result.get("goals_completed", 0))
	if progressed > 0 or completed > 0:
		_append_log("Личные цели отряда: прогресс %d, завершено %d." % [progressed, completed])
	_on_save()

func _on_guild_day() -> void:
	if battle_running:
		return
	var report: Dictionary = session.simulate_guild_cycle(1)
	if not bool(report.get("ok", false)):
		_append_log("[color=#ff9d9d]Не удалось прожить день в гильдии: %s[/color]" % _guild_failure_label(String(report.get("reason", ""))))
		_refresh_ui()
		return
	_append_log("[color=#7ed8e8]День гильдии %d[/color]" % session.guild_time)
	var raw_events: Variant = report.get("events", [])
	if typeof(raw_events) == TYPE_ARRAY:
		for event in (raw_events as Array):
			if typeof(event) == TYPE_DICTIONARY:
				_append_log(_format_guild_event(event))
	var progressed := int(report.get("goals_progressed", 0))
	var completed := int(report.get("goals_completed", 0))
	if progressed > 0 or completed > 0:
		_append_log("Личные цели отряда: прогресс %d, завершено %d." % [progressed, completed])
	_on_save()

func _string_or_empty(value: Variant) -> String:
	if typeof(value) == TYPE_STRING:
		return String(value)
	return ""

func _format_guild_event(event: Dictionary) -> String:
	var hero_name := _string_or_empty(event.get("hero_name", "")).strip_edges()
	if hero_name.is_empty():
		hero_name = "Герой"
	var activity_label := _string_or_empty(event.get("label", "")).strip_edges()
	if activity_label.is_empty():
		activity_label = _string_or_empty(event.get("type", "")).strip_edges()
	if activity_label.is_empty():
		activity_label = "занятие"
	var line := "%s: %s" % [hero_name, activity_label]
	var partner_id := _string_or_empty(event.get("partner_id", ""))
	if not partner_id.is_empty():
		var partner_name := _hero_name_by_id(partner_id)
		if not partner_name.is_empty():
			line += " (в паре: %s)" % partner_name
	var explanation := _string_or_empty(event.get("explanation", ""))
	if not explanation.is_empty():
		line += " — %s" % explanation
	var goal_parts: Array[String] = []
	var handled_completed := {}
	var raw_goals: Variant = event.get("goals_progressed", [])
	if typeof(raw_goals) == TYPE_ARRAY:
		for entry in (raw_goals as Array):
			if typeof(entry) != TYPE_DICTIONARY:
				continue
			var goal_entry: Dictionary = entry
			var goal_id := _string_or_empty(goal_entry.get("id", ""))
			var goal_title := _goal_title_for_event(_string_or_empty(event.get("hero_id", "")), goal_id)
			if bool(goal_entry.get("completed", false)):
				handled_completed[goal_id] = true
				goal_parts.append("цель «%s» выполнена" % goal_title)
			else:
				goal_parts.append("цель «%s»: %d%%" % [goal_title, int(goal_entry.get("progress", 0))])
	var raw_completed: Variant = event.get("goals_completed", [])
	if typeof(raw_completed) == TYPE_ARRAY:
		for entry in (raw_completed as Array):
			if typeof(entry) != TYPE_STRING:
				continue
			var completed_id := String(entry)
			if handled_completed.has(completed_id):
				continue
			handled_completed[completed_id] = true
			goal_parts.append("цель «%s» выполнена" % _goal_title_for_event(_string_or_empty(event.get("hero_id", "")), completed_id))
	if not goal_parts.is_empty():
		line += " (%s)" % "; ".join(goal_parts)
	return line

func _goal_title_for_event(hero_id: String, goal_id: String) -> String:
	var goal_title := _goal_title_by_id(hero_id, goal_id)
	if goal_title.is_empty():
		goal_title = goal_id
	if goal_title.is_empty():
		goal_title = "Без названия"
	return goal_title

func _hero_name_by_id(hero_id: String) -> String:
	for hero in heroes:
		if String(hero.get("id", "")) == hero_id:
			return String(hero.get("name", ""))
	return ""

func _goal_title_by_id(hero_id: String, goal_id: String) -> String:
	for hero in heroes:
		if String(hero.get("id", "")) != hero_id:
			continue
		var raw_life: Variant = hero.get("life", null)
		if typeof(raw_life) != TYPE_DICTIONARY:
			return ""
		var raw_goals: Variant = (raw_life as Dictionary).get("goals", [])
		if typeof(raw_goals) != TYPE_ARRAY:
			return ""
		for goal in (raw_goals as Array):
			if typeof(goal) == TYPE_DICTIONARY and String((goal as Dictionary).get("id", "")) == goal_id:
				return String((goal as Dictionary).get("title", ""))
		return ""
	return ""

func _guild_failure_label(reason: String) -> String:
	return String(GUILD_FAILURE_LABELS.get(reason, reason))

func _append_log(message: String) -> void:
	log_box.append_text(message + "\n")

func _on_save() -> void:
	var saved_ok: bool = session.save_progress()
	if saved_ok:
		_append_log("Прогресс сохранён.")
	else:
		_append_log("[color=#ff9d9d]Не удалось сохранить прогресс: %s[/color]" % session.save_repository.last_save_error)
	_refresh_ui()
