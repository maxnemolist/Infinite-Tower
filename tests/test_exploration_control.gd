extends SceneTree
## Этап 2A: доменный слой Exploration (scripts/domain/exploration/).
## 1000 шагов → эталонная позиция, детерминизм, коллизии/скольжение, границы,
## камера в пределах комнаты, переходы между комнатами, взаимодействия
## (объекты/NPC/флаги/повторы), контракты MoveIntent/InteractionResult/TransitionResult.

const ContentRegistry = preload("res://scripts/infrastructure/content/content_registry.gd")
const FloorContentAdapter = preload("res://scripts/infrastructure/content/floor_content_adapter.gd")
const ExplorationService = preload("res://scripts/domain/exploration/exploration_service.gd")
const ExplorationContracts = preload("res://scripts/domain/exploration/exploration_contracts.gd")

const STEP_DT := 1.0 / 60.0
const EXPECTED_1000_POSITION := Vector2(182.0, 348.2756)

var _passed := 0
var _failed := 0
var _model: Dictionary = {}

func _init() -> void:
	_model = _load_model()
	_test_contracts()
	_test_reference_1000_steps()
	_test_determinism()
	_test_collision_stop_and_slide()
	_test_bounds()
	_test_camera()
	_test_transitions()
	_test_blocked_exit_requires_flags()
	_test_interaction_camp_objects()
	_test_interaction_npc_and_gate()
	_test_interaction_requires_flags()
	_test_interaction_priority()
	_test_use_exit_and_snapshot()
	_test_restore_position_validation()
	_test_restore_updates_room_state()
	_test_boundaries()
	print("\nExploration control tests: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)

func _check(condition: bool, message: String) -> void:
	if condition:
		_passed += 1
	else:
		_failed += 1
		printerr("FAIL: " + message)

func _load_model() -> Dictionary:
	var registry = ContentRegistry.new()
	var adapter = FloorContentAdapter.new()
	adapter.register(registry)
	if not registry.load_manifest():
		printerr("FAIL: manifest load failed")
		return {}
	var result: Dictionary = adapter.load_floor(registry, "camp_foothold")
	if not bool(result.get("ok", false)):
		printerr("FAIL: floor load failed: %s" % str(result.get("errors", [])))
		return {}
	return result.get("model", {})

func _new_service():
	var service = ExplorationService.new()
	service.configure(_model.duplicate(true))
	return service

func _run_reference_scenario(service) -> void:
	for i in range(1000):
		var dx := 0.0
		var dy := 0.0
		if i < 300:
			dx = 1.0
		elif i < 600:
			dy = -1.0
		elif i < 800:
			dx = -1.0
			dy = 1.0
		else:
			dx = -1.0
		service.step({"dx": dx, "dy": dy, "dt": STEP_DT})

# --- Контракты ------------------------------------------------------------------------

func _test_contracts() -> void:
	var intent: Dictionary = ExplorationContracts.move_intent(1.0, -1.0, 0.5)
	_check(intent.has("dx") and intent.has("dy") and intent.has("dt"), "contracts: MoveIntent keys")
	_check(is_equal_approx(float(intent["dx"]), 1.0) and is_equal_approx(float(intent["dt"]), 0.5), "contracts: MoveIntent values")
	var bad_intent: Dictionary = ExplorationContracts.move_intent(NAN, 1.0, -5.0)
	_check(bad_intent["dx"] == 0.0 and bad_intent["dt"] == 0.0, "contracts: MoveIntent sanitizes NaN/negative dt")
	var fail_result: Dictionary = ExplorationContracts.interaction_result(false, "nothing_in_range")
	for key in ["ok", "reason", "action", "grants", "opens_room_ref", "starts_dialogue_ref", "starts_encounter_ref", "events"]:
		_check(fail_result.has(key), "contracts: InteractionResult key %s" % key)
	_check(fail_result["ok"] == false and fail_result["reason"] == "nothing_in_range" and fail_result["opens_room_ref"] == null, "contracts: InteractionResult failure shape")
	var ok_result: Dictionary = ExplorationContracts.interaction_result(true, "", {"action": "talk", "events": [{"type": "npc_talked"}]})
	_check(ok_result["ok"] == true and ok_result["action"] == "talk" and (ok_result["events"] as Array).size() == 1, "contracts: InteractionResult fields merged")
	var trans: Dictionary = ExplorationContracts.transition_result(true, {"to_ref": "floors/x/rooms/y", "spawn_id": "s", "requires_load": true})
	for key in ["ok", "to_ref", "spawn_id", "requires_load", "reason"]:
		_check(trans.has(key), "contracts: TransitionResult key %s" % key)
	_check(trans["requires_load"] == true and trans["to_ref"] == "floors/x/rooms/y", "contracts: TransitionResult values")
	var state: Dictionary = ExplorationContracts.location_state("floors/x", "floors/x/rooms/y", {"y": {"visited": true}}, {"f": true}, {"room": true})
	for key in ["location_ref", "current_room_ref", "room_states", "flags", "discovered"]:
		_check(state.has(key), "contracts: LocationState key %s" % key)
	_check(ExplorationContracts.normalize_facing("LEFT") == "down" and ExplorationContracts.normalize_facing("left") == "left", "contracts: facing normalization")

# --- 1000 шагов и детерминизм -----------------------------------------------------------

func _test_reference_1000_steps() -> void:
	var service = _new_service()
	_check(service.position() == Vector2(368, 400), "reference: spawn at (368,400)")
	_check(service.current_room_id() == "room_camp_center" and service.current_room_ref() == "floors/camp_foothold/rooms/room_camp_center", "reference: initial room")
	var checkpoints := {}
	for i in range(1000):
		var dx := 0.0
		var dy := 0.0
		if i < 300:
			dx = 1.0
		elif i < 600:
			dy = -1.0
		elif i < 800:
			dx = -1.0
			dy = 1.0
		else:
			dx = -1.0
		service.step({"dx": dx, "dy": dy, "dt": STEP_DT})
		if i == 299 or i == 599 or i == 799:
			checkpoints[i] = service.position()
	_check((checkpoints[299] as Vector2).distance_to(Vector2(618.0, 400.0)) < 0.01, "reference: step 300 stops at tree collider (618,400) got %s" % str(checkpoints[299]))
	_check((checkpoints[599] as Vector2).distance_to(Vector2(618.0, 122.0)) < 0.01, "reference: step 600 stops below tree canopy collider (618,122) got %s" % str(checkpoints[599]))
	_check((checkpoints[799] as Vector2).distance_to(Vector2(404.5408, 348.2756)) < 0.01, "reference: step 800 after slide (404.5408,348.2756) got %s" % str(checkpoints[799]))
	_check(service.position().distance_to(EXPECTED_1000_POSITION) < 0.01, "reference: 1000 steps -> expected (182,348.2756), got %s" % str(service.position()))
	_check(service.position() == EXPECTED_1000_POSITION or service.position().distance_to(EXPECTED_1000_POSITION) < 0.001, "reference: stable expected position")
	_check(service.current_room_id() == "room_camp_center", "reference: stayed in camp center")
	_check(service.facing() == "left", "reference: facing left after left movement (got %s)" % service.facing())
	_check(service.visited_rooms() == ["room_camp_center"], "reference: visited rooms")
	_check(service.snapshot_state().get("position", {}).get("x", 0.0) > 181.9, "reference: snapshot position close")

func _test_determinism() -> void:
	var first = _new_service()
	var second = _new_service()
	_run_reference_scenario(first)
	_run_reference_scenario(second)
	_check(first.position() == second.position(), "determinism: identical final positions")
	_check(first.facing() == second.facing(), "determinism: identical facing")
	_check(first.snapshot_state() == second.snapshot_state(), "determinism: identical snapshot state")
	_check(first.position() == EXPECTED_1000_POSITION or first.position().distance_to(EXPECTED_1000_POSITION) < 0.001, "determinism: reference pin")
	# Одинаковый шаг даёт одинаковый результат; NaN/нулевой dt не двигают игрока.
	var third = _new_service()
	var before: Vector2 = third.position()
	var zero_step: Dictionary = third.step({"dx": 1.0, "dy": 0.0, "dt": 0.0})
	_check(third.position() == before and bool(zero_step.get("moved", true)) == false, "determinism: dt=0 does not move")
	third.step({"dx": NAN, "dy": NAN, "dt": 0.1})
	_check(third.position() == before, "determinism: non-finite input ignored")
	# Диагональ нормализуется: |v| <= 1 → скорость не выше обычной.
	var straight = _new_service()
	var diagonal = _new_service()
	straight.restore_position("room_camp_center", Vector2(400, 400), "right")
	diagonal.restore_position("room_camp_center", Vector2(400, 400), "right")
	straight.step({"dx": 1.0, "dy": 0.0, "dt": 0.1})
	diagonal.step({"dx": 1.0, "dy": 1.0, "dt": 0.1})
	var straight_distance := straight.position().distance_to(Vector2(400, 400))
	var diagonal_distance := diagonal.position().distance_to(Vector2(400, 400))
	_check(absf(straight_distance - diagonal_distance) < 0.001, "determinism: diagonal normalized (%.3f vs %.3f)" % [straight_distance, diagonal_distance])
	_check(absf(straight_distance - 9.6) < 0.001, "determinism: 96 px/s * 0.1 s = 9.6 px")

# --- Коллизии и скольжение -------------------------------------------------------------

func _test_collision_stop_and_slide() -> void:
	var service = _new_service()
	# Упор в коллизию костра справа: x останавливается на 362 (368 - 6).
	_check(service.restore_position("room_camp_center", Vector2(360, 220), "right"), "collision: teleport (360,220)")
	var saw_collision_x := false
	for i in range(10):
		var result: Dictionary = service.step({"dx": 1.0, "dy": 1.0, "dt": STEP_DT})
		if bool(result.get("collided_x", false)):
			saw_collision_x = true
	_check(saw_collision_x, "collision: diagonal into campfire reports collided_x")
	_check(absf(service.position().x - 362.0) < 0.001, "collision: x stops at campfire edge 362 (got %.4f)" % service.position().x)
	_check(service.position().y > 230.0, "collision: y slid down while x blocked (got %.4f)" % service.position().y)
	_check(service.position().distance_to(Vector2(362.0, 231.3138)) < 0.01, "collision: slide reference (362,231.3138) got %s" % str(service.position()))
	# После прохода под костром движение по X возобновляется.
	for i in range(20):
		service.step({"dx": 1.0, "dy": 1.0, "dt": STEP_DT})
	_check(service.position().distance_to(Vector2(381.2334, 253.9413)) < 0.01, "collision: slide resumes below campfire (381.2334,253.9413) got %s" % str(service.position()))
	_check(service.position().x > 370.0, "collision: x passed under the campfire after slide")
	var free_step: Dictionary = service.step({"dx": 1.0, "dy": 0.0, "dt": STEP_DT})
	_check(bool(free_step.get("ok", false)) and not bool(free_step.get("collided_x", true)), "collision: free horizontal step after slide has no collision")
	# Движение в стену без скольжения: только X → x не меняется.
	var wall = _new_service()
	_check(wall.restore_position("room_camp_center", Vector2(360, 216), "right"), "collision: teleport (360,216)")
	for i in range(10):
		wall.step({"dx": 1.0, "dy": 0.0, "dt": STEP_DT})
	_check(absf(wall.position().x - 362.0) < 0.001 and absf(wall.position().y - 216.0) < 0.001, "collision: pure horizontal stops at x=362 (got %s)" % str(wall.position()))
	var last: Dictionary = wall.step({"dx": 1.0, "dy": 0.0, "dt": STEP_DT})
	_check(bool(last.get("collided_x", false)) and not bool(last.get("moved", true)), "collision: pressed against wall is not moving")

func _test_bounds() -> void:
	var service = _new_service()
	_check(service.restore_position("room_camp_center", Vector2(700, 400), "right"), "bounds: teleport right")
	for i in range(100):
		service.step({"dx": 1.0, "dy": 0.0, "dt": STEP_DT})
	_check(absf(service.position().x - 730.0) < 0.001, "bounds: right edge clamps at 730 (736-6), got %.3f" % service.position().x)
	_check(service.restore_position("room_camp_center", Vector2(100, 200), "left"), "bounds: teleport left")
	for i in range(150):
		service.step({"dx": -1.0, "dy": 0.0, "dt": STEP_DT})
	_check(absf(service.position().x - 6.0) < 0.001, "bounds: left edge clamps at 6, got %.3f" % service.position().x)
	_check(service.restore_position("room_camp_center", Vector2(220, 200), "up"), "bounds: teleport top")
	for i in range(300):
		service.step({"dx": 0.0, "dy": -1.0, "dt": STEP_DT})
	_check(absf(service.position().y - 10.0) < 0.001, "bounds: top edge clamps at 10, got %.3f" % service.position().y)
	_check(service.restore_position("room_camp_center", Vector2(220, 200), "down"), "bounds: teleport bottom")
	for i in range(400):
		service.step({"dx": 0.0, "dy": 1.0, "dt": STEP_DT})
	_check(absf(service.position().y - 448.0) < 0.001, "bounds: bottom edge clamps at 448, got %.3f" % service.position().y)

# --- Камера --------------------------------------------------------------------------

func _test_camera() -> void:
	var service = _new_service()
	var spawn_camera: Rect2 = service.camera_rect(Vector2(640, 360))
	_check(spawn_camera == Rect2(48, 88, 640, 360), "camera: spawn clamps inside room bounds (got %s)" % str(spawn_camera))
	_check(Rect2(0, 0, 736, 448).encloses(spawn_camera), "camera: rect inside room bounds")
	service.restore_position("room_camp_center", Vector2(100, 100), "down")
	_check(service.camera_rect(Vector2(640, 360)) == Rect2(0, 0, 640, 360), "camera: top-left clamps to (0,0)")
	service.restore_position("room_camp_center", Vector2(720, 440), "down")
	_check(service.camera_rect(Vector2(640, 360)) == Rect2(96, 88, 640, 360), "camera: bottom-right clamps to (96,88)")
	var big_camera: Rect2 = service.camera_rect(Vector2(1280, 720))
	_check(big_camera == Rect2(-272, -136, 1280, 720), "camera: viewport larger than room centers room (got %s)" % str(big_camera))
	_check(service.camera_rect(Vector2(640, 360)).size == Vector2(640, 360), "camera: viewport size preserved")
	# Камера в комнате gate_path.
	service.enter_room("room_gate_path", "spawn_from_camp")
	var gate_camera: Rect2 = service.camera_rect(Vector2(640, 360))
	_check(Rect2(0, 0, 704, 416).encloses(gate_camera), "camera: gate room camera inside bounds (got %s)" % str(gate_camera))

# --- Переходы ------------------------------------------------------------------------

func _test_transitions() -> void:
	var service = _new_service()
	_check(service.restore_position("room_camp_center", Vector2(344, 60), "up"), "transition: teleport near north exit")
	var transition: Dictionary = {}
	for i in range(30):
		var result: Dictionary = service.step({"dx": 0.0, "dy": -1.0, "dt": STEP_DT})
		var raw_transition: Variant = result.get("transition", {})
		if typeof(raw_transition) == TYPE_DICTIONARY and not (raw_transition as Dictionary).is_empty():
			transition = raw_transition
			break
	_check(not transition.is_empty() and bool(transition.get("ok", false)), "transition: north exit triggers")
	for key in ["ok", "to_ref", "spawn_id", "requires_load", "reason"]:
		_check(transition.has(key), "transition: TransitionResult key %s" % key)
	_check(transition.get("to_ref", "") == "floors/camp_foothold/rooms/room_gate_path", "transition: to_ref gate_path")
	_check(transition.get("spawn_id", "") == "spawn_from_camp", "transition: spawn_id spawn_from_camp")
	_check(transition.get("requires_load", true) == false, "transition: same-floor requires_load=false")
	_check(service.current_room_id() == "room_gate_path", "transition: domain room switched to gate_path")
	_check(service.position() == Vector2(372, 164), "transition: arrived at spawn_from_camp (372,164), got %s" % str(service.position()))
	_check(service.visited_rooms() == ["room_camp_center", "room_gate_path"], "transition: visited rooms recorded")
	# Обратно на юг: из gate_path в camp_center.
	_check(service.restore_position("room_gate_path", Vector2(352, 360), "down"), "transition: teleport near south exit")
	var back: Dictionary = {}
	for i in range(40):
		var result2: Dictionary = service.step({"dx": 0.0, "dy": 1.0, "dt": STEP_DT})
		var raw_back: Variant = result2.get("transition", {})
		if typeof(raw_back) == TYPE_DICTIONARY and not (raw_back as Dictionary).is_empty():
			back = raw_back
			break
	_check(not back.is_empty() and bool(back.get("ok", false)), "transition: south exit triggers")
	_check(back.get("to_ref", "") == "floors/camp_foothold/rooms/room_camp_center" and back.get("spawn_id", "") == "spawn_from_gate", "transition: back to camp spawn_from_gate")
	_check(service.current_room_id() == "room_camp_center" and service.position() == Vector2(368, 64), "transition: arrived at spawn_from_gate (368,64)")
	# Немедленного повторного срабатывания нет (спавн вне зоны выхода).
	var idle: Dictionary = service.step({"dx": 0.0, "dy": 0.0, "dt": STEP_DT})
	_check((idle.get("transition", {}) as Dictionary).is_empty(), "transition: no immediate re-trigger at spawn")

func _test_blocked_exit_requires_flags() -> void:
	var model: Dictionary = _model.duplicate(true)
	var room: Dictionary = (model.get("rooms", {}) as Dictionary)["room_camp_center"]
	(room["exits"][0] as Dictionary)["requires_flags"] = ["met_gatekeeper"]
	(room["exits"][0] as Dictionary)["blocked_message"] = "Сначала поговорите со смотрителем"
	var service = ExplorationService.new()
	_check(service.configure(model), "exit flags: model configures")
	service.restore_position("room_camp_center", Vector2(344, 60), "up")
	var blocked_seen := false
	for i in range(20):
		var result: Dictionary = service.step({"dx": 0.0, "dy": -1.0, "dt": STEP_DT})
		if String(result.get("blocked_exit", "")) == "exit_north":
			blocked_seen = true
			_check((result.get("transition", {}) as Dictionary).is_empty(), "exit flags: no transition while flag missing")
			break
	_check(blocked_seen, "exit flags: blocked_exit reported")
	_check(service.current_room_id() == "room_camp_center", "exit flags: stayed in camp center")
	service.set_flag("met_gatekeeper")
	_check(service.has_flag("met_gatekeeper"), "exit flags: flag set")
	var transitioned := false
	for i in range(20):
		var result2: Dictionary = service.step({"dx": 0.0, "dy": -1.0, "dt": STEP_DT})
		if not (result2.get("transition", {}) as Dictionary).is_empty():
			transitioned = bool((result2.get("transition", {}) as Dictionary).get("ok", false))
			break
	_check(transitioned and service.current_room_id() == "room_gate_path", "exit flags: transition allowed after flag")
	# use_exit с неизвестным id и без флага.
	_check(not bool(service.use_exit("no_such_exit").get("ok", true)), "exit flags: unknown exit rejected")
	var restricted_model: Dictionary = _model.duplicate(true)
	((restricted_model["rooms"] as Dictionary)["room_camp_center"] as Dictionary)["exits"][0]["requires_flags"] = ["missing_flag"]
	var restricted = ExplorationService.new()
	restricted.configure(restricted_model)
	var use_result: Dictionary = restricted.use_exit("exit_north")
	_check(use_result.get("ok", true) == false and use_result.get("reason", "") == "requires_not_met", "exit flags: use_exit requires_not_met")

# --- Взаимодействия -------------------------------------------------------------------

func _test_interaction_camp_objects() -> void:
	var service = _new_service()
	var nothing: Dictionary = service.interact()
	_check(nothing.get("ok", true) == false and nothing.get("reason", "") == "nothing_in_range", "interact: nothing in range at spawn")
	_check(service.interactable_in_range().is_empty(), "interact: no candidate at spawn")
	_check(service.restore_position("room_camp_center", Vector2(360, 234), "right"), "interact: teleport near campfire")
	var candidate: Dictionary = service.interactable_in_range()
	_check(not candidate.is_empty() and candidate.get("target_id", "") == "object_campfire", "interact: campfire is nearest candidate")
	_check(String(candidate.get("prompt", "")) == "Отдохнуть у костра", "interact: campfire prompt")
	var result: Dictionary = service.interact()
	_check(bool(result.get("ok", false)), "interact: campfire ok")
	_check(result.get("action", "") == "rest" and result.get("target_id", "") == "object_campfire" and result.get("target_kind", "") == "object", "interact: campfire action/target")
	_check((result.get("lines", []) as Array).size() == 2, "interact: campfire first-time lines")
	_check(bool(result.get("first_time", false)), "interact: first_time true")
	_check((result.get("grants", {}).get("flags", []) as Array).has("rested_at_campfire"), "interact: campfire grants flag")
	_check(service.has_flag("rested_at_campfire") and service.flags().has("rested_at_campfire"), "interact: flag stored in domain")
	var events: Array = result.get("events", [])
	_check(events.size() == 1 and (events[0] as Dictionary).get("type", "") == "object_interacted", "interact: object_interacted event")
	_check(result.get("opens_room_ref", "x") == null and result.get("starts_encounter_ref", "x") == null, "interact: nullable refs present")
	var repeat: Dictionary = service.interact()
	_check(bool(repeat.get("ok", false)) and not bool(repeat.get("first_time", true)), "interact: repeat ok, not first_time")
	_check((repeat.get("lines", []) as Array).size() == 1 and String((repeat.get("lines", []) as Array)[0]).contains("Угли"), "interact: repeat lines used")
	_check(int(service.interaction_counts().get("floors/camp_foothold/objects/object_campfire", 0)) == 2, "interact: interaction counter incremented")
	var state: Dictionary = service.object_states().get("floors/camp_foothold/objects/object_campfire", {})
	_check(state.get("state", "") == "repeat", "interact: object state repeat")
	# Доска объявлений.
	_check(service.restore_position("room_camp_center", Vector2(452, 264), "right"), "interact: teleport near notice board")
	var board: Dictionary = service.interact()
	_check(bool(board.get("ok", false)) and board.get("target_id", "") == "object_notice_board" and board.get("action", "") == "read", "interact: notice board read")
	_check(service.has_flag("read_notice_board"), "interact: notice board flag")
	# Указатель.
	_check(service.restore_position("room_camp_center", Vector2(432, 360), "up"), "interact: teleport near signpost")
	var sign_result: Dictionary = service.interact()
	_check(bool(sign_result.get("ok", false)) and sign_result.get("target_id", "") == "object_signpost", "interact: signpost read")
	_check(service.has_flag("read_signpost"), "interact: signpost flag")
	# Шатёр.
	_check(service.restore_position("room_camp_center", Vector2(264, 272), "up"), "interact: teleport near tent")
	var tent: Dictionary = service.interact()
	_check(bool(tent.get("ok", false)) and tent.get("target_id", "") == "object_tent" and tent.get("action", "") == "inspect", "interact: tent inspect")
	_check(service.has_flag("inspected_tent"), "interact: tent flag")

func _test_interaction_npc_and_gate() -> void:
	var service = _new_service()
	service.enter_room("room_gate_path", "spawn_from_camp")
	var candidate: Dictionary = service.interactable_in_range()
	_check(not candidate.is_empty() and candidate.get("target_kind", "") == "npc", "npc: gatekeeper in range at spawn_from_camp")
	var talk: Dictionary = service.interact()
	_check(bool(talk.get("ok", false)) and talk.get("target_id", "") == "npc_gatekeeper" and talk.get("action", "") == "talk", "npc: talk ok")
	_check(talk.get("target_kind", "") == "npc" and talk.get("persistence_id", "") == "floors/camp_foothold/npcs/npc_gatekeeper", "npc: persistence id")
	_check((talk.get("lines", []) as Array).size() == 2 and String((talk.get("lines", []) as Array)[0]).contains("Магнус"), "npc: authored stub lines mention Magnus")
	_check(service.has_flag("met_gatekeeper"), "npc: met_gatekeeper flag")
	_check((talk.get("events", []) as Array).size() == 1 and ((talk.get("events", []) as Array)[0] as Dictionary).get("type", "") == "npc_talked", "npc: npc_talked event")
	var repeat: Dictionary = service.interact()
	_check(bool(repeat.get("ok", false)) and not bool(repeat.get("first_time", true)), "npc: repeat talk")
	_check(String((repeat.get("lines", []) as Array)[0]).contains("паладин"), "npc: repeat line used")
	# Врата: переход на этаж 1 (этап 2B: action enter, travel_to floors/floor_001).
	_check(service.restore_position("room_gate_path", Vector2(352, 122), "up"), "gate: teleport near gate")
	var gate: Dictionary = service.interact()
	_check(bool(gate.get("ok", false)) and gate.get("target_id", "") == "object_gate" and gate.get("action", "") == "enter", "gate: enter ok")
	var gate_lines: Array = gate.get("lines", [])
	_check(not gate_lines.is_empty() and String(gate_lines[gate_lines.size() - 1]).contains("Входной зал"), "gate: lines mention entrance hall")
	var gate_travel: Variant = gate.get("travel_to", null)
	_check(typeof(gate_travel) == TYPE_DICTIONARY and String((gate_travel as Dictionary).get("floor_ref", "")) == "floors/floor_001", "gate: travel_to floor_001")
	_check(service.has_flag("examined_gate"), "gate: examined_gate flag")

func _test_interaction_requires_flags() -> void:
	var model: Dictionary = _model.duplicate(true)
	var gate_room: Dictionary = (model.get("rooms", {}) as Dictionary)["room_gate_path"]
	for raw_item in (gate_room["objects"] as Array):
		if String((raw_item as Dictionary).get("id", "")) == "object_gate":
			((raw_item as Dictionary)["interaction"] as Dictionary)["requires_flags"] = ["met_gatekeeper"]
	var service = ExplorationService.new()
	service.configure(model)
	service.enter_room("room_gate_path", "spawn_from_camp")
	service.restore_position("room_gate_path", Vector2(352, 122), "up")
	var denied: Dictionary = service.interact()
	_check(denied.get("ok", true) == false and denied.get("reason", "") == "requires_not_met", "requires: gate blocked without flag")
	_check(denied.get("target_id", "") == "object_gate", "requires: denial names target")
	service.set_flag("met_gatekeeper")
	var allowed: Dictionary = service.interact()
	_check(bool(allowed.get("ok", false)), "requires: gate allowed with flag")

func _test_interaction_priority() -> void:
	var service = _new_service()
	service.enter_room("room_gate_path", "spawn_from_camp")
	# Точка между Вратами (352,112) и смотрителем (392,152): ближе смотритель.
	_check(service.restore_position("room_gate_path", Vector2(380, 140), "up"), "priority: teleport between targets")
	var candidate: Dictionary = service.interactable_in_range()
	_check(not candidate.is_empty() and candidate.get("target_id", "") == "npc_gatekeeper", "priority: nearest target chosen (got %s)" % str(candidate.get("target_id", "")))
	# Ближе к Вратам (но и смотритель в радиусе 40): выбрать Врата.
	_check(service.restore_position("room_gate_path", Vector2(352, 122), "up"), "priority: teleport close to gate")
	var near_gate: Dictionary = service.interactable_in_range()
	_check(not near_gate.is_empty() and near_gate.get("target_id", "") == "object_gate", "priority: gate closer than npc (got %s)" % str(near_gate.get("target_id", "")))

func _test_use_exit_and_snapshot() -> void:
	var service = _new_service()
	service.restore_position("room_camp_center", Vector2(360, 234), "right")
	service.interact()
	var use_result: Dictionary = service.use_exit("exit_north")
	_check(bool(use_result.get("ok", false)) and service.current_room_id() == "room_gate_path", "use_exit: explicit exit works")
	service.use_exit("exit_south")
	_check(service.current_room_id() == "room_camp_center", "use_exit: returns to camp")
	service.restore_position("room_camp_center", Vector2(360, 234), "right")
	var snapshot: Dictionary = service.snapshot_state()
	for key in ["location_ref", "room_ref", "position", "facing", "visited_rooms", "visited_locations", "rooms", "objects", "flags", "discovered"]:
		_check(snapshot.has(key), "snapshot: key %s" % key)
	_check(snapshot.get("location_ref", "") == "floors/camp_foothold", "snapshot: location_ref")
	_check(snapshot.get("room_ref", "") == "floors/camp_foothold/rooms/room_camp_center", "snapshot: room_ref")
	_check((snapshot.get("flags", {}) as Dictionary).has("rested_at_campfire"), "snapshot: flags")
	_check((snapshot.get("objects", {}) as Dictionary).has("floors/camp_foothold/objects/object_campfire"), "snapshot: objects")
	_check((snapshot.get("rooms", {}) as Dictionary).has("room_camp_center") and (snapshot.get("rooms", {}) as Dictionary).has("room_gate_path"), "snapshot: rooms")
	var position_data: Dictionary = snapshot.get("position", {})
	_check(is_equal_approx(float(position_data.get("x", 0.0)), 360.0) and is_equal_approx(float(position_data.get("y", 0.0)), 234.0), "snapshot: position copy")

func _test_restore_position_validation() -> void:
	var service = _new_service()
	_check(not service.restore_position("room_unknown", Vector2(100, 100)), "restore: unknown room rejected")
	_check(not service.restore_position("room_camp_center", Vector2(9999, 100)), "restore: out of bounds rejected")
	_check(not service.restore_position("room_camp_center", Vector2(370, 216)), "restore: inside solid rejected")
	# Спавн у нижней границы и над твёрдым тайлом под ногами (коллайдер 12×10, как в валидаторе).
	_check(service.restore_position("room_gate_path", Vector2(352, 416), "down"), "restore: bottom-edge position accepted (feet anchor)")
	_check(service.restore_position("room_camp_center", Vector2(368, 400), "left"), "restore: valid position accepted")
	_check(service.position() == Vector2(368, 400) and service.facing() == "left", "restore: position/facing applied")
	_check(service.restore_position("room_camp_center", Vector2(368, 400), "diagonal"), "restore: invalid facing falls back with valid position")
	_check(service.facing() == "down", "restore: fallback facing down")

func _test_restore_updates_room_state() -> void:
	var service = _new_service()
	_check(service.restore_position("room_gate_path", Vector2(372, 164), "up"), "restore state: teleport to gate_path")
	var snapshot: Dictionary = service.snapshot_state()
	var rooms: Dictionary = snapshot.get("rooms", {})
	_check(rooms.has("room_gate_path"), "restore state: snapshot rooms include restored room")
	_check(bool((rooms.get("room_gate_path", {}) as Dictionary).get("visited", false)), "restore state: restored room marked visited")
	_check(rooms.has("room_camp_center"), "restore state: previously entered room kept")
	# Повторный restore не сбрасывает комнату и обновляет позицию.
	_check(service.restore_position("room_gate_path", Vector2(372, 170), "up") and service.position() == Vector2(372, 170), "restore state: repeated restore updates position")
	var before: Dictionary = service.snapshot_state()
	_check((before.get("visited_rooms", []) as Array).has("room_gate_path"), "restore state: visited_rooms lists restored room")

func _test_boundaries() -> void:
	for path in ["res://scripts/domain/exploration/exploration_service.gd", "res://scripts/domain/exploration/exploration_contracts.gd"]:
		var source := FileAccess.get_file_as_string(path)
		_check(not source.is_empty(), "boundary: %s readable" % path)
		_check(source.contains("extends RefCounted"), "boundary: %s RefCounted" % path)
		for forbidden in ["FileAccess", "DirAccess", "add_child", "InputEvent", "OS.get", "Time.", "randi", "randf", "randomize", "get_tree", "res://scripts/presentation", "res://scenes", "res://content"]:
			_check(not source.contains(forbidden), "boundary: %s free of %s" % [path, forbidden])
