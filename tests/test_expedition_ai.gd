extends SceneTree
## Этап N1: тесты ExpeditionDirector (ExplorationAI) — чистый детерминированный
## домен: навигация/выбор целей, приоритеты, личность/состояние (Character Life),
## объяснимость решений, детерминизм, отказы от приказов, защита от петель,
## одинаковый класс — разные решения.

const Nav = preload("res://scripts/domain/exploration/expedition_navigation.gd")
const ExplorationService = preload("res://scripts/domain/exploration/exploration_service.gd")
const Director = preload("res://scripts/domain/exploration/expedition_director.gd")
const ContentRegistry = preload("res://scripts/infrastructure/content/content_registry.gd")
const FloorContentAdapter = preload("res://scripts/infrastructure/content/floor_content_adapter.gd")

const FIXED_DT := 1.0 / 60.0
const MAX_TEST_TICKS := 20000

var _passed := 0
var _failed := 0

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	_test_explore_all_completes_floor()
	_test_determinism_transcript()
	_test_priorities_change_behavior()
	_test_personality_same_class_differs()
	_test_orders_and_refusals()
	_test_termination_and_no_reinteraction()
	_test_defeat_avoidance_and_skip_trigger()
	print("\nExpedition AI tests: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)

func _check(condition: bool, message: String) -> void:
	if condition:
		_passed += 1
	else:
		_failed += 1
		printerr("FAIL: " + message)

func _load_model(floor_id: String) -> Dictionary:
	var registry = ContentRegistry.new()
	var adapter = FloorContentAdapter.new()
	adapter.register(registry)
	if not registry.load_manifest():
		return {}
	var result: Dictionary = adapter.load_floor(registry, floor_id)
	return result.get("model", {}) if bool(result.get("ok", false)) else {}

func _new_service(model: Dictionary):
	var service = ExplorationService.new()
	service.configure(model.duplicate(true))
	return service

const MAGNUS_LIKE := {"courage": 82, "caution": 35, "curiosity": 40, "duty": 72, "fatigue": 15, "stress": 18, "confidence": 68, "mood": 62}

# --- 1) explore_all: полный автономный проход floor_001 (домен) ---------------------

func _emulate_battle_victory(service, encounter_id: String) -> void:
	service.mark_encounter_cleared(encounter_id)
	match encounter_id:
		"encounter_patrol_corridors": service.set_flag("cleared_patrol_corridors")
		"encounter_training_hall": service.set_flag("cleared_training_hall")
		"encounter_ruin_keeper": service.set_flag("guardian_defeated")

func _run_director_floor(model: Dictionary, priority: String, options_extra: Dictionary = {}, max_ticks: int = MAX_TEST_TICKS):
	var service = _new_service(model)
	var director = Director.new()
	var options := {
		"priority": priority,
		"hero_id": "h001",
		"hero_name": "Магнус",
		"personality": MAGNUS_LIKE,
	}
	for key in options_extra.keys():
		options[key] = options_extra[key]
	director.configure(service, options)
	var encounters_seen: Array = []
	var intents: Array = []
	var interactions: Array = []
	var ticks := 0
	var encounter_at_tick := -1
	while ticks < max_ticks:
		var result: Dictionary = director.tick()
		ticks += 1
		for raw_event in (result.get("events", []) as Array):
			if typeof(raw_event) == TYPE_DICTIONARY and String((raw_event as Dictionary).get("event", "")) == "intent_decided":
				var payload: Dictionary = (raw_event as Dictionary).get("payload", {})
				var decision: Dictionary = payload.get("decision", {})
				var key := "%s:%s" % [String(decision.get("kind", "")), String(decision.get("target_id", ""))]
				if intents.is_empty() or intents[intents.size() - 1] != key:
					intents.append(key)
		var interaction: Dictionary = result.get("interaction", {})
		if not interaction.is_empty():
			interactions.append(String(interaction.get("target_id", "")))
		var step_result: Dictionary = result.get("step_result", {})
		var encounter: Variant = step_result.get("encounter_requested", {})
		if typeof(encounter) == TYPE_DICTIONARY and not (encounter as Dictionary).is_empty():
			var enc_id := String((encounter as Dictionary).get("encounter_id", ""))
			encounters_seen.append(enc_id)
			if encounter_at_tick < 0:
				encounter_at_tick = ticks
			_emulate_battle_victory(service, enc_id)
			director.notify_battle_outcome(enc_id, true)
		if director.current_status() != Director.STATUS_ACTIVE:
			break
	return {
		"service": service, "director": director, "ticks": ticks, "encounters": encounters_seen,
		"intents": intents, "interactions": interactions, "encounter_at_tick": encounter_at_tick,
	}

func _test_explore_all_completes_floor() -> void:
	var model := _load_model("floor_001")
	_check(not model.is_empty(), "explore_all: floor_001 model loads")
	if model.is_empty():
		return
	var run = _run_director_floor(model, "explore_all")
	var service = run["service"]
	var director = run["director"]
	_check(director.current_status() == Director.STATUS_COMPLETED and director.status_reason() == "floor_explored", "explore_all: completed floor_explored (status %s/%s, ticks %d)" % [director.current_status(), director.status_reason(), int(run["ticks"])])
	_check(int(run["ticks"]) < MAX_TEST_TICKS, "explore_all: finished within tick budget (%d)" % int(run["ticks"]))
	var visited: Array = service.visited_rooms()
	for room_id in ["room_entrance_hall", "room_training_hall", "room_ruined_corridors", "room_mechanical_bridge", "room_archive", "room_guardian_hall", "room_secret_vault"]:
		_check(visited.has(room_id), "explore_all: visited %s" % room_id)
	for flag in ["gear_alpha_on", "gear_beta_on", "bridge_extended", "secret_passage_open", "guardian_defeated", "floor_001_completed", "read_archive_note_1", "read_archive_note_4", "read_training_inscription", "found_camp_remains"]:
		_check(service.has_flag(flag), "explore_all: flag %s set" % flag)
	var objects: Dictionary = service.object_states()
	for object_id in ["object_chest_corridors", "object_chest_training", "object_chest_archive", "object_chest_secret_vault", "object_gear_alpha", "object_gear_beta", "object_secret_wall", "object_guardian_seal", "object_archive_note_1", "object_archive_note_2", "object_archive_note_3", "object_archive_note_4"]:
		var persistence_id := "floors/floor_001/objects/%s" % object_id
		_check(objects.has(persistence_id) and int((objects[persistence_id] as Dictionary).get("interactions", 0)) >= 1, "explore_all: used %s" % object_id)
	_check(int(run["encounters"].size()) >= 3, "explore_all: cleared encounters (%s)" % str(run["encounters"]))
	# Детерминизм: повторный прогон даёт ту же последовательность интентов/взаимодействий.
	var run2 = _run_director_floor(model, "explore_all")
	_check(run["intents"] == run2["intents"], "explore_all: deterministic intent sequence (%d vs %d)" % [(run["intents"] as Array).size(), (run2["intents"] as Array).size()])
	_check(run["interactions"] == run2["interactions"], "explore_all: deterministic interaction sequence")
	_check(int(run["ticks"]) == int(run2["ticks"]), "explore_all: deterministic tick count (%d vs %d)" % [int(run["ticks"]), int(run2["ticks"])])

func _test_determinism_transcript() -> void:
	var model := _load_model("floor_001")
	if model.is_empty():
		_check(false, "determinism: model loads")
		return
	var service_a = _new_service(model)
	var service_b = _new_service(model)
	var director_a = Director.new()
	var director_b = Director.new()
	director_a.configure(service_a, {"priority": "explore_all", "hero_id": "h001", "personality": MAGNUS_LIKE})
	director_b.configure(service_b, {"priority": "explore_all", "hero_id": "h001", "personality": MAGNUS_LIKE})
	var same_positions := true
	for i in range(600):
		var ra: Dictionary = director_a.tick()
		var rb: Dictionary = director_b.tick()
		if service_a.position() != service_b.position():
			same_positions = false
			break
		if String(ra.get("decision", {}).get("target_id", "")) != String(rb.get("decision", {}).get("target_id", "")):
			same_positions = false
			break
	_check(same_positions, "determinism: identical state after 600 ticks (position/decision)")
	_check(service_a.current_room_id() == service_b.current_room_id(), "determinism: identical room")

# --- 2) Приоритеты меняют поведение -------------------------------------------------

func _test_priorities_change_behavior() -> void:
	var model := _load_model("floor_001")
	if model.is_empty():
		_check(false, "priorities: model loads")
		return
	var treasure = _run_director_floor(model, "seek_treasure")
	var treasure_service = treasure["service"]
	var treasure_director = treasure["director"]
	_check(treasure_director.current_status() == Director.STATUS_COMPLETED and treasure_director.status_reason() == "treasure_collected", "seek_treasure: completed treasure_collected (status %s/%s)" % [treasure_director.current_status(), treasure_director.status_reason()])
	for object_id in ["object_chest_corridors", "object_chest_training", "object_chest_archive", "object_chest_secret_vault"]:
		_check(treasure_service.object_states().has("floors/floor_001/objects/%s" % object_id), "seek_treasure: opened %s" % object_id)
	var first_chest_index := (treasure["interactions"] as Array).find("object_chest_corridors")
	_check(first_chest_index >= 0, "seek_treasure: opened corridor chest")
	var treasure_interactions: Array = treasure["interactions"] as Array
	var note_before_chest: bool = first_chest_index > 0 and String(treasure_interactions[0]) == "object_camp_remains"
	_check(not note_before_chest, "seek_treasure: skips entrance note before first chest (%s)" % str((treasure["interactions"] as Array).slice(0, mini(3, (treasure["interactions"] as Array).size()))))
	var explore = _run_director_floor(model, "explore_all")
	_check((explore["interactions"] as Array).size() > (treasure["interactions"] as Array).size(), "priorities: explore_all interacts more objects than seek_treasure (%d > %d)" % [(explore["interactions"] as Array).size(), (treasure["interactions"] as Array).size()])

	var goal = _run_director_floor(model, "reach_goal")
	var goal_director = goal["director"]
	var goal_service = goal["service"]
	_check(goal_director.current_status() == Director.STATUS_COMPLETED and goal_director.status_reason() == "goal_reached", "reach_goal: completed goal_reached (status %s/%s)" % [goal_director.current_status(), goal_director.status_reason()])
	_check((goal_service.visited_rooms() as Array).has("room_guardian_hall"), "reach_goal: reached guardian hall")
	_check(goal_service.has_flag("bridge_extended") and goal_service.has_flag("floor_001_completed"), "reach_goal: solved bridge + completed floor")
	_check(not (goal_service.flags() as Dictionary).has("read_archive_note_1"), "reach_goal: skipped archive note (not needed for goal)")
	_check(int(goal["ticks"]) < int(explore["ticks"]), "reach_goal: faster than explore_all (%d < %d ticks)" % [int(goal["ticks"]), int(explore["ticks"])])

	# Отступление: из входного зала (приоритет retreat) уходит к выходу в лагерь.
	var retreat_service = _new_service(model)
	var retreat_director = Director.new()
	retreat_director.configure(retreat_service, {"priority": "retreat", "hero_id": "h001", "personality": MAGNUS_LIKE})
	var retreat_exit := {}
	for i in range(1200):
		var r: Dictionary = retreat_director.tick()
		var step: Dictionary = r.get("step_result", {})
		if typeof(step.get("transition", null)) == TYPE_DICTIONARY and bool((step.get("transition") as Dictionary).get("ok", false)) and bool((step.get("transition") as Dictionary).get("requires_load", false)):
			retreat_exit = step.get("transition", {})
			break
	_check(not retreat_exit.is_empty() and String(retreat_exit.get("to_ref", "")) == "floors/camp_foothold", "retreat: reached camp exit (%s)" % str(retreat_exit))
	_check(retreat_director.current_status() == Director.STATUS_WITHDRAWN and retreat_director.status_reason() == "reached_exit", "retreat: status withdrawn/reached_exit (%s/%s)" % [retreat_director.current_status(), retreat_director.status_reason()])
	# Отступление из дальней комнаты: сначала возврат к выходу, затем уход с этажа.
	var retreat_far_service = _new_service(model)
	retreat_far_service.enter_room("room_archive", "spawn_from_guardian")
	var retreat_far = Director.new()
	retreat_far.configure(retreat_far_service, {"priority": "retreat", "hero_id": "h001", "personality": MAGNUS_LIKE})
	var withdrawn := false
	for i in range(3000):
		var r2: Dictionary = retreat_far.tick()
		var step2: Dictionary = r2.get("step_result", {})
		if typeof(step2.get("transition", null)) == TYPE_DICTIONARY and bool((step2.get("transition") as Dictionary).get("ok", false)) and bool((step2.get("transition") as Dictionary).get("requires_load", false)):
			withdrawn = true
			break
	_check(withdrawn and retreat_far.current_status() == Director.STATUS_WITHDRAWN, "retreat: returns from archive to camp exit (status %s)" % retreat_far.current_status())

	# avoid_combat: не входит в зону неочищенной встречи (учебный зал, триггер не пройден).
	var avoid_service = _new_service(model)
	avoid_service.enter_room("room_training_hall", "spawn_from_corridors")
	var avoid_director = Director.new()
	avoid_director.configure(avoid_service, {"priority": "avoid_combat", "hero_id": "h001", "personality": MAGNUS_LIKE})
	var avoid_encounter := false
	var avoid_interactions := 0
	var avoid_ticks := 0
	for i in range(1500):
		var r3: Dictionary = avoid_director.tick()
		avoid_ticks += 1
		var step3: Dictionary = r3.get("step_result", {})
		var enc3: Variant = step3.get("encounter_requested", {})
		if typeof(enc3) == TYPE_DICTIONARY and not (enc3 as Dictionary).is_empty():
			avoid_encounter = true
		if not (r3.get("interaction", {}) as Dictionary).is_empty():
			avoid_interactions += 1
		if avoid_director.current_status() != Director.STATUS_ACTIVE:
			break
	_check(not avoid_encounter, "avoid_combat: no encounter trigger reached")
	_check(not avoid_service.encounter_states().has("encounter_training_hall") or not bool((avoid_service.encounter_states().get("encounter_training_hall", {}) as Dictionary).get("cleared", false)), "avoid_combat: training encounter stays uncleared")
	_check(avoid_interactions > 0, "avoid_combat: still interacts with safe objects (%d in %d ticks, status %s/%s)" % [avoid_interactions, avoid_ticks, avoid_director.current_status(), avoid_director.status_reason()])
	_check(avoid_service.has_flag("trap_training_disarmed"), "avoid_combat: trap inside its own trigger zone is still disarmed (flags %s)" % str(avoid_service.flags().keys()))
	# Приоритет можно менять на лету.
	_check(avoid_director.set_priority("explore_all"), "priorities: set_priority accepted")
	_check(avoid_director.priority == "explore_all", "priorities: priority changed")
	_check(not avoid_director.set_priority("unknown_mode") and avoid_director.priority == "explore_all", "priorities: unknown priority rejected")
	var cycled: String = avoid_director.cycle_priority()
	_check(cycled == "seek_treasure", "priorities: cycle explore_all -> seek_treasure (%s)" % cycled)
	_check(avoid_director.priority == "seek_treasure", "priorities: priority field updated after cycle (%s)" % avoid_director.priority)

# --- 3) Одинаковый класс/роль, разная личность — разные решения ---------------------

func _make_synthetic_model(objects: Array) -> Dictionary:
	var room := {
		"id": "room_test",
		"ref": "floors/floor_test/rooms/room_test",
		"title": "Тестовая комната",
		"bounds_px": Rect2(0.0, 0.0, 320.0, 240.0),
		"solids": [],
		"spawns": {"start": Vector2(96.0, 120.0)},
		"objects": objects,
		"npcs": [],
		"exits": [],
		"triggers": [],
	}
	return {
		"floor_id": "floor_test",
		"location_ref": "floors/floor_test",
		"entry": {"room_id": "room_test", "spawn_id": "start"},
		"rooms": {"room_test": room},
		"room_order": ["room_test"],
	}

func _synthetic_object(id: String, object_type: String, action: String, position: Vector2, flags: Array, reward_ref: String = "", save_point: bool = false) -> Dictionary:
	return {
		"kind": "object",
		"id": id,
		"ref": "floors/floor_test/objects/%s" % id,
		"type": object_type,
		"name": "Объект %s" % id,
		"persistence_id": "floors/floor_test/objects/%s" % id,
		"position": position,
		"interaction": {
			"prompt": "Действие",
			"action": action,
			"requires_flags": [],
			"grants_flags": flags,
			"reward_ref": reward_ref,
			"save_point": save_point,
			"lines": ["Строка"],
			"repeat_lines": [],
			"starts_encounter_ref": "",
			"opens_room_ref": "",
			"travel_to": "",
		},
	}

func _first_decision(model: Dictionary, personality: Dictionary, priority: String = "explore_all") -> Dictionary:
	var service = _new_service(model)
	var director = Director.new()
	director.configure(service, {"priority": priority, "hero_id": "class_warrior", "hero_name": "Герой", "personality": personality})
	director.tick()
	return director.current_decision()

func _test_personality_same_class_differs() -> void:
	# Сценарий 1: записка vs сундук (любопытство против осторожности).
	var model1 := _make_synthetic_model([
		_synthetic_object("note_a", "note", "read", Vector2(176.0, 64.0), ["flag_note"]),
		_synthetic_object("chest_a", "chest", "open", Vector2(240.0, 176.0), ["flag_chest"], "floors/floor_test/rewards/chest_a"),
	])
	var curious := {"courage": 50, "caution": 40, "curiosity": 90, "duty": 50, "confidence": 60, "fatigue": 10, "stress": 15}
	var cautious := {"courage": 50, "caution": 90, "curiosity": 30, "duty": 50, "confidence": 40, "fatigue": 20, "stress": 15}
	var decision_curious := _first_decision(model1, curious)
	var decision_cautious := _first_decision(model1, cautious)
	_check(String(decision_curious.get("target_id", "")) == "note_a", "personality 1: curious hero chooses note (%s)" % String(decision_curious.get("target_id", "")))
	_check(String(decision_cautious.get("target_id", "")) == "chest_a", "personality 1: cautious hero chooses chest (%s)" % String(decision_cautious.get("target_id", "")))
	_check(String(decision_curious.get("target_id", "")) != String(decision_cautious.get("target_id", "")), "personality 1: same class -> different decisions")
	_check(String(decision_curious.get("reason", "")) == "curiosity", "personality 1: reason curiosity (%s)" % String(decision_curious.get("reason", "")))
	_check(not String(decision_curious.get("explanation", "")).is_empty() and typeof(decision_curious.get("scores", null)) == TYPE_DICTIONARY, "personality 1: decision explainable (explanation/scores)")
	# Сценарий 2: ловушка vs сундук (осторожность/долг против уверенной смелости).
	var model2 := _make_synthetic_model([
		_synthetic_object("trap_a", "trap", "toggle", Vector2(176.0, 184.0), ["trap_off"]),
		_synthetic_object("chest_b", "chest", "open", Vector2(240.0, 88.0), ["flag_chest_b"], "floors/floor_test/rewards/chest_b"),
	])
	var careful := {"courage": 50, "caution": 85, "curiosity": 40, "duty": 50, "confidence": 45, "fatigue": 10, "stress": 15}
	var bold := {"courage": 80, "caution": 20, "curiosity": 40, "duty": 50, "confidence": 70, "fatigue": 10, "stress": 15}
	var decision_careful := _first_decision(model2, careful)
	var decision_bold := _first_decision(model2, bold)
	_check(String(decision_careful.get("target_id", "")) == "trap_a", "personality 2: careful hero disarms trap (%s)" % String(decision_careful.get("target_id", "")))
	_check(String(decision_bold.get("target_id", "")) == "chest_b", "personality 2: bold hero opens chest (%s)" % String(decision_bold.get("target_id", "")))
	_check(String(decision_careful.get("target_id", "")) != String(decision_bold.get("target_id", "")), "personality 2: same class -> different decisions")
	_check(String(decision_careful.get("reason", "")) == "caution", "personality 2: reason caution (%s)" % String(decision_careful.get("reason", "")))
	# Сценарий 3: печать цели vs кристалл отдыха (усталость/осторожность против смелости/долга).
	var model3 := _make_synthetic_model([
		_synthetic_object("object_save_crystal", "interactable", "rest", Vector2(96.0, 64.0), ["used_save"], "", true),
		_synthetic_object("object_guardian_seal", "mechanism", "activate", Vector2(240.0, 176.0), ["floor_test_completed"], "floors/floor_test/rewards/seal"),
	])
	var tired_careful := {"courage": 30, "caution": 80, "curiosity": 50, "duty": 50, "confidence": 50, "fatigue": 70, "stress": 40}
	var brave_dutiful := {"courage": 90, "caution": 20, "curiosity": 50, "duty": 80, "confidence": 70, "fatigue": 10, "stress": 10}
	var decision_tired := _first_decision(model3, tired_careful)
	var decision_brave := _first_decision(model3, brave_dutiful)
	_check(String(decision_tired.get("target_id", "")) == "object_save_crystal", "personality 3: tired careful hero chooses rest (%s)" % String(decision_tired.get("target_id", "")))
	_check(String(decision_brave.get("target_id", "")) == "object_guardian_seal", "personality 3: brave dutiful hero chooses goal seal (%s)" % String(decision_brave.get("target_id", "")))
	_check(String(decision_tired.get("target_id", "")) != String(decision_brave.get("target_id", "")), "personality 3: same class -> different decisions")
	# Извлечение профиля из Character Life (traits/values/state).
	var life := {
		"personality": {"traits": {"courage": 82, "caution": 35, "curiosity": 40, "pride": 58, "patience": 45, "empathy": 55, "discipline": 68, "ambition": 60, "independence": 50}, "values": {"loyalty": 78, "justice": 65, "duty": 72, "freedom": 40, "glory": 60, "security": 45, "mutual_aid": 60}},
		"state": {"mood": 62, "stress": 18, "fatigue": 15, "confidence": 68},
	}
	var profile: Dictionary = Director.personality_from_life(life)
	_check(is_equal_approx(float(profile.get("courage", 0.0)), 82.0) and is_equal_approx(float(profile.get("caution", 0.0)), 35.0) and is_equal_approx(float(profile.get("duty", 0.0)), 72.0) and is_equal_approx(float(profile.get("curiosity", 0.0)), 40.0), "personality: extracted traits/values from life")
	_check(is_equal_approx(float(profile.get("fatigue", 0.0)), 15.0) and is_equal_approx(float(profile.get("confidence", 0.0)), 68.0), "personality: extracted state from life")
	var fallback_profile: Dictionary = Director.personality_from_life(null)
	_check(is_equal_approx(float(fallback_profile.get("courage", 0.0)), 50.0), "personality: null life -> defaults")

# --- 4) Приказы и объяснимые отказы -------------------------------------------------

func _test_orders_and_refusals() -> void:
	var model := _make_synthetic_model([
		_synthetic_object("trap_a", "trap", "toggle", Vector2(176.0, 184.0), ["trap_off"]),
		_synthetic_object("chest_b", "chest", "open", Vector2(240.0, 88.0), ["flag_chest_b"], "floors/floor_test/rewards/chest_b"),
	])
	var service = _new_service(model)
	var director = Director.new()
	var magnus := {"courage": 82, "caution": 35, "curiosity": 40, "duty": 60, "fatigue": 15, "stress": 18, "confidence": 68}
	director.configure(service, {"hero_id": "h001", "hero_name": "Магнус", "personality": magnus})
	# До приказа — сундук.
	director.tick()
	_check(String(director.current_decision().get("target_id", "")) == "chest_b", "orders: before order chooses chest (%s)" % String(director.current_decision().get("target_id", "")))
	var disarm: Dictionary = director.issue_order("disarm_traps")
	_check(bool(disarm.get("ok", false)) and bool(disarm.get("accepted", false)) and String(disarm.get("reason", "")) == "accepted", "orders: Magnus accepts disarm_traps (%s)" % str(disarm))
	_check(not String(disarm.get("explanation", "")).is_empty(), "orders: acceptance explainable")
	director.tick()
	_check(String(director.current_decision().get("target_id", "")) == "trap_a", "orders: accepted disarm_traps changes decision to trap (%s)" % String(director.current_decision().get("target_id", "")))
	_check(String(director.current_decision().get("reason", "")) == "order_disarm_traps", "orders: decision reason mentions order (%s)" % String(director.current_decision().get("reason", "")))
	var magnus_engage: Dictionary = director.issue_order("engage_encounter")
	_check(bool(magnus_engage.get("accepted", false)), "orders: Magnus accepts engage_encounter")
	# Новый приказ сбрасывает буст предыдущего: без объектов-встреч снова сундук.
	director.tick()
	_check(String(director.current_decision().get("target_id", "")) == "chest_b", "orders: engage_encounter resets disarm_traps boost (%s)" % String(director.current_decision().get("target_id", "")))
	# Эффект engage_encounter: бустит объект-встречу (starts_encounter_ref), а не печать.
	var encounter_model := _make_synthetic_model([
		_synthetic_object("chest_enc", "chest", "open", Vector2(240.0, 88.0), ["flag_chest_enc"], "floors/floor_test/rewards/chest_enc"),
		_synthetic_object("object_meet", "interactable", "inspect", Vector2(176.0, 184.0), ["flag_meet"]),
	])
	((encounter_model["rooms"] as Dictionary)["room_test"] as Dictionary)["objects"][1]["interaction"]["starts_encounter_ref"] = "floors/floor_test/encounters/enc_test"
	var encounter_service = _new_service(encounter_model)
	var encounter_director = Director.new()
	encounter_director.configure(encounter_service, {"hero_id": "h001", "personality": magnus})
	encounter_director.tick()
	_check(String(encounter_director.current_decision().get("target_id", "")) == "chest_enc", "orders: before engage picks chest over encounter object (%s)" % String(encounter_director.current_decision().get("target_id", "")))
	var engage_order: Dictionary = encounter_director.issue_order("engage_encounter")
	_check(bool(engage_order.get("accepted", false)), "orders: engage_encounter accepted for encounter room")
	encounter_director.tick()
	_check(String(encounter_director.current_decision().get("target_id", "")) == "object_meet", "orders: engage_encounter boosts encounter object (%s)" % String(encounter_director.current_decision().get("target_id", "")))
	_check(String(encounter_director.current_decision().get("reason", "")) == "order_engage", "orders: engage decision reason order_engage (%s)" % String(encounter_director.current_decision().get("reason", "")))
	# Отказ 1: боязливый и осторожный герой отказывается идти в бой (объяснимо).
	var timid_service = _new_service(model)
	var timid = Director.new()
	timid.configure(timid_service, {"hero_id": "h_test_timid", "personality": {"courage": 20, "caution": 80, "duty": 40, "fatigue": 10}})
	var timid_engage: Dictionary = timid.issue_order("engage_encounter")
	_check(not bool(timid_engage.get("ok", true)) and not bool(timid_engage.get("accepted", true)), "orders: timid hero refuses engage_encounter")
	_check(String(timid_engage.get("reason", "")) == "afraid" and String(timid_engage.get("explanation", "")).contains("смелость"), "orders: refusal reason/explanation (afraid, %s)" % str(timid_engage))
	var refused_events: Array = []
	for raw_event in timid.drain_events():
		if typeof(raw_event) == TYPE_DICTIONARY and String((raw_event as Dictionary).get("event", "")) == "order_refused":
			refused_events.append((raw_event as Dictionary).get("payload", {}))
	_check(refused_events.size() == 1 and String((refused_events[0] as Dictionary).get("reason", "")) == "afraid", "orders: order_refused event emitted")
	# Отказ 2: измотанный герой отказывается от боя (усталость).
	var tired_service = _new_service(model)
	var tired = Director.new()
	tired.configure(tired_service, {"hero_id": "h_test_tired", "personality": {"courage": 80, "caution": 30, "duty": 70, "fatigue": 92}})
	var tired_engage: Dictionary = tired.issue_order("engage_encounter")
	_check(not bool(tired_engage.get("accepted", true)) and String(tired_engage.get("reason", "")) == "exhausted", "orders: exhausted hero refuses engage_encounter (%s)" % str(tired_engage))
	# Отказ 3: беспечный герой отказывается обезвреживать ловушки (характер).
	var reckless_service = _new_service(model)
	var reckless = Director.new()
	reckless.configure(reckless_service, {"hero_id": "h_test_reckless", "personality": {"courage": 85, "caution": 15, "duty": 30, "fatigue": 10}})
	var reckless_disarm: Dictionary = reckless.issue_order("disarm_traps")
	_check(not bool(reckless_disarm.get("accepted", true)) and String(reckless_disarm.get("reason", "")) == "not_worth_it", "orders: reckless hero refuses disarm_traps (%s)" % str(reckless_disarm))
	_check(String(reckless_disarm.get("explanation", "")).contains("осторожность"), "orders: disarm refusal explainable")
	# Неизвестный приказ.
	var unknown: Dictionary = reckless.issue_order("dance")
	_check(not bool(unknown.get("accepted", true)) and String(unknown.get("reason", "")) == "unknown_order", "orders: unknown order rejected")

# --- 5) Гарантированное завершение, без повторного использования объектов -----------

func _test_termination_and_no_reinteraction() -> void:
	var model := _make_synthetic_model([
		_synthetic_object("chest_only", "chest", "open", Vector2(176.0, 120.0), ["opened_chest"], "floors/floor_test/rewards/chest_only"),
	])
	var service = _new_service(model)
	var director = Director.new()
	director.configure(service, {"hero_id": "h001", "personality": MAGNUS_LIKE})
	var interacted := false
	var ticks := 0
	for i in range(2000):
		var r: Dictionary = director.tick()
		ticks += 1
		if not (r.get("interaction", {}) as Dictionary).is_empty():
			interacted = true
		if director.current_status() != Director.STATUS_ACTIVE:
			break
	_check(interacted, "termination: chest interacted")
	_check(director.current_status() == Director.STATUS_COMPLETED and director.status_reason() == "floor_explored", "termination: empty room after chest -> completed floor_explored (%s/%s)" % [director.current_status(), director.status_reason()])
	var chest_state: Dictionary = service.object_states().get("floors/floor_test/objects/chest_only", {})
	_check(int(chest_state.get("interactions", 0)) == 1, "termination: chest interacted exactly once (%s)" % str(chest_state))
	var events_after: Array = []
	for i in range(30):
		var r2: Dictionary = director.tick()
		events_after.append_array(r2.get("events", []))
	var after_state: Dictionary = service.object_states().get("floors/floor_test/objects/chest_only", {})
	_check(int(after_state.get("interactions", 0)) == 1, "termination: completed director does not re-interact")
	_check(director.tick().get("status", "") == Director.STATUS_COMPLETED, "termination: completed status stable")

	# Заблокированная цель (нужен недоступный флаг) -> blocked awaiting_flags, без зависания.
	var locked_object := _synthetic_object("seal_locked", "mechanism", "activate", Vector2(200.0, 120.0), ["done_flag"])
	(locked_object["interaction"] as Dictionary)["requires_flags"] = ["missing_flag"]
	var locked_model := _make_synthetic_model([locked_object])
	var locked_service = _new_service(locked_model)
	var locked_director = Director.new()
	locked_director.configure(locked_service, {"hero_id": "h001", "personality": MAGNUS_LIKE})
	locked_director.tick()
	_check(locked_director.current_status() == Director.STATUS_BLOCKED and locked_director.status_reason() == "awaiting_flags:missing_flag", "termination: locked object -> blocked awaiting_flags (%s/%s)" % [locked_director.current_status(), locked_director.status_reason()])
	_check(not bool(locked_director.tick().get("ok", true)), "termination: blocked director stops ticking")
	# Лимит тактов.
	var far_model := _make_synthetic_model([
		_synthetic_object("chest_far", "chest", "open", Vector2(296.0, 216.0), ["opened_far"], "floors/floor_test/rewards/far"),
	])
	var far_service = _new_service(far_model)
	var far_director = Director.new()
	far_director.configure(far_service, {"hero_id": "h001", "personality": MAGNUS_LIKE, "max_ticks": 5})
	for i in range(10):
		far_director.tick()
		if far_director.current_status() != Director.STATUS_ACTIVE:
			break
	_check(far_director.current_status() == Director.STATUS_BLOCKED and far_director.status_reason() == "tick_limit", "termination: max_ticks -> blocked tick_limit (%s/%s)" % [far_director.current_status(), far_director.status_reason()])
	# events/intent_decided: структура и объяснимость.
	var explain_service = _new_service(model)
	var explain_director = Director.new()
	explain_director.configure(explain_service, {"hero_id": "h001", "hero_name": "Магнус", "personality": MAGNUS_LIKE})
	var explain_tick: Dictionary = explain_director.tick()
	var intent_events: Array = []
	for raw_event in (explain_tick.get("events", []) as Array):
		if typeof(raw_event) == TYPE_DICTIONARY and String((raw_event as Dictionary).get("event", "")) == "intent_decided":
			intent_events.append(raw_event)
	_check(intent_events.size() == 1, "events: intent_decided emitted on decision (%d)" % intent_events.size())
	if intent_events.size() == 1:
		var payload: Dictionary = (intent_events[0] as Dictionary).get("payload", {})
		var decision: Dictionary = payload.get("decision", {})
		_check(String(decision.get("reason", "")) != "" and String(decision.get("explanation", "")) != "" and typeof(decision.get("scores", null)) == TYPE_DICTIONARY, "events: intent_decided carries reason/explanation/scores")
		_check(String(payload.get("summary", "")) != "" and String(payload.get("hero_id", "")) == "h001", "events: intent_decided carries summary/hero")
		var factors: Variant = decision.get("score_factors", null)
		_check(typeof(factors) == TYPE_DICTIONARY and (factors as Dictionary).has("base"), "events: decision keeps score factors (%s)" % str(factors))
		var score_map: Dictionary = decision.get("scores", {})
		_check(score_map.has(String(decision.get("key", ""))), "events: scores maps candidate key to total score")
	_check(not explain_director.decision_summary().is_empty(), "events: decision_summary non-empty (%s)" % explain_director.decision_summary())


# --- 6) Поражение не вызывает автоповтор встречи; skip_if_flags-триггер не выбирается --

func _test_defeat_avoidance_and_skip_trigger() -> void:
	var model := _load_model('floor_001')
	_check(not model.is_empty(), 'defeat: floor_001 model loads')
	if not model.is_empty():
		var service = _new_service(model)
		service.enter_room('room_training_hall', 'spawn_from_corridors')
		var director = Director.new()
		director.configure(service, {'priority': 'explore_all', 'hero_id': 'h001', 'personality': MAGNUS_LIKE})
		director.notify_battle_outcome('encounter_training_hall', false)
		var encounter_again := false
		var interactions := 0
		var ticks := 0
		for i in range(5000):
			var r: Dictionary = director.tick()
			ticks += 1
			var step: Dictionary = r.get('step_result', {})
			var enc: Variant = step.get('encounter_requested', {})
			if typeof(enc) == TYPE_DICTIONARY and not (enc as Dictionary).is_empty():
				# Другие встречи (патруль/хранитель) допустимы; проваленная
				# encounter_training_hall не должна запускаться снова.
				if String((enc as Dictionary).get('encounter_id', '')) == 'encounter_training_hall':
					encounter_again = true
					break
			if not (r.get('interaction', {}) as Dictionary).is_empty():
				interactions += 1
			if director.current_status() != Director.STATUS_ACTIVE:
				break
		_check(not encounter_again, 'defeat: failed encounter is not retriggered by walking (%d ticks)' % ticks)
		_check(not service.trigger_states().has('trigger_training_encounter'), 'defeat: failed encounter trigger not fired again')
		_check(director.current_status() != Director.STATUS_ACTIVE, 'defeat: director finishes in non-active status (%s/%s)' % [director.current_status(), director.status_reason()])
		_check(interactions >= 1, 'defeat: AI still interacts with safe objects around failed zone (%d)' % interactions)
	# skip_if_flags: триггер встречи пропускается, ИИ не зацикливается.
	var room := {
		'id': 'room_skip', 'ref': 'floors/floor_test/rooms/room_skip', 'title': 'Skip',
		'bounds_px': Rect2(0.0, 0.0, 320.0, 240.0), 'solids': [],
		'spawns': {'start': Vector2(96.0, 120.0)},
		'objects': [_synthetic_object('chest_skip', 'chest', 'open', Vector2(200.0, 120.0), ['flag_chest_skip'], 'floors/floor_test/rewards/chest_skip')],
		'npcs': [],
		'exits': [],
		'triggers': [{'id': 'trigger_skip', 'kind': 'encounter', 'rect': Rect2(120.0, 80.0, 80.0, 80.0), 'ref': 'floors/floor_test/encounters/enc_skip', 'once': true, 'skip_if_flags': ['skip_flag'], 'grants_flags': [], 'message': ''}],
	}
	var skip_model := {'floor_id': 'floor_test', 'location_ref': 'floors/floor_test', 'entry': {'room_id': 'room_skip', 'spawn_id': 'start'}, 'rooms': {'room_skip': room}, 'room_order': ['room_skip']}
	var skip_service = _new_service(skip_model)
	skip_service.set_flag('skip_flag')
	var skip_director = Director.new()
	skip_director.configure(skip_service, {'priority': 'explore_all', 'hero_id': 'h001', 'personality': MAGNUS_LIKE})
	var skip_encounter := false
	var skip_ticks := 0
	for i in range(2000):
		var r2: Dictionary = skip_director.tick()
		skip_ticks += 1
		var enc2: Variant = (r2.get('step_result', {}) as Dictionary).get('encounter_requested', {})
		if typeof(enc2) == TYPE_DICTIONARY and not (enc2 as Dictionary).is_empty():
			skip_encounter = true
		if skip_director.current_status() != Director.STATUS_ACTIVE:
			break
	_check(not skip_encounter, 'skip_if_flags: skipped trigger never fires')
	_check(skip_director.current_status() == Director.STATUS_COMPLETED and skip_director.status_reason() == 'floor_explored', 'skip_if_flags: completes without hanging (%s/%s, ticks %d)' % [skip_director.current_status(), skip_director.status_reason(), skip_ticks])
	_check(skip_service.has_flag('opened_chest_skip') or skip_service.object_states().has('floors/floor_test/objects/chest_skip'), 'skip_if_flags: chest interacted')
