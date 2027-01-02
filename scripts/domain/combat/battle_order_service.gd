extends RefCounted
## Боевые приказы отряду (этап N4a, V2.1; docs/BATTLE_ORDERS.md).
##
## Слой: Domain. Чистые данные и детерминированные правила без Node/UI/файлов/
## времени/RNG. Пять типов приказов:
## - `focus_target`      — «Атаковать приоритетную цель» (цель/враг или первая живая);
## - `protect_ally`      — «Защищать союзника» (союзник или самый уязвимый);
## - `hold_position`     — «Удерживать позицию» (оборона, осторожные решения);
## - `retreat_regroup`   — «Отступить и перегруппироваться» (выживание, лечение);
## - `free_tactics`      — «Свободная тактика» (сброс к обычному поведению).
##
## Приказ — необязательный модификатор решений (цель/способность/заклинание/
## расходник/защита), а не ручное управление. Здесь же — правила объяснимых
## отказов героя: только по личности/состоянию/отношениям/обстоятельствам, без
## случайности и саботажа; не чаще одного отказа на героя за бой; при HP < 20%
## приказ исполняется всегда; герой без `life` использует нейтральный профиль.

const CharacterLifeModel = preload("res://scripts/domain/character/character_life_model.gd")

const ORDER_FOCUS_TARGET := "focus_target"
const ORDER_PROTECT_ALLY := "protect_ally"
const ORDER_HOLD_POSITION := "hold_position"
const ORDER_RETREAT_REGROUP := "retreat_regroup"
const ORDER_FREE_TACTICS := "free_tactics"

const ORDER_IDS: Array[String] = [
	ORDER_FOCUS_TARGET,
	ORDER_PROTECT_ALLY,
	ORDER_HOLD_POSITION,
	ORDER_RETREAT_REGROUP,
	ORDER_FREE_TACTICS,
]

const ORDER_NAMES := {
	ORDER_FOCUS_TARGET: "Атаковать приоритетную цель",
	ORDER_PROTECT_ALLY: "Защищать союзника",
	ORDER_HOLD_POSITION: "Удерживать позицию",
	ORDER_RETREAT_REGROUP: "Отступить и перегруппироваться",
	ORDER_FREE_TACTICS: "Свободная тактика",
}

# Критическое состояние: при HP ниже 20% от максимума герой не отказывает.
const CRITICAL_HP_RATIO := 0.2

# Объяснимые пороги отказов (детерминированные, только крайние черты/отношения).
const RETREAT_DEVOTION_THRESHOLD := 65
const RETREAT_DEVOTION_ALONE_THRESHOLD := 85
const RETREAT_WOUNDED_ALLY_RATIO := 0.4
const HOLD_RECKLESS_CAUTION_MAX := 30
const HOLD_RECKLESS_AMBITION_MIN := 65
const HOLD_RECKLESS_COURAGE_MIN := 75
const FOCUS_INDEPENDENCE_MIN := 75
const FOCUS_DISCIPLINE_MAX := 35
const FOCUS_COMMANDER_TRUST_MAX := 35
const PROTECT_DISTRUST_TRUST_MAX := 25
const PROTECT_DISTRUST_TENSION_MIN := 60
const PROTECT_DISTRUST_EMPATHY_MAX := 35
const PROTECT_DISTRUST_LOYALTY_MAX := 40

const REFUSAL_REASON_LABELS := {
	"no_abandon_allies": "не бросает союзника в опасности",
	"too_reckless": "слишком решителен и неосторожен для обороны",
	"distrusts_command": "не доверяет приказу командира",
	"distrusts_ally": "не доверяет союзнику",
	"unknown_order": "неизвестный приказ",
}

static func normalize_order_id(raw: String) -> String:
	var text := raw.strip_edges().to_lower()
	match text:
		"focus_target", "focus", "focus_order", "commander_focus_order":
			return ORDER_FOCUS_TARGET
		"protect_ally", "protect":
			return ORDER_PROTECT_ALLY
		"hold_position", "hold":
			return ORDER_HOLD_POSITION
		"retreat_regroup", "retreat":
			return ORDER_RETREAT_REGROUP
		"free_tactics", "free", "reset":
			return ORDER_FREE_TACTICS
	return ""

static func order_name(order_id: String) -> String:
	return String(ORDER_NAMES.get(order_id, order_id))

static func target_kind(order_id: String) -> String:
	match order_id:
		ORDER_FOCUS_TARGET:
			return "enemy"
		ORDER_PROTECT_ALLY:
			return "ally"
	return ""

static func refusal_reason_label(reason: String) -> String:
	return String(REFUSAL_REASON_LABELS.get(reason, reason))

static func order_explanation(order_id: String, target_name: String = "") -> String:
	var target_text := target_name.strip_edges()
	match order_id:
		ORDER_FOCUS_TARGET:
			if target_text.is_empty():
				return "Сосредоточить атаки на приоритетной цели (первая доступная)."
			return "Сосредоточить атаки на цели: %s." % target_text
		ORDER_PROTECT_ALLY:
			if target_text.is_empty():
				return "Прикрывать самого уязвимого союзника."
			return "Прикрывать союзника: %s." % target_text
		ORDER_HOLD_POSITION:
			return "Держать оборону: защита, лечение и осторожные действия."
		ORDER_RETREAT_REGROUP:
			return "Отойти и перегруппироваться: выживание, лечение, не бросать союзников."
		ORDER_FREE_TACTICS:
			return "Свободная тактика: герои действуют по обстановке."
	return ""

## Оценивает, принимает ли герой приказ. Возвращает:
## `{accepted, refused, reason, explanation, score_factors}`.
## Контекст: `allies` (отряд), `target_id` (разрешённая цель/союзник),
## `hero_already_refused` (герой уже отказывал в этом бою). Детерминированно.
static func evaluate_order(hero: Dictionary, order_type: String, context: Dictionary = {}) -> Dictionary:
	var order_id := normalize_order_id(order_type)
	if order_id.is_empty():
		return {
			"accepted": false,
			"refused": false,
			"reason": "unknown_order",
			"explanation": "Неизвестный приказ.",
			"score_factors": {},
		}
	if order_id == ORDER_FREE_TACTICS:
		return _accepted_result("free_tactics", "Свободная тактика: отряд действует по обстановке.", {})
	var hp := int(hero.get("hp", 0))
	var max_hp := maxi(1, int(hero.get("max_hp", maxi(1, hp))))
	if hp <= 0:
		return _accepted_result("accepted", _accept_explanation(order_id), {"hp_ratio": 0.0})
	var hp_ratio := clampf(float(hp) / float(max_hp), 0.0, 1.0)
	if hp_ratio < CRITICAL_HP_RATIO:
		return _accepted_result(
			"critical_hp",
			"Критическое состояние (HP ниже 20%%): приказ исполняется без отказа.",
			{"hp_ratio": hp_ratio, "critical_hp": 1}
		)
	if bool(context.get("hero_already_refused", false)):
		return _accepted_result("already_refused", "Герой уже отказывался в этом бою — теперь принимает приказ.", {"already_refused": 1})
	var model = CharacterLifeModel.new()
	var validation: Dictionary = model.validate(hero.get("life", null), String(hero.get("id", "")))
	var life: Dictionary = validation["life"] if bool(validation.get("ok", false)) else model.default_life()
	var personality: Dictionary = life["personality"]
	var traits: Dictionary = personality["traits"]
	var values: Dictionary = personality["values"]
	var state: Dictionary = life["state"]
	var relationships: Dictionary = life["relationships"]
	match order_id:
		ORDER_RETREAT_REGROUP:
			var refusal_retreat := _evaluate_retreat(hero, traits, values, context)
			if not refusal_retreat.is_empty():
				return refusal_retreat
		ORDER_HOLD_POSITION:
			var refusal_hold := _evaluate_hold_position(traits, values)
			if not refusal_hold.is_empty():
				return refusal_hold
		ORDER_FOCUS_TARGET:
			var refusal_focus := _evaluate_focus_target(traits, state)
			if not refusal_focus.is_empty():
				return refusal_focus
		ORDER_PROTECT_ALLY:
			var refusal_protect := _evaluate_protect_ally(hero, traits, values, relationships, context)
			if not refusal_protect.is_empty():
				return refusal_protect
	return _accepted_result(
		"accepted",
		_accept_explanation(order_id),
		{"hp_ratio": hp_ratio, "courage": int(traits.get("courage", 50)), "empathy": int(traits.get("empathy", 50)), "loyalty": int(values.get("loyalty", 50))}
	)

static func _evaluate_retreat(hero: Dictionary, traits: Dictionary, values: Dictionary, context: Dictionary) -> Dictionary:
	var loyalty := int(values.get("loyalty", 50))
	var mutual_aid := int(values.get("mutual_aid", 50))
	var empathy := int(traits.get("empathy", 50))
	var devotion := maxi(loyalty, mutual_aid)
	var hero_id := String(hero.get("id", ""))
	var other_living := 0
	var wounded_other := false
	var raw_allies: Variant = context.get("allies", [])
	if typeof(raw_allies) == TYPE_ARRAY:
		for raw_ally in (raw_allies as Array):
			if typeof(raw_ally) != TYPE_DICTIONARY:
				continue
			var ally: Dictionary = raw_ally
			var ally_id := String(ally.get("id", ""))
			if ally_id == hero_id:
				continue
			if int(ally.get("hp", 0)) <= 0 or not bool(ally.get("alive", true)):
				continue
			other_living += 1
			var ally_max_hp := maxi(1, int(ally.get("max_hp", 1)))
			if float(int(ally.get("hp", 0))) / float(ally_max_hp) < RETREAT_WOUNDED_ALLY_RATIO:
				wounded_other = true
	var refuses := devotion >= RETREAT_DEVOTION_THRESHOLD and other_living > 0 and (wounded_other or devotion >= RETREAT_DEVOTION_ALONE_THRESHOLD)
	if not refuses:
		return {}
	return _refused_result("no_abandon_allies", "Не бросает союзника в опасности.", {
		"loyalty": loyalty,
		"mutual_aid": mutual_aid,
		"empathy": empathy,
		"devotion": devotion,
		"threshold": RETREAT_DEVOTION_THRESHOLD,
		"wounded_ally": wounded_other,
		"other_allies": other_living,
	})

static func _evaluate_hold_position(traits: Dictionary, _values: Dictionary) -> Dictionary:
	var caution := int(traits.get("caution", 50))
	var ambition := int(traits.get("ambition", 50))
	var courage := int(traits.get("courage", 50))
	var reckless := caution <= HOLD_RECKLESS_CAUTION_MAX and (ambition >= HOLD_RECKLESS_AMBITION_MIN or courage >= HOLD_RECKLESS_COURAGE_MIN)
	if not reckless:
		return {}
	return _refused_result("too_reckless", "Слишком решителен и неосторожен, чтобы отсиживаться в обороне.", {
		"caution": caution,
		"ambition": ambition,
		"courage": courage,
		"caution_max": HOLD_RECKLESS_CAUTION_MAX,
	})

static func _evaluate_focus_target(traits: Dictionary, state: Dictionary) -> Dictionary:
	var independence := int(traits.get("independence", 50))
	var discipline := int(traits.get("discipline", 50))
	var commander_trust := int(state.get("trust_in_commander", 50))
	var distrusts := independence >= FOCUS_INDEPENDENCE_MIN and discipline <= FOCUS_DISCIPLINE_MAX and commander_trust <= FOCUS_COMMANDER_TRUST_MAX
	if not distrusts:
		return {}
	return _refused_result("distrusts_command", "Слишком независим и не доверяет приказу командира.", {
		"independence": independence,
		"discipline": discipline,
		"trust_in_commander": commander_trust,
		"independence_min": FOCUS_INDEPENDENCE_MIN,
	})

static func _evaluate_protect_ally(hero: Dictionary, traits: Dictionary, values: Dictionary, relationships: Dictionary, context: Dictionary) -> Dictionary:
	var hero_id := String(hero.get("id", ""))
	var target_id := String(context.get("target_id", "")).strip_edges()
	if target_id.is_empty() or target_id == hero_id:
		return {}
	var empathy := int(traits.get("empathy", 50))
	var loyalty := int(values.get("loyalty", 50))
	var trust := 50
	var tension := 0
	var rivalry := 0
	var raw_rel: Variant = relationships.get(target_id, null)
	if typeof(raw_rel) == TYPE_DICTIONARY:
		var rel: Dictionary = raw_rel
		trust = int(rel.get("trust", 50))
		tension = int(rel.get("tension", 0))
		rivalry = int(rel.get("rivalry", 0))
	var distrusts := trust <= PROTECT_DISTRUST_TRUST_MAX \
		and (tension >= PROTECT_DISTRUST_TENSION_MIN or rivalry >= PROTECT_DISTRUST_TENSION_MIN) \
		and empathy <= PROTECT_DISTRUST_EMPATHY_MAX \
		and loyalty <= PROTECT_DISTRUST_LOYALTY_MAX
	if not distrusts:
		return {}
	return _refused_result("distrusts_ally", "Не доверяет этому союзнику и не станет его прикрывать.", {
		"target_trust": trust,
		"target_tension": tension,
		"target_rivalry": rivalry,
		"empathy": empathy,
		"loyalty": loyalty,
		"trust_max": PROTECT_DISTRUST_TRUST_MAX,
	})

static func _accept_explanation(order_id: String) -> String:
	match order_id:
		ORDER_FOCUS_TARGET:
			return "Приказ принят: атаковать приоритетную цель."
		ORDER_PROTECT_ALLY:
			return "Приказ принят: прикрывать союзника."
		ORDER_HOLD_POSITION:
			return "Приказ принят: удерживать позицию."
		ORDER_RETREAT_REGROUP:
			return "Приказ принят: отойти и перегруппироваться."
		ORDER_FREE_TACTICS:
			return "Свободная тактика: герой действует по обстановке."
	return "Приказ принят."

static func _accepted_result(reason: String, explanation: String, factors: Dictionary) -> Dictionary:
	return {
		"accepted": true,
		"refused": false,
		"reason": reason,
		"explanation": explanation,
		"score_factors": factors,
	}

static func _refused_result(reason: String, explanation: String, factors: Dictionary) -> Dictionary:
	return {
		"accepted": false,
		"refused": true,
		"reason": reason,
		"explanation": explanation,
		"score_factors": factors,
	}
