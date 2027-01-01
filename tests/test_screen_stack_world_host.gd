extends SceneTree

const ScreenStack = preload("res://scripts/application/screen_stack.gd")
const WorldHost = preload("res://scripts/application/world_host.gd")

var _passed := 0
var _failed := 0

func _init() -> void:
	_run_tests()
	print("\nScreenStack/WorldHost tests: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)

func _run_tests() -> void:
	_test_screen_stack_basics()
	_test_screen_stack_visibility_and_signals()
	_test_screen_stack_pop_replace_clear()
	_test_world_host_basics()
	_test_world_host_mounting()
	_test_world_host_without_host()
	_test_screen_stack_freed_and_shared()
	_test_world_host_reparent_and_detach()
	_test_boundaries()

func _check(condition: bool, message: String) -> void:
	if condition:
		_passed += 1
	else:
		_failed += 1
		printerr("FAIL: " + message)

func _test_screen_stack_basics() -> void:
	var stack = ScreenStack.new()
	_check(stack.is_empty() and stack.size() == 0, "stack: initially empty")
	_check(stack.current_id() == "" and stack.current().is_empty(), "stack: empty current")
	_check(stack.ids().is_empty(), "stack: empty ids")
	_check(not stack.push("", {}), "stack: empty id rejected")
	_check(not stack.push("   ", {}), "stack: whitespace id rejected")
	var source_payload := {"tab": "heroes", "nested": {"x": 1}}
	_check(stack.push("main", source_payload), "stack: push accepted")
	_check(stack.size() == 1 and stack.current_id() == "main", "stack: current after push")
	source_payload["tab"] = "changed"
	var current: Dictionary = stack.current()
	_check(String((current.get("payload", {}) as Dictionary).get("tab", "")) == "heroes", "stack: payload copied on push")
	(current["payload"] as Dictionary)["tab"] = "mutated"
	_check(String(((stack.current().get("payload", {}) as Dictionary).get("tab", ""))) == "heroes", "stack: current returns payload copy")
	_check(stack.has("main") and not stack.has("") and not stack.has("other"), "stack: has()")
	_check(stack.push("battle", {"floor": 1}), "stack: second push accepted")
	_check(stack.current_id() == "battle" and stack.size() == 2, "stack: top is last pushed")
	_check(stack.ids() == PackedStringArray(["main", "battle"]), "stack: ids bottom-to-top")

func _test_screen_stack_visibility_and_signals() -> void:
	var stack = ScreenStack.new()
	var screen_a := Control.new()
	var screen_b := Control.new()
	screen_a.visible = true
	screen_b.visible = true
	var screen_events: Array = []
	var depth_events: Array = []
	stack.screen_changed.connect(func(screen_id: String, previous_id: String) -> void:
		screen_events.append([screen_id, previous_id]))
	stack.stack_changed.connect(func(depth: int) -> void: depth_events.append(depth))
	stack.push("a", {}, screen_a)
	_check(screen_a.visible, "visibility: first screen visible")
	stack.push("b", {}, screen_b)
	_check(not screen_a.visible and screen_b.visible, "visibility: previous hidden, top visible")
	_check(screen_events.size() == 2 and screen_events[0] == ["a", ""] and screen_events[1] == ["b", "a"], "signals: screen_changed emitted in order")
	_check(depth_events == [1, 2], "signals: stack_changed depths")
	# replace top hides old screen and shows new.
	var screen_c := Control.new()
	screen_b.visible = true
	stack.replace("c", {}, screen_c)
	_check(stack.current_id() == "c" and stack.size() == 2, "replace: top replaced")
	_check(not screen_b.visible and screen_c.visible and not screen_a.visible, "replace: visibility synced")
	_check(screen_events[screen_events.size() - 1] == ["c", "b"], "replace: screen_changed emitted")
	# pop restores previous screen visibility.
	var removed: Dictionary = stack.pop()
	_check(String(removed.get("id", "")) == "c", "pop: returns removed entry")
	_check(stack.current_id() == "a" and screen_a.visible and not screen_c.visible, "pop: previous screen visible again")
	stack.pop()
	_check(stack.is_empty() and not screen_a.visible, "pop: last pop hides screen and empties stack")
	_check(stack.pop().is_empty(), "pop: empty stack returns {}")
	stack.replace("root", {"x": 1}, screen_a)
	_check(stack.size() == 1 and stack.current_id() == "root" and screen_a.visible, "replace: empty stack acts as push")
	stack.clear()
	_check(stack.is_empty() and not screen_a.visible and stack.current_id() == "", "clear: hides screens and empties")
	stack.clear()
	# Replace same id with same screen keeps visible; no screen_changed if id unchanged.
	stack.push("same", {}, screen_a)
	screen_events.clear()
	stack.replace("same", {}, screen_a)
	_check(screen_events.is_empty() and screen_a.visible, "replace: same id does not emit screen_changed")
	stack.clear()
	screen_a.free()
	screen_b.free()
	screen_c.free()

func _test_screen_stack_pop_replace_clear() -> void:
	var stack = ScreenStack.new()
	stack.push("one", {"n": 1})
	stack.push("two", {"n": 2})
	stack.push("three", {"n": 3})
	_check(not stack.replace("", {}), "replace: empty id rejected")
	var removed: Dictionary = stack.pop()
	_check(String(removed.get("id", "")) == "three" and int((removed.get("payload", {}) as Dictionary).get("n", 0)) == 3, "pop: payload preserved")
	_check(stack.ids() == PackedStringArray(["one", "two"]), "pop: order preserved")
	stack.clear()
	_check(stack.is_empty(), "clear: stack empty")

func _test_world_host_basics() -> void:
	var host = WorldHost.new()
	_check(not host.is_world_active() and host.current_world_id() == "" and host.world_node() == null and host.host() == null, "world: initial state")
	_check(not host.show_world("", null), "world: empty id rejected")
	_check(not host.hide_world(), "world: hide on inactive returns false")
	var current: Dictionary = host.current()
	for key in ["world_id", "node", "active", "host"]:
		_check(current.has(key), "world: current() key %s" % key)
	var origin := Node.new()
	host.attach_host(origin)
	_check(host.host() == origin, "world: host attached")
	host.detach_host()
	_check(host.host() == null, "world: host detached")
	origin.free()

func _test_world_host_mounting() -> void:
	var host = WorldHost.new()
	var tray := Node.new()
	var camp := Control.new()
	var floor_one := Control.new()
	host.attach_host(tray)
	var changes: Array = []
	var hidden_events: Array = []
	host.world_changed.connect(func(world_id: String, previous_id: String) -> void:
		changes.append([world_id, previous_id]))
	host.world_hidden.connect(func(previous_id: String) -> void: hidden_events.append(previous_id))
	_check(host.show_world("camp", camp), "mount: show camp accepted")
	_check(host.is_world_active() and host.current_world_id() == "camp" and host.world_node() == camp, "mount: state after show")
	_check(camp.visible and camp.get_parent() == tray and tray.get_child_count() == 1, "mount: camp mounted visible")
	_check(changes == [["camp", ""]], "mount: world_changed emitted on first show")
	_check(host.show_world("camp", camp), "mount: re-show same world accepted")
	_check(changes.size() == 1, "mount: same world id does not emit world_changed")
	_check(host.show_world("floor_001", floor_one), "mount: switch world accepted")
	_check(not camp.visible and camp.get_parent() == null, "mount: previous world hidden and detached")
	_check(floor_one.visible and floor_one.get_parent() == tray and tray.get_child_count() == 1, "mount: new world mounted")
	_check(changes[changes.size() - 1] == ["floor_001", "camp"], "mount: world_changed with previous id")
	_check(host.hide_world(), "mount: hide world accepted")
	_check(not host.is_world_active() and host.current_world_id() == "" and host.world_node() == null, "mount: state cleared after hide")
	_check(not floor_one.visible and floor_one.get_parent() == tray, "mount: node hidden but kept by owner")
	_check(hidden_events == ["floor_001"], "mount: world_hidden emitted")
	_check(not host.hide_world() and hidden_events.size() == 1, "mount: second hide is no-op")
	# show_world without node clears previous and works.
	host.show_world("empty_world", null)
	_check(host.is_world_active() and host.current_world_id() == "empty_world" and host.world_node() == null, "mount: world without node allowed")
	_check(changes[changes.size() - 1] == ["empty_world", ""], "mount: world_changed for node-less world")
	host.hide_world()
	floor_one.free()
	camp.free()
	tray.free()

func _test_world_host_without_host() -> void:
	var host = WorldHost.new()
	var world := Control.new()
	world.visible = false
	host.show_world("solo", world)
	_check(world.visible and host.current_world_id() == "solo", "no host: visibility toggled without mounting")
	_check(world.get_parent() == null, "no host: node not parented")
	host.hide_world()
	_check(not world.visible, "no host: hidden on hide_world")
	world.free()

func _test_screen_stack_freed_and_shared() -> void:
	var stack = ScreenStack.new()
	var shared := Control.new()
	stack.push("one", {}, shared)
	stack.push("two", {}, shared)
	_check(shared.visible, "freed/shared: top instance of shared screen visible")
	var removed: Dictionary = stack.pop()
	_check(String(removed.get("id", "")) == "two" and stack.current_id() == "one", "freed/shared: pop shared screen")
	_check(shared.visible, "freed/shared: same screen remains visible for previous entry")
	stack.push("three", {}, shared)
	shared.free()
	_check(stack.push("four", {}, null), "freed/shared: push after freed screen accepted")
	_check(stack.current_id() == "four", "freed/shared: current after push with freed below")
	stack.pop()
	_check(stack.current_id() == "three", "freed/shared: pop to freed screen does not crash")
	stack.pop()
	_check(stack.current_id() == "one", "freed/shared: pop freed entry does not crash")
	stack.clear()
	_check(stack.is_empty(), "freed/shared: clear with freed screen does not crash")
	var plain = RefCounted.new()
	_check(stack.push("plain", {}, plain), "freed/shared: screen without visible property accepted")
	_check(not stack.is_empty(), "freed/shared: plain object entry stored")
	stack.clear()

func _test_world_host_reparent_and_detach() -> void:
	var host = WorldHost.new()
	var host_a := Node.new()
	var host_b := Node.new()
	var camp := Control.new()
	var floor_one := Control.new()
	host.attach_host(host_a)
	host.show_world("camp", camp)
	_check(camp.get_parent() == host_a and camp.visible, "reparent: camp mounted in host A")
	host.attach_host(host_b)
	host.show_world("camp", camp)
	_check(camp.get_parent() == host_b and host_b.get_child_count() == 1 and host_a.get_child_count() == 0, "reparent: same world node moved to new host")
	_check(camp.visible, "reparent: moved node stays visible")
	host.detach_host()
	_check(host.host() == null, "detach: host cleared")
	_check(camp.get_parent() == null and not camp.visible, "detach: active world detached from old host and hidden")
	_check(host.current_world_id() == "camp", "detach: current world id kept")
	host.attach_host(host_b)
	host.show_world("camp", camp)
	_check(camp.get_parent() == host_b and camp.visible, "detach: re-show mounts world again")
	var foreign_parent := Node.new()
	var foreign_world := Control.new()
	foreign_parent.add_child(foreign_world)
	host.show_world("foreign", foreign_world)
	_check(foreign_world.get_parent() == host_b and foreign_parent.get_child_count() == 0, "reparent: world parented elsewhere is moved to host")
	_check(not camp.visible and camp.get_parent() == null, "reparent: previous world hidden and detached")
	var temporary := Control.new()
	host.show_world("temporary", temporary)
	temporary.free()
	_check(host.hide_world(), "reparent: hide_world with freed node does not crash")
	_check(not host.is_world_active() and host.current_world_id() == "", "reparent: state cleared after hide with freed node")
	floor_one.free()
	camp.free()
	foreign_parent.free()
	host_a.free()
	host_b.free()

func _test_boundaries() -> void:
	for path in ["res://scripts/application/screen_stack.gd", "res://scripts/application/world_host.gd"]:
		var source := FileAccess.get_file_as_string(path)
		_check(not source.is_empty(), "boundary: %s readable" % path)
		for forbidden in ["FileAccess", "DirAccess", "GameSession", "SaveManager", "ContentRegistry", "preload(", "Time.", "randi", "randf", "autoload", "add_child(Button", "Button.new()", "Label.new()"]:
			_check(not source.contains(forbidden), "boundary: %s free of forbidden dependency (%s)" % [path, forbidden])
		_check(source.contains("extends RefCounted"), "boundary: %s is RefCounted (no scene singleton)" % path)
