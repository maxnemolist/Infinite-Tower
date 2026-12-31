extends Control

const Battle = preload("res://scripts/combat/battle_manager.gd")
const SaveManager = preload("res://scripts/core/save_manager.gd")

var battle: Battle
var save_manager := SaveManager.new()
var heroes: Array[Dictionary] = []
var floor_number := 1
var gold := 100
var battle_running := false
var battle_speed := 1.0
var load_notice := ""

var status_label: Label
var log_box: RichTextLabel
var hero_container: VBoxContainer
var enemy_container: VBoxContainer
var start_button: Button
var skill_button: Button
var pause_button: Button
var speed_button: Button

func _ready() -> void:
	_load_or_create_game()
	_build_ui()
	_refresh_ui()
	if not load_notice.is_empty():
		_append_log(load_notice)

func _load_or_create_game() -> void:
	load_notice = ""
	var saved: Dictionary = save_manager.load_game()
	if saved.is_empty():
		_create_starting_party()
		load_notice = _build_load_notice()
		return
	heroes.clear()
	var loaded_heroes: Variant = saved.get("heroes", [])
	if typeof(loaded_heroes) == TYPE_ARRAY:
		for hero_data in loaded_heroes:
			if typeof(hero_data) == TYPE_DICTIONARY:
				var hero: Dictionary = hero_data
				heroes.append(hero)
	if heroes.is_empty():
		_create_starting_party()
		load_notice = _build_load_notice()
		return
	floor_number = maxi(1, int(saved.get("floor", 1)))
	gold = maxi(0, int(saved.get("gold", 100)))
	if save_manager.last_load_status == SaveManager.LOAD_RECOVERED_FROM_BACKUP:
		load_notice = _build_load_notice()

func _create_starting_party() -> void:
	heroes = [
		_make_hero("h001", "Рейн", "Воин", 145, 22, 8),
		_make_hero("h002", "Лира", "Лучник", 95, 27, 3),
		_make_hero("h003", "Элвин", "Маг", 82, 31, 2),
		_make_hero("h004", "Мира", "Поддержка", 105, 12, 4),
		_make_hero("h005", "Бран", "Страж", 190, 15, 13)
	]

func _build_load_notice() -> String:
	match save_manager.last_load_status:
		SaveManager.LOAD_RECOVERED_FROM_BACKUP:
			return "[color=#f6cf83]Основное сохранение отсутствует или повреждено — загружена резервная копия.[/color]"
		SaveManager.LOAD_CORRUPT, SaveManager.LOAD_INVALID_STRUCTURE:
			if save_manager.last_archived_path != "":
				return "[color=#ff9d9d]Сохранение повреждено и не может быть загружено. Копия файла сохранена: %s. Начата новая игра.[/color]" % save_manager.last_archived_path
			return "[color=#ff9d9d]Сохранение повреждено и не может быть загружено. Начата новая игра.[/color]"
		SaveManager.LOAD_UNSUPPORTED_VERSION:
			if save_manager.last_archived_path != "":
				return "[color=#f6cf83]Версия сохранения %d не поддерживается. Копия файла сохранена: %s. Начата новая игра.[/color]" % [save_manager.last_found_version, save_manager.last_archived_path]
			return "[color=#f6cf83]Версия сохранения %d не поддерживается. Начата новая игра.[/color]" % save_manager.last_found_version
		SaveManager.LOAD_READ_ERROR:
			return "[color=#ff9d9d]Не удалось прочитать сохранение. Начата новая игра.[/color]"
	return ""

func _make_hero(id: String, hero_name: String, hero_class: String, hp: int, attack: int, defense: int) -> Dictionary:
	return {"id": id, "name": hero_name, "class": hero_class, "level": 1, "hp": hp, "max_hp": hp, "attack": attack, "defense": defense, "alive": true, "xp": 0}

func _build_ui() -> void:
	var root := VBoxContainer.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_theme_constant_override("separation", 14)
	root.add_theme_constant_override("margin_left", 28)
	root.add_theme_constant_override("margin_right", 28)
	root.add_theme_constant_override("margin_top", 22)
	root.add_theme_constant_override("margin_bottom", 22)
	add_child(root)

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
	hero_container = VBoxContainer.new()
	hero_container.add_theme_constant_override("separation", 8)
	party_panel.add_child(hero_container)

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
	controls.custom_minimum_size.x = 220
	columns.add_child(controls)
	start_button = _make_button("Начать бой", _on_start_battle)
	controls.add_child(start_button)
	pause_button = _make_button("Пауза", _on_pause)
	controls.add_child(pause_button)
	speed_button = _make_button("Скорость: x1", _on_speed)
	controls.add_child(speed_button)
	skill_button = _make_button("Тактический приказ", _on_skill)
	controls.add_child(skill_button)
	var save_button := _make_button("Сохранить", _on_save)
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

func _make_button(caption: String, callback: Callable) -> Button:
	var button := Button.new()
	button.text = caption
	button.custom_minimum_size.y = 42
	button.pressed.connect(callback)
	return button

func _refresh_ui() -> void:
	status_label.text = "Этаж %d   •   Золото %d" % [floor_number, gold]
	for child in hero_container.get_children():
		child.queue_free()
	for hero in heroes:
		var card := Label.new()
		var alive_text := "В строю" if hero.get("alive", true) else "Выведен из строя"
		card.text = "%s · %s\nУР. %d   HP %d/%d   ATK %d   DEF %d\n%s" % [hero.name, hero.get("class", "Герой"), hero.level, hero.hp, hero.max_hp, hero.attack, hero.defense, alive_text]
		card.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		hero_container.add_child(card)
	if battle == null:
		_update_enemies([])

func _update_enemies(enemies: Array) -> void:
	for child in enemy_container.get_children():
		child.queue_free()
	if enemies.is_empty():
		var empty := Label.new()
		empty.text = "Впереди пока тихо. Начните испытание, чтобы встретить противников."
		empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		enemy_container.add_child(empty)
		return
	for enemy in enemies:
		var line := Label.new()
		line.text = "%s   HP %d/%d   ATK %d" % [enemy.name, maxi(0, enemy.hp), enemy.max_hp, enemy.attack]
		enemy_container.add_child(line)

func _on_start_battle() -> void:
	if battle_running:
		return
	battle = Battle.new()
	battle.setup(heroes, floor_number)
	battle.battle_event.connect(_on_battle_event)
	battle.state_changed.connect(_on_battle_state_changed)
	battle.battle_finished.connect(_on_battle_finished)
	battle_running = true
	log_box.clear()
	_update_enemies(battle.enemies)
	start_button.disabled = true
	battle.start()

func _process(delta: float) -> void:
	if battle_running and battle != null and not battle.paused:
		battle.advance(delta * battle_speed)
		_update_enemies(battle.enemies)

func _on_pause() -> void:
	if battle == null or not battle_running:
		return
	battle.paused = not battle.paused
	pause_button.text = "Продолжить" if battle.paused else "Пауза"

func _on_speed() -> void:
	battle_speed = 2.0 if is_equal_approx(battle_speed, 1.0) else 1.0
	speed_button.text = "Скорость: x%d" % int(battle_speed)

func _on_skill() -> void:
	if battle == null or not battle_running:
		_append_log("Тактический приказ доступен во время боя.")
		return
	battle.issue_focus_order()

func _on_battle_event(event: Dictionary) -> void:
	var message := _format_battle_event(event)
	if not message.is_empty():
		_append_log(message)

func _format_battle_event(event: Dictionary) -> String:
	match String(event.get("type", "")):
		"battle_started":
			return "Испытание этажа %d началось." % int(event.get("floor", 1))
		"hero_attack":
			return "[color=#9ed8ff]%s[/color] наносит %d урона: %s." % [String(event.get("actor", "")), int(event.get("damage", 0)), String(event.get("target", ""))]
		"enemy_defeated":
			return "[color=#f6cf83]%s повержен.[/color]" % String(event.get("target", ""))
		"enemy_attack":
			return "%s атакует %s: %d урона." % [String(event.get("actor", "")), String(event.get("target", "")), int(event.get("damage", 0))]
		"hero_defeated":
			return "[color=#ff9d9d]%s выведен из строя![/color]" % String(event.get("target", ""))
		"focus_order":
			return "[color=#7ed8e8]Приказ: сосредоточить атаки на первой доступной цели![/color]"
	return ""

func _on_battle_state_changed() -> void:
	if battle != null:
		_update_enemies(battle.enemies)

func _on_battle_finished(victory: bool) -> void:
	battle_running = false
	start_button.disabled = false
	pause_button.text = "Пауза"
	for hero in heroes:
		hero.hp = hero.max_hp
		hero.alive = true
	if victory:
		gold += 30 + floor_number * 5
		floor_number += 1
		_append_log("Победа! Получено золото. Открыт следующий этаж.")
	else:
		_append_log("Отряд не смог завершить испытание. Попробуйте снова.")
	_refresh_ui()
	_on_save()

func _append_log(message: String) -> void:
	log_box.append_text(message + "\n")

func _on_save() -> void:
	var saved_ok: bool = save_manager.save_game({"heroes": heroes, "floor": floor_number, "gold": gold})
	if saved_ok:
		_append_log("Прогресс сохранён.")
	else:
		_append_log("[color=#ff9d9d]Не удалось сохранить прогресс: %s[/color]" % save_manager.last_save_error)
	_refresh_ui()
