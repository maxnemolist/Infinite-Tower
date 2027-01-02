extends RefCounted

## Форматтер обывателей и ремесленников (слой presentation, этап 38):
## заголовки и строки призыва обывателей, сводки дневной работы, описания
## жителей/рабочих точек, подписи кнопок обучения и причины отказа.
## Не содержит игровых правил; защищён от неполных/повреждённых данных.

const MASTERY_LABELS := {
	"apprentice": "подмастерье",
	"master": "мастер"
}
# Ограничение строк событий дня гильдии в журнале (этап 41).
const MAX_DAY_EVENT_LINES := 12
const OUTPUT_LABELS := {
	"heal_hp": "лечение отряда",
	"gold": "золото",
	"morale": "настроение отряда"
}
const RARITY_LABELS := {
	"N": "обычный",
	"R": "редкий"
}
const FAILURE_LABELS := {
	"guild_locked": "сначала пройдите сольные этажи",
	"authored_roster_only": "в новых играх с авторским героем обучение жителя в героя пока недоступно",
	"gacha_content_unavailable": "каталог призыва недоступен",
	"banner_not_found": "баннер обывателей не найден",
	"banner_category_mismatch": "баннер другой категории призыва",
	"invalid_banner": "некорректные данные баннера",
	"not_enough_gold": "недостаточно золота",
	"residents_full": "в гильдии нет места для новых жителей",
	"profession_missing": "профессия призыва не найдена",
	"generation_failed": "не удалось создать жителя",
	"roll_failed": "не удалось выполнить призыв",
	"professions_unavailable": "каталог профессий недоступен",
	"generator_unavailable": "генератор жителей недоступен",
	"catalogs_unavailable": "RPG-каталоги недоступны",
	"gold_limit": "запас золота достиг предела",
	"resident_not_found": "житель не найден",
	"already_assigned": "житель уже назначен на точку",
	"not_assigned": "житель не назначен на точку",
	"location_not_found": "точка хаба не найдена",
	"not_profession_workplace": "эта точка не подходит для профессии жителя",
	"not_workplace": "эта точка не является рабочим местом",
	"no_free_slot": "на точке нет свободных рабочих мест",
	"no_resident_available": "нет свободных жителей этой профессии",
	"no_worker_at_location": "на точке никто не работает",
	"hub_unavailable": "каталог хаба недоступен",
	"no_combat_talent": "у жителя нет боевой предрасположенности",
	"class_unavailable": "класс недоступен в каталоге",
	"roster_full": "нет свободного места в отряде и резерве",
	"not_enough_mastery": "недостаточно опыта профессии для мастера",
	"already_master": "житель уже мастер профессии",
	# Этап N3a: обучение авторских не-бойцов и общий призыв/искры.
	"no_profession": "сначала обучите жителя профессии",
	"already_has_profession": "у жителя уже есть профессия",
	"profession_not_found": "профессия не найдена",
	"rarity_mismatch": "профессия другой редкости, чем житель",
	"no_available_professions": "нет доступных профессий этой редкости",
	"invalid_resident": "некорректные данные жителя",
	"tutorial_required": "сначала пройдите обучение",
	"not_enough_seals": "недостаточно Печатей Зова",
	"not_enough_sparks": "недостаточно искр развития",
	"economy_unavailable": "экономика Печатей Зова недоступна",
	"invalid_units": "некорректное количество обмена",
	"seals_limit": "запас Печатей Зова достиг предела",
	"pool_unavailable": "пул призыва недоступен",
	"spark_limit": "лимит искр персонажа достигнут",
	"progression_failed": "не удалось начислить опыт"
}

## Экранирование пользовательских/сохранённых строк для BBCode-журнала:
## символ `[` заменяется на `[lb]`, чтобы имя жителя из сейва не рендерилось
## как BBCode-разметка.
static func _escape(value: Variant) -> String:
	return String(value).replace("[", "[lb]")

## Заголовок успешного призыва обывателей: `Клич «<баннер>» ×N: потрачено C
## золота (осталось G).`
func format_summon_header(result: Dictionary) -> String:
	var banner_name := String(result.get("banner_name", "")).strip_edges()
	if banner_name.is_empty():
		banner_name = "Клич у Подножия"
	banner_name = _escape(banner_name)
	var count := maxi(0, int(result.get("count", 0)))
	var total_cost := maxi(0, int(result.get("total_cost", 0)))
	var gold_after := maxi(0, int(result.get("gold_after", 0)))
	return "Клич «%s» ×%d: потрачено %d золота (осталось %d)." % [banner_name, count, total_cost, gold_after]

## Строка результата одного слота призыва обывателей: новый житель или
## знакомый мастер (прогресс мастерства / компенсация золотом), с пометкой
## гарантии редкости при срабатывании pity.
func format_summon_result(entry: Dictionary) -> String:
	var citizen_name := String(entry.get("citizen_name", "")).strip_edges()
	if citizen_name.is_empty():
		citizen_name = String(entry.get("citizen_id", "Житель")).strip_edges()
	if citizen_name.is_empty():
		citizen_name = "Житель"
	citizen_name = _escape(citizen_name)
	var profession_name := _escape(String(entry.get("profession_name", "")).strip_edges())
	var profession_suffix := (" (%s)" % profession_name) if not profession_name.is_empty() else ""
	var rarity := _escape(String(entry.get("rarity", "")).strip_edges())
	var rarity_prefix := ("[%s] " % rarity) if not rarity.is_empty() else ""
	var line := ""
	if bool(entry.get("duplicate", false)):
		var mastery_gain := maxi(0, int(entry.get("mastery_gain", 0)))
		var duplicate_gold := maxi(0, int(entry.get("duplicate_gold", 0)))
		var parts: Array[String] = []
		if mastery_gain > 0:
			parts.append("опыт профессии +%d" % mastery_gain)
		if duplicate_gold > 0:
			parts.append("+%d золота" % duplicate_gold)
		if parts.is_empty():
			parts.append("без изменений")
		line = "%s%s%s — знакомый мастер: %s." % [rarity_prefix, citizen_name, profession_suffix, ", ".join(parts)]
	else:
		var talent_label := _escape(String(entry.get("talent_label", "")).strip_edges())
		var talent_suffix := (" — талант: %s" % talent_label) if not talent_label.is_empty() else ""
		line = "%s%s%s — новый житель гильдии%s!" % [rarity_prefix, citizen_name, profession_suffix, talent_suffix]
	match String(entry.get("pity", "")):
		"ssr":
			line += " Гарантия SSR!"
		"sr_plus":
			var pity_rarity := String(entry.get("rarity", "")).strip_edges()
			if pity_rarity == "R":
				line += " Гарантия R+!"
			elif pity_rarity == "SR":
				line += " Гарантия SR+!"
			else:
				line += " Гарантия редкости!"
	return line

## Строки дневной работы обывателей для журнала дня гильдии: сводка эффектов и
## короткие реплики работавших жителей. Пустой отчёт (никто не работал) —
## пустой список строк.
func format_workshops(workshops: Dictionary) -> Array[String]:
	var lines: Array[String] = []
	if workshops.is_empty() or not bool(workshops.get("ok", false)):
		return lines
	var worked := maxi(0, int(workshops.get("worked", 0)))
	if worked <= 0:
		return lines
	var parts: Array[String] = []
	var gold_gained := maxi(0, int(workshops.get("gold_gained", 0)))
	if gold_gained > 0:
		parts.append("золото +%d" % gold_gained)
	var heal_total := maxi(0, int(workshops.get("heal_total", 0)))
	if heal_total > 0:
		parts.append("лечение +%d" % heal_total)
	var mood_changed := maxi(0, int(workshops.get("mood_changed", 0)))
	if mood_changed > 0:
		parts.append("настроение +%d" % mood_changed)
	var summary := "Работа обывателей: дел на %d" % worked
	if not parts.is_empty():
		summary += " (%s)" % ", ".join(parts)
	summary += "."
	lines.append(summary)
	var raw_lines: Variant = workshops.get("lines", [])
	if typeof(raw_lines) == TYPE_ARRAY:
		for raw_line in (raw_lines as Array):
			var text := _escape(String(raw_line).strip_edges())
			if not text.is_empty():
				lines.append(text)
	return lines

## Строки событий «Дня гильдии» у жителей и героев (этап 41, живое лобби):
## «Ира (Повар): Повар приготовил сытный суп: …», «Кай: Вечером у очага …».
## Неуспешный отчёт — пустой список; число строк ограничено
## `MAX_DAY_EVENT_LINES`, чтобы журнал не разрастался, при этом под события
## героев резервируется место (длинный список событий жителей их не вытесняет).
func format_day_events(workshops: Dictionary) -> Array[String]:
	var lines: Array[String] = []
	if workshops.is_empty() or not bool(workshops.get("ok", false)):
		return lines
	var hero_lines: Array[String] = []
	var raw_hero_events: Variant = workshops.get("hero_events", [])
	if typeof(raw_hero_events) == TYPE_ARRAY:
		for raw_hero_event in (raw_hero_events as Array):
			if hero_lines.size() >= MAX_DAY_EVENT_LINES:
				break
			if typeof(raw_hero_event) != TYPE_DICTIONARY:
				continue
			var hero_event: Dictionary = raw_hero_event
			var hero_line := _format_event_line(hero_event, String(hero_event.get("hero_name", "")), "")
			if not hero_line.is_empty():
				hero_lines.append(hero_line)
	var reserved := mini(hero_lines.size(), MAX_DAY_EVENT_LINES)
	var worker_limit := maxi(0, MAX_DAY_EVENT_LINES - reserved)
	var raw_events: Variant = workshops.get("events", [])
	if typeof(raw_events) == TYPE_ARRAY:
		for raw_event in (raw_events as Array):
			if lines.size() >= worker_limit:
				break
			if typeof(raw_event) != TYPE_DICTIONARY:
				continue
			var event: Dictionary = raw_event
			var line := _format_event_line(event, String(event.get("name", "")), String(event.get("profession_name", "")))
			if not line.is_empty():
				lines.append(line)
	for hero_line in hero_lines:
		if lines.size() >= MAX_DAY_EVENT_LINES:
			break
		lines.append(hero_line)
	return lines

func _format_event_line(event: Dictionary, actor_name: String, role_name: String) -> String:
	var text := _escape(String(event.get("text", "")).strip_edges())
	if text.is_empty():
		return ""
	var name := _escape(actor_name.strip_edges())
	if name.is_empty():
		return text
	var role := _escape(role_name.strip_edges())
	if role.is_empty():
		return "%s: %s" % [name, text]
	return "%s (%s): %s" % [name, role, text]

## Короткое описание жителя: «Ира — Повар (N, подмастерье), талант: Воин;
## назначена: Кухня.»
func format_resident_summary(view: Dictionary) -> String:
	var resident: Dictionary = {}
	var raw_resident: Variant = view.get("resident", null)
	if typeof(raw_resident) == TYPE_DICTIONARY:
		resident = raw_resident
	var name := _escape(String(resident.get("name", "")).strip_edges())
	if name.is_empty():
		name = "Житель"
	var profession_name := _escape(String(resident.get("profession_name", "")).strip_edges())
	if profession_name.is_empty():
		profession_name = "Профессия"
	var rarity := _escape(String(resident.get("rarity", "")).strip_edges())
	var mastery_level := String(resident.get("mastery_level", "apprentice")).strip_edges()
	var details: Array[String] = []
	if not rarity.is_empty():
		details.append(rarity)
	details.append(_escape(String(MASTERY_LABELS.get(mastery_level, mastery_level))))
	var line := "%s — %s (%s)" % [name, profession_name, ", ".join(details)]
	var talent_label := _escape(String(resident.get("talent_label", "")).strip_edges())
	if not talent_label.is_empty():
		line += ", талант: %s" % talent_label
	var assigned_location := String(view.get("assigned_location", "")).strip_edges()
	var location: Dictionary = {}
	var raw_location: Variant = view.get("location", null)
	if typeof(raw_location) == TYPE_DICTIONARY:
		location = raw_location
	if not assigned_location.is_empty():
		var location_name := String(location.get("name", "")).strip_edges()
		if location_name.is_empty():
			location_name = assigned_location
		line += "; назначена: %s" % _escape(location_name)
	else:
		line += "; не назначена"
	return line + "."

## Описание рабочей точки для панели выбранной точки хаба: слоты, работающие
## и ожидающие жители, дневная выработка профессии. Пустая строка, если точка
## не является рабочим местом (work_slots = 0 и нет профессии).
func format_location_workers(location: Dictionary, profession: Dictionary, citizens: Array) -> String:
	var work_slots := maxi(0, int(location.get("work_slots", 0)))
	if work_slots <= 0 and profession.is_empty():
		return ""
	var lines: Array[String] = []
	var assigned_count := 0
	var working_names: Array[String] = []
	var waiting_names: Array[String] = []
	for raw_citizen in citizens:
		if typeof(raw_citizen) != TYPE_DICTIONARY:
			continue
		var citizen: Dictionary = raw_citizen
		var citizen_name := _escape(String(citizen.get("name", "")).strip_edges())
		if citizen_name.is_empty():
			citizen_name = _escape(String(citizen.get("id", "Житель")).strip_edges())
		var mastery_level := String(citizen.get("mastery_level", "apprentice")).strip_edges()
		var label := "%s (%s)" % [citizen_name, _escape(String(MASTERY_LABELS.get(mastery_level, mastery_level)))]
		if bool(citizen.get("assigned", false)):
			assigned_count += 1
			working_names.append(label)
		else:
			waiting_names.append(citizen_name)
	if not profession.is_empty():
		var profession_name := _escape(String(profession.get("name", "")).strip_edges())
		lines.append("Рабочее место: %s, занято %d из %d." % [profession_name if not profession_name.is_empty() else "профессия", assigned_count, work_slots])
		var output: Variant = profession.get("output", {})
		if typeof(output) == TYPE_DICTIONARY:
			var output_map: Dictionary = output
			var output_label := _escape(String(output_map.get("label", "")).strip_edges())
			var output_type := String(output_map.get("type", "")).strip_edges()
			var text := "За день: %s — %d (подмастерье) / %d (мастер)" % [output_label if not output_label.is_empty() else _escape(String(OUTPUT_LABELS.get(output_type, output_type))), maxi(0, int(output_map.get("apprentice", 0))), maxi(0, int(output_map.get("master", 0)))]
			var output_kind := _escape(String(OUTPUT_LABELS.get(output_type, "")))
			if not output_kind.is_empty():
				text += ", %s" % output_kind
			text += "."
			lines.append(text)
	else:
		lines.append("Рабочих мест: %d." % work_slots)
	if working_names.is_empty():
		lines.append("На точке пока никто не работает.")
	else:
		lines.append("Работают: %s." % ", ".join(working_names))
	if not waiting_names.is_empty():
		lines.append("Ждут назначения: %s." % ", ".join(waiting_names))
	return "\n".join(lines)

## Подпись кнопки обучения в бойца (с ценой). Для отказа — тот же текст, а
## причина отказа передаётся в tooltip через `failure_label`.
func format_train_action(view: Dictionary) -> String:
	var resident: Dictionary = {}
	var raw_resident: Variant = view.get("resident", null)
	if typeof(raw_resident) == TYPE_DICTIONARY:
		resident = raw_resident
	var name := _escape(String(resident.get("name", "")).strip_edges())
	if name.is_empty():
		name = "Житель"
	var class_title := _escape(String(view.get("train_class_name", "")).strip_edges())
	if class_title.is_empty():
		class_title = "Боец"
	var cost := maxi(0, int(view.get("train_cost", 0)))
	return "Обучить: %s → %s (%d)" % [name, class_title, cost]

## Подпись кнопки повышения до мастера профессии (с ценой).
func format_promote_action(view: Dictionary) -> String:
	var resident: Dictionary = {}
	var raw_resident: Variant = view.get("resident", null)
	if typeof(raw_resident) == TYPE_DICTIONARY:
		resident = raw_resident
	var name := _escape(String(resident.get("name", "")).strip_edges())
	if name.is_empty():
		name = "Житель"
	var cost := maxi(0, int(view.get("promote_cost", 0)))
	return "Мастер: %s (%d)" % [name, cost]

## Подпись кнопки назначения жителя на точку (его профессию).
func format_assign_action(view: Dictionary) -> String:
	var resident: Dictionary = {}
	var raw_resident: Variant = view.get("resident", null)
	if typeof(raw_resident) == TYPE_DICTIONARY:
		resident = raw_resident
	var name := _escape(String(resident.get("name", "")).strip_edges())
	if name.is_empty():
		name = "Житель"
	return "Назначить: %s" % name

## Подпись кнопки снятия жителя с точки.
func format_unassign_action(view: Dictionary) -> String:
	var resident: Dictionary = {}
	var raw_resident: Variant = view.get("resident", null)
	if typeof(raw_resident) == TYPE_DICTIONARY:
		resident = raw_resident
	var name := _escape(String(resident.get("name", "")).strip_edges())
	if name.is_empty():
		name = "Житель"
	return "Снять: %s" % name

## Строка журнала об успешном обучении жителя в бойца.
func format_train_result(result: Dictionary) -> String:
	var hero_name := _escape(String(result.get("hero_name", "")).strip_edges())
	if hero_name.is_empty():
		hero_name = "Житель"
	var class_title := _escape(String(result.get("class_name", "")).strip_edges())
	if class_title.is_empty():
		class_title = "Боец"
	var storage := String(result.get("storage", ""))
	var storage_label := "в резерв" if storage == "reserve" else "в отряд"
	var cost := maxi(0, int(result.get("cost", 0)))
	return "Обучение завершено: %s — %s, 1 уровень (%s), потрачено %d золота." % [hero_name, class_title, storage_label, cost]

## Строка журнала о повышении жителя до мастера профессии.
func format_promote_result(result: Dictionary) -> String:
	var citizen_name := _escape(String(result.get("citizen_name", "")).strip_edges())
	if citizen_name.is_empty():
		citizen_name = "Житель"
	var profession_name := _escape(String(result.get("profession_name", "")).strip_edges())
	if profession_name.is_empty():
		profession_name = "профессия"
	var cost := maxi(0, int(result.get("cost", 0)))
	return "%s — теперь мастер профессии «%s», потрачено %d золота." % [citizen_name, profession_name, cost]

## Строка журнала о назначении/снятии жителя.
func format_assignment_result(result: Dictionary, assigned: bool) -> String:
	var citizen_name := _escape(String(result.get("citizen_name", "")).strip_edges())
	if citizen_name.is_empty():
		citizen_name = "Житель"
	var location_name := _escape(String(result.get("location_name", "")).strip_edges())
	if location_name.is_empty():
		location_name = _escape(String(result.get("location_id", "")).strip_edges())
	if location_name.is_empty():
		location_name = "точка хаба"
	if assigned:
		return "%s назначена на точку «%s»." % [citizen_name, location_name]
	return "%s снята с точки «%s»." % [citizen_name, location_name]

func failure_label(reason: String) -> String:
	return String(FAILURE_LABELS.get(reason, reason))
