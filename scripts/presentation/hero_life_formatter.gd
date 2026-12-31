extends RefCounted

const STATE_LABELS := {
	"mood": "Настроение",
	"stress": "Стресс",
	"fatigue": "Усталость",
	"confidence": "Уверенность",
	"satisfaction": "Удовлетворённость",
	"trust_in_commander": "Доверие командиру",
	"motivation": "Мотивация"
}
const TRAIT_LABELS := {
	"courage": "Смелость",
	"caution": "Осторожность",
	"pride": "Гордость",
	"patience": "Терпение",
	"curiosity": "Любознательность",
	"empathy": "Эмпатия",
	"discipline": "Дисциплина",
	"ambition": "Честолюбие",
	"independence": "Самостоятельность"
}
const VALUE_LABELS := {
	"loyalty": "Верность",
	"justice": "Справедливость",
	"duty": "Долг",
	"freedom": "Свобода",
	"glory": "Слава",
	"security": "Безопасность",
	"mutual_aid": "Взаимопомощь"
}
const GOAL_STATUS_LABELS := {
	"active": "активна",
	"completed": "выполнена",
	"failed": "провалена"
}
const MEMORY_TYPE_LABELS := {
	"aid": "помощь",
	"betrayal": "предательство",
	"victory": "победа",
	"defeat": "поражение",
	"injustice": "несправедливость",
	"recognition": "признание",
	"humiliation": "унижение",
	"conflict": "конфликт",
	"reconciliation": "примирение",
	"achievement": "достижение",
	"revelation": "откровение"
}
const RELATIONSHIP_LABELS := {
	"trust": "доверие",
	"respect": "уважение",
	"affection": "привязанность",
	"rivalry": "соперничество",
	"tension": "напряжение",
	"gratitude": "благодарность"
}
const MEMORY_CONTEXT_LABELS := {
	"battle_victory": "победа в бою",
	"battle_defeat": "поражение в бою",
	"commander_praise": "похвала командира",
	"commander_unfair": "несправедливость командира",
	"shared_training": "совместная тренировка"
}
const MAX_VISIBLE_MEMORIES := 5

# Context keys (all optional):
#   "heroes"     — Array of hero dictionaries used to resolve partner/goal names.
#   "initiative" — Dictionary from CharacterInitiativeService.choose_initiative.
# Legacy heroes without a dictionary "life" get a placeholder; everything else is
# formatted defensively so malformed nested data never breaks the UI.
func format(hero: Dictionary, context: Dictionary = {}) -> String:
	var lines: Array[String] = []
	lines.append("%s — %s" % [String(hero.get("name", "Герой")), String(hero.get("class", ""))])
	var raw_life: Variant = hero.get("life", null)
	if typeof(raw_life) != TYPE_DICTIONARY:
		lines.append("Личность ещё не раскрыта.")
		return "\n".join(lines)
	var life: Dictionary = raw_life
	var heroes: Array = []
	if typeof(context.get("heroes", null)) == TYPE_ARRAY:
		heroes = context["heroes"]
	_append_personality(lines, life.get("personality", {}))
	var state := _format_score_map(life.get("state", {}), STATE_LABELS)
	if not state.is_empty():
		lines.append("Состояние: %s" % state)
	_append_goals(lines, life.get("goals", []))
	_append_initiative(lines, context.get("initiative", null))
	_append_relationships(lines, hero, life.get("relationships", {}), heroes)
	_append_memories(lines, hero, life.get("memories", []), heroes)
	return "\n".join(lines)

func _append_personality(lines: Array[String], raw_personality: Variant) -> void:
	if typeof(raw_personality) != TYPE_DICTIONARY:
		return
	var personality: Dictionary = raw_personality
	var bio := String(personality.get("bio", "")).strip_edges()
	if not bio.is_empty():
		lines.append(bio)
	var strengths := _join_string_list(personality.get("strengths", []))
	if not strengths.is_empty():
		lines.append("Сильные стороны: %s" % strengths)
	var weaknesses := _join_string_list(personality.get("weaknesses", []))
	if not weaknesses.is_empty():
		lines.append("Слабые стороны: %s" % weaknesses)
	var preferences := _join_string_list(personality.get("preferences", []))
	if not preferences.is_empty():
		lines.append("Предпочтения: %s" % preferences)
	var traits := _format_score_map(personality.get("traits", {}), TRAIT_LABELS)
	if not traits.is_empty():
		lines.append("Черты: %s" % traits)
	var values := _format_score_map(personality.get("values", {}), VALUE_LABELS)
	if not values.is_empty():
		lines.append("Ценности: %s" % values)

func _append_goals(lines: Array[String], raw_goals: Variant) -> void:
	var goal_lines: Array[String] = []
	if typeof(raw_goals) == TYPE_ARRAY:
		for goal in (raw_goals as Array):
			if typeof(goal) != TYPE_DICTIONARY:
				continue
			var goal_data: Dictionary = goal
			var status_key := String(goal_data.get("status", "active"))
			var status_label := String(GOAL_STATUS_LABELS.get(status_key, status_key))
			var goal_title := String(goal_data.get("title", "")).strip_edges()
			if goal_title.is_empty():
				goal_title = String(goal_data.get("id", "")).strip_edges()
			if goal_title.is_empty():
				goal_title = "Без названия"
			goal_lines.append("• %s — %d%% (%s)" % [goal_title, int(goal_data.get("progress", 0)), status_label])
	if goal_lines.is_empty():
		lines.append("Личные цели: пока нет.")
	else:
		lines.append("Личные цели:")
		lines.append_array(goal_lines)

func _append_initiative(lines: Array[String], raw_initiative: Variant) -> void:
	if typeof(raw_initiative) != TYPE_DICTIONARY:
		return
	var initiative: Dictionary = raw_initiative
	var label := _string_or_empty(initiative.get("label", "")).strip_edges()
	if label.is_empty():
		return
	var explanation := _string_or_empty(initiative.get("explanation", "")).strip_edges()
	if explanation.is_empty():
		lines.append("Склонность: %s" % label)
	else:
		lines.append("Склонность: %s — %s" % [label, explanation])

func _append_relationships(lines: Array[String], hero: Dictionary, raw: Variant, heroes: Array) -> void:
	if typeof(raw) != TYPE_DICTIONARY or (raw as Dictionary).is_empty():
		lines.append("Отношения: пока ни с кем не сложились.")
		return
	var hero_id := _string_or_empty(hero.get("id", "")).strip_edges()
	var entries: Array[String] = []
	var relationships: Dictionary = raw
	for other_id_value in relationships.keys():
		var other_id := String(other_id_value).strip_edges()
		if other_id.is_empty() or other_id == hero_id:
			continue
		var raw_scores: Variant = relationships[other_id_value]
		if typeof(raw_scores) != TYPE_DICTIONARY:
			continue
		var partner_name := _hero_name_by_id(heroes, other_id)
		if partner_name.is_empty():
			partner_name = other_id
		var scores_text := _format_relationship_scores(raw_scores)
		if scores_text.is_empty():
			scores_text = "без оценок"
		entries.append("• %s: %s" % [partner_name, scores_text])
	if entries.is_empty():
		lines.append("Отношения: пока ни с кем не сложились.")
		return
	lines.append("Отношения:")
	lines.append_array(entries)

func _format_relationship_scores(raw: Variant) -> String:
	if typeof(raw) != TYPE_DICTIONARY:
		return ""
	var scores: Dictionary = raw
	var parts: Array[String] = []
	for key in RELATIONSHIP_LABELS.keys():
		if not scores.has(key) or not _is_number(scores[key]):
			continue
		var value := int(scores[key])
		if value != 0:
			parts.append("%s %d" % [String(RELATIONSHIP_LABELS[key]), value])
	for key in scores.keys():
		if RELATIONSHIP_LABELS.has(key) or not _is_number(scores[key]):
			continue
		var value := int(scores[key])
		if value != 0:
			parts.append("%s %d" % [String(key), value])
	return " · ".join(parts)

func _append_memories(lines: Array[String], hero: Dictionary, raw: Variant, heroes: Array) -> void:
	if typeof(raw) != TYPE_ARRAY or (raw as Array).is_empty():
		lines.append("Память: пока пуста.")
		return
	var source: Array = raw
	var formatted_entries: Array[String] = []
	for index in range(source.size()):
		var entry := _format_memory(source[index], hero, heroes)
		if not entry.is_empty():
			formatted_entries.append(entry)
	if formatted_entries.is_empty():
		lines.append("Память: пока пуста.")
		return
	var visible_start := maxi(0, formatted_entries.size() - MAX_VISIBLE_MEMORIES)
	if visible_start > 0:
		lines.append("Память: последние %d из %d" % [formatted_entries.size() - visible_start, formatted_entries.size()])
	else:
		lines.append("Память:")
	for index in range(visible_start, formatted_entries.size()):
		lines.append(formatted_entries[index])

func _format_memory(raw: Variant, hero: Dictionary, heroes: Array) -> String:
	if typeof(raw) != TYPE_DICTIONARY:
		return ""
	var memory: Dictionary = raw
	var type_key := _string_or_empty(memory.get("type", ""))
	var type_label := String(MEMORY_TYPE_LABELS.get(type_key, type_key))
	if type_label.is_empty():
		type_label = "событие"
	var day := 0
	if _is_number(memory.get("game_time", null)):
		day = maxi(0, int(memory["game_time"]))
	var line := "• [день %d] %s" % [day, type_label]
	var details: Array[String] = []
	if _is_number(memory.get("valence", null)):
		var valence := int(memory["valence"])
		var valence_text := ("+%d" % valence) if valence >= 0 else str(valence)
		details.append("тон %s" % valence_text)
	if _is_number(memory.get("importance", null)):
		details.append("важность %d" % int(memory["importance"]))
	if not details.is_empty():
		line += " (%s)" % " · ".join(details)
	var context_text := _memory_context_label(_string_or_empty(memory.get("context", "")))
	if not context_text.is_empty():
		line += " — %s" % context_text
	var self_id := _string_or_empty(hero.get("id", "")).strip_edges()
	var partner_names: Array[String] = []
	var raw_participants: Variant = memory.get("participants", [])
	if typeof(raw_participants) == TYPE_ARRAY:
		for participant in (raw_participants as Array):
			if typeof(participant) != TYPE_STRING:
				continue
			var participant_id := String(participant).strip_edges()
			if participant_id.is_empty() or participant_id == self_id:
				continue
			var participant_name := _hero_name_by_id(heroes, participant_id)
			if participant_name.is_empty():
				participant_name = participant_id
			if not partner_names.has(participant_name):
				partner_names.append(participant_name)
	if not partner_names.is_empty():
		line += "; с: %s" % ", ".join(partner_names)
	return line

func _memory_context_label(context: String) -> String:
	var trimmed := context.strip_edges()
	if trimmed.is_empty():
		return ""
	if MEMORY_CONTEXT_LABELS.has(trimmed):
		return String(MEMORY_CONTEXT_LABELS[trimmed])
	if trimmed.begins_with("goal_completed:"):
		return "цель выполнена"
	if trimmed.begins_with("goal_failed:"):
		return "цель провалена"
	return trimmed

func _hero_name_by_id(heroes: Array, hero_id: String) -> String:
	for hero in heroes:
		if typeof(hero) != TYPE_DICTIONARY:
			continue
		if String((hero as Dictionary).get("id", "")) == hero_id:
			return String((hero as Dictionary).get("name", "")).strip_edges()
	return ""

func _format_score_map(raw: Variant, labels: Dictionary) -> String:
	if typeof(raw) != TYPE_DICTIONARY:
		return ""
	var source: Dictionary = raw
	var parts: Array[String] = []
	for key in labels.keys():
		if source.has(key) and _is_number(source[key]):
			parts.append("%s %d" % [String(labels[key]), int(source[key])])
	for key in source.keys():
		if labels.has(key) or not _is_number(source[key]):
			continue
		parts.append("%s %s" % [String(key), str(source[key])])
	return " · ".join(parts)

func _join_string_list(raw: Variant, separator: String = ", ") -> String:
	if typeof(raw) != TYPE_ARRAY:
		return ""
	var parts: Array[String] = []
	for item in (raw as Array):
		if typeof(item) == TYPE_STRING and not String(item).strip_edges().is_empty():
			parts.append(String(item).strip_edges())
	return separator.join(parts)

func _string_or_empty(value: Variant) -> String:
	if typeof(value) == TYPE_STRING:
		return String(value)
	return ""

func _is_number(value: Variant) -> bool:
	return typeof(value) == TYPE_INT or typeof(value) == TYPE_FLOAT
