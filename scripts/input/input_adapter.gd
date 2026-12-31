extends RefCounted

signal command_requested(command: String, payload: Dictionary)

const CMD_START_BATTLE := "start_battle"
const CMD_TOGGLE_PAUSE := "toggle_pause"
const CMD_TOGGLE_SPEED := "toggle_speed"
const CMD_FOCUS_TARGET := "focus_target"
const CMD_GUILD_DAY := "guild_day"
const CMD_SAVE := "save"

func bind_button(button: BaseButton, command: String, payload: Dictionary = {}) -> void:
	if button == null:
		return
	button.pressed.connect(_on_button_pressed.bind(command, payload))

func send_command(command: String, payload: Dictionary = {}) -> void:
	command_requested.emit(command, payload)

func _on_button_pressed(command: String, payload: Dictionary) -> void:
	command_requested.emit(command, payload)
