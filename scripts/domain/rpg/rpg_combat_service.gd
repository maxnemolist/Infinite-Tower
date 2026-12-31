extends RefCounted

## Доменный помощник боевой адаптации RPG-профиля (этап 4: первый срез + лечение).
## Поддерживает активные способности:
## - ability_second_wind (Воин: лечение 1d10, 2 применения);
## - ability_action_surge (Воин: одна дополнительная атака, 1 применение);
## - ability_mending_prayer (Поддержка: лечение 1d4, 2 применения);
## - ability_lay_on_hands (Страж: лечение 1d8, 1 применение).
## Пассивные и rest-способности (favored_enemy, improved_critical, extra_attack,
## colossus_slayer, hearth_ward, arcane_recovery) пока не подключены (TD-43).
## Не зависит от UI/файлов; при отсутствии/невалидности `hero.rpg` или каталогов
## возвращает пустое состояние (старое поведение боя сохраняется).
## Предусловие: `catalogs` — результат `RpgCatalogLoader.load_all()`.

const RpgProfileModel = preload("res://scripts/domain/rpg/rpg_profile_model.gd")
const SUPPORTED_ABILITY_IDS := [
	"ability_second_wind",
	"ability_action_surge",
	"ability_mending_prayer",
	"ability_lay_on_hands"
]

var _profile_model = RpgProfileModel.new()
var _dice_regex := RegEx.new()
var _dice_regex_ready := false

func _init() -> void:
	_dice_regex_ready = _dice_regex.compile("^([1-9][0-9]{0,2})d([1-9][0-9]{0,2})([+-][0-9]{1,5})?$") == OK

func ability_state(hero: Variant, catalogs: Dictionary) -> Dictionary:
	if typeof(hero) != TYPE_DICTIONARY or catalogs.is_empty():
		return {}
	var hero_dict: Dictionary = hero
	var raw_rpg: Variant = hero_dict.get("rpg", null)
	if typeof(raw_rpg) != TYPE_DICTIONARY:
		return {}
	var validation: Dictionary = _profile_model.validate(
		raw_rpg,
		catalogs,
		hero_dict.get("level", null),
		"combat rpg"
	)
	if not bool(validation["ok"]):
		return {}
	var profile: Dictionary = validation["profile"]
	var abilities_catalog := _index_abilities(catalogs)
	var state := {}
	for ability_value in (profile.get("abilities", []) as Array):
		var ability_id := String(ability_value)
		if not SUPPORTED_ABILITY_IDS.has(ability_id):
			continue
		if not abilities_catalog.has(ability_id):
			continue
		var entry: Dictionary = abilities_catalog[ability_id]
		var raw_effects: Variant = entry.get("effects", [])
		if typeof(raw_effects) != TYPE_ARRAY:
			continue
		var uses_per_rest := maxi(1, int(entry.get("uses_per_rest", 1)))
		var effects: Array = []
		for effect in (raw_effects as Array):
			if typeof(effect) == TYPE_DICTIONARY:
				effects.append((effect as Dictionary).duplicate(true))
		state[ability_id] = {
			"id": ability_id,
			"name": String(entry.get("name", ability_id)),
			"activation": String(entry.get("activation", "passive")),
			"uses_per_rest": uses_per_rest,
			"uses_remaining": uses_per_rest,
			"effects": effects
		}
	return state

func roll_dice(expression: String, rng: RandomNumberGenerator) -> int:
	if rng == null or not _dice_regex_ready:
		return 0
	var match_result := _dice_regex.search(expression.strip_edges())
	if match_result == null:
		return 0
	var dice_count := int(match_result.get_string(1))
	var dice_sides := int(match_result.get_string(2))
	var modifier := 0
	var modifier_text := match_result.get_string(3)
	if not modifier_text.is_empty():
		modifier = int(modifier_text)
	var total := modifier
	for _index in range(dice_count):
		total += rng.randi_range(1, dice_sides)
	return total

func heal_roll(ability_entry: Dictionary, rng: RandomNumberGenerator) -> int:
	var effects: Variant = ability_entry.get("effects", [])
	if typeof(effects) != TYPE_ARRAY:
		return 0
	for effect in (effects as Array):
		if typeof(effect) != TYPE_DICTIONARY:
			continue
		var effect_dict: Dictionary = effect
		if String(effect_dict.get("type", "")) != "heal":
			continue
		var expression := String(effect_dict.get("value", ""))
		var amount := roll_dice(expression, rng)
		if amount > 0:
			return amount
	return 0

func _index_abilities(catalogs: Dictionary) -> Dictionary:
	var result := {}
	var raw: Variant = catalogs.get("class_abilities", null)
	if typeof(raw) != TYPE_ARRAY:
		return result
	for entry in (raw as Array):
		if typeof(entry) == TYPE_DICTIONARY and typeof(entry.get("id")) == TYPE_STRING:
			result[String(entry["id"]).strip_edges()] = entry
	return result
