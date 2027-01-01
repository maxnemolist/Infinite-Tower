extends SceneTree
## Этап 4: последствия встреч (BattleOutcomeApplier/GameSession.apply_encounter_result).
## Победа: награды/флаги/XP/уровни/миссии/Character Life/attempts/cleared, идемпотентность
## и сохранение v3. Поражение: без наград и постоянной смерти героев, память/стресс,
## встреча доступна для повтора (attempts+1, seed меняется). Хранитель: floor_cleared,
## Печать Хранителя, guardian_defeated. Неизвестные ссылки — безопасные ошибки.

const GameSession = preload("res://scripts/application/game_session.gd")
const HeroContentLoader = preload("res://scripts/infrastructure/hero_content_loader.gd")
const EncounterContracts = preload("res://scripts/domain/combat/encounter_contracts.gd")
const SeedPolicy = preload("res://scripts/infrastructure/seed_policy.gd")

const TEST_DIR := "user://battle_outcome_tests"
const TEST_PATH := "user://battle_outcome_tests/outcome_save.json"
const PATROL_REF := "floors/floor_001/encounters/encounter_patrol_corridors"
const TRAINING_REF := "floors/floor_001/encounters/encounter_training_hall"
const KEEPER_REF := "floors/floor_001/encounters/encounter_ruin_keeper"

var _passed := 0
var _failed := 0

func _init() -> void:
	var dir_error := DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(TEST_DIR))
	if dir_error != OK and DirAccess.open(TEST_DIR) == null:
		printerr("FAIL: unable to create test directory %s" % TEST_DIR)
		quit(1)
		return
	_cleanup()
	_test_victory_rewards_xp_missions_life()
	_test_idempotency_and_flags()
	_test_defeat_no_loss_and_retry()
	_test_keeper_floor_cleared()
	_test_reward_failure_keeps_encounter_open()
	_test_consumables_spent_on_victory_and_defeat()
	_test_direct_complete_preserves_attempts()
	_test_save_load_persistence()
	_test_unknown_and_invalid_inputs()
	_cleanup()
	print("\nBattle outcome tests: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)

func _check(condition: bool, message: String) -> void:
	if condition:
		_passed += 1
	else:
		_failed += 1
		printerr("FAIL: " + message)

func _cleanup() -> void:
	var dir := DirAccess.open(TEST_DIR)
	if dir == null:
		return
	for file_name in dir.get_files():
		DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_DIR + "/" + String(file_name)))

func _new_session(path: String = TEST_PATH):
	var session = GameSession.new(path)
	session.load_or_create()
	# Групповой отряд из контента (несколько героев → отношения/миссии как в игре).
	session.heroes.clear()
	for hero in HeroContentLoader.new().load_starting_party():
		session.heroes.append((hero as Dictionary).duplicate(true))
	session.solo_start = false
	session.starter_seed = 0
	return session

func _result_for(session, encounter_ref: String, victory: bool, extra: Dictionary = {}) -> Dictionary:
	var built: Dictionary = session.build_encounter_request(encounter_ref, {})
	if not bool(built.get("ok", false)):
		return {}
	var request: Dictionary = built["request"]
	var enemies: Array = []
	for raw_enemy in (request.get("enemies", []) as Array):
		var enemy: Dictionary = raw_enemy
		var hp_max := maxi(1, int(enemy.get("max_hp", enemy.get("hp", 1))))
		enemies.append({
			"enemy_id": String(enemy.get("enemy_id", enemy.get("id", ""))),
			"creature_id": String(enemy.get("creature_id", "")),
			"variant": String(enemy.get("variant", "")),
			"name": String(enemy.get("name", "")),
			"level": maxi(1, int(enemy.get("level", 1))),
			"hp_after": 0 if victory else hp_max,
			"max_hp": hp_max,
			"defeated": victory,
			"is_elite": bool(enemy.get("is_elite", false)),
			"is_boss": bool(enemy.get("is_boss", false)),
		})
	var party: Array = []
	for hero in session.heroes:
		var hp_max := maxi(1, int(hero.get("max_hp", 1)))
		party.append({
			"hero_id": String(hero.get("id", "")),
			"name": String(hero.get("name", "")),
			"hp_after": hp_max if victory else 0,
			"max_hp": hp_max,
			"alive": victory,
		})
	var fields := {
		"request": request,
		"outcome": "victory" if victory else "defeat",
		"victory": victory,
		"rounds": 4,
		"elapsed_seconds": 3.25,
		"party": party,
		"enemies": enemies,
		"consumables_used": extra.get("consumables_used", {}),
		"events": [{"type": "battle_started"}, {"type": "enemy_defeated", "enemy_id": "e0", "creature_id": "ruin_sentinel", "variant": "patrol"}],
	}
	return EncounterContracts.make_result(fields)

func _memory_count(hero: Dictionary, memory_type: String, encounter_ref: String) -> int:
	var count := 0
	var raw_life: Variant = hero.get("life", null)
	if typeof(raw_life) != TYPE_DICTIONARY:
		return 0
	var memories: Variant = (raw_life as Dictionary).get("memories", [])
	if typeof(memories) != TYPE_ARRAY:
		return 0
	for raw_memory in (memories as Array):
		if typeof(raw_memory) != TYPE_DICTIONARY:
			continue
		var memory: Dictionary = raw_memory
		if String(memory.get("type", "")) == memory_type and String(memory.get("context", "")) == encounter_ref:
			count += 1
	return count

func _test_victory_rewards_xp_missions_life() -> void:
	_cleanup()
	var session = _new_session()
	var heroes_before: int = session.heroes.size()
	var gold_before: int = session.gold
	var xp_before: int = int((session.heroes[0] as Dictionary).get("xp", 0))
	var mood_before: int = int(((session.heroes[0] as Dictionary).get("life", {}) as Dictionary).get("state", {}).get("mood", 0))
	var missions_progress_before := JSON.stringify(session.missions_state)
	var result := _result_for(session, PATROL_REF, true)
	_check(not result.is_empty(), "victory: result built")
	if result.is_empty():
		return
	var outcome: Dictionary = session.apply_encounter_result(result)
	_check(bool(outcome.get("ok", false)) and String(outcome.get("outcome", "")) == "victory", "victory: applied")
	_check(bool(outcome.get("victory", false)) and not bool(outcome.get("duplicate", true)), "victory: not duplicate")
	_check((outcome.get("flags", []) as Array).has("cleared_patrol_corridors"), "victory: on_victory flag in outcome")
	_check((session.get_exploration_state().get("flags", {}) as Dictionary).get("cleared_patrol_corridors", false) == true, "victory: flag persisted in exploration_state")
	_check(session.world_encounter_cleared(PATROL_REF), "victory: session encounter ledger cleared")
	_check((session.get_exploration_state().get("encounters_done", []) as Array).has(PATROL_REF), "victory: encounters_done updated")
	var enc_entry: Dictionary = (session.get_exploration_state().get("encounters", {}) as Dictionary).get(PATROL_REF, {})
	_check(bool(enc_entry.get("cleared", false)) and int(enc_entry.get("attempts", 0)) == 1, "victory: encounters entry cleared/attempts=1")
	# XP (формула: reward_base_xp + level * reward_xp_per_floor по battle_rules).
	var rules: Dictionary = session.get_battle_rules()
	var expected_xp := int(session.battle_result_service.encounter_xp_reward(2, rules))
	_check(expected_xp == 100 + 2 * 45, "victory: expected xp formula (got %d)" % expected_xp)
	_check(int(outcome.get("xp_reward", 0)) == expected_xp, "victory: xp_reward reported")
	_check(int(outcome.get("xp_applied", 0)) == heroes_before, "victory: xp applied to all party heroes")
	_check(int(outcome.get("level_ups", 0)) >= 0 and (outcome.get("xp_events", []) as Array).size() == heroes_before, "victory: xp_events per hero")
	var xp_after: int = int((session.heroes[0] as Dictionary).get("xp", 0))
	_check(xp_after == xp_before + expected_xp, "victory: hero xp gain equals xp_reward (%d + %d = %d)" % [xp_before, expected_xp, xp_after])
	# Миссии: battle_victory прогрессирует (win_battles/reach_floor).
	var missions_result: Dictionary = outcome.get("missions", {})
	_check(bool(missions_result.get("ok", false)), "victory: missions event ok (%s)" % str(missions_result.get("reason", "")))
	_check(bool(missions_result.get("changed", false)) and JSON.stringify(session.missions_state) != missions_progress_before, "victory: missions state progressed")
	# Character Life: память/настроение/отношения/цели, event_id в TD-35.
	var life_events: Dictionary = outcome.get("life_events", {})
	_check(int(life_events.get("applied", 0)) == heroes_before and int(life_events.get("duplicates", 0)) == 0, "victory: life events applied to party")
	_check(int(life_events.get("memories_added", 0)) >= heroes_before, "victory: memories added")
	_check(_memory_count(session.heroes[0], "victory", PATROL_REF) == 1, "victory: memory context=encounter_ref")
	var mood_after: int = int(((session.heroes[0] as Dictionary).get("life", {}) as Dictionary).get("state", {}).get("mood", 0))
	_check(mood_after > mood_before, "victory: mood increased (%d -> %d)" % [mood_before, mood_after])
	var relations: Dictionary = (((session.heroes[0] as Dictionary).get("life", {}) as Dictionary).get("relationships", {})) if typeof(((session.heroes[0] as Dictionary).get("life", {}) as Dictionary).get("relationships", null)) == TYPE_DICTIONARY else {}
	_check(not relations.is_empty(), "victory: party relationship formed")
	_check(int(session.gold) == gold_before, "victory: patrol has no gold reward (gold unchanged)")
	_check((outcome.get("reward", {}) as Dictionary).is_empty(), "victory: patrol reward empty")
	_check(not bool(outcome.get("floor_cleared", true)), "victory: patrol floor_cleared false")
	_check(session.event_bus.subscriber_count("encounter_finished") == 0, "victory: no unexpected subscribers")

func _test_idempotency_and_flags() -> void:
	_cleanup()
	var session = _new_session()
	var encounter_result := _result_for(session, TRAINING_REF, true)
	_check(not encounter_result.is_empty(), "idem: training result built")
	var finished_events: Array = []
	session.event_bus.subscribe("encounter_finished", func(payload: Dictionary) -> void: finished_events.append(payload))
	var first: Dictionary = session.apply_encounter_result(encounter_result)
	_check(bool(first.get("ok", false)) and not bool(first.get("duplicate", false)), "idem: first application ok")
	_check(finished_events.size() == 1 and String((finished_events[0] as Dictionary).get("encounter_ref", "")) == TRAINING_REF, "idem: encounter_finished published with EncounterResult")
	_check((finished_events[0] as Dictionary).has("enemies") and (finished_events[0] as Dictionary).has("xp_reward"), "idem: event payload enriched with result/XP")
	var gold_after_first: int = session.gold
	var xp_after_first: int = int((session.heroes[0] as Dictionary).get("xp", 0))
	var mood_after_first: int = int(((session.heroes[0] as Dictionary).get("life", {}) as Dictionary).get("state", {}).get("mood", 0))
	var memories_after_first := _memory_count(session.heroes[0], "victory", TRAINING_REF)
	var missions_after_first := JSON.stringify(session.missions_state)
	var second: Dictionary = session.apply_encounter_result(encounter_result)
	_check(not bool(second.get("ok", true)) and String(second.get("reason", "")) == "already_applied" and bool(second.get("duplicate", false)), "idem: same result rejected as already_applied")
	_check(session.gold == gold_after_first and int((session.heroes[0] as Dictionary).get("xp", 0)) == xp_after_first, "idem: no duplicate gold/xp")
	_check(int(((session.heroes[0] as Dictionary).get("life", {}) as Dictionary).get("state", {}).get("mood", 0)) == mood_after_first, "idem: no duplicate mood change")
	_check(_memory_count(session.heroes[0], "victory", TRAINING_REF) == memories_after_first, "idem: no duplicate memory")
	_check(JSON.stringify(session.missions_state) == missions_after_first, "idem: no duplicate mission progress")
	_check(finished_events.size() == 1, "idem: no duplicate encounter_finished")
	# Новый EncounterResult (другой request_id/attempt) по уже побеждённой встрече → already_cleared.
	var again_result := _result_for(session, TRAINING_REF, true)
	var again: Dictionary = session.apply_encounter_result(again_result)
	_check(not bool(again.get("ok", true)) and String(again.get("reason", "")) == "already_cleared" and bool(again.get("duplicate", false)), "idem: cleared encounter rejects new victory result")
	_check((again.get("flags", []) as Array).has("cleared_training_hall"), "idem: already_cleared returns on_victory flags")
	_check(session.gold == gold_after_first and int((session.heroes[0] as Dictionary).get("xp", 0)) == xp_after_first, "idem: already_cleared no rewards/xp")
	# Поражение по уже побеждённой встрече не применяется.
	var defeat_after_clear := _result_for(session, TRAINING_REF, false)
	var defeat_rejected: Dictionary = session.apply_encounter_result(defeat_after_clear)
	_check(not bool(defeat_rejected.get("ok", true)) and String(defeat_rejected.get("reason", "")) == "already_cleared", "idem: defeat on cleared encounter rejected")
	_check(session.world_encounter_cleared(TRAINING_REF), "idem: cleared stays cleared")

func _test_defeat_no_loss_and_retry() -> void:
	_cleanup()
	var session = _new_session()
	var heroes_before := JSON.stringify(session.heroes)
	var gold_before: int = session.gold
	var xp_before: int = int((session.heroes[0] as Dictionary).get("xp", 0))
	var stress_before: int = int(((session.heroes[0] as Dictionary).get("life", {}) as Dictionary).get("state", {}).get("stress", 0))
	var missions_before := JSON.stringify(session.missions_state)
	var first_result := _result_for(session, TRAINING_REF, false)
	var first_build: Dictionary = session.build_encounter_request(TRAINING_REF, {})
	var first_seed := int((first_build.get("request", {}) as Dictionary).get("seed", 0))
	var first_attempt := int((first_build.get("request", {}) as Dictionary).get("attempt", 0))
	_check(first_attempt == 1, "defeat: first attempt 1")
	var outcome: Dictionary = session.apply_encounter_result(first_result)
	_check(bool(outcome.get("ok", false)) and String(outcome.get("outcome", "")) == "defeat" and bool(outcome.get("victory", true)) == false, "defeat: applied as defeat")
	_check(not bool(outcome.get("duplicate", true)), "defeat: not duplicate")
	_check((outcome.get("flags", []) as Array).is_empty() and (outcome.get("reward", {}) as Dictionary).is_empty(), "defeat: no flags/rewards")
	_check(int(outcome.get("xp_reward", -1)) == 0 and int(outcome.get("xp_applied", -1)) == 0, "defeat: no XP")
	_check(bool(outcome.get("floor_cleared", true)) == false, "defeat: floor_cleared false")
	_check(session.gold == gold_before, "defeat: gold unchanged")
	_check(int((session.heroes[0] as Dictionary).get("xp", 0)) == xp_before, "defeat: xp unchanged")
	_check(JSON.stringify(session.heroes) != heroes_before, "defeat: Character Life state changed")
	# Никакой постоянной смерти/потери героев: состав/HP/профиль на месте, alive true.
	var no_death := true
	for hero in session.heroes:
		if not bool(hero.get("alive", false)) or int(hero.get("hp", 0)) < int(hero.get("max_hp", 1)):
			no_death = false
	_check(session.heroes.size() == 5 and no_death, "defeat: heroes not killed/damaged permanently")
	_check(session.world_encounter_cleared(TRAINING_REF) == false, "defeat: encounter not cleared")
	var done_after_defeat: Variant = session.get_exploration_state().get("encounters_done", [])
	_check(typeof(done_after_defeat) == TYPE_ARRAY and not (done_after_defeat as Array).has(TRAINING_REF), "defeat: not in encounters_done")
	var enc_entry: Dictionary = (session.get_exploration_state().get("encounters", {}) as Dictionary).get(TRAINING_REF, {})
	_check(bool(enc_entry.get("cleared", true)) == false and bool(enc_entry.get("triggered", true)) == false and int(enc_entry.get("attempts", 0)) == 1, "defeat: encounter retryable with attempts=1")
	_check((session.get_exploration_state().get("flags", {}) as Dictionary).has("cleared_training_hall") == false, "defeat: no victory flag")
	_check(int(JSON.stringify(session.missions_state) == missions_before), "defeat: missions unchanged")
	var stress_after: int = int(((session.heroes[0] as Dictionary).get("life", {}) as Dictionary).get("state", {}).get("stress", 0))
	_check(stress_after > stress_before, "defeat: stress increased (%d -> %d)" % [stress_before, stress_after])
	_check(_memory_count(session.heroes[0], "defeat", TRAINING_REF) == 1, "defeat: defeat memory with context")
	var life_events: Dictionary = outcome.get("life_events", {})
	_check(int(life_events.get("applied", 0)) == 5 and int(life_events.get("duplicates", 0)) == 0, "defeat: life events applied")
	# Повторное применение того же результата — идемпотентно (нет дублей памяти/стресса).
	var stress_once := stress_after
	var duplicate: Dictionary = session.apply_encounter_result(first_result)
	_check(not bool(duplicate.get("ok", true)) and String(duplicate.get("reason", "")) == "already_applied", "defeat: duplicate rejected")
	_check(int(((session.heroes[0] as Dictionary).get("life", {}) as Dictionary).get("state", {}).get("stress", 0)) == stress_once and _memory_count(session.heroes[0], "defeat", TRAINING_REF) == 1, "defeat: duplicate no extra stress/memory")
	# Повтор (retry): attempt 2, seed меняется; победа со второй попытки применяется.
	var second_build: Dictionary = session.build_encounter_request(TRAINING_REF, {})
	_check(bool(second_build.get("ok", false)), "retry: request built")
	var second_request: Dictionary = second_build.get("request", {})
	_check(int(second_request.get("attempt", 0)) == 2, "retry: attempt 2")
	_check(int(second_request.get("seed", 0)) != first_seed and int(second_request.get("seed", 0)) == SeedPolicy.encounter_seed_for(session.world_seed, TRAINING_REF, "floor_001_training", 2), "retry: seed changes deterministically for attempt 2")
	_check(String(second_request.get("request_id", "")) != String((first_build.get("request", {}) as Dictionary).get("request_id", "")), "retry: request_id differs")
	var retry_victory := _result_for(session, TRAINING_REF, true)
	var retry_outcome: Dictionary = session.apply_encounter_result(retry_victory)
	_check(bool(retry_outcome.get("ok", false)) and String(retry_outcome.get("outcome", "")) == "victory", "retry: victory on attempt 2")
	_check((retry_outcome.get("flags", []) as Array).has("cleared_training_hall") and session.world_encounter_cleared(TRAINING_REF), "retry: cleared after retry victory")
	_check(int((session.get_exploration_state().get("encounters", {}) as Dictionary).get(TRAINING_REF, {}).get("attempts", 0)) == 2, "retry: attempts=2 persisted")
	_check(int(retry_outcome.get("xp_reward", 0)) == int(session.battle_result_service.encounter_xp_reward(3, session.get_battle_rules())), "retry: victory xp by encounter level 3")
	# Тот же EncounterResult в фиксированном состоянии — детерминизм (повторная сборка на том же attempt).
	var probe_a: Dictionary = session.build_encounter_request(KEEPER_REF, {"attempt": 1})
	var probe_b: Dictionary = session.build_encounter_request(KEEPER_REF, {"attempt": 1})
	_check(bool(probe_a.get("ok", false)) and JSON.stringify(probe_a.get("request", {})) == JSON.stringify(probe_b.get("request", {})), "determinism: identical request for same state/attempt")
	_check((probe_a.get("request", {}) as Dictionary).get("enemies", [])[0].get("creature_id", "") == "ruin_keeper", "determinism: keeper roster content identity")

func _test_keeper_floor_cleared() -> void:
	_cleanup()
	var session = _new_session()
	var gold_before: int = session.gold
	var result := _result_for(session, KEEPER_REF, true)
	var outcome: Dictionary = session.apply_encounter_result(result)
	_check(bool(outcome.get("ok", false)) and bool(outcome.get("floor_cleared", false)), "keeper: victory with floor_cleared")
	var flags: Array = outcome.get("flags", [])
	_check(flags.has("guardian_defeated"), "keeper: guardian_defeated flag")
	_check(flags.has("floor_cleared"), "keeper: floor_cleared flag")
	_check(flags.has("keeper_defeated_reward"), "keeper: reward flag entry from reward_guardian")
	_check((session.get_exploration_state().get("flags", {}) as Dictionary).get("guardian_defeated", false) == true, "keeper: guardian_defeated in exploration_state")
	_check((session.get_exploration_state().get("flags", {}) as Dictionary).get("floor_cleared", false) == true, "keeper: floor_cleared in exploration_state")
	_check((session.get_exploration_state().get("flags", {}) as Dictionary).get("keeper_defeated_reward", false) == true, "keeper: reward flag in exploration_state")
	_check(session.gold == gold_before + 80, "keeper: reward gold +80 (%d -> %d)" % [gold_before, session.gold])
	_check(session.get_world_items().has("keeper_sigil"), "keeper: Печать Хранителя item granted")
	_check(session.world_reward_claimed("floors/floor_001/rewards/reward_guardian"), "keeper: reward_guardian claim recorded")
	_check(session.world_encounter_cleared(KEEPER_REF), "keeper: encounter cleared")
	_check(int(outcome.get("xp_reward", 0)) == int(session.battle_result_service.encounter_xp_reward(5, session.get_battle_rules())), "keeper: xp by level 5")
	_check(int(outcome.get("xp_reward", 0)) == 325, "keeper: level 5 xp = 100 + 5*45 = 325")
	_check(String(outcome.get("message", "")).contains("Этаж пройден"), "keeper: message mentions floor cleared (%s)" % String(outcome.get("message", "")))
	_check(String(outcome.get("message", "")).contains("Печать Хранителя"), "keeper: message mentions sigil reward (%s)" % String(outcome.get("message", "")))
	_check(_memory_count(session.heroes[0], "victory", KEEPER_REF) == 1, "keeper: victory memory stored")
	# Повторная выдача награды/встречи невозможна.
	var second: Dictionary = session.apply_encounter_result(_result_for(session, KEEPER_REF, true))
	_check(not bool(second.get("ok", true)) and String(second.get("reason", "")) == "already_cleared", "keeper: second victory rejected")
	_check(session.gold == gold_before + 80, "keeper: no duplicate gold")

func _test_reward_failure_keeps_encounter_open() -> void:
	_cleanup()
	var session = _new_session()
	session.gold = 2147483600
	var result := _result_for(session, KEEPER_REF, true)
	var failed: Dictionary = session.apply_encounter_result(result)
	_check(not bool(failed.get("ok", true)) and String(failed.get("reason", "")) == "reward_failed", "reward failure: rejected (%s)" % String(failed.get("reason", "")))
	_check(not session.world_encounter_cleared(KEEPER_REF) and not session.world_reward_claimed("floors/floor_001/rewards/reward_guardian"), "reward failure: encounter/reward not claimed")
	_check((session.get_exploration_state().get("flags", {}) as Dictionary).has("guardian_defeated") == false, "reward failure: no victory flags")
	_check(session.get_exploration_state().get("encounters_done", []).is_empty(), "reward failure: not in encounters_done")
	_check(int((session.get_exploration_state().get("encounters", {}) as Dictionary).get(KEEPER_REF, {}).get("attempts", 0)) == 0, "reward failure: attempts not advanced")
	_check(_memory_count(session.heroes[0], "victory", KEEPER_REF) == 0 and int((session.heroes[0] as Dictionary).get("xp", 0)) == 0, "reward failure: no xp/memory")
	_check(session.gold == 2147483600, "reward failure: gold unchanged")
	# После устранения причины тот же EncounterResult применяется успешно (не помечен applied).
	session.gold = 0
	var retried: Dictionary = session.apply_encounter_result(result)
	_check(bool(retried.get("ok", false)) and session.world_encounter_cleared(KEEPER_REF) and session.gold == 80, "reward failure: same result applies after fix")

func _give_consumable(session, hero_index: int, item_id: String, quantity: int) -> bool:
	if hero_index < 0 or hero_index >= session.heroes.size():
		return false
	var hero: Dictionary = session.heroes[hero_index]
	var raw_rpg: Variant = hero.get("rpg", null)
	if typeof(raw_rpg) != TYPE_DICTIONARY:
		return false
	var rpg: Dictionary = raw_rpg
	var inventory: Array = []
	if typeof(rpg.get("inventory", null)) == TYPE_ARRAY:
		inventory = rpg.get("inventory", [])
	var replaced := false
	for index in range(inventory.size()):
		if typeof(inventory[index]) == TYPE_DICTIONARY and String((inventory[index] as Dictionary).get("item_id", "")) == item_id:
			if quantity <= 0:
				inventory.remove_at(index)
			else:
				inventory[index] = {"item_id": item_id, "quantity": quantity}
			replaced = true
			break
	if not replaced and quantity > 0:
		inventory.append({"item_id": item_id, "quantity": quantity})
	rpg["inventory"] = inventory
	hero["rpg"] = rpg
	return true

func _consumable_quantity(session, hero_index: int, item_id: String) -> int:
	if hero_index < 0 or hero_index >= session.heroes.size():
		return -1
	var raw_rpg: Variant = (session.heroes[hero_index] as Dictionary).get("rpg", null)
	if typeof(raw_rpg) != TYPE_DICTIONARY:
		return -1
	var raw_inventory: Variant = (raw_rpg as Dictionary).get("inventory", [])
	if typeof(raw_inventory) != TYPE_ARRAY:
		return -1
	var total := 0
	for raw_entry in (raw_inventory as Array):
		if typeof(raw_entry) == TYPE_DICTIONARY and String((raw_entry as Dictionary).get("item_id", "")) == item_id:
			total += int((raw_entry as Dictionary).get("quantity", 0))
	return total

func _test_consumables_spent_on_victory_and_defeat() -> void:
	_cleanup()
	# Победа: вложенная форма {hero_id: {item_id: count}} списывает зелье ровно 1 раз.
	var session = _new_session()
	var hero_id := String((session.heroes[0] as Dictionary).get("id", ""))
	_check(_give_consumable(session, 0, "item_restoration_draught", 2), "consumables victory: potion added")
	_check(_consumable_quantity(session, 0, "item_restoration_draught") == 2, "consumables victory: starts with 2")
	var victory_result := _result_for(session, PATROL_REF, true, {"consumables_used": {hero_id: {"item_restoration_draught": 1}}})
	_check((victory_result.get("consumables_used", {}) as Dictionary).get(hero_id, {}) is Dictionary, "consumables victory: nested contract preserved")
	var victory_outcome: Dictionary = session.apply_encounter_result(victory_result)
	_check(bool(victory_outcome.get("ok", false)), "consumables victory: outcome ok")
	_check(int(victory_outcome.get("consumables_spent_total", -1)) == 1, "consumables victory: spent total 1")
	_check(_consumable_quantity(session, 0, "item_restoration_draught") == 1, "consumables victory: inventory decremented to 1")
	# Поражение: зелье тоже списывается ровно 1 раз, награды/смерти нет.
	var session2 = _new_session()
	var hero_id2 := String((session2.heroes[0] as Dictionary).get("id", ""))
	_check(_give_consumable(session2, 0, "item_restoration_draught", 1), "consumables defeat: potion added")
	var defeat_result := _result_for(session2, TRAINING_REF, false, {"consumables_used": {hero_id2: {"item_restoration_draught": 1}}})
	var defeat_outcome: Dictionary = session2.apply_encounter_result(defeat_result)
	_check(bool(defeat_outcome.get("ok", false)) and String(defeat_outcome.get("outcome", "")) == "defeat", "consumables defeat: outcome ok")
	_check(int(defeat_outcome.get("consumables_spent_total", -1)) == 1, "consumables defeat: spent total 1")
	_check(_consumable_quantity(session2, 0, "item_restoration_draught") == 0, "consumables defeat: inventory decremented to 0")
	# Повторное применение того же результата не списывает зелье повторно.
	var session3 = _new_session()
	var hero_id3 := String((session3.heroes[0] as Dictionary).get("id", ""))
	_give_consumable(session3, 0, "item_restoration_draught", 2)
	var result3 := _result_for(session3, PATROL_REF, true, {"consumables_used": {hero_id3: {"item_restoration_draught": 1}}})
	session3.apply_encounter_result(result3)
	session3.apply_encounter_result(result3)
	_check(_consumable_quantity(session3, 0, "item_restoration_draught") == 1, "consumables: duplicate result does not spend again")

func _test_direct_complete_preserves_attempts() -> void:
	_cleanup()
	var session = _new_session()
	var defeat_result := _result_for(session, TRAINING_REF, false)
	var defeat_outcome: Dictionary = session.apply_encounter_result(defeat_result)
	_check(bool(defeat_outcome.get("ok", false)), "attempts preserve: defeat applied")
	_check(int(session.get_encounter_attempts(TRAINING_REF)) == 1, "attempts preserve: attempts=1 after defeat")
	var direct: Dictionary = session.complete_world_encounter(TRAINING_REF)
	_check(bool(direct.get("ok", false)), "attempts preserve: direct complete ok")
	_check(int(session.get_encounter_attempts(TRAINING_REF)) == 1, "attempts preserve: complete_world_encounter keeps attempts=1 (%d)" % session.get_encounter_attempts(TRAINING_REF))
	# record_encounter_attempt не уменьшает счётчик (attempt < prev).
	session.record_encounter_attempt(TRAINING_REF, 1, true)
	_check(int(session.get_encounter_attempts(TRAINING_REF)) == 1, "attempts preserve: max(prev, attempt) holds")

func _test_save_load_persistence() -> void:
	_cleanup()
	var session = _new_session()
	var patrol_result := _result_for(session, PATROL_REF, true)
	var outcome: Dictionary = session.apply_encounter_result(patrol_result)
	_check(bool(outcome.get("ok", false)), "save: patrol victory applied")
	# Поражение во второй встрече (retryable) перед сохранением.
	var defeat_result := _result_for(session, TRAINING_REF, false)
	var defeat_outcome: Dictionary = session.apply_encounter_result(defeat_result)
	_check(bool(defeat_outcome.get("ok", false)), "save: training defeat applied")
	var gold_saved: int = session.gold
	var xp_saved: int = int((session.heroes[3] as Dictionary).get("xp", 0))
	var hero0_mood: int = int(((session.heroes[0] as Dictionary).get("life", {}) as Dictionary).get("state", {}).get("mood", 0))
	var hero0_stress: int = int(((session.heroes[0] as Dictionary).get("life", {}) as Dictionary).get("state", {}).get("stress", 0))
	var saved_ok: bool = session.save_progress()
	_check(saved_ok, "save: save_progress ok")
	var reloaded = GameSession.new(TEST_PATH)
	reloaded.load_or_create()
	_check(reloaded.gold == gold_saved, "save: gold restored")
	_check(reloaded.world_encounter_cleared(PATROL_REF), "save: cleared encounter restored")
	_check(not reloaded.world_encounter_cleared(TRAINING_REF), "save: defeated encounter still not cleared")
	_check((reloaded.get_exploration_state().get("flags", {}) as Dictionary).get("cleared_patrol_corridors", false) == true, "save: victory flag restored")
	_check((reloaded.get_exploration_state().get("encounters_done", []) as Array).has(PATROL_REF), "save: encounters_done restored")
	var saved_patrol: Dictionary = (reloaded.get_exploration_state().get("encounters", {}) as Dictionary).get(PATROL_REF, {})
	_check(bool(saved_patrol.get("cleared", false)) and int(saved_patrol.get("attempts", 0)) == 1, "save: patrol cleared/attempts=1 restored")
	var saved_training: Dictionary = (reloaded.get_exploration_state().get("encounters", {}) as Dictionary).get(TRAINING_REF, {})
	_check(bool(saved_training.get("cleared", true)) == false and bool(saved_training.get("triggered", true)) == false and int(saved_training.get("attempts", 0)) == 1, "save: failed attempt (attempts=1, not cleared) restored")
	_check(int((reloaded.heroes[3] as Dictionary).get("xp", 0)) == xp_saved, "save: hero xp restored")
	_check(int(((reloaded.heroes[0] as Dictionary).get("life", {}) as Dictionary).get("state", {}).get("mood", 0)) == hero0_mood and int(((reloaded.heroes[0] as Dictionary).get("life", {}) as Dictionary).get("state", {}).get("stress", 0)) == hero0_stress, "save: character life state restored")
	# После загрузки побеждённая встреча не награждает повторно.
	var reapply_patrol: Dictionary = reloaded.apply_encounter_result(patrol_result)
	_check(not bool(reapply_patrol.get("ok", true)) and String(reapply_patrol.get("reason", "")) in ["already_applied", "already_cleared"], "save: reapply after load rejected (%s)" % String(reapply_patrol.get("reason", "")))
	_check(reloaded.gold == gold_saved, "save: no duplicate gold after load")
	# После загрузки повторное применение того же результата поражения не дублирует
	# последствия (attempts=1 уже записан персистентно).
	var reloaded_gold: int = reloaded.gold
	var reloaded_stress: int = int(((reloaded.heroes[0] as Dictionary).get("life", {}) as Dictionary).get("state", {}).get("stress", 0))
	var reloaded_defeat: Dictionary = reloaded.apply_encounter_result(defeat_result)
	_check(not bool(reloaded_defeat.get("ok", true)) and String(reloaded_defeat.get("reason", "")) == "already_applied" and bool(reloaded_defeat.get("duplicate", false)), "save: duplicate defeat after load rejected (%s)" % String(reloaded_defeat.get("reason", "")))
	_check(int(((reloaded.heroes[0] as Dictionary).get("life", {}) as Dictionary).get("state", {}).get("stress", 0)) == reloaded_stress and _memory_count(reloaded.heroes[0], "defeat", TRAINING_REF) == 1, "save: duplicate defeat after load adds no stress/memory")
	_check(reloaded.gold == reloaded_gold, "save: duplicate defeat after load adds no gold")
	# После загрузки поражение можно повторить (attempt 2, новый seed).
	var retry_build: Dictionary = reloaded.build_encounter_request(TRAINING_REF, {})
	_check(bool(retry_build.get("ok", false)) and int((retry_build.get("request", {}) as Dictionary).get("attempt", 0)) == 2, "save: retry attempt continues after load (2)")
	var retry_victory := _result_for(reloaded, TRAINING_REF, true)
	var retry_outcome: Dictionary = reloaded.apply_encounter_result(retry_victory)
	_check(bool(retry_outcome.get("ok", false)) and (retry_outcome.get("flags", []) as Array).has("cleared_training_hall"), "save: retry victory after load cleared")

func _test_unknown_and_invalid_inputs() -> void:
	_cleanup()
	var session = _new_session()
	var bad_result: Dictionary = session.apply_encounter_result({"outcome": "victory"})
	_check(not bool(bad_result.get("ok", true)) and String(bad_result.get("reason", "")) in ["invalid_outcome", "missing_encounter_ref"], "invalid: bad result rejected safely (%s)" % String(bad_result.get("reason", "")))
	var bad_outcome: Dictionary = session.apply_encounter_result({"outcome": "weird", "encounter_ref": PATROL_REF})
	_check(not bool(bad_outcome.get("ok", true)) and String(bad_outcome.get("reason", "")) == "invalid_outcome", "invalid: bad outcome rejected")
	var missing_ref: Dictionary = session.apply_encounter_result({"outcome": "victory", "encounter_ref": "floors/floor_001/encounters/ghost"})
	_check(not bool(missing_ref.get("ok", true)) and String(missing_ref.get("reason", "")) == "unknown_encounter", "invalid: unknown encounter rejected (%s)" % String(missing_ref.get("reason", "")))
	var not_dict: Dictionary = session.apply_encounter_result("nope")
	_check(not bool(not_dict.get("ok", true)), "invalid: non-dict rejected")
	var bad_build: Dictionary = session.build_encounter_request("bad/ref")
	_check(not bool(bad_build.get("ok", true)) and String(((bad_build.get("errors", []) as Array)[0] as Dictionary).get("code", "")) == "bad_encounter_ref", "invalid: bad encounter ref request rejected")
	var ghost_build: Dictionary = session.build_encounter_request("floors/floor_001/encounters/ghost")
	_check(not bool(ghost_build.get("ok", true)) and String(((ghost_build.get("errors", []) as Array)[0] as Dictionary).get("code", "")) == "unknown_encounter", "invalid: unknown encounter request rejected")
	var ghost_floor: Dictionary = session.build_encounter_request("floors/ghost_floor/encounters/encounter_x")
	_check(not bool(ghost_floor.get("ok", true)) and String(((ghost_floor.get("errors", []) as Array)[0] as Dictionary).get("code", "")) == "model_unavailable", "invalid: unknown floor request rejected")
	_check(session.gold == 100, "invalid: no state mutation on errors")
