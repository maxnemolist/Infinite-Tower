extends Control

const Battle = preload("res://scripts/combat/battle_manager.gd")
const BattleRulesLoader = preload("res://scripts/infrastructure/battle_rules_loader.gd")
const EventLogFormatter = preload("res://scripts/presentation/event_log_formatter.gd")
const GameSession = preload("res://scripts/application/game_session.gd")
const GameView = preload("res://scripts/presentation/ui/game_view.gd")
const HeroCollectionFormatter = preload("res://scripts/presentation/hero_collection_formatter.gd")
const HeroLifeFormatter = preload("res://scripts/presentation/hero_life_formatter.gd")
const HubFormatter = preload("res://scripts/presentation/hub_formatter.gd")
const MissionFormatter = preload("res://scripts/presentation/mission_formatter.gd")
const RpgProfileFormatter = preload("res://scripts/presentation/rpg_profile_formatter.gd")
const InputAdapter = preload("res://scripts/input/input_adapter.gd")
const SaveManager = preload("res://scripts/core/save_manager.gd")

var battle: Battle
var session := GameSession.new()
var input_adapter := InputAdapter.new()
var battle_rules_loader := BattleRulesLoader.new()
var event_log_formatter := EventLogFormatter.new()
var hero_collection_formatter := HeroCollectionFormatter.new()
var hero_life_formatter := HeroLifeFormatter.new()
var hub_formatter := HubFormatter.new()
var mission_formatter := MissionFormatter.new()
var rpg_profile_formatter := RpgProfileFormatter.new()
var view: GameView
var battle_rules: Dictionary = {}
var battle_running := false
var battle_speed := 1.0
# Seed боя: 0 — случайный (обычная игра), ненулевой — детерминированный (тесты/реплеи).
var battle_seed := 0
var selected_hero_id := ""
# Выбранная точка хаба-лобби (id из data/hub_locations.json).
var hub_selected_location := ""
# Арена удерживает финальный кадр боя (поверженные враги, последний удар,
# баннер результата), пока игрок не начнёт следующее действие/бой.
var _arena_hold_result := false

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

# Узлы UI принадлежат представлению (GameView); свойства оставлены для
# контроллера и существующих тестов/вызовов и делегируют в GameView.
var status_label: Label:
	get:
		return view.status_label if view != null else null
var log_box: RichTextLabel:
	get:
		return view.log_box if view != null else null
var hero_container: VBoxContainer:
	get:
		return view.hero_container if view != null else null
var hero_detail_label: Label:
	get:
		return view.hero_detail_label if view != null else null
var collection_container: VBoxContainer:
	get:
		return view.collection_container if view != null else null
var collection_summary_label: Label:
	get:
		return view.collection_summary_label if view != null else null
var enemy_container: VBoxContainer:
	get:
		return view.enemy_container if view != null else null
var start_button: Button:
	get:
		return view.start_button if view != null else null
var focus_button: Button:
	get:
		return view.focus_button if view != null else null
var pause_button: Button:
	get:
		return view.pause_button if view != null else null
var speed_button: Button:
	get:
		return view.speed_button if view != null else null
var guild_day_button: Button:
	get:
		return view.guild_day_button if view != null else null
var summon_button: Button:
	get:
		return view.summon_button if view != null else null
var summon_multi_button: Button:
	get:
		return view.summon_multi_button if view != null else null
var claim_missions_button: Button:
	get:
		return view.claim_missions_button if view != null else null
var mission_label: Label:
	get:
		return view.mission_label if view != null else null
var buy_button: Button:
	get:
		return view.buy_button if view != null else null
var sell_button: Button:
	get:
		return view.sell_button if view != null else null
var transfer_button: Button:
	get:
		return view.transfer_button if view != null else null
var promote_button: Button:
	get:
		return view.promote_button if view != null else null
var demote_button: Button:
	get:
		return view.demote_button if view != null else null
var praise_button: Button:
	get:
		return view.praise_button if view != null else null
var reprimand_button: Button:
	get:
		return view.reprimand_button if view != null else null
var rest_button: Button:
	get:
		return view.rest_button if view != null else null
var save_button: Button:
	get:
		return view.save_button if view != null else null
var hub_toggle_button: Button:
	get:
		return view.hub_toggle_button if view != null else null
var hub_lobby: Control:
	get:
		return view.hub_lobby if view != null else null
var hub_actions_row: HBoxContainer:
	get:
		return view.hub_actions_row if view != null else null

func _ready() -> void:
	input_adapter.command_requested.connect(_on_command_requested)
	session.load_or_create()
	# Правила боя — из сессии (единый источник с гейтингом и наградами;
	# при недоступном файле используется согласованный fallback).
	battle_rules = session.get_battle_rules()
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

func _unhandled_input(event: InputEvent) -> void:
	if input_adapter.handle_key_event(event) and is_inside_tree():
		get_viewport().set_input_as_handled()

func _build_ui() -> void:
	view = GameView.new()
	view.hero_selected.connect(_select_hero)
	view.hub_location_selected.connect(_on_hub_location_selected)
	view.build(self, input_adapter)
	# Подписи кнопок призыва/наград зависят от загруженного контента.
	view.summon_button.text = _summon_button_caption(false)
	view.summon_multi_button.text = _summon_button_caption(true)
	view.claim_missions_button.text = _claim_missions_caption(0)

## Применяет адаптивную раскладку/ safe area к заданному размеру viewport
## (используется тестами и при изменении размера окна).
func apply_viewport_size(viewport_size: Vector2, safe_area: Rect2i = Rect2i(), screen_rect: Rect2i = Rect2i()) -> void:
	if view == null:
		return
	view.apply_viewport_size(viewport_size, safe_area, screen_rect)

func layout_mode() -> String:
	return view.layout_mode if view != null else "wide"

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
		InputAdapter.CMD_SUMMON:
			_on_summon(false)
		InputAdapter.CMD_SUMMON_MULTI:
			_on_summon(true)
		InputAdapter.CMD_CLAIM_MISSIONS:
			_on_claim_missions()
		InputAdapter.CMD_BUY_ITEM:
			_on_buy_item()
		InputAdapter.CMD_SELL_ITEM:
			_on_sell_item()
		InputAdapter.CMD_TRANSFER_ITEM:
			_on_transfer_item()
		InputAdapter.CMD_PROMOTE_RESERVE:
			_on_promote_reserve()
		InputAdapter.CMD_DEMOTE_PARTY:
			_on_demote_party()
		InputAdapter.CMD_PRAISE:
			_on_commander_action("praise")
		InputAdapter.CMD_REPRIMAND:
			_on_commander_action("reprimand")
		InputAdapter.CMD_REST:
			_on_commander_action("rest")
		InputAdapter.CMD_TOGGLE_HUB:
			_toggle_hub()
		InputAdapter.CMD_CLOSE_HUB:
			_close_hub()
		InputAdapter.CMD_SAVE:
			_release_arena_result_hold()
			_on_save()

func _refresh_ui() -> void:
	if view == null:
		return
	_ensure_selected_hero()
	if session.is_solo_phase():
		view.set_status("Сольный этаж %d/%d   •   Этаж %d   •   Золото %d   •   Гильдия: день %d" % [floor_number, session.get_solo_floor_limit(), floor_number, gold, session.guild_time])
	else:
		view.set_status("Этаж %d   •   Золото %d   •   Гильдия: день %d" % [floor_number, gold, session.guild_time])
	if battle != null and battle_running:
		_refresh_hero_cards(battle.party)
		_update_enemies(battle.enemies)
		_refresh_arena_roster(battle.party, battle.enemies)
	else:
		_refresh_hero_cards(heroes)
		_update_enemies([])
		if not _arena_hold_result:
			_refresh_arena_roster(heroes, [])
	_refresh_hero_detail()
	_refresh_collection()
	_refresh_missions()
	_refresh_controls()
	if view.is_hub_visible():
		_refresh_hub()

func _refresh_collection() -> void:
	if view == null:
		return
	var entries := session.get_collection_view()
	view.set_collection_summary(hero_collection_formatter.format_panel(entries, SaveManager.MAX_PARTY_SIZE, SaveManager.MAX_RESERVE_SIZE))
	view.render_collection(entries, selected_hero_id)

func _refresh_missions() -> void:
	if view == null or mission_label == null:
		return
	view.set_mission_text(mission_formatter.format_panel(session.get_missions_view()))

func _refresh_controls() -> void:
	start_button.disabled = battle_running
	pause_button.disabled = not battle_running
	speed_button.disabled = not battle_running
	focus_button.disabled = not battle_running or (battle != null and battle.focus_order)
	guild_day_button.disabled = battle_running
	var guild_locked: bool = session.is_guild_locked()
	var lock_hint: String = session.guild_lock_hint()
	summon_button.disabled = battle_running or guild_locked
	summon_multi_button.disabled = battle_running or guild_locked
	summon_button.text = _locked_caption(_summon_button_caption(false), guild_locked)
	summon_multi_button.text = _locked_caption(_summon_button_caption(true), guild_locked)
	summon_button.tooltip_text = lock_hint if guild_locked else ""
	summon_multi_button.tooltip_text = lock_hint if guild_locked else ""
	var claimable_missions := session.get_claimable_mission_count()
	claim_missions_button.text = _locked_caption(_claim_missions_caption(claimable_missions), guild_locked)
	claim_missions_button.disabled = battle_running or guild_locked or claimable_missions <= 0
	claim_missions_button.tooltip_text = lock_hint if guild_locked else ""
	var selected_hero := _selected_hero()
	var selected_id := _hero_id(selected_hero)
	var selected_in_party := _selected_hero_in_party()
	var selected_in_reserve := _selected_hero_in_reserve()
	# Действия с инвентарём/командиром доступны только для героя отряда:
	# герой в резерве не участвует в бою и гильдейских назначениях.
	var hero_action_disabled := battle_running or selected_hero.is_empty() or selected_id.is_empty() or not selected_in_party
	buy_button.disabled = hero_action_disabled
	sell_button.disabled = hero_action_disabled
	transfer_button.disabled = hero_action_disabled or session.heroes.size() < 2 or _next_transfer_target_id(selected_id).is_empty()
	praise_button.disabled = hero_action_disabled
	reprimand_button.disabled = hero_action_disabled
	rest_button.disabled = hero_action_disabled
	var selection_missing := selected_hero.is_empty() or selected_id.is_empty()
	promote_button.disabled = battle_running or guild_locked or selection_missing or not selected_in_reserve or session.heroes.size() >= SaveManager.MAX_PARTY_SIZE
	demote_button.disabled = battle_running or guild_locked or selection_missing or not selected_in_party or session.heroes.size() <= 1 or session.reserve.size() >= SaveManager.MAX_RESERVE_SIZE
	promote_button.text = _locked_caption("Взять в отряд", guild_locked)
	demote_button.text = _locked_caption("В резерв", guild_locked)
	promote_button.tooltip_text = lock_hint if guild_locked else ""
	demote_button.tooltip_text = lock_hint if guild_locked else ""
	if hub_toggle_button != null:
		hub_toggle_button.disabled = battle_running

# Подпись кнопки, закрытой до открытия гильдии: «<действие> (после этажа N)».
func _locked_caption(base_caption: String, guild_locked: bool) -> String:
	if not guild_locked:
		return base_caption
	return "%s (после этажа %d)" % [base_caption, session.get_solo_floor_limit()]

func _refresh_hero_cards(display_heroes: Array[Dictionary]) -> void:
	if view == null:
		return
	view.render_hero_cards(display_heroes, selected_hero_id)

func _select_hero(hero_id: String) -> void:
	var normalized_id := hero_id.strip_edges()
	if normalized_id.is_empty():
		return
	_release_arena_result_hold()
	selected_hero_id = normalized_id
	_refresh_hero_detail()
	_apply_hero_selection_highlight()
	_refresh_controls()

func _apply_hero_selection_highlight() -> void:
	if view == null:
		return
	var display_heroes: Array = heroes
	if battle != null and battle_running:
		display_heroes = battle.party
	view.highlight_selected(display_heroes, selected_hero_id)
	view.highlight_collection_selected(session.get_collection_view(), selected_hero_id)

func _ensure_selected_hero() -> void:
	for hero in heroes:
		if _hero_id(hero) == selected_hero_id:
			return
	for hero in session.reserve:
		if _hero_id(hero) == selected_hero_id:
			return
	selected_hero_id = ""
	if not heroes.is_empty():
		selected_hero_id = _hero_id(heroes[0])
	elif not session.reserve.is_empty():
		selected_hero_id = _hero_id(session.reserve[0])

func _refresh_hero_detail() -> void:
	if view == null or hero_detail_label == null:
		return
	var hero := _selected_hero()
	if hero.is_empty():
		view.set_hero_detail("Нет героев.")
		return
	var context := {"heroes": heroes}
	var initiative := _selected_hero_initiative()
	if not initiative.is_empty():
		context["initiative"] = initiative
	var life_detail := _format_hero_life(hero, context)
	var rpg_detail := rpg_profile_formatter.format(hero, session.get_rpg_catalogs())
	view.set_hero_detail(
		"%s\n\n%s" % [life_detail, rpg_detail],
		String(hero.get("id", "")),
		String(hero.get("class", "")),
		String(hero.get("rarity", ""))
	)

func _selected_hero_initiative() -> Dictionary:
	if selected_hero_id.is_empty():
		return {}
	var suggestions: Array[Dictionary] = session.suggest_party_initiatives(session.get_guild_activities())
	for suggestion in suggestions:
		if String(suggestion.get("hero_id", "")) == selected_hero_id:
			var initiative: Variant = suggestion.get("initiative", {})
			if typeof(initiative) == TYPE_DICTIONARY:
				return initiative
			return {}
	return {}

func _selected_hero() -> Dictionary:
	for hero in heroes:
		if _hero_id(hero) == selected_hero_id:
			return hero
	for hero in session.reserve:
		if _hero_id(hero) == selected_hero_id:
			return hero
	return {}

func _selected_hero_in_party() -> bool:
	if selected_hero_id.is_empty():
		return false
	for hero in heroes:
		if _hero_id(hero) == selected_hero_id:
			return true
	return false

func _selected_hero_in_reserve() -> bool:
	if selected_hero_id.is_empty():
		return false
	for hero in session.reserve:
		if _hero_id(hero) == selected_hero_id:
			return true
	return false

func _hero_id(hero: Dictionary) -> String:
	return String(hero.get("id", "")).strip_edges()

func _update_enemies(enemies: Array) -> void:
	if view == null:
		return
	view.render_enemies(enemies)

# --- Графическая боевая арена: подготовка данных для представления ---------

func _refresh_arena_roster(source_heroes: Array, source_enemies: Array) -> void:
	if view == null:
		return
	view.sync_arena_roster(_arena_heroes(source_heroes), _arena_enemies(source_enemies), floor_number)

# Снимает удержание финального кадра боя и возвращает предпросмотр отряда.
func _release_arena_result_hold() -> void:
	if not _arena_hold_result:
		return
	_arena_hold_result = false
	if view != null and not battle_running:
		_refresh_arena_roster(heroes, [])

func _arena_heroes(source: Array) -> Array:
	var result: Array = []
	for item in source:
		if typeof(item) != TYPE_DICTIONARY:
			continue
		var hero: Dictionary = item
		var max_hp := int(hero.get("max_hp", hero.get("hp", 1)))
		if max_hp < 1:
			max_hp = 1
		var hp := clampi(int(hero.get("hp", max_hp)), 0, max_hp)
		var alive := hp > 0
		if typeof(hero.get("alive")) == TYPE_BOOL:
			alive = bool(hero.get("alive")) and hp > 0
		result.append({
			"id": String(hero.get("id", "")),
			"name": String(hero.get("name", "Герой")),
			"class": String(hero.get("class", "")),
			"rarity": String(hero.get("rarity", "")),
			"hp": hp,
			"max_hp": max_hp,
			"alive": alive,
		})
	return result

func _arena_enemies(source: Array) -> Array:
	var result: Array = []
	for item in source:
		if typeof(item) != TYPE_DICTIONARY:
			continue
		var enemy: Dictionary = item
		var max_hp := int(enemy.get("max_hp", enemy.get("hp", 1)))
		if max_hp < 1:
			max_hp = 1
		var hp := clampi(int(enemy.get("hp", max_hp)), 0, max_hp)
		result.append({
			"id": String(enemy.get("id", "")),
			"name": String(enemy.get("name", "Противник")),
			"hp": hp,
			"max_hp": max_hp,
			"alive": hp > 0,
		})
	return result

# --- Хаб-лобби: открытие/закрытие, выбор точки, действия --------------------

func _toggle_hub() -> void:
	if view == null:
		return
	if view.is_hub_visible():
		_close_hub()
	else:
		_open_hub()

func _open_hub() -> void:
	if view == null or battle_running:
		return
	_release_arena_result_hold()
	# Журнал хаба ведётся заново для каждого визита (без накопления истории).
	view.clear_hub_log()
	view.set_hub_visible(true)
	var default_location := _hub_default_location()
	if not default_location.is_empty():
		_select_hub_location(default_location, true)
	else:
		_refresh_hub()

func _close_hub() -> void:
	if view == null or not view.is_hub_visible():
		return
	view.set_hub_visible(false)
	_refresh_ui()

func _on_hub_location_selected(location_id: String) -> void:
	_select_hub_location(location_id, true)

# Отмечает точку хаба выбранной/посещённой, сохраняет состояние (без записи
# «Прогресс сохранён.» в журнал) и обновляет оверлей. При отказе домена
# выводит причину и не меняет состояние.
func _select_hub_location(location_id: String, announce: bool) -> void:
	var requested_id := location_id.strip_edges()
	# Закрытую точку (до открытия гильдии) можно выбрать для просмотра
	# подсказки, но она не отмечается посещённой и не пишется в сейв/журнал.
	var preview_view: Dictionary = session.get_hub_view()
	var raw_preview_locations: Variant = preview_view.get("locations", [])
	var preview_locations: Array = raw_preview_locations if typeof(raw_preview_locations) == TYPE_ARRAY else []
	var preview_entry := _hub_location_entry(preview_locations, requested_id)
	if not preview_entry.is_empty() and bool(preview_entry.get("locked", false)):
		hub_selected_location = requested_id
		_refresh_hub()
		return
	var result: Dictionary = session.visit_hub_location(requested_id)
	if not bool(result.get("ok", false)):
		if announce:
			_append_log("[color=#ff9d9d]Не удалось открыть точку хаба: %s[/color]" % hub_formatter.failure_label(String(result.get("reason", ""))))
		_refresh_hub()
		return
	var resolved_id := String(result.get("location_id", location_id)).strip_edges()
	hub_selected_location = resolved_id
	if bool(result.get("changed", false)):
		session.save_progress()
	if announce and bool(result.get("first_visit", false)):
		var raw_locations: Variant = session.get_hub_view().get("locations", [])
		var locations: Array = raw_locations if typeof(raw_locations) == TYPE_ARRAY else []
		var entry := _hub_location_entry(locations, resolved_id)
		_append_log(hub_formatter.format_first_visit(hub_formatter.location_name(entry)))
	_refresh_hub()

func _hub_default_location() -> String:
	var hub_view: Dictionary = session.get_hub_view()
	if hub_view.is_empty():
		return ""
	var raw_locations: Variant = hub_view.get("locations", [])
	var locations: Array = raw_locations if typeof(raw_locations) == TYPE_ARRAY else []
	var last_location := String(hub_view.get("last_location", "")).strip_edges()
	var last_entry := _hub_location_entry(locations, last_location)
	if not last_entry.is_empty() and not bool(last_entry.get("locked", false)):
		return last_location
	# По умолчанию выбирается первая ДОСТУПНАЯ точка (в сольной фазе —
	# таверна, а не закрытый Круг Призыва).
	for raw_location in locations:
		if typeof(raw_location) != TYPE_DICTIONARY:
			continue
		var location: Dictionary = raw_location
		if bool(location.get("locked", false)):
			continue
		var location_id := String(location.get("id", "")).strip_edges()
		if not location_id.is_empty():
			return location_id
	if not last_entry.is_empty():
		return last_location
	for raw_location in locations:
		if typeof(raw_location) != TYPE_DICTIONARY:
			continue
		var location_id := String((raw_location as Dictionary).get("id", "")).strip_edges()
		if not location_id.is_empty():
			return location_id
	return ""

func _hub_location_entry(locations: Array, location_id: String) -> Dictionary:
	var normalized_id := location_id.strip_edges()
	if normalized_id.is_empty():
		return {}
	for raw_location in locations:
		if typeof(raw_location) != TYPE_DICTIONARY:
			continue
		var location: Dictionary = raw_location
		if String(location.get("id", "")).strip_edges() == normalized_id:
			return location
	return {}

# Обновляет оверлей хаба из представления сессии: шапка, точки/жители,
# выбранная точка и её действия. Вызывается при открытии, выборе точки и
# каждом `_refresh_ui` (включая автосохранение после действий).
func _refresh_hub() -> void:
	if view == null or not view.is_hub_visible():
		return
	var hub_view: Dictionary = session.get_hub_view()
	if hub_view.is_empty():
		hub_selected_location = ""
		view.set_hub_data({}, {"title": hub_formatter.hub_name({}), "tagline": "", "summary": ""})
		view.set_hub_selection("", {
			"name": "Хаб недоступен",
			"description": "Локации хаба не загружены. Проверьте data/hub_locations.json.",
			"residents": "",
			"actions": []
		})
		return
	var hub_meta: Dictionary = {}
	var raw_hub: Variant = hub_view.get("hub", {})
	if typeof(raw_hub) == TYPE_DICTIONARY:
		hub_meta = raw_hub
	var summary: Dictionary = {}
	var raw_summary: Variant = hub_view.get("summary", {})
	if typeof(raw_summary) == TYPE_DICTIONARY:
		summary = raw_summary
	view.set_hub_data(hub_view, {
		"title": hub_formatter.hub_name(hub_meta),
		"tagline": hub_formatter.hub_tagline(hub_meta),
		"summary": hub_formatter.format_summary(summary)
	})
	var raw_locations: Variant = hub_view.get("locations", [])
	var locations: Array = raw_locations if typeof(raw_locations) == TYPE_ARRAY else []
	var entry := _hub_location_entry(locations, hub_selected_location)
	if entry.is_empty():
		hub_selected_location = _hub_default_location()
		entry = _hub_location_entry(locations, hub_selected_location)
	if entry.is_empty():
		view.set_hub_selection("", {
			"name": "Выберите точку на карте",
			"description": "",
			"residents": "",
			"actions": []
		})
		return
	var solo_limit: int = session.get_solo_floor_limit()
	var entry_locked := bool(entry.get("locked", false))
	var actions: Array[Dictionary] = []
	if entry_locked:
		actions = hub_formatter.locked_actions(solo_limit)
	else:
		actions = hub_formatter.action_buttons(String(entry.get("action", "none")))
		for action in actions:
			action["disabled"] = _hub_action_disabled(String(action.get("command", "")))
	view.set_hub_selection(hub_selected_location, {
		"name": hub_formatter.location_name(entry),
		"description": hub_formatter.format_locked_description(entry, solo_limit) if entry_locked else hub_formatter.format_description(entry),
		"residents": hub_formatter.format_residents(entry),
		"actions": actions
	})

# Доступность действия хаба повторяет условия основных кнопок управления:
# недоступные действия показываются disabled, а не «молча» игнорируются.
func _hub_action_disabled(command: String) -> bool:
	var selected_hero := _selected_hero()
	var selected_id := _hero_id(selected_hero)
	var selection_missing := selected_hero.is_empty() or selected_id.is_empty()
	var selected_in_party := _selected_hero_in_party()
	var selected_in_reserve := _selected_hero_in_reserve()
	var hero_action_disabled := battle_running or selection_missing or not selected_in_party
	var guild_locked: bool = session.is_guild_locked()
	match command:
		InputAdapter.CMD_SUMMON, InputAdapter.CMD_SUMMON_MULTI:
			return battle_running or guild_locked
		InputAdapter.CMD_GUILD_DAY, InputAdapter.CMD_START_BATTLE:
			return battle_running
		InputAdapter.CMD_REST, InputAdapter.CMD_BUY_ITEM, InputAdapter.CMD_SELL_ITEM:
			return hero_action_disabled
		InputAdapter.CMD_TRANSFER_ITEM:
			return hero_action_disabled or session.heroes.size() < 2 or _next_transfer_target_id(selected_id).is_empty()
		InputAdapter.CMD_CLAIM_MISSIONS:
			return battle_running or guild_locked or session.get_claimable_mission_count() <= 0
		InputAdapter.CMD_PROMOTE_RESERVE:
			return battle_running or guild_locked or selection_missing or not selected_in_reserve or session.heroes.size() >= SaveManager.MAX_PARTY_SIZE
		InputAdapter.CMD_DEMOTE_PARTY:
			return battle_running or guild_locked or selection_missing or not selected_in_party or session.heroes.size() <= 1 or session.reserve.size() >= SaveManager.MAX_RESERVE_SIZE
	return false

func _on_start_battle() -> void:
	if battle_running:
		return
	if view != null and view.is_hub_visible():
		view.set_hub_visible(false)
		view.clear_hub_log()
	_arena_hold_result = false
	battle = Battle.new(battle_seed)
	battle.setup(heroes, floor_number, battle_rules, session.get_rpg_catalogs())
	battle.battle_event.connect(_on_battle_event)
	battle.state_changed.connect(_on_battle_state_changed)
	battle.battle_finished.connect(_on_battle_finished)
	battle_running = true
	focus_button.text = "Тактический приказ"
	pause_button.text = "Пауза"
	view.clear_log()
	if view != null:
		view.set_arena_paused(false)
		view.set_arena_time_scale(battle_speed)
	# Состав арены выставляется до старта: событие `battle_started` играет
	# баннер уже на боевом составе, а `_refresh_ui` его не сбрасывает.
	_refresh_arena_roster(battle.party, battle.enemies)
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
	if view != null:
		view.set_arena_paused(battle.paused)

func _on_speed() -> void:
	battle_speed = 2.0 if is_equal_approx(battle_speed, 1.0) else 1.0
	speed_button.text = "Скорость: x%d" % int(battle_speed)
	if view != null:
		view.set_arena_time_scale(battle_speed)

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
	if view != null:
		view.play_arena_event(event)

func _format_battle_event(event: Dictionary) -> String:
	return event_log_formatter.format_battle_event(event)

func _on_battle_state_changed() -> void:
	if battle != null:
		_update_enemies(battle.enemies)
		_refresh_hero_cards(battle.party)
		if view != null:
			view.sync_arena_state(_arena_heroes(battle.party), _arena_enemies(battle.enemies))

func _on_battle_finished(victory: bool) -> void:
	battle_running = false
	var cleared_floor := maxi(1, floor_number)
	# Финальный кадр боя (последний удар, поверженные враги, эффекты) остаётся
	# на арене под баннером результата до следующего действия игрока.
	_arena_hold_result = true
	if view != null:
		view.set_arena_paused(false)
	var consumable_usage: Dictionary = {}
	if battle != null:
		consumable_usage = battle.get_rpg_consumable_usage()
	var result: Dictionary = session.apply_battle_result(victory, battle_rules, consumable_usage)
	pause_button.text = "Пауза"
	focus_button.text = "Тактический приказ"
	if victory:
		var reward := int(result.get("gold_reward", 0))
		_append_log("Победа! Получено золото: %d. Открыт следующий этаж." % reward)
		var xp_reward := int(result.get("xp_reward", 0))
		if xp_reward > 0:
			if bool(result.get("xp_skipped", false)):
				_append_log("Опыт не начислен: RPG-каталоги недоступны.")
			else:
				_append_log("Опыт отряда: +%d (получено героям: %d)." % [xp_reward, int(result.get("xp_applied", 0))])
				var xp_events: Variant = result.get("xp_events", [])
				if typeof(xp_events) == TYPE_ARRAY:
					for xp_event in (xp_events as Array):
						if typeof(xp_event) != TYPE_DICTIONARY or not bool(xp_event.get("ok", false)):
							continue
						if int(xp_event.get("levels_gained", 0)) <= 0:
							continue
						var hero_name := String(xp_event.get("hero_name", "Герой"))
						var level_ups: Variant = xp_event.get("level_ups", [])
						if typeof(level_ups) == TYPE_ARRAY and not (level_ups as Array).is_empty():
							for level_up in (level_ups as Array):
								if typeof(level_up) != TYPE_DICTIONARY:
									continue
								var reached_level := int(level_up.get("level", 0))
								if reached_level <= 0:
									continue
								_append_log("%s достигает уровня %d!" % [hero_name, reached_level])
								var unlocked_names: Array[String] = []
								for unlocked in (level_up.get("unlocked_abilities", []) as Array):
									if typeof(unlocked) == TYPE_DICTIONARY:
										var ability_name := String(unlocked.get("name", "")).strip_edges()
										if not ability_name.is_empty():
											unlocked_names.append(ability_name)
								if not unlocked_names.is_empty():
									_append_log("%s: новые способности — %s." % [hero_name, ", ".join(unlocked_names)])
								if bool(level_up.get("ability_score_improvement", false)):
									var asi_applied: Variant = level_up.get("asi_applied", {})
									if typeof(asi_applied) == TYPE_DICTIONARY and not (asi_applied as Dictionary).is_empty():
										var asi_info: Dictionary = asi_applied
										_append_log("%s: улучшение характеристик — %s +%d (%d)." % [
											hero_name,
											String(asi_info.get("ability_id", "")),
											int(asi_info.get("amount", 0)),
											int(asi_info.get("score_after", 0))
										])
									else:
										_append_log("%s: улучшение характеристик (ASI) не применено." % hero_name)
							var growth: Variant = xp_event.get("combat_growth", {})
							if typeof(growth) == TYPE_DICTIONARY and not (growth as Dictionary).is_empty():
								var growth_dict: Dictionary = growth
								var hp_gain := int(growth_dict.get("hp_gain", 0))
								var attack_gain := int(growth_dict.get("attack_gain", 0))
								var defense_gain := int(growth_dict.get("defense_gain", 0))
								if hp_gain > 0 or attack_gain > 0 or defense_gain > 0:
									_append_log("%s: HP +%d, атака +%d, защита +%d." % [hero_name, hp_gain, attack_gain, defense_gain])
						else:
							_append_log("%s достигает уровня %d!" % [hero_name, int(xp_event.get("level_after", 0))])
	else:
		_append_log("Отряд не смог завершить испытание. Попробуйте снова.")
	var consumables_spent: Variant = result.get("consumables_spent", [])
	if typeof(consumables_spent) == TYPE_ARRAY:
		for spent_entry in (consumables_spent as Array):
			if typeof(spent_entry) != TYPE_DICTIONARY:
				continue
			var spent_line := event_log_formatter.format_consumable_spent(spent_entry)
			if not spent_line.is_empty():
				_append_log(spent_line)
	var consumables_granted: Variant = result.get("consumables_granted", [])
	if typeof(consumables_granted) == TYPE_ARRAY:
		for granted_entry in (consumables_granted as Array):
			if typeof(granted_entry) != TYPE_DICTIONARY:
				continue
			var granted_line := event_log_formatter.format_consumable_granted(granted_entry)
			if not granted_line.is_empty():
				_append_log(granted_line)
	_log_mission_events(result.get("missions", null))
	var progressed := int(result.get("goals_progressed", 0))
	var completed := int(result.get("goals_completed", 0))
	if progressed > 0 or completed > 0:
		_append_log("Личные цели отряда: прогресс %d, завершено %d." % [progressed, completed])
	if victory and bool(result.get("guild_unlocked_now", false)):
		_append_log("[color=#7ed8e8]Гильдия открыта! Теперь доступны Круг Призыва, Шатёр отряда и Доска заказов: призовите героев и соберите отряд до %d.[/color]" % SaveManager.MAX_PARTY_SIZE)
	_on_save()
	_refresh_ui()
	if view != null:
		view.show_arena_result(victory, cleared_floor)

func _on_guild_day() -> void:
	if battle_running:
		return
	_release_arena_result_hold()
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
	var raw_checks: Variant = report.get("skill_checks", [])
	if typeof(raw_checks) == TYPE_ARRAY:
		for check in (raw_checks as Array):
			if typeof(check) != TYPE_DICTIONARY:
				continue
			var check_line := event_log_formatter.format_skill_check(check)
			if not check_line.is_empty():
				_append_log(check_line)
	_log_mission_events(report.get("missions", null))
	var progressed := int(report.get("goals_progressed", 0))
	var completed := int(report.get("goals_completed", 0))
	if progressed > 0 or completed > 0:
		_append_log("Личные цели отряда: прогресс %d, завершено %d." % [progressed, completed])
	_on_save()

# Подпись кнопки призыва с ценой из первого баннера контента (если он загружен).
func _summon_button_caption(multi: bool) -> String:
	var content := session.get_gacha_content()
	var raw_banners: Variant = content.get("banners", [])
	if typeof(raw_banners) == TYPE_ARRAY and not (raw_banners as Array).is_empty():
		var first: Variant = (raw_banners as Array)[0]
		if typeof(first) == TYPE_DICTIONARY:
			var banner: Dictionary = first
			if multi:
				return "Призыв ×%d (%d)" % [int(banner.get("multi_pull_count", 10)), int(banner.get("multi_pull_cost_gold", 0))]
			return "Призвать героя (%d)" % int(banner.get("cost_gold", 0))
	return "Призыв ×10" if multi else "Призвать героя"

func _on_summon(multi: bool) -> void:
	if battle_running:
		return
	_release_arena_result_hold()
	var result: Dictionary = session.summon_heroes("", multi)
	if not bool(result.get("ok", false)):
		_append_log("[color=#ff9d9d]Призыв не удался: %s[/color]" % event_log_formatter.gacha_failure_label(String(result.get("reason", ""))))
		_refresh_ui()
		return
	_append_log("[color=#7ed8e8]%s[/color]" % event_log_formatter.format_gacha_summon(result))
	var entries: Variant = result.get("results", [])
	if typeof(entries) == TYPE_ARRAY:
		for entry in (entries as Array):
			if typeof(entry) != TYPE_DICTIONARY:
				continue
			var line := event_log_formatter.format_gacha_result(entry)
			if not line.is_empty():
				_append_log(line)
	_log_mission_events(result.get("missions", null))
	_log_mission_events(result.get("roster_missions", null))
	_on_save()

# Подпись кнопки получения наград за задания: с числом готовых наград, если они есть.
func _claim_missions_caption(claimable_count: int) -> String:
	if claimable_count > 0:
		return "Забрать награды (%d)" % claimable_count
	return "Забрать награды"

# Выводит в журнал строки прогресса/завершения заданий из отчёта события.
func _log_mission_events(raw_report: Variant) -> void:
	if typeof(raw_report) != TYPE_DICTIONARY:
		return
	var report: Dictionary = raw_report
	var raw_completed: Variant = report.get("completed", [])
	if typeof(raw_completed) == TYPE_ARRAY:
		for raw_entry in (raw_completed as Array):
			if typeof(raw_entry) != TYPE_DICTIONARY:
				continue
			var completion_line := mission_formatter.format_completion(raw_entry)
			if not completion_line.is_empty():
				_append_log(completion_line)
	var raw_progressed: Variant = report.get("progressed", [])
	if typeof(raw_progressed) == TYPE_ARRAY:
		for raw_entry in (raw_progressed as Array):
			if typeof(raw_entry) != TYPE_DICTIONARY:
				continue
			if bool((raw_entry as Dictionary).get("completed", false)):
				continue
			var progress_line := mission_formatter.format_progress(raw_entry)
			if not progress_line.is_empty():
				_append_log(progress_line)

func _on_claim_missions() -> void:
	if battle_running:
		return
	_release_arena_result_hold()
	var result: Dictionary = session.claim_completed_missions()
	if not bool(result.get("ok", false)):
		_append_log("[color=#ff9d9d]Не удалось получить награды: %s[/color]" % mission_formatter.failure_label(String(result.get("reason", ""))))
		_refresh_ui()
		return
	var claim_line := mission_formatter.format_claim_result(result)
	if not claim_line.is_empty():
		_append_log(claim_line)
	_on_save()

func _on_buy_item() -> void:
	if battle_running or not _selected_hero_in_party():
		return
	_release_arena_result_hold()
	var selected := _selected_hero()
	if selected.is_empty():
		return
	var result: Dictionary = session.buy_item(String(selected.get("id", "")), GameSession.CONSUMABLE_RESTOCK_ITEM_ID, 1)
	if not bool(result.get("ok", false)):
		_append_log("[color=#ff9d9d]Не удалось купить предмет: %s[/color]" % event_log_formatter.purchase_failure_label(String(result.get("reason", ""))))
		_refresh_ui()
		return
	_append_log(event_log_formatter.format_item_purchased(result))
	_on_save()

func _on_sell_item() -> void:
	if battle_running or not _selected_hero_in_party():
		return
	_release_arena_result_hold()
	var selected := _selected_hero()
	if selected.is_empty():
		return
	var result: Dictionary = session.sell_item(String(selected.get("id", "")), GameSession.CONSUMABLE_RESTOCK_ITEM_ID, 1)
	if not bool(result.get("ok", false)):
		_append_log("[color=#ff9d9d]Не удалось продать предмет: %s[/color]" % event_log_formatter.item_failure_label(String(result.get("reason", ""))))
		_refresh_ui()
		return
	_append_log(event_log_formatter.format_item_sold(result))
	_on_save()

func _on_transfer_item() -> void:
	if battle_running or not _selected_hero_in_party():
		return
	_release_arena_result_hold()
	var selected := _selected_hero()
	if selected.is_empty():
		return
	var from_id := String(selected.get("id", "")).strip_edges()
	if from_id.is_empty():
		_append_log("[color=#ff9d9d]Не удалось передать предмет: %s[/color]" % event_log_formatter.item_failure_label("hero_not_found"))
		_refresh_ui()
		return
	var to_id := _next_transfer_target_id(from_id)
	if to_id.is_empty():
		_append_log("[color=#ff9d9d]Не удалось передать предмет: %s[/color]" % event_log_formatter.item_failure_label("target_hero_not_found"))
		_refresh_ui()
		return
	var result: Dictionary = session.transfer_item(from_id, to_id, GameSession.CONSUMABLE_RESTOCK_ITEM_ID, 1)
	if not bool(result.get("ok", false)):
		_append_log("[color=#ff9d9d]Не удалось передать предмет: %s[/color]" % event_log_formatter.item_failure_label(String(result.get("reason", ""))))
		_refresh_ui()
		return
	_append_log(event_log_formatter.format_item_transferred(result))
	_on_save()

# Получатель передачи — следующий герой отряда по порядку (по кругу) с непустым
# id, отличный от источника; пустая строка, если подходящего героя нет.
func _next_transfer_target_id(from_id: String) -> String:
	var normalized_from := from_id.strip_edges()
	if normalized_from.is_empty():
		return ""
	var source_index := -1
	for index in range(session.heroes.size()):
		var hero: Dictionary = session.heroes[index]
		if String(hero.get("id", "")).strip_edges() == normalized_from:
			source_index = index
			break
	if source_index < 0:
		return ""
	var count := session.heroes.size()
	for offset in range(1, count):
		var candidate: Dictionary = session.heroes[(source_index + offset) % count]
		var candidate_id := String(candidate.get("id", "")).strip_edges()
		if not candidate_id.is_empty() and candidate_id != normalized_from:
			return candidate_id
	return ""

# Перевод выбранного героя резерва в отряд (свободный слот); отказ логируется
# без изменения состояния. После успеха выбор остаётся на этом герое.
func _on_promote_reserve() -> void:
	if battle_running:
		return
	_release_arena_result_hold()
	var selected := _selected_hero()
	if selected.is_empty():
		return
	var selected_id := _hero_id(selected)
	if selected_id.is_empty():
		return
	var result: Dictionary = session.promote_reserve_hero(selected_id)
	if not bool(result.get("ok", false)):
		_append_log("[color=#ff9d9d]Не удалось взять героя в отряд: %s[/color]" % hero_collection_formatter.failure_label(String(result.get("reason", ""))))
		_refresh_ui()
		return
	selected_hero_id = selected_id
	var line := hero_collection_formatter.format_roster_change(result)
	if not line.is_empty():
		_append_log(line)
	_log_mission_events(result.get("missions", null))
	_on_save()

# Перевод выбранного героя отряда в резерв; отказ (последний герой в отряде,
# полный резерв) логируется без изменения состояния.
func _on_demote_party() -> void:
	if battle_running:
		return
	_release_arena_result_hold()
	var selected := _selected_hero()
	if selected.is_empty():
		return
	var selected_id := _hero_id(selected)
	if selected_id.is_empty():
		return
	var result: Dictionary = session.demote_party_hero(selected_id)
	if not bool(result.get("ok", false)):
		_append_log("[color=#ff9d9d]Не удалось перевести героя в резерв: %s[/color]" % hero_collection_formatter.failure_label(String(result.get("reason", ""))))
		_refresh_ui()
		return
	selected_hero_id = selected_id
	var line := hero_collection_formatter.format_roster_change(result)
	if not line.is_empty():
		_append_log(line)
	_log_mission_events(result.get("missions", null))
	_on_save()

func _on_commander_action(action: String) -> void:
	if battle_running or not _selected_hero_in_party():
		return
	_release_arena_result_hold()
	var selected := _selected_hero()
	if selected.is_empty():
		return
	var result: Dictionary = session.apply_commander_action(String(selected.get("id", "")), action)
	if not bool(result.get("ok", false)):
		_append_log("[color=#ff9d9d]Не удалось повлиять на героя: %s[/color]" % event_log_formatter.commander_failure_label(String(result.get("reason", ""))))
		return
	_append_log(event_log_formatter.format_commander_action(result, heroes))
	_on_save()

func _format_hero_life(hero: Dictionary, context: Dictionary = {}) -> String:
	return hero_life_formatter.format(hero, context)

func _format_guild_event(event: Dictionary) -> String:
	return event_log_formatter.format_guild_event(event, heroes)

func _guild_failure_label(reason: String) -> String:
	return event_log_formatter.guild_failure_label(reason)

func _append_log(message: String) -> void:
	if view == null:
		return
	view.append_log(message)

func _on_save() -> void:
	var saved_ok: bool = session.save_progress()
	if saved_ok:
		_append_log("Прогресс сохранён.")
	else:
		_append_log("[color=#ff9d9d]Не удалось сохранить прогресс: %s[/color]" % session.save_repository.last_save_error)
	_refresh_ui()
