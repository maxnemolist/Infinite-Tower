extends RefCounted

## Доменный помощник экипировки (этап 5 D&D-слоя, первый срез).
## Считает боевые модификаторы от надетых предметов `hero.rpg.equipment`
## (слоты weapon/armor; trinket в срезе не даёт боевых эффектов):
## - оружие: бонус к урону = среднее значение `damage_dice` (floor);
## - броня: бонус к защите = max(0, base_ac - 10);
## - щит: бонус к защите = defense_bonus из каталога.
## Не зависит от UI/файлов; при отсутствии/невалидности `rpg` или каталогов
## возвращает {} (старые боевые характеристики сохраняются).
## Предусловие: `catalogs` — результат `RpgCatalogLoader.load_all()`.

const RpgProfileModel = preload("res://scripts/domain/rpg/rpg_profile_model.gd")

var _profile_model = RpgProfileModel.new()
var _dice_regex := RegEx.new()
var _dice_regex_ready := false

func _init() -> void:
	_dice_regex_ready = _dice_regex.compile("^([1-9][0-9]{0,2})d([1-9][0-9]{0,2})([+-][0-9]{1,5})?$") == OK

func equipment_modifiers(hero: Variant, catalogs: Dictionary) -> Dictionary:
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
		"equipment rpg"
	)
	if not bool(validation["ok"]):
		return {}
	var profile: Dictionary = validation["profile"]
	var equipment: Dictionary = profile.get("equipment", {})
	var items := _index_items(catalogs)
	var result := {
		"attack_bonus": 0,
		"defense_bonus": 0,
		"weapon_id": "",
		"weapon_name": "",
		"weapon_damage_dice": "",
		"weapon_damage_type": "",
		"armor_id": "",
		"armor_name": ""
	}
	if equipment.has("weapon"):
		var weapon_id := String(equipment["weapon"])
		if items.has(weapon_id):
			var weapon: Dictionary = items[weapon_id]
			if String(weapon.get("item_type", "")) == "weapon":
				var damage_dice := String(weapon.get("damage_dice", ""))
				result["attack_bonus"] = dice_average(damage_dice)
				result["weapon_id"] = weapon_id
				result["weapon_name"] = String(weapon.get("name", weapon_id))
				result["weapon_damage_dice"] = damage_dice
				result["weapon_damage_type"] = String(weapon.get("damage_type", ""))
	if equipment.has("armor"):
		var armor_id := String(equipment["armor"])
		if items.has(armor_id):
			var armor: Dictionary = items[armor_id]
			var item_type := String(armor.get("item_type", ""))
			var defense_bonus := 0
			if item_type == "armor":
				defense_bonus = maxi(0, int(armor.get("base_ac", 10)) - 10)
			elif item_type == "shield":
				defense_bonus = maxi(0, int(armor.get("defense_bonus", 0)))
			if item_type == "armor" or item_type == "shield":
				result["defense_bonus"] = defense_bonus
				result["armor_id"] = armor_id
				result["armor_name"] = String(armor.get("name", armor_id))
	return result

func dice_average(expression: String) -> int:
	if not _dice_regex_ready:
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
	var average := int(floor(float(dice_count) * float(dice_sides + 1) / 2.0)) + modifier
	return maxi(0, average)

func _index_items(catalogs: Dictionary) -> Dictionary:
	var result := {}
	var raw: Variant = catalogs.get("items", null)
	if typeof(raw) != TYPE_ARRAY:
		return result
	for entry in (raw as Array):
		if typeof(entry) == TYPE_DICTIONARY and typeof(entry.get("id")) == TYPE_STRING:
			result[String(entry["id"]).strip_edges()] = entry
	return result
