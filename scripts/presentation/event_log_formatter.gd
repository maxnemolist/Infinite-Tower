extends RefCounted

const HeroLifeFormatter = preload("res://scripts/presentation/hero_life_formatter.gd")

const SAVE_ABILITY_LABELS := {
	"STR": "СИЛ",
	"DEX": "ЛОВ",
	"CON": "ТЕЛ",
	"INT": "ИНТ",
	"WIS": "МДР",
	"CHA": "ХАР"
}
const DECISION_REASON_LABELS := {
	"finish_target": "добивает цель",
	"protect_allies": "защищает раненого союзника",
	"counter_threat": "устраняет главную угрозу",
	"exploit_weakness": "использует слабость цели",
	"commander_focus_order": "выполняет приказ",
	"order_protect_ally": "защищает союзника по приказу",
	"order_hold_position": "удерживает позицию по приказу",
	"order_retreat_regroup": "отходит, прикрывая отряд"
}
const ORDER_REFUSAL_REASON_LABELS := {
	"no_abandon_allies": "не бросает союзника в опасности",
	"too_reckless": "слишком решителен и неосторожен для обороны",
	"distrusts_command": "не доверяет приказу командира",
	"distrusts_ally": "не доверяет союзнику",
	"unknown_order": "неизвестный приказ"
}
const GUILD_FAILURE_LABELS := {
	"invalid_cycles": "недопустимое число дней",
	"no_heroes": "в отряде нет героев",
	"no_activities": "нет доступных занятий",
	"no_valid_activities": "нет допустимых занятий",
	"invalid_game_time": "некорректное игровое время",
	"invalid_heroes": "некорректные данные героев",
	# Этап N3a: обучение жителей и общий призыв.
	"guild_locked": "сначала пройдите сольные этажи",
	"resident_not_found": "житель не найден",
	"already_has_profession": "у жителя уже есть профессия",
	"profession_not_found": "профессия не найдена",
	"rarity_mismatch": "профессия другой редкости",
	"no_available_professions": "нет доступных профессий этой редкости",
	"invalid_resident": "некорректные данные жителя",
	"professions_unavailable": "каталог профессий недоступен",
	"authored_roster_only": "в этой игре обучения в процедурного героя нет",
	"no_combat_talent": "у жителя нет боевой предрасположенности",
	"class_unavailable": "класс недоступен",
	"roster_full": "нет свободного места в отряде и резерве",
	"generator_unavailable": "генератор героев недоступен",
	"catalogs_unavailable": "RPG-каталоги недоступны",
	"not_enough_gold": "недостаточно золота",
	"generation_failed": "не удалось создать героя",
	"already_assigned": "житель уже назначен на точку",
	"not_assigned": "житель не назначен на точку",
	"location_not_found": "точка хаба не найдена",
	"no_free_slot": "нет свободного рабочего места",
	"already_master": "житель уже мастер профессии",
	"not_enough_mastery": "недостаточно мастерства для мастера",
	"no_profession": "сначала обучите профессии",
	"tutorial_required": "сначала пройдите обучение",
	"not_enough_seals": "недостаточно Печатей Зова",
	"not_enough_sparks": "недостаточно искр развития",
	"hero_not_found": "герой не найден",
	"progression_failed": "не удалось начислить опыт",
	"economy_unavailable": "экономика Печатей Зова недоступна",
	"seals_limit": "запас Печатей Зова достиг предела",
	"invalid_units": "некорректное количество обмена",
	"pool_unavailable": "пул призыва недоступен",
	"residents_full": "у жителей нет свободного места",
	"spark_limit": "лимит искр персонажа достигнут",
	"invalid_banner": "некорректные данные баннера",
	"roll_failed": "не удалось выполнить призыв",
	"hero_template_missing": "шаблон героя призыва не найден",
	"not_enough_units": "некорректное количество"
}
const COMMANDER_ACTION_LABELS := {
	"praise": "похвала",
	"reprimand": "порицание",
	"rest": "отдых"
}
const COMMANDER_FAILURE_LABELS := {
	"unknown_action": "неизвестное действие",
	"hero_not_found": "герой не найден",
	"not_applied": "событие не применено",
	"no_effect": "состояние героя не изменилось"
}
const GACHA_FAILURE_LABELS := {
	"gacha_content_unavailable": "каталог призыва недоступен",
	"banner_not_found": "баннер призыва не найден",
	"invalid_banner": "некорректные данные баннера",
	"not_enough_gold": "недостаточно золота",
	"roster_full": "нет свободного места для новых героев",
	"gold_limit": "запас золота достиг предела",
	"duplicate_limit": "счётчик дубликатов достиг предела",
	"roll_failed": "не удалось выполнить призыв",
	"hero_template_missing": "шаблон героя призыва не найден",
	"guild_locked": "сначала пройдите сольные этажи",
	"banner_category_mismatch": "баннер другой категории призыва",
	# Этап N3a: единый общий призыв за Печати Зова.
	"tutorial_required": "сначала пройдите обучение",
	"economy_unavailable": "экономика Печатей Зова недоступна",
	"not_enough_seals": "недостаточно Печатей Зова",
	"pool_unavailable": "пул призыва недоступен",
	"residents_full": "у жителей нет свободного места",
	"spark_limit": "лимит искр персонажа достигнут",
	"pool_entry_missing": "запись пула призыва не найдена",
	"citizen_content_invalid": "данные авторского персонажа некорректны",
	"generation_failed": "не удалось создать персонажа",
	"seals_limit": "запас Печатей Зова достиг предела",
	"not_enough_sparks": "недостаточно искр развития",
	"hero_not_found": "герой не найден",
	"progression_failed": "не удалось начислить опыт",
	"catalogs_unavailable": "RPG-каталоги недоступны",
	"invalid_units": "некорректное количество обмена"
}
const PURCHASE_FAILURE_LABELS := {
	"invalid_quantity": "некорректное количество",
	"hero_not_found": "герой не найден",
	"hero_without_rpg": "у героя нет RPG-профиля",
	"invalid_inventory": "инвентарь героя повреждён",
	"catalogs_unavailable": "RPG-каталоги недоступны",
	"item_not_found": "предмет не найден",
	"item_not_purchasable": "предмет нельзя купить",
	"total_cost_limit": "сумма покупки слишком велика",
	"not_enough_gold": "недостаточно золота",
	"quantity_limit": "превышен предел количества",
	"inventory_full": "инвентарь заполнен",
	"item_not_allowed": "предмет недоступен для этой операции",
	"not_enough_item": "недостаточно предметов",
	"gold_limit": "запас золота достиг предела",
	"same_hero": "нельзя передать предмет самому себе",
	"target_hero_not_found": "герой-получатель не найден",
	"target_hero_without_rpg": "у получателя нет RPG-профиля",
	"target_invalid_inventory": "инвентарь получателя повреждён",
	"target_quantity_limit": "у получателя превышен предел количества",
	"target_inventory_full": "инвентарь получателя заполнен"
}

func format_battle_event(event: Dictionary) -> String:
	match String(event.get("type", "")):
		"battle_started":
			return "Испытание этажа %d началось." % int(event.get("floor", 1))
		"hero_attack":
			if bool(event.get("miss", false)):
				var miss_line := "[color=#9ed8ff]%s[/color] промахивается: %s%s." % [String(event.get("actor", "")), String(event.get("target", "")), _attack_mode_suffix(event)]
				var miss_reason := decision_reason_label(String(event.get("decision_reason", "")))
				if miss_reason.is_empty():
					return miss_line
				return "%s (%s)" % [miss_line, miss_reason]
			var attack_line := "[color=#9ed8ff]%s[/color] наносит %d урона: %s%s." % [String(event.get("actor", "")), int(event.get("damage", 0)), String(event.get("target", "")), _attack_mode_suffix(event)]
			if bool(event.get("critical", false)):
				attack_line += " Крит!"
			var reason_label := decision_reason_label(String(event.get("decision_reason", "")))
			if reason_label.is_empty():
				return attack_line
			return "%s (%s)" % [attack_line, reason_label]
		"enemy_defeated":
			return "[color=#f6cf83]%s повержен.[/color]" % String(event.get("target", ""))
		"enemy_attack":
			if bool(event.get("miss", false)):
				return "%s промахивается: %s%s." % [String(event.get("actor", "")), String(event.get("target", "")), _attack_mode_suffix(event)]
			return "%s атакует %s%s: %d урона." % [String(event.get("actor", "")), String(event.get("target", "")), _attack_mode_suffix(event), int(event.get("damage", 0))]
		"condition_applied":
			var applied_target := String(event.get("target", "")).strip_edges()
			if applied_target.is_empty():
				applied_target = "Цель"
			var applied_name := String(event.get("condition_name", "")).strip_edges()
			if applied_name.is_empty():
				applied_name = String(event.get("condition_id", "состояние"))
			var applied_duration := int(event.get("duration_rounds", 0))
			if applied_duration <= 0:
				return "%s: состояние «%s» до конца боя." % [applied_target, applied_name]
			return "%s: состояние «%s» (раундов: %d)." % [applied_target, applied_name, applied_duration]
		"condition_expired":
			var expired_target := String(event.get("target", "")).strip_edges()
			if expired_target.is_empty():
				expired_target = "Цель"
			var expired_name := String(event.get("condition_name", "")).strip_edges()
			if expired_name.is_empty():
				expired_name = String(event.get("condition_id", "состояние"))
			var expired_verb := "использовано" if String(event.get("reason", "")) == "consumed" else "завершилось"
			return "%s: состояние «%s» %s." % [expired_target, expired_name, expired_verb]
		"hero_defeated":
			return "[color=#ff9d9d]%s выведен из строя![/color]" % String(event.get("target", ""))
		"focus_order":
			return "[color=#7ed8e8]Приказ: сосредоточить атаки на первой доступной цели![/color]"
		"order_issued":
			var issued_name := String(event.get("order_name", "")).strip_edges()
			if issued_name.is_empty():
				issued_name = "Свободная тактика"
			var issued_line := "[color=#7ed8e8]Приказ: %s.[/color]" % issued_name
			var issued_explanation := String(event.get("explanation", "")).strip_edges()
			if not issued_explanation.is_empty():
				issued_line += " %s" % issued_explanation
			return issued_line
		"order_refused":
			if String(event.get("reason", "")) == "unknown_order" and String(event.get("hero_id", "")).strip_edges().is_empty():
				var unknown_order := String(event.get("order", event.get("order_id", ""))).strip_edges()
				if unknown_order.is_empty():
					unknown_order = "приказ"
				return "[color=#ff9d9d]Неизвестный приказ: %s.[/color]" % unknown_order
			var refused_hero := String(event.get("hero_name", "Герой")).strip_edges()
			if refused_hero.is_empty():
				refused_hero = "Герой"
			var refused_order := String(event.get("order_name", "")).strip_edges()
			if refused_order.is_empty():
				refused_order = String(event.get("order_id", "приказ"))
			var refused_explanation := String(event.get("explanation", "")).strip_edges()
			var refused_reason := order_refusal_reason_label(String(event.get("reason", ""))).strip_edges()
			var refused_line := "[color=#ff9d9d]%s отказывается выполнять приказ «%s»[/color]" % [refused_hero, refused_order]
			if not refused_explanation.is_empty():
				refused_line += ": %s" % refused_explanation
			if not refused_reason.is_empty() and not refused_explanation.to_lower().contains(refused_reason.to_lower()):
				refused_line += " (%s)" % refused_reason
			return refused_line
		"intent_decided":
			var intent_hero := String(event.get("hero_name", "Герой")).strip_edges()
			if intent_hero.is_empty():
				intent_hero = "Герой"
			var intent_order := String(event.get("order_name", "")).strip_edges()
			if intent_order.is_empty():
				intent_order = String(event.get("order_id", "приказ"))
			var intent_line := "[color=#7ed8e8]%s[/color] принимает приказ «%s»" % [intent_hero, intent_order]
			var intent_target := String(event.get("target_name", "")).strip_edges()
			if not intent_target.is_empty():
				intent_line += " (цель: %s)" % intent_target
			var intent_explanation := String(event.get("explanation", "")).strip_edges()
			if not intent_explanation.is_empty():
				intent_line += ": %s" % intent_explanation
			return intent_line
		"ability_used":
			var ability_actor := String(event.get("actor", "Герой"))
			var ability_name := String(event.get("ability_name", "Способность"))
			if ability_name.is_empty():
				ability_name = "Способность"
			var heal_value := int(event.get("heal", 0))
			var slot_restored := int(event.get("slot_restored", 0))
			var ability_line := "[color=#9ed8ff]%s[/color] применяет «%s»." % [ability_actor, ability_name]
			if heal_value > 0:
				ability_line += " Восстановлено HP: %d." % heal_value
			elif slot_restored > 0:
				ability_line += " Восстановлена ячейка заклинаний: %d (уровень %d)." % [slot_restored, int(event.get("slot_level", 1))]
			else:
				var ability_damage := int(event.get("damage", 0))
				if ability_damage > 0:
					var ability_target := String(event.get("target", "")).strip_edges()
					if ability_target.is_empty():
						ability_target = "Цель"
					ability_line += " %s получает %d урона." % [ability_target, ability_damage]
				var self_damage := int(event.get("self_damage", 0))
				if self_damage > 0:
					ability_line += " Цена: %d HP." % self_damage
				var condition_name := String(event.get("condition_name", "")).strip_edges()
				if not condition_name.is_empty():
					ability_line += " Состояние: «%s»." % condition_name
			var ability_explanation := String(event.get("explanation", "")).strip_edges()
			if not ability_explanation.is_empty():
				ability_line += " %s" % ability_explanation
			return ability_line
		"spell_cast":
			var spell_actor := String(event.get("actor", "")).strip_edges()
			if spell_actor.is_empty():
				spell_actor = "Герой"
			var spell_name := String(event.get("spell_name", "")).strip_edges()
			if spell_name.is_empty():
				spell_name = "Заклинание"
			var spell_target := String(event.get("target", "")).strip_edges()
			if spell_target.is_empty():
				spell_target = "Цель"
			var spell_category := String(event.get("category", ""))
			var spell_heal := int(event.get("heal", 0))
			var spell_defense_bonus := int(event.get("defense_bonus", 0))
			var spell_line := ""
			if spell_category == "defense" or (spell_category.is_empty() and spell_heal <= 0 and spell_defense_bonus > 0):
				spell_line = "[color=#9ed8ff]%s[/color] применяет «%s»: защита +%d до начала следующего хода." % [spell_actor, spell_name, spell_defense_bonus]
			elif spell_category == "heal" or (spell_category.is_empty() and spell_heal > 0):
				spell_line = "[color=#9ed8ff]%s[/color] применяет «%s»." % [spell_actor, spell_name]
				if spell_heal > 0:
					spell_line += " Восстановлено HP: %d." % spell_heal
			elif spell_category == "buff":
				spell_line = "[color=#9ed8ff]%s[/color] применяет «%s»." % [spell_actor, spell_name]
			elif spell_category == "control":
				var control_suffix := _spell_save_suffix(event, false)
				spell_line = "[color=#9ed8ff]%s[/color] применяет «%s»: %s%s." % [spell_actor, spell_name, spell_target, control_suffix]
			else:
				var save_suffix := _spell_save_suffix(event)
				spell_line = "[color=#9ed8ff]%s[/color] применяет «%s»: %s получает %d урона%s." % [spell_actor, spell_name, spell_target, int(event.get("damage", 0)), save_suffix]
			var spell_explanation := String(event.get("explanation", "")).strip_edges()
			if not spell_explanation.is_empty():
				spell_line += " %s" % spell_explanation
			return spell_line
		"consumable_used":
			var item_actor := String(event.get("actor", "Герой"))
			var item_name := String(event.get("item_name", "Предмет"))
			if item_name.is_empty():
				item_name = "Предмет"
			var item_heal := int(event.get("heal", 0))
			var item_line := "[color=#9ed8ff]%s[/color] использует «%s»." % [item_actor, item_name]
			if item_heal > 0:
				item_line += " Восстановлено HP: %d." % item_heal
			var item_explanation := String(event.get("explanation", "")).strip_edges()
			if not item_explanation.is_empty():
				item_line += " %s" % item_explanation
			return item_line
	return ""

func decision_reason_label(reason: String) -> String:
	return String(DECISION_REASON_LABELS.get(reason, ""))

func order_refusal_reason_label(reason: String) -> String:
	return String(ORDER_REFUSAL_REASON_LABELS.get(reason, reason))

# Суффикс спасброска цели у заклинания урона (срез 12): пустая строка, если в
# событии нет поля `saved`. Формат: ` (спасбросок ЛОВ: 12 + 2 = 14 против 13 —
# успех, урон вдвое меньше)` или `… — провал)`.
func _spell_save_suffix(event: Dictionary, half_on_save: bool = true) -> String:
	if not event.has("saved"):
		return ""
	var ability_code := String(event.get("save_ability", "")).strip_edges()
	var ability_label := String(SAVE_ABILITY_LABELS.get(ability_code, ability_code))
	var save_prefix := "спасбросок" if ability_label.is_empty() else ("спасбросок %s" % ability_label)
	var save_roll := int(event.get("save_roll", 0))
	var save_modifier := int(event.get("save_modifier", 0))
	var save_total := int(event.get("save_total", 0))
	var save_dc := int(event.get("save_dc", 0))
	var modifier_text := ("+ %d" % save_modifier) if save_modifier >= 0 else ("- %d" % absi(save_modifier))
	var outcome_text := "провал"
	if bool(event.get("saved", false)):
		outcome_text = "успех, урон вдвое меньше" if half_on_save else "успех"
	return " (%s: %d %s = %d против %d — %s)" % [save_prefix, save_roll, modifier_text, save_total, save_dc, outcome_text]

# Суффикс броска атаки с преимуществом/помехой (срез 11): пустая строка для
# обычного броска или при отсутствии поля `attack_mode`.
func _attack_mode_suffix(event: Dictionary) -> String:
	match String(event.get("attack_mode", "")):
		"advantage":
			return " (преимущество)"
		"disadvantage":
			return " (помеха)"
	return ""

func format_consumable_spent(entry: Dictionary) -> String:
	var hero_name := String(entry.get("hero_name", "")).strip_edges()
	if hero_name.is_empty():
		hero_name = "Герой"
	var item_name := String(entry.get("item_name", "")).strip_edges()
	if item_name.is_empty():
		item_name = "Предмет"
	var quantity := maxi(0, int(entry.get("quantity", 0)))
	if quantity <= 0:
		return ""
	return "%s: израсходовано «%s» ×%d." % [hero_name, item_name, quantity]

func format_consumable_granted(entry: Dictionary) -> String:
	var hero_name := String(entry.get("hero_name", "")).strip_edges()
	if hero_name.is_empty():
		hero_name = "Герой"
	var item_name := String(entry.get("item_name", "")).strip_edges()
	if item_name.is_empty():
		item_name = "Предмет"
	var quantity := maxi(0, int(entry.get("quantity", 0)))
	if quantity <= 0:
		return ""
	return "%s: получено «%s» ×%d." % [hero_name, item_name, quantity]

func format_item_purchased(result: Dictionary) -> String:
	var hero_name := String(result.get("hero_name", "")).strip_edges()
	if hero_name.is_empty():
		hero_name = "Герой"
	var item_name := String(result.get("item_name", "")).strip_edges()
	if item_name.is_empty():
		item_name = "Предмет"
	var quantity := maxi(0, int(result.get("quantity", 0)))
	if quantity <= 0:
		return ""
	var total_cost := maxi(0, int(result.get("total_cost", 0)))
	var gold := maxi(0, int(result.get("gold", 0)))
	return "%s: куплено «%s» ×%d за %d золота (осталось %d)." % [hero_name, item_name, quantity, total_cost, gold]

# Продажа лечебного расходника: `<герой>: продано «<предмет>» ×N за M золота (осталось G).`
func format_item_sold(result: Dictionary) -> String:
	var hero_name := String(result.get("hero_name", "")).strip_edges()
	if hero_name.is_empty():
		hero_name = "Герой"
	var item_name := String(result.get("item_name", "")).strip_edges()
	if item_name.is_empty():
		item_name = "Предмет"
	var quantity := maxi(0, int(result.get("quantity", 0)))
	if quantity <= 0:
		return ""
	var total_gold := maxi(0, int(result.get("total_gold", 0)))
	var gold := maxi(0, int(result.get("gold", 0)))
	return "%s: продано «%s» ×%d за %d золота (осталось %d)." % [hero_name, item_name, quantity, total_gold, gold]

# Передача лечебного расходника: `<откуда> → <куда>: передано «<предмет>» ×N.`
func format_item_transferred(result: Dictionary) -> String:
	var from_name := String(result.get("from_hero_name", "")).strip_edges()
	if from_name.is_empty():
		from_name = "Герой"
	var to_name := String(result.get("to_hero_name", "")).strip_edges()
	if to_name.is_empty():
		to_name = "Герой"
	var item_name := String(result.get("item_name", "")).strip_edges()
	if item_name.is_empty():
		item_name = "Предмет"
	var quantity := maxi(0, int(result.get("quantity", 0)))
	if quantity <= 0:
		return ""
	return "%s → %s: передано «%s» ×%d." % [from_name, to_name, item_name, quantity]

# Заголовок результата призыва: `<баннер> ×N: потрачено C, золото G.`
func format_gacha_summon(result: Dictionary) -> String:
	var banner_name := String(result.get("banner_name", "")).strip_edges()
	if banner_name.is_empty():
		banner_name = "Призыв"
	var count := maxi(0, int(result.get("count", 0)))
	var total_cost := maxi(0, int(result.get("total_cost", 0)))
	var gold_after := maxi(0, int(result.get("gold_after", 0)))
	return "Призыв «%s» ×%d: потрачено %d золота (осталось %d)." % [banner_name, count, total_cost, gold_after]

# Строка результата одного героя призыва. Новый герой — с редкостью и местом
# (`отряд`/`резерв`), дубликат — с компенсацией золотом; при срабатывании
# pity добавляется пометка гарантии.
func format_gacha_result(entry: Dictionary) -> String:
	var hero_name := String(entry.get("hero_name", "")).strip_edges()
	if hero_name.is_empty():
		hero_name = String(entry.get("hero_id", "Герой")).strip_edges()
	if hero_name.is_empty():
		hero_name = "Герой"
	var rarity := String(entry.get("rarity", "")).strip_edges()
	var rarity_prefix := ("[%s] " % rarity) if not rarity.is_empty() else ""
	var line := ""
	if bool(entry.get("duplicate", false)):
		var duplicate_gold := maxi(0, int(entry.get("duplicate_gold", 0)))
		line = "%s%s — дубликат: +%d золота." % [rarity_prefix, hero_name, duplicate_gold]
	else:
		var storage := String(entry.get("storage", ""))
		var storage_text := "в резерв" if storage == "reserve" else "в отряд"
		line = "%s%s — новый герой (%s)!" % [rarity_prefix, hero_name, storage_text]
	match String(entry.get("pity", "")):
		"ssr":
			line += " Гарантия SSR!"
		"sr_plus":
			line += " Гарантия SR+!"
	return line

func gacha_failure_label(reason: String) -> String:
	return String(GACHA_FAILURE_LABELS.get(reason, reason))

func purchase_failure_label(reason: String) -> String:
	return String(PURCHASE_FAILURE_LABELS.get(reason, reason))

# Единые подписи причин для операций с инвентарём (покупка/продажа/передача/выдача).
func item_failure_label(reason: String) -> String:
	return String(PURCHASE_FAILURE_LABELS.get(reason, reason))

func format_skill_check(check: Dictionary) -> String:
	if check.is_empty():
		return ""
	var hero_name := String(check.get("hero_name", "")).strip_edges()
	if hero_name.is_empty():
		hero_name = "Герой"
	var skill_name := String(check.get("skill_name", "")).strip_edges()
	if skill_name.is_empty():
		skill_name = "Навык"
	var roll := int(check.get("roll", 0))
	var modifier := int(check.get("total_modifier", 0))
	var total := int(check.get("total", 0))
	var dc := int(check.get("dc", 0))
	var details: Array[String] = []
	var ability_modifier := int(check.get("ability_modifier", 0))
	if ability_modifier != 0:
		details.append("характеристика %s" % _signed_int(ability_modifier))
	if bool(check.get("proficient", false)):
		var proficiency_bonus := int(check.get("proficiency_bonus", 0))
		if proficiency_bonus != 0:
			details.append("мастерство %s" % _signed_int(proficiency_bonus))
	var ability_bonus := int(check.get("ability_bonus", 0))
	if ability_bonus > 0:
		var bonus_text := "способности %s" % _signed_int(ability_bonus)
		var names: Array[String] = []
		var raw_names: Variant = check.get("ability_bonus_names", [])
		if typeof(raw_names) == TYPE_ARRAY:
			for raw_name in (raw_names as Array):
				var name_text := String(raw_name).strip_edges()
				if not name_text.is_empty():
					names.append("«%s»" % name_text)
		if not names.is_empty():
			bonus_text += " (%s)" % ", ".join(names)
		details.append(bonus_text)
	var success := bool(check.get("success", false))
	var sign_text := "+" if modifier >= 0 else "-"
	var line := "%s: проверка «%s»: d20 %d %s %d" % [hero_name, skill_name, roll, sign_text, absi(modifier)]
	if not details.is_empty():
		line += " (%s)" % ", ".join(details)
	line += " = %d против %d — %s" % [total, dc, "успех" if success else "провал"]
	var reward := maxi(0, int(check.get("reward_gold", 0)))
	if success and reward > 0:
		line += "; найдено золота: +%d" % reward
	line += "."
	return line

func _signed_int(value: int) -> String:
	return ("+%d" % value) if value >= 0 else str(value)

func format_guild_event(event: Dictionary, heroes: Array = []) -> String:
	var hero_name := _string_or_empty(event.get("hero_name", "")).strip_edges()
	if hero_name.is_empty():
		hero_name = "Герой"
	var activity_label := _string_or_empty(event.get("label", "")).strip_edges()
	if activity_label.is_empty():
		activity_label = _string_or_empty(event.get("type", "")).strip_edges()
	if activity_label.is_empty():
		activity_label = "занятие"
	var line := "%s: %s" % [hero_name, activity_label]
	var partner_id := _string_or_empty(event.get("partner_id", "")).strip_edges()
	if not partner_id.is_empty():
		var partner_name := _hero_name_by_id(heroes, partner_id)
		if partner_name.is_empty():
			partner_name = partner_id
		line += " (в паре: %s)" % partner_name
	var explanation := _string_or_empty(event.get("explanation", ""))
	if not explanation.is_empty():
		line += " — %s" % explanation
	var goal_parts := _format_goal_parts(_string_or_empty(event.get("hero_id", "")), event.get("goals_progressed", []), event.get("goals_completed", []), heroes)
	if not goal_parts.is_empty():
		line += " (%s)" % "; ".join(goal_parts)
	return line

func format_commander_action(result: Dictionary, heroes: Array = []) -> String:
	var action_key := _string_or_empty(result.get("action", ""))
	var action_label := String(COMMANDER_ACTION_LABELS.get(action_key, action_key))
	if action_label.is_empty():
		action_label = "действие"
	var hero_name := _string_or_empty(result.get("hero_name", "")).strip_edges()
	if hero_name.is_empty():
		hero_name = "Герой"
	var line := "Командир: %s — %s." % [action_label, hero_name]
	var extras: Array[String] = []
	var state_text := _format_state_changes(result.get("state_changes", {}))
	if not state_text.is_empty():
		extras.append("Состояние: %s." % state_text)
	var goal_parts := _format_goal_parts(_string_or_empty(result.get("hero_id", "")), result.get("goals_progressed", []), result.get("goals_completed", []), heroes)
	if not goal_parts.is_empty():
		extras.append("Цели: %s." % "; ".join(goal_parts))
	if bool(result.get("memory_added", false)):
		extras.append("Запись добавлена в память.")
	if extras.is_empty():
		return line
	return "%s %s" % [line, " ".join(extras)]

func commander_failure_label(reason: String) -> String:
	if COMMANDER_FAILURE_LABELS.has(reason):
		return String(COMMANDER_FAILURE_LABELS[reason])
	return reason

func guild_failure_label(reason: String) -> String:
	return String(GUILD_FAILURE_LABELS.get(reason, reason))

func _format_state_changes(raw: Variant) -> String:
	if typeof(raw) != TYPE_DICTIONARY:
		return ""
	var changes: Dictionary = raw
	var parts: Array[String] = []
	var state_labels: Dictionary = HeroLifeFormatter.STATE_LABELS
	for key in state_labels.keys():
		if not changes.has(key) or not _is_number(changes[key]):
			continue
		var delta := int(changes[key])
		if delta == 0:
			continue
		parts.append("%s %s" % [String(state_labels[key]), ("+%d" % delta) if delta > 0 else str(delta)])
	for key in changes.keys():
		if state_labels.has(key) or not _is_number(changes[key]):
			continue
		var delta := int(changes[key])
		if delta != 0:
			parts.append("%s %s" % [String(key), ("+%d" % delta) if delta > 0 else str(delta)])
	return ", ".join(parts)

func _format_goal_parts(hero_id: String, raw_progressed: Variant, raw_completed: Variant, heroes: Array) -> Array[String]:
	var goal_parts: Array[String] = []
	var handled_completed := {}
	if typeof(raw_progressed) == TYPE_ARRAY:
		for entry in (raw_progressed as Array):
			if typeof(entry) != TYPE_DICTIONARY:
				continue
			var goal_entry: Dictionary = entry
			var goal_id := _string_or_empty(goal_entry.get("id", ""))
			var goal_title := _goal_title_for_event(hero_id, goal_id, heroes)
			if bool(goal_entry.get("completed", false)):
				handled_completed[goal_id] = true
				goal_parts.append("цель «%s» выполнена" % goal_title)
			else:
				goal_parts.append("цель «%s»: %d%%" % [goal_title, int(goal_entry.get("progress", 0))])
	if typeof(raw_completed) == TYPE_ARRAY:
		for entry in (raw_completed as Array):
			if typeof(entry) != TYPE_STRING:
				continue
			var completed_id := String(entry)
			if handled_completed.has(completed_id):
				continue
			handled_completed[completed_id] = true
			goal_parts.append("цель «%s» выполнена" % _goal_title_for_event(hero_id, completed_id, heroes))
	return goal_parts

func _goal_title_for_event(hero_id: String, goal_id: String, heroes: Array) -> String:
	var goal_title := _goal_title_by_id(hero_id, goal_id, heroes)
	if goal_title.is_empty():
		goal_title = goal_id
	if goal_title.is_empty():
		goal_title = "Без названия"
	return goal_title

func _hero_name_by_id(heroes: Array, hero_id: String) -> String:
	for hero in heroes:
		if typeof(hero) != TYPE_DICTIONARY:
			continue
		if String((hero as Dictionary).get("id", "")) == hero_id:
			return String((hero as Dictionary).get("name", ""))
	return ""

func _goal_title_by_id(hero_id: String, goal_id: String, heroes: Array) -> String:
	for hero in heroes:
		if typeof(hero) != TYPE_DICTIONARY:
			continue
		if String((hero as Dictionary).get("id", "")) != hero_id:
			continue
		var raw_life: Variant = (hero as Dictionary).get("life", null)
		if typeof(raw_life) != TYPE_DICTIONARY:
			return ""
		var raw_goals: Variant = (raw_life as Dictionary).get("goals", [])
		if typeof(raw_goals) != TYPE_ARRAY:
			return ""
		for goal in (raw_goals as Array):
			if typeof(goal) == TYPE_DICTIONARY and String((goal as Dictionary).get("id", "")) == goal_id:
				return String((goal as Dictionary).get("title", ""))
		return ""
	return ""

func _string_or_empty(value: Variant) -> String:
	if typeof(value) == TYPE_STRING:
		return String(value)
	return ""

func _is_number(value: Variant) -> bool:
	return typeof(value) == TYPE_INT or typeof(value) == TYPE_FLOAT
