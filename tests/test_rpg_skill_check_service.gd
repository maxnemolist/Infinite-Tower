extends SceneTree

const RpgCatalogLoader = preload("res://scripts/infrastructure/rpg/rpg_catalog_loader.gd")
const RpgProgressionService = preload("res://scripts/domain/rpg/rpg_progression_service.gd")
const RpgSkillCheckService = preload("res://scripts/domain/rpg/rpg_skill_check_service.gd")
const HeroContentLoader = preload("res://scripts/infrastructure/hero_content_loader.gd")

var _passed := 0
var _failed := 0
var _catalogs: Dictionary = {}
var _heroes: Array[Dictionary] = []
var _service := RpgSkillCheckService.new()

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
	print("\nRpgSkillCheck tests: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)

func _run_tests() -> void:
	_test_modifiers()
	_test_favored_enemy()
	_test_catalog_variants()
	_test_rolls()
	_test_explore_check()
	_test_invalid_inputs()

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

func _hero_at_level(hero_id: String, xp_amount: int) -> Dictionary:
	var hero := _clone_hero(hero_id)
	var progression = RpgProgressionService.new()
	var report: Dictionary = progression.apply_xp(hero, xp_amount, _catalogs)
	if not bool(report.get("ok", false)):
		_failed += 1
		printerr("FAIL: unable to level %s: %s" % [hero_id, String(report.get("error", ""))])
	return hero

func _test_modifiers() -> void:
	var lira := _clone_hero("h002")
	var survival: Dictionary = _service.skill_check_modifier(lira, "skill_survival", _catalogs)
	_check(bool(survival.get("ok", false)) and String(survival.get("reason", "")) == "", "modifier: lira survival ok")
	_check(String(survival.get("skill_id", "")) == "skill_survival" and String(survival.get("skill_name", "")) == "Выживание", "modifier: skill fields")
	_check(String(survival.get("ability_id", "")) == "WIS", "modifier: ability id from catalog")
	_check(int(survival.get("ability_modifier", 0)) == 2, "modifier: lira WIS modifier +2")
	_check(bool(survival.get("proficient", false)) and int(survival.get("proficiency_bonus", 0)) == 2, "modifier: proficient survival gives PB +2")
	_check(int(survival.get("total_modifier", 0)) == 6, "modifier: lira survival total +6 (WIS +2, PB +2, favored +2)")
	# Непрофициентный навык: без PB и без бонуса способности.
	var arcana: Dictionary = _service.skill_check_modifier(lira, "skill_arcana", _catalogs)
	_check(bool(arcana.get("ok", false)) and not bool(arcana.get("proficient", true)) and int(arcana.get("proficiency_bonus", -1)) == 0, "modifier: non-proficient skill has no PB")
	_check(String(arcana.get("ability_id", "")) == "INT" and int(arcana.get("ability_modifier", 0)) == -1 and int(arcana.get("ability_bonus", -1)) == 0, "modifier: arcana INT -1, no favored bonus")
	_check(int(arcana.get("total_modifier", 0)) == -1, "modifier: arcana total -1")
	# Профициентный навык без способности: бонус способности не применяется.
	var perception: Dictionary = _service.skill_check_modifier(lira, "skill_perception", _catalogs)
	_check(bool(perception.get("proficient", false)) and int(perception.get("ability_modifier", 0)) == 2 and int(perception.get("proficiency_bonus", 0)) == 2, "modifier: perception WIS +2, PB +2")
	_check(int(perception.get("ability_bonus", -1)) == 0 and (perception.get("ability_bonus_ids", []) as Array).is_empty(), "modifier: favored enemy only affects survival")
	_check(int(perception.get("total_modifier", 0)) == 4, "modifier: perception total +4")
	# Герой без способности: h001 (Воин, человек +1 ко всем характеристикам: WIS 13+1=14 → +2, PB 2).
	var rein := _clone_hero("h001")
	var rein_survival: Dictionary = _service.skill_check_modifier(rein, "skill_survival", _catalogs)
	_check(bool(rein_survival.get("ok", false)) and int(rein_survival.get("ability_modifier", 0)) == 2 and int(rein_survival.get("ability_bonus", -1)) == 0, "modifier: warrior survival WIS +2 (human), no ability bonus")
	_check(int(rein_survival.get("total_modifier", 0)) == 4 and (rein_survival.get("ability_bonus_names", []) as Array).is_empty(), "modifier: warrior survival total +4")
	# Уровень 5: бонус мастерства +3.
	var lira5 := _hero_at_level("h002", 6500)
	var survival5: Dictionary = _service.skill_check_modifier(lira5, "skill_survival", _catalogs)
	_check(int(survival5.get("proficiency_bonus", 0)) == 3 and int(survival5.get("total_modifier", 0)) == 7, "modifier: level 5 archer survival total +7")
	var rein5 := _hero_at_level("h001", 6500)
	var rein5_survival: Dictionary = _service.skill_check_modifier(rein5, "skill_survival", _catalogs)
	_check(int(rein5_survival.get("proficiency_bonus", 0)) == 3 and int(rein5_survival.get("total_modifier", 0)) == 5, "modifier: level 5 warrior survival total +5")
	# Нормализация id навыка (trim) и невалидный/пустой id.
	var trimmed: Dictionary = _service.skill_check_modifier(lira, "  skill_survival  ", _catalogs)
	_check(bool(trimmed.get("ok", false)) and int(trimmed.get("total_modifier", 0)) == 6, "modifier: skill id trimmed")
	_check(not bool(_service.skill_check_modifier(lira, "", _catalogs).get("ok", true)), "modifier: empty skill id rejected")
	_check(String(_service.skill_check_modifier(lira, "skill_missing", _catalogs).get("reason", "")) == "unknown_skill", "modifier: unknown skill rejected")

func _test_favored_enemy() -> void:
	var lira := _clone_hero("h002")
	var with_ability: Dictionary = _service.skill_check_modifier(lira, "skill_survival", _catalogs)
	_check(int(with_ability.get("ability_bonus", 0)) == 2, "favored: +2 ability bonus")
	_check((with_ability.get("ability_bonus_ids", []) as Array) == ["ability_favored_enemy"], "favored: bonus source id")
	_check((with_ability.get("ability_bonus_names", []) as Array) == ["Заклятый враг"], "favored: bonus source name")
	var disabled: Dictionary = _service.skill_check_modifier(lira, "skill_survival", _catalogs, {"abilities_enabled": false})
	_check(bool(disabled.get("ok", false)) and int(disabled.get("ability_bonus", -1)) == 0 and int(disabled.get("total_modifier", 0)) == 4, "favored: abilities_enabled=false removes bonus")
	_check((disabled.get("ability_bonus_ids", []) as Array).is_empty() and (disabled.get("ability_bonus_names", []) as Array).is_empty(), "favored: disabled bonus has no sources")
	var non_bool_option: Dictionary = _service.skill_check_modifier(lira, "skill_survival", _catalogs, {"abilities_enabled": "no"})
	_check(int(non_bool_option.get("ability_bonus", -1)) == 2, "favored: non-bool option keeps default enabled")
	# Герой без способности в профиле, но с кастомным каталогом не получает бонус.
	var warrior := _clone_hero("h001")
	var warrior_result: Dictionary = _service.skill_check_modifier(warrior, "skill_survival", _catalogs)
	_check(int(warrior_result.get("ability_bonus", -1)) == 0, "favored: hero without ability gets no bonus")
	# Снятие способности из профиля убирает бонус.
	var lira_removed := _clone_hero("h002")
	(lira_removed["rpg"] as Dictionary)["abilities"] = []
	var removed_result: Dictionary = _service.skill_check_modifier(lira_removed, "skill_survival", _catalogs)
	_check(bool(removed_result.get("ok", false)) and int(removed_result.get("ability_bonus", -1)) == 0 and int(removed_result.get("total_modifier", 0)) == 4, "favored: ability removed from profile removes bonus")

func _test_catalog_variants() -> void:
	var lira := _clone_hero("h002")
	# Кастомный каталог: эффект favored_enemy меняет значение/тип/активацию.
	var catalogs: Dictionary = _catalogs.duplicate(true)
	for entry in (catalogs["class_abilities"] as Array):
		if typeof(entry) == TYPE_DICTIONARY and String((entry as Dictionary).get("id", "")) == "ability_favored_enemy":
			(entry as Dictionary)["effects"] = [
				{"type": "skill_bonus", "value": "skill_survival", "amount": 15},
				{"type": "skill_bonus", "value": "skill_survival", "amount": 15}
			]
	var capped: Dictionary = _service.skill_check_modifier(lira, "skill_survival", catalogs)
	_check(int(capped.get("ability_bonus", 0)) == 20, "variants: ability bonus capped at 20")
	catalogs = _catalogs.duplicate(true)
	for entry in (catalogs["class_abilities"] as Array):
		if typeof(entry) == TYPE_DICTIONARY and String((entry as Dictionary).get("id", "")) == "ability_favored_enemy":
			(entry as Dictionary)["effects"] = [{"type": "skill_bonus", "value": "skill_survival", "amount": 25}]
	var out_of_range: Dictionary = _service.skill_check_modifier(lira, "skill_survival", catalogs)
	_check(int(out_of_range.get("ability_bonus", -1)) == 0, "variants: effect amount above cap ignored")
	catalogs = _catalogs.duplicate(true)
	for entry in (catalogs["class_abilities"] as Array):
		if typeof(entry) == TYPE_DICTIONARY and String((entry as Dictionary).get("id", "")) == "ability_favored_enemy":
			(entry as Dictionary)["effects"] = [{"type": "skill_bonus", "value": "skill_perception", "amount": 3}]
	var other_skill: Dictionary = _service.skill_check_modifier(lira, "skill_survival", catalogs)
	_check(int(other_skill.get("ability_bonus", -1)) == 0, "variants: effect for another skill ignored")
	var perception_custom: Dictionary = _service.skill_check_modifier(lira, "skill_perception", catalogs)
	_check(int(perception_custom.get("ability_bonus", 0)) == 3 and int(perception_custom.get("total_modifier", 0)) == 7, "variants: custom skill_bonus applies to matching skill")
	catalogs = _catalogs.duplicate(true)
	for entry in (catalogs["class_abilities"] as Array):
		if typeof(entry) == TYPE_DICTIONARY and String((entry as Dictionary).get("id", "")) == "ability_favored_enemy":
			(entry as Dictionary)["activation"] = "action"
	var active_ability: Dictionary = _service.skill_check_modifier(lira, "skill_survival", catalogs)
	_check(int(active_ability.get("ability_bonus", -1)) == 0, "variants: non-passive ability ignored")
	catalogs = _catalogs.duplicate(true)
	for entry in (catalogs["class_abilities"] as Array):
		if typeof(entry) == TYPE_DICTIONARY and String((entry as Dictionary).get("id", "")) == "ability_favored_enemy":
			(entry as Dictionary)["effects"] = [
				{"type": "skill_bonus", "value": "skill_survival", "amount": 0},
				{"type": "skill_bonus", "value": "skill_survival", "amount": 1.5},
				{"type": "skill_bonus", "value": "skill_survival", "amount": "2"},
				{"type": "skill_bonus", "value": "skill_survival", "amount": true},
				{"type": "skill_bonus", "value": "skill_survival", "amount": -3},
				{"type": "other", "value": "skill_survival", "amount": 4},
				"bad"
			]
	var invalid_effects: Dictionary = _service.skill_check_modifier(lira, "skill_survival", catalogs)
	_check(int(invalid_effects.get("ability_bonus", -1)) == 0 and (invalid_effects.get("ability_bonus_ids", []) as Array).is_empty(), "variants: invalid effects ignored")
	# Повреждённый каталог class_abilities отклоняется валидацией профиля без падения.
	var broken_catalogs: Dictionary = _catalogs.duplicate(true)
	broken_catalogs["class_abilities"] = "bad"
	var broken_result: Dictionary = _service.skill_check_modifier(lira, "skill_survival", broken_catalogs)
	_check(not bool(broken_result.get("ok", true)) and String(broken_result.get("reason", "")) == "invalid_rpg", "variants: broken class_abilities safe")

func _test_rolls() -> void:
	var lira := _clone_hero("h002")
	var first: Dictionary = _service.roll_skill_check(lira, "skill_survival", _catalogs, 12, 12345)
	_check(bool(first.get("ok", false)) and int(first.get("seed", 0)) == 12345, "roll: ok with seed")
	_check(int(first.get("roll", 0)) >= 1 and int(first.get("roll", 0)) <= 20, "roll: d20 in 1..20")
	_check(int(first.get("total", 0)) == int(first.get("roll", 0)) + 6, "roll: total = roll + modifier")
	_check(bool(first.get("success", false)) == (int(first.get("total", 0)) >= 12), "roll: success = total >= dc")
	var second: Dictionary = _service.roll_skill_check(lira, "skill_survival", _catalogs, 12, 12345)
	_check(int(second.get("roll", 0)) == int(first.get("roll", 0)) and int(second.get("total", 0)) == int(first.get("total", 0)), "roll: same seed deterministic")
	var rolls := {}
	var success_seed := -1
	var failure_seed := -1
	for seed_value in range(1, 120):
		var result: Dictionary = _service.roll_skill_check(lira, "skill_survival", _catalogs, 12, seed_value)
		rolls[int(result.get("roll", 0))] = true
		if success_seed < 0 and bool(result.get("success", false)):
			success_seed = seed_value
		if failure_seed < 0 and not bool(result.get("success", true)):
			failure_seed = seed_value
	_check(rolls.size() >= 15, "roll: d20 varies across seeds")
	_check(success_seed > 0 and failure_seed > 0, "roll: both success and failure reachable")
	# Граница: success при total == dc.
	if success_seed > 0:
		var success_result: Dictionary = _service.roll_skill_check(lira, "skill_survival", _catalogs, 12, success_seed)
		var boundary_dc := int(success_result.get("total", 0))
		_check(bool(_service.roll_skill_check(lira, "skill_survival", _catalogs, boundary_dc, success_seed).get("success", false)), "roll: total == dc is success")
		_check(not bool(_service.roll_skill_check(lira, "skill_survival", _catalogs, boundary_dc + 1, success_seed).get("success", true)), "roll: total < dc is failure")
	# Навык без бонуса способности (arcana): total = roll - 1.
	var arcana: Dictionary = _service.roll_skill_check(lira, "skill_arcana", _catalogs, 10, 777)
	_check(int(arcana.get("total", 0)) == int(arcana.get("roll", 0)) - 1, "roll: negative modifier applied")
	# abilities_enabled=false уменьшает total на 2.
	var without_ability: Dictionary = _service.roll_skill_check(lira, "skill_survival", _catalogs, 12, 12345, {"abilities_enabled": false})
	_check(int(without_ability.get("roll", 0)) == int(first.get("roll", 0)) and int(without_ability.get("total", 0)) == int(first.get("total", 0)) - 2, "roll: abilities_enabled=false lowers total by 2")

func _test_explore_check() -> void:
	var lira := _clone_hero("h002")
	var check: Dictionary = _service.explore_check(lira, _catalogs, 1)
	_check(bool(check.get("ok", false)) and String(check.get("skill_id", "")) == "skill_survival", "explore: survival check")
	_check(int(check.get("dc", 0)) == 12 and int(check.get("game_time", 0)) == 1, "explore: dc 12 and game time recorded")
	_check(int(check.get("seed", 0)) == _service.check_seed("guild_explore", "h002", "skill_survival", 1), "explore: deterministic seed")
	var again: Dictionary = _service.explore_check(lira, _catalogs, 1)
	_check(int(again.get("roll", 0)) == int(check.get("roll", 0)) and int(again.get("total", 0)) == int(check.get("total", 0)), "explore: deterministic result")
	_check(int(check.get("ability_bonus", 0)) == 2 and int(check.get("total_modifier", 0)) == 6, "explore: favored enemy +2 included")
	if bool(check.get("success", false)):
		_check(int(check.get("reward_gold", 0)) == 10 and int(check.get("reward_gold", 0)) == _service.EXPLORE_GOLD_REWARD, "explore: success reward 10")
	else:
		_check(int(check.get("reward_gold", -1)) == 0, "explore: failure reward 0")
	# Поиск времени, где разведка успешна и где провалена.
	var success_time := 0
	var failure_time := 0
	for game_time in range(1, 80):
		var probe: Dictionary = _service.explore_check(lira, _catalogs, game_time)
		if bool(probe.get("success", false)) and success_time == 0:
			success_time = game_time
			_check(int(probe.get("reward_gold", 0)) == 10, "explore: success reward")
		if not bool(probe.get("success", true)) and failure_time == 0:
			failure_time = game_time
			_check(int(probe.get("reward_gold", -1)) == 0, "explore: failure reward zero")
	_check(success_time > 0 and failure_time > 0, "explore: both outcomes reachable across game_time")
	# Без способности (Воин) модификатор +4 (WIS +2 с расовым бонусом, PB +2), способность не применяется.
	var rein := _clone_hero("h001")
	var rein_check: Dictionary = _service.explore_check(rein, _catalogs, 1)
	_check(bool(rein_check.get("ok", false)) and int(rein_check.get("total_modifier", 0)) == 4 and int(rein_check.get("ability_bonus", -1)) == 0, "explore: warrior total +4")
	# abilities_enabled=false понижает шансы, но проверка валидна.
	var disabled: Dictionary = _service.explore_check(lira, _catalogs, 1, {"abilities_enabled": false})
	_check(bool(disabled.get("ok", false)) and int(disabled.get("total_modifier", 0)) == 4, "explore: abilities_enabled=false total +4")
	# check_seed стабилен и различается по времени/герою/навыку.
	_check(_service.check_seed("guild_explore", "h002", "skill_survival", 1) == _service.check_seed("guild_explore", "h002", "skill_survival", 1), "seed: stable")
	_check(_service.check_seed("guild_explore", "h002", "skill_survival", 1) != _service.check_seed("guild_explore", "h002", "skill_survival", 2), "seed: varies by game time")
	_check(_service.check_seed("guild_explore", "h002", "skill_survival", 1) != _service.check_seed("guild_explore", "h001", "skill_survival", 1), "seed: varies by hero")
	_check(_service.check_seed("guild_explore", "h002", "skill_survival", 1) != _service.check_seed("guild_explore", "h002", "skill_perception", 1), "seed: varies by skill")
	_check(int(_service.check_seed("s", "h", "k", 0)) >= 0 and int(_service.check_seed("s", "h", "k", 0)) < 2147483647, "seed: within int32 positive range")

func _test_invalid_inputs() -> void:
	var lira := _clone_hero("h002")
	_check(String(_service.skill_check_modifier(null, "skill_survival", _catalogs).get("reason", "")) == "invalid_input", "invalid: null hero")
	_check(String(_service.skill_check_modifier(lira, "skill_survival", {}).get("reason", "")) == "invalid_input", "invalid: empty catalogs")
	var no_rpg := _clone_hero("h002")
	no_rpg.erase("rpg")
	_check(String(_service.skill_check_modifier(no_rpg, "skill_survival", _catalogs).get("reason", "")) == "invalid_rpg", "invalid: hero without rpg")
	var bad_rpg := _clone_hero("h002")
	(bad_rpg["rpg"] as Dictionary).erase("race_id")
	_check(String(_service.skill_check_modifier(bad_rpg, "skill_survival", _catalogs).get("reason", "")) == "invalid_rpg", "invalid: malformed rpg")
	var invalid_skill_catalogs: Dictionary = _catalogs.duplicate(true)
	for entry in (invalid_skill_catalogs["skills"] as Array):
		if typeof(entry) == TYPE_DICTIONARY and String((entry as Dictionary).get("id", "")) == "skill_survival":
			(entry as Dictionary)["ability_id"] = "BAD"
	_check(String(_service.skill_check_modifier(lira, "skill_survival", invalid_skill_catalogs).get("reason", "")) == "invalid_skill", "invalid: skill with bad ability")
	# invalid dc/seed не бросают кубик и возвращают ok=false.
	for bad_dc in ["12", null, 1.5, true, NAN, INF, 1e20, -1e20, 2147483648, -2147483649]:
		var bad_dc_result: Dictionary = _service.roll_skill_check(lira, "skill_survival", _catalogs, bad_dc, 1)
		_check(not bool(bad_dc_result.get("ok", true)) and String(bad_dc_result.get("reason", "")) == "invalid_dc", "invalid: dc rejected (%s)" % str(bad_dc))
	for bad_seed in ["1", null, 1.5, true, NAN, INF, 1e20, -1e20, 2147483648, -2147483649]:
		var bad_seed_result: Dictionary = _service.roll_skill_check(lira, "skill_survival", _catalogs, 12, bad_seed)
		_check(not bool(bad_seed_result.get("ok", true)) and String(bad_seed_result.get("reason", "")) == "invalid_seed", "invalid: seed rejected (%s)" % str(bad_seed))
	# Границы int32 для dc/seed принимаются.
	var bounds: Dictionary = _service.roll_skill_check(lira, "skill_survival", _catalogs, 2147483647, -2147483648)
	_check(bool(bounds.get("ok", false)) and int(bounds.get("dc", 0)) == 2147483647 and int(bounds.get("seed", 0)) == -2147483648, "invalid: int32 dc/seed bounds accepted")
	# Мутаций героя/каталогов нет.
	var hero_before := JSON.stringify(lira)
	var catalogs_before := JSON.stringify(_catalogs)
	_service.skill_check_modifier(lira, "skill_survival", _catalogs)
	_service.roll_skill_check(lira, "skill_survival", _catalogs, 12, 12345)
	_service.explore_check(lira, _catalogs, 1)
	_check(JSON.stringify(lira) == hero_before, "invalid: hero is not mutated")
	_check(JSON.stringify(_catalogs) == catalogs_before, "invalid: catalogs are not mutated")
	# Уровень 6 в полной таблице 1–20 валиден с PB 3; > 20 отклоняется.
	var level6 := _clone_hero("h002")
	level6["level"] = 6
	var level6_result: Dictionary = _service.skill_check_modifier(level6, "skill_survival", _catalogs)
	_check(bool(level6_result.get("ok", false)) and int(level6_result.get("proficiency_bonus", -1)) == 3 and int(level6_result.get("total_modifier", 0)) == 7, "invalid: level 6 valid with PB 3")
	var level20 := _clone_hero("h002")
	level20["level"] = 20
	var level20_result: Dictionary = _service.skill_check_modifier(level20, "skill_survival", _catalogs)
	_check(bool(level20_result.get("ok", false)) and int(level20_result.get("proficiency_bonus", -1)) == 6 and int(level20_result.get("total_modifier", 0)) == 10, "invalid: level 20 valid with PB 6")
	var level21 := _clone_hero("h002")
	level21["level"] = 21
	_check(String(_service.skill_check_modifier(level21, "skill_survival", _catalogs).get("reason", "")) == "invalid_rpg", "invalid: level 21 rejected")
	# Integral float dc/seed принимаются.
	var float_dc: Dictionary = _service.roll_skill_check(lira, "skill_survival", _catalogs, 12.0, 1.0)
	_check(bool(float_dc.get("ok", false)) and int(float_dc.get("dc", 0)) == 12 and int(float_dc.get("seed", 0)) == 1, "invalid: integral float dc/seed accepted")
	# Ошибка модификатора пробрасывается из roll/explore.
	_check(String(_service.roll_skill_check(no_rpg, "skill_survival", _catalogs, 12, 1).get("reason", "")) == "invalid_rpg", "invalid: roll propagates modifier error")
	var broken_check: Dictionary = _service.explore_check(no_rpg, _catalogs, 1)
	_check(not bool(broken_check.get("ok", true)) and String(broken_check.get("reason", "")) == "invalid_rpg", "invalid: explore propagates modifier error")
	# Герой с нечисловым level не падает (валидация отклоняет).
	var bad_level := _clone_hero("h002")
	bad_level["level"] = "x"
	_check(String(_service.skill_check_modifier(bad_level, "skill_survival", _catalogs).get("reason", "")) == "invalid_rpg", "invalid: non-numeric level rejected by rpg validation")
