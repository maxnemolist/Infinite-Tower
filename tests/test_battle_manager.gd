extends SceneTree

const BattleScript = preload("res://scripts/combat/battle_manager.gd")

var _passed := 0
var _failed := 0
var _events: Array[Dictionary] = []
var _finished_results: Array[bool] = []

func _init() -> void:
	_run_tests()
	print("\nBattleManager tests: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)

func _run_tests() -> void:
	_test_setup_isolates_party_profile()
	_test_battle_does_not_mutate_profile()
	_test_start_and_setup_reset_state()
	_test_focus_order_persists_after_defeat()
	_test_structured_events_have_no_bbcode()
	_test_deterministic_with_seed()
	_test_large_delta_is_limited()
	_test_pause_stops_simulation()
	_test_defeat_result()
	_test_custom_rules_applied()
	_test_hero_events_include_decision()
	_test_solo_and_group_scaling()
	_test_battle_orders_events_and_reset()

func _check(condition: bool, message: String) -> void:
	if condition:
		_passed += 1
	else:
		_failed += 1
		printerr("FAIL: " + message)

func _reset_capture() -> void:
	_events.clear()
	_finished_results.clear()

func _record_event(event: Dictionary) -> void:
	_events.append(event)

func _record_finished(victory: bool) -> void:
	_finished_results.append(victory)

# Одиночный старт: сольные этажи 1..solo_floor_limit масштабируют врагов
# только для отряда из одного героя; старые правила без solo-полей и отряды
# больше одного героя используют групповые формулы; после рубежа неполный
# отряд (меньше 5) получает меньше врагов.
func _test_solo_and_group_scaling() -> void:
	var solo_rules := {
		"solo_floor_limit": 2,
		"solo_enemy_count": 1,
		"solo_enemy_hp_base": 40,
		"solo_enemy_hp_per_floor": 10,
		"solo_enemy_attack_base": 5,
		"solo_enemy_attack_per_floor": 1,
		"solo_enemy_defense_base": 1,
		"solo_enemy_defense_per_floor": 1
	}
	var one: Array[Dictionary] = [_make_hero("hero_a", "Одиночка", 100, 20, 5)]
	var battle_floor_1 = BattleScript.new(1)
	battle_floor_1.setup(one, 1, solo_rules)
	_check(battle_floor_1.enemies.size() == 1, "solo scaling: one enemy on solo floor 1 (got %d)" % battle_floor_1.enemies.size())
	if battle_floor_1.enemies.size() == 1:
		_check(int(battle_floor_1.enemies[0]["hp"]) == 50 and int(battle_floor_1.enemies[0]["attack"]) == 6 and int(battle_floor_1.enemies[0]["defense"]) == 2, "solo scaling: floor 1 solo enemy stats")
	var battle_floor_2 = BattleScript.new(2)
	battle_floor_2.setup(one, 2, solo_rules)
	_check(battle_floor_2.enemies.size() == 1, "solo scaling: one enemy on solo floor 2")
	if battle_floor_2.enemies.size() == 1:
		_check(int(battle_floor_2.enemies[0]["hp"]) == 60 and int(battle_floor_2.enemies[0]["attack"]) == 7 and int(battle_floor_2.enemies[0]["defense"]) == 3, "solo scaling: floor 2 solo enemy stats")
	# Этаж после рубежа: групповые характеристики, число врагов уменьшено по размеру отряда.
	var battle_floor_3_solo_party = BattleScript.new(3)
	battle_floor_3_solo_party.setup(one, 3, solo_rules)
	_check(battle_floor_3_solo_party.enemies.size() == 1, "group scaling: one-hero party on floor 3 gets a single enemy (got %d)" % battle_floor_3_solo_party.enemies.size())
	if battle_floor_3_solo_party.enemies.size() == 1:
		_check(int(battle_floor_3_solo_party.enemies[0]["hp"]) == 55 + 11 * 3, "group scaling: floor 3 uses group hp formula (%d)" % int(battle_floor_3_solo_party.enemies[0]["hp"]))
		_check(int(battle_floor_3_solo_party.enemies[0]["attack"]) == 8 + 3, "group scaling: floor 3 uses group attack formula")
	# Отряд из 5 героев на сольном этаже (старый сейв): сольное масштабирование не применяется.
	var five: Array[Dictionary] = []
	for index in range(5):
		five.append(_make_hero("h00%d" % (index + 1), "Герой %d" % (index + 1), 100, 20, 5))
	var legacy_floor_1 = BattleScript.new(4)
	legacy_floor_1.setup(five, 1, solo_rules)
	_check(legacy_floor_1.enemies.size() == 3, "legacy: five-hero party keeps group enemy count on floor 1 (got %d)" % legacy_floor_1.enemies.size())
	if legacy_floor_1.enemies.size() == 3:
		_check(int(legacy_floor_1.enemies[0]["hp"]) == 55 + 11, "legacy: five-hero party keeps group hp formula")
	var group_floor_3_five = BattleScript.new(5)
	group_floor_3_five.setup(five, 3, solo_rules)
	_check(group_floor_3_five.enemies.size() == 4, "group: full party floor 3 keeps four enemies")
	var four: Array[Dictionary] = []
	for index in range(4):
		four.append(five[index])
	var group_floor_3_four = BattleScript.new(6)
	group_floor_3_four.setup(four, 3, solo_rules)
	# Этап N2: полный отряд — 4 героя (FULL_PARTY_SIZE=4) — получает полный групповой счёт врагов.
	_check(group_floor_3_four.enemies.size() == 4, "group: full N2 party of four floor 3 gets four enemies (got %d)" % group_floor_3_four.enemies.size())
	var group_floor_6_five = BattleScript.new(7)
	group_floor_6_five.setup(five, 6, solo_rules)
	_check(group_floor_6_five.enemies.size() == 5, "group: full party floor 6 has five enemies (got %d)" % group_floor_6_five.enemies.size())
	if group_floor_6_five.enemies.size() == 5:
		_check(int(group_floor_6_five.enemies[0]["hp"]) == 55 + 11 * 6, "group: full party floor 6 uses group hp formula")
	# Правила без solo-полей: поведение как раньше даже для одного героя.
	var default_floor_1 = BattleScript.new(8)
	default_floor_1.setup(one, 1)
	_check(default_floor_1.enemies.size() == 3, "default rules: no solo scaling without solo_floor_limit")
	if default_floor_1.enemies.size() == 3:
		_check(int(default_floor_1.enemies[0]["hp"]) == 55 + 11, "default rules: group hp formula for one hero")
	# Частично заданные solo-правила: отсутствующие solo-поля берут безопасные встроенные значения.
	var partial_solo_rules := {"solo_floor_limit": 2}
	var partial_floor_1 = BattleScript.new(9)
	partial_floor_1.setup(one, 1, partial_solo_rules)
	_check(partial_floor_1.enemies.size() == 1, "partial solo rules: one enemy on solo floor")
	if partial_floor_1.enemies.size() == 1:
		_check(int(partial_floor_1.enemies[0]["hp"]) == 55 + 11 and int(partial_floor_1.enemies[0]["attack"]) == 8 + 1 and int(partial_floor_1.enemies[0]["defense"]) == 2 + 1, "partial solo rules: built-in solo fallbacks applied")
	var partial_floor_3 = BattleScript.new(10)
	partial_floor_3.setup(one, 3, partial_solo_rules)
	_check(partial_floor_3.enemies.size() == 1, "partial solo rules: after limit single hero gets scaled group count")
	if partial_floor_3.enemies.size() == 1:
		_check(int(partial_floor_3.enemies[0]["hp"]) == 55 + 11 * 3, "partial solo rules: after limit uses group hp formula")
	# Отряд из 2 и 3 героев после рубежа: число врагов уменьшается на (5 - размер отряда).
	var two: Array[Dictionary] = [five[0], five[1]]
	var group_floor_3_two = BattleScript.new(11)
	group_floor_3_two.setup(two, 3, solo_rules)
	_check(group_floor_3_two.enemies.size() == 2, "group: party of two floor 3 gets two enemies (got %d)" % group_floor_3_two.enemies.size())
	var three: Array[Dictionary] = [five[0], five[1], five[2]]
	var group_floor_3_three = BattleScript.new(12)
	group_floor_3_three.setup(three, 3, solo_rules)
	_check(group_floor_3_three.enemies.size() == 3, "group: party of three floor 3 gets three enemies (got %d)" % group_floor_3_three.enemies.size())
	# Пустой отряд не падает при сольном масштабировании.
	var empty_party: Array[Dictionary] = []
	var empty_battle = BattleScript.new(13)
	empty_battle.setup(empty_party, 1, solo_rules)
	_check(empty_battle.enemies.size() == 1, "solo scaling: empty party does not crash setup")

func _make_hero(id: String, hero_name: String, hp: int, attack: int, defense: int) -> Dictionary:
	return {
		"id": id,
		"name": hero_name,
		"class": "Воин",
		"level": 1,
		"hp": hp,
		"max_hp": hp,
		"attack": attack,
		"defense": defense,
		"alive": true,
		"xp": 0
	}

func _advance_until_finished(battle, max_calls: int = 200) -> void:
	for _i in range(max_calls):
		if battle.finished:
			return
		battle.advance(0.9)

func _simulate(seed_value: int) -> Array[Dictionary]:
	_reset_capture()
	var party: Array[Dictionary] = [
		_make_hero("h001", "Рейн", 140, 22, 8),
		_make_hero("h002", "Лира", 95, 27, 3)
	]
	var battle = BattleScript.new(seed_value)
	battle.setup(party, 2)
	battle.battle_event.connect(_record_event)
	battle.battle_finished.connect(_record_finished)
	battle.start()
	_advance_until_finished(battle)
	var snapshot: Array[Dictionary] = []
	for event in _events:
		snapshot.append(event.duplicate(true))
	return snapshot

func _test_setup_isolates_party_profile() -> void:
	var party: Array[Dictionary] = [_make_hero("h001", "Рейн", 100, 20, 5)]
	var battle = BattleScript.new(1)
	battle.setup(party, 1)
	_check(battle.party.size() == 1, "isolation: battle party size")
	battle.party[0]["hp"] = 1
	battle.party[0]["alive"] = false
	_check(int(party[0]["hp"]) == 100, "isolation: mutating battle party does not change profile hp")
	_check(bool(party[0]["alive"]), "isolation: mutating battle party does not change profile alive")
	party[0]["hp"] = 55
	_check(int(battle.party[0]["hp"]) == 1, "isolation: mutating profile does not change battle party")

func _test_battle_does_not_mutate_profile() -> void:
	_reset_capture()
	var party: Array[Dictionary] = [_make_hero("h001", "Рейн", 100, 1000, 10)]
	var battle = BattleScript.new(7)
	battle.setup(party, 1)
	battle.battle_event.connect(_record_event)
	battle.battle_finished.connect(_record_finished)
	battle.start()
	_advance_until_finished(battle)
	_check(battle.finished, "profile isolation: battle finished")
	_check(_finished_results.size() == 1 and _finished_results[0], "profile isolation: victory emitted")
	_check(int(party[0]["hp"]) == 100, "profile isolation: profile hp unchanged after battle")
	_check(bool(party[0]["alive"]), "profile isolation: profile alive unchanged after battle")
	_check(int(party[0]["max_hp"]) == 100, "profile isolation: profile max_hp unchanged")

func _test_start_and_setup_reset_state() -> void:
	var party: Array[Dictionary] = [_make_hero("h001", "Рейн", 100, 20, 5)]
	var battle = BattleScript.new(1)
	battle.setup(party, 1)
	battle.start()
	battle.paused = true
	battle.finished = true
	battle.active = true
	battle.focus_order = true
	battle.elapsed = 12.0
	battle.start()
	_check(battle.active, "reset: start sets active")
	_check(not battle.paused, "reset: start clears paused")
	_check(not battle.finished, "reset: start clears finished")
	_check(not battle.focus_order, "reset: start clears focus_order")
	_check(is_zero_approx(battle.elapsed), "reset: start clears elapsed")
	battle.paused = true
	battle.finished = true
	battle.active = true
	battle.focus_order = true
	battle.elapsed = 12.0
	battle.setup(party, 2)
	_check(int(battle.floor_number) == 2, "reset: setup updates floor")
	_check(not battle.active, "reset: setup clears active")
	_check(not battle.paused, "reset: setup clears paused")
	_check(not battle.finished, "reset: setup clears finished")
	_check(not battle.focus_order, "reset: setup clears focus_order")
	_check(is_zero_approx(battle.elapsed), "reset: setup clears elapsed")
	_check(battle.enemies.size() == 3, "reset: setup regenerates enemies")

func _test_focus_order_persists_after_defeat() -> void:
	_reset_capture()
	var party: Array[Dictionary] = [
		_make_hero("h001", "Рейн", 100, 1000, 0),
		_make_hero("h002", "Лира", 100, 1000, 0)
	]
	var battle = BattleScript.new(11)
	battle.setup(party, 1)
	battle.battle_event.connect(_record_event)
	battle.start()
	battle.issue_focus_order()
	battle.advance(0.9)
	_check(battle.focus_order, "focus order: active after first enemy defeated")
	var targets: Array[String] = []
	for event in _events:
		if String(event.get("type", "")) == "hero_attack":
			targets.append(String(event.get("target", "")))
	_check(targets.size() == 2, "focus order: two hero attacks in one round")
	if targets.size() == 2:
		_check(targets[0] == "Пещерный зверь", "focus order: first hero hits first enemy")
		_check(targets[1] == "Теневой охотник", "focus order: second hero hits next living enemy")
	_check(int(battle.enemies[0].get("hp", -1)) == 0, "focus order: first enemy defeated")
	_check(int(battle.enemies[1].get("hp", -1)) == 0, "focus order: second enemy defeated")
	_check(int(battle.enemies[2].get("hp", 0)) > 0, "focus order: third enemy still alive")
	var focus_events := 0
	for event in _events:
		if String(event.get("type", "")) == "focus_order":
			focus_events += 1
	_check(focus_events == 1, "focus order: event emitted")

func _test_structured_events_have_no_bbcode() -> void:
	var events := _simulate(123)
	_check(events.size() > 0, "events: battle emits events")
	var types := {}
	for event in events:
		types[String(event.get("type", ""))] = true
		var serialized := JSON.stringify(event)
		_check(not serialized.contains("[color"), "events: no BBCode in event %s" % serialized)
		_check(not serialized.contains("[/color]"), "events: no closing BBCode in event %s" % serialized)
	_check(types.has("battle_started"), "events: battle_started present")
	_check(types.has("hero_attack"), "events: hero_attack present")
	_check(types.has("enemy_attack"), "events: enemy_attack present")
	_check(types.has("enemy_defeated"), "events: enemy_defeated present")
	_check(_finished_results.size() == 1, "events: battle_finished emitted once")

func _test_deterministic_with_seed() -> void:
	var events_a := _simulate(4242)
	var events_b := _simulate(4242)
	_check(events_a.size() > 0, "determinism: first run has events")
	_check(JSON.stringify(events_a) == JSON.stringify(events_b), "determinism: same seed gives same events")

func _test_large_delta_is_limited() -> void:
	_reset_capture()
	var party: Array[Dictionary] = [_make_hero("h001", "Рейн", 100, 10, 0)]
	var battle = BattleScript.new(5)
	battle.setup(party, 1)
	battle.battle_event.connect(_record_event)
	battle.start()
	battle.advance(1000.0)
	var hero_attacks := 0
	for event in _events:
		if String(event.get("type", "")) == "hero_attack":
			hero_attacks += 1
	_check(hero_attacks == 1, "delta limit: large delta processes one round only")
	_check(battle.elapsed < battle.turn_interval, "delta limit: elapsed debt discarded")
	_check(not battle.finished, "delta limit: battle does not finish from one huge delta")

func _test_pause_stops_simulation() -> void:
	_reset_capture()
	var party: Array[Dictionary] = [_make_hero("h001", "Рейн", 100, 10, 0)]
	var battle = BattleScript.new(5)
	battle.setup(party, 1)
	battle.battle_event.connect(_record_event)
	battle.start()
	battle.advance(0.9)
	var count_after_round := _events.size()
	battle.paused = true
	battle.advance(0.9)
	_check(_events.size() == count_after_round, "pause: no events while paused")
	battle.paused = false
	battle.advance(0.9)
	_check(_events.size() > count_after_round, "pause: simulation resumes")

func _test_defeat_result() -> void:
	_reset_capture()
	var party: Array[Dictionary] = [_make_hero("h001", "Рейн", 1, 1, 0)]
	var battle = BattleScript.new(3)
	battle.setup(party, 1)
	battle.battle_event.connect(_record_event)
	battle.battle_finished.connect(_record_finished)
	battle.start()
	_advance_until_finished(battle)
	_check(battle.finished, "defeat: battle finished")
	_check(not battle.active, "defeat: battle inactive")
	_check(_finished_results.size() == 1 and not _finished_results[0], "defeat: false victory result")
	var has_hero_defeated := false
	for event in _events:
		if String(event.get("type", "")) == "hero_defeated":
			has_hero_defeated = true
	_check(has_hero_defeated, "defeat: hero_defeated event emitted")

func _test_hero_events_include_decision() -> void:
	_reset_capture()
	var party: Array[Dictionary] = [_make_hero("h001", "Рейн", 100, 1000, 0)]
	var battle = BattleScript.new(17)
	battle.setup(party, 1)
	battle.battle_event.connect(_record_event)
	battle.start()
	battle.advance(0.9)
	var found_attack := false
	for event in _events:
		if String(event.get("type", "")) == "hero_attack":
			found_attack = true
			_check(not String(event.get("decision_reason", "")).is_empty(), "decision: reason present in attack event")
			_check(event.has("decision_score"), "decision: score present in attack event")
			_check(not String(event.get("target_id", "")).is_empty(), "decision: target id present in attack event")
	_check(found_attack, "decision: hero_attack emitted")
	_reset_capture()
	var battle_focus = BattleScript.new(17)
	battle_focus.setup(party, 1)
	battle_focus.battle_event.connect(_record_event)
	battle_focus.start()
	battle_focus.issue_focus_order()
	battle_focus.advance(0.9)
	var focus_reason := ""
	for event in _events:
		if String(event.get("type", "")) == "hero_attack":
			focus_reason = String(event.get("decision_reason", ""))
	_check(focus_reason == "commander_focus_order", "decision: focus order overrides target reason")

func _test_custom_rules_applied() -> void:
	var party: Array[Dictionary] = [_make_hero("h001", "Рейн", 100, 20, 5)]
	var rules := {
		"turn_interval": 0.5,
		"max_advance_delta": 0.5,
		"max_rounds_per_advance": 1,
		"hero_damage_spread": 0,
		"enemy_damage_spread": 0,
		"enemy_count_base": 1,
		"enemy_count_floor_divisor": 10,
		"enemy_count_max": 2,
		"enemy_hp_base": 20,
		"enemy_hp_per_floor": 0,
		"enemy_hp_per_index": 0,
		"enemy_attack_base": 5,
		"enemy_attack_per_floor": 0,
		"enemy_defense_base": 1,
		"enemy_defense_per_floor": 1,
		"enemy_names": ["Тестовый враг"]
	}
	var battle = BattleScript.new(9)
	battle.setup(party, 1, rules)
	_check(battle.enemies.size() == 1, "custom rules: enemy count")
	if battle.enemies.size() == 1:
		var enemy: Dictionary = battle.enemies[0]
		_check(String(enemy.get("name", "")) == "Тестовый враг", "custom rules: enemy name")
		_check(int(enemy.get("hp", 0)) == 20 and int(enemy.get("attack", 0)) == 5 and int(enemy.get("defense", 0)) == 2, "custom rules: enemy stats")
	_check(is_equal_approx(battle.turn_interval, 0.5), "custom rules: turn interval")
	_check(is_equal_approx(battle.max_advance_delta, 0.5), "custom rules: max delta")
	_check(battle.max_rounds_per_advance == 1, "custom rules: max rounds")
	_check(battle.hero_damage_spread == 0 and battle.enemy_damage_spread == 0, "custom rules: damage spreads")
	battle.setup(party, 1)
	_check(battle.enemies.size() == 3, "custom rules: defaults restored on next setup")
	_check(is_equal_approx(battle.turn_interval, 0.85), "custom rules: default turn interval restored")
	_check(battle.hero_damage_spread == 3 and battle.enemy_damage_spread == 2, "custom rules: default spreads restored")
	if battle.enemies.size() == 3:
		var fallback_enemy: Dictionary = battle.enemies[0]
		# Встроенные fallback-константы `BattleManager` для правил без полей (55/11/8/1):
		# актуальные данные `data/battle_rules.json` передают свои значения (hp_per_floor 13 и др.).
		_check(int(fallback_enemy.get("hp", 0)) == 66 and int(fallback_enemy.get("attack", 0)) == 9 and int(fallback_enemy.get("defense", 0)) == 3, "custom rules: fallback enemy stats use built-in constants")

# Этап N4a: контракт событий приказов в BattleManager + сброс между боями.
func _test_battle_orders_events_and_reset() -> void:
	_reset_capture()
	var party: Array[Dictionary] = [
		_make_hero("h001", "Воин", 100, 30, 0),
		_make_hero("h002", "Стрелок", 100, 30, 0)
	]
	var battle = BattleScript.new(5)
	battle.setup(party, 1)
	battle.battle_event.connect(_record_event)
	battle.start()
	var roster_events_before := _events.size()
	var issued: Dictionary = battle.issue_order("hold_position")
	_check(bool(issued.get("ok", false)) and String(issued.get("order_id", "")) == "hold_position", "orders: hold issued")
	_check(String(battle.active_order.get("id", "")) == "hold_position", "orders: active_order stored")
	_check(not battle.focus_order, "orders: non-focus order leaves focus_order false")
	var issued_events: Array = []
	var intent_events: Array = []
	for event in _events:
		if String(event.get("type", "")) == "order_issued":
			issued_events.append(event)
		elif String(event.get("type", "")) == "intent_decided":
			intent_events.append(event)
	_check(_events.size() > roster_events_before and issued_events.size() == 1, "orders: order_issued emitted")
	_check(intent_events.size() == 2, "orders: intent_decided per living hero")
	if intent_events.size() == 2:
		var intent: Dictionary = intent_events[0]
		_check(intent.has("hero_id") and intent.has("order") and intent.has("target_id") and intent.has("reason") and intent.has("explanation") and intent.has("score_factors"), "orders: intent contract fields")
	var unknown: Dictionary = battle.issue_order("unknown_order_id")
	_check(not bool(unknown.get("ok", true)) and String(unknown.get("reason", "")) == "unknown_order", "orders: unknown order rejected")
	_check(String(battle.active_order.get("id", "")) == "hold_position", "orders: unknown order keeps active order")
	var view: Dictionary = battle.get_active_order_view()
	_check(String(view.get("name", "")) == "Удерживать позицию" and bool(view.get("active", false)), "orders: active order view")
	# Legacy-адаптер focus_target.
	battle.issue_focus_order()
	_check(battle.focus_order and String(battle.active_order.get("id", "")) == "focus_target", "orders: legacy focus adapter")
	var focus_view: Dictionary = battle.get_active_order_view()
	_check(bool(focus_view.get("auto", false)) and not String(focus_view.get("target_name", "")).is_empty(), "orders: focus auto resolves first living target")
	var summary: Dictionary = battle.get_order_summary()
	_check((summary.get("issued", []) as Array).size() == 2 and (summary.get("accepted", []) as Array).size() >= 4, "orders: summary collects issued/accepted")
	_check(battle.get_order_history().size() >= 6, "orders: history keeps order events")
	# Новый бой: приказ не сохраняется.
	battle.setup(party, 1)
	_check(String(battle.active_order.get("id", "")) == "free_tactics" and not battle.focus_order, "orders: setup resets active order")
	_check(battle.get_order_history().is_empty() and battle.get_order_refusals().is_empty(), "orders: setup clears history and refusals")
	var reset_issued: Dictionary = battle.issue_order("free_tactics")
	_check(bool(reset_issued.get("ok", false)) and String(battle.active_order.get("id", "")) == "free_tactics", "orders: free_tactics reset works")
