extends RefCounted

## Форматтер хаба-лобби (presentation): заголовок хаба, описание и жители
## выбранной точки, подписи кнопок действий и строки журнала. Не содержит
## игровых правил; защищён от неполных/повреждённых данных.

const InputAdapter = preload("res://scripts/input/input_adapter.gd")

const FAILURE_LABELS := {
	"hub_unavailable": "хаб недоступен",
	"location_not_found": "точка хаба не найдена",
	"visited_limit": "достигнут предел отмеченных точек"
}
const LOCKED_ACTION_ICON := "lock"

## Кнопки действий точки хаба: семантическое действие из контента →
## список команд `InputAdapter` с подписями и иконками. Копия таблицы
## отдаётся вызывающему, чтобы он не мог изменить константу.
const ACTION_BUTTONS := {
	"summon": [
		{"command": InputAdapter.CMD_SUMMON, "label": "Призвать героя", "icon": "summon"},
		{"command": InputAdapter.CMD_SUMMON_MULTI, "label": "Призыв ×10", "icon": "summon_multi"}
	],
	"tavern": [
		{"command": InputAdapter.CMD_GUILD_DAY, "label": "Прожить день в гильдии", "icon": "guild_day"},
		{"command": InputAdapter.CMD_REST, "label": "Дать отдых герою", "icon": "rest"}
	],
	"merchant": [
		{"command": InputAdapter.CMD_BUY_ITEM, "label": "Купить настой", "icon": "buy"},
		{"command": InputAdapter.CMD_SELL_ITEM, "label": "Продать настой", "icon": "sell"},
		{"command": InputAdapter.CMD_TRANSFER_ITEM, "label": "Передать настой", "icon": "transfer"}
	],
	"missions": [
		{"command": InputAdapter.CMD_CLAIM_MISSIONS, "label": "Забрать награды", "icon": "missions"}
	],
	"barracks": [
		{"command": InputAdapter.CMD_PROMOTE_RESERVE, "label": "Взять в отряд", "icon": "promote"},
		{"command": InputAdapter.CMD_DEMOTE_PARTY, "label": "В резерв", "icon": "demote"}
	],
	"tower": [
		{"command": InputAdapter.CMD_START_BATTLE, "label": "Войти в Башню", "icon": "start"}
	],
	"craft": [
		{"command": InputAdapter.CMD_HUB_CITIZEN_ASSIGN, "label": "Назначить на точку", "icon": "promote"},
		{"command": InputAdapter.CMD_HUB_CITIZEN_UNASSIGN, "label": "Снять с точки", "icon": "demote"}
	],
	"none": []
}

func hub_name(hub: Dictionary) -> String:
	var name := String(hub.get("name", "")).strip_edges()
	return name if not name.is_empty() else "Хаб гильдии"

func hub_tagline(hub: Dictionary) -> String:
	return String(hub.get("tagline", "")).strip_edges()

func location_name(location: Dictionary) -> String:
	var name := String(location.get("name", "")).strip_edges()
	if not name.is_empty():
		return name
	var location_id := String(location.get("id", "")).strip_edges()
	return location_id if not location_id.is_empty() else "Точка хаба"

func format_description(location: Dictionary) -> String:
	var description := String(location.get("description", "")).strip_edges()
	return description if not description.is_empty() else "Описание точки пока недоступно."

## Строка жителей точки: «Живут здесь: Кай, Лира.» для жилой точки,
## «Пока никто не живёт.» если жилая и пустая, «Герои здесь не живут.»
## для нежилой. Имена берутся из `location.residents[].name`.
func format_residents(location: Dictionary) -> String:
	var names: Array[String] = []
	var raw_residents: Variant = location.get("residents", [])
	if typeof(raw_residents) == TYPE_ARRAY:
		for raw_entry in (raw_residents as Array):
			if typeof(raw_entry) != TYPE_DICTIONARY:
				continue
			var entry: Dictionary = raw_entry
			var resident_name := String(entry.get("name", "")).strip_edges()
			if resident_name.is_empty():
				resident_name = String(entry.get("id", "")).strip_edges()
			if not resident_name.is_empty() and not names.has(resident_name):
				names.append(resident_name)
	var resides := bool(location.get("heroes_reside", false))
	if not resides:
		return "Герои здесь не живут."
	if names.is_empty():
		return "Пока никто не живёт."
	return "Живут здесь: %s." % ", ".join(names)

## Сводка по точкам хаба: «Точки хаба: исследовано 2 из 6.»
func format_summary(summary: Dictionary) -> String:
	var total := maxi(0, int(summary.get("total", 0)))
	var visited := clampi(int(summary.get("visited", 0)), 0, total)
	return "Точки хаба: исследовано %d из %d." % [visited, total]

## Строка первого посещения точки для журнала.
func format_first_visit(name: String) -> String:
	var title := name.strip_edges()
	if title.is_empty():
		title = "Точка хаба"
	return "Первое посещение: «%s»." % title

## Кнопки действий точки: список `{command, label, icon}` (копия). Для
## неизвестного/пустого действия — пустой список.
func action_buttons(action: String) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var key := action.strip_edges()
	if not ACTION_BUTTONS.has(key):
		return result
	var raw_entries: Variant = ACTION_BUTTONS[key]
	if typeof(raw_entries) != TYPE_ARRAY:
		return result
	for raw_entry in (raw_entries as Array):
		if typeof(raw_entry) != TYPE_DICTIONARY:
			continue
		var entry: Dictionary = raw_entry
		var command := String(entry.get("command", "")).strip_edges()
		var label := String(entry.get("label", "")).strip_edges()
		if command.is_empty() or label.is_empty():
			continue
		result.append({
			"command": command,
			"label": label,
			"icon": String(entry.get("icon", "")).strip_edges()
		})
	return result

func failure_label(reason: String) -> String:
	return String(FAILURE_LABELS.get(reason, reason))

## Подпись закрытой гильдейской точки/кнопки до прохождения сольных этажей.
func locked_hint(solo_floor_limit: int) -> String:
	return "Откроется после этажа %d" % maxi(1, solo_floor_limit)

## Кнопки закрытой точки: одна недоступная кнопка с понятной подписью.
func locked_actions(solo_floor_limit: int) -> Array[Dictionary]:
	return [{
		"command": "",
		"label": locked_hint(solo_floor_limit),
		"icon": LOCKED_ACTION_ICON,
		"disabled": true
	}]

## Описание закрытой точки: базовое описание и подсказка об открытии.
func format_locked_description(location: Dictionary, solo_floor_limit: int) -> String:
	var base := format_description(location)
	return "%s\n%s." % [base, locked_hint(solo_floor_limit)]
