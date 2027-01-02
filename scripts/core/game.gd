extends Control

const Battle = preload("res://scripts/combat/battle_manager.gd")
const EncounterContracts = preload("res://scripts/domain/combat/encounter_contracts.gd")
const CivilianFormatter = preload("res://scripts/presentation/civilian_formatter.gd")
const EventLogFormatter = preload("res://scripts/presentation/event_log_formatter.gd")
const ExplorationService = preload("res://scripts/domain/exploration/exploration_service.gd")
const FloorRunRules = preload("res://scripts/domain/exploration/floor_run_rules.gd")
const FloorRunAutoReport = preload("res://scripts/application/floor_run_auto_report.gd")
const SeedPolicy = preload("res://scripts/infrastructure/seed_policy.gd")
const GameSession = preload("res://scripts/application/game_session.gd")
const GameView = preload("res://scripts/presentation/ui/game_view.gd")
const HeroCollectionFormatter = preload("res://scripts/presentation/hero_collection_formatter.gd")
const HeroLifeFormatter = preload("res://scripts/presentation/hero_life_formatter.gd")
const HubFormatter = preload("res://scripts/presentation/hub_formatter.gd")
const MissionFormatter = preload("res://scripts/presentation/mission_formatter.gd")
const RpgProfileFormatter = preload("res://scripts/presentation/rpg_profile_formatter.gd")
const InputAdapter = preload("res://scripts/input/input_adapter.gd")
const SaveManager = preload("res://scripts/core/save_manager.gd")
const ScreenStack = preload("res://scripts/application/screen_stack.gd")
const WorldHost = preload("res://scripts/application/world_host.gd")

var battle: Battle
var session := GameSession.new()
var input_adapter := InputAdapter.new()
# Этап 2A: стек экранов и хост мирового слоя реально подключены к рантайму
# (main.tscn -> "main" / "world"; WorldHost монтирует сцену мира в SubViewport 640x360).
var screen_stack := ScreenStack.new()
var world_host := WorldHost.new()
# In-memory состояние мира в рамках одного визита из меню (этап 2B): сервисы
# исследования по floor_id переживают переходы между этажами; закрытие мира в
# меню очищает (полное сохранение исследования — этап 3).
var _world_services: Dictionary = {}
var _world_floor_id := ""
# Этап N3b: последний отчёт забега/автоотчёта (для панелей итогов) и флаг
# открытия карты приключений после возврата в хаб из завершённого забега.
var _last_run_report: Dictionary = {}
var _open_adventure_after_travel := false
var _auto_report_simulator = FloorRunAutoReport.new()
# Троттлинг сообщения об ошибке автосохранения мира (до следующего успеха).
var _world_autosave_error_logged := false
var civilian_formatter := CivilianFormatter.new()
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
# Этап 52: запуск сразу в пространственное лобби (primary-экран). Инъекция
# для тестов старого меню: выставить false до add_child сцены main.tscn.
var start_in_lobby := true
# Этап N1: debug/legacy-флаг — ручное управление миром (PlayerController/джойстик)
# для старых тестов и отладки. В обычной игре false: этажи Башни открываются
# наблюдателем (автономная экспедиция); пространственный хаб camp_foothold в N1
# остаётся ручным до UX-каркаса N2 (docs/AUTONOMOUS_EXPEDITION.md).
var force_manual_world := false
# Этап 52: политика старта для доавторских сохранений (архив + новая игра V2
# с Магнусом). Инъекция для тестов с legacy-фикстурами через main.tscn.
var upgrade_legacy_save_on_start := true
# Этап N3a: новая игра (tutorial_done = false) начинается с туториального этажа
# в observer-режиме; после завершения обучения открываются Призыв и этаж 1.
# Инъекция для тестов прежнего старта: выставить false до add_child сцены.
var start_tutorial_on_new_game := true
# Seed боя: 0 — выводится детерминированно из session.world_seed + этаж + день
# гильдии (SeedPolicy; без randomize()); ненулевой — явный override (тесты/реплеи).
var battle_seed := 0
var selected_hero_id := ""
# Выбранная точка хаба-лобби (id из data/hub_locations.json).
var hub_selected_location := ""
# Категория призыва, выбранная переключателем «Герои»/«Обыватели» (этап 38):
# кнопки призыва и клавиши R/M работают с выбранной категорией.
var gacha_category := "hero"
# Арена удерживает финальный кадр боя (поверженные враги, последний удар,
# баннер результата), пока игрок не начнёт следующее действие/бой.
# (только legacy-бой из главного меню; мировые встречи борются на карте мира без арены).
var _arena_hold_result := false
# Этап 4: бой из мира. `_world_battle` хранит активный запрос/контекст
# (request, комната/позиция до боя, источник триггера, finished) пока бой идёт.
# Бой из мира считается синхронно через BattleManager на карте мира (без
# боковой арены BattleArena), результат показывается панелью поверх WorldScreen.
var _world_battle: Dictionary = {}
var _world_battle_pending_return := false
var _world_battle_events: Array = []
var _last_world_encounter_outcome: Dictionary = {}
# Этап N4a: последняя заметка о приказе/отказе для строки статуса UI приказов.
var _last_order_notice := ""
# Этап N2: UX-каркас хаба (HubShell) — обратная связь экранов «Отряд»/«Приключение»/«Гильдия».
var _hub_shell_message := ""
var _hub_shell_message_is_error := false
var _adventure_message := ""
var _guild_message := ""
var _summons_message := ""
var _summons_message_is_error := false
var _tutorial_completion_pending := false
var _tutorial_notice := ""
var _catalog_names_cache: Dictionary = {}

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
var world_toggle_button: Button:
	get:
		return view.world_toggle_button if view != null else null
var world_screen:
	get:
		return view.world_screen if view != null else null

func _ready() -> void:
	# Этап 52 (hotfix ввода Android): корневой узел игры не должен перехватывать
	# GUI-ввод — иначе касания по свободной области мира не доходят до
	# `_unhandled_input` → touch-управление/мир. Дети (кнопки/панели) получают
	# ввод сами; фон/подписи — MOUSE_FILTER_IGNORE. Дублирует scenes/main.tscn
	# (страховка при инстанцировании game.gd в другой сцене/тестах — N-3).
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	input_adapter.command_requested.connect(_on_command_requested)
	# Этап 52 (hotfix V2): на старте — политика апгрейда доавторского сохранения
	# (v2 без authored-героев: архив копии + новая игра V2 с Магнусом).
	session.load_or_create(upgrade_legacy_save_on_start)
	# Схема v3 (этап 3): живые взаимодействия мира (включая NPC: событие
	# world_object_interacted публикуется и для них) синхронизируют состояние
	# исследования/объектов/NPC в сессию (на диск — по значимым действиям/сохранению).
	session.event_bus.subscribe("world_object_interacted", func(_payload: Dictionary) -> void: _sync_world_state())
	# Этап N3a: завершение туториального этажа (наблюдатель) — отложенно, вне тика
	# экспедиции; начисляет Печати Зова и возвращает в хаб.
	session.event_bus.subscribe("expedition_status_changed", func(payload: Dictionary) -> void: _on_expedition_status_changed(payload))
	# Правила боя — из сессии (единый источник с гейтингом и наградами;
	# при недоступном файле используется согласованный fallback).
	battle_rules = session.get_battle_rules()
	_build_ui()
	screen_stack.push("main", {}, view.main_screen_node())
	_refresh_ui()
	if not session.load_notice.is_empty():
		_append_log(session.load_notice)
	# Этап 52: основной экран после запуска — пространственное лобби (мир,
	# сохранённая локация/позиция или «Приют Подножия» для новой игры), а не
	# старый пульт. Старый main UI остаётся вторичным меню (Esc/«Назад»).
	# Тесты, проверяющие старое поведение меню, могут выставить
	# `start_in_lobby = false` до добавления сцены в дерево.
	if start_in_lobby:
		_open_startup_lobby()

## Открывает стартовое лобби (пространственный хаб/сохранённую локацию).
## При ошибке контента остаётся старое меню с сообщением в журнале (fallback).
func _open_startup_lobby() -> void:
	if view == null or battle_running or view.is_world_visible():
		return
	# Этап N3a: новая игра (tutorial_done = false) начинается с туториального
	# этажа в observer-режиме; старые сейвы (tutorial_done = true) — как раньше.
	if _tutorial_flow_active():
		if _open_tutorial_floor():
			if view.world_screen != null:
				var hints: Array = session.get_tutorial_view().get("hints", [])
				var hint_text := "Обучение: отряд идёт сам. Пауза — Пробел, скорость — F, приоритет — G, отзыв — R. Осмотрите тренировочную цель во дворе."
				if not hints.is_empty():
					hint_text = " ".join(PackedStringArray(hints))
				view.world_screen.append_notice(hint_text)
				if not session.legacy_upgrade_notice.is_empty():
					view.world_screen.append_notice(session.legacy_upgrade_notice)
			return
		_append_log("[color=#ffd37a]Обучение недоступно — открыт обычный старт.[/color]")
	_open_world()
	if view.is_world_visible():
		if not session.legacy_upgrade_notice.is_empty() and view.world_screen != null:
			view.world_screen.append_notice(session.legacy_upgrade_notice)
		return
	if not session.legacy_upgrade_notice.is_empty():
		_append_log("[color=#ffd37a]%s[/color]" % session.legacy_upgrade_notice)
	_append_log("[color=#ff9d9d]Не удалось открыть лобби — показано основное меню.[/color]")

## Этап N3a: активен ли обязательный стартовый поток обучения (новая игра со
## стартом в туториале). Для старых сейвов/игр без туториала — false.
func _tutorial_flow_active() -> bool:
	return start_tutorial_on_new_game and session != null and session.is_tutorial_pending()

## Открывает туториальный этаж (observer) — старт новой игры или возврат из
## отклонённого перехода в хаб/другой этаж.
func _open_tutorial_floor() -> bool:
	if view == null or session == null:
		return false
	var tutorial_floor := session.get_tutorial_floor_id()
	if _world_floor_id == tutorial_floor and view.world_screen != null and view.world_screen.is_open() and view.world_screen.current_world_id() == tutorial_floor:
		return true
	return _open_world_floor(tutorial_floor, "", null, false)

func _notification(what: int) -> void:
	if what != NOTIFICATION_WM_CLOSE_REQUEST and what != NOTIFICATION_APPLICATION_PAUSED and what != NOTIFICATION_WM_GO_BACK_REQUEST:
		return
	if status_label == null or not is_inside_tree() or heroes.is_empty():
		return
	_on_save()

func _unhandled_input(event: InputEvent) -> void:
	# Этап N2: открытый экран UX-каркаса хаба («Герой»/«Отряд»/«Приключение»/
	# «Гильдия»/«Призыв») закрывается Назад/Esc в хаб; ввод миру не уходит.
	if view != null and view.is_world_visible() and view.hub_shell != null and view.hub_shell.is_shell_visible() and view.hub_shell.has_open_screen():
		if event is InputEventKey and event.pressed and not (event as InputEventKey).echo:
			var shell_keycode := (event as InputEventKey).physical_keycode
			if shell_keycode == KEY_NONE:
				shell_keycode = (event as InputEventKey).keycode
			if shell_keycode == KEY_ESCAPE or shell_keycode == KEY_BACKSPACE:
				_on_hub_shell_back()
				if is_inside_tree():
					get_viewport().set_input_as_handled()
				return
		if event is InputEventKey:
			return
	# Пока открыт мир, ввод идёт в world-контроллер (меню-клавиши не срабатывают).
	if view != null and view.is_world_visible():
		# Этап 7a: панель точки хаба поверх мира (мир на паузе) — Esc закрывает панель.
		if view.is_hub_visible():
			if event is InputEventKey and event.pressed and not (event as InputEventKey).echo:
				var keycode := (event as InputEventKey).physical_keycode
				if keycode == KEY_NONE:
					keycode = (event as InputEventKey).keycode
				if keycode == KEY_ESCAPE:
					input_adapter.send_command(InputAdapter.CMD_CLOSE_HUB, {})
					if is_inside_tree():
						get_viewport().set_input_as_handled()
			return
		if view.world_screen.handle_input_event(event) and is_inside_tree():
			get_viewport().set_input_as_handled()
		return
	if input_adapter.handle_key_event(event) and is_inside_tree():
		get_viewport().set_input_as_handled()

func _build_ui() -> void:
	view = GameView.new()
	view.hero_selected.connect(_select_hero)
	view.hub_location_selected.connect(_on_hub_location_selected)
	view.gacha_category_changed.connect(_on_gacha_category_changed)
	view.hub_citizen_action_requested.connect(_on_hub_citizen_action)
	view.build(self, input_adapter)
	if view.world_screen != null:
		view.world_close_requested.connect(_close_world)
		view.world_screen.travel_requested.connect(_on_world_travel_requested)
		view.world_screen.save_requested.connect(_on_world_save_requested)
		view.world_screen.reward_requested.connect(_on_world_reward_requested)
		view.world_screen.encounter_requested.connect(_on_world_encounter_requested)
		view.world_screen.hub_location_requested.connect(_on_world_hub_location_requested)
		view.world_screen.withdraw_requested.connect(_on_world_withdraw_requested)
		view.world_run_report_closed.connect(_on_world_run_report_closed)
		view.world_battle_result_closed.connect(_on_world_battle_result_closed)
	# Этап N2: сигналы UX-каркаса хаба (навигация/экраны/Party Settings/карта).
	# Сигналы объявлены в GameView; у HubShell они форвардятся через view.
	view.hub_shell_nav_requested.connect(_on_hub_shell_nav)
	view.hub_shell_back_requested.connect(_on_hub_shell_back)
	view.hub_shell_party_action_requested.connect(_on_hub_shell_party_action)
	view.hub_shell_hero_selected.connect(_on_hub_shell_hero_selected)
	view.hub_shell_adventure_launch_requested.connect(_on_hub_shell_adventure_launch)
	view.hub_shell_adventure_auto_report_requested.connect(_on_hub_shell_adventure_auto_report)
	view.hub_shell_run_report_closed.connect(_on_hub_shell_run_report_closed)
	view.hub_shell_guild_action_requested.connect(_on_hub_shell_guild_action)
	view.hub_shell_summons_legacy_requested.connect(_on_hub_shell_summons_legacy)
	view.hub_shell_summons_action_requested.connect(_on_hub_shell_summons_action)
	view.hub_shell_hero_spark_requested.connect(_on_hub_shell_hero_spark)
	view.set_gacha_category(gacha_category)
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

func _on_command_requested(command: String, payload: Dictionary = {}) -> void:
	# Пока идёт бой из мира или показан его результат, меню-команды (мир/хаб/
	# призыв/задания и т.п.) заблокированы; доступны только управление боем и
	# подтверждение возврата в мир (Enter/кнопка «Вернуться в мир»).
	if _world_battle_engaged():
		match command:
			InputAdapter.CMD_START_BATTLE:
				_on_start_battle()
			InputAdapter.CMD_TOGGLE_PAUSE:
				_on_pause()
			InputAdapter.CMD_TOGGLE_SPEED:
				_on_speed()
			InputAdapter.CMD_FOCUS_TARGET:
				_on_focus_order()
			InputAdapter.CMD_BATTLE_ORDER:
				_on_battle_order_command(payload)
			InputAdapter.CMD_SAVE:
				_on_save()
		return
	match command:
		InputAdapter.CMD_START_BATTLE:
			_on_start_battle()
		InputAdapter.CMD_TOGGLE_PAUSE:
			_on_pause()
		InputAdapter.CMD_TOGGLE_SPEED:
			_on_speed()
		InputAdapter.CMD_FOCUS_TARGET:
			_on_focus_order()
		InputAdapter.CMD_BATTLE_ORDER:
			_on_battle_order_command(payload)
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
		InputAdapter.CMD_HUB_PANEL:
			_open_hub()
		InputAdapter.CMD_CLOSE_HUB:
			_close_hub()
		InputAdapter.CMD_HUB_CITIZEN_ASSIGN:
			_on_hub_citizen_assign_quick()
		InputAdapter.CMD_HUB_CITIZEN_UNASSIGN:
			_on_hub_citizen_unassign_quick()
		InputAdapter.CMD_ENTER_WORLD:
			_open_world()
		InputAdapter.CMD_WORLD_ACTION:
			_on_world_action()
		InputAdapter.CMD_WORLD_BACK:
			_close_world()
		InputAdapter.CMD_SAVE:
			_release_arena_result_hold()
			_on_save()
		InputAdapter.CMD_SHELL_HERO, InputAdapter.CMD_SHELL_ADVENTURE, InputAdapter.CMD_SHELL_GUILD, InputAdapter.CMD_SHELL_SUMMONS:
			var shell_map := {
				InputAdapter.CMD_SHELL_HERO: "hero",
				InputAdapter.CMD_SHELL_ADVENTURE: "adventure",
				InputAdapter.CMD_SHELL_GUILD: "guild",
				InputAdapter.CMD_SHELL_SUMMONS: "summons"
			}
			_on_hub_shell_nav(String(shell_map.get(command, "")))
		InputAdapter.CMD_SHELL_PARTY:
			_on_hub_shell_nav("party")
		InputAdapter.CMD_SHELL_MENU:
			_on_hub_shell_nav("menu")
		InputAdapter.CMD_SHELL_BACK:
			_on_hub_shell_back()

func _refresh_ui() -> void:
	if view == null:
		return
	_refresh_authored_views()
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
	_refresh_world_hub_actors()
	_refresh_hub_shell()

# View-модели авторских героев для UI (этап H1): identity-ассеты и манифест
# анимаций. Пути ресурсов разрешает infrastructure-загрузчик; UI получает
# готовую view-модель и не знает жёстких путей content/heroes.
func _refresh_authored_views() -> void:
	if view == null:
		return
	var hero_ids: Array = []
	for hero in heroes:
		hero_ids.append(_hero_id(hero))
	for hero in session.reserve:
		hero_ids.append(_hero_id(hero))
	view.set_authored_views(session.get_authored_views(hero_ids))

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
	start_button.text = "Вернуться в мир" if _world_battle_pending_return else "Начать бой"
	pause_button.disabled = not battle_running
	speed_button.disabled = not battle_running
	focus_button.disabled = not battle_running or (battle != null and battle.focus_order)
	if battle_running and battle != null:
		focus_button.text = "Приказ активен" if battle.focus_order else "Тактический приказ"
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
	if view != null and view.world_toggle_button != null:
		view.world_toggle_button.disabled = battle_running or _world_battle_engaged()
	_refresh_battle_orders_ui()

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
		var hero_id := String(hero.get("id", ""))
		result.append({
			"id": hero_id,
			"name": String(hero.get("name", "Герой")),
			"class": String(hero.get("class", "")),
			"rarity": String(hero.get("rarity", "")),
			# Этап 52: для authored-героя (magnus) — его sprite-кадр из
			# content/heroes (idle 48×48); для legacy — "" (прежний fallback).
			"sprite_path": session.get_authored_hero_sprite_path(hero_id, "idle", 0),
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
			"creature_id": String(enemy.get("creature_id", "")),
			"variant": String(enemy.get("variant", "")),
			"level": int(enemy.get("level", 0)),
			"is_elite": bool(enemy.get("is_elite", false)),
			"is_boss": bool(enemy.get("is_boss", false)),
			"sprite_path": String(enemy.get("sprite_path", "")),
			"hp": hp,
			"max_hp": max_hp,
			"alive": hp > 0,
		})
	return result

# --- Хаб-лобби: открытие/закрытие, выбор точки, действия --------------------
# Этап 7a: «Приют Подножия» — пространственный хаб (вид сверху в мире).
# Основная кнопка «Хаб»/H и «В лагерь» открывают пространственный хаб (мир,
# сохранённая комната/позиция; новая игра — площадь Приюта). Старая диорама
# `HubLobby` остаётся рабочей legacy-панелью: она открывается по команде
# CMD_HUB_PANEL (клавиша P / fallback) и при взаимодействии с точкой хаба в
# мире (панель точки поверх приостановленного мира).

func _toggle_hub() -> void:
	if view == null or _world_battle_engaged():
		return
	if view.is_hub_visible():
		_close_hub()
		return
	if battle_running:
		return
	if view.is_world_visible():
		# Внутри мира «Хаб» — это уже пространственный хаб; повторное нажатие
		# ничего не делает (выход из мира — Esc/«Назад»).
		return
	_open_spatial_hub()

## Открывает пространственный хаб «Приют Подножия» (всегда локация camp_foothold:
## сохранённая комната/позиция лагеря, если сохранение в лагере; если игрок
## сохранился в Башне — площадь Приюта; сам этаж остаётся доступен через
## «В лагерь»/продолжение сохранённой локации).
func _open_spatial_hub() -> void:
	if view == null or battle_running or _world_battle_engaged():
		return
	if view.is_world_visible():
		return
	# Этап N3a: до завершения обучения «Хаб» возвращает на тренировочный двор,
	# а не в лагерь с Вратами (иначе можно было бы обойти гейт обучения).
	if _tutorial_flow_active():
		if _open_tutorial_floor():
			if view.world_screen != null:
				view.world_screen.append_notice("Обучение ещё не завершено: сначала осмотрите тренировочную цель во дворе.")
			return
	_open_world(true)

## Legacy-панель хаба (диорама `HubLobby`, fallback): открывается из меню по
## CMD_HUB_PANEL или поверх мира при взаимодействии с точкой хаба.
func _open_hub() -> void:
	_open_hub_panel("")

## Открывает панель выбранной точки хаба (legacy-диорама + действия). Если мир
## открыт — мир ставится на паузу; возврат из панели возобновляет его на той же
## позиции. Пустой location_id — точка по умолчанию (last_location/первая доступная).
func _open_hub_panel(location_id: String) -> void:
	if view == null or battle_running or _world_battle_engaged():
		return
	_release_arena_result_hold()
	var world_open: bool = view.is_world_visible() and view.world_screen != null and view.world_screen.is_open()
	if world_open:
		view.world_screen.set_world_paused(true)
	# Журнал хаба ведётся заново для каждого визита (без накопления истории);
	# всплывающие реплики прошлого визита не переносятся.
	view.clear_hub_log()
	view.clear_hub_bubbles()
	view.set_hub_visible(true)
	_refresh_hub_shell()
	var wanted := location_id.strip_edges()
	if wanted.is_empty():
		wanted = _hub_default_location()
	if not wanted.is_empty():
		_select_hub_location(wanted, true)
	else:
		_refresh_hub()

func _close_hub() -> void:
	if view == null:
		return
	if not view.is_hub_visible():
		# Этап N2: «Назад»/Esc из старого меню (когда мир закрыт и показана
		# legacy-панель) возвращает в пространственный хаб с новым каркасом.
		if start_in_lobby and not view.is_world_visible() and not battle_running and not _world_battle_engaged():
			_open_spatial_hub()
		return
	view.clear_hub_bubbles()
	view.set_hub_visible(false)
	var world_was_paused: bool = view.is_world_visible() and view.world_screen != null and view.world_screen.is_open() and view.world_screen.is_paused()
	if world_was_paused:
		# Возврат из панели — в мир на ту же позицию (мир возобновляется).
		view.world_screen.set_world_paused(false)
		_refresh_world_hub_actors()
	_refresh_ui()

## Этап 7a: взаимодействие с точкой хаба в мире. Точка отмечается посещённой
## (visit_hub_location/hub_state, первый визит — в журнал, тихое автосохранение),
## затем открывается панель точки (существующие механики хаба: действия-команды).
## Врата Башни (hub_tower_gate) не открывают панель: их объект сам ведёт на этаж 1
## (travel_to), здесь только отметка посещения.
func _on_world_hub_location_requested(location_id: String, _context: Dictionary = {}) -> void:
	if view == null or not view.is_world_visible():
		return
	if battle_running or _world_battle_engaged():
		return
	var normalized := location_id.strip_edges()
	if normalized.is_empty():
		return
	if normalized == "hub_tower_gate":
		_select_hub_location(normalized, true)
		return
	_open_hub_panel(normalized)


## Этап 7a: актёры пространственного хаба для мира (расписание из get_hub_view).
## Ведущий герой (тот, кем управляет игрок в мире) не дублируется как актёр;
## остальные герои отряда/резерва и обыватели идут как актёры.
## `leader_override` — ведущий, которым будет открыт мир (передаётся при
## открытии локации до появления сцены); иначе берётся фактический ведущий
## открытого мира (смена состава из панели не путает «игрока» и актёров).
func _world_hub_actors(leader_override: String = "") -> Dictionary:
	var hub_view: Dictionary = session.get_hub_view()
	if hub_view.is_empty():
		return {"actors": [], "phase": "", "guild_time": session.guild_time}
	var raw_schedule: Variant = hub_view.get("schedule", {})
	var schedule: Dictionary = raw_schedule if typeof(raw_schedule) == TYPE_DICTIONARY else {}
	var leader := leader_override.strip_edges()
	if leader.is_empty() and view != null and view.world_screen != null and view.world_screen.world_scene != null:
		leader = String(view.world_screen.world_scene.hero_id).strip_edges()
	if leader.is_empty() and not session.heroes.is_empty():
		leader = _hero_id(session.heroes[0])
	var actors: Array = []
	var raw_actors: Variant = schedule.get("actors", [])
	if typeof(raw_actors) == TYPE_ARRAY:
		for raw_actor in (raw_actors as Array):
			if typeof(raw_actor) != TYPE_DICTIONARY:
				continue
			var actor: Dictionary = raw_actor
			if String(actor.get("kind", "")) == "hero" and String(actor.get("id", "")).strip_edges() == leader:
				continue
			actors.append(actor.duplicate(true))
	return {
		"actors": actors,
		"phase": String(schedule.get("phase", "")),
		"guild_time": int(schedule.get("guild_time", session.guild_time)),
	}

## Этап 7a: обновляет актёров хаба в открытом мире (смена дня/фазы/состава).
func _refresh_world_hub_actors() -> void:
	if view == null or view.world_screen == null or not view.world_screen.is_open():
		return
	if _world_floor_id != "camp_foothold":
		return
	var payload := _world_hub_actors()
	view.world_screen.set_hub_actors(payload)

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
	# Обыватели и ремесленники: описание рабочих мест выбранной точки и
	# кнопки обучения/назначения конкретных жителей (этап 38).
	var info_lines: Array[String] = []
	var residents_line := hub_formatter.format_residents(entry)
	if not residents_line.is_empty():
		info_lines.append(residents_line)
	# Живое лобби (этап 41): кто сейчас в выбранной точке по расписанию.
	var raw_schedule: Variant = hub_view.get("schedule", null)
	if typeof(raw_schedule) == TYPE_DICTIONARY:
		var present_line := hub_formatter.format_present_actors(raw_schedule, hub_selected_location)
		if not present_line.is_empty():
			info_lines.append(present_line)
	var citizen_actions: Array[Dictionary] = []
	if not entry_locked:
		var professions_content := session.get_professions_content()
		var professions_index: Dictionary = {}
		if not professions_content.is_empty():
			var raw_index: Variant = professions_content.get("index", {})
			if typeof(raw_index) == TYPE_DICTIONARY:
				professions_index = raw_index
		var profession_id := String(entry.get("profession_id", "")).strip_edges()
		var profession: Dictionary = {}
		if professions_index.has(profession_id):
			profession = professions_index[profession_id]
		var citizens: Variant = entry.get("citizens", [])
		var citizens_list: Array = citizens if typeof(citizens) == TYPE_ARRAY else []
		# Без контента профессий не запрашиваем представления жителей повторно
		# на каждое обновление хаба (ошибка загрузки не кэшируется как успех).
		var professions_ready := not professions_content.is_empty()
		if professions_ready:
			var workers_text := civilian_formatter.format_location_workers(entry, profession, citizens_list)
			if not workers_text.is_empty():
				info_lines.append(workers_text)
		for raw_citizen in citizens_list:
			if not professions_ready:
				break
			if typeof(raw_citizen) != TYPE_DICTIONARY:
				continue
			var citizen_id := String((raw_citizen as Dictionary).get("id", "")).strip_edges()
			if citizen_id.is_empty():
				continue
			var citizen_view := session.get_resident_view(citizen_id)
			if citizen_view.is_empty():
				continue
			var resident_info: Dictionary = citizen_view.get("resident", {})
			if bool((raw_citizen as Dictionary).get("assigned", false)):
				citizen_actions.append({
					"citizen_id": citizen_id,
					"action": "unassign",
					"label": civilian_formatter.format_unassign_action(citizen_view),
					"icon": "demote",
					"disabled": battle_running,
					"tooltip": ""
				})
			else:
				var assign_blocked := not bool(citizen_view.get("can_assign", false))
				citizen_actions.append({
					"citizen_id": citizen_id,
					"action": "assign",
					"label": civilian_formatter.format_assign_action(citizen_view),
					"icon": "promote",
					"disabled": assign_blocked or battle_running,
					"tooltip": "" if not assign_blocked else civilian_formatter.failure_label(String(citizen_view.get("assign_reason", "")))
				})
			if String(resident_info.get("talent_type", "")) == "class":
				var train_disabled := not bool(citizen_view.get("can_train_class", false))
				citizen_actions.append({
					"citizen_id": citizen_id,
					"action": "train_class",
					"label": civilian_formatter.format_train_action(citizen_view),
					"icon": "start",
					"disabled": train_disabled or battle_running,
					"tooltip": "" if not train_disabled else civilian_formatter.failure_label(String(citizen_view.get("train_reason", "")))
				})
			if String(resident_info.get("mastery_level", "apprentice")) != "master":
				var promote_disabled := not bool(citizen_view.get("can_promote_master", false))
				citizen_actions.append({
					"citizen_id": citizen_id,
					"action": "promote_master",
					"label": civilian_formatter.format_promote_action(citizen_view),
					"icon": "promote",
					"disabled": promote_disabled or battle_running,
					"tooltip": "" if not promote_disabled else civilian_formatter.failure_label(String(citizen_view.get("promote_reason", "")))
				})
	view.set_hub_selection(hub_selected_location, {
		"name": hub_formatter.location_name(entry),
		"description": hub_formatter.format_locked_description(entry, solo_limit) if entry_locked else hub_formatter.format_description(entry),
		"residents": "\n".join(info_lines),
		"actions": actions,
		"citizen_actions": citizen_actions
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
		InputAdapter.CMD_HUB_CITIZEN_ASSIGN, InputAdapter.CMD_HUB_CITIZEN_UNASSIGN:
			return battle_running or guild_locked
	return false

func _on_start_battle() -> void:
	if _world_battle_pending_return:
		_return_from_world_battle()
		return
	if battle_running:
		return
	if _world_battle_engaged():
		return
	# Этап 7a: «Войти в Башню» из панели точки поверх пространственного хаба —
	# закрыть панель и перейти к Вратам (этаж 1); из меню — прежний legacy-бой.
	if view != null and view.is_world_visible():
		if view.is_hub_visible():
			_close_hub()
		if _world_floor_id == "camp_foothold":
			_on_world_travel_requested("floors/floor_001", "")
		return
	if view != null and view.is_hub_visible():
		view.set_hub_visible(false)
		view.clear_hub_log()
		view.clear_hub_bubbles()
	_arena_hold_result = false
	var battle_seed_value := battle_seed
	if battle_seed_value == 0:
		battle_seed_value = session.derive_battle_seed()
	battle = Battle.new(battle_seed_value)
	battle.setup(heroes, floor_number, battle_rules, session.get_rpg_catalogs())
	battle.battle_event.connect(_on_battle_event)
	battle.state_changed.connect(_on_battle_state_changed)
	battle.battle_finished.connect(_on_battle_finished)
	battle_running = true
	_last_order_notice = ""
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

## Обработка команды приказа из UI/ввода: payload `{"order": "<order_id>"}`.
func _on_battle_order_command(payload: Dictionary) -> void:
	if typeof(payload) != TYPE_DICTIONARY:
		return
	var order_id := String((payload as Dictionary).get("order", "")).strip_edges()
	if order_id.is_empty():
		return
	_on_battle_order_requested(order_id)

## Нажатие кнопки приказа: целевые приказы (focus_target/protect_ally) при
## повторном нажатии циклически меняют цель/союзника; остальные переиздаются
## (повторный приказ после отказа принимается).
func _on_battle_order_requested(order_id: String) -> Dictionary:
	if battle == null or not battle_running or battle.finished:
		return {"ok": false, "reason": "no_battle"}
	var normalized := order_id.strip_edges()
	var target_id := ""
	var wants_target := normalized == "focus_target" or normalized == "protect_ally"
	if wants_target:
		var active_view: Dictionary = battle.get_active_order_view()
		if String(active_view.get("order_id", "")) == normalized:
			var candidates: Array = []
			if normalized == "focus_target":
				for enemy in battle.enemies:
					if int(enemy.get("hp", 0)) > 0 and bool(enemy.get("alive", true)):
						candidates.append(String(enemy.get("id", "")))
			else:
				for hero in battle.party:
					if int(hero.get("hp", 0)) > 0 and bool(hero.get("alive", true)):
						candidates.append(String(hero.get("id", "")))
			var current_target := String(battle.active_order.get("target_id", ""))
			if not candidates.is_empty():
				if current_target.is_empty():
					target_id = String(candidates[0])
				else:
					var index := candidates.find(current_target)
					if index < 0 or index + 1 >= candidates.size():
						target_id = ""
					else:
						target_id = String(candidates[index + 1])
	return issue_battle_order(normalized, target_id)

## Публичный API отдачи боевого приказа (используется UI и тестами).
## Возвращает результат `BattleManager.issue_order`.
func issue_battle_order(order_id: String, target_id: String = "") -> Dictionary:
	if battle == null or not battle_running:
		return {"ok": false, "reason": "no_battle"}
	var result: Dictionary = battle.issue_order(order_id, {"target_id": target_id})
	if bool(result.get("ok", false)):
		_refresh_ui()
	return result

func _refresh_battle_orders_ui() -> void:
	if view == null or not view.has_method("set_battle_orders_state"):
		return
	var visible := battle != null and (battle_running or _arena_hold_result)
	var enabled := battle != null and battle_running and not battle.finished
	var state := {
		"visible": visible,
		"enabled": enabled,
		"order_id": "free_tactics",
		"status_text": "Приказ: Свободная тактика",
	}
	if battle != null and visible:
		var order_view: Dictionary = battle.get_active_order_view()
		state["order_id"] = String(order_view.get("order_id", "free_tactics"))
		var status_text := "Приказ: %s" % String(order_view.get("name", "Свободная тактика"))
		var target_name := String(order_view.get("target_name", ""))
		if bool(order_view.get("active", false)) and not target_name.is_empty():
			status_text += " — %s" % target_name
			if bool(order_view.get("auto", false)):
				status_text += " (авто)"
		if not _last_order_notice.is_empty():
			status_text += "\n%s" % _last_order_notice
		if not enabled:
			status_text += "\nБой завершён — приказы недоступны."
		state["status_text"] = status_text
	view.set_battle_orders_state(state)

func _on_battle_event(event: Dictionary) -> void:
	if _world_battle_active():
		if _world_battle_events.size() < 256:
			_world_battle_events.append(event.duplicate(true))
	var event_type := String(event.get("type", ""))
	if event_type == "order_issued":
		_last_order_notice = "Приказ отдан: %s." % String(event.get("order_name", ""))
		_refresh_battle_orders_ui()
	elif event_type == "order_refused":
		if String(event.get("hero_id", "")).strip_edges().is_empty():
			_last_order_notice = "Неизвестный приказ — приказ не изменён."
		else:
			var hero_name := String(event.get("hero_name", "Герой"))
			var refusal_text := String(event.get("explanation", "")).strip_edges()
			if refusal_text.is_empty():
				refusal_text = "отказ от приказа."
			_last_order_notice = "Отказ: %s — %s" % [hero_name, refusal_text]
		_refresh_battle_orders_ui()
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
		_refresh_battle_orders_ui()

func _on_battle_finished(victory: bool) -> void:
	if not _world_battle.is_empty():
		# Бой из мира: даже повторный сигнал (finished=true) не должен уходить в
		# legacy-ветку начисления наград/этажа.
		if _world_battle_active():
			_finish_world_battle(victory)
		return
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
	if view != null and view.is_hub_visible():
		# Панель хаба не должна висеть поверх боя.
		view.set_hub_visible(false)
	_refresh_ui()
	if view != null:
		view.show_arena_result(victory, cleared_floor)

func _on_guild_day() -> Dictionary:
	if battle_running:
		return {"ok": false, "reason": "battle_running"}
	_release_arena_result_hold()
	var report: Dictionary = session.simulate_guild_cycle(1)
	if not bool(report.get("ok", false)):
		_append_log("[color=#ff9d9d]Не удалось прожить день в гильдии: %s[/color]" % _guild_failure_label(String(report.get("reason", ""))))
		_refresh_ui()
		return {"ok": false, "reason": String(report.get("reason", ""))}
	_append_log("[color=#7ed8e8]День гильдии %d[/color]" % session.guild_time)
	# Обыватели и ремесленники: сводка дневной работы и реплики жителей.
	var workshops_report: Variant = report.get("workshops", null)
	if typeof(workshops_report) == TYPE_DICTIONARY:
		for workshop_line in civilian_formatter.format_workshops(workshops_report):
			_append_log(workshop_line)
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
	# Живое лобби (этап 41): события дня у жителей и героев — в конце блока дня,
	# чтобы кольцевой буфер журнала хаба (24 строки) их не вытеснял служебными
	# строками заданий/целей/сохранения.
	if typeof(workshops_report) == TYPE_DICTIONARY:
		for day_event_line in civilian_formatter.format_day_events(workshops_report):
			_append_log(day_event_line)
	_on_save()
	# Живое лобби (этап 41): всплывающие реплики участников дня в открытом хабе
	# (после обновления расписания на новый день гильдии).
	if view != null and view.is_hub_visible() and typeof(workshops_report) == TYPE_DICTIONARY:
		var day_events: Array = []
		var raw_worker_events: Variant = (workshops_report as Dictionary).get("events", [])
		if typeof(raw_worker_events) == TYPE_ARRAY:
			for raw_event in (raw_worker_events as Array):
				day_events.append(raw_event)
		var raw_hero_events: Variant = (workshops_report as Dictionary).get("hero_events", [])
		if typeof(raw_hero_events) == TYPE_ARRAY:
			for raw_event in (raw_hero_events as Array):
				day_events.append(raw_event)
		if not day_events.is_empty():
			view.show_hub_bubbles(day_events)
	# Этап 7a: тот же день в открытом мире — расписание/актёры обновляются, события
	# дня всплывают репликами над актёрами пространственного хаба.
	if view != null and view.world_screen != null and view.world_screen.is_open() and _world_floor_id == "camp_foothold" and typeof(workshops_report) == TYPE_DICTIONARY:
		var world_day_events: Array = []
		var raw_world_worker_events: Variant = (workshops_report as Dictionary).get("events", [])
		if typeof(raw_world_worker_events) == TYPE_ARRAY:
			for raw_event in (raw_world_worker_events as Array):
				world_day_events.append(raw_event)
		var raw_world_hero_events: Variant = (workshops_report as Dictionary).get("hero_events", [])
		if typeof(raw_world_hero_events) == TYPE_ARRAY:
			for raw_event in (raw_world_hero_events as Array):
				world_day_events.append(raw_event)
		if not world_day_events.is_empty() and not view.is_hub_visible():
			view.world_screen.show_hub_day_bubbles(world_day_events)
	return {"ok": true, "reason": "", "report": report}

# Баннер выбранной категории призыва («hero»/«civilian») из контента призыва.
func _banner_for_category(category: String) -> Dictionary:
	var content := session.get_gacha_content()
	var raw_banners: Variant = content.get("banners", [])
	if typeof(raw_banners) != TYPE_ARRAY:
		return {}
	for raw_banner in (raw_banners as Array):
		if typeof(raw_banner) != TYPE_DICTIONARY:
			continue
		var banner: Dictionary = raw_banner
		var banner_category := String(banner.get("category", "hero")).strip_edges()
		if banner_category.is_empty():
			banner_category = "hero"
		if banner_category == category:
			return banner
	return {}

func _on_gacha_category_changed(category: String) -> void:
	gacha_category = "civilian" if category == "civilian" else "hero"
	if view != null:
		view.set_gacha_category(gacha_category)
	_refresh_controls()

# Подпись кнопки призыва выбранной категории с ценой баннера (если он загружен).
func _summon_button_caption(multi: bool) -> String:
	var is_civilian := gacha_category == "civilian"
	var banner := _banner_for_category("civilian" if is_civilian else "hero")
	if not banner.is_empty():
		if multi:
			if is_civilian:
				return "Клич ×%d (%d)" % [int(banner.get("multi_pull_count", 10)), int(banner.get("multi_pull_cost_gold", 0))]
			return "Призыв ×%d (%d)" % [int(banner.get("multi_pull_count", 10)), int(banner.get("multi_pull_cost_gold", 0))]
		if is_civilian:
			return "Клич у Подножия (%d)" % int(banner.get("cost_gold", 0))
		return "Призвать героя (%d)" % int(banner.get("cost_gold", 0))
	if multi:
		return "Клич ×10" if is_civilian else "Призыв ×10"
	return "Клич у Подножия" if is_civilian else "Призвать героя"

func _on_summon(multi: bool) -> void:
	if battle_running:
		return
	_release_arena_result_hold()
	if gacha_category == "civilian":
		_on_summon_civilians(multi)
		return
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

# Призыв обывателей выбранной категории «Обыватели» (этап 38).
func _on_summon_civilians(multi: bool) -> void:
	var result: Dictionary = session.summon_civilians("", multi)
	if not bool(result.get("ok", false)):
		_append_log("[color=#ff9d9d]Клич не удался: %s[/color]" % civilian_formatter.failure_label(String(result.get("reason", ""))))
		_refresh_ui()
		return
	_append_log("[color=#7ed8e8]%s[/color]" % civilian_formatter.format_summon_header(result))
	var entries: Variant = result.get("results", [])
	if typeof(entries) == TYPE_ARRAY:
		for entry in (entries as Array):
			if typeof(entry) != TYPE_DICTIONARY:
				continue
			var line := civilian_formatter.format_summon_result(entry)
			if not line.is_empty():
				_append_log(line)
	_log_mission_events(result.get("missions", null))
	_on_save()

# Действие с жителем из панели точки хаба: обучение в бойца или повышение до
# мастера профессии (этап 38). Результат пишется в журнал, прогресс сохраняется.
func _on_hub_citizen_action(citizen_id: String, action: String) -> void:
	if battle_running:
		return
	_release_arena_result_hold()
	var normalized_action := action.strip_edges()
	if normalized_action == "train_class":
		var result: Dictionary = session.train_resident_class(citizen_id)
		if not bool(result.get("ok", false)):
			_append_log("[color=#ff9d9d]Не удалось обучить жителя: %s[/color]" % civilian_formatter.failure_label(String(result.get("reason", ""))))
			_refresh_ui()
			return
		_append_log("[color=#7ed8e8]%s[/color]" % civilian_formatter.format_train_result(result))
		_log_mission_events(result.get("missions", null))
		_on_save()
		return
	if normalized_action == "promote_master":
		var result: Dictionary = session.promote_resident_master(citizen_id)
		if not bool(result.get("ok", false)):
			_append_log("[color=#ff9d9d]Не удалось повысить жителя: %s[/color]" % civilian_formatter.failure_label(String(result.get("reason", ""))))
			_refresh_ui()
			return
		_append_log("[color=#7ed8e8]%s[/color]" % civilian_formatter.format_promote_result(result))
		_on_save()
		return
	if normalized_action == "assign":
		var result: Dictionary = session.assign_resident(citizen_id)
		if not bool(result.get("ok", false)):
			_append_log("[color=#ff9d9d]Не удалось назначить жителя: %s[/color]" % civilian_formatter.failure_label(String(result.get("reason", ""))))
			_refresh_ui()
			return
		_append_log("[color=#7ed8e8]%s[/color]" % civilian_formatter.format_assignment_result(result, true))
		_on_save()
		return
	if normalized_action == "unassign":
		var result: Dictionary = session.unassign_resident(citizen_id)
		if not bool(result.get("ok", false)):
			_append_log("[color=#ff9d9d]Не удалось снять жителя: %s[/color]" % civilian_formatter.failure_label(String(result.get("reason", ""))))
			_refresh_ui()
			return
		_append_log("[color=#7ed8e8]%s[/color]" % civilian_formatter.format_assignment_result(result, false))
		_on_save()
		return
	_append_log("[color=#ff9d9d]Неизвестное действие с жителем: %s[/color]" % normalized_action)
	_refresh_ui()

# Быстрое назначение жителя на выбранную рабочую точку хаба.
func _on_hub_citizen_assign_quick() -> void:
	if battle_running:
		return
	_release_arena_result_hold()
	var result: Dictionary = session.assign_first_unassigned_at(hub_selected_location)
	if not bool(result.get("ok", false)):
		_append_log("[color=#ff9d9d]Не удалось назначить жителя: %s[/color]" % civilian_formatter.failure_label(String(result.get("reason", ""))))
		_refresh_ui()
		return
	_append_log("[color=#7ed8e8]%s[/color]" % civilian_formatter.format_assignment_result(result, true))
	_on_save()

# Быстрое снятие последнего назначенного жителя с выбранной точки хаба.
func _on_hub_citizen_unassign_quick() -> void:
	if battle_running:
		return
	_release_arena_result_hold()
	var result: Dictionary = session.unassign_last_at(hub_selected_location)
	if not bool(result.get("ok", false)):
		_append_log("[color=#ff9d9d]Не удалось снять жителя: %s[/color]" % civilian_formatter.failure_label(String(result.get("reason", ""))))
		_refresh_ui()
		return
	_append_log("[color=#7ed8e8]%s[/color]" % civilian_formatter.format_assignment_result(result, false))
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
	# Во время боя из мира live-состояние встречи (triggered без cleared) не
	# сохраняется: иначе после загрузки одноразовый триггер «застрянет». После
	# завершения боя/возврата в мир автосохранение выполняется штатно.
	if _world_battle_engaged():
		if view != null and view.world_screen != null and view.world_screen.is_open():
			view.world_screen.append_notice("Сохранение недоступно во время боя — прогресс сохранится после возврата в мир.")
		_append_log("[color=#ffd37a]Сохранение отложено до завершения боя встречи.[/color]")
		return
	_sync_world_state()
	var saved_ok: bool = session.save_progress()
	if saved_ok:
		_world_autosave_error_logged = false
		_append_log("Прогресс сохранён.")
	else:
		_append_log("[color=#ff9d9d]Не удалось сохранить прогресс: %s[/color]" % session.save_repository.last_save_error)
	_refresh_ui()

# --- Мир и исследование: вход/выход из мира (этап 2A) -----------------------------

## Синхронизирует живое состояние мира (сервис исследования) в каноническую
## секцию exploration сессии (этап 3): позиция/комната/флаги/объекты/встречи/NPC,
## награды/предметы. Вызывается перед сохранением, переходами и взаимодействиями.
func _sync_world_state() -> void:
	if view == null or view.world_screen == null or not view.world_screen.is_open():
		return
	var service = view.world_screen.current_service()
	if service == null:
		return
	var leader := ""
	if not session.heroes.is_empty():
		leader = String((session.heroes[0] as Dictionary).get("id", "")).strip_edges()
	session.capture_exploration(service.snapshot_state(), _world_floor_id, leader)

## Тихая автосохранение после значимых действий/переходов мира (без спама в журнал).
## При ошибке записи сообщает один раз до следующего успешного сохранения.
func _autosave_world() -> bool:
	_sync_world_state()
	var saved := session.save_progress()
	if saved:
		_world_autosave_error_logged = false
		return true
	if not _world_autosave_error_logged:
		_world_autosave_error_logged = true
		var error_text := String(session.save_repository.last_save_error)
		_append_log("[color=#ff9d9d]Не удалось сохранить прогресс: %s[/color]" % error_text)
		if view != null and view.world_screen != null and view.world_screen.is_open():
			view.world_screen.append_notice("Не удалось сохранить прогресс.")
	return false

## Открывает мир: сохранённую локацию/комнату/позицию (схема v3) либо лагерь
## «Приют Подножия» по умолчанию (новая игра/неизвестная локация). Ведущий герой —
## авторский Магнус (idle/walk), мир монтируется через WorldHost, экран — ScreenStack.
func _open_world(force_camp: bool = false) -> void:
	if view == null or battle_running or view.is_world_visible() or _world_battle_engaged():
		return
	_release_arena_result_hold()
	if view.is_hub_visible():
		_close_hub()
	if view.is_showcase_visible():
		view.set_showcase_visible(false)
	_world_services.clear()
	_world_floor_id = ""
	var saved_location_ref := String(session.get_exploration_state().get("location_ref", "")).strip_edges()
	# «Хаб»/H (force_camp) всегда открывает пространственный хаб-лагерь; «В лагерь»
	# (W) продолжает сохранённую локацию (в т.ч. этаж Башни — поведение Save v3).
	var resume_floor := "camp_foothold" if force_camp else session.get_world_resume_floor_id()
	if resume_floor.is_empty():
		if not saved_location_ref.is_empty() and saved_location_ref != "floors/camp_foothold":
			_append_log("[color=#ffd37a]Сохранённая локация недоступна — открыт лагерь «Приют Подножия».[/color]")
		resume_floor = "camp_foothold"
	var opened := _open_world_floor(resume_floor, "", null, false)
	if not opened and resume_floor != "camp_foothold":
		# Неизвестный/недоступный контент сохранённой локации: данные не теряются
		# (секция exploration остаётся в сессии), безопасный fallback — лагерь.
		_append_log("[color=#ffd37a]Локация «%s» недоступна — открыт лагерь «Приют Подножия».[/color]" % resume_floor)
		_world_services.clear()
		_world_floor_id = ""
		if view.world_screen != null and view.world_screen.is_open():
			view.world_screen.close_world()
		_open_world_floor("camp_foothold", "", null, false)

## Открывает указанный этаж/локацию из ContentRegistry. service_override — ранее
## созданный ExplorationService (переход между этажами в рамках визита).
func _open_world_floor(floor_id: String, spawn_id: String, service_override: Variant, from_travel: bool) -> bool:
	if view == null:
		return false
	var model_result: Dictionary = session.load_world_model(floor_id)
	if not bool(model_result.get("ok", false)):
		var first_error := ""
		var raw_errors: Variant = model_result.get("errors", [])
		if typeof(raw_errors) == TYPE_ARRAY and not (raw_errors as Array).is_empty():
			var raw_first: Variant = (raw_errors as Array)[0]
			if typeof(raw_first) == TYPE_DICTIONARY:
				first_error = String((raw_first as Dictionary).get("message", ""))
		if first_error.is_empty():
			_append_log("[color=#ff9d9d]Не удалось открыть локацию «%s».[/color]" % floor_id)
		else:
			_append_log("[color=#ff9d9d]Не удалось открыть локацию «%s»: %s[/color]" % [floor_id, first_error])
		_refresh_ui()
		return false
	var model: Dictionary = (model_result.get("model", {}) as Dictionary).duplicate(true)
	var spawn_override_applied := false
	if not spawn_id.is_empty():
		var entry: Dictionary = {}
		if typeof(model.get("entry", null)) == TYPE_DICTIONARY:
			entry = (model.get("entry") as Dictionary).duplicate(true)
		var entry_room_id := String(entry.get("room_id", ""))
		var rooms: Dictionary = model.get("rooms", {}) if typeof(model.get("rooms", null)) == TYPE_DICTIONARY else {}
		if rooms.has(entry_room_id):
			var spawns: Dictionary = (rooms[entry_room_id] as Dictionary).get("spawns", {})
			if spawns.has(spawn_id):
				entry["spawn_id"] = spawn_id
				model["entry"] = entry
				spawn_override_applied = true
	var hero_id := ""
	if not session.heroes.is_empty():
		hero_id = String((session.heroes[0] as Dictionary).get("id", "")).strip_edges()
	var hero_view: Dictionary = {}
	var hero_name := "Герой"
	if not hero_id.is_empty():
		hero_view = session.get_authored_hero_view(hero_id)
		hero_name = String(hero_view.get("name", "Герой"))
	var service_for_context: Variant = service_override
	if service_for_context == null:
		# Сохранённое состояние исследования (схема v3) применяется до открытия
		# экрана: сервис создаётся здесь, восстанавливает флаги/объекты/встречи/NPC
		# и (для сохранённой текущей локации) комнату/позицию.
		var fresh_service = ExplorationService.new()
		if fresh_service.configure(model.duplicate(true)):
			session.restore_exploration_into_service(fresh_service, floor_id, spawn_id)
			service_for_context = fresh_service
	var hero_life: Dictionary = {}
	if not session.heroes.is_empty():
		var raw_hero_life: Variant = (session.heroes[0] as Dictionary).get("life", {})
		if typeof(raw_hero_life) == TYPE_DICTIONARY:
			hero_life = raw_hero_life
	# Этап N2: автономный хаб — camp_foothold тоже открывается observer-режимом
	# (жизнь гильдии без ручного управления: точки открываются маркерами/меню;
	# ИИ-экспедиция в хабе не запускается — см. WorldScreen._process_observer).
	# force_manual_world — debug/legacy-флаг ручного управления (старые тесты/отладка);
	# в обычной игре выключен.
	var control_mode := "manual" if force_manual_world else "observer"
	var context := {
		"model": model,
		"input_adapter": input_adapter,
		"assets": view.assets,
		"world_host": world_host,
		"event_bus": session.event_bus,
		"hero_view": hero_view,
		"hero_id": hero_id,
		"hero_name": hero_name,
		"hero_life": hero_life,
		"control_mode": control_mode,
		"expedition": {"priority": "explore_all"},
		"hub_actors": _world_hub_actors(hero_id) if floor_id == "camp_foothold" else {},
	}
	if service_for_context != null:
		context["service"] = service_for_context
	var opened: bool = bool(view.world_screen.open_world(context))
	if not opened:
		_append_log("[color=#ff9d9d]Не удалось открыть экран мира: %s[/color]" % String(view.world_screen.last_error))
		_refresh_ui()
		return false
	_world_floor_id = floor_id
	_sync_world_state()
	if service_override == null and not spawn_id.is_empty() and not spawn_override_applied and view.world_screen.is_open():
		view.world_screen.append_notice("Точка прибытия не найдена — вход по умолчанию.")
	if from_travel:
		if screen_stack.current_id() == "world":
			screen_stack.replace("world", {"world_id": floor_id}, view.world_screen)
		else:
			screen_stack.push("world", {"world_id": floor_id}, view.world_screen)
	else:
		if screen_stack.current_id() == "":
			screen_stack.push("main", {}, view.main_screen_node())
		screen_stack.push("world", {"world_id": floor_id}, view.world_screen)
	_refresh_hub_shell()
	return true

## Переход между этажами (Врата лагеря -> floor_001, выход из Входного зала -> лагерь
## и т.д.). Состояние исследования каждого этажа сохраняется в рамках визита.
func _on_world_travel_requested(floor_ref: String, spawn_id: String) -> void:
	if view == null or not view.is_world_visible():
		return
	var parts := floor_ref.strip_edges().split("/", true)
	if parts.size() != 2 or String(parts[0]) != "floors":
		_append_log("[color=#ff9d9d]Некорректный переход: %s[/color]" % floor_ref)
		return
	var target_floor_id := String(parts[1]).strip_edges()
	if target_floor_id.is_empty():
		return
	# Этап N3a: выход из туториального этажа в лагерь. Пока обучение не завершено,
	# переход завершает обучение только при достигнутой цели (осмотрена
	# тренировочная цель); иначе — понятный отказ остаться на этаже.
	if _world_floor_id == session.get_tutorial_floor_id() and target_floor_id == "camp_foothold" and session.is_tutorial_pending():
		if not _tutorial_goal_reached() and not _tutorial_completion_pending:
			if view.world_screen != null:
				view.world_screen.append_notice("Обучение ещё не завершено: осмотрите тренировочную цель во дворе.")
				# Отклонённый отзыв не замораживает наблюдателя: экспедиция снова active.
				view.world_screen.resume_expedition_after_refused_withdraw()
			return
		if session.is_tutorial_pending():
			_sync_world_state()
			_apply_tutorial_completion()
	# Этап N3a: во время обязательного обучения переход куда-либо, кроме
	# туториального этажа и лагеря (через него — только после завершения),
	# отклоняется. Прямые тестовые сценарии без стартового обучения не задеты.
	if _tutorial_flow_active() and target_floor_id != "camp_foothold" and target_floor_id != session.get_tutorial_floor_id():
		if view.world_screen != null:
			view.world_screen.append_notice("Сначала завершите обучение — этаж 1 откроется после него.")
		return
	_sync_world_state()
	var current_service = view.world_screen.current_service()
	if current_service != null and not _world_floor_id.is_empty():
		_world_services[_world_floor_id] = current_service
	var target_service: Variant = _world_services.get(target_floor_id, null)
	var travel_spawn_id := spawn_id
	# Этап N3b: вход на этаж Башни (Врата/карта) — продолжение активного забега
	# либо новый забег со сбросом состояния этажа (мета/звёзды сохраняются).
	var target_model_result: Dictionary = session.load_world_model(target_floor_id)
	if bool(target_model_result.get("ok", false)) and typeof(target_model_result.get("model", null)) == TYPE_DICTIONARY:
		var target_model: Dictionary = target_model_result.get("model", {})
		if FloorRunRules.is_tower_floor(target_floor_id, target_model):
			# Гейт обучения уже проверен выше (_tutorial_flow_active); карта
			# приключений дополнительно проверяет get_floor_access в _launch_adventure_floor.
			var run_result: Dictionary = session.begin_or_resume_floor_run(target_floor_id, target_model)
			if String(run_result.get("action", "")) == "started":
				# Сброс забега: старый in-memory сервис этажа не переиспользуется,
				# вход — точка входа этажа (spawn из сброшенного состояния).
				_world_services.erase(target_floor_id)
				target_service = null
				travel_spawn_id = ""
	var opened := _open_world_floor(target_floor_id, travel_spawn_id, target_service, true)
	if opened:
		_autosave_world()
		# Этап N3a: после обучения показываем награду и открытые разделы в хабе.
		if not _tutorial_notice.is_empty() and view.world_screen != null:
			view.world_screen.append_notice(_tutorial_notice)
			_tutorial_notice = ""
		_refresh_hub_shell()
		# Этап N3b: возврат в хаб после итогов забега открывает карту приключений
		# с обновлёнными звёздами/метой.
		if _open_adventure_after_travel:
			_open_adventure_after_travel = false
			if _should_show_hub_shell() and view.hub_shell != null:
				_adventure_message = ""
				_refresh_hub_shell_data()
				view.hub_shell.open_screen("adventure")
	elif view.world_screen != null and view.world_screen.is_open():
		view.world_screen.append_notice("Переход не удался: цель недоступна.")

## Точка сохранения в мире (Кристалл памяти): запрос сохранения прогресса.
func _on_world_save_requested() -> void:
	if view == null:
		return
	_sync_world_state()
	var saved := session.save_progress()
	var message := "Сохранение выполнено у Кристалла памяти." if saved else "Не удалось сохранить прогресс у Кристалла памяти."
	if view.world_screen != null:
		view.world_screen.append_notice(message)
	if saved:
		_append_log("[color=#9fe0ff]%s[/color]" % message)
	else:
		_append_log("[color=#ff9d9d]%s[/color]" % message)
	_refresh_ui()

## Награда сундука/объекта: применяется application-слоем (GameSession.apply_world_reward)
## однократно; флаги награды пробрасываются в домен текущего мира.
func _on_world_reward_requested(reward_ref: String, _context: Dictionary) -> void:
	if view == null or view.world_screen == null:
		return
	# Этап N3b: синхронизируем состояние забега до применения награды — расчёт
	# звёзд при завершении этапа видит актуальные флаги/посещённые комнаты/сундуки.
	_sync_world_state()
	var result: Dictionary = session.apply_world_reward(reward_ref)
	var message := String(result.get("message", ""))
	if bool(result.get("ok", false)):
		var flags: Array = result.get("flags", []) if typeof(result.get("flags", [])) == TYPE_ARRAY else []
		view.world_screen.apply_flags(flags)
		view.world_screen.append_notice(message)
		_append_log("[color=#ffe27a]%s[/color]" % message)
		# Этап N3b: завершение этажа — итог забега (звёзды/награды/«В хаб»).
		_handle_live_floor_run_finalized(result)
		_autosave_world()
	elif String(result.get("reason", "")) == "already_claimed":
		view.world_screen.append_notice("Награда уже получена ранее.")
	else:
		view.world_screen.append_notice("Награда недоступна: %s" % message)
	_refresh_ui()

## Встреча из мира (этап 4): EncounterRequest из контента → бой существующим
## BattleManager (с явным roster существ контента) → EncounterResult →
## BattleOutcomeApplier → возврат в мир на то же место (или откат при поражении).
func _on_world_encounter_requested(payload: Dictionary) -> void:
	if view == null or view.world_screen == null or not view.world_screen.is_open():
		return
	var started := start_world_encounter(payload)
	if not bool(started.get("ok", false)):
		var message := String(started.get("message", "Встреча недоступна."))
		view.world_screen.append_notice(message)
		_append_log("[color=#ff9d9d]%s[/color]" % message)

## Публичная точка запуска встречи из мира (используется обработчиком сигнала
## WorldScreen и headless-тестами). payload: encounter_ref, trigger_id, source,
## title. Бой считается синхронно через BattleManager на карте мира (без боковой
## арены BattleArena). Возвращает {ok, request, result, message}.
func start_world_encounter(payload: Dictionary) -> Dictionary:
	if view == null or view.world_screen == null or not view.world_screen.is_open():
		return {"ok": false, "request": {}, "message": "Мир не открыт."}
	if battle_running or _world_battle_engaged():
		return {"ok": false, "request": {}, "message": "Бой уже идёт."}
	var encounter_ref := String(payload.get("encounter_ref", "")).strip_edges()
	if encounter_ref.is_empty():
		return {"ok": false, "request": {}, "message": "Некорректная встреча: нет ссылки."}
	var service = view.world_screen.current_service()
	if service == null:
		return {"ok": false, "request": {}, "message": "Мир недоступен."}
	var room_id := ""
	var room_ref := ""
	var position_before := Vector2.ZERO
	var facing_before := "down"
	if service.has_method("current_room_id"):
		room_id = String(service.current_room_id())
	if service.has_method("current_room_ref"):
		room_ref = String(service.current_room_ref())
	if service.has_method("position"):
		position_before = service.position()
	if service.has_method("facing"):
		facing_before = String(service.facing())
	var request_result: Dictionary = session.build_encounter_request(encounter_ref, {
		"room_ref": room_ref,
		"trigger_id": String(payload.get("trigger_id", "")).strip_edges(),
		"source": String(payload.get("source", "trigger")).strip_edges(),
		"title": String(payload.get("title", "")),
		"context": {"floor": _world_floor_id, "guild_day": session.guild_time, "room_ref": room_ref},
	})
	if not bool(request_result.get("ok", false)):
		var first_error := "Встреча недоступна."
		var raw_errors: Variant = request_result.get("errors", [])
		if typeof(raw_errors) == TYPE_ARRAY and not (raw_errors as Array).is_empty():
			var raw_first: Variant = (raw_errors as Array)[0]
			if typeof(raw_first) == TYPE_DICTIONARY:
				first_error = String((raw_first as Dictionary).get("message", first_error))
		# Ошибка контента/сборки не должна «сжигать» одноразовый триггер:
		# освобождаем встречу, чтобы после исправления её можно было запустить снова.
		if service.has_method("mark_encounter_failed"):
			var failed_id := encounter_ref.get_file()
			if not failed_id.is_empty():
				service.mark_encounter_failed(failed_id)
				_sync_world_state()
				# Этап N1: неудачный запуск встречи не должен вызывать повторные
				# попытки ИИ (директор помечает встречу как проваленную и обходит зону).
				if view.world_screen != null and view.world_screen.has_method("notify_battle_outcome"):
					view.world_screen.notify_battle_outcome({"encounter_id": failed_id, "victory": false})
		return {"ok": false, "request": {}, "message": first_error}
	var request: Dictionary = request_result.get("request", {})
	var request_enemies: Array = request.get("enemies", []) if typeof(request.get("enemies", null)) == TYPE_ARRAY else []
	var encounter_id := String(request.get("encounter_id", "")).strip_edges()
	var floor_id := String(request.get("floor_id", "")).strip_edges()
	var title := String(request.get("title", encounter_id))
	_world_battle = {
		"request": request,
		"request_id": String(request.get("request_id", "")),
		"encounter_ref": encounter_ref,
		"encounter_id": encounter_id,
		"floor_id": floor_id,
		"title": title,
		"source": String(payload.get("source", "trigger")).strip_edges(),
		"trigger_id": String(payload.get("trigger_id", "")).strip_edges(),
		"room_id": room_id,
		"pre_room_id": room_id,
		"pre_position": position_before,
		"pre_facing": facing_before,
		"finished": false,
	}
	_world_battle_events.clear()
	_arena_hold_result = false
	# Бой из мира считается асинхронно на карте мира (без переключения на
	# BattleArena). Мир ставится на паузу, бой начинается, _process продвигает
	# его каждый кадр до `_on_battle_finished` → `_finish_world_battle`.
	battle = Battle.new(int(request.get("seed", 0)))
	battle.setup(heroes, _floor_number_for_id(floor_id), battle_rules, session.get_rpg_catalogs(), request_enemies)
	battle.battle_event.connect(_on_battle_event)
	battle.state_changed.connect(_on_battle_state_changed)
	battle.battle_finished.connect(_on_battle_finished)
	battle_running = true
	_last_order_notice = ""
	focus_button.text = "Тактический приказ"
	pause_button.text = "Пауза"
	view.clear_log()
	_append_log("[color=#ffd37a]Встреча: %s.[/color]" % title)
	session.event_bus.publish("encounter_started", {"request": request.duplicate(true)})
	# Боевой экран поверх мира (без боковой арены BattleArena): стек показывает
	# основной экран меню поверх приостановленного мира; мир не закрыт, его
	# сцена/сервис/позиция сохраняются.
	screen_stack.push("battle", {"encounter_ref": encounter_ref, "request_id": String(request.get("request_id", ""))}, view.main_screen_node())
	view.world_screen.set_world_paused(true)
	battle.start()
	_refresh_ui()
	return {"ok": true, "request": request, "message": ""}

func is_world_battle_active() -> bool:
	return not _world_battle.is_empty() and not bool(_world_battle.get("finished", false))

func _world_battle_active() -> bool:
	return is_world_battle_active()

func _world_battle_engaged() -> bool:
	return is_world_battle_active() or _world_battle_pending_return

func _floor_number_for_id(floor_id: String) -> int:
	var digits := ""
	for index in range(floor_id.length()):
		var ch := floor_id.substr(index, 1)
		if ch >= "0" and ch <= "9":
			digits += ch
		elif not digits.is_empty():
			break
	if digits.is_empty():
		return maxi(1, floor_number)
	var value := int(digits)
	return value if value > 0 else maxi(1, floor_number)

## Завершение боя из мира: EncounterResult (идентичность существ, seed, раунды,
## выжившие, расходники) → BattleOutcomeApplier → синхронизация домена мира,
## автосохранение, баннер результата на арене и ожидание возврата в мир.
func _finish_world_battle(victory: bool) -> void:
	if not _world_battle.is_empty():
		_world_battle["finished"] = true
	_arena_hold_result = true
	if view != null:
		view.set_arena_paused(false)
	var consumable_usage: Dictionary = {}
	if battle != null:
		consumable_usage = battle.get_rpg_consumable_usage()
	var request: Dictionary = _world_battle.get("request", {}) if typeof(_world_battle.get("request", null)) == TYPE_DICTIONARY else {}
	var party_result: Array = []
	var enemies_result: Array = []
	var rounds := 0
	var elapsed_seconds := 0.0
	if battle != null:
		rounds = battle.rounds_played
		elapsed_seconds = battle.total_elapsed
		for hero in battle.party:
			var hp_after := clampi(int(hero.get("hp", 0)), 0, maxi(1, int(hero.get("max_hp", 1))))
			party_result.append({
				"hero_id": String(hero.get("id", "")),
				"name": String(hero.get("name", "Герой")),
				"hp_after": hp_after,
				"max_hp": maxi(1, int(hero.get("max_hp", 1))),
				"alive": hp_after > 0 and bool(hero.get("alive", hp_after > 0)),
			})
		for enemy in battle.enemies:
			var enemy_hp := maxi(0, int(enemy.get("hp", 0)))
			enemies_result.append({
				"enemy_id": String(enemy.get("id", enemy.get("enemy_id", ""))),
				"creature_id": String(enemy.get("creature_id", "")),
				"variant": String(enemy.get("variant", "")),
				"name": String(enemy.get("name", "Противник")),
				"level": maxi(1, int(enemy.get("level", 1))),
				"hp_after": enemy_hp,
				"max_hp": maxi(1, int(enemy.get("max_hp", maxi(1, enemy_hp)))),
				"defeated": enemy_hp <= 0 or not bool(enemy.get("alive", true)),
				"is_elite": bool(enemy.get("is_elite", false)),
				"is_boss": bool(enemy.get("is_boss", false)),
			})
	var result: Dictionary = EncounterContracts.make_result({
		"request": request,
		"encounter_ref": String(_world_battle.get("encounter_ref", request.get("encounter_ref", ""))),
		"encounter_id": String(_world_battle.get("encounter_id", request.get("encounter_id", ""))),
		"floor_id": String(_world_battle.get("floor_id", request.get("floor_id", ""))),
		"title": String(_world_battle.get("title", request.get("title", ""))),
		"outcome": EncounterContracts.OUTCOME_VICTORY if victory else EncounterContracts.OUTCOME_DEFEAT,
		"victory": victory,
		"rounds": rounds,
		"elapsed_seconds": elapsed_seconds,
		"seed": int(request.get("seed", 0)),
		"attempt": maxi(1, int(request.get("attempt", 1))),
		"party": party_result,
		"enemies": enemies_result,
		"events": _world_battle_events.duplicate(true),
		"consumables_used": consumable_usage,
		"orders": battle.get_order_history() if battle != null else [],
		"order_summary": battle.get_order_summary() if battle != null else {},
	})
	var outcome: Dictionary = session.apply_encounter_result(result)
	_last_world_encounter_outcome = outcome
	if not _world_battle.is_empty():
		_world_battle["outcome"] = outcome
		_world_battle["result"] = result
	var outcome_ok := bool(outcome.get("ok", false))
	var already_cleared := String(outcome.get("reason", "")) == "already_cleared"
	var outcome_flags: Array = outcome.get("flags", []) if typeof(outcome.get("flags", [])) == TYPE_ARRAY else []
	var service = view.world_screen.current_service() if view != null and view.world_screen != null else null
	if service != null:
		var encounter_id := String(_world_battle.get("encounter_id", result.get("encounter_id", "")))
		if victory and (outcome_ok or already_cleared):
			if not encounter_id.is_empty():
				service.mark_encounter_cleared(encounter_id)
			for raw_flag in outcome_flags:
				service.set_flag(String(raw_flag))
		elif (not victory and outcome_ok) or (victory and not outcome_ok and not already_cleared):
			# Поражение или несостоявшееся завершение победы (например, награда не
			# выдана): встреча остаётся доступной для повтора, откат к точке входа
			# комнаты для зонового триггера (без мгновенного цикла).
			outcome_flags = []
			if not encounter_id.is_empty():
				service.mark_encounter_failed(encounter_id)
			if String(_world_battle.get("source", "trigger")) == "trigger":
				var pre_room := String(_world_battle.get("pre_room_id", _world_battle.get("room_id", "")))
				if not pre_room.is_empty():
					service.enter_room(pre_room, "")
	if outcome_ok or already_cleared:
		_sync_world_state()
		_autosave_world()
	if view != null:
		_refresh_ui()
		var display_victory := victory and (outcome_ok or already_cleared)
		var subtitle := ""
		if display_victory:
			subtitle = "Этаж пройден" if bool(outcome.get("floor_cleared", false)) else "Встреча пройдена"
		elif victory:
			subtitle = "Встреча не завершена — можно повторить"
		else:
			subtitle = "Отряд отступает — можно повторить"
		# Показать панель исхода боя поверх карты мира (вместо боковой арены BattleArena).
		if view.world_screen != null:
			view.world_screen.show_battle_result({
				"victory": display_victory,
				"floor": _floor_number_for_id(String(_world_battle.get("floor_id", ""))),
				"subtitle": subtitle,
				"title": String(_world_battle.get("title", "")),
				"message": String(outcome.get("message", "Бой завершён.")),
				"party": party_result,
				"enemies": enemies_result,
				"xp_reward": int(outcome.get("xp_reward", 0)),
				"xp_applied": int(outcome.get("xp_applied", 0)),
				"gold_reward": int(outcome.get("gold_reward", 0)),
				"rounds": rounds,
			})
	var summary_message := String(outcome.get("message", "Бой завершён."))
	if not summary_message.is_empty():
		_append_log("[color=#ffe27a]%s[/color]" % summary_message if victory else "[color=#ff9d9d]%s[/color]" % summary_message)
	# Завершённый мировой бой больше не должен реагировать на повторные сигналы
	# battle_finished (иначе возможна повторная обработка как legacy-боя).
	if battle != null and battle.battle_finished.is_connected(_on_battle_finished):
		battle.battle_finished.disconnect(_on_battle_finished)
	_world_battle_pending_return = true
	_refresh_ui()

## Возврат из боя в мир (Enter / кнопка «Вернуться в мир» / тестовый API):
## снимает боевой экран, возобновляет мир на той же сцене/сервисе, показывает
## сообщение об итоге и наградах в панели мира. Возвращает сводку последствий.
func _return_from_world_battle() -> Dictionary:
	if not _world_battle_pending_return:
		return {}
	_world_battle_pending_return = false
	_arena_hold_result = false
	battle_running = false
	var outcome: Dictionary = _last_world_encounter_outcome
	var ws = view.world_screen if view != null else null
	if screen_stack.current_id() == "battle":
		screen_stack.pop()
	if ws != null and ws.is_open():
		ws.resume_after_battle(String(outcome.get("message", "Бой завершён.")))
		var battle_result: Dictionary = {}
		if typeof(_world_battle.get("result", null)) == TYPE_DICTIONARY:
			battle_result = _world_battle.get("result") as Dictionary
		if ws.has_method("notify_battle_outcome"):
			ws.notify_battle_outcome(battle_result)
	_world_battle = {}
	_last_world_encounter_outcome = {}
	_last_order_notice = ""
	_refresh_ui()
	return outcome

## Тестовый/скриптовый API возврата из боя в мир (то же, что Enter на экране
## результата). Возвращает сводку последствий или {}.
func continue_world_after_battle() -> Dictionary:
	return _return_from_world_battle()

## Тестовый API этапа 2B: завершить встречу без реального боя (награда/флаги/завершение этажа).
## Синхронизирует домен текущего мира: mark_encounter_cleared + on_victory-флаги; при
## already_cleared (после переоткрытия мира) идемпотентно применяет флаги победы к домену.
func complete_world_encounter(encounter_ref: String) -> Dictionary:
	var result: Dictionary = session.complete_world_encounter(encounter_ref)
	var result_floor_id := String(result.get("floor_id", ""))
	var world_open: bool = view != null and view.world_screen != null and view.world_screen.is_open()
	var matches_floor := world_open and not result_floor_id.is_empty() and result_floor_id == _world_floor_id
	var flags: Array = result.get("flags", []) if typeof(result.get("flags", [])) == TYPE_ARRAY else []
	var ok := bool(result.get("ok", false))
	var reason := String(result.get("reason", ""))
	if ok and matches_floor:
		var encounter_id := String(result.get("encounter_id", ""))
		var service = view.world_screen.current_service()
		if service != null and not encounter_id.is_empty():
			service.mark_encounter_cleared(encounter_id)
	if (ok or reason == "already_cleared") and matches_floor and (not flags.is_empty() or ok):
		view.world_screen.apply_flags(flags)
		view.world_screen.append_notice(String(result.get("message", "")))
	if ok:
		_append_log("[color=#ffe27a]%s[/color]" % String(result.get("message", "")))
		_autosave_world()
		_refresh_ui()
	elif reason == "already_cleared" and matches_floor:
		_refresh_ui()
	return result

## Закрывает мир и возвращает основной экран меню (ScreenStack: pop -> main).
func _close_world() -> void:
	if view == null or not view.is_world_visible():
		return
	if view.hub_shell != null:
		view.hub_shell.close_screen()
	_sync_world_state()
	if view.is_hub_visible():
		view.clear_hub_bubbles()
		view.set_hub_visible(false)
	view.world_screen.close_world()
	_world_services.clear()
	_world_floor_id = ""
	while not screen_stack.is_empty() and screen_stack.current_id() != "main":
		screen_stack.pop()
	if screen_stack.is_empty():
		screen_stack.push("main", {}, view.main_screen_node())
	_refresh_ui()

# --- Этап N2: UX-каркас хаба (HubShell) -------------------------------------------

## Показывать ли UX-каркас: только в автономном хабе camp_foothold (observer,
## не debug-manual), когда открыт экран мира и не открыта панель точки/бой.
func _should_show_hub_shell() -> bool:
	if view == null or view.hub_shell == null or view.world_screen == null:
		return false
	if not view.is_world_visible():
		return false
	if _world_floor_id != "camp_foothold":
		return false
	if force_manual_world or view.world_screen.control_mode == "manual":
		return false
	if view.is_hub_visible() or _world_battle_engaged():
		return false
	if screen_stack.current_id() != "world":
		return false
	return true

## Синхронизирует видимость и данные UX-каркаса с текущим состоянием игры.
func _refresh_hub_shell() -> void:
	if view == null or view.hub_shell == null:
		return
	var shell = view.hub_shell
	var show := _should_show_hub_shell()
	if view.world_screen != null:
		view.world_screen.set_hub_shell_chrome(show)
	if not show:
		if shell.is_shell_visible() or shell.has_open_screen():
			shell.set_shell_visible(false)
		return
	if not shell.is_shell_visible():
		shell.set_shell_visible(true)
	shell.set_status({
		"gold": gold,
		"seals": session.get_zov_seals(),
		"tutorial_done": session.tutorial_done,
		"floor": floor_number,
		"day": session.guild_time,
		"solo": session.is_solo_phase(),
		"guild_locked": session.is_guild_locked()
	})
	_refresh_hub_shell_data()

func _refresh_hub_shell_data() -> void:
	if view == null or view.hub_shell == null:
		return
	var shell = view.hub_shell
	shell.set_party_view(_build_party_view())
	shell.set_hero_view(_build_hero_shell_view())
	shell.set_adventure_view(_build_adventure_view())
	shell.set_guild_view(_build_guild_shell_view())
	var summons_view: Dictionary = session.get_unified_summon_view()
	summons_view["message"] = _summons_message if not _summons_message.is_empty() else String(summons_view.get("message", ""))
	summons_view["message_is_error"] = _summons_message_is_error
	shell.set_summons_view(summons_view)

func _hero_record_by_id(hero_id: String) -> Dictionary:
	var normalized := hero_id.strip_edges()
	if normalized.is_empty():
		return {}
	for hero in heroes:
		if _hero_id(hero) == normalized:
			return hero
	for hero in session.reserve:
		if _hero_id(hero) == normalized:
			return hero
	return {}

func _catalog_entry_name(catalog_name: String, entry_id: String) -> String:
	var normalized := entry_id.strip_edges()
	if normalized.is_empty():
		return ""
	var cache_key := "%s:%s" % [catalog_name, normalized]
	if _catalog_names_cache.has(cache_key):
		return String(_catalog_names_cache[cache_key])
	var display_name := normalized
	var catalogs: Dictionary = session.get_rpg_catalogs()
	var raw: Variant = catalogs.get(catalog_name, null)
	if typeof(raw) == TYPE_ARRAY:
		for item in (raw as Array):
			if typeof(item) != TYPE_DICTIONARY:
				continue
			var entry: Dictionary = item
			if String(entry.get("id", "")).strip_edges() != normalized:
				continue
			var entry_name := String(entry.get("name", "")).strip_edges()
			if not entry_name.is_empty():
				display_name = entry_name
			break
	_catalog_names_cache[cache_key] = display_name
	return display_name

func _enrich_collection_entry(entry: Dictionary) -> Dictionary:
	var enriched: Dictionary = entry.duplicate(true)
	var hero_id := String(enriched.get("hero_id", "")).strip_edges()
	var hero_class := String(enriched.get("class", "")).strip_edges()
	var rarity := String(enriched.get("rarity", "")).strip_edges()
	var hero := _hero_record_by_id(hero_id)
	enriched["title"] = String(hero.get("title", "")).strip_edges()
	enriched["stars"] = int(hero.get("stars", 0))
	enriched["roles"] = hero.get("roles", [])
	enriched["class_caption"] = _catalog_entry_name("classes", hero_class)
	enriched["portrait"] = view.hero_portrait_texture(hero_id, hero_class, rarity) if view != null else null
	# Этап N3a: обученный авторский не-боец сохраняет свой портрет (content/citizens).
	var citizen_portrait := String(hero.get("citizen_portrait", "")).strip_edges()
	if not citizen_portrait.is_empty() and view != null and view.assets != null:
		var citizen_texture = view.assets.texture_from_path(citizen_portrait)
		if citizen_texture != null:
			enriched["portrait"] = citizen_texture
	return enriched

func _roles_caption(raw_roles: Variant) -> String:
	var labels: Array[String] = []
	if typeof(raw_roles) == TYPE_ARRAY:
		for raw_role in (raw_roles as Array):
			var role_key := String(raw_role).strip_edges()
			if role_key.is_empty():
				continue
			var caption := role_key
			match role_key:
				"tank":
					caption = "Танк"
				"support":
					caption = "Поддержка"
				"dps":
					caption = "Урон"
				"healer":
					caption = "Лекарь"
			if not labels.has(caption):
				labels.append(caption)
	return " / ".join(labels)

func _build_party_view() -> Dictionary:
	var party: Array = []
	var reserve: Array = []
	for entry in session.get_collection_view():
		var enriched := _enrich_collection_entry(entry)
		if bool(entry.get("in_party", false)):
			party.append(enriched)
		else:
			reserve.append(enriched)
	return {
		"party": party,
		"reserve": reserve,
		"party_max": SaveManager.MAX_PARTY_SIZE,
		"reserve_max": SaveManager.MAX_RESERVE_SIZE,
		"selected_hero_id": selected_hero_id,
		"guild_locked": session.is_guild_locked(),
		"reserve_full": session.reserve.size() >= SaveManager.MAX_RESERVE_SIZE,
		"message": _hub_shell_message,
		"message_is_error": _hub_shell_message_is_error
	}

func _hero_detail_text(hero: Dictionary) -> String:
	if hero.is_empty():
		return "Нет героев."
	var context := {"heroes": heroes}
	var initiative := _selected_hero_initiative()
	if not initiative.is_empty():
		context["initiative"] = initiative
	var life_detail := _format_hero_life(hero, context)
	var rpg_detail := rpg_profile_formatter.format(hero, session.get_rpg_catalogs())
	return "%s\n\n%s" % [life_detail, rpg_detail]

func _build_hero_shell_view() -> Dictionary:
	var entries: Array = []
	var selected: Dictionary = {}
	for entry in session.get_collection_view():
		var enriched := _enrich_collection_entry(entry)
		entries.append(enriched)
		if String(enriched.get("hero_id", "")).strip_edges() == selected_hero_id:
			selected = enriched.duplicate(true)
	if not selected.is_empty():
		var hero := _hero_record_by_id(selected_hero_id)
		var class_caption := _catalog_entry_name("classes", String(hero.get("class", "")))
		var race_caption := ""
		var raw_rpg: Variant = hero.get("rpg", null)
		if typeof(raw_rpg) == TYPE_DICTIONARY:
			race_caption = _catalog_entry_name("races", String((raw_rpg as Dictionary).get("race_id", "")))
		var meta_parts: Array[String] = []
		if not race_caption.is_empty():
			meta_parts.append(race_caption)
		if not class_caption.is_empty():
			meta_parts.append(class_caption)
		var rarity_text := String(hero.get("rarity", ""))
		if not rarity_text.is_empty():
			meta_parts.append(rarity_text)
		var stars_value := int(hero.get("stars", 0))
		if stars_value > 0:
			meta_parts.append("%d★" % stars_value)
		meta_parts.append("Ур. %d" % int(hero.get("level", 1)))
		meta_parts.append("В отряде" if bool(selected.get("in_party", false)) else "Резерв")
		var roles_text := _roles_caption(hero.get("roles", []))
		if not roles_text.is_empty():
			meta_parts.append("Роли: %s" % roles_text)
		selected["meta_text"] = " · ".join(meta_parts)
		var max_hp := int(hero.get("max_hp", selected.get("max_hp", 0)))
		selected["stats_text"] = "HP %d/%d · АТК %d · ЗАЩ %d" % [
			int(hero.get("hp", 0)), max_hp,
			int(hero.get("attack", 0)), int(hero.get("defense", 0))
		]
		selected["detail_text"] = _hero_detail_text(hero)
		selected["authored_view"] = view.authored_view_for(selected_hero_id) if view != null else {}
		# Этап N3a: искры развития выбранного героя и вложение для бойца ростера.
		# Ключ искр обученного авторского не-бойца — id шаблона `cit_*`.
		var spark_cost := session.get_spark_invest_cost()
		var spark_xp := session.get_spark_invest_xp()
		var hero_sparks := session.get_character_spark_count(session.get_character_spark_key(selected_hero_id))
		selected["is_roster_hero"] = true
		selected["sparks"] = hero_sparks
		selected["sparks_cost"] = spark_cost
		selected["sparks_xp"] = spark_xp
		selected["can_invest_sparks"] = spark_cost > 0 and hero_sparks >= spark_cost
		selected["sparks_hint"] = "искры копятся для развития персонажа"
	return {"entries": entries, "selected": selected, "message": _hub_shell_message}

func _build_adventure_view() -> Dictionary:
	var nodes: Array = []
	var saved_floor := session.get_world_resume_floor_id()
	var tutorial_floor := session.get_tutorial_floor_id()
	var tutorial_view: Dictionary = session.get_tutorial_view()
	for floor_id in session.get_world_floor_ids():
		var normalized := String(floor_id).strip_edges()
		if normalized.is_empty() or normalized == "camp_foothold":
			continue
		var model_result: Dictionary = session.load_world_model(normalized)
		if not bool(model_result.get("ok", false)):
			continue
		var model: Dictionary = model_result.get("model", {}) if typeof(model_result.get("model", null)) == TYPE_DICTIONARY else {}
		var floor_name := String(model.get("name", normalized)).strip_edges()
		var description := String(model.get("description", "")).strip_edges()
		var difficulty: Dictionary = model.get("difficulty", {}) if typeof(model.get("difficulty", null)) == TYPE_DICTIONARY else {}
		var tier := int(difficulty.get("tier", 0))
		var level_hint: Array = difficulty.get("level_hint", []) if typeof(difficulty.get("level_hint", null)) == TYPE_ARRAY else []
		var difficulty_text := "Сложность: %d" % tier
		if level_hint.size() >= 2:
			difficulty_text += " · уровень отряда %d–%d" % [int(level_hint[0]), int(level_hint[1])]
		if normalized == tutorial_floor:
			# Этап N3a: узел «Обучение» (туториальный этаж) — доступен всегда,
			# прогресс туториала не сбрасывается (проходится один раз).
			var tutorial_pending := bool(tutorial_view.get("pending", false))
			var reward_seals := int(tutorial_view.get("reward_seals", 0))
			nodes.append({
				"floor_id": normalized,
				"name": "Обучение · %s" % floor_name,
				"description": description,
				"difficulty_text": "Обучение · наблюдатель (отряд идёт сам) · награда: %d Печатей Зова" % reward_seals,
				"stars_text": "☆☆☆ · 0★",
				"badge_text": ("Обучение не пройдено" if tutorial_pending else "Обучение пройдено"),
				"first_clear": not tutorial_pending,
				"status_text": ("Обучение ещё не пройдено — откроет Призыв и этаж 1" if tutorial_pending else "Обучение пройдено — можно повторить"),
				"can_launch": true,
				"launch_label": "Начать обучение" if tutorial_pending else "Повторить обучение",
				"locked": false
			})
			continue
		# Этап N3a: до завершения обучения остальные этажи (в т.ч. floor_001) закрыты.
		var access: Dictionary = session.get_floor_access(normalized)
		var allowed := bool(access.get("allowed", true))
		# Этап N3b: мета забегов (first_clear/звёзды/активный забег) из floor_progress.
		var run_info: Dictionary = session.get_floor_run_info(normalized)
		var first_clear := bool(run_info.get("first_clear", false))
		var best_stars := int(run_info.get("best_stars", 0))
		var active_here := bool(run_info.get("active_run", false))
		var any_active := bool(run_info.get("any_active_run", false))
		var stars_text := FloorRunRules.stars_text(best_stars)
		var status_text := "Первое прохождение — уникальная награда за первое завершение"
		var badge_text := "Первое прохождение"
		var launch_label := "Отправить отряд"
		if not allowed:
			status_text = String(access.get("message", "Этаж пока недоступен."))
			badge_text = "Закрыт до обучения"
			launch_label = "Сначала обучение"
		elif active_here:
			status_text = "Забег №%d идёт — можно продолжить с сохранённого места" % int(run_info.get("active_run_id", 0))
			badge_text = "Забег активен"
			launch_label = "Продолжить на этаже"
		elif first_clear:
			status_text = "Пройдено (повторов: %d) · для нового забега состояние этажа сбрасывается" % int(run_info.get("clears", 0))
			badge_text = "Пройдено"
			launch_label = "Отправить отряд (повторный забег)"
		var can_auto_report := first_clear and allowed and not any_active
		var auto_report_label := "Быстрый отчёт" if (first_clear and allowed) else ""
		var auto_report_hint := ""
		if first_clear and allowed:
			if any_active:
				auto_report_hint = "Сначала завершите или отзовите активный забег."
			else:
				auto_report_hint = "Детерминированный повторный забег без рендера: те же награды повтора, звёзды и последствия."
		var node := {
			"floor_id": normalized,
			"name": floor_name,
			"description": description,
			"difficulty_text": difficulty_text,
			"stars_text": stars_text,
			"stars": best_stars,
			"first_clear": first_clear,
			"badge_text": badge_text,
			"clears": int(run_info.get("clears", 0)),
			"runs": int(run_info.get("runs", 0)),
			"active_run": active_here,
			"any_active_run": any_active,
			"status_text": status_text,
			"can_launch": allowed,
			"launch_label": launch_label if allowed else "Сначала обучение",
			"auto_report_label": auto_report_label,
			"can_auto_report": can_auto_report,
			"auto_report_hint": auto_report_hint,
			"locked": not allowed
		}
		nodes.append(node)
	# Будущие этажи — визуальные узлы-заглушки «Скоро» (без ложной функциональности).
	# unlocked-механика: этаж 2 «открыт по прогрессу» после first_clear этажа 1,
	# но контента floor_002 нет — узел остаётся «Скоро»/заблокирован.
	var floor2_progress_unlocked := session.is_floor_progress_unlocked("floor_002")
	nodes.append({
		"floor_id": "floor_002",
		"name": "Этаж 2 — Туманные галереи",
		"description": "Следующий этаж Башни Завоевателей откроется в будущих обновлениях.",
		"difficulty_text": "Сложность: —",
		"stars_text": "☆☆☆ · 0★",
		"badge_text": "",
		"first_clear": false,
		"progress_unlocked": floor2_progress_unlocked,
		"status_text": "Скоро (прогресс открыт: этаж 1 пройден — контент этажа 2 в разработке)" if floor2_progress_unlocked else "Скоро",
		"can_launch": false,
		"launch_label": "Скоро",
		"locked": true
	})
	return {"nodes": nodes, "message": _adventure_message, "saved_floor_id": saved_floor}

func _build_guild_shell_view() -> Dictionary:
	var hub_view: Dictionary = session.get_hub_view()
	var summary_text := ""
	if not hub_view.is_empty():
		var raw_hub: Variant = hub_view.get("hub", {})
		var raw_summary: Variant = hub_view.get("summary", {})
		var lines: Array[String] = []
		lines.append("%s — %s" % [
			hub_formatter.hub_name(raw_hub if typeof(raw_hub) == TYPE_DICTIONARY else {}),
			hub_formatter.hub_tagline(raw_hub if typeof(raw_hub) == TYPE_DICTIONARY else {})
		])
		if typeof(raw_summary) == TYPE_DICTIONARY:
			lines.append(hub_formatter.format_summary(raw_summary as Dictionary))
		lines.append("День гильдии: %d · Отряд: %d/%d · Резерв: %d/%d" % [
			session.guild_time, heroes.size(), SaveManager.MAX_PARTY_SIZE,
			session.reserve.size(), SaveManager.MAX_RESERVE_SIZE
		])
		summary_text = "\n".join(lines)
	else:
		summary_text = "Хаб недоступен: данные точек не загружены."
	var locations: Array = []
	if not hub_view.is_empty():
		var raw_locations: Variant = hub_view.get("locations", [])
		if typeof(raw_locations) == TYPE_ARRAY:
			for raw_location in (raw_locations as Array):
				if typeof(raw_location) != TYPE_DICTIONARY:
					continue
				var location_entry: Dictionary = raw_location
				var location_id := String(location_entry.get("id", "")).strip_edges()
				if location_id.is_empty():
					continue
				locations.append({
					"id": location_id,
					"name": hub_formatter.location_name(location_entry),
					"locked": bool(location_entry.get("locked", false))
				})
	# Этап N3a: жители гильдии (включая авторских не-бойцов) и обучение.
	var resident_cards: Array = []
	for raw_resident_view in session.get_residents_view():
		if typeof(raw_resident_view) != TYPE_DICTIONARY:
			continue
		var resident_view: Dictionary = raw_resident_view
		var resident: Dictionary = resident_view.get("resident", {}) if typeof(resident_view.get("resident", null)) == TYPE_DICTIONARY else {}
		var resident_id := String(resident.get("id", "")).strip_edges()
		if resident_id.is_empty():
			continue
		var is_unprofessed := bool(resident_view.get("is_unprofessed", false))
		var profession_name := String(resident.get("profession_name", "")).strip_edges()
		if profession_name.is_empty():
			profession_name = "Без профессии"
		var mastery_label := "мастер" if String(resident.get("mastery_level", "apprentice")) == "master" else "подмастерье"
		var card_lines: Array[String] = []
		card_lines.append("%s · %s · %s · %s" % [
			String(resident.get("name", resident_id)), profession_name,
			String(resident.get("rarity", "")), mastery_label
		])
		var status_parts: Array[String] = []
		var talent_label := String(resident.get("talent_label", "")).strip_edges()
		if not talent_label.is_empty():
			status_parts.append(talent_label)
		if bool(resident.get("assigned", false)):
			status_parts.append("на точке: %s" % String(resident.get("assigned_location", "")))
		if bool(resident_view.get("can_train_class", false)):
			status_parts.append("доступно обучение классу: %s (%d золота)" % [String(resident_view.get("train_class_name", "")), int(resident_view.get("train_cost", 0))])
		if bool(resident_view.get("can_promote_master", false)):
			status_parts.append("можно повысить до мастера (%d золота)" % int(resident_view.get("promote_cost", 0)))
		var resident_sparks := int(resident_view.get("sparks", 0))
		if resident_sparks > 0:
			status_parts.append("искры: %d" % resident_sparks)
		if not status_parts.is_empty():
			card_lines.append(" · ".join(status_parts))
		if is_unprofessed and (resident_view.get("profession_options", []) as Array).is_empty():
			card_lines.append("Нет доступных профессий для обучения этой редкости.")
		var portrait_path := String(resident_view.get("portrait_path", "")).strip_edges()
		var portrait_texture = null
		if not portrait_path.is_empty() and view != null and view.assets != null:
			portrait_texture = view.assets.texture_from_path(portrait_path)
		resident_cards.append({
			"id": resident_id,
			"text": "\n".join(card_lines),
			"portrait": portrait_texture,
			"profession_options": resident_view.get("profession_options", []),
			"can_train_class": bool(resident_view.get("can_train_class", false)),
			"train_class_name": String(resident_view.get("train_class_name", "")),
			"can_assign": bool(resident_view.get("can_assign", false)),
			"can_unassign": bool(resident_view.get("can_unassign", false)),
			"can_promote_master": bool(resident_view.get("can_promote_master", false)),
			"sparks": resident_sparks
		})
	var residents_summary: Dictionary = session.get_residents_summary()
	return {
		"summary_text": summary_text,
		"locations": locations,
		"residents": resident_cards,
		"residents_heading": "ЖИТЕЛИ ГИЛЬДИИ (%d/%d) · рабочих мест занято: %d" % [
			int(residents_summary.get("count", 0)), int(residents_summary.get("limit", 0)),
			int(residents_summary.get("assigned", 0))
		],
		"guild_locked": session.is_guild_locked(),
		"lock_hint": session.guild_lock_hint(),
		"message": _guild_message,
		"message_is_error": _guild_message.contains("отклонен") or _guild_message.contains("не прож") or _guild_message.contains("не выполнен")
	}

func _on_hub_shell_nav(screen_id: String) -> void:
	if view == null or view.hub_shell == null:
		return
	var normalized := screen_id.strip_edges()
	if normalized == "menu":
		# «Меню» — старая main-UI (полный legacy-пульт/настройки/пауза).
		if view.hub_shell != null:
			view.hub_shell.close_screen()
		_close_world()
		return
	if not _should_show_hub_shell():
		return
	if normalized == "hero" or normalized == "party":
		if view.hub_shell.current_screen() == normalized:
			view.hub_shell.close_screen()
			return
	_hub_shell_message = ""
	_hub_shell_message_is_error = false
	_adventure_message = ""
	_guild_message = ""
	_summons_message = ""
	_summons_message_is_error = false
	_refresh_hub_shell_data()
	view.hub_shell.open_screen(normalized)

func _on_hub_shell_back() -> void:
	if view == null or view.hub_shell == null:
		return
	if view.hub_shell.has_open_screen():
		_hub_shell_message = ""
		_hub_shell_message_is_error = false
		view.hub_shell.close_screen()
		return
	# Без открытого экрана «Назад»/Esc в хабе открывает старое меню (см. _close_world).
	_close_world()

func _on_hub_shell_hero_selected(hero_id: String) -> void:
	var normalized := hero_id.strip_edges()
	if normalized.is_empty():
		return
	selected_hero_id = normalized
	_refresh_ui()

func _on_hub_shell_party_action(action: String, hero_id: String, other_id: String) -> void:
	if view == null or battle_running or _world_battle_engaged():
		return
	_release_arena_result_hold()
	var normalized_action := action.strip_edges()
	var normalized_hero := hero_id.strip_edges()
	var normalized_other := other_id.strip_edges()
	if normalized_action == "select":
		if normalized_hero.is_empty():
			return
		selected_hero_id = normalized_hero
		_hub_shell_message = ""
		_hub_shell_message_is_error = false
		_refresh_ui()
		return
	var result: Dictionary = {}
	match normalized_action:
		"promote":
			result = session.promote_reserve_hero(normalized_hero)
		"demote":
			result = session.demote_party_hero(normalized_hero)
		"swap":
			result = session.swap_reserve_and_party(normalized_hero, normalized_other)
		_:
			return
	if not bool(result.get("ok", false)):
		var reason := String(result.get("reason", ""))
		var failure := hero_collection_formatter.failure_label(reason)
		_hub_shell_message = "Отказ: %s" % failure
		_hub_shell_message_is_error = true
		_append_log("[color=#ff9d9d]Не удалось изменить состав отряда: %s[/color]" % failure)
		_refresh_ui()
		return
	var line := hero_collection_formatter.format_roster_change(result)
	_hub_shell_message = line if not line.is_empty() else "Состав отряда обновлён."
	_hub_shell_message_is_error = false
	if not line.is_empty():
		_append_log(line)
	else:
		_append_log("Состав отряда обновлён.")
	_log_mission_events(result.get("missions", null))
	_on_save()

func _on_hub_shell_adventure_launch(floor_id: String) -> void:
	_launch_adventure_floor(floor_id)

## Этап N3b: итог живого забега (завершение этажа печатью/floor_clear): сводка
## со звёздами/наградами/последствиями, сохранение последнего отчёта и панель
## «Итог забега» поверх мира (кнопка «В хаб» ведёт в лагерь и карту).
func _handle_live_floor_run_finalized(result: Dictionary) -> void:
	var floor_run: Dictionary = result.get("floor_run", {}) if typeof(result.get("floor_run", null)) == TYPE_DICTIONARY else {}
	if not bool(floor_run.get("ok", false)):
		return
	var report := _build_live_run_report(floor_run)
	_last_run_report = report
	if view != null and view.world_screen != null:
		view.world_screen.show_run_report(report)
	_append_log("[color=#ffe27a]%s[/color]" % String(report.get("summary_text", "")))

func _build_live_run_report(finalize_result: Dictionary) -> Dictionary:
	var floor_id := String(finalize_result.get("floor_id", ""))
	var model_result: Dictionary = session.load_world_model(floor_id)
	var model: Dictionary = model_result.get("model", {}) if bool(model_result.get("ok", false)) and typeof(model_result.get("model", null)) == TYPE_DICTIONARY else {}
	var breakdown: Dictionary = finalize_result.get("breakdown", {}) if typeof(finalize_result.get("breakdown", null)) == TYPE_DICTIONARY else {}
	var deltas: Dictionary = finalize_result.get("deltas", {}) if typeof(finalize_result.get("deltas", null)) == TYPE_DICTIONARY else {}
	var run_id := int(finalize_result.get("run_id", 0))
	var visited: Array = finalize_result.get("visited_rooms", []) if typeof(finalize_result.get("visited_rooms", null)) == TYPE_ARRAY else []
	var encounters_prefix := "floors/%s/encounters/" % floor_id
	var wins := 0
	for raw_ref in session.get_world_encounter_clears().keys():
		if String(raw_ref).begins_with(encounters_prefix):
			wins += 1
	var first_clear_run := bool(finalize_result.get("first_clear_run", false))
	var report := {
		"floor_id": floor_id,
		"floor_name": String(model.get("name", floor_id)).strip_edges(),
		"mode": "live",
		"run_id": run_id,
		"stars": int(finalize_result.get("stars", 0)),
		"best_stars": int(finalize_result.get("best_stars", 0)),
		"first_clear": first_clear_run,
		"cleared": true,
		"repeat": not first_clear_run,
		"run_seed": SeedPolicy.floor_run_seed_for(session.get_world_seed(), floor_id, maxi(1, run_id)),
		"rooms_visited": visited.size(),
		"chests_opened": int(breakdown.get("chests_opened", 0)),
		"chests_total": int(breakdown.get("chests_total", 0)),
		"encounters_won": wins,
		"encounters_lost": 0,
		"steps": 0,
		"gold_delta": maxi(0, int(deltas.get("gold", 0))),
		"seals_delta": maxi(0, int(deltas.get("seals", 0))),
		"xp_delta": maxi(0, int(deltas.get("xp", 0))),
		"sparks_delta": maxi(0, int(deltas.get("sparks", 0))),
		"result": "completed",
		"summary_text": ""
	}
	report["summary_text"] = FloorRunAutoReport.build_summary_text(report, "")
	session.set_last_floor_report(report)
	return report

## Этап N3b: кнопка «В хаб» в панели итогов живого забега — возврат в лагерь
## с открытием карты приключений (обновлённые звёзды/мета).
func _on_world_run_report_closed() -> void:
	if view == null or not view.is_world_visible():
		return
	_sync_world_state()
	if _world_floor_id == "camp_foothold":
		return
	_open_adventure_after_travel = true
	_on_world_travel_requested("floors/camp_foothold", "spawn_from_gate")

## Этап N1: панель исхода боя на карте мира закрыта (кнопка «Продолжить»).
## Возобновляет мир на том же месте (то же, что continue_world_after_battle).
func _on_world_battle_result_closed() -> void:
	var outcome: Dictionary = continue_world_after_battle()
	if not outcome.is_empty():
		var message := String(outcome.get("message", "Бой завершён."))
		if not message.is_empty():
			_append_log("[color=#ffe27a]%s[/color]" % message)

## Этап N3b: «Быстрый отчёт» для пройденного этажа (кнопка на карте Приключения).
## Полноценный headless-повторный забег (FloorRunAutoReport): сброс → симуляция →
## награды повтора/мета/звёзды → отчёт-сводка в оверлее каркаса. Активный забег
## не ломается (автоотчёт запрещён, пока есть незавершённый забег); локация игрока
## сохраняется (игрок остаётся в хабе).
func _on_hub_shell_adventure_auto_report(floor_id: String) -> void:
	if view == null or view.hub_shell == null or battle_running or _world_battle_engaged():
		return
	var normalized := floor_id.strip_edges()
	if normalized.is_empty():
		return
	if view.is_world_visible() and view.world_screen != null and view.world_screen.is_open():
		_sync_world_state()
	var location_backup := _capture_location_context()
	var result: Dictionary = _auto_report_simulator.run(session, normalized)
	_restore_location_context(location_backup)
	if not bool(result.get("ok", false)):
		_adventure_message = String(result.get("message", "Автоотчёт недоступен."))
		_refresh_hub_shell_data()
		_append_log("[color=#ffd37a]%s[/color]" % _adventure_message)
		return
	var report: Dictionary = result.get("report", {})
	_last_run_report = report
	_adventure_message = "Быстрый отчёт: %s" % ("этаж пройден" if bool(report.get("cleared", false)) else "забег не завершён")
	_save_after_hub_action()
	_refresh_hub_shell()
	_refresh_hub_shell_data()
	if view.hub_shell != null and view.hub_shell.is_shell_visible():
		if view.hub_shell.current_screen() != "adventure":
			view.hub_shell.open_screen("adventure")
		view.hub_shell.show_run_report(report)
	_append_log("[color=#ffe27a]%s[/color]" % String(report.get("summary_text", "")))

func _on_hub_shell_run_report_closed() -> void:
	if view != null and view.hub_shell != null:
		_refresh_hub_shell_data()

func _capture_location_context() -> Dictionary:
	var state: Dictionary = session.get_exploration_state()
	var pos := {"x": 0.0, "y": 0.0}
	if typeof(state.get("position", null)) == TYPE_DICTIONARY:
		pos = (state.get("position", {}) as Dictionary).duplicate(true)
	return {
		"location_ref": String(state.get("location_ref", "")),
		"room_ref": String(state.get("room_ref", "")),
		"position": pos,
		"facing": String(state.get("facing", "down"))
	}

func _restore_location_context(backup: Dictionary) -> void:
	if typeof(session.exploration_state) != TYPE_DICTIONARY:
		return
	for key in ["location_ref", "room_ref", "position", "facing"]:
		if not backup.has(key):
			continue
		var value: Variant = backup[key]
		session.exploration_state[key] = (value as Dictionary).duplicate(true) if typeof(value) == TYPE_DICTIONARY else value

## Запуск автономной экспедиции N1 на этаж из карты приключений («Приключение»).
func _launch_adventure_floor(floor_id: String) -> void:
	var normalized := floor_id.strip_edges()
	if view == null or normalized.is_empty() or battle_running or _world_battle_engaged():
		return
	# Этап N3a: гейт обучения — до завершения туториала доступен только он сам.
	var access: Dictionary = session.get_floor_access(normalized)
	if not bool(access.get("allowed", true)):
		_adventure_message = String(access.get("message", "Этаж пока недоступен."))
		_refresh_hub_shell_data()
		_append_log("[color=#ffd37a]%s[/color]" % _adventure_message)
		return
	_adventure_message = ""
	if view.hub_shell != null:
		view.hub_shell.close_screen()
	if normalized == "camp_foothold":
		if not view.is_world_visible():
			_open_spatial_hub()
		else:
			_on_world_travel_requested("floors/camp_foothold", "spawn_from_gate")
		return
	if not view.is_world_visible():
		_open_world(false)
		if not view.is_world_visible():
			return
	_on_world_travel_requested("floors/%s" % normalized, "")

func _on_hub_shell_guild_action(action: String) -> void:
	if view == null or view.hub_shell == null or battle_running or _world_battle_engaged():
		return
	var normalized_action := action.strip_edges()
	match normalized_action:
		"guild_day":
			var day_result: Dictionary = _on_guild_day()
			if bool(day_result.get("ok", false)):
				_guild_message = "День гильдии %d прожит." % session.guild_time
			else:
				_guild_message = "День гильдии не прожит: %s" % _guild_failure_label(String(day_result.get("reason", "")))
			_refresh_ui()
		"hub_panel":
			view.hub_shell.close_screen()
			_open_hub()
		"open_party":
			if _should_show_hub_shell():
				_hub_shell_message = ""
				_hub_shell_message_is_error = false
				_refresh_hub_shell_data()
				view.hub_shell.open_screen("party")
		_:
			# Этап N3a: обучение жителей (профессия/класс), назначение и мастер.
			if normalized_action.begins_with("guild_train_profession|"):
				var parts := normalized_action.split("|", true)
				if parts.size() >= 3:
					var trained: Dictionary = session.train_resident_profession(String(parts[1]), String(parts[2]))
					if bool(trained.get("ok", false)):
						_guild_message = "%s обучен(а) профессии «%s»." % [String(trained.get("citizen_name", "")), String(trained.get("profession_name", ""))]
						_log_mission_events(trained.get("missions", null))
						_save_after_hub_action()
					else:
						_guild_message = "Обучение профессии отклонено: %s" % _guild_failure_label(String(trained.get("reason", "")))
					_refresh_ui()
				return
			if normalized_action.begins_with("guild_train_class|"):
				var class_citizen := normalized_action.substr("guild_train_class|".length()).strip_edges()
				var class_trained: Dictionary = session.train_resident_class(class_citizen)
				if bool(class_trained.get("ok", false)):
					_guild_message = "%s обучен(а) классу «%s» и встал(а) в %s." % [
						String(class_trained.get("hero_name", "")), String(class_trained.get("class_name", "")),
						("отряд" if String(class_trained.get("storage", "")) == "party" else "резерв")
					]
					_log_mission_events(class_trained.get("missions", null))
					_save_after_hub_action()
				else:
					_guild_message = "Обучение классу отклонено: %s" % _guild_failure_label(String(class_trained.get("reason", "")))
				_refresh_ui()
				return
			if normalized_action.begins_with("guild_assign|"):
				var assign_citizen := normalized_action.substr("guild_assign|".length()).strip_edges()
				var assigned: Dictionary = session.assign_resident(assign_citizen)
				if bool(assigned.get("ok", false)):
					_guild_message = "%s назначен(а) на рабочую точку." % String(assigned.get("citizen_name", ""))
					_save_after_hub_action()
				else:
					_guild_message = "Назначение отклонено: %s" % _guild_failure_label(String(assigned.get("reason", "")))
				_refresh_ui()
				return
			if normalized_action.begins_with("guild_unassign|"):
				var unassign_citizen := normalized_action.substr("guild_unassign|".length()).strip_edges()
				var unassigned: Dictionary = session.unassign_resident(unassign_citizen)
				if bool(unassigned.get("ok", false)):
					_guild_message = "%s снят(а) с рабочей точки." % String(unassigned.get("citizen_name", ""))
					_save_after_hub_action()
				else:
					_guild_message = "Снятие отклонено: %s" % _guild_failure_label(String(unassigned.get("reason", "")))
				_refresh_ui()
				return
			if normalized_action.begins_with("guild_promote|"):
				var promote_citizen := normalized_action.substr("guild_promote|".length()).strip_edges()
				var promoted: Dictionary = session.promote_resident_master(promote_citizen)
				if bool(promoted.get("ok", false)):
					_guild_message = "%s повышен(а) до мастера профессии." % String(promoted.get("citizen_name", ""))
					_save_after_hub_action()
				else:
					_guild_message = "Повышение отклонено: %s" % _guild_failure_label(String(promoted.get("reason", "")))
				_refresh_ui()
				return
			if normalized_action.begins_with("open_location|"):
				var target_location := normalized_action.substr("open_location|".length()).strip_edges()
				if not target_location.is_empty():
					view.hub_shell.close_screen()
					_open_hub_panel(target_location)

func _on_hub_shell_summons_legacy() -> void:
	if view == null:
		return
	if view.hub_shell != null:
		view.hub_shell.close_screen()
	# Прежний призыв живёт на legacy-меню (панель управления); открываем его.
	_close_world()

## Этап N3a: единый общий призыв за Печати Зова и обмен золота на Печати.
func _on_hub_shell_summons_action(action: String) -> void:
	if view == null or view.hub_shell == null or battle_running or _world_battle_engaged():
		return
	var normalized_action := action.strip_edges()
	match normalized_action:
		"exchange_gold":
			var exchanged: Dictionary = session.exchange_gold_for_seals(1)
			if bool(exchanged.get("ok", false)):
				_summons_message = "Обмен: %d золота → +%d Печатей Зова (теперь %d)." % [
					int(exchanged.get("gold_cost", 0)), int(exchanged.get("seals_gain", 0)), int(exchanged.get("seals_after", 0))
				]
				_summons_message_is_error = false
				_append_log("[color=#ffe27a]%s[/color]" % _summons_message)
				_save_after_hub_action()
			else:
				_summons_message = "Обмен отклонён: %s" % _guild_failure_label(String(exchanged.get("reason", "")))
				_summons_message_is_error = true
				_append_log("[color=#ff9d9d]%s[/color]" % _summons_message)
			_refresh_ui()
		"pull_single", "pull_multi":
			var multi := normalized_action == "pull_multi"
			var pulled: Dictionary = session.summon_unified(multi, 0)
			if bool(pulled.get("ok", false)):
				_summons_message = _format_unified_summon_message(pulled)
				_summons_message_is_error = false
				_append_log("[color=#ffe27a]%s[/color]" % _summons_message)
				_log_mission_events(pulled.get("missions", null))
				_save_after_hub_action()
			else:
				_summons_message = "Призыв отклонён: %s" % _unified_summon_failure_label(String(pulled.get("reason", "")))
				_summons_message_is_error = true
				_append_log("[color=#ff9d9d]%s[/color]" % _summons_message)
			_refresh_ui()

## Этап N3a: вложение искр развития бойца (экран «Герой»).
func _on_hub_shell_hero_spark(hero_id: String) -> void:
	if view == null or view.hub_shell == null or battle_running or _world_battle_engaged():
		return
	var invested: Dictionary = session.invest_character_sparks(hero_id)
	if bool(invested.get("ok", false)):
		_hub_shell_message = "%s: вложено %d искр → +%d XP (уровень %d → %d, искр осталось %d)." % [
			String(invested.get("hero_name", hero_id)), int(invested.get("sparks_cost", 0)), int(invested.get("xp_gained", 0)),
			int(invested.get("level_before", 0)), int(invested.get("level_after", 0)), int(invested.get("sparks_after", 0))
		]
		_hub_shell_message_is_error = false
		_append_log("[color=#ffe27a]%s[/color]" % _hub_shell_message)
		_save_after_hub_action()
	else:
		_hub_shell_message = "Вложение искр отклонено: %s" % _unified_summon_failure_label(String(invested.get("reason", "")))
		_hub_shell_message_is_error = true
	_refresh_ui()

func _unified_summon_failure_label(reason: String) -> String:
	# Причины единого призыва/искр имеют человекочитаемые подписи в
	# event_log_formatter.GUILD_FAILURE_LABELS (как и отказы обучения жителей).
	return _guild_failure_label(reason)

func _format_unified_summon_message(pulled: Dictionary) -> String:
	var parts: Array[String] = []
	for raw_entry in (pulled.get("results", []) as Array):
		if typeof(raw_entry) != TYPE_DICTIONARY:
			continue
		var entry: Dictionary = raw_entry
		var name_text := "%s [%s]" % [String(entry.get("name", "")), String(entry.get("rarity", ""))]
		if bool(entry.get("duplicate", false)):
			parts.append("%s: дубликат → искры +%d" % [name_text, int(entry.get("sparks", 0))])
		else:
			parts.append("%s: новый" % name_text)
	var message := "Призыв: %s. Печати Зова: %d → %d." % [
		"; ".join(parts) if not parts.is_empty() else "—",
		int(pulled.get("seals_before", 0)), int(pulled.get("seals_after", 0))
	]
	if int(pulled.get("sparks_total", 0)) > 0:
		message += " Искр получено: %d." % int(pulled.get("sparks_total", 0))
	return message

func _save_after_hub_action() -> void:
	_sync_world_state()
	session.save_progress()

# --- Этап N3a: туториальный этаж и завершение обучения ---------------------------

func _tutorial_goal_reached() -> bool:
	if typeof(session.exploration_state) != TYPE_DICTIONARY:
		return false
	var flags: Variant = (session.exploration_state as Dictionary).get("flags", null)
	if typeof(flags) != TYPE_DICTIONARY:
		return false
	return bool((flags as Dictionary).get("tutorial_dummy_done", false))

func _apply_tutorial_completion() -> bool:
	var completed: Dictionary = session.complete_tutorial()
	if not bool(completed.get("ok", false)):
		return false
	_tutorial_completion_pending = false
	_tutorial_notice = "Обучение завершено! Награда: %d Печатей Зова. Открыты «Призыв» и этаж 1." % int(completed.get("reward_seals", 0))
	return true

func _on_expedition_status_changed(payload: Dictionary) -> void:
	if session == null or _world_floor_id != session.get_tutorial_floor_id():
		return
	if String(payload.get("status", "")) != "completed":
		return
	if not session.is_tutorial_pending() or _tutorial_completion_pending:
		return
	_tutorial_completion_pending = true
	# Отложенно: завершение приходит из тика экспедиции наблюдателя.
	call_deferred("_complete_tutorial_flow")

func _complete_tutorial_flow() -> void:
	if view == null or not _tutorial_completion_pending:
		return
	if _world_floor_id != session.get_tutorial_floor_id() or not view.is_world_visible():
		_tutorial_completion_pending = false
		return
	_sync_world_state()
	if session.is_tutorial_pending():
		if not _apply_tutorial_completion():
			_tutorial_completion_pending = false
			return
	# Возврат в хаб: лагерь открывается в observer-режиме с UX-каркасом.
	_on_world_travel_requested("floors/camp_foothold", "spawn_entry")

## Этап N1: отзыв отряда из экспедиции (кнопка/клавиша наблюдателя). Возврат в
## хаб через существующий переход с автосохранением; прогресс не теряется.
func _on_world_withdraw_requested() -> void:
	if view == null or not view.is_world_visible():
		return
	_sync_world_state()
	if _world_floor_id == "camp_foothold":
		_close_world()
		return
	# Этап N3b: отзыв отряда во время незавершённого забега прерывает забег
	# (без наград за прохождение; состояние забега сохраняется до следующего
	# входа, где сбрасывается новым забегом; новый старт не блокируется).
	if session.has_active_floor_run(_world_floor_id):
		var aborted: Dictionary = session.abort_floor_run(_world_floor_id, "withdraw")
		if bool(aborted.get("ok", false)):
			_append_log("[color=#ffd37a]Отряд отозван — забег прерван без наград за прохождение.[/color]")
	_on_world_travel_requested("floors/camp_foothold", "spawn_from_gate")

func _on_world_action() -> void:
	if view == null or not view.is_world_visible():
		return
	view.world_screen.request_action()
