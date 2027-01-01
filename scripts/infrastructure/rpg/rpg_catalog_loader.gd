extends RefCounted

## Валидируемый загрузчик RPG-каталогов `data/rpg/*` (D&D-inspired слой).
## Runtime-зависимости от DND_Master_AI нет: читаются только собственные JSON
## каталоги, manifest с контрольными суммами и метаданными источников.

const DEFAULT_BASE_DIR := "res://data/rpg"
const SUPPORTED_MANIFEST_SCHEMA_VERSION := 1
const SUPPORTED_CATALOG_SCHEMA_VERSION := 1
# Full dnd.su import (этап 35): каталоги содержат полный справочник
# (заклинания >500, монстры >2600, предметы >900), поэтому лимит на каталог
# поднят с 128 до 4096 записей.
const MAX_ENTRIES := 4096

const CATALOG_ORDER := [
	"abilities",
	"skills",
	"races",
	"classes",
	"subclasses",
	"backgrounds",
	"class_abilities",
	"spells",
	"items",
	"monsters",
	"conditions",
	"feats",
	"progression",
]
const VALIDATION_ORDER := [
	"abilities",
	"skills",
	"conditions",
	"spells",
	"class_abilities",
	"races",
	"items",
	"classes",
	"subclasses",
	"backgrounds",
	"monsters",
	"feats",
	"progression",
]
const EXPECTED_FILES := {
	"abilities": "abilities.json",
	"skills": "skills.json",
	"races": "races.json",
	"classes": "classes.json",
	"subclasses": "subclasses.json",
	"backgrounds": "backgrounds.json",
	"class_abilities": "class_abilities.json",
	"spells": "spells.json",
	"items": "items.json",
	"monsters": "monsters.json",
	"conditions": "conditions.json",
	"feats": "feats.json",
	"progression": "progression.json",
}

const ABILITY_IDS := ["STR", "DEX", "CON", "INT", "WIS", "CHA"]
const SIZES := ["tiny", "small", "medium", "large", "huge", "gargantuan"]
const DAMAGE_TYPES := [
	"slashing", "piercing", "bludgeoning", "fire", "cold", "lightning",
	"thunder", "poison", "acid", "psychic", "radiant", "necrotic", "force",
]
const SCHOOLS := [
	"evocation", "abjuration", "divination", "enchantment", "conjuration",
	"transmutation", "necromancy", "illusion",
]
const CASTING_TIMES := ["action", "bonus_action", "reaction"]
const ACTIVATIONS := ["passive", "action", "bonus_action", "reaction", "rest", "free"]
const ITEM_TYPES := [
	"weapon", "armor", "shield", "potion", "adventuring_gear", "ammunition",
	"wondrous_item", "magic_weapon", "magic_armor", "ring", "rod", "staff", "wand",
	"scroll", "tool",
]
const WEAPON_CATEGORIES := ["simple_melee", "martial_melee", "simple_ranged", "martial_ranged"]
const ARMOR_CATEGORIES := ["light", "medium", "heavy"]
const WEAPON_PROPERTIES := [
	"finesse", "light", "thrown", "versatile", "heavy", "two_handed", "ammunition", "reach",
]
const RARITIES := ["common", "uncommon", "rare", "very_rare", "legendary", "artifact", "varies"]
const MONSTER_TIERS := ["minion", "elite", "boss"]
const ATTACK_RANGE_TYPES := ["melee", "ranged", "reach"]
const SPELL_COMPONENTS := ["V", "S", "M"]
const ASI_LEVELS := [4, 8, 12, 16, 19]
const SENSES := ["darkvision", "blindsight", "tremorsense", "truesight"]
const ACTION_GRANTS := ["extra_action", "extra_bonus_action", "extra_reaction"]
const RESOURCE_GRANTS := ["spell_slot"]
const SAVE_ADVANTAGE_KEYWORDS := ["charmed", "frightened", "poison", "spell", "magic"]
const EXPERTISE_CONDITIONS := ["stonework"]

const EFFECT_FIELDS := {
	"skill_proficiency": ["type", "value", "note"],
	"skill_bonus": ["type", "value", "amount", "note"],
	"condition_apply": ["type", "value", "note"],
	"spell_grant": ["type", "value", "note"],
	"spellcasting": ["type", "value"],
	"heal": ["type", "value", "note"],
	"damage_bonus": ["type", "value", "note"],
	"defense_bonus": ["type", "amount", "note"],
	"attack_bonus": ["type", "amount", "note"],
	"extra_attack": ["type", "amount", "note"],
	"movement": ["type", "amount", "note"],
	"critical_range": ["type", "amount", "note"],
	"heal_bonus": ["type", "amount", "note"],
	"action_grant": ["type", "value", "amount", "note"],
	"resource_grant": ["type", "value", "amount", "note"],
	"skill_choice": ["type", "value", "amount", "note"],
	"save_advantage": ["type", "value", "note"],
	"attack_advantage": ["type", "note"],
	"attack_disadvantage": ["type", "note"],
	"damage_resistance": ["type", "value", "note"],
	"sense": ["type", "value", "amount", "note"],
	"expertise_conditional": ["type", "value", "note"],
	"reroll_nat1": ["type", "amount", "note"],
	"movement_through_larger": ["type", "amount", "note"],
	"relentless_endurance": ["type", "amount", "note"],
	"savage_attacks": ["type", "amount", "note"],
	"flight": ["type", "amount", "note"],
	"cantrip": ["type", "value", "note"],
	"rule_note": ["type", "note"],
	"self_damage": ["type", "amount", "note"],
}
const REF_EFFECT_CATALOGS := {
	"skill_proficiency": "skills",
	"skill_bonus": "skills",
	"condition_apply": "conditions",
	"spell_grant": "spells",
	"spellcasting": "abilities",
}
# Эффекты, допустимые только в каталоге `conditions` (исполняются боевым
# runtime-ом состояний): в остальных каталогах отклоняются загрузчиком.
const CONDITION_ONLY_EFFECTS := ["attack_advantage", "attack_disadvantage"]
# Расовые эффекты этапа 34: допустимы только в каталоге `races`.
const RACE_ONLY_EFFECTS := [
	"reroll_nat1", "movement_through_larger", "relentless_endurance", "savage_attacks", "flight", "cantrip",
]
# Эффект этапа 39 (homebrew): цена способности здоровьем — допустим только в
# `class_abilities` (исполняется BattleManager при активной способности).
const CLASS_ABILITY_ONLY_EFFECTS := ["self_damage"]

var last_error := ""


func load_all(base_dir: String = DEFAULT_BASE_DIR) -> Dictionary:
	last_error = ""
	var manifest_path := base_dir.path_join("manifest.json")
	var raw_manifest := _read_json_object(manifest_path, "manifest")
	if not last_error.is_empty():
		return {}
	var manifest := _validate_manifest(raw_manifest)
	if not last_error.is_empty():
		return {}

	var raw_roots := {}
	var summaries := {}
	for summary in manifest["catalogs"]:
		var catalog := String(summary["catalog"])
		var path := base_dir.path_join(String(summary["file"]))
		var root := _load_catalog_file(path, summary)
		if not last_error.is_empty():
			return {}
		raw_roots[catalog] = root
		summaries[catalog] = summary

	# Two-pass: collect all raw IDs first so effects may reference entries from
	# catalogs validated later (e.g. condition_apply in conditions, spell_grant
	# in spells). Any invalid referenced entry fails its own catalog validation.
	var id_sets := _precollect_id_sets(raw_roots)
	var data := {}
	for catalog in VALIDATION_ORDER:
		var validated: Variant = _validate_catalog(catalog, raw_roots[catalog], id_sets)
		if not last_error.is_empty():
			return {}
		data[catalog] = validated
		var count := 0
		if catalog == "progression":
			count = (validated as Dictionary)["levels"].size()
		else:
			count = (validated as Array).size()
		if count != int(summaries[catalog]["entry_count"]):
			_fail("manifest: entry_count для %s (%d) не совпадает с числом записей (%d)" % [
				catalog, int(summaries[catalog]["entry_count"]), count
			])
			return {}

	var progression: Dictionary = data["progression"]
	var max_level := int(progression["max_level"])
	for ability_entry in data["class_abilities"]:
		var min_level := int(ability_entry["min_level"])
		if min_level > max_level:
			_fail("class_abilities.%s.min_level (%d) больше progression.max_level (%d)" % [
				String(ability_entry["id"]), min_level, max_level
			])
			return {}

	var result := {"manifest": manifest}
	for catalog in CATALOG_ORDER:
		result[catalog] = data[catalog]
	return result


func _read_json_object(path: String, label: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return _fail_dict("файл %s не найден: %s" % [label, path])
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return _fail_dict("не удалось открыть %s: %s (код %d)" % [label, path, FileAccess.get_open_error()])
	var bytes := file.get_buffer(file.get_length())
	file.close()
	if bytes.is_empty():
		return _fail_dict("файл %s пуст: %s" % [label, path])
	return _parse_json_object(bytes.get_string_from_utf8(), "%s (%s)" % [label, path])


func _parse_json_object(text: String, label: String) -> Dictionary:
	var json := JSON.new()
	var parse_error := json.parse(text)
	if parse_error != OK:
		return _fail_dict("ошибка JSON в %s (строка %d): %s" % [
			label, json.get_error_line(), json.get_error_message()
		])
	var data: Variant = json.data
	if typeof(data) != TYPE_DICTIONARY:
		return _fail_dict("корень %s должен быть объектом" % label)
	return data


func _load_catalog_file(path: String, summary: Dictionary) -> Dictionary:
	if not FileAccess.file_exists(path):
		return _fail_dict("файл каталога не найден: %s" % path)
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return _fail_dict("не удалось открыть каталог %s (код %d)" % [path, FileAccess.get_open_error()])
	var bytes := file.get_buffer(file.get_length())
	file.close()
	if bytes.is_empty():
		return _fail_dict("файл каталога пуст: %s" % path)
	var actual_hash := _sha256_hex(bytes)
	if actual_hash.is_empty():
		return _fail_dict("не удалось вычислить sha256 для %s" % path)
	if actual_hash != String(summary["sha256"]):
		return _fail_dict("контрольная сумма %s не совпадает с manifest (ожидалось %s, получено %s)" % [
			path, String(summary["sha256"]), actual_hash
		])
	var root := _parse_json_object(bytes.get_string_from_utf8(), "%s (%s)" % [String(summary["catalog"]), path])
	if not last_error.is_empty():
		return {}
	var catalog := String(summary["catalog"])
	if not _is_integral_number(root.get("schema_version")) or int(root.get("schema_version")) != int(summary["schema_version"]):
		return _fail_dict("%s: schema_version не совпадает с manifest" % path)
	if typeof(root.get("catalog")) != TYPE_STRING or String(root.get("catalog")) != catalog:
		return _fail_dict("%s: поле catalog должно быть %s" % [path, catalog])
	return root


func _sha256_hex(bytes: PackedByteArray) -> String:
	var context := HashingContext.new()
	if context.start(HashingContext.HASH_SHA256) != OK:
		return ""
	if context.update(bytes) != OK:
		return ""
	var digest := context.finish()
	return digest.hex_encode()


func _validate_manifest(raw: Dictionary) -> Dictionary:
	var label := "manifest"
	var allowed := ["schema_version", "content_version", "generated_by", "sources", "catalogs"]
	if not _check_keys(raw, allowed, allowed, label):
		return {}
	if not _is_integral_number(raw["schema_version"]) or int(raw["schema_version"]) != SUPPORTED_MANIFEST_SCHEMA_VERSION:
		return _fail_dict("%s: неподдерживаемая schema_version" % label)
	if not _is_nonempty_string(raw["content_version"]):
		return _fail_dict("%s: content_version должен быть непустой строкой" % label)
	if not _is_nonempty_string(raw["generated_by"]):
		return _fail_dict("%s: generated_by должен быть непустой строкой" % label)
	var raw_sources: Variant = raw["sources"]
	if typeof(raw_sources) != TYPE_ARRAY or (raw_sources as Array).is_empty():
		return _fail_dict("%s: sources должен быть непустым массивом" % label)
	var sources: Array = []
	for index in range((raw_sources as Array).size()):
		var raw_source: Variant = (raw_sources as Array)[index]
		var source_label := "%s.sources[%d]" % [label, index]
		if typeof(raw_source) != TYPE_DICTIONARY:
			return _fail_dict("%s должен быть объектом" % source_label)
		var source: Dictionary = raw_source
		var source_allowed := ["name", "repository", "rights", "commit", "license", "file_sha256"]
		var source_required := ["name", "repository", "rights"]
		if not _check_keys(source, source_allowed, source_required, source_label):
			return {}
		var normalized_source := {}
		for field in source_required:
			if not _is_nonempty_string(source[field]):
				return _fail_dict("%s.%s должен быть непустой строкой" % [source_label, field])
			normalized_source[field] = String(source[field]).strip_edges()
		for field in ["commit", "license"]:
			if source.has(field):
				if not _is_nonempty_string(source[field]):
					return _fail_dict("%s.%s должен быть непустой строкой" % [source_label, field])
				normalized_source[field] = String(source[field]).strip_edges()
		if source.has("file_sha256"):
			var raw_hashes: Variant = source["file_sha256"]
			if typeof(raw_hashes) != TYPE_DICTIONARY or (raw_hashes as Dictionary).is_empty():
				return _fail_dict("%s.file_sha256 должен быть непустым объектом" % source_label)
			var normalized_hashes := {}
			for file_path in (raw_hashes as Dictionary).keys():
				if not _is_nonempty_string(file_path):
					return _fail_dict("%s.file_sha256: путь файла должен быть непустой строкой" % source_label)
				var hash_value: Variant = (raw_hashes as Dictionary)[file_path]
				if not _is_sha256(hash_value):
					return _fail_dict("%s.file_sha256.%s должен быть sha256 в нижнем регистре" % [source_label, String(file_path)])
				normalized_hashes[String(file_path).strip_edges()] = String(hash_value)
			normalized_source["file_sha256"] = normalized_hashes
		sources.append(normalized_source)

	var has_owner_source := false
	var has_mit_license := false
	for source in sources:
		if String(source["name"]) == "DND_Master_AI":
			has_owner_source = true
		if String(source.get("license", "")) == "MIT":
			has_mit_license = true
	if not has_owner_source:
		return _fail_dict("%s.sources: отсутствует источник DND_Master_AI" % label)
	if not has_mit_license:
		return _fail_dict("%s.sources: отсутствует MIT-атрибуция (RealmAI)" % label)

	var raw_catalogs: Variant = raw["catalogs"]
	if typeof(raw_catalogs) != TYPE_ARRAY:
		return _fail_dict("%s: catalogs должен быть массивом" % label)
	var catalog_array: Array = raw_catalogs
	if catalog_array.size() != CATALOG_ORDER.size():
		return _fail_dict("%s: catalogs должен перечислять все %d каталогов" % [label, CATALOG_ORDER.size()])
	var seen := {}
	var catalogs: Array = []
	for index in range(catalog_array.size()):
		var raw_entry: Variant = catalog_array[index]
		var entry_label := "%s.catalogs[%d]" % [label, index]
		if typeof(raw_entry) != TYPE_DICTIONARY:
			return _fail_dict("%s должен быть объектом" % entry_label)
		var entry: Dictionary = raw_entry
		var entry_allowed := ["catalog", "file", "schema_version", "entry_count", "sha256"]
		if not _check_keys(entry, entry_allowed, entry_allowed, entry_label):
			return {}
		if not _is_nonempty_string(entry["catalog"]):
			return _fail_dict("%s.catalog должен быть непустой строкой" % entry_label)
		var catalog := String(entry["catalog"]).strip_edges()
		if not EXPECTED_FILES.has(catalog):
			return _fail_dict("%s: неизвестный каталог %s" % [entry_label, catalog])
		if seen.has(catalog):
			return _fail_dict("%s: дублирующийся каталог %s" % [entry_label, catalog])
		seen[catalog] = true
		if typeof(entry["file"]) != TYPE_STRING or String(entry["file"]) != EXPECTED_FILES[catalog]:
			return _fail_dict("%s: file для %s должен быть %s" % [entry_label, catalog, EXPECTED_FILES[catalog]])
		if not _is_integral_number(entry["schema_version"]) or int(entry["schema_version"]) != SUPPORTED_CATALOG_SCHEMA_VERSION:
			return _fail_dict("%s: неподдерживаемая schema_version" % entry_label)
		if not _is_integral_number(entry["entry_count"]) or int(entry["entry_count"]) < 1 or int(entry["entry_count"]) > MAX_ENTRIES:
			return _fail_dict("%s: entry_count должен быть целым от 1 до %d" % [entry_label, MAX_ENTRIES])
		if not _is_sha256(entry["sha256"]):
			return _fail_dict("%s: sha256 должен быть 64 hex-символами в нижнем регистре" % entry_label)
		catalogs.append({
			"catalog": catalog,
			"file": String(entry["file"]),
			"schema_version": int(entry["schema_version"]),
			"entry_count": int(entry["entry_count"]),
			"sha256": String(entry["sha256"]),
		})
	for catalog in CATALOG_ORDER:
		if not seen.has(catalog):
			return _fail_dict("%s: отсутствует каталог %s" % [label, catalog])
	return {
		"schema_version": int(raw["schema_version"]),
		"content_version": String(raw["content_version"]).strip_edges(),
		"generated_by": String(raw["generated_by"]).strip_edges(),
		"sources": sources,
		"catalogs": catalogs,
	}


func _validate_catalog(catalog: String, root: Dictionary, id_sets: Dictionary) -> Variant:
	match catalog:
		"abilities":
			return _validate_abilities(root, id_sets)
		"skills":
			return _validate_skills(root, id_sets)
		"conditions":
			return _validate_conditions(root, id_sets)
		"feats":
			return _validate_feats(root, id_sets)
		"spells":
			return _validate_spells(root, id_sets)
		"class_abilities":
			return _validate_class_abilities(root, id_sets)
		"races":
			return _validate_races(root, id_sets)
		"items":
			return _validate_items(root, id_sets)
		"classes":
			return _validate_classes(root, id_sets)
		"subclasses":
			return _validate_subclasses(root, id_sets)
		"backgrounds":
			return _validate_backgrounds(root, id_sets)
		"monsters":
			return _validate_monsters(root, id_sets)
		"progression":
			return _validate_progression(root, id_sets)
	_fail("неизвестный каталог: %s" % catalog)
	return {}


func _validate_abilities(root: Dictionary, _id_sets: Dictionary) -> Variant:
	var label := "abilities"
	if not _check_entries_root(root, label):
		return []
	var raw_entries: Array = root["entries"]
	if raw_entries.size() != ABILITY_IDS.size():
		_fail("%s: ожидается ровно %d характеристик" % [label, ABILITY_IDS.size()])
		return []
	var result: Array[Dictionary] = []
	var seen := {}
	for index in range(raw_entries.size()):
		var entry_label := "%s.entries[%d]" % [label, index]
		var entry := _entry_dict(raw_entries[index], entry_label)
		if not last_error.is_empty():
			return []
		var fields := ["id", "name", "short", "description"]
		if not _check_keys(entry, fields, fields, entry_label):
			return []
		if typeof(entry["id"]) != TYPE_STRING or not ABILITY_IDS.has(String(entry["id"])):
			return _fail_list("%s: недопустимый id характеристики" % entry_label)
		var ability_id := String(entry["id"])
		if seen.has(ability_id):
			return _fail_list("%s: дублирующийся id %s" % [entry_label, ability_id])
		seen[ability_id] = true
		for field in ["name", "short", "description"]:
			if not _is_nonempty_string(entry[field]):
				return _fail_list("%s.%s должен быть непустой строкой" % [entry_label, field])
		result.append({
			"id": ability_id,
			"name": String(entry["name"]).strip_edges(),
			"short": String(entry["short"]).strip_edges(),
			"description": String(entry["description"]).strip_edges(),
		})
	for ability_id in ABILITY_IDS:
		if not seen.has(ability_id):
			return _fail_list("%s: отсутствует характеристика %s" % [label, ability_id])
	return result


func _validate_skills(root: Dictionary, id_sets: Dictionary) -> Variant:
	var label := "skills"
	var raw_entries := _entries_array(root, label)
	if last_error.is_empty() and raw_entries.is_empty():
		_fail("%s: список entries пуст" % label)
	if not last_error.is_empty():
		return []
	var result: Array[Dictionary] = []
	var seen := {}
	for index in range(raw_entries.size()):
		var entry_label := "%s.entries[%d]" % [label, index]
		var entry := _entry_dict(raw_entries[index], entry_label)
		if not last_error.is_empty():
			return []
		var fields := ["id", "name", "ability_id", "description", "tags"]
		if not _check_keys(entry, fields, ["id", "name", "ability_id", "description"], entry_label):
			return []
		if not _check_id(entry, "skill_", entry_label, seen):
			return []
		if not _is_nonempty_string(entry["name"]) or not _is_nonempty_string(entry["description"]):
			return _fail_list("%s: name и description должны быть непустыми строками" % entry_label)
		if not _is_nonempty_string(entry["ability_id"]):
			return _fail_list("%s.ability_id должен быть непустой строкой" % entry_label)
		var ability_id := String(entry["ability_id"]).strip_edges()
		if not id_sets.get("abilities", {}).has(ability_id):
			return _fail_list("%s: неизвестная характеристика %s" % [entry_label, ability_id])
		var tags := _optional_tags(entry, entry_label)
		if not last_error.is_empty():
			return []
		var normalized := {
			"id": String(entry["id"]).strip_edges(),
			"name": String(entry["name"]).strip_edges(),
			"ability_id": ability_id,
			"description": String(entry["description"]).strip_edges(),
		}
		if entry.has("tags"):
			normalized["tags"] = tags
		result.append(normalized)
	return result


func _validate_conditions(root: Dictionary, id_sets: Dictionary) -> Variant:
	var label := "conditions"
	var raw_entries := _entries_array(root, label)
	if last_error.is_empty() and raw_entries.is_empty():
		_fail("%s: список entries пуст" % label)
	if not last_error.is_empty():
		return []
	var result: Array[Dictionary] = []
	var seen := {}
	for index in range(raw_entries.size()):
		var entry_label := "%s.entries[%d]" % [label, index]
		var entry := _entry_dict(raw_entries[index], entry_label)
		if not last_error.is_empty():
			return []
		var fields := ["id", "name", "description", "effects", "stackable", "duration_rounds", "adaptation", "tags"]
		var required := ["id", "name", "description", "effects", "stackable", "duration_rounds"]
		if not _check_keys(entry, fields, required, entry_label):
			return []
		if not _check_id(entry, "condition_", entry_label, seen):
			return []
		if not _is_nonempty_string(entry["name"]) or not _is_nonempty_string(entry["description"]):
			return _fail_list("%s: name и description должны быть непустыми строками" % entry_label)
		var effects := _validate_effects(entry["effects"], entry_label, id_sets, false)
		if not last_error.is_empty():
			return []
		if typeof(entry["stackable"]) != TYPE_BOOL:
			return _fail_list("%s.stackable должен быть bool" % entry_label)
		if not _is_integral_number(entry["duration_rounds"]) or int(entry["duration_rounds"]) < 0 or int(entry["duration_rounds"]) > 600:
			return _fail_list("%s.duration_rounds должен быть целым от 0 до 600" % entry_label)
		var adaptation := _optional_adaptation(entry, entry_label)
		if not last_error.is_empty():
			return []
		var tags := _optional_tags(entry, entry_label)
		if not last_error.is_empty():
			return []
		var normalized := {
			"id": String(entry["id"]).strip_edges(),
			"name": String(entry["name"]).strip_edges(),
			"description": String(entry["description"]).strip_edges(),
			"effects": effects,
			"stackable": bool(entry["stackable"]),
			"duration_rounds": int(entry["duration_rounds"]),
		}
		if entry.has("adaptation"):
			normalized["adaptation"] = adaptation
		if entry.has("tags"):
			normalized["tags"] = tags
		result.append(normalized)
	return result


func _validate_spells(root: Dictionary, id_sets: Dictionary) -> Variant:
	var label := "spells"
	var raw_entries := _entries_array(root, label)
	if last_error.is_empty() and raw_entries.is_empty():
		_fail("%s: список entries пуст" % label)
	if not last_error.is_empty():
		return []
	var result: Array[Dictionary] = []
	var seen := {}
	for index in range(raw_entries.size()):
		var entry_label := "%s.entries[%d]" % [label, index]
		var entry := _entry_dict(raw_entries[index], entry_label)
		if not last_error.is_empty():
			return []
		var fields := [
			"id", "name", "description", "level", "school", "casting_time", "range_ft",
			"components", "concentration", "duration_rounds", "damage_dice", "damage_type",
			"healing_dice", "saving_throw", "requires_attack_roll", "condition_ids",
			"area_radius_ft", "effects", "tags",
		]
		var required := fields.slice(0, fields.size() - 1)
		if not _check_keys(entry, fields, required, entry_label):
			return []
		if not _check_id(entry, "spell_", entry_label, seen):
			return []
		if not _is_nonempty_string(entry["name"]) or not _is_nonempty_string(entry["description"]):
			return _fail_list("%s: name и description должны быть непустыми строками" % entry_label)
		if not _is_integral_number(entry["level"]) or int(entry["level"]) < 0 or int(entry["level"]) > 9:
			return _fail_list("%s.level должен быть целым от 0 до 9" % entry_label)
		if not _is_enum_string(entry["school"], SCHOOLS):
			return _fail_list("%s.school недопустим" % entry_label)
		if not _is_enum_string(entry["casting_time"], CASTING_TIMES):
			return _fail_list("%s.casting_time недопустим" % entry_label)
		if not _is_integral_number(entry["range_ft"]) or int(entry["range_ft"]) < 0 or int(entry["range_ft"]) > 6000:
			return _fail_list("%s.range_ft должен быть целым от 0 до 6000" % entry_label)
		var components := _validate_string_set(entry["components"], entry_label + ".components", SPELL_COMPONENTS, 1)
		if not last_error.is_empty():
			return []
		if typeof(entry["concentration"]) != TYPE_BOOL:
			return _fail_list("%s.concentration должен быть bool" % entry_label)
		if not _is_integral_number(entry["duration_rounds"]) or int(entry["duration_rounds"]) < 0 or int(entry["duration_rounds"]) > 100000:
			return _fail_list("%s.duration_rounds должен быть целым от 0 до 100000" % entry_label)
		var damage_dice: Variant = null
		var damage_type: Variant = null
		if entry["damage_dice"] != null:
			if not _is_nonempty_string(entry["damage_dice"]) or not _is_dice(String(entry["damage_dice"])):
				return _fail_list("%s.damage_dice должен быть строкой броска (например 1d10)" % entry_label)
			damage_dice = String(entry["damage_dice"]).strip_edges()
		if entry["damage_type"] != null:
			if not _is_enum_string(entry["damage_type"], DAMAGE_TYPES):
				return _fail_list("%s.damage_type недопустим" % entry_label)
			damage_type = String(entry["damage_type"]).strip_edges()
		if (damage_dice == null) != (damage_type == null):
			return _fail_list("%s: damage_dice и damage_type должны задаваться вместе" % entry_label)
		var healing_dice: Variant = null
		if entry["healing_dice"] != null:
			if not _is_nonempty_string(entry["healing_dice"]) or not _is_dice(String(entry["healing_dice"])):
				return _fail_list("%s.healing_dice должен быть строкой броска" % entry_label)
			healing_dice = String(entry["healing_dice"]).strip_edges()
		var saving_throw: Variant = null
		if entry["saving_throw"] != null:
			if not _is_enum_string(entry["saving_throw"], ABILITY_IDS):
				return _fail_list("%s.saving_throw должен быть кодом характеристики" % entry_label)
			saving_throw = String(entry["saving_throw"]).strip_edges()
		if typeof(entry["requires_attack_roll"]) != TYPE_BOOL:
			return _fail_list("%s.requires_attack_roll должен быть bool" % entry_label)
		var condition_ids := _validate_ref_array(entry["condition_ids"], entry_label + ".condition_ids", id_sets.get("conditions", {}), true)
		if not last_error.is_empty():
			return []
		if not _is_integral_number(entry["area_radius_ft"]) or int(entry["area_radius_ft"]) < 0 or int(entry["area_radius_ft"]) > 300:
			return _fail_list("%s.area_radius_ft должен быть целым от 0 до 300" % entry_label)
		var effects := _validate_effects(entry["effects"], entry_label, id_sets, true)
		if not last_error.is_empty():
			return []
		var tags := _optional_tags(entry, entry_label)
		if not last_error.is_empty():
			return []
		# Справочные заклинания без боевой механики (полный импорт dnd.su) помечены
		# тегом "utility": они допустимы в каталоге/профиле, но не исполняются в бою.
		var has_mechanics: bool = damage_dice != null or healing_dice != null or not condition_ids.is_empty() or not effects.is_empty()
		if not has_mechanics and not tags.has("utility"):
			return _fail_list("%s: заклинание не имеет механического эффекта" % entry_label)
		if has_mechanics and tags.has("utility"):
			return _fail_list("%s: тег utility допустим только без боевой механики" % entry_label)
		var normalized := {
			"id": String(entry["id"]).strip_edges(),
			"name": String(entry["name"]).strip_edges(),
			"description": String(entry["description"]).strip_edges(),
			"level": int(entry["level"]),
			"school": String(entry["school"]),
			"casting_time": String(entry["casting_time"]),
			"range_ft": int(entry["range_ft"]),
			"components": components,
			"concentration": bool(entry["concentration"]),
			"duration_rounds": int(entry["duration_rounds"]),
			"damage_dice": damage_dice,
			"damage_type": damage_type,
			"healing_dice": healing_dice,
			"saving_throw": saving_throw,
			"requires_attack_roll": bool(entry["requires_attack_roll"]),
			"condition_ids": condition_ids,
			"area_radius_ft": int(entry["area_radius_ft"]),
			"effects": effects,
		}
		if entry.has("tags"):
			normalized["tags"] = tags
		result.append(normalized)
	return result


func _validate_class_abilities(root: Dictionary, id_sets: Dictionary) -> Variant:
	var label := "class_abilities"
	var raw_entries := _entries_array(root, label)
	if last_error.is_empty() and raw_entries.is_empty():
		_fail("%s: список entries пуст" % label)
	if not last_error.is_empty():
		return []
	var result: Array[Dictionary] = []
	var seen := {}
	for index in range(raw_entries.size()):
		var entry_label := "%s.entries[%d]" % [label, index]
		var entry := _entry_dict(raw_entries[index], entry_label)
		if not last_error.is_empty():
			return []
		var fields := ["id", "name", "description", "activation", "uses_per_rest", "min_level", "effects", "adaptation", "tags"]
		var required := ["id", "name", "description", "activation", "uses_per_rest", "min_level", "effects"]
		if not _check_keys(entry, fields, required, entry_label):
			return []
		if not _check_id(entry, "ability_", entry_label, seen):
			return []
		if not _is_nonempty_string(entry["name"]) or not _is_nonempty_string(entry["description"]):
			return _fail_list("%s: name и description должны быть непустыми строками" % entry_label)
		if not _is_enum_string(entry["activation"], ACTIVATIONS):
			return _fail_list("%s.activation недопустим" % entry_label)
		if not _is_integral_number(entry["uses_per_rest"]) or int(entry["uses_per_rest"]) < 0 or int(entry["uses_per_rest"]) > 10:
			return _fail_list("%s.uses_per_rest должен быть целым от 0 до 10" % entry_label)
		if not _is_integral_number(entry["min_level"]) or int(entry["min_level"]) < 1 or int(entry["min_level"]) > 20:
			return _fail_list("%s.min_level должен быть целым от 1 до 20" % entry_label)
		var effects := _validate_effects(entry["effects"], entry_label, id_sets, false)
		if not last_error.is_empty():
			return []
		var adaptation := _optional_adaptation(entry, entry_label)
		if not last_error.is_empty():
			return []
		var tags := _optional_tags(entry, entry_label)
		if not last_error.is_empty():
			return []
		var normalized := {
			"id": String(entry["id"]).strip_edges(),
			"name": String(entry["name"]).strip_edges(),
			"description": String(entry["description"]).strip_edges(),
			"activation": String(entry["activation"]),
			"uses_per_rest": int(entry["uses_per_rest"]),
			"min_level": int(entry["min_level"]),
			"effects": effects,
		}
		if entry.has("adaptation"):
			normalized["adaptation"] = adaptation
		if entry.has("tags"):
			normalized["tags"] = tags
		result.append(normalized)
	return result


func _validate_races(root: Dictionary, id_sets: Dictionary) -> Variant:
	var label := "races"
	var raw_entries := _entries_array(root, label)
	if last_error.is_empty() and raw_entries.is_empty():
		_fail("%s: список entries пуст" % label)
	if not last_error.is_empty():
		return []
	var result: Array[Dictionary] = []
	var seen := {}
	for index in range(raw_entries.size()):
		var entry_label := "%s.entries[%d]" % [label, index]
		var entry := _entry_dict(raw_entries[index], entry_label)
		if not last_error.is_empty():
			return []
		var fields := ["id", "name", "description", "size", "speed", "ability_bonuses", "traits", "languages", "tags"]
		var required := ["id", "name", "description", "size", "speed", "ability_bonuses", "traits", "languages"]
		if not _check_keys(entry, fields, required, entry_label):
			return []
		if not _check_id(entry, "race_", entry_label, seen):
			return []
		if not _is_nonempty_string(entry["name"]) or not _is_nonempty_string(entry["description"]):
			return _fail_list("%s: name и description должны быть непустыми строками" % entry_label)
		if not _is_enum_string(entry["size"], SIZES):
			return _fail_list("%s.size недопустим" % entry_label)
		if not _is_integral_number(entry["speed"]) or int(entry["speed"]) < 5 or int(entry["speed"]) > 120:
			return _fail_list("%s.speed должен быть целым от 5 до 120" % entry_label)
		# У части народов источника (Aarakocra, Fairy) нет бонусов характеристик:
		# пустой объект ability_bonuses допустим.
		var ability_bonuses := _validate_ability_scores(entry["ability_bonuses"], entry_label + ".ability_bonuses", 0, 5, false, true)
		if not last_error.is_empty():
			return []
		var raw_traits: Variant = entry["traits"]
		if typeof(raw_traits) != TYPE_ARRAY or (raw_traits as Array).is_empty():
			return _fail_list("%s.traits должен быть непустым массивом" % entry_label)
		var traits: Array = []
		var trait_ids := {}
		for trait_index in range((raw_traits as Array).size()):
			var trait_label := "%s.traits[%d]" % [entry_label, trait_index]
			var raw_trait: Variant = (raw_traits as Array)[trait_index]
			if typeof(raw_trait) != TYPE_DICTIONARY:
				return _fail_list("%s должен быть объектом" % trait_label)
			var trait_entry: Dictionary = raw_trait
			var trait_fields := ["id", "name", "description", "effects", "adaptation"]
			var trait_required := ["id", "name", "description", "effects"]
			if not _check_keys(trait_entry, trait_fields, trait_required, trait_label):
				return []
			if not _is_nonempty_string(trait_entry["id"]) or not String(trait_entry["id"]).strip_edges().begins_with("trait_"):
				return _fail_list("%s.id должен начинаться с trait_" % trait_label)
			var trait_id := String(trait_entry["id"]).strip_edges()
			if trait_id.length() <= "trait_".length() or not _is_snake_id(trait_id):
				return _fail_list("%s.id должен быть snake_case с префиксом trait_ и суффиксом" % trait_label)
			if trait_ids.has(trait_id):
				return _fail_list("%s: дублирующийся id особенности %s" % [trait_label, trait_id])
			trait_ids[trait_id] = true
			if not _is_nonempty_string(trait_entry["name"]) or not _is_nonempty_string(trait_entry["description"]):
				return _fail_list("%s: name и description должны быть непустыми строками" % trait_label)
			var trait_effects := _validate_effects(trait_entry["effects"], trait_label, id_sets, false)
			if not last_error.is_empty():
				return []
			var trait_adaptation := _optional_adaptation(trait_entry, trait_label)
			if not last_error.is_empty():
				return []
			var trait_out := {
				"id": trait_id,
				"name": String(trait_entry["name"]).strip_edges(),
				"description": String(trait_entry["description"]).strip_edges(),
				"effects": trait_effects,
			}
			if trait_entry.has("adaptation"):
				trait_out["adaptation"] = trait_adaptation
			traits.append(trait_out)
		var languages := _validate_string_set(entry["languages"], entry_label + ".languages", [], 1)
		if not last_error.is_empty():
			return []
		var tags := _optional_tags(entry, entry_label)
		if not last_error.is_empty():
			return []
		var normalized := {
			"id": String(entry["id"]).strip_edges(),
			"name": String(entry["name"]).strip_edges(),
			"description": String(entry["description"]).strip_edges(),
			"size": String(entry["size"]),
			"speed": int(entry["speed"]),
			"ability_bonuses": ability_bonuses,
			"traits": traits,
			"languages": languages,
		}
		if entry.has("tags"):
			normalized["tags"] = tags
		result.append(normalized)
	return result


func _validate_items(root: Dictionary, _id_sets: Dictionary) -> Variant:
	var label := "items"
	var raw_entries := _entries_array(root, label)
	if last_error.is_empty() and raw_entries.is_empty():
		_fail("%s: список entries пуст" % label)
	if not last_error.is_empty():
		return []
	var result: Array[Dictionary] = []
	var seen := {}
	for index in range(raw_entries.size()):
		var entry_label := "%s.entries[%d]" % [label, index]
		var entry := _entry_dict(raw_entries[index], entry_label)
		if not last_error.is_empty():
			return []
		var base_fields := ["id", "name", "description", "item_type", "weight", "value_gp", "rarity", "stackable", "tags"]
		var type_fields := []
		var type_required := []
		var item_type_value: Variant = entry.get("item_type")
		if typeof(item_type_value) != TYPE_STRING or not ITEM_TYPES.has(String(item_type_value)):
			return _fail_list("%s.item_type недопустим" % entry_label)
		var item_type := String(item_type_value)
		match item_type:
			"weapon":
				type_fields = ["weapon_category", "damage_dice", "damage_type", "properties", "range_ft"]
				type_required = type_fields.duplicate()
			"armor":
				type_fields = ["armor_category", "base_ac", "dex_cap", "strength_required", "stealth_disadvantage"]
				type_required = type_fields.duplicate()
			"shield":
				type_fields = ["defense_bonus"]
				type_required = type_fields.duplicate()
			"potion":
				type_fields = ["heal_dice"]
				type_required = []
		var allowed: Array = base_fields + type_fields
		var required: Array = ["id", "name", "description", "item_type", "weight", "value_gp", "rarity", "stackable"] + type_required
		if not _check_keys(entry, allowed, required, entry_label):
			return []
		if not _check_id(entry, "item_", entry_label, seen):
			return []
		if not _is_nonempty_string(entry["name"]) or not _is_nonempty_string(entry["description"]):
			return _fail_list("%s: name и description должны быть непустыми строками" % entry_label)
		if not _is_number(entry["weight"]) or float(entry["weight"]) < 0.0:
			return _fail_list("%s.weight должен быть неотрицательным числом" % entry_label)
		if not _is_integral_number(entry["value_gp"]) or int(entry["value_gp"]) < 0:
			return _fail_list("%s.value_gp должен быть целым >= 0" % entry_label)
		if not _is_enum_string(entry["rarity"], RARITIES):
			return _fail_list("%s.rarity недопустим" % entry_label)
		if typeof(entry["stackable"]) != TYPE_BOOL:
			return _fail_list("%s.stackable должен быть bool" % entry_label)
		var tags := _optional_tags(entry, entry_label)
		if not last_error.is_empty():
			return []
		var normalized := {
			"id": String(entry["id"]).strip_edges(),
			"name": String(entry["name"]).strip_edges(),
			"description": String(entry["description"]).strip_edges(),
			"item_type": item_type,
			"weight": float(entry["weight"]),
			"value_gp": int(entry["value_gp"]),
			"rarity": String(entry["rarity"]),
			"stackable": bool(entry["stackable"]),
		}
		if entry.has("tags"):
			normalized["tags"] = tags
		if item_type == "weapon":
			if not _is_enum_string(entry["weapon_category"], WEAPON_CATEGORIES):
				return _fail_list("%s.weapon_category недопустим" % entry_label)
			if not _is_nonempty_string(entry["damage_dice"]) or not _is_dice(String(entry["damage_dice"])):
				return _fail_list("%s.damage_dice должен быть строкой броска" % entry_label)
			if not _is_enum_string(entry["damage_type"], DAMAGE_TYPES):
				return _fail_list("%s.damage_type недопустим" % entry_label)
			var properties := _validate_string_set(entry["properties"], entry_label + ".properties", WEAPON_PROPERTIES, 0)
			if not last_error.is_empty():
				return []
			if not _is_integral_number(entry["range_ft"]) or int(entry["range_ft"]) < 0 or int(entry["range_ft"]) > 600:
				return _fail_list("%s.range_ft должен быть целым от 0 до 600" % entry_label)
			normalized["weapon_category"] = String(entry["weapon_category"])
			normalized["damage_dice"] = String(entry["damage_dice"]).strip_edges()
			normalized["damage_type"] = String(entry["damage_type"])
			normalized["properties"] = properties
			normalized["range_ft"] = int(entry["range_ft"])
		elif item_type == "armor":
			if not _is_enum_string(entry["armor_category"], ARMOR_CATEGORIES):
				return _fail_list("%s.armor_category недопустим" % entry_label)
			if not _is_integral_number(entry["base_ac"]) or int(entry["base_ac"]) < 1 or int(entry["base_ac"]) > 30:
				return _fail_list("%s.base_ac должен быть целым от 1 до 30" % entry_label)
			var dex_cap: Variant = null
			if entry["dex_cap"] != null:
				if not _is_integral_number(entry["dex_cap"]) or int(entry["dex_cap"]) < 0 or int(entry["dex_cap"]) > 5:
					return _fail_list("%s.dex_cap должен быть null или целым от 0 до 5" % entry_label)
				dex_cap = int(entry["dex_cap"])
			if not _is_integral_number(entry["strength_required"]) or int(entry["strength_required"]) < 0 or int(entry["strength_required"]) > 20:
				return _fail_list("%s.strength_required должен быть целым от 0 до 20" % entry_label)
			if typeof(entry["stealth_disadvantage"]) != TYPE_BOOL:
				return _fail_list("%s.stealth_disadvantage должен быть bool" % entry_label)
			normalized["armor_category"] = String(entry["armor_category"])
			normalized["base_ac"] = int(entry["base_ac"])
			normalized["dex_cap"] = dex_cap
			normalized["strength_required"] = int(entry["strength_required"])
			normalized["stealth_disadvantage"] = bool(entry["stealth_disadvantage"])
		elif item_type == "shield":
			if not _is_integral_number(entry["defense_bonus"]) or int(entry["defense_bonus"]) < 1 or int(entry["defense_bonus"]) > 10:
				return _fail_list("%s.defense_bonus должен быть целым от 1 до 10" % entry_label)
			normalized["defense_bonus"] = int(entry["defense_bonus"])
		elif item_type == "potion":
			if entry.has("heal_dice") and entry["heal_dice"] != null:
				if not _is_nonempty_string(entry["heal_dice"]) or not _is_dice(String(entry["heal_dice"])):
					return _fail_list("%s.heal_dice должен быть строкой броска" % entry_label)
				normalized["heal_dice"] = String(entry["heal_dice"]).strip_edges()
		result.append(normalized)
	return result


func _validate_classes(root: Dictionary, id_sets: Dictionary) -> Variant:
	var label := "classes"
	var raw_entries := _entries_array(root, label)
	if last_error.is_empty() and raw_entries.is_empty():
		_fail("%s: список entries пуст" % label)
	if not last_error.is_empty():
		return []
	var result: Array[Dictionary] = []
	var seen := {}
	for index in range(raw_entries.size()):
		var entry_label := "%s.entries[%d]" % [label, index]
		var entry := _entry_dict(raw_entries[index], entry_label)
		if not last_error.is_empty():
			return []
		var fields := [
			"id", "name", "description", "hit_die", "saving_throws", "skill_choices",
			"proficiencies", "spell_ids", "ability_ids", "spellcasting_ability", "adaptation", "tags",
			"starting_equipment", "feature_table", "source_url",
		]
		var required := ["id", "name", "description", "hit_die", "saving_throws", "skill_choices", "proficiencies", "spell_ids", "ability_ids"]
		if not _check_keys(entry, fields, required, entry_label):
			return []
		if not _check_id(entry, "class_", entry_label, seen):
			return []
		if not _is_nonempty_string(entry["name"]) or not _is_nonempty_string(entry["description"]):
			return _fail_list("%s: name и description должны быть непустыми строками" % entry_label)
		if not _is_nonempty_string(entry["hit_die"]) or not _is_hit_die(String(entry["hit_die"])):
			return _fail_list("%s.hit_die должен быть вида 1d6/1d8/1d10/1d12" % entry_label)
		var tags := _optional_tags(entry, entry_label)
		if not last_error.is_empty():
			return []
		# Homebrew-классы dnd.su (тег homebrew): у части классов источник задаёт
		# только 1 спасбросок (Неупокоенная душа — Телосложение) и пустые владения.
		# Для них допускается 1..2 спасброска и пустой proficiencies; базовые и
		# официальные классы dndsu остаются строгими (ровно 2 спасброска, >=1 владение).
		var is_homebrew: bool = tags.has("homebrew")
		var saving_throws: Array = []
		if is_homebrew:
			saving_throws = _validate_ref_array(entry["saving_throws"], entry_label + ".saving_throws", id_sets.get("abilities", {}), false)
			if not last_error.is_empty():
				return []
			if saving_throws.size() < 1 or saving_throws.size() > 2:
				return _fail_list("%s.saving_throws: у homebrew-класса должно быть 1..2 спасброска" % entry_label)
		else:
			saving_throws = _validate_ref_array_exact(entry["saving_throws"], entry_label + ".saving_throws", id_sets.get("abilities", {}), 2)
			if not last_error.is_empty():
				return []
		var skill_choices := _validate_skill_choices(entry["skill_choices"], entry_label + ".skill_choices", id_sets.get("skills", {}))
		if not last_error.is_empty():
			return []
		var min_proficiencies: int = 0 if is_homebrew else 1
		var proficiencies := _validate_string_set(entry["proficiencies"], entry_label + ".proficiencies", [], min_proficiencies)
		if not last_error.is_empty():
			return []
		var spell_ids := _validate_ref_array(entry["spell_ids"], entry_label + ".spell_ids", id_sets.get("spells", {}), true)
		if not last_error.is_empty():
			return []
		# Полный импорт dnd.su: у классов/подклассов справочника (тег dndsu)
		# способности могут быть не описаны как отдельные исполняемые записи —
		# пустой список допустим только для них; базовые записи среза остаются
		# строгими (ability_ids не пуст).
		var allow_empty_abilities: bool = tags.has("dndsu")
		var ability_ids := _validate_ref_array(entry["ability_ids"], entry_label + ".ability_ids", id_sets.get("class_abilities", {}), allow_empty_abilities)
		if not last_error.is_empty():
			return []
		if ability_ids.size() > 64:
			return _fail_list("%s.ability_ids: не больше 64 способностей" % entry_label)
		var has_casting := entry.has("spellcasting_ability")
		if has_casting:
			if not _is_enum_string(entry["spellcasting_ability"], ABILITY_IDS):
				return _fail_list("%s.spellcasting_ability должен быть кодом характеристики" % entry_label)
		if (not spell_ids.is_empty()) != has_casting:
			return _fail_list("%s: spell_ids и spellcasting_ability должны задаваться вместе" % entry_label)
		var adaptation := _optional_adaptation(entry, entry_label)
		if not last_error.is_empty():
			return []
		var starting_equipment := ""
		if entry.has("starting_equipment"):
			if not _is_nonempty_string(entry["starting_equipment"]):
				return _fail_list("%s.starting_equipment должен быть непустой строкой" % entry_label)
			starting_equipment = String(entry["starting_equipment"]).strip_edges()
		var feature_table: Array = []
		if entry.has("feature_table"):
			feature_table = _validate_feature_table(entry["feature_table"], entry_label + ".feature_table")
			if not last_error.is_empty():
				return []
		var source_url := ""
		if entry.has("source_url"):
			if not _is_nonempty_string(entry["source_url"]):
				return _fail_list("%s.source_url должен быть непустой строкой" % entry_label)
			source_url = String(entry["source_url"]).strip_edges()
		var normalized := {
			"id": String(entry["id"]).strip_edges(),
			"name": String(entry["name"]).strip_edges(),
			"description": String(entry["description"]).strip_edges(),
			"hit_die": String(entry["hit_die"]).strip_edges(),
			"saving_throws": saving_throws,
			"skill_choices": skill_choices,
			"proficiencies": proficiencies,
			"spell_ids": spell_ids,
			"ability_ids": ability_ids,
		}
		if has_casting:
			normalized["spellcasting_ability"] = String(entry["spellcasting_ability"])
		if entry.has("adaptation"):
			normalized["adaptation"] = adaptation
		if entry.has("tags"):
			normalized["tags"] = tags
		if entry.has("starting_equipment"):
			normalized["starting_equipment"] = starting_equipment
		if entry.has("feature_table"):
			normalized["feature_table"] = feature_table
		if entry.has("source_url"):
			normalized["source_url"] = source_url
		result.append(normalized)
	return result


func _validate_subclasses(root: Dictionary, id_sets: Dictionary) -> Variant:
	var label := "subclasses"
	var raw_entries := _entries_array(root, label)
	if last_error.is_empty() and raw_entries.is_empty():
		_fail("%s: список entries пуст" % label)
	if not last_error.is_empty():
		return []
	var result: Array[Dictionary] = []
	var seen := {}
	for index in range(raw_entries.size()):
		var entry_label := "%s.entries[%d]" % [label, index]
		var entry := _entry_dict(raw_entries[index], entry_label)
		if not last_error.is_empty():
			return []
		var fields := ["id", "name", "description", "class_id", "ability_ids", "tags", "source_url"]
		var required := ["id", "name", "description", "class_id", "ability_ids"]
		if not _check_keys(entry, fields, required, entry_label):
			return []
		if not _check_id(entry, "subclass_", entry_label, seen):
			return []
		if not _is_nonempty_string(entry["name"]) or not _is_nonempty_string(entry["description"]):
			return _fail_list("%s: name и description должны быть непустыми строками" % entry_label)
		if not _is_nonempty_string(entry["class_id"]):
			return _fail_list("%s.class_id должен быть непустой строкой" % entry_label)
		var class_id := String(entry["class_id"]).strip_edges()
		if not id_sets.get("classes", {}).has(class_id):
			return _fail_list("%s: неизвестный класс %s" % [entry_label, class_id])
		var tags := _optional_tags(entry, entry_label)
		if not last_error.is_empty():
			return []
		var ability_ids := _validate_ref_array(entry["ability_ids"], entry_label + ".ability_ids", id_sets.get("class_abilities", {}), tags.has("dndsu"))
		if not last_error.is_empty():
			return []
		if ability_ids.size() > 32:
			return _fail_list("%s.ability_ids: не больше 32 способностей" % entry_label)
		var source_url := ""
		if entry.has("source_url"):
			if not _is_nonempty_string(entry["source_url"]):
				return _fail_list("%s.source_url должен быть непустой строкой" % entry_label)
			source_url = String(entry["source_url"]).strip_edges()
		var normalized := {
			"id": String(entry["id"]).strip_edges(),
			"name": String(entry["name"]).strip_edges(),
			"description": String(entry["description"]).strip_edges(),
			"class_id": class_id,
			"ability_ids": ability_ids,
		}
		if entry.has("tags"):
			normalized["tags"] = tags
		if entry.has("source_url"):
			normalized["source_url"] = source_url
		result.append(normalized)
	return result


func _validate_backgrounds(root: Dictionary, id_sets: Dictionary) -> Variant:
	var label := "backgrounds"
	var raw_entries := _entries_array(root, label)
	if last_error.is_empty() and raw_entries.is_empty():
		_fail("%s: список entries пуст" % label)
	if not last_error.is_empty():
		return []
	var result: Array[Dictionary] = []
	var seen := {}
	for index in range(raw_entries.size()):
		var entry_label := "%s.entries[%d]" % [label, index]
		var entry := _entry_dict(raw_entries[index], entry_label)
		if not last_error.is_empty():
			return []
		var fields := ["id", "name", "description", "skill_ids", "feature", "tags"]
		var required := ["id", "name", "description", "skill_ids", "feature"]
		if not _check_keys(entry, fields, required, entry_label):
			return []
		if not _check_id(entry, "background_", entry_label, seen):
			return []
		if not _is_nonempty_string(entry["name"]) or not _is_nonempty_string(entry["description"]):
			return _fail_list("%s: name и description должны быть непустыми строками" % entry_label)
		var skill_ids := _validate_ref_array(entry["skill_ids"], entry_label + ".skill_ids", id_sets.get("skills", {}), false)
		if not last_error.is_empty():
			return []
		if skill_ids.size() < 1 or skill_ids.size() > 4:
			return _fail_list("%s.skill_ids: должно быть от 1 до 4 навыков" % entry_label)
		var raw_feature: Variant = entry["feature"]
		if typeof(raw_feature) != TYPE_DICTIONARY:
			return _fail_list("%s.feature должен быть объектом" % entry_label)
		var feature: Dictionary = raw_feature
		var feature_fields := ["name", "description"]
		if not _check_keys(feature, feature_fields, feature_fields, entry_label + ".feature"):
			return []
		if not _is_nonempty_string(feature["name"]) or not _is_nonempty_string(feature["description"]):
			return _fail_list("%s.feature: name и description должны быть непустыми строками" % entry_label)
		var tags := _optional_tags(entry, entry_label)
		if not last_error.is_empty():
			return []
		var normalized := {
			"id": String(entry["id"]).strip_edges(),
			"name": String(entry["name"]).strip_edges(),
			"description": String(entry["description"]).strip_edges(),
			"skill_ids": skill_ids,
			"feature": {
				"name": String(feature["name"]).strip_edges(),
				"description": String(feature["description"]).strip_edges(),
			},
		}
		if entry.has("tags"):
			normalized["tags"] = tags
		result.append(normalized)
	return result


func _validate_feats(root: Dictionary, id_sets: Dictionary) -> Variant:
	var label := "feats"
	var raw_entries := _entries_array(root, label)
	if last_error.is_empty() and raw_entries.is_empty():
		_fail("%s: список entries пуст" % label)
	if not last_error.is_empty():
		return []
	var result: Array[Dictionary] = []
	var seen := {}
	for index in range(raw_entries.size()):
		var entry_label := "%s.entries[%d]" % [label, index]
		var entry := _entry_dict(raw_entries[index], entry_label)
		if not last_error.is_empty():
			return []
		var fields := ["id", "name", "description", "prerequisite", "effects", "tags"]
		var required := ["id", "name", "description", "prerequisite", "effects"]
		if not _check_keys(entry, fields, required, entry_label):
			return []
		if not _check_id(entry, "feat_", entry_label, seen):
			return []
		if not _is_nonempty_string(entry["name"]) or not _is_nonempty_string(entry["description"]):
			return _fail_list("%s: name и description должны быть непустыми строками" % entry_label)
		if typeof(entry["prerequisite"]) != TYPE_STRING:
			return _fail_list("%s.prerequisite должен быть строкой" % entry_label)
		var effects := _validate_effects(entry["effects"], entry_label, id_sets, true)
		if not last_error.is_empty():
			return []
		var tags := _optional_tags(entry, entry_label)
		if not last_error.is_empty():
			return []
		var normalized := {
			"id": String(entry["id"]).strip_edges(),
			"name": String(entry["name"]).strip_edges(),
			"description": String(entry["description"]).strip_edges(),
			"prerequisite": String(entry["prerequisite"]).strip_edges(),
			"effects": effects,
		}
		if entry.has("tags"):
			normalized["tags"] = tags
		result.append(normalized)
	return result


func _validate_monsters(root: Dictionary, _id_sets: Dictionary) -> Variant:
	var label := "monsters"
	var raw_entries := _entries_array(root, label)
	if last_error.is_empty() and raw_entries.is_empty():
		_fail("%s: список entries пуст" % label)
	if not last_error.is_empty():
		return []
	var result: Array[Dictionary] = []
	var seen := {}
	for index in range(raw_entries.size()):
		var entry_label := "%s.entries[%d]" % [label, index]
		var entry := _entry_dict(raw_entries[index], entry_label)
		if not last_error.is_empty():
			return []
		var fields := [
			"id", "name", "description", "tier", "challenge_rating", "creature_type", "size",
			"armor_class", "hit_points", "speed_ft", "ability_scores", "multiattack_count",
			"attacks", "damage_resistances", "damage_immunities", "damage_vulnerabilities", "tags",
		]
		var required := fields.slice(0, fields.size() - 1)
		if not _check_keys(entry, fields, required, entry_label):
			return []
		if not _check_id(entry, "monster_", entry_label, seen):
			return []
		if not _is_nonempty_string(entry["name"]) or not _is_nonempty_string(entry["description"]):
			return _fail_list("%s: name и description должны быть непустыми строками" % entry_label)
		if not _is_enum_string(entry["tier"], MONSTER_TIERS):
			return _fail_list("%s.tier недопустим" % entry_label)
		if not _is_nonempty_string(entry["challenge_rating"]) or not _is_nonempty_string(entry["creature_type"]):
			return _fail_list("%s: challenge_rating и creature_type должны быть непустыми строками" % entry_label)
		if not _is_enum_string(entry["size"], SIZES):
			return _fail_list("%s.size недопустим" % entry_label)
		if not _is_integral_number(entry["armor_class"]) or int(entry["armor_class"]) < 1 or int(entry["armor_class"]) > 40:
			return _fail_list("%s.armor_class должен быть целым от 1 до 40" % entry_label)
		if not _is_integral_number(entry["hit_points"]) or int(entry["hit_points"]) < 1 or int(entry["hit_points"]) > 10000:
			return _fail_list("%s.hit_points должен быть целым от 1 до 10000" % entry_label)
		if not _is_integral_number(entry["speed_ft"]) or int(entry["speed_ft"]) < 0 or int(entry["speed_ft"]) > 300:
			return _fail_list("%s.speed_ft должен быть целым от 0 до 300" % entry_label)
		var ability_scores := _validate_ability_scores(entry["ability_scores"], entry_label + ".ability_scores", 1, 30, true)
		if not last_error.is_empty():
			return []
		if not _is_integral_number(entry["multiattack_count"]) or int(entry["multiattack_count"]) < 1 or int(entry["multiattack_count"]) > 10:
			return _fail_list("%s.multiattack_count должен быть целым от 1 до 10" % entry_label)
		var raw_attacks: Variant = entry["attacks"]
		if typeof(raw_attacks) != TYPE_ARRAY or (raw_attacks as Array).is_empty() or (raw_attacks as Array).size() > 5:
			return _fail_list("%s.attacks должен быть массивом от 1 до 5 атак" % entry_label)
		var attacks: Array = []
		for attack_index in range((raw_attacks as Array).size()):
			var attack_label := "%s.attacks[%d]" % [entry_label, attack_index]
			var raw_attack: Variant = (raw_attacks as Array)[attack_index]
			if typeof(raw_attack) != TYPE_DICTIONARY:
				return _fail_list("%s должен быть объектом" % attack_label)
			var attack: Dictionary = raw_attack
			var attack_fields := ["name", "damage_dice", "damage_type", "to_hit_bonus", "range_type", "range_ft"]
			if not _check_keys(attack, attack_fields, attack_fields, attack_label):
				return []
			if not _is_nonempty_string(attack["name"]):
				return _fail_list("%s.name должен быть непустой строкой" % attack_label)
			if not _is_nonempty_string(attack["damage_dice"]) or not _is_dice(String(attack["damage_dice"])):
				return _fail_list("%s.damage_dice должен быть строкой броска" % attack_label)
			if not _is_enum_string(attack["damage_type"], DAMAGE_TYPES):
				return _fail_list("%s.damage_type недопустим" % attack_label)
			if not _is_integral_number(attack["to_hit_bonus"]) or int(attack["to_hit_bonus"]) < -5 or int(attack["to_hit_bonus"]) > 20:
				return _fail_list("%s.to_hit_bonus должен быть целым от -5 до 20" % attack_label)
			if not _is_enum_string(attack["range_type"], ATTACK_RANGE_TYPES):
				return _fail_list("%s.range_type недопустим" % attack_label)
			if not _is_integral_number(attack["range_ft"]) or int(attack["range_ft"]) < 0 or int(attack["range_ft"]) > 600:
				return _fail_list("%s.range_ft должен быть целым от 0 до 600" % attack_label)
			attacks.append({
				"name": String(attack["name"]).strip_edges(),
				"damage_dice": String(attack["damage_dice"]).strip_edges(),
				"damage_type": String(attack["damage_type"]),
				"to_hit_bonus": int(attack["to_hit_bonus"]),
				"range_type": String(attack["range_type"]),
				"range_ft": int(attack["range_ft"]),
			})
		var resistances := _validate_damage_type_array(entry["damage_resistances"], entry_label + ".damage_resistances")
		if not last_error.is_empty():
			return []
		var immunities := _validate_damage_type_array(entry["damage_immunities"], entry_label + ".damage_immunities")
		if not last_error.is_empty():
			return []
		var vulnerabilities := _validate_damage_type_array(entry["damage_vulnerabilities"], entry_label + ".damage_vulnerabilities")
		if not last_error.is_empty():
			return []
		var tags := _optional_tags(entry, entry_label)
		if not last_error.is_empty():
			return []
		var normalized := {
			"id": String(entry["id"]).strip_edges(),
			"name": String(entry["name"]).strip_edges(),
			"description": String(entry["description"]).strip_edges(),
			"tier": String(entry["tier"]),
			"challenge_rating": String(entry["challenge_rating"]).strip_edges(),
			"creature_type": String(entry["creature_type"]).strip_edges(),
			"size": String(entry["size"]),
			"armor_class": int(entry["armor_class"]),
			"hit_points": int(entry["hit_points"]),
			"speed_ft": int(entry["speed_ft"]),
			"ability_scores": ability_scores,
			"multiattack_count": int(entry["multiattack_count"]),
			"attacks": attacks,
			"damage_resistances": resistances,
			"damage_immunities": immunities,
			"damage_vulnerabilities": vulnerabilities,
		}
		if entry.has("tags"):
			normalized["tags"] = tags
		result.append(normalized)
	return result


func _validate_progression(root: Dictionary, id_sets: Dictionary) -> Variant:
	var label := "progression"
	var fields := ["schema_version", "catalog", "max_level", "levels"]
	if not _check_keys(root, fields, fields, label):
		return {}
	if not _is_integral_number(root["schema_version"]) or int(root["schema_version"]) != SUPPORTED_CATALOG_SCHEMA_VERSION:
		return _fail_dict("%s: неподдерживаемая schema_version" % label)
	if typeof(root["catalog"]) != TYPE_STRING or String(root["catalog"]) != "progression":
		return _fail_dict("%s: поле catalog должно быть progression" % label)
	if not _is_integral_number(root["max_level"]) or int(root["max_level"]) < 1 or int(root["max_level"]) > 20:
		return _fail_dict("%s.max_level должен быть целым от 1 до 20" % label)
	var max_level := int(root["max_level"])
	var raw_levels: Variant = root["levels"]
	if typeof(raw_levels) != TYPE_ARRAY or (raw_levels as Array).size() != max_level:
		return _fail_dict("%s.levels должен содержать ровно max_level записей" % label)
	var casters: Dictionary = id_sets.get("casters", {})
	if casters.is_empty():
		return _fail_dict("%s: нет классов-заклинателей для проверки spell_slots" % label)
	var levels: Array[Dictionary] = []
	var previous_xp := -1
	var previous_pb := 0
	for index in range((raw_levels as Array).size()):
		var level_label := "%s.levels[%d]" % [label, index]
		var raw_level: Variant = (raw_levels as Array)[index]
		if typeof(raw_level) != TYPE_DICTIONARY:
			return _fail_dict("%s должен быть объектом" % level_label)
		var level_entry: Dictionary = raw_level
		var level_fields := ["level", "xp_required", "proficiency_bonus", "ability_score_improvement", "spell_slots"]
		if not _check_keys(level_entry, level_fields, level_fields, level_label):
			return {}
		if not _is_integral_number(level_entry["level"]) or int(level_entry["level"]) != index + 1:
			return _fail_dict("%s.level должен идти подряд от 1" % level_label)
		if not _is_integral_number(level_entry["xp_required"]) or int(level_entry["xp_required"]) < 0:
			return _fail_dict("%s.xp_required должен быть целым >= 0" % level_label)
		var xp_required := int(level_entry["xp_required"])
		if index == 0 and xp_required != 0:
			return _fail_dict("%s.xp_required для 1 уровня должен быть 0" % level_label)
		if index > 0 and xp_required <= previous_xp:
			return _fail_dict("%s.xp_required должен строго возрастать" % level_label)
		previous_xp = xp_required
		if not _is_integral_number(level_entry["proficiency_bonus"]) or int(level_entry["proficiency_bonus"]) < 1 or int(level_entry["proficiency_bonus"]) > 6:
			return _fail_dict("%s.proficiency_bonus должен быть целым от 1 до 6" % level_label)
		var proficiency_bonus := int(level_entry["proficiency_bonus"])
		if index > 0 and proficiency_bonus < previous_pb:
			return _fail_dict("%s.proficiency_bonus не должен уменьшаться" % level_label)
		previous_pb = proficiency_bonus
		if typeof(level_entry["ability_score_improvement"]) != TYPE_BOOL:
			return _fail_dict("%s.ability_score_improvement должен быть bool" % level_label)
		var level_number := int(level_entry["level"])
		if bool(level_entry["ability_score_improvement"]) != ASI_LEVELS.has(level_number):
			return _fail_dict("%s.ability_score_improvement не соответствует уровню ASI (%s)" % [level_label, str(ASI_LEVELS)])
		var raw_slots: Variant = level_entry["spell_slots"]
		if typeof(raw_slots) != TYPE_DICTIONARY:
			return _fail_dict("%s.spell_slots должен быть объектом" % level_label)
		var slots_dict: Dictionary = raw_slots
		for caster_id in slots_dict.keys():
			if not casters.has(String(caster_id)):
				return _fail_dict("%s.spell_slots: неизвестный класс-заклинатель %s" % [level_label, String(caster_id)])
		for caster_id in casters.keys():
			if not slots_dict.has(caster_id):
				return _fail_dict("%s.spell_slots: отсутствуют ячейки для %s" % [level_label, String(caster_id)])
		var normalized_slots := {}
		for caster_id in casters.keys():
			var caster_key := String(caster_id)
			var raw_caster_slots: Variant = slots_dict[caster_key]
			if typeof(raw_caster_slots) != TYPE_DICTIONARY:
				return _fail_dict("%s.spell_slots.%s должен быть объектом" % [level_label, caster_key])
			var normalized_caster := {}
			for slot_key in (raw_caster_slots as Dictionary).keys():
				var slot_key_string := String(slot_key)
				if not _is_digit_1_to_9(slot_key_string):
					return _fail_dict("%s.spell_slots.%s: недопустимый уровень ячейки %s" % [level_label, caster_key, slot_key_string])
				var slot_count: Variant = (raw_caster_slots as Dictionary)[slot_key]
				if not _is_integral_number(slot_count) or int(slot_count) < 1 or int(slot_count) > 9:
					return _fail_dict("%s.spell_slots.%s.%s должен быть целым от 1 до 9" % [level_label, caster_key, slot_key_string])
				normalized_caster[slot_key_string] = int(slot_count)
			normalized_slots[caster_key] = normalized_caster
		levels.append({
			"level": level_number,
			"xp_required": xp_required,
			"proficiency_bonus": proficiency_bonus,
			"ability_score_improvement": bool(level_entry["ability_score_improvement"]),
			"spell_slots": normalized_slots,
		})
	return {
		"max_level": max_level,
		"levels": levels,
	}


func _validate_effects(raw: Variant, label: String, id_sets: Dictionary, allow_empty: bool) -> Array:
	if typeof(raw) != TYPE_ARRAY:
		_fail("%s.effects должен быть массивом" % label)
		return []
	var effects_array: Array = raw
	if effects_array.is_empty():
		if not allow_empty:
			_fail("%s.effects не должен быть пустым" % label)
		return []
	var result: Array = []
	for index in range(effects_array.size()):
		var effect_label := "%s.effects[%d]" % [label, index]
		var raw_effect: Variant = effects_array[index]
		if typeof(raw_effect) != TYPE_DICTIONARY:
			_fail("%s должен быть объектом" % effect_label)
			return []
		var effect: Dictionary = raw_effect
		if not effect.has("type") or typeof(effect["type"]) != TYPE_STRING:
			_fail("%s.type должен быть строкой" % effect_label)
			return []
		var effect_type := String(effect["type"])
		if not EFFECT_FIELDS.has(effect_type):
			_fail("%s: недопустимый тип эффекта %s" % [effect_label, effect_type])
			return []
		if CONDITION_ONLY_EFFECTS.has(effect_type) and not label.begins_with("conditions."):
			_fail("%s: эффект %s допустим только в каталоге conditions" % [effect_label, effect_type])
			return []
		if RACE_ONLY_EFFECTS.has(effect_type) and not label.begins_with("races."):
			_fail("%s: эффект %s допустим только в каталоге races" % [effect_label, effect_type])
			return []
		if CLASS_ABILITY_ONLY_EFFECTS.has(effect_type) and not label.begins_with("class_abilities."):
			_fail("%s: эффект %s допустим только в каталоге class_abilities" % [effect_label, effect_type])
			return []
		var allowed_fields: Array = EFFECT_FIELDS[effect_type]
		if not _check_keys(effect, allowed_fields, ["type"], effect_label):
			return []
		var normalized := {"type": effect_type}
		if REF_EFFECT_CATALOGS.has(effect_type):
			if not _is_nonempty_string(effect.get("value")):
				_fail("%s.value должен быть непустой строкой" % effect_label)
				return []
			var ref_id := String(effect["value"]).strip_edges()
			var ref_catalog := String(REF_EFFECT_CATALOGS[effect_type])
			if not id_sets.get(ref_catalog, {}).has(ref_id):
				_fail("%s: неизвестная ссылка %s в каталоге %s" % [effect_label, ref_id, ref_catalog])
				return []
			normalized["value"] = ref_id
		match effect_type:
			"skill_bonus":
				if not _require_int(effect.get("amount"), effect_label + ".amount", -10, 10, normalized, true):
					return []
			"heal", "damage_bonus":
				if not _is_nonempty_string(effect.get("value")) or not _is_dice(String(effect["value"])):
					_fail("%s.value должен быть строкой броска урона/лечения" % effect_label)
					return []
				normalized["value"] = String(effect["value"]).strip_edges()
			"defense_bonus", "attack_bonus", "heal_bonus":
				if not _require_int(effect.get("amount"), effect_label + ".amount", -99, 99, normalized, true):
					return []
			"extra_attack":
				if not _require_int(effect.get("amount"), effect_label + ".amount", 1, 3, normalized, true):
					return []
			"movement":
				if not _require_int(effect.get("amount"), effect_label + ".amount", -60, 60, normalized, true):
					return []
			"critical_range":
				if not _require_int(effect.get("amount"), effect_label + ".amount", 15, 20, normalized, true):
					return []
			"action_grant":
				if not _require_keyword(effect.get("value"), ACTION_GRANTS, effect_label + ".value", normalized):
					return []
				if not _require_int(effect.get("amount"), effect_label + ".amount", 1, 20, normalized, true):
					return []
			"resource_grant":
				if not _require_keyword(effect.get("value"), RESOURCE_GRANTS, effect_label + ".value", normalized):
					return []
				if not _require_int(effect.get("amount"), effect_label + ".amount", 1, 20, normalized, true):
					return []
			"skill_choice":
				if not _is_nonempty_string(effect.get("value")):
					_fail("%s.value должен быть непустой строкой" % effect_label)
					return []
				var choice_value := String(effect["value"]).strip_edges()
				if choice_value != "any" and not id_sets.get("skills", {}).has(choice_value):
					_fail("%s: недопустимое значение skill_choice %s" % [effect_label, choice_value])
					return []
				normalized["value"] = choice_value
				if not _require_int(effect.get("amount"), effect_label + ".amount", 1, 20, normalized, true):
					return []
			"save_advantage":
				if not _require_keyword(effect.get("value"), SAVE_ADVANTAGE_KEYWORDS, effect_label + ".value", normalized):
					return []
			"damage_resistance":
				if not _require_keyword(effect.get("value"), DAMAGE_TYPES, effect_label + ".value", normalized):
					return []
			"expertise_conditional":
				if not _require_keyword(effect.get("value"), EXPERTISE_CONDITIONS, effect_label + ".value", normalized):
					return []
			"sense":
				if not _require_keyword(effect.get("value"), SENSES, effect_label + ".value", normalized):
					return []
				if effect.has("amount"):
					if not _require_int(effect.get("amount"), effect_label + ".amount", 0, 600, normalized, true):
						return []
			"reroll_nat1", "movement_through_larger", "relentless_endurance", "savage_attacks":
				if not _require_int(effect.get("amount"), effect_label + ".amount", 1, 3, normalized, true):
					return []
			"flight":
				if not _require_int(effect.get("amount"), effect_label + ".amount", 1, 120, normalized, true):
					return []
			"cantrip":
				if not _is_nonempty_string(effect.get("value")):
					_fail("%s.value должен быть непустой строкой" % effect_label)
					return []
				var cantrip_value := String(effect["value"]).strip_edges()
				if not _is_snake_id(cantrip_value):
					_fail("%s.value малого фокуса должен быть в snake_case" % effect_label)
					return []
				normalized["value"] = cantrip_value
			"rule_note":
				if not _is_nonempty_string(effect.get("note")):
					_fail("%s.note должен быть непустой строкой" % effect_label)
					return []
				normalized["note"] = String(effect["note"]).strip_edges()
			"self_damage":
				if not _require_int(effect.get("amount"), effect_label + ".amount", 1, 50, normalized, true):
					return []
		if effect.has("note"):
			if not _is_nonempty_string(effect["note"]):
				_fail("%s.note должен быть непустой строкой" % effect_label)
				return []
			normalized["note"] = String(effect["note"]).strip_edges()
		result.append(normalized)
	return result


func _require_int(value: Variant, label: String, minimum: int, maximum: int, target: Dictionary, store: bool) -> bool:
	if not _is_integral_number(value):
		_fail("%s должен быть целым числом" % label)
		return false
	var number := int(value)
	if number < minimum or number > maximum:
		_fail("%s должен быть в диапазоне от %d до %d" % [label, minimum, maximum])
		return false
	if store:
		target["amount"] = number
	return true


func _require_keyword(value: Variant, allowed_values: Array, label: String, target: Dictionary) -> bool:
	if not _is_nonempty_string(value) or not allowed_values.has(String(value)):
		_fail("%s: недопустимое значение %s (ожидается одно из %s)" % [label, str(value), str(allowed_values)])
		return false
	target["value"] = String(value).strip_edges()
	return true


func _validate_ability_scores(raw: Variant, label: String, minimum: int, maximum: int, exact_all: bool, allow_empty: bool = false) -> Dictionary:
	if typeof(raw) != TYPE_DICTIONARY:
		_fail("%s должен быть объектом" % label)
		return {}
	var scores: Dictionary = raw
	if scores.is_empty():
		if not allow_empty:
			_fail("%s не должен быть пустым" % label)
			return {}
		return {}
	for key in scores.keys():
		if not ABILITY_IDS.has(String(key)):
			_fail("%s: неизвестная характеристика %s" % [label, String(key)])
			return {}
		var value: Variant = scores[key]
		if not _is_integral_number(value) or int(value) < minimum or int(value) > maximum:
			_fail("%s.%s должен быть целым от %d до %d" % [label, String(key), minimum, maximum])
			return {}
	if exact_all:
		for ability_id in ABILITY_IDS:
			if not scores.has(ability_id):
				_fail("%s: отсутствует характеристика %s" % [label, ability_id])
				return {}
	var normalized := {}
	for ability_id in ABILITY_IDS:
		if scores.has(ability_id):
			normalized[ability_id] = int(scores[ability_id])
	return normalized


func _validate_feature_table(raw: Variant, label: String) -> Array:
	# Таблица умений класса по уровням (homebrew-классы dnd.su):
	# [{level: 1..20, features: [непустые строки]}], уровни уникальны и возрастают.
	if typeof(raw) != TYPE_ARRAY:
		_fail("%s должен быть массивом" % label)
		return []
	var array: Array = raw
	if array.is_empty() or array.size() > 20:
		_fail("%s должен содержать от 1 до 20 уровней" % label)
		return []
	var result: Array = []
	var seen := {}
	var previous_level := 0
	for index in range(array.size()):
		var item_label := "%s[%d]" % [label, index]
		var raw_item: Variant = array[index]
		if typeof(raw_item) != TYPE_DICTIONARY:
			_fail("%s должен быть объектом" % item_label)
			return []
		var item: Dictionary = raw_item
		var item_fields := ["level", "features"]
		if not _check_keys(item, item_fields, item_fields, item_label):
			return []
		if not _is_integral_number(item["level"]) or int(item["level"]) < 1 or int(item["level"]) > 20:
			_fail("%s.level должен быть целым от 1 до 20" % item_label)
			return []
		var level := int(item["level"])
		if seen.has(level):
			_fail("%s: дублирующийся уровень %d" % [item_label, level])
			return []
		if level <= previous_level:
			_fail("%s: уровни должны возрастать" % item_label)
			return []
		seen[level] = true
		previous_level = level
		var raw_features: Variant = item["features"]
		if typeof(raw_features) != TYPE_ARRAY:
			_fail("%s.features должен быть массивом" % item_label)
			return []
		var features: Array = []
		for feature_index in range((raw_features as Array).size()):
			var feature_value: Variant = (raw_features as Array)[feature_index]
			if not _is_nonempty_string(feature_value):
				_fail("%s.features[%d] должен быть непустой строкой" % [item_label, feature_index])
				return []
			features.append(String(feature_value).strip_edges())
		if features.size() > 12:
			_fail("%s.features: не больше 12 умений на уровне" % item_label)
			return []
		result.append({"level": level, "features": features})
	return result


func _validate_skill_choices(raw: Variant, label: String, skill_ids: Dictionary) -> Dictionary:
	if typeof(raw) != TYPE_DICTIONARY:
		_fail("%s должен быть объектом" % label)
		return {}
	var choices: Dictionary = raw
	var fields := ["choose", "options"]
	if not _check_keys(choices, fields, fields, label):
		return {}
	if not _is_integral_number(choices["choose"]) or int(choices["choose"]) < 1 or int(choices["choose"]) > 6:
		_fail("%s.choose должен быть целым от 1 до 6" % label)
		return {}
	var options := _validate_ref_array(choices["options"], label + ".options", skill_ids, false)
	if not last_error.is_empty():
		return {}
	if int(choices["choose"]) > options.size():
		_fail("%s.choose не может превышать число options" % label)
		return {}
	return {"choose": int(choices["choose"]), "options": options}


func _validate_ref_array(raw: Variant, label: String, known: Dictionary, allow_empty: bool) -> Array:
	if typeof(raw) != TYPE_ARRAY:
		_fail("%s должен быть массивом" % label)
		return []
	var array: Array = raw
	if array.is_empty():
		if not allow_empty:
			_fail("%s не должен быть пустым" % label)
		return []
	var result: Array = []
	var seen := {}
	for index in range(array.size()):
		var value: Variant = array[index]
		if not _is_nonempty_string(value):
			_fail("%s[%d] должен быть непустой строкой" % [label, index])
			return []
		var ref_id := String(value).strip_edges()
		if seen.has(ref_id):
			_fail("%s[%d]: дублирующаяся ссылка %s" % [label, index, ref_id])
			return []
		if not known.has(ref_id):
			_fail("%s[%d]: неизвестная ссылка %s" % [label, index, ref_id])
			return []
		seen[ref_id] = true
		result.append(ref_id)
	return result


func _validate_ref_array_exact(raw: Variant, label: String, known: Dictionary, expected_size: int) -> Array:
	var result := _validate_ref_array(raw, label, known, false)
	if not last_error.is_empty():
		return []
	if result.size() != expected_size:
		_fail("%s должен содержать ровно %d уникальных ссылок" % [label, expected_size])
		return []
	return result


func _validate_string_set(raw: Variant, label: String, allowed_values: Array, min_size: int) -> Array:
	if typeof(raw) != TYPE_ARRAY:
		_fail("%s должен быть массивом" % label)
		return []
	var array: Array = raw
	if array.size() < min_size:
		_fail("%s должен содержать не меньше %d значений" % [label, min_size])
		return []
	var result: Array = []
	var seen := {}
	for index in range(array.size()):
		var value: Variant = array[index]
		if not _is_nonempty_string(value):
			_fail("%s[%d] должен быть непустой строкой" % [label, index])
			return []
		var text := String(value).strip_edges()
		if not allowed_values.is_empty() and not allowed_values.has(text):
			_fail("%s[%d]: недопустимое значение %s" % [label, index, text])
			return []
		if seen.has(text):
			_fail("%s[%d]: дублирующееся значение %s" % [label, index, text])
			return []
		seen[text] = true
		result.append(text)
	return result


func _validate_damage_type_array(raw: Variant, label: String) -> Array:
	if typeof(raw) != TYPE_ARRAY:
		_fail("%s должен быть массивом" % label)
		return []
	var array: Array = raw
	var result: Array = []
	var seen := {}
	for index in range(array.size()):
		var value: Variant = array[index]
		if not _is_enum_string(value, DAMAGE_TYPES):
			_fail("%s[%d]: недопустимый тип урона" % [label, index])
			return []
		var text := String(value).strip_edges()
		if seen.has(text):
			_fail("%s[%d]: дублирующееся значение %s" % [label, index, text])
			return []
		seen[text] = true
		result.append(text)
	return result


func _optional_tags(entry: Dictionary, label: String) -> Array:
	if not entry.has("tags"):
		return []
	var raw: Variant = entry["tags"]
	if typeof(raw) != TYPE_ARRAY:
		_fail("%s.tags должен быть массивом" % label)
		return []
	var array: Array = raw
	var result: Array = []
	var seen := {}
	for index in range(array.size()):
		var value: Variant = array[index]
		if not _is_nonempty_string(value):
			_fail("%s.tags[%d] должен быть непустой строкой" % [label, index])
			return []
		var text := String(value).strip_edges()
		if seen.has(text):
			_fail("%s.tags[%d]: дублирующееся значение %s" % [label, index, text])
			return []
		seen[text] = true
		result.append(text)
	return result


func _optional_adaptation(entry: Dictionary, label: String) -> String:
	if not entry.has("adaptation"):
		return ""
	var raw: Variant = entry["adaptation"]
	if not _is_nonempty_string(raw):
		_fail("%s.adaptation должен быть непустой строкой" % label)
		return ""
	return String(raw).strip_edges()


func _check_entries_root(root: Dictionary, label: String) -> bool:
	var fields := ["schema_version", "catalog", "entries"]
	if not _check_keys(root, fields, fields, label):
		return false
	if not _is_integral_number(root["schema_version"]) or int(root["schema_version"]) != SUPPORTED_CATALOG_SCHEMA_VERSION:
		_fail("%s: неподдерживаемая schema_version" % label)
		return false
	if typeof(root["catalog"]) != TYPE_STRING or String(root["catalog"]) != label:
		_fail("%s: поле catalog должно быть %s" % [label, label])
		return false
	if typeof(root["entries"]) != TYPE_ARRAY:
		_fail("%s.entries должен быть массивом" % label)
		return false
	var entries: Array = root["entries"]
	if entries.is_empty():
		_fail("%s.entries не должен быть пустым" % label)
		return false
	if entries.size() > MAX_ENTRIES:
		_fail("%s.entries: больше %d записей" % [label, MAX_ENTRIES])
		return false
	return true


func _entries_array(root: Dictionary, label: String) -> Array:
	if not _check_entries_root(root, label):
		return []
	return root["entries"]


func _entry_dict(value: Variant, label: String) -> Dictionary:
	if typeof(value) != TYPE_DICTIONARY:
		_fail("%s должен быть объектом" % label)
		return {}
	return value


func _check_id(entry: Dictionary, prefix: String, label: String, seen: Dictionary) -> bool:
	if not _is_nonempty_string(entry.get("id")):
		_fail("%s.id должен быть непустой строкой" % label)
		return false
	var entry_id := String(entry["id"]).strip_edges()
	if not entry_id.begins_with(prefix) or entry_id.length() <= prefix.length():
		_fail("%s.id должен начинаться с %s и иметь непустой суффикс (получено %s)" % [label, prefix, entry_id])
		return false
	if not _is_snake_id(entry_id):
		_fail("%s.id должен состоять из строчных латинских букв, цифр и _" % label)
		return false
	if seen.has(entry_id):
		_fail("%s: дублирующийся id %s" % [label, entry_id])
		return false
	seen[entry_id] = true
	return true


func _precollect_id_sets(raw_roots: Dictionary) -> Dictionary:
	var id_sets := {}
	for catalog in CATALOG_ORDER:
		if catalog == "progression":
			continue
		var ids := {}
		var root: Variant = raw_roots.get(catalog, {})
		if typeof(root) == TYPE_DICTIONARY:
			var raw_entries: Variant = (root as Dictionary).get("entries", null)
			if typeof(raw_entries) == TYPE_ARRAY:
				for entry in (raw_entries as Array):
					if typeof(entry) == TYPE_DICTIONARY and typeof((entry as Dictionary).get("id")) == TYPE_STRING:
						ids[String((entry as Dictionary)["id"])] = true
		id_sets[catalog] = ids
	var caster_ids := {}
	var classes_root: Variant = raw_roots.get("classes", {})
	if typeof(classes_root) == TYPE_DICTIONARY:
		var class_entries: Variant = (classes_root as Dictionary).get("entries", null)
		if typeof(class_entries) == TYPE_ARRAY:
			for entry in (class_entries as Array):
				if typeof(entry) == TYPE_DICTIONARY and _is_nonempty_string((entry as Dictionary).get("spellcasting_ability")):
					if typeof((entry as Dictionary).get("id")) == TYPE_STRING:
						caster_ids[String((entry as Dictionary)["id"])] = true
	id_sets["casters"] = caster_ids
	return id_sets


func _check_keys(dict: Dictionary, allowed: Array, required: Array, label: String) -> bool:
	for key in dict.keys():
		if not allowed.has(String(key)):
			_fail("%s: неизвестное поле %s" % [label, String(key)])
			return false
	for key in required:
		if not dict.has(key):
			_fail("%s: отсутствует поле %s" % [label, key])
			return false
	return true


func _is_nonempty_string(value: Variant) -> bool:
	return typeof(value) == TYPE_STRING and not String(value).strip_edges().is_empty()


func _is_enum_string(value: Variant, allowed_values: Array) -> bool:
	return _is_nonempty_string(value) and allowed_values.has(String(value))


func _is_number(value: Variant) -> bool:
	if typeof(value) == TYPE_INT:
		return true
	if typeof(value) == TYPE_FLOAT:
		return is_finite(float(value))
	return false


func _is_integral_number(value: Variant) -> bool:
	if typeof(value) == TYPE_INT:
		return true
	if typeof(value) == TYPE_FLOAT:
		var number := float(value)
		return is_finite(number) and number == floor(number) and number >= -2147483648.0 and number <= 2147483647.0
	return false


func _is_snake_id(value: String) -> bool:
	if value.is_empty():
		return false
	for index in range(value.length()):
		var code := value.unicode_at(index)
		var is_lower := code >= 97 and code <= 122
		var is_digit := code >= 48 and code <= 57
		if not (is_lower or is_digit or code == 95):
			return false
	return true


func _is_digit_1_to_9(value: String) -> bool:
	return value.length() == 1 and value.unicode_at(0) >= 49 and value.unicode_at(0) <= 57


func _is_dice(value: String) -> bool:
	# Up to 20 dice, standard die faces, modifier within -99..+99.
	var regex := RegEx.new()
	if regex.compile("^([1-9]|1[0-9]|20)d(4|6|8|10|12|20)([+-]([1-9]|[1-9][0-9]))?$") != OK:
		return false
	return regex.search(value) != null


func _is_hit_die(value: String) -> bool:
	var regex := RegEx.new()
	if regex.compile("^1d(6|8|10|12)$") != OK:
		return false
	return regex.search(value) != null


func _is_sha256(value: Variant) -> bool:
	if typeof(value) != TYPE_STRING:
		return false
	var text := String(value)
	if text.length() != 64:
		return false
	for index in range(text.length()):
		var code := text.unicode_at(index)
		var is_digit := code >= 48 and code <= 57
		var is_hex := code >= 97 and code <= 102
		if not (is_digit or is_hex):
			return false
	return true


func _fail(message: String) -> void:
	last_error = message
	push_warning("RPG catalog error: %s" % message)


func _fail_dict(message: String) -> Dictionary:
	_fail(message)
	return {}


func _fail_list(message: String) -> Array:
	_fail(message)
	return []
