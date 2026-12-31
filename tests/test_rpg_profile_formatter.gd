extends SceneTree

const RpgCatalogLoader = preload("res://scripts/infrastructure/rpg/rpg_catalog_loader.gd")
const RpgProgressionService = preload("res://scripts/domain/rpg/rpg_progression_service.gd")
const RpgProfileFormatter = preload("res://scripts/presentation/rpg_profile_formatter.gd")
const HeroLifeFormatter = preload("res://scripts/presentation/hero_life_formatter.gd")
const HeroContentLoader = preload("res://scripts/infrastructure/hero_content_loader.gd")

var _passed := 0
var _failed := 0
var _catalogs: Dictionary = {}
var _heroes: Array[Dictionary] = []
var _formatter := RpgProfileFormatter.new()

func _init() -> void:
	var loader = RpgCatalogLoader.new()
	_catalogs = loader.load_all()
	if _catalogs.is_empty():
		printerr("FAIL: unable to load RPG catalogs: %s" % loader.last_error)
		quit(1)
		return
	var content_loader = HeroContentLoader.new()
	_heroes = content_loader.load_starting_party()
	if _heroes.size() != 5:
		printerr("FAIL: unable to load hero content: %s" % content_loader.last_error)
		quit(1)
		return
	_run_tests()
	print("\nRpgProfileFormatter tests: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)

func _run_tests() -> void:
	_test_heroes_real_data()
	_test_progression_display()
	_test_fallbacks_and_separation()
	_test_malformed_and_unknown_data()
	_test_no_mutation()

func _check(condition: bool, message: String) -> void:
	if condition:
		_passed += 1
	else:
		_failed += 1
		printerr("FAIL: " + message)

func _clone_hero(hero_id: String) -> Dictionary:
	for hero in _heroes:
		if String(hero.get("id", "")) == hero_id:
			return hero.duplicate(true)
	return {}

func _test_heroes_real_data() -> void:
	var h001 := _clone_hero("h001")
	var text: String = _formatter.format(h001, _catalogs)
	_check(text.begins_with("RPG-профиль"), "h001: header")
	_check(text.contains("Народ: Люди • Класс: Воин • Специализация: Авангард"), "h001: identity line")
	_check(text.contains("Предыстория: Ветеран стражи"), "h001: background")
	_check(text.contains("Уровень: 1 • Опыт: 0 (до следующего уровня: 300) • Бонус мастерства: +2"), "h001: progression line")
	_check(text.contains("СИЛ 16 (+3)"), "h001: STR 16 +3")
	_check(text.contains("ЛОВ 13 (+1)"), "h001: DEX 13 +1")
	_check(text.contains("ТЕЛ 15 (+2)"), "h001: CON 15 +2")
	_check(text.contains("ИНТ 11 (+0)"), "h001: INT 11 +0")
	_check(text.contains("МДР 14 (+2)"), "h001: WIS 14 +2")
	_check(text.contains("ХАР 9 (-1)"), "h001: CHA 9 -1")
	_check(text.contains("Навыки: Атлетика, Внимательность, Выживание"), "h001: skills")
	_check(text.contains("Владения: лёгкие доспехи, средние доспехи, тяжёлые доспехи, щиты, простое оружие, воинское оружие"), "h001: proficiencies")
	_check(text.contains("Заклинания: —"), "h001: no spells")
	_check(text.contains("Способности: Второе дыхание"), "h001: abilities")
	_check(text.contains("Экипировка: оружие — Клинок стража (+4 к урону); броня — Кожаный доспех (+1 к защите); безделушка — Походный фонарь"), "h001: equipment with bonuses")
	_check(text.contains("Инвентарь: Настой восстановления ×1"), "h001: inventory line")
	_check(not text.contains("race_human") and not text.contains("class_warrior") and not text.contains("item_guard_blade") and not text.contains("skill_athletics"), "h001: raw ids not shown")
	_check(text.split("\n").size() == 11, "h001: eleven formatted lines")

	var h002_text: String = _formatter.format(_clone_hero("h002"), _catalogs)
	_check(h002_text.contains("Народ: Эльфы • Класс: Лучник • Специализация: Мастер тени"), "h002: identity")
	_check(h002_text.contains("ЛОВ 17 (+3)"), "h002: elf DEX 15+2=17")
	_check(h002_text.contains("СИЛ 12 (+1)") and h002_text.contains("ИНТ 8 (-1)"), "h002: other ability scores")
	_check(h002_text.contains("Скрытность") and h002_text.contains("Выживание"), "h002: skills")
	_check(h002_text.contains("Способности: Заклятый враг"), "h002: abilities")
	_check(h002_text.contains("оружие — Лук разведчика (+3 к урону)"), "h002: bow bonus")
	_check(h002_text.contains("Инвентарь: Настой восстановления ×1"), "h002: inventory line")
	_check(h002_text.contains("броня — Кожаный доспех (+1 к защите)"), "h002: armor bonus")

	var h003_text: String = _formatter.format(_clone_hero("h003"), _catalogs)
	_check(h003_text.contains("Народ: Эльфы • Класс: Маг • Специализация: —"), "h003: identity without subclass")
	_check(h003_text.contains("Предыстория: Ученик библиотеки"), "h003: background")
	_check(h003_text.contains("Заклинания: Уголёк, Мерцающая завеса, Веер искр"), "h003: spells")
	_check(h003_text.contains("Способности: Магическое восстановление"), "h003: abilities")
	_check(h003_text.contains("оружие — нет; броня — Кожаный доспех (+1 к защите); безделушка — Походный фонарь"), "h003: no weapon, armor and trinket")
	_check(h003_text.contains("ЛОВ 16 (+3)"), "h003: DEX 14+2=16")

	var h004_text: String = _formatter.format(_clone_hero("h004"), _catalogs)
	_check(h004_text.contains("Народ: Люди • Класс: Поддержка • Специализация: Хранитель очага"), "h004: identity")
	_check(h004_text.contains("Заклинания: Тёплый свет, Мерцающая завеса"), "h004: spells")
	_check(h004_text.contains("МДР 16 (+3)"), "h004: WIS 15+1=16")
	_check(h004_text.contains("Способности: Молитва восстановления"), "h004: abilities")
	_check(h004_text.contains("Владения: лёгкие доспехи, средние доспехи, щиты, простое оружие"), "h004: proficiencies")
	_check(h004_text.contains("Инвентарь: Настой восстановления ×2"), "h004: stacked inventory quantity")

	var h005_text: String = _formatter.format(_clone_hero("h005"), _catalogs)
	_check(h005_text.contains("Народ: Дворфы • Класс: Страж • Специализация: —"), "h005: identity")
	_check(h005_text.contains("ТЕЛ 16 (+3)"), "h005: dwarf CON 14+2=16")
	_check(h005_text.contains("Навыки: Атлетика, Внимательность, Убеждение"), "h005: skills")
	_check(h005_text.contains("оружие — Клинок стража (+4 к урону); броня — Щит стража (+2 к защите); безделушка — Походный фонарь"), "h005: shield bonus")
	_check(h005_text.contains("Способности: Возложение рук"), "h005: abilities")

func _test_progression_display() -> void:
	var progression = RpgProgressionService.new()
	var hero := _clone_hero("h002")
	progression.apply_xp(hero, 300, _catalogs)
	var level_two_text: String = _formatter.format(hero, _catalogs)
	_check(level_two_text.contains("Уровень: 2 • Опыт: 300 (до следующего уровня: 600) • Бонус мастерства: +2"), "level 2: progression line")
	_check(not level_two_text.contains("Заклятый враг, Дополнительная атака"), "level 2: archer still only favored enemy")
	_check(level_two_text.contains("Способности: Заклятый враг"), "level 2: archer abilities")
	var warrior := _clone_hero("h001")
	progression.apply_xp(warrior, 300, _catalogs)
	var warrior_text: String = _formatter.format(warrior, _catalogs)
	_check(warrior_text.contains("Способности: Второе дыхание, Рывок действия"), "level 2: warrior unlocks action surge in UI")
	progression.apply_xp(hero, 6200, _catalogs)
	var max_text: String = _formatter.format(hero, _catalogs)
	_check(max_text.contains("Уровень: 5 • Опыт: 6500 (до следующего уровня: 7500) • Бонус мастерства: +3"), "level 5: next threshold to level 6 shown")
	progression.apply_xp(hero, 348500, _catalogs)
	var level20_text: String = _formatter.format(hero, _catalogs)
	_check(level20_text.contains("Уровень: 20 • Опыт: 355000 (максимальный уровень) • Бонус мастерства: +6"), "level 20: max level display")
	_check(max_text.contains("Способности: Заклятый враг, Добивающий удар, Дополнительная атака"), "level 3+/5: subclass and class abilities shown")
	var invalid_level := _clone_hero("h001")
	invalid_level["level"] = 0
	var invalid_text: String = _formatter.format(invalid_level, _catalogs)
	_check(invalid_text.contains("Уровень: — • Опыт: 0"), "invalid level: fallback progression line")

func _test_fallbacks_and_separation() -> void:
	var no_rpg := _clone_hero("h001")
	no_rpg.erase("rpg")
	_check(_formatter.format(no_rpg, _catalogs) == "RPG-профиль: не назначен.", "no rpg: placeholder")
	var null_rpg := _clone_hero("h001")
	null_rpg["rpg"] = null
	_check(_formatter.format(null_rpg, _catalogs) == "RPG-профиль: не назначен.", "null rpg: placeholder")
	var bad_rpg := _clone_hero("h001")
	bad_rpg["rpg"] = "bad"
	_check(_formatter.format(bad_rpg, _catalogs) == "RPG-профиль: данные недоступны.", "non-dict rpg: unavailable")
	_check(_formatter.format("hero", _catalogs) == "RPG-профиль: данные недоступны.", "non-dict hero: unavailable")

	var life_formatter = HeroLifeFormatter.new()
	var life_text: String = life_formatter.format(_clone_hero("h001"))
	var rpg_text: String = _formatter.format(_clone_hero("h001"), _catalogs)
	_check(not life_text.contains("RPG-профиль") and not life_text.contains("Народ:"), "separation: life formatter has no rpg block")
	_check(not rpg_text.contains("Личность") and not rpg_text.contains("Настроение"), "separation: rpg formatter has no life block")
	_check(not rpg_text.contains("Подробности личности"), "separation: rpg output independent")

func _test_malformed_and_unknown_data() -> void:
	var empty_rpg := _clone_hero("h001")
	empty_rpg["rpg"] = {}
	var empty_text: String = _formatter.format(empty_rpg, _catalogs)
	_check(empty_text.contains("RPG-профиль"), "empty rpg: header")
	_check(empty_text.contains("Народ: — • Класс: — • Специализация: —"), "empty rpg: identity placeholders")
	_check(empty_text.contains("Предыстория: —"), "empty rpg: background placeholder")
	_check(empty_text.contains("Характеристики: СИЛ —, ЛОВ —, ТЕЛ —, ИНТ —, МДР —, ХАР —"), "empty rpg: ability placeholders")
	_check(empty_text.contains("Навыки: —") and empty_text.contains("Владения: —"), "empty rpg: skills/proficiencies placeholders")
	_check(empty_text.contains("Заклинания: —") and empty_text.contains("Способности: —"), "empty rpg: spells/abilities placeholders")
	_check(empty_text.contains("Экипировка: оружие — нет; броня — нет; безделушка — нет"), "empty rpg: equipment placeholders")
	_check(empty_text.contains("Инвентарь: —"), "empty rpg: inventory placeholder")

	var unknown_rpg := {
		"race_id": "race_missing",
		"class_id": "class_missing",
		"subclass_id": "subclass_missing",
		"background_id": "background_missing",
		"ability_scores": {"STR": 15, "DEX": "bad"},
		"skills": ["skill_missing"],
		"proficiencies": ["custom_tag"],
		"known_spells": ["spell_missing"],
		"abilities": ["ability_missing"],
		"equipment": {"weapon": "item_missing"},
		"inventory": [{"item_id": "item_missing", "quantity": 3}]
	}
	var unknown_hero := _clone_hero("h001")
	unknown_hero["rpg"] = unknown_rpg
	var unknown_text: String = _formatter.format(unknown_hero, _catalogs)
	_check(unknown_text.contains("Народ: race_missing • Класс: class_missing • Специализация: subclass_missing"), "unknown ids: fallback to raw ids")
	_check(unknown_text.contains("Предыстория: background_missing"), "unknown background: fallback")
	_check(unknown_text.contains("СИЛ 15 (+2)") and unknown_text.contains("ЛОВ —"), "unknown/malformed scores: mixed fallback")
	_check(unknown_text.contains("Навыки: skill_missing") and unknown_text.contains("Владения: custom_tag"), "unknown skills/proficiencies: fallback")
	_check(unknown_text.contains("Заклинания: spell_missing") and unknown_text.contains("Способности: ability_missing"), "unknown spells/abilities: fallback")
	_check(unknown_text.contains("оружие — item_missing; броня — нет; безделушка — нет"), "unknown equipment: fallback without bonuses")
	_check(unknown_text.contains("Инвентарь: item_missing ×3"), "unknown inventory: fallback without crash")
	_check(not unknown_text.contains("к урону"), "invalid profile: no equipment bonus text")
	_check(not unknown_text.contains("к защите"), "invalid profile: no defense bonus text")

	var broken_equipment := _clone_hero("h001")
	broken_equipment["rpg"]["equipment"] = "bad"
	broken_equipment["rpg"]["skills"] = "bad"
	broken_equipment["rpg"]["proficiencies"] = [5, ""]
	broken_equipment["rpg"]["known_spells"] = []
	broken_equipment["rpg"]["abilities"] = [null]
	broken_equipment["rpg"]["inventory"] = "bad"
	var broken_text: String = _formatter.format(broken_equipment, _catalogs)
	_check(broken_text.contains("Навыки: —") and broken_text.contains("Владения: —"), "malformed arrays: placeholders")
	_check(broken_text.contains("Экипировка: оружие — нет; броня — нет; безделушка — нет"), "malformed equipment: placeholders")
	_check(broken_text.contains("Инвентарь: —"), "malformed inventory: placeholder")
	var bad_inventory := _clone_hero("h001")
	bad_inventory["rpg"]["inventory"] = [{"item_id": 5, "quantity": 1}, {"item_id": "item_restoration_draught", "quantity": 0}, {"item_id": "item_restoration_draught", "quantity": 1}, {"item_id": "item_restoration_draught", "quantity": 2}]
	var bad_inventory_text: String = _formatter.format(bad_inventory, _catalogs)
	_check(bad_inventory_text.contains("Инвентарь: Настой восстановления ×1"), "inventory fallback: skips invalid entries and duplicates")
	var huge_inventory := _clone_hero("h001")
	var many_inventory: Array = []
	for index in range(12):
		many_inventory.append({"item_id": "item_%d" % index, "quantity": 2147483647})
	huge_inventory["rpg"]["inventory"] = many_inventory
	var huge_text: String = _formatter.format(huge_inventory, _catalogs)
	_check(huge_text.contains("Инвентарь: item_0 ×99, item_1 ×99, item_2 ×99, item_3 ×99, item_4 ×99, item_5 ×99, item_6 ×99, item_7 ×99") and not huge_text.contains("item_8"), "inventory fallback: entries and quantity clamped")
	_check(broken_text.contains("СИЛ 15 (+2)") and not broken_text.contains("СИЛ 16"), "invalid profile: base scores without racial bonus")

	var null_races: Dictionary = _catalogs.duplicate(true)
	null_races["races"] = null
	var null_races_text: String = _formatter.format(_clone_hero("h001"), null_races)
	_check(null_races_text.begins_with("RPG-профиль") and null_races_text.contains("Народ: race_human"), "null races catalog: safe fallback without crash")
	_check(null_races_text.contains("Предыстория: Ветеран стражи"), "null races catalog: other catalogs still used")
	_check(null_races_text.contains("СИЛ 15 (+2)") and not null_races_text.contains("к урону"), "null races catalog: base scores and no equipment bonuses")
	var int_races: Dictionary = _catalogs.duplicate(true)
	int_races["races"] = 5
	var int_races_text: String = _formatter.format(_clone_hero("h001"), int_races)
	_check(int_races_text.contains("СИЛ 15 (+2)") and int_races_text.contains("Народ: race_human"), "malformed races catalog: safe fallback without crash")

	var broken_progression: Dictionary = _catalogs.duplicate(true)
	broken_progression["progression"] = null
	var broken_progression_text: String = _formatter.format(_clone_hero("h001"), broken_progression)
	_check(broken_progression_text.contains("Народ: Люди • Класс: Воин"), "broken progression: profile still valid")
	_check(broken_progression_text.contains("СИЛ 16 (+3)"), "broken progression: effective scores preserved")
	_check(broken_progression_text.contains("Уровень: 1 • Опыт: 0") and not broken_progression_text.contains("Бонус мастерства"), "broken progression: fallback line without PB")
	_check(broken_progression_text.contains("Клинок стража (+4 к урону)"), "broken progression: equipment bonuses preserved")

	var huge_xp := _clone_hero("h001")
	huge_xp["xp"] = 1e300
	var huge_xp_text: String = _formatter.format(huge_xp, _catalogs)
	_check(huge_xp_text.contains("Опыт: —"), "overflow xp: rejected in fallback line")

	var no_catalogs_text: String = _formatter.format(_clone_hero("h001"), {})
	_check(no_catalogs_text.contains("Народ: race_human • Класс: class_warrior • Специализация: subclass_vanguard"), "no catalogs: raw ids fallback")
	_check(no_catalogs_text.contains("СИЛ 15 (+2)"), "no catalogs: base ability score without race bonus")
	_check(no_catalogs_text.contains("Навыки: skill_athletics, skill_perception, skill_survival"), "no catalogs: raw skill ids")
	_check(no_catalogs_text.contains("оружие — item_guard_blade"), "no catalogs: raw item id")
	_check(no_catalogs_text.contains("Инвентарь: item_restoration_draught ×1"), "no catalogs: raw inventory item id")
	var bad_catalogs_text: String = _formatter.format(_clone_hero("h001"), [])
	_check(bad_catalogs_text.contains("Народ: race_human"), "non-dict catalogs: fallback without crash")

func _test_no_mutation() -> void:
	var hero := _clone_hero("h001")
	var hero_snapshot := JSON.stringify(hero)
	var catalogs_snapshot := JSON.stringify(_catalogs)
	_formatter.format(hero, _catalogs)
	_check(JSON.stringify(hero) == hero_snapshot, "no mutation: hero unchanged")
	_check(JSON.stringify(_catalogs) == catalogs_snapshot, "no mutation: catalogs unchanged")
	_formatter.format({}, _catalogs)
	_formatter.format(hero, {})
	_check(JSON.stringify(hero) == hero_snapshot and JSON.stringify(_catalogs) == catalogs_snapshot, "no mutation: edge calls leave data intact")
