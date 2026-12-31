extends SceneTree

const InputAdapter = preload("res://scripts/input/input_adapter.gd")

var _passed := 0
var _failed := 0
var _commands: Array[Dictionary] = []

func _init() -> void:
	_run_tests()
	print("\nInputAdapter tests: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)

func _run_tests() -> void:
	_test_bind_button()
	_test_payload_forwarding()
	_test_null_button_is_safe()
	_test_send_command()
	_test_guild_day_command()
	_test_buy_command()
	_test_item_commands()
	_test_commander_commands()
	_test_mission_command()
	_test_key_bindings()

func _check(condition: bool, message: String) -> void:
	if condition:
		_passed += 1
	else:
		_failed += 1
		printerr("FAIL: " + message)

func _record(command: String, payload: Dictionary) -> void:
	_commands.append({"command": command, "payload": payload})

func _test_bind_button() -> void:
	_commands.clear()
	var adapter = InputAdapter.new()
	adapter.command_requested.connect(_record)
	var button := Button.new()
	adapter.bind_button(button, InputAdapter.CMD_START_BATTLE)
	button.pressed.emit()
	_check(_commands.size() == 1, "bind button: one command emitted")
	if _commands.size() == 1:
		_check(String(_commands[0]["command"]) == InputAdapter.CMD_START_BATTLE, "bind button: command name")
		_check((_commands[0]["payload"] as Dictionary).is_empty(), "bind button: empty default payload")
	button.free()

func _test_payload_forwarding() -> void:
	_commands.clear()
	var adapter = InputAdapter.new()
	adapter.command_requested.connect(_record)
	var button := Button.new()
	adapter.bind_button(button, InputAdapter.CMD_FOCUS_TARGET, {"target": "enemy_1"})
	button.pressed.emit()
	_check(_commands.size() == 1, "payload: one command emitted")
	if _commands.size() == 1:
		var payload: Dictionary = _commands[0]["payload"]
		_check(String(payload.get("target", "")) == "enemy_1", "payload: data forwarded")
	button.free()

func _test_null_button_is_safe() -> void:
	_commands.clear()
	var adapter = InputAdapter.new()
	adapter.command_requested.connect(_record)
	adapter.bind_button(null, InputAdapter.CMD_SAVE)
	_check(_commands.is_empty(), "null button: no command emitted")

func _test_send_command() -> void:
	_commands.clear()
	var adapter = InputAdapter.new()
	adapter.command_requested.connect(_record)
	adapter.send_command(InputAdapter.CMD_TOGGLE_SPEED, {"speed": 2})
	_check(_commands.size() == 1, "send command: emitted")
	if _commands.size() == 1:
		_check(String(_commands[0]["command"]) == InputAdapter.CMD_TOGGLE_SPEED, "send command: command name")
		_check(int((_commands[0]["payload"] as Dictionary).get("speed", 0)) == 2, "send command: payload")

func _test_guild_day_command() -> void:
	_commands.clear()
	var adapter = InputAdapter.new()
	adapter.command_requested.connect(_record)
	var button := Button.new()
	adapter.bind_button(button, InputAdapter.CMD_GUILD_DAY)
	button.pressed.emit()
	_check(_commands.size() == 1 and String(_commands[0]["command"]) == InputAdapter.CMD_GUILD_DAY, "guild day: command emitted")
	button.free()

func _test_buy_command() -> void:
	_commands.clear()
	var adapter = InputAdapter.new()
	adapter.command_requested.connect(_record)
	var button := Button.new()
	adapter.bind_button(button, InputAdapter.CMD_BUY_ITEM)
	button.pressed.emit()
	_check(_commands.size() == 1 and String(_commands[0]["command"]) == InputAdapter.CMD_BUY_ITEM, "buy item: command emitted")
	button.free()
	_check(InputAdapter.CMD_BUY_ITEM == "buy_item", "buy item: constant name")

func _test_item_commands() -> void:
	_commands.clear()
	var adapter = InputAdapter.new()
	adapter.command_requested.connect(_record)
	var sell_button := Button.new()
	adapter.bind_button(sell_button, InputAdapter.CMD_SELL_ITEM)
	sell_button.pressed.emit()
	var transfer_button := Button.new()
	adapter.bind_button(transfer_button, InputAdapter.CMD_TRANSFER_ITEM)
	transfer_button.pressed.emit()
	_check(_commands.size() == 2 and String(_commands[0]["command"]) == "sell_item" and String(_commands[1]["command"]) == "transfer_item", "item commands: buttons emit sell/transfer")
	sell_button.free()
	transfer_button.free()
	_commands.clear()
	_check(adapter.handle_key_event(_make_key_event(KEY_V)) and _commands.size() == 1 and String(_commands[0]["command"]) == "sell_item", "item commands: key V emits sell")
	_check(adapter.handle_key_event(_make_key_event(KEY_N)) and _commands.size() == 2 and String(_commands[1]["command"]) == "transfer_item", "item commands: key N emits transfer")
	_check(not adapter.handle_key_event(_make_key_event(KEY_V, true, true)) and _commands.size() == 2, "item commands: key repeat ignored")

func _test_commander_commands() -> void:
	_commands.clear()
	var adapter = InputAdapter.new()
	adapter.command_requested.connect(_record)
	for pair in [[InputAdapter.CMD_PRAISE, "praise"], [InputAdapter.CMD_REPRIMAND, "reprimand"], [InputAdapter.CMD_REST, "rest"]]:
		var button := Button.new()
		adapter.bind_button(button, String(pair[0]))
		button.pressed.emit()
		_check(_commands.size() == 1 and String(_commands[_commands.size() - 1]["command"]) == String(pair[0]), "commander command: %s emitted" % String(pair[1]))
		button.free()
		_commands.clear()
	_check(InputAdapter.CMD_PRAISE == "praise" and InputAdapter.CMD_REPRIMAND == "reprimand" and InputAdapter.CMD_REST == "rest", "commander command: constant names")

func _test_mission_command() -> void:
	_commands.clear()
	var adapter = InputAdapter.new()
	adapter.command_requested.connect(_record)
	var button := Button.new()
	adapter.bind_button(button, InputAdapter.CMD_CLAIM_MISSIONS)
	button.pressed.emit()
	_check(_commands.size() == 1 and String(_commands[0]["command"]) == InputAdapter.CMD_CLAIM_MISSIONS, "missions: button emits claim command")
	button.free()
	_commands.clear()
	_check(InputAdapter.CMD_CLAIM_MISSIONS == "claim_missions", "missions: command constant")
	_check(adapter.key_bindings.get(KEY_C, "") == InputAdapter.CMD_CLAIM_MISSIONS, "missions: key C bound by default")
	_check(adapter.handle_key_event(_make_key_event(KEY_C)) and _commands.size() == 1 and String(_commands[0]["command"]) == InputAdapter.CMD_CLAIM_MISSIONS, "missions: key C emits claim command")
	_commands.clear()
	_check(not adapter.handle_key_event(_make_key_event(KEY_C, true, true)) and _commands.is_empty(), "missions: key C repeat ignored")

func _make_key_event(keycode: int, pressed: bool = true, echo: bool = false, physical: int = KEY_NONE) -> InputEventKey:
	var event := InputEventKey.new()
	event.keycode = keycode
	if physical != KEY_NONE:
		event.physical_keycode = physical
	event.pressed = pressed
	event.echo = echo
	return event

func _test_key_bindings() -> void:
	_commands.clear()
	var adapter = InputAdapter.new()
	adapter.command_requested.connect(_record)
	_check(adapter.key_bindings.get(KEY_G, "") == InputAdapter.CMD_GUILD_DAY, "keys: G maps to guild day")
	_check(adapter.key_bindings.get(KEY_S, "") == InputAdapter.CMD_SAVE, "keys: S maps to save")
	_check(adapter.key_bindings.get(KEY_1, "") == InputAdapter.CMD_PRAISE, "keys: 1 maps to praise")
	_check(adapter.key_bindings.get(KEY_2, "") == InputAdapter.CMD_REPRIMAND, "keys: 2 maps to reprimand")
	_check(adapter.key_bindings.get(KEY_3, "") == InputAdapter.CMD_REST, "keys: 3 maps to rest")
	_check(adapter.key_bindings.get(KEY_B, "") == InputAdapter.CMD_BUY_ITEM, "keys: B maps to buy item")
	_check(adapter.key_bindings.get(KEY_V, "") == InputAdapter.CMD_SELL_ITEM, "keys: V maps to sell item")
	_check(adapter.key_bindings.get(KEY_N, "") == InputAdapter.CMD_TRANSFER_ITEM, "keys: N maps to transfer item")
	_check(InputAdapter.CMD_SELL_ITEM == "sell_item" and InputAdapter.CMD_TRANSFER_ITEM == "transfer_item", "keys: sell/transfer command constants")
	_check(adapter.key_bindings.get(KEY_SPACE, "") == InputAdapter.CMD_TOGGLE_PAUSE, "keys: Space maps to pause")
	_check(adapter.key_bindings.get(KEY_ENTER, "") == InputAdapter.CMD_START_BATTLE, "keys: Enter maps to start battle")
	_check(adapter.key_bindings.get(KEY_F, "") == InputAdapter.CMD_FOCUS_TARGET, "keys: F maps to focus order")
	_check(adapter.key_bindings.get(KEY_T, "") == InputAdapter.CMD_TOGGLE_SPEED, "keys: T maps to speed")
	_check(adapter.handle_key_event(_make_key_event(KEY_G)), "keys: mapped press consumed")
	_check(_commands.size() == 1 and String(_commands[0]["command"]) == InputAdapter.CMD_GUILD_DAY, "keys: mapped press emits command")
	_check((_commands[0]["payload"] as Dictionary).is_empty(), "keys: key command has empty payload")
	_commands.clear()
	_check(not adapter.handle_key_event(_make_key_event(KEY_G, false)), "keys: release ignored")
	_check(not adapter.handle_key_event(_make_key_event(KEY_G, true, true)), "keys: echo ignored")
	_check(not adapter.handle_key_event(_make_key_event(KEY_Z)), "keys: unbound key ignored")
	_check(_commands.is_empty(), "keys: ignored events emit nothing")
	_check(adapter.handle_key_event(_make_key_event(KEY_NONE, true, false, KEY_S)), "keys: physical keycode fallback")
	_check(_commands.size() == 1 and String(_commands[0]["command"]) == InputAdapter.CMD_SAVE, "keys: physical fallback emits save")
	_commands.clear()
	_check(adapter.handle_key_event(_make_key_event(KEY_1, true, false, KEY_S)), "keys: physical keycode preferred over layout keycode")
	_check(_commands.size() == 1 and String(_commands[0]["command"]) == InputAdapter.CMD_SAVE, "keys: physical keycode precedence")
	_commands.clear()
	_check(adapter.handle_key_event(_make_key_event(KEY_Z, true, false, KEY_G)), "keys: non-Latin layout keycode still resolves physical key")
	_check(_commands.size() == 1 and String(_commands[0]["command"]) == InputAdapter.CMD_GUILD_DAY, "keys: physical G works with foreign layout keycode")
	_commands.clear()
	var ctrl_s := _make_key_event(KEY_S, true, false, KEY_S)
	ctrl_s.ctrl_pressed = true
	_check(not adapter.handle_key_event(ctrl_s), "keys: ctrl-modified key ignored")
	var alt_s := _make_key_event(KEY_S, true, false, KEY_S)
	alt_s.alt_pressed = true
	_check(not adapter.handle_key_event(alt_s), "keys: alt-modified key ignored")
	var meta_s := _make_key_event(KEY_S, true, false, KEY_S)
	meta_s.meta_pressed = true
	_check(not adapter.handle_key_event(meta_s), "keys: meta-modified key ignored")
	_check(_commands.is_empty(), "keys: modified keys emit nothing")
	var mouse := InputEventMouseButton.new()
	_check(not adapter.handle_key_event(mouse), "keys: non-key event ignored")
	_check(_commands.is_empty(), "keys: non-key emits nothing")
	adapter.bind_key(KEY_K, InputAdapter.CMD_SAVE)
	_check(adapter.handle_key_event(_make_key_event(KEY_K)), "keys: custom binding consumed")
	_check(_commands.size() == 1 and String(_commands[0]["command"]) == InputAdapter.CMD_SAVE, "keys: custom binding emits command")
	adapter.bind_key(KEY_G, InputAdapter.CMD_PRAISE)
	_commands.clear()
	adapter.handle_key_event(_make_key_event(KEY_G))
	_check(_commands.size() == 1 and String(_commands[0]["command"]) == InputAdapter.CMD_PRAISE, "keys: rebinding overrides default")
	adapter.bind_key(KEY_G, "")
	_commands.clear()
	_check(not adapter.key_bindings.has(KEY_G) and not adapter.handle_key_event(_make_key_event(KEY_G)), "keys: empty command unbinds key")
	_check(_commands.is_empty(), "keys: unbound key emits nothing")
	adapter.bind_key(KEY_NONE, InputAdapter.CMD_SAVE)
	adapter.bind_key(KEY_J, "")
	_check(not adapter.key_bindings.has(KEY_J) and not adapter.handle_key_event(_make_key_event(KEY_J)), "keys: invalid bindings ignored")
	var other = InputAdapter.new()
	_check(other.key_bindings.get(KEY_G, "") == InputAdapter.CMD_GUILD_DAY and not other.key_bindings.has(KEY_K), "keys: bindings instance-local")
