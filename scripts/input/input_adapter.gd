extends RefCounted

signal command_requested(command: String, payload: Dictionary)

const CMD_START_BATTLE := "start_battle"
const CMD_TOGGLE_PAUSE := "toggle_pause"
const CMD_TOGGLE_SPEED := "toggle_speed"
const CMD_FOCUS_TARGET := "focus_target"
const CMD_GUILD_DAY := "guild_day"
const CMD_SAVE := "save"
const CMD_PRAISE := "praise"
const CMD_REPRIMAND := "reprimand"
const CMD_REST := "rest"
const CMD_BUY_ITEM := "buy_item"
const CMD_SELL_ITEM := "sell_item"
const CMD_TRANSFER_ITEM := "transfer_item"
const CMD_SUMMON := "summon"
const CMD_SUMMON_MULTI := "summon_multi"
const CMD_CLAIM_MISSIONS := "claim_missions"
const CMD_PROMOTE_RESERVE := "promote_reserve"
const CMD_DEMOTE_PARTY := "demote_party"
const CMD_TOGGLE_HUB := "toggle_hub"
const CMD_CLOSE_HUB := "close_hub"
# Обыватели и ремесленники (этап 38): быстрые действия рабочей точки хаба
# (назначить первого свободного жителя профессии / снять последнего
# назначенного). Контекст точки — выбранная точка хаба; клавиши по умолчанию
# не назначены.
const CMD_HUB_CITIZEN_ASSIGN := "hub_citizen_assign"
const CMD_HUB_CITIZEN_UNASSIGN := "hub_citizen_unassign"

const DEFAULT_KEY_BINDINGS := {
	KEY_ENTER: CMD_START_BATTLE,
	KEY_SPACE: CMD_TOGGLE_PAUSE,
	KEY_T: CMD_TOGGLE_SPEED,
	KEY_F: CMD_FOCUS_TARGET,
	KEY_G: CMD_GUILD_DAY,
	KEY_S: CMD_SAVE,
	KEY_1: CMD_PRAISE,
	KEY_2: CMD_REPRIMAND,
	KEY_3: CMD_REST,
	KEY_B: CMD_BUY_ITEM,
	KEY_V: CMD_SELL_ITEM,
	KEY_N: CMD_TRANSFER_ITEM,
	KEY_R: CMD_SUMMON,
	KEY_M: CMD_SUMMON_MULTI,
	KEY_C: CMD_CLAIM_MISSIONS,
	KEY_E: CMD_PROMOTE_RESERVE,
	KEY_Q: CMD_DEMOTE_PARTY,
	KEY_H: CMD_TOGGLE_HUB,
	KEY_ESCAPE: CMD_CLOSE_HUB
}

var key_bindings := {}

func _init() -> void:
	key_bindings = DEFAULT_KEY_BINDINGS.duplicate()

func bind_button(button: BaseButton, command: String, payload: Dictionary = {}) -> void:
	if button == null:
		return
	button.pressed.connect(_on_button_pressed.bind(command, payload))

func bind_key(keycode: int, command: String) -> void:
	if keycode == KEY_NONE:
		return
	if command.is_empty():
		key_bindings.erase(keycode)
		return
	key_bindings[keycode] = command

func send_command(command: String, payload: Dictionary = {}) -> void:
	command_requested.emit(command, payload)

# Converts keyboard presses into commands for the game controller. Returns true when the
# event was consumed (mapped to a command); key releases, echo repeats, modified keys and
# unbound keys are ignored. Physical keycode is preferred so letter shortcuts still work
# on non-Latin keyboard layouts (for example Russian).
func handle_key_event(event: InputEvent) -> bool:
	if not (event is InputEventKey):
		return false
	var key_event: InputEventKey = event
	if not key_event.pressed or key_event.echo:
		return false
	if key_event.ctrl_pressed or key_event.alt_pressed or key_event.meta_pressed:
		return false
	var keycode := key_event.physical_keycode
	if keycode == KEY_NONE:
		keycode = key_event.keycode
	if not key_bindings.has(keycode):
		return false
	send_command(String(key_bindings[keycode]), {})
	return true

func _on_button_pressed(command: String, payload: Dictionary) -> void:
	command_requested.emit(command, payload)
