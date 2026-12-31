extends RefCounted

## Форматтер системы заданий гильдии (presentation): текст панели заданий и
## строки журнала. Не содержит игровых правил; защищён от неполных данных.

const FAILURE_LABELS := {
	"missions_unavailable": "каталог заданий недоступен",
	"mission_not_found": "задание не найдено",
	"not_completed": "задание ещё не выполнено",
	"already_claimed": "награда уже получена",
	"nothing_to_claim": "нет готовых наград",
	"gold_limit": "запас золота достиг предела",
	"guild_locked": "сначала пройдите сольные этажи"
}

# Текст панели «Задания гильдии»: по каждой миссии — название, прогресс,
# награда, статус и описание. Пустой список → сообщение о недоступности.
func format_panel(view: Array) -> String:
	var lines: Array[String] = []
	for raw_entry in view:
		if typeof(raw_entry) != TYPE_DICTIONARY:
			continue
		var entry: Dictionary = raw_entry
		var title := String(entry.get("title", "")).strip_edges()
		if title.is_empty():
			title = String(entry.get("mission_id", "")).strip_edges()
		if title.is_empty():
			title = "Задание"
		var required := maxi(0, int(entry.get("required", 0)))
		var progress := clampi(int(entry.get("progress", 0)), 0, maxi(0, required))
		var reward_gold := maxi(0, int(entry.get("reward_gold", 0)))
		var status := ""
		if bool(entry.get("claimed", false)):
			status = " — награда получена"
		elif bool(entry.get("completed", false)):
			status = " — выполнено, награда доступна"
		lines.append("• %s: %d/%d (награда: %d золота)%s" % [title, progress, required, reward_gold, status])
		var description := String(entry.get("description", "")).strip_edges()
		if not description.is_empty():
			lines.append("  %s" % description)
	if lines.is_empty():
		return "Задания гильдии недоступны."
	return "\n".join(lines)

# Строка журнала о завершении задания событием: `Задание выполнено: «X»
# (награда: G золота).`
func format_completion(entry: Dictionary) -> String:
	var title := _mission_title(entry)
	var reward_gold := maxi(0, int(entry.get("reward_gold", 0)))
	if reward_gold > 0:
		return "Задание выполнено: «%s» (награда: %d золота)." % [title, reward_gold]
	return "Задание выполнено: «%s»." % title

# Строка журнала о частичном прогрессе: `Задание «X»: P/R.`
func format_progress(entry: Dictionary) -> String:
	var title := _mission_title(entry)
	var required := maxi(0, int(entry.get("required", 0)))
	var progress := clampi(int(entry.get("progress", 0)), 0, required)
	return "Задание «%s»: %d/%d." % [title, progress, required]

# Строка журнала о получении наград: `Получены награды за задания: «A» (+40),
# «B» (+60). Всего золота: +100 (осталось 250).`
func format_claim_result(result: Dictionary) -> String:
	var parts: Array[String] = []
	var raw_missions: Variant = result.get("missions", [])
	if typeof(raw_missions) == TYPE_ARRAY:
		for raw_entry in (raw_missions as Array):
			if typeof(raw_entry) != TYPE_DICTIONARY:
				continue
			var entry: Dictionary = raw_entry
			var title := _mission_title(entry)
			parts.append("«%s» (+%d)" % [title, maxi(0, int(entry.get("reward_gold", 0)))])
	if parts.is_empty():
		return ""
	var total_gold := maxi(0, int(result.get("total_gold", 0)))
	var gold_after := maxi(0, int(result.get("gold", 0)))
	return "Получены награды за задания: %s. Всего золота: +%d (осталось %d)." % [", ".join(parts), total_gold, gold_after]

func failure_label(reason: String) -> String:
	return String(FAILURE_LABELS.get(reason, reason))

func _mission_title(entry: Dictionary) -> String:
	var title := String(entry.get("title", "")).strip_edges()
	if title.is_empty():
		title = String(entry.get("mission_id", "")).strip_edges()
	if title.is_empty():
		title = "Задание"
	return title
