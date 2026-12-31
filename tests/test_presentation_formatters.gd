extends SceneTree

const EventLogFormatter = preload("res://scripts/presentation/event_log_formatter.gd")
const HeroCollectionFormatter = preload("res://scripts/presentation/hero_collection_formatter.gd")
const HeroLifeFormatter = preload("res://scripts/presentation/hero_life_formatter.gd")
const HubFormatter = preload("res://scripts/presentation/hub_formatter.gd")
const MissionFormatter = preload("res://scripts/presentation/mission_formatter.gd")

var _passed := 0
var _failed := 0

func _init() -> void:
	_run_tests()
	print("\nPresentationFormatters tests: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)

func _run_tests() -> void:
	_test_hero_life_placeholder()
	_test_hero_life_core()
	_test_hero_life_initiative()
	_test_hero_life_relationships()
	_test_hero_life_memories()
	_test_event_log_battle()
	_test_event_log_conditions()
	_test_event_log_saving_throws()
	_test_event_log_guild()
	_test_event_log_commander()
	_test_event_log_purchase()
	_test_event_log_item_operations()
	_test_event_log_skill_check()
	_test_solo_start_labels()

func _check(condition: bool, message: String) -> void:
	if condition:
		_passed += 1
	else:
		_failed += 1
		printerr("FAIL: " + message)

func _test_hero_life_placeholder() -> void:
	var formatter = HeroLifeFormatter.new()
	var no_life: String = formatter.format({"id": "x", "name": "Странник", "class": "Путник"})
	_check(no_life.begins_with("Странник — Путник"), "placeholder: name and class")
	_check(no_life.contains("Личность ещё не раскрыта."), "placeholder: message")
	_check(not no_life.contains("Память") and not no_life.contains("Отношения"), "placeholder: no life sections")
	var null_life: String = formatter.format({"name": "Без", "class": "Класс", "life": null})
	_check(null_life.contains("Личность ещё не раскрыта."), "placeholder: null life")
	var bad_life: String = formatter.format({"name": "Строка", "life": "не объект"})
	_check(bad_life.contains("Личность ещё не раскрыта."), "placeholder: non-dictionary life")
	_check(formatter.format({}).begins_with("Герой —"), "placeholder: empty hero safe")

func _test_hero_life_core() -> void:
	var formatter = HeroLifeFormatter.new()
	var life := {
		"personality": {
			"bio": "Короткая история.",
			"strengths": ["Смелость", " "],
			"weaknesses": [],
			"preferences": ["Бой"],
			"traits": {"courage": 82, "unknown_trait": 10},
			"values": {"loyalty": 78}
		},
		"state": {"mood": 62, "custom_meter": 42},
		"goals": [
			{"id": "g1", "title": "Цель", "progress": 40, "status": "active"},
			{"id": "g2", "progress": 5, "status": "failed"},
			{"progress": 0}
		]
	}
	var text: String = formatter.format({"id": "h1", "name": "Рейн", "class": "Воин", "life": life})
	_check(text.contains("Короткая история."), "core: bio")
	_check(text.contains("Сильные стороны: Смелость"), "core: strengths trimmed")
	_check(not text.contains("Слабые стороны:"), "core: empty weaknesses omitted")
	_check(text.contains("Предпочтения: Бой"), "core: preferences")
	_check(text.contains("Смелость 82"), "core: known trait label")
	_check(text.contains("unknown_trait 10"), "core: unknown trait kept")
	_check(text.contains("Верность 78"), "core: value label")
	_check(text.contains("Состояние: Настроение 62 · custom_meter 42"), "core: state with unknown numeric field")
	_check(text.contains("• Цель — 40% (активна)"), "core: active goal")
	_check(text.contains("• g2 — 5% (провалена)"), "core: goal title falls back to id")
	_check(text.contains("• Без названия — 0% (активна)"), "core: goal without title/id")
	_check(text.contains("Отношения: пока ни с кем не сложились."), "core: empty relationships")
	_check(text.contains("Память: пока пуста."), "core: empty memories")
	_check(not text.contains("Склонность:"), "core: no initiative without context")
	var bad_state: Dictionary = {"id": "h1", "life": {"state": {"mood": "x", "stress": null, "fatigue": 10}}}
	var bad_state_text: String = formatter.format(bad_state)
	_check(not bad_state_text.contains("Настроение") and not bad_state_text.contains("Стресс"), "core: non-numeric known fields skipped")
	_check(bad_state_text.contains("Усталость 10"), "core: numeric known field kept beside malformed ones")
	var bad_personality: Dictionary = {"id": "h1", "life": {"personality": {"traits": {"courage": null, "caution": 20}}}}
	_check(formatter.format(bad_personality).contains("Осторожность 20") and not formatter.format(bad_personality).contains("Смелость"), "core: malformed trait skipped")

func _test_hero_life_initiative() -> void:
	var formatter = HeroLifeFormatter.new()
	var hero := {"id": "h1", "name": "Рейн", "class": "Воин", "life": {}}
	var with_explanation: String = formatter.format(hero, {"initiative": {"label": "Отдых", "explanation": "Нуждается в отдыхе."}})
	_check(with_explanation.contains("Склонность: Отдых — Нуждается в отдыхе."), "initiative: label and explanation")
	var label_only: String = formatter.format(hero, {"initiative": {"label": "Учёба", "explanation": "  "}})
	_check(label_only.contains("Склонность: Учёба\n") or label_only.ends_with("Склонность: Учёба"), "initiative: label without explanation")
	_check(not label_only.contains("Склонность: Учёба —"), "initiative: no dangling dash")
	var no_label: String = formatter.format(hero, {"initiative": {"label": "", "explanation": "Текст"}})
	_check(not no_label.contains("Склонность"), "initiative: empty label ignored")
	var bad_initiative: String = formatter.format(hero, {"initiative": "Отдых"})
	_check(not bad_initiative.contains("Склонность"), "initiative: non-dictionary ignored")
	var numeric_label: String = formatter.format(hero, {"initiative": {"label": 5, "explanation": "x"}})
	_check(not numeric_label.contains("Склонность"), "initiative: non-string label ignored")

func _test_hero_life_relationships() -> void:
	var formatter = HeroLifeFormatter.new()
	var heroes := [
		{"id": "h1", "name": "Рейн"},
		{"id": "h2", "name": "Лира"}
	]
	var hero := {
		"id": "h1",
		"name": "Рейн",
		"class": "Воин",
		"life": {
			"relationships": {
				"h2": {"trust": 12, "respect": 0, "affection": 3, "rivalry": 0, "tension": 0, "gratitude": 0},
				"h1": {"trust": 99},
				"h3": {"trust": 0},
				"h4": {"trust": 5, "unknown_score": 7, "bad": "x"},
				"h5": "не объект"
			}
		}
	}
	var text: String = formatter.format(hero, {"heroes": heroes})
	_check(text.contains("Отношения:"), "relationships: heading")
	_check(text.contains("• Лира: доверие 12 · привязанность 3"), "relationships: partner name and non-zero scores")
	_check(not text.contains("• Рейн: доверие 99"), "relationships: self link skipped")
	_check(text.contains("• h3: без оценок"), "relationships: zero scores placeholder and unknown id fallback")
	_check(text.contains("• h4: доверие 5 · unknown_score 7"), "relationships: unknown numeric score kept, non-numeric skipped")
	_check(not text.contains("h5"), "relationships: non-dictionary scores skipped")
	var bad_context: String = formatter.format(hero, {"heroes": "нет"})
	_check(bad_context.contains("• h2: доверие 12 · привязанность 3"), "relationships: non-array heroes context safe")
	var empty_only: Dictionary = {"id": "h1", "life": {"relationships": {"h2": {"trust": 0}}}}
	_check(formatter.format(empty_only).contains("• h2: без оценок"), "relationships: zero-only scores formatted as placeholder")
	var bad_type: Dictionary = {"id": "h1", "life": {"relationships": []}}
	_check(formatter.format(bad_type).contains("Отношения: пока ни с кем не сложились."), "relationships: non-dictionary treated as empty")

func _test_hero_life_memories() -> void:
	var formatter = HeroLifeFormatter.new()
	var heroes := [
		{"id": "h1", "name": "Рейн"},
		{"id": "h2", "name": "Лира"}
	]
	var hero := {
		"id": "h1",
		"name": "Рейн",
		"class": "Воин",
		"life": {
			"memories": [
				{"type": "recognition", "participants": ["h1", "h2"], "game_time": 3, "valence": 30, "importance": 25, "context": "commander_praise"},
				{"type": "defeat", "participants": [], "game_time": 2, "valence": -30, "importance": 35, "context": "battle_defeat"},
				{"type": "achievement", "participants": ["h2", "h9", 7], "game_time": 4, "valence": 30, "importance": 35, "context": "goal_completed:goal_x"},
				{"type": "injustice", "game_time": 5, "valence": -35, "importance": 35, "context": "goal_failed:goal_y"}
			]
		}
	}
	var text: String = formatter.format(hero, {"heroes": heroes})
	_check(text.contains("Память:"), "memories: heading")
	_check(text.contains("• [день 3] признание (тон +30 · важность 25) — похвала командира; с: Лира"), "memories: praise entry with context and partner")
	_check(not text.contains("с: Рейн"), "memories: self participant excluded")
	_check(text.contains("• [день 2] поражение (тон -30 · важность 35) — поражение в бою"), "memories: negative valence")
	_check(text.contains("цель выполнена; с: Лира, h9"), "memories: goal completion context and unknown participant fallback")
	_check(text.contains("• [день 5] несправедливость (тон -35 · важность 35) — цель провалена"), "memories: failed goal context")
	var malformed_hero: Dictionary = {
		"id": "h1",
		"life": {
			"memories": [
				{"type": "mystery", "game_time": -2, "context": "custom_context"},
				{"type": 5, "game_time": "вчера", "valence": "злой", "importance": null},
				"не объект"
			]
		}
	}
	var malformed_text: String = formatter.format(malformed_hero, {"heroes": heroes})
	_check(malformed_text.contains("• [день 0] mystery — custom_context"), "memories: unknown type/context and negative day clamped")
	_check(malformed_text.contains("• [день 0] событие"), "memories: non-string type falls back")
	_check(formatter.format({"id": "h1", "life": {"memories": "нет"}}).contains("Память: пока пуста."), "memories: non-array treated as empty")
	_check(formatter.format({"id": "h1", "life": {"memories": [1, 2]}}).contains("Память: пока пуста."), "memories: invalid entries ignored")
	var many: Dictionary = {"id": "h1", "name": "Рейн", "class": "Воин", "life": {"memories": []}}
	for index in range(7):
		many["life"]["memories"].append({"type": "victory", "game_time": index, "valence": 10, "importance": 10, "context": "battle_victory"})
	var many_text: String = formatter.format(many)
	_check(many_text.contains("Память: последние 5 из 7"), "memories: limited to last five")
	_check(not many_text.contains("[день 1]") and not many_text.contains("[день 0]"), "memories: oldest entries hidden")
	_check(many_text.contains("[день 2]") and many_text.contains("[день 6]"), "memories: latest entries shown")
	var exactly_five: Dictionary = {"id": "h1", "name": "Рейн", "class": "Воин", "life": {"memories": []}}
	for index in range(5):
		exactly_five["life"]["memories"].append({"type": "victory", "game_time": index, "valence": 10, "importance": 10, "context": "battle_victory"})
	_check(not formatter.format(exactly_five).contains("последние"), "memories: no truncation notice at five")

func _test_event_log_battle() -> void:
	var formatter = EventLogFormatter.new()
	_check(formatter.format_battle_event({"type": "battle_started", "floor": 2}) == "Испытание этажа 2 началось.", "battle: started")
	_check(formatter.format_battle_event({"type": "hero_attack", "actor": "Рейн", "target": "Гоблин", "damage": 5}).contains("Рейн[/color] наносит 5 урона: Гоблин."), "battle: hero attack")
	var reasoned: String = formatter.format_battle_event({"type": "hero_attack", "actor": "Рейн", "target": "Гоблин", "damage": 5, "decision_reason": "finish_target"})
	_check(reasoned.contains("(добивает цель)"), "battle: decision reason appended")
	_check(not formatter.format_battle_event({"type": "hero_attack", "actor": "Рейн", "target": "Гоблин", "damage": 5, "decision_reason": "unknown"}).contains("("), "battle: unknown reason omitted")
	_check(formatter.format_battle_event({"type": "enemy_defeated", "target": "Гоблин"}).contains("Гоблин повержен."), "battle: enemy defeated")
	_check(formatter.format_battle_event({"type": "enemy_attack", "actor": "Гоблин", "target": "Рейн", "damage": 3}) == "Гоблин атакует Рейн: 3 урона.", "battle: enemy attack")
	_check(formatter.format_battle_event({"type": "hero_attack", "actor": "Рейн", "target": "Гоблин", "damage": 0, "miss": true, "attack_roll": 1}) == "[color=#9ed8ff]Рейн[/color] промахивается: Гоблин.", "battle: hero miss formatted")
	var miss_reasoned: String = formatter.format_battle_event({"type": "hero_attack", "actor": "Рейн", "target": "Гоблин", "damage": 0, "miss": true, "attack_roll": 1, "decision_reason": "finish_target"})
	_check(miss_reasoned == "[color=#9ed8ff]Рейн[/color] промахивается: Гоблин. (добивает цель)", "battle: hero miss with reason")
	_check(formatter.format_battle_event({"type": "enemy_attack", "actor": "Гоблин", "target": "Рейн", "damage": 0, "miss": true, "attack_roll": 1}) == "Гоблин промахивается: Рейн.", "battle: enemy miss formatted")
	_check(formatter.format_battle_event({"type": "hero_attack", "actor": "Рейн", "target": "Гоблин", "damage": 5, "miss": false, "attack_roll": 12}).contains("наносит 5 урона"), "battle: hit event ignores miss flag false")
	_check(formatter.format_battle_event({"type": "hero_defeated", "target": "Рейн"}).contains("Рейн выведен из строя!"), "battle: hero defeated")
	_check(formatter.format_battle_event({"type": "focus_order"}).contains("Приказ:"), "battle: focus order")
	_check(formatter.format_battle_event({"type": "unknown"}) == "", "battle: unknown event empty")
	for reason in ["finish_target", "protect_allies", "counter_threat", "exploit_weakness", "commander_focus_order"]:
		_check(not formatter.decision_reason_label(reason).is_empty(), "battle: reason label %s" % reason)
	_check(formatter.decision_reason_label("nope") == "", "battle: unknown reason label empty")

func _test_event_log_guild() -> void:
	var formatter = EventLogFormatter.new()
	var heroes := [
		{"id": "h1", "name": "Рейн", "life": {"goals": [{"id": "goal_rein", "title": "Не отступить"}]}},
		{"id": "h2", "name": "Лира", "life": {"goals": [{"id": "goal_lira", "title": "Карта троп"}]}}
	]
	var full: String = formatter.format_guild_event({
		"hero_id": "h1",
		"hero_name": "Рейн",
		"type": "rest",
		"label": "Отдых",
		"partner_id": "h2",
		"explanation": "Нужен отдых.",
		"goals_progressed": [{"id": "goal_rein", "progress": 100, "completed": true}],
		"goals_completed": ["goal_rein", "goal_lira"]
	}, heroes)
	_check(full == "Рейн: Отдых (в паре: Лира) — Нужен отдых. (цель «Не отступить» выполнена; цель «goal_lira» выполнена)", "guild: full event with dedup and titles")
	var progress: String = formatter.format_guild_event({"hero_id": "h2", "hero_name": "Лира", "type": "explore", "goals_progressed": [{"id": "goal_lira", "progress": 20, "completed": false}]}, heroes)
	_check(progress == "Лира: explore (цель «Карта троп»: 20%)", "guild: activity type fallback and progress")
	var no_hero_list: String = formatter.format_guild_event({"hero_id": "h2", "type": "study", "goals_progressed": [{"id": "goal_lira", "progress": 40}]})
	_check(no_hero_list == "Герой: study (цель «goal_lira»: 40%)", "guild: missing hero list falls back to id")
	var untitled: String = formatter.format_guild_event({"hero_name": "", "label": "", "goals_completed": [""]})
	_check(untitled.begins_with("Герой: занятие (цель «Без названия» выполнена)"), "guild: minimal event safe")
	var minimal: String = formatter.format_guild_event({"hero_name": "", "label": "", "goals_progressed": null, "goals_completed": null, "partner_id": null})
	_check(minimal == "Герой: занятие", "guild: null fields safe")
	var unknown_partner: String = formatter.format_guild_event({"hero_name": "Рейн", "label": "Общение", "partner_id": " h999 "}, heroes)
	_check(unknown_partner == "Рейн: Общение (в паре: h999)", "guild: unknown partner id falls back to raw id")
	_check(formatter.guild_failure_label("invalid_cycles") == "недопустимое число дней", "guild: failure label")
	_check(formatter.guild_failure_label("other") == "other", "guild: unknown failure label passthrough")

func _test_event_log_commander() -> void:
	var formatter = EventLogFormatter.new()
	var heroes := [{"id": "h1", "name": "Рейн", "life": {"goals": [{"id": "goal_rein", "title": "Не отступить"}]}}]
	var praise: String = formatter.format_commander_action({
		"action": "praise",
		"event_type": "commander_praise",
		"hero_id": "h1",
		"hero_name": "Рейн",
		"state_changes": {"mood": 5, "trust_in_commander": 4},
		"memory_added": true,
		"goals_progressed": [],
		"goals_completed": []
	}, heroes)
	_check(praise == "Командир: похвала — Рейн. Состояние: Настроение +5, Доверие командиру +4. Запись добавлена в память.", "commander: praise formatted")
	var reprimand: String = formatter.format_commander_action({
		"action": "reprimand",
		"hero_id": "h1",
		"hero_name": "Рейн",
		"state_changes": {"mood": -5, "stress": 4},
		"memory_added": true
	}, heroes)
	_check(reprimand.contains("Командир: порицание — Рейн."), "commander: reprimand label")
	_check(reprimand.contains("Настроение -5, Стресс +4"), "commander: signed deltas ordered")
	var rest_goal: String = formatter.format_commander_action({
		"action": "rest",
		"hero_id": "h1",
		"hero_name": "Рейн",
		"state_changes": {"stress": -8, "fatigue": -15, "custom_gauge": -2},
		"memory_added": false,
		"goals_progressed": [{"id": "goal_rein", "progress": 25, "completed": false}],
		"goals_completed": []
	}, heroes)
	_check(rest_goal == "Командир: отдых — Рейн. Состояние: Стресс -8, Усталость -15, custom_gauge -2. Цели: цель «Не отступить»: 25%.", "commander: rest with goal progress")
	var completed: String = formatter.format_commander_action({
		"action": "rest",
		"hero_id": "h1",
		"state_changes": {},
		"goals_progressed": [{"id": "goal_rein", "progress": 100, "completed": true}]
	}, heroes)
	_check(completed == "Командир: отдых — Герой. Цели: цель «Не отступить» выполнена.", "commander: minimal hero name and completed goal")
	var plain: String = formatter.format_commander_action({}, heroes)
	_check(plain == "Командир: действие — Герой.", "commander: empty result safe")
	_check(formatter.format_commander_action({"action": "dance", "hero_name": "Лира"}).begins_with("Командир: dance — Лира."), "commander: unknown action passthrough")
	_check(formatter.commander_failure_label("hero_not_found") == "герой не найден", "commander: failure label")
	_check(formatter.commander_failure_label("no_effect") == "состояние героя не изменилось", "commander: no-effect failure label")
	_check(formatter.commander_failure_label("custom") == "custom", "commander: unknown failure passthrough")

func _test_event_log_purchase() -> void:
	var formatter = EventLogFormatter.new()
	var line: String = formatter.format_item_purchased({
		"hero_name": "Рейн",
		"item_name": "Настой восстановления",
		"quantity": 2,
		"total_cost": 100,
		"gold": 50
	})
	_check(line == "Рейн: куплено «Настой восстановления» ×2 за 100 золота (осталось 50).", "purchase: formatted line")
	var fallback: String = formatter.format_item_purchased({"quantity": 1})
	_check(fallback == "Герой: куплено «Предмет» ×1 за 0 золота (осталось 0).", "purchase: empty names and numbers fallback")
	_check(formatter.format_item_purchased({"quantity": 0, "total_cost": 50}) == "", "purchase: zero quantity returns empty")
	_check(formatter.format_item_purchased({}) == "", "purchase: empty entry returns empty")
	_check(formatter.purchase_failure_label("not_enough_gold") == "недостаточно золота", "purchase: not enough gold label")
	_check(formatter.purchase_failure_label("inventory_full") == "инвентарь заполнен", "purchase: inventory full label")
	_check(formatter.purchase_failure_label("invalid_quantity") == "некорректное количество", "purchase: invalid quantity label")
	_check(formatter.purchase_failure_label("total_cost_limit") == "сумма покупки слишком велика", "purchase: total cost limit label")
	_check(formatter.purchase_failure_label("custom") == "custom", "purchase: unknown failure passthrough")

func _test_event_log_item_operations() -> void:
	var formatter = EventLogFormatter.new()
	var sold: String = formatter.format_item_sold({
		"hero_name": "Мира",
		"item_name": "Настой восстановления",
		"quantity": 2,
		"total_gold": 50,
		"gold": 150
	})
	_check(sold == "Мира: продано «Настой восстановления» ×2 за 50 золота (осталось 150).", "sell: formatted line")
	var sold_fallback: String = formatter.format_item_sold({"quantity": 1})
	_check(sold_fallback == "Герой: продано «Предмет» ×1 за 0 золота (осталось 0).", "sell: fallback names and numbers")
	_check(formatter.format_item_sold({"quantity": 0, "total_gold": 25}) == "", "sell: zero quantity returns empty")
	_check(formatter.format_item_sold({}) == "", "sell: empty entry returns empty")
	var transferred: String = formatter.format_item_transferred({
		"from_hero_name": "Рейн",
		"to_hero_name": "Лира",
		"item_name": "Настой восстановления",
		"quantity": 1
	})
	_check(transferred == "Рейн → Лира: передано «Настой восстановления» ×1.", "transfer: formatted line")
	var transferred_fallback: String = formatter.format_item_transferred({"quantity": 2})
	_check(transferred_fallback == "Герой → Герой: передано «Предмет» ×2.", "transfer: fallback names")
	_check(formatter.format_item_transferred({"quantity": 0}) == "", "transfer: zero quantity returns empty")
	_check(formatter.format_item_transferred({}) == "", "transfer: empty entry returns empty")
	_check(formatter.item_failure_label("not_enough_item") == "недостаточно предметов", "item failure: not enough item label")
	_check(formatter.item_failure_label("same_hero") == "нельзя передать предмет самому себе", "item failure: same hero label")
	_check(formatter.item_failure_label("gold_limit") == "запас золота достиг предела", "item failure: gold limit label")
	_check(formatter.item_failure_label("item_not_allowed") == "предмет недоступен для этой операции", "item failure: item not allowed label")
	_check(formatter.item_failure_label("target_hero_not_found") == "герой-получатель не найден", "item failure: target not found label")
	_check(formatter.item_failure_label("target_hero_without_rpg") == "у получателя нет RPG-профиля", "item failure: target without rpg label")
	_check(formatter.item_failure_label("target_invalid_inventory") == "инвентарь получателя повреждён", "item failure: target invalid inventory label")
	_check(formatter.item_failure_label("target_quantity_limit") == "у получателя превышен предел количества", "item failure: target quantity limit label")
	_check(formatter.item_failure_label("target_inventory_full") == "инвентарь получателя заполнен", "item failure: target inventory full label")
	_check(formatter.item_failure_label("unknown_reason") == "unknown_reason", "item failure: unknown passthrough")

func _test_event_log_skill_check() -> void:
	var formatter = EventLogFormatter.new()
	var success_line: String = formatter.format_skill_check({
		"hero_name": "Лира", "skill_name": "Выживание",
		"roll": 13, "total_modifier": 6, "total": 19, "dc": 12,
		"ability_modifier": 2, "proficient": true, "proficiency_bonus": 2,
		"ability_bonus": 2, "ability_bonus_names": ["Заклятый враг"],
		"success": true, "reward_gold": 10
	})
	_check(success_line == "Лира: проверка «Выживание»: d20 13 + 6 (характеристика +2, мастерство +2, способности +2 («Заклятый враг»)) = 19 против 12 — успех; найдено золота: +10.", "skill check: success formatted")
	var failure_line: String = formatter.format_skill_check({
		"hero_name": "Лира", "skill_name": "Выживание",
		"roll": 3, "total_modifier": 6, "total": 9, "dc": 12,
		"ability_modifier": 2, "proficient": true, "proficiency_bonus": 2,
		"ability_bonus": 2, "ability_bonus_names": ["Заклятый враг"],
		"success": false, "reward_gold": 10
	})
	_check(failure_line == "Лира: проверка «Выживание»: d20 3 + 6 (характеристика +2, мастерство +2, способности +2 («Заклятый враг»)) = 9 против 12 — провал.", "skill check: failure formatted without reward")
	_check(formatter.format_skill_check({}) == "", "skill check: empty entry returns empty")
	var fallback: String = formatter.format_skill_check({
		"roll": 5, "total_modifier": -1, "total": 4, "dc": 10,
		"ability_modifier": -1, "success": false, "reward_gold": 10
	})
	_check(fallback == "Герой: проверка «Навык»: d20 5 - 1 (характеристика -1) = 4 против 10 — провал.", "skill check: fallback names and negative modifier")
	var no_bonus: String = formatter.format_skill_check({
		"hero_name": "Рейн", "skill_name": "Выживание",
		"roll": 10, "total_modifier": 4, "total": 14, "dc": 12,
		"ability_modifier": 2, "proficient": true, "proficiency_bonus": 2,
		"success": true, "reward_gold": 0
	})
	_check(no_bonus == "Рейн: проверка «Выживание»: d20 10 + 4 (характеристика +2, мастерство +2) = 14 против 12 — успех.", "skill check: no ability bonus or reward suffix")
	var custom: String = formatter.format_skill_check({
		"hero_name": "Лира", "skill_name": "Выживание",
		"roll": 10, "total_modifier": 6, "total": 16, "dc": 12,
		"ability_modifier": 2, "proficient": false, "proficiency_bonus": 0,
		"ability_bonus": 2, "ability_bonus_names": [" ", "X"],
		"success": true, "reward_gold": 5
	})
	_check(custom == "Лира: проверка «Выживание»: d20 10 + 6 (характеристика +2, способности +2 («X»)) = 16 против 12 — успех; найдено золота: +5.", "skill check: bonus names filtered and custom reward")
	_check(formatter.format_skill_check({"hero_name": "Лира", "skill_name": "Выживание", "roll": 1, "total_modifier": 0, "total": 1, "dc": 12}).ends_with("против 12 — провал."), "skill check: zero modifier and missing fields safe")

func _test_event_log_conditions() -> void:
	var formatter = EventLogFormatter.new()
	# Заклинание-состояние на себя (Щит веры).
	_check(formatter.format_battle_event({
		"type": "spell_cast", "actor": "Мира", "spell_name": "Щит веры",
		"category": "buff", "spell_level": 1,
		"explanation": "Защитное состояние не активно — заклинание «Щит веры»."
	}) == "[color=#9ed8ff]Мира[/color] применяет «Щит веры». Защитное состояние не активно — заклинание «Щит веры».", "conditions: buff spell cast line")
	_check(formatter.format_battle_event({
		"type": "spell_cast", "actor": "Мира", "spell_name": "Щит веры", "category": "buff"
	}) == "[color=#9ed8ff]Мира[/color] применяет «Щит веры».", "conditions: buff spell cast line without explanation")
	# Наложение состояния.
	_check(formatter.format_battle_event({
		"type": "condition_applied", "target": "Мира", "condition_name": "Под защитой",
		"condition_id": "condition_shielded", "duration_rounds": 10
	}) == "Мира: состояние «Под защитой» (раундов: 10).", "conditions: applied line with duration")
	_check(formatter.format_battle_event({
		"type": "condition_applied", "target": "Манекен", "condition_name": "Наведённая цель",
		"condition_id": "condition_helped", "duration_rounds": 1
	}) == "Манекен: состояние «Наведённая цель» (раундов: 1).", "conditions: applied line one round")
	_check(formatter.format_battle_event({
		"type": "condition_applied", "target": "Мираж", "condition_name": "Вечное", "duration_rounds": 0
	}) == "Мираж: состояние «Вечное» до конца боя.", "conditions: applied line until end of battle")
	_check(formatter.format_battle_event({
		"type": "condition_applied", "condition_id": "condition_x", "duration_rounds": 2
	}) == "Цель: состояние «condition_x» (раундов: 2).", "conditions: applied line fallbacks")
	# Снятие состояния: истечение и расходование.
	_check(formatter.format_battle_event({
		"type": "condition_expired", "target": "Мира", "condition_name": "Под защитой",
		"condition_id": "condition_shielded", "reason": "expired"
	}) == "Мира: состояние «Под защитой» завершилось.", "conditions: expired line")
	_check(formatter.format_battle_event({
		"type": "condition_expired", "target": "Манекен", "condition_name": "Наведённая цель",
		"condition_id": "condition_helped", "reason": "consumed"
	}) == "Манекен: состояние «Наведённая цель» использовано.", "conditions: consumed line")
	_check(formatter.format_battle_event({
		"type": "condition_expired", "condition_id": "condition_y", "reason": "other"
	}) == "Цель: состояние «condition_y» завершилось.", "conditions: expired line fallbacks")
	# Бросок атаки с преимуществом/помехой.
	_check(formatter.format_battle_event({
		"type": "hero_attack", "actor": "Рейн", "target": "Гоблин", "damage": 5, "attack_mode": "advantage"
	}) == "[color=#9ed8ff]Рейн[/color] наносит 5 урона: Гоблин (преимущество).", "conditions: hero attack advantage suffix")
	_check(formatter.format_battle_event({
		"type": "hero_attack", "actor": "Рейн", "target": "Гоблин", "damage": 5, "attack_mode": "advantage", "critical": true, "decision_reason": "finish_target"
	}) == "[color=#9ed8ff]Рейн[/color] наносит 5 урона: Гоблин (преимущество). Крит! (добивает цель)", "conditions: hero crit advantage suffix with reason")
	_check(formatter.format_battle_event({
		"type": "hero_attack", "actor": "Рейн", "target": "Гоблин", "damage": 0, "miss": true, "attack_roll": 3, "attack_mode": "disadvantage", "decision_reason": "finish_target"
	}) == "[color=#9ed8ff]Рейн[/color] промахивается: Гоблин (помеха). (добивает цель)", "conditions: hero miss disadvantage suffix with reason")
	_check(formatter.format_battle_event({
		"type": "enemy_attack", "actor": "Гоблин", "target": "Рейн", "damage": 3, "attack_mode": "advantage"
	}) == "Гоблин атакует Рейн (преимущество): 3 урона.", "conditions: enemy attack advantage suffix")
	_check(formatter.format_battle_event({
		"type": "enemy_attack", "actor": "Гоблин", "target": "Рейн", "damage": 0, "miss": true, "attack_roll": 12, "attack_mode": "disadvantage"
	}) == "Гоблин промахивается: Рейн (помеха).", "conditions: enemy miss disadvantage suffix")
	_check(formatter.format_battle_event({
		"type": "hero_attack", "actor": "Рейн", "target": "Гоблин", "damage": 5, "attack_mode": "unknown"
	}) == "[color=#9ed8ff]Рейн[/color] наносит 5 урона: Гоблин.", "conditions: unknown attack mode ignored")

# Одиночный старт: подписи отказа `guild_locked` и подсказки закрытых точек хаба.
func _test_solo_start_labels() -> void:
	var event_formatter = EventLogFormatter.new()
	_check(event_formatter.gacha_failure_label("guild_locked") == "сначала пройдите сольные этажи", "solo labels: gacha guild_locked")
	var collection_formatter = HeroCollectionFormatter.new()
	_check(collection_formatter.failure_label("guild_locked") == "сначала пройдите сольные этажи", "solo labels: collection guild_locked")
	var mission_formatter = MissionFormatter.new()
	_check(mission_formatter.failure_label("guild_locked") == "сначала пройдите сольные этажи", "solo labels: mission guild_locked")
	var hub_formatter = HubFormatter.new()
	_check(hub_formatter.locked_hint(5) == "Откроется после этажа 5", "solo labels: hub lock hint")
	_check(hub_formatter.locked_hint(0) == "Откроется после этажа 1", "solo labels: hub lock hint clamps to 1")
	var actions: Array[Dictionary] = hub_formatter.locked_actions(5)
	_check(actions.size() == 1, "solo labels: one locked action")
	if actions.size() == 1:
		_check(String(actions[0].get("command", "x")).is_empty() and bool(actions[0].get("disabled", false)), "solo labels: locked action disabled and without command")
		_check(String(actions[0].get("label", "")) == "Откроется после этажа 5", "solo labels: locked action label")
	var location := {"description": "Мерцающий круг на площади."}
	var locked_description: String = hub_formatter.format_locked_description(location, 5)
	_check(locked_description.begins_with("Мерцающий круг на площади."), "solo labels: locked description keeps base text")
	_check(locked_description.contains("Откроется после этажа 5."), "solo labels: locked description appends hint")
	_check(hub_formatter.format_locked_description({}, 5).contains("Описание точки пока недоступно."), "solo labels: locked description fallback base text")
	_check(hub_formatter.action_buttons("summon").size() == 2, "solo labels: normal summon actions unchanged")

func _test_event_log_saving_throws() -> void:
	var formatter = EventLogFormatter.new()
	# Успешный спасбросок: урон вдвое меньше.
	_check(formatter.format_battle_event({
		"type": "spell_cast", "actor": "Элвин", "spell_name": "Веер искр", "category": "damage",
		"target": "Теневой охотник", "damage": 17,
		"saved": true, "save_ability": "DEX", "save_roll": 12, "save_modifier": 2, "save_total": 14, "save_dc": 13,
		"explanation": "Живых противников: 2 — заклинание по площади."
	}) == "[color=#9ed8ff]Элвин[/color] применяет «Веер искр»: Теневой охотник получает 17 урона (спасбросок ЛОВ: 12 + 2 = 14 против 13 — успех, урон вдвое меньше). Живых противников: 2 — заклинание по площади.", "saving throws: success suffix with explanation")
	# Провал спасброска с отрицательным модификатором.
	_check(formatter.format_battle_event({
		"type": "spell_cast", "actor": "Элвин", "spell_name": "Веер искр", "category": "damage",
		"target": "Страж руин", "damage": 25,
		"saved": false, "save_ability": "DEX", "save_roll": 5, "save_modifier": -1, "save_total": 4, "save_dc": 13
	}) == "[color=#9ed8ff]Элвин[/color] применяет «Веер искр»: Страж руин получает 25 урона (спасбросок ЛОВ: 5 - 1 = 4 против 13 — провал).", "saving throws: failure suffix with negative modifier")
	# Без поля saved (правило выключено) — прежний формат.
	_check(formatter.format_battle_event({
		"type": "spell_cast", "actor": "Элвин", "spell_name": "Веер искр", "category": "damage",
		"target": "Манекен", "damage": 25
	}) == "[color=#9ed8ff]Элвин[/color] применяет «Веер искр»: Манекен получает 25 урона.", "saving throws: no saved field keeps legacy format")
	# Пустой код характеристики — fallback без названия характеристики.
	_check(formatter.format_battle_event({
		"type": "spell_cast", "actor": "Элвин", "spell_name": "Веер искр", "category": "damage",
		"target": "Манекен", "damage": 10,
		"saved": false, "save_ability": "", "save_roll": 12, "save_modifier": 0, "save_total": 12, "save_dc": 10
	}) == "[color=#9ed8ff]Элвин[/color] применяет «Веер искр»: Манекен получает 10 урона (спасбросок: 12 + 0 = 12 против 10 — провал).", "saving throws: empty ability fallback")
