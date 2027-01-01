extends SceneTree

const EventBusScript = preload("res://scripts/application/event_bus.gd")
const GameSession = preload("res://scripts/application/game_session.gd")
const SaveRepository = preload("res://scripts/infrastructure/save_repository.gd")

var _passed := 0
var _failed := 0

func _init() -> void:
	_run_tests()
	print("\nEventBus tests: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)

func _run_tests() -> void:
	_test_subscribe_publish_order()
	_test_unsubscribe_and_duplicates()
	_test_invalid_inputs_and_counts()
	_test_unsubscribe_during_publish()
	_test_clear_and_names()
	_test_session_integration()
	_test_boundaries()

class InMemoryRepository:
	extends "res://scripts/infrastructure/save_repository.gd"
	var store: Dictionary = {}
	var fail_save := false
	func load_game() -> Dictionary:
		if store.is_empty():
			last_load_status = LOAD_NOT_FOUND
			return {}
		last_load_status = LOAD_OK
		return store.duplicate(true)
	func save_game(state: Dictionary) -> bool:
		if fail_save:
			last_save_error = "forced save failure"
			return false
		store = state.duplicate(true)
		last_save_error = ""
		return true

func _check(condition: bool, message: String) -> void:
	if condition:
		_passed += 1
	else:
		_failed += 1
		printerr("FAIL: " + message)

func _test_subscribe_publish_order() -> void:
	var bus = EventBusScript.new()
	var order: Array[String] = []
	var payload_seen: Dictionary = {}
	var handler_a := func(payload: Dictionary) -> void:
		order.append("a")
		payload_seen["a"] = payload
	var handler_b := func(payload: Dictionary) -> void:
		order.append("b")
		payload_seen["b"] = payload
	var handler_c := func(_payload: Dictionary) -> void:
		order.append("c")
	_check(bus.subscribe("event_x", handler_a), "subscribe: first handler accepted")
	_check(bus.subscribe("event_x", handler_b), "subscribe: second handler accepted")
	_check(bus.subscribe("event_x", handler_c), "subscribe: third handler accepted")
	var delivered: int = bus.publish("event_x", {"value": 7})
	_check(delivered == 3, "publish: delivered to all subscribers")
	_check(order == ["a", "b", "c"], "publish: sync delivery in subscription order")
	_check(int((payload_seen["a"] as Dictionary).get("value", -1)) == 7, "publish: payload delivered")
	_check(str(payload_seen["a"]) == str(payload_seen["b"]), "publish: same payload to all handlers")
	_check(bus.subscriber_count("event_x") == 3 and bus.has_subscribers("event_x"), "publish: subscriber count")
	# Синхронность: обработчик выполняется до возврата publish.
	var flag := [false]
	bus.subscribe("sync_event", func(_payload: Dictionary) -> void: flag[0] = true)
	bus.publish("sync_event")
	_check(flag[0], "publish: delivery is synchronous before return")
	# Payload копируется каждому подписчику: мутация не влияет на других и на источник.
	var isolation_bus = EventBusScript.new()
	var seen_values: Array = []
	isolation_bus.subscribe("mutate", func(payload: Dictionary) -> void:
		payload["value"] = 99)
	isolation_bus.subscribe("mutate", func(payload: Dictionary) -> void:
		seen_values.append(int(payload.get("value", -1))))
	var original_payload := {"value": 1}
	isolation_bus.publish("mutate", original_payload)
	_check(seen_values == [1], "publish: first subscriber mutation does not affect second")
	_check(int(original_payload.get("value", -1)) == 1, "publish: publisher payload not mutated by subscribers")

func _test_unsubscribe_and_duplicates() -> void:
	var bus = EventBusScript.new()
	var calls := [0]
	var handler := func(_payload: Dictionary) -> void: calls[0] += 1
	_check(bus.subscribe("e", handler), "unsubscribe: subscribe accepted")
	_check(not bus.subscribe("e", handler), "unsubscribe: duplicate subscription ignored")
	bus.publish("e")
	_check(calls[0] == 1, "unsubscribe: duplicate not called twice")
	_check(bus.unsubscribe("e", handler), "unsubscribe: existing handler removed")
	_check(not bus.unsubscribe("e", handler), "unsubscribe: second removal returns false")
	_check(bus.subscriber_count("e") == 0 and not bus.has_subscribers("e"), "unsubscribe: no subscribers left")
	var delivered: int = bus.publish("e")
	_check(delivered == 0 and calls[0] == 1, "unsubscribe: removed handler not called")
	# After full unsubscribe event key is cleared.
	var key_removed := not bus.event_names().has("e")
	_check(key_removed, "unsubscribe: empty event entry removed")

func _test_invalid_inputs_and_counts() -> void:
	var bus = EventBusScript.new()
	var handler := func(_payload: Dictionary) -> void: pass
	_check(not bus.subscribe("", handler), "invalid: empty event name rejected")
	_check(not bus.subscribe("e", Callable()), "invalid: invalid callable rejected")
	_check(bus.publish("unknown", {"x": 1}) == 0, "invalid: publish to unknown event returns 0")
	_check(not bus.unsubscribe("unknown", handler), "invalid: unsubscribe unknown returns false")
	var other := func(_payload: Dictionary) -> void: pass
	_check(bus.subscribe("a", handler) and bus.subscribe("a", other), "counts: two handlers")
	_check(bus.subscriber_count("a") == 2, "counts: subscriber_count two")
	_check(bus.subscriber_count("none") == 0, "counts: unknown event count zero")

func _test_unsubscribe_during_publish() -> void:
	var bus = EventBusScript.new()
	var order: Array[String] = []
	var second := func(_payload: Dictionary) -> void: order.append("second")
	var first := func(_payload: Dictionary) -> void:
		order.append("first")
		bus.unsubscribe("e", second)
	bus.subscribe("e", first)
	bus.subscribe("e", second)
	bus.publish("e")
	# Снимок списка: отписка во время доставки не ломает текущий обход.
	_check(order == ["first", "second"], "reentrancy: publish iterates snapshot")
	order.clear()
	bus.publish("e")
	_check(order == ["first"], "reentrancy: unsubscribed handler absent on next publish")

func _test_clear_and_names() -> void:
	var bus = EventBusScript.new()
	var handler := func(_payload: Dictionary) -> void: pass
	bus.subscribe("beta", handler)
	bus.subscribe("alpha", handler)
	_check(bus.event_names() == PackedStringArray(["alpha", "beta"]), "names: sorted event names")
	bus.clear()
	_check(bus.event_names().is_empty() and bus.publish("alpha") == 0, "clear: removes all subscriptions")

func _test_session_integration() -> void:
	var repo := InMemoryRepository.new()
	var session = GameSession.new("", repo)
	session.new_game_seed = 424242
	var completed: Array = []
	var failed: Array = []
	session.event_bus.subscribe("save_completed", func(payload: Dictionary) -> void: completed.append(payload.duplicate(true)))
	session.event_bus.subscribe("save_failed", func(payload: Dictionary) -> void: failed.append(payload.duplicate(true)))
	session.load_or_create()
	_check(session.save_progress(), "session: save ok")
	_check(completed.size() == 1 and bool((completed[0] as Dictionary).get("ok", false)), "session: save_completed published")
	_check(failed.is_empty(), "session: no save_failed on success")
	repo.fail_save = true
	_check(not session.save_progress(), "session: forced save failure")
	_check(failed.size() == 1 and String((failed[0] as Dictionary).get("error", "")) == "forced save failure", "session: save_failed published with error")
	_check(bool((failed[0] as Dictionary).get("ok", true)) == false, "session: save_failed ok=false")
	# content_error через шину сессии (недоступный хаб через инъекцию загрузчика).
	var bus_errors: Array = []
	session.event_bus.subscribe("content_error", func(payload: Dictionary) -> void: bus_errors.append(payload.duplicate(true)))
	session.hub_loader = BrokenHubLoader.new()
	session.load_or_create()
	session.get_hub_content()
	_check(not bus_errors.is_empty() and String((bus_errors[0] as Dictionary).get("kind", "")) == "hub", "session: content_error published by ContentRegistry")

class BrokenHubLoader:
	extends RefCounted
	var last_error := "broken hub"
	var calls := 0
	func load_hub(_path: String = "") -> Dictionary:
		calls += 1
		return {}

func _test_boundaries() -> void:
	var source := FileAccess.get_file_as_string("res://scripts/application/event_bus.gd")
	_check(not source.is_empty(), "boundary: event_bus.gd readable")
	for forbidden in ["FileAccess", "DirAccess", "Node", "Control", "preload(", "GameSession", "SaveManager", "Time.", "randi", "randf", "autoload"]:
		_check(not source.contains(forbidden), "boundary: event_bus.gd is pure application bus (%s)" % forbidden)
	_check(source.contains("func subscribe") and source.contains("func unsubscribe") and source.contains("func publish"), "boundary: event_bus API present")
	var session_source := FileAccess.get_file_as_string("res://scripts/application/game_session.gd")
	_check(not session_source.contains("add_child(") and not session_source.contains("extends Node") and not session_source.contains("Control.new"), "boundary: game_session does not create scene nodes")
