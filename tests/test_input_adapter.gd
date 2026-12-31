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
