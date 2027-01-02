extends SceneTree
## TD-45 (срез 2): коллекция героев и управление составом отряда —
## доменные операции GameSession (резерв → отряд, отряд → резерв, обмен),
## представление коллекции и форматтер.

const GameSession = preload("res://scripts/application/game_session.gd")
const HeroCollectionFormatter = preload("res://scripts/presentation/hero_collection_formatter.gd")
const HeroContentLoader = preload("res://scripts/infrastructure/hero_content_loader.gd")
const SaveManagerScript = preload("res://scripts/core/save_manager.gd")

const TEST_DIR := "user://hero_collection_tests"
const TEST_PATH := "user://hero_collection_tests/collection_save.json"

var _passed := 0
var _failed := 0

func _init() -> void:
	var dir_error := DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(TEST_DIR))
	if dir_error != OK and DirAccess.open(TEST_DIR) == null:
		printerr("FAIL: unable to create test directory %s (error %d)" % [TEST_DIR, dir_error])
		quit(1)
		return
	_cleanup()
	_run_tests()
	_cleanup()
	print("\nHeroCollection tests: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)

func _check(condition: bool, message: String) -> void:
	if condition:
		_passed += 1
	else:
		_failed += 1
		printerr("FAIL: " + message)

func _cleanup() -> void:
	var dir := DirAccess.open(TEST_DIR)
	if dir == null:
		return
	for file_name in dir.get_files():
		DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_DIR + "/" + file_name))

func _simple_hero(hero_id: String) -> Dictionary:
	return {
		"id": hero_id,
		"name": "Тестовый герой",
		"class": "Воин",
		"level": 1,
		"hp": 100,
		"max_hp": 100,
		"attack": 10,
		"defense": 5,
		"alive": true,
		"xp": 0
	}

func _base_payload() -> Dictionary:
	return {
		"version": 1,
		"schema_version": 2,
		"heroes": [_simple_hero("h001")],
		"floor": 1,
		"gold": 100
	}

func _write_raw(path: String, text: String) -> bool:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(text)
	file.close()
	return true

func _expect_invalid_payload(payload: Dictionary, label: String) -> void:
	_cleanup()
	if not _write_raw(TEST_PATH, JSON.stringify(payload)):
		_check(false, "invalid (%s): write raw failed" % label)
		return
	var manager = SaveManagerScript.new(TEST_PATH)
	var loaded: Dictionary = manager.load_game()
	_check(loaded.is_empty(), "invalid (%s): load result empty" % label)
	_check(manager.last_load_status == SaveManagerScript.LOAD_INVALID_STRUCTURE, "invalid (%s): INVALID_STRUCTURE (got %d)" % [label, manager.last_load_status])

func _templates() -> Dictionary:
	var loader = HeroContentLoader.new()
	var result := {}
	for hero in loader.load_hero_templates("res://data/gacha_heroes.json"):
		result[String(hero.get("id", ""))] = hero
	return result

# Legacy-состояние (старый сейв): 5 фиксированных героев, гильдия открыта.
# Новая игра (solo start) создаёт одного сгенерированного героя и блокирует
# операции состава до этажа 6.
func _apply_legacy_party(session: GameSession) -> void:
	var party: Array[Dictionary] = HeroContentLoader.new().load_starting_party()
	session.heroes.clear()
	# Этап N2: активный отряд — 4 героя (лимит 5→4).
	for index in range(mini(party.size(), 4)):
		session.heroes.append(party[index].duplicate(true))
	session.reserve.clear()
	session.solo_start = false
	session.starter_seed = 0
	session.floor_number = 1
	session.gold = 100

func _new_session() -> GameSession:
	_cleanup()
	var session = GameSession.new(TEST_PATH)
	session.new_game_seed = 424242
	session.load_or_create()
	_apply_legacy_party(session)
	return session

func _new_solo_session() -> GameSession:
	_cleanup()
	var session = GameSession.new(TEST_PATH)
	session.new_game_seed = 424242
	session.load_or_create()
	return session

func _ids(list: Array) -> Array:
	var result := []
	for hero in list:
		if typeof(hero) == TYPE_DICTIONARY:
			result.append(String((hero as Dictionary).get("id", "")))
	return result

func _snapshot(session: GameSession) -> String:
	return JSON.stringify({
		"heroes": session.heroes,
		"reserve": session.reserve,
		"gold": session.gold,
		"gacha": session.gacha_state
	})

func _run_tests() -> void:
	_test_formatter_panel()
	_test_formatter_roster_lines()
	_test_formatter_failure_labels()
	_test_initial_state_and_collection_view()
	_test_promote_into_free_slot()
	_test_promote_failures_and_no_mutation()
	_test_demote_and_order()
	_test_demote_failures_and_no_mutation()
	_test_swap()
	_test_swap_failures_and_no_mutation()
	_test_duplicate_id_guards()
	_test_duplicate_ids_within_lists()
	_test_save_manager_id_invariants()
	_test_collection_view_details_and_copy()
	_test_collection_view_malformed_fields()
	_test_persistence_roundtrip()
	_test_solo_start_defaults_and_guild_lock()

# --- Форматтер --------------------------------------------------------------

func _test_formatter_panel() -> void:
	var formatter = HeroCollectionFormatter.new()
	var entries: Array = []
	for index in range(5):
		entries.append({"hero_id": "h%03d" % (index + 1), "location": "party", "in_party": true, "slot": index})
	for index in range(2):
		entries.append({"hero_id": "g10%d" % (index + 1), "location": "reserve", "in_party": false, "slot": index})
	var summary: String = formatter.format_panel(entries)
	_check(summary == "В отряде: 5 / 4   •   В резерве: 2 / 21   •   Всего героев: 7", "panel: summary text (got '%s')" % summary)
	var empty_summary: String = formatter.format_panel([])
	_check(empty_summary == "Коллекция пуста: героев пока нет.", "panel: empty collection message")
	var custom: String = formatter.format_panel(entries, 3, 10)
	_check(custom.contains("5 / 3") and custom.contains("2 / 10"), "panel: custom limits")
	var mixed: Array = [
		{"location": "reserve"},
		{"location": "party"},
		{"in_party": false, "location": "reserve"},
		{"location": "reserve", "in_party": "false"},
		"bad",
		42,
		{"location": "unknown"},
		{},
	]
	var mixed_summary: String = formatter.format_panel(mixed)
	_check(mixed_summary == "В отряде: 1 / 4   •   В резерве: 3 / 21   •   Всего героев: 4", "panel: malformed entries handled (got '%s')" % mixed_summary)
	var negative_limits: String = formatter.format_panel(entries, -1, -5)
	_check(negative_limits.contains("5 / 0") and negative_limits.contains("2 / 0"), "panel: negative limits clamp to 0")

func _test_formatter_roster_lines() -> void:
	var formatter = HeroCollectionFormatter.new()
	var promote: String = formatter.format_roster_change({
		"ok": true, "action": "promote", "hero_id": "g101", "hero_name": "Тим", "party_index": 4, "reserve_index": 0
	})
	_check(promote == "Герой «Тим»: резерв → отряд (место 5).", "roster: promote line (got '%s')" % promote)
	var demote: String = formatter.format_roster_change({
		"ok": true, "action": "demote", "hero_id": "h001", "hero_name": "Рейн", "party_index": 0, "reserve_index": 1
	})
	_check(demote == "Герой «Рейн»: отряд → резерв (в резерве 2).", "roster: demote line (got '%s')" % demote)
	var swap: String = formatter.format_roster_change({
		"ok": true, "action": "swap", "hero_id": "g101", "hero_name": "Тим",
		"party_hero_id": "h002", "party_hero_name": "Лира",
		"party_index": 1, "reserve_index": 0
	})
	_check(swap == "Герой «Тим»: резерв → отряд (место 2); «Лира»: отряд → резерв (в резерве 1).", "roster: swap line (got '%s')" % swap)
	var fallback_id: String = formatter.format_roster_change({"ok": true, "action": "promote", "hero_id": "g101", "party_index": 0})
	_check(fallback_id == "Герой «g101»: резерв → отряд (место 1).", "roster: fallback to hero id (got '%s')" % fallback_id)
	var fallback_name: String = formatter.format_roster_change({"ok": true, "action": "demote", "party_index": -1, "reserve_index": -1})
	_check(fallback_name == "Герой «Герой»: отряд → резерв (в резерве 1).", "roster: fallback name and slot clamp (got '%s')" % fallback_name)
	var swap_fallback: String = formatter.format_roster_change({"ok": true, "action": "swap", "hero_name": "Тим", "party_index": 0, "reserve_index": 0})
	_check(swap_fallback == "Герой «Тим»: резерв → отряд (место 1); «Герой»: отряд → резерв (в резерве 1).", "roster: swap fallback name (got '%s')" % swap_fallback)
	var malformed_indices: String = formatter.format_roster_change({
		"ok": true, "action": "promote", "hero_name": "Тим", "party_index": "oops", "reserve_index": null
	})
	_check(malformed_indices == "Герой «Тим»: резерв → отряд (место 1).", "roster: malformed indices fall back to slot 1 (got '%s')" % malformed_indices)
	var float_index: String = formatter.format_roster_change({
		"ok": true, "action": "demote", "hero_name": "Рейн", "reserve_index": 2.0
	})
	_check(float_index == "Герой «Рейн»: отряд → резерв (в резерве 3).", "roster: integral float index accepted (got '%s')" % float_index)
	var failed: String = formatter.format_roster_change({
		"ok": false, "action": "promote", "hero_id": "g101", "reason": "party_full", "party_index": -1
	})
	_check(failed == "", "roster: failed result yields empty line")
	var missing_ok: String = formatter.format_roster_change({"action": "promote", "hero_name": "Тим", "party_index": 0})
	_check(missing_ok == "", "roster: result without ok yields empty line")
	var unknown: String = formatter.format_roster_change({"ok": true, "action": "teleport", "hero_name": "Тим"})
	_check(unknown == "", "roster: unknown action yields empty line")
	var empty: String = formatter.format_roster_change({})
	_check(empty == "", "roster: empty result yields empty line")
	# Форматтер не мутирует вход.
	var source := {"ok": true, "action": "promote", "hero_name": "Тим", "party_index": 2}
	var before := JSON.stringify(source)
	formatter.format_roster_change(source)
	_check(JSON.stringify(source) == before, "roster: formatter does not mutate input")

func _test_formatter_failure_labels() -> void:
	var formatter = HeroCollectionFormatter.new()
	var expected := {
		"invalid_hero_id": "не указан герой",
		"reserve_hero_not_found": "герой не найден в резерве",
		"party_hero_not_found": "герой не найден в отряде",
		"party_full": "отряд заполнен (не больше 4 героев)",
		"party_too_small": "в отряде должен остаться хотя бы один герой",
		"reserve_full": "резерв заполнен (не больше 21 героя)",
		"hero_already_in_party": "герой уже в отряде",
		"hero_already_in_reserve": "герой уже в резерве",
		"duplicate_hero_id": "обнаружены дублирующиеся id героев",
		"same_hero": "нельзя заменить героя им же",
		"guild_locked": "сначала пройдите сольные этажи"
	}
	for reason in expected.keys():
		_check(formatter.failure_label(String(reason)) == String(expected[reason]), "labels: %s" % String(reason))
	_check(formatter.failure_label("unknown_reason") == "unknown_reason", "labels: unknown reason passthrough")
	_check(formatter.failure_label("") == "", "labels: empty reason passthrough")

# --- Сессия: promote / demote / swap ---------------------------------------

func _test_initial_state_and_collection_view() -> void:
	var session = _new_session()
	_check(_ids(session.heroes) == ["h001", "h002", "h003", "h004"], "init: starting party order (limit 4)")
	_check(session.reserve.is_empty(), "init: reserve empty")
	var view: Array = session.get_collection_view()
	_check(view.size() == 4, "init: collection has four entries (party limit 4)")
	var first: Dictionary = view[0]
	_check(String(first.get("hero_id", "")) == "h001" and String(first.get("name", "")) == "Рейн", "init: first entry hero id/name")
	_check(String(first.get("location", "")) == "party" and bool(first.get("in_party", false)) and int(first.get("slot", -1)) == 0, "init: first entry location/slot")
	_check(int(first.get("level", 0)) == 1 and int(first.get("max_hp", 0)) > 0 and int(first.get("attack", 0)) > 0 and int(first.get("defense", 0)) > 0, "init: first entry stats populated")
	_check(String(first.get("class", "")) == "Воин" and String(first.get("rarity", "")) == "R", "init: first entry class/rarity")
	_check(int(first.get("duplicate_count", -1)) == 0, "init: duplicate count zero by default")

func _test_promote_into_free_slot() -> void:
	# Этап N2: лимит отряда 4 — освобождаем слот, снимая последнего героя h004.
	var session = _new_session()
	var demote: Dictionary = session.demote_party_hero("h004")
	_check(bool(demote.get("ok", false)), "promote setup: demote h004 ok")
	var before_hero: String = JSON.stringify(session.reserve[0])
	var promoted: Dictionary = session.promote_reserve_hero("h004")
	_check(bool(promoted.get("ok", false)) and String(promoted.get("reason", "x")) == "", "promote: ok with empty reason")
	_check(String(promoted.get("action", "")) == "promote" and String(promoted.get("hero_id", "")) == "h004" and String(promoted.get("hero_name", "")) == "Мира", "promote: result identity")
	_check(String(promoted.get("from", "")) == "reserve" and String(promoted.get("to", "")) == "party", "promote: from/to")
	_check(int(promoted.get("party_index", -1)) == 3 and int(promoted.get("reserve_index", -1)) == 0, "promote: indices")
	_check(int(promoted.get("party_size", -1)) == 4 and int(promoted.get("reserve_size", -1)) == 0, "promote: sizes after")
	_check(_ids(session.heroes) == ["h001", "h002", "h003", "h004"], "promote: hero appended to party end")
	_check(session.reserve.is_empty(), "promote: removed from reserve")
	_check(JSON.stringify(session.heroes[3]) == before_hero, "promote: hero data preserved exactly")
	# trim идентификатора.
	var session2 = _new_session()
	session2.demote_party_hero("h002")
	var trimmed: Dictionary = session2.promote_reserve_hero("  h002  ")
	_check(bool(trimmed.get("ok", false)) and String(trimmed.get("hero_id", "")) == "h002", "promote: id trimmed")
	_check(_ids(session2.heroes) == ["h001", "h003", "h004", "h002"], "promote: trimmed hero appended")
	# Резерв с несколькими героями: переносится именно выбранный, порядок остальных сохраняется.
	var session3 = _new_session()
	var templates := _templates()
	session3.demote_party_hero("h004")
	session3.reserve.append((templates["g101"] as Dictionary).duplicate(true))
	session3.reserve.append((templates["g103"] as Dictionary).duplicate(true))
	var pick: Dictionary = session3.promote_reserve_hero("g101")
	_check(bool(pick.get("ok", false)) and int(pick.get("reserve_index", -1)) == 1 and int(pick.get("party_index", -1)) == 3, "promote: picks selected reserve hero")
	_check(_ids(session3.heroes) == ["h001", "h002", "h003", "g101"], "promote: party order with new hero")
	_check(_ids(session3.reserve) == ["h004", "g103"], "promote: remaining reserve order preserved")

func _test_promote_failures_and_no_mutation() -> void:
	var session = _new_session()
	var templates := _templates()
	session.reserve.append((templates["g101"] as Dictionary).duplicate(true))
	var before := _snapshot(session)
	var party_full: Dictionary = session.promote_reserve_hero("g101")
	_check(not bool(party_full.get("ok", true)) and String(party_full.get("reason", "")) == "party_full", "promote fail: party_full")
	_check(_snapshot(session) == before, "promote fail: party_full does not mutate")
	var empty_id: Dictionary = session.promote_reserve_hero("   ")
	_check(not bool(empty_id.get("ok", true)) and String(empty_id.get("reason", "")) == "invalid_hero_id", "promote fail: invalid_hero_id")
	var unknown: Dictionary = session.promote_reserve_hero("missing")
	_check(not bool(unknown.get("ok", true)) and String(unknown.get("reason", "")) == "reserve_hero_not_found", "promote fail: reserve_hero_not_found")
	var in_party: Dictionary = session.promote_reserve_hero("h001")
	_check(not bool(in_party.get("ok", true)) and String(in_party.get("reason", "")) == "hero_already_in_party", "promote fail: hero already in party")
	_check(_snapshot(session) == before, "promote fail: failed calls do not mutate")

func _test_demote_and_order() -> void:
	var session = _new_session()
	var before_h002: String = JSON.stringify(session.heroes[1])
	var demoted: Dictionary = session.demote_party_hero("h002")
	_check(bool(demoted.get("ok", false)) and String(demoted.get("reason", "x")) == "", "demote: ok")
	_check(String(demoted.get("action", "")) == "demote" and String(demoted.get("hero_id", "")) == "h002" and String(demoted.get("hero_name", "")) == "Лира", "demote: result identity")
	_check(String(demoted.get("from", "")) == "party" and String(demoted.get("to", "")) == "reserve", "demote: from/to")
	_check(int(demoted.get("party_index", -1)) == 1 and int(demoted.get("reserve_index", -1)) == 0, "demote: indices")
	_check(int(demoted.get("party_size", -1)) == 3 and int(demoted.get("reserve_size", -1)) == 1, "demote: sizes after")
	_check(_ids(session.heroes) == ["h001", "h003", "h004"], "demote: party order preserved without hero")
	_check(_ids(session.reserve) == ["h002"], "demote: hero appended to reserve")
	_check(JSON.stringify(session.reserve[0]) == before_h002, "demote: hero data preserved exactly")
	var second: Dictionary = session.demote_party_hero("h004")
	_check(bool(second.get("ok", false)) and int(second.get("party_index", -1)) == 2 and int(second.get("reserve_index", -1)) == 1, "demote: second demote indices")
	_check(_ids(session.heroes) == ["h001", "h003"] and _ids(session.reserve) == ["h002", "h004"], "demote: order after two demotions")
	# trim идентификатора.
	var trimmed: Dictionary = session.demote_party_hero(" h003 ")
	_check(bool(trimmed.get("ok", false)) and String(trimmed.get("hero_id", "")) == "h003", "demote: id trimmed")
	_check(_ids(session.reserve) == ["h002", "h004", "h003"], "demote: trimmed hero appended")

func _test_demote_failures_and_no_mutation() -> void:
	var session = _new_session()
	var before := _snapshot(session)
	var empty_id: Dictionary = session.demote_party_hero("")
	_check(not bool(empty_id.get("ok", true)) and String(empty_id.get("reason", "")) == "invalid_hero_id", "demote fail: invalid_hero_id")
	var unknown: Dictionary = session.demote_party_hero("missing")
	_check(not bool(unknown.get("ok", true)) and String(unknown.get("reason", "")) == "party_hero_not_found", "demote fail: party_hero_not_found")
	_check(_snapshot(session) == before, "demote fail: failed calls do not mutate")
	# Герой уже в резерве.
	session.demote_party_hero("h001")
	var after_demote := _snapshot(session)
	var already_reserve: Dictionary = session.demote_party_hero("h001")
	_check(not bool(already_reserve.get("ok", true)) and String(already_reserve.get("reason", "")) == "hero_already_in_reserve", "demote fail: hero_already_in_reserve")
	_check(_snapshot(session) == after_demote, "demote fail: already in reserve does not mutate")
	# Последний герой в отряде.
	var solo = _new_session()
	var solo_hero: Dictionary = solo.heroes[0]
	solo.heroes.clear()
	solo.heroes.append(solo_hero)
	var solo_before := _snapshot(solo)
	var too_small: Dictionary = solo.demote_party_hero("h001")
	_check(not bool(too_small.get("ok", true)) and String(too_small.get("reason", "")) == "party_too_small", "demote fail: party_too_small")
	_check(_snapshot(solo) == solo_before, "demote fail: party_too_small does not mutate")
	# Полный резерв.
	var full = _new_session()
	for index in range(SaveManagerScript.MAX_RESERVE_SIZE):
		full.reserve.append({"id": "r%02d" % index})
	var full_before := _snapshot(full)
	var reserve_full: Dictionary = full.demote_party_hero("h001")
	_check(not bool(reserve_full.get("ok", true)) and String(reserve_full.get("reason", "")) == "reserve_full", "demote fail: reserve_full")
	_check(_snapshot(full) == full_before, "demote fail: reserve_full does not mutate")

func _test_swap() -> void:
	var session = _new_session()
	var templates := _templates()
	session.reserve.append((templates["g101"] as Dictionary).duplicate(true))
	session.reserve.append((templates["g103"] as Dictionary).duplicate(true))
	var before_g101: String = JSON.stringify(session.reserve[0])
	var before_h002: String = JSON.stringify(session.heroes[1])
	var swapped: Dictionary = session.swap_reserve_and_party(" g101 ", "h002")
	_check(bool(swapped.get("ok", false)) and String(swapped.get("reason", "x")) == "", "swap: ok")
	_check(String(swapped.get("action", "")) == "swap" and String(swapped.get("hero_id", "")) == "g101" and String(swapped.get("hero_name", "")) == "Тим", "swap: moved reserve hero identity")
	_check(String(swapped.get("party_hero_id", "")) == "h002" and String(swapped.get("party_hero_name", "")) == "Лира", "swap: moved party hero identity")
	_check(String(swapped.get("from", "")) == "reserve" and String(swapped.get("to", "")) == "party", "swap: from/to")
	_check(int(swapped.get("party_index", -1)) == 1 and int(swapped.get("reserve_index", -1)) == 0, "swap: indices preserved")
	_check(int(swapped.get("party_size", -1)) == 4 and int(swapped.get("reserve_size", -1)) == 2, "swap: sizes unchanged")
	_check(_ids(session.heroes) == ["h001", "g101", "h003", "h004"], "swap: reserve hero takes party slot")
	_check(_ids(session.reserve) == ["h002", "g103"], "swap: party hero takes reserve slot")
	_check(JSON.stringify(session.heroes[1]) == before_g101, "swap: reserve hero data preserved")
	_check(JSON.stringify(session.reserve[0]) == before_h002, "swap: party hero data preserved")

func _test_swap_failures_and_no_mutation() -> void:
	var session = _new_session()
	var templates := _templates()
	session.reserve.append((templates["g101"] as Dictionary).duplicate(true))
	var before := _snapshot(session)
	var empty_reserve: Dictionary = session.swap_reserve_and_party("", "h001")
	_check(not bool(empty_reserve.get("ok", true)) and String(empty_reserve.get("reason", "")) == "invalid_hero_id", "swap fail: empty reserve id")
	var empty_party: Dictionary = session.swap_reserve_and_party("g101", "  ")
	_check(not bool(empty_party.get("ok", true)) and String(empty_party.get("reason", "")) == "invalid_hero_id", "swap fail: empty party id")
	var same: Dictionary = session.swap_reserve_and_party("h001", "h001")
	_check(not bool(same.get("ok", true)) and String(same.get("reason", "")) == "same_hero", "swap fail: same_hero")
	var unknown_reserve: Dictionary = session.swap_reserve_and_party("missing", "h001")
	_check(not bool(unknown_reserve.get("ok", true)) and String(unknown_reserve.get("reason", "")) == "reserve_hero_not_found", "swap fail: reserve_hero_not_found")
	var unknown_party: Dictionary = session.swap_reserve_and_party("g101", "missing")
	_check(not bool(unknown_party.get("ok", true)) and String(unknown_party.get("reason", "")) == "party_hero_not_found", "swap fail: party_hero_not_found")
	var party_as_reserve: Dictionary = session.swap_reserve_and_party("h001", "g101")
	_check(not bool(party_as_reserve.get("ok", true)) and String(party_as_reserve.get("reason", "")) == "hero_already_in_party", "swap fail: party hero passed as reserve id")
	var reserve_as_party: Dictionary = session.swap_reserve_and_party("g101", "g101")
	_check(not bool(reserve_as_party.get("ok", true)) and String(reserve_as_party.get("reason", "")) == "same_hero", "swap fail: identical ids rejected as same_hero")
	var reserve_in_party_slot: Dictionary = session.swap_reserve_and_party("missing_party_candidate", "missing")
	_check(not bool(reserve_in_party_slot.get("ok", true)) and String(reserve_in_party_slot.get("reason", "")) == "reserve_hero_not_found", "swap fail: both missing reports reserve first")
	_check(_snapshot(session) == before, "swap fail: failed calls do not mutate")
	# Резервный герой передан как party_hero_id (а в отряде его нет) — отказ.
	var session2 = _new_session()
	session2.demote_party_hero("h004")
	session2.reserve.append((templates["g101"] as Dictionary).duplicate(true))
	var before2 := _snapshot(session2)
	var reserve_as_party_swap: Dictionary = session2.swap_reserve_and_party("g101", "h004")
	_check(not bool(reserve_as_party_swap.get("ok", true)) and String(reserve_as_party_swap.get("reason", "")) == "hero_already_in_reserve", "swap fail: reserve hero passed as party id")
	_check(_snapshot(session2) == before2, "swap fail: cross-slot duplicate does not mutate")

func _test_duplicate_id_guards() -> void:
	# Защита от повреждённого in-memory состояния: один id в отряде и резерве.
	var session = _new_session()
	session.reserve.append(session.heroes[0].duplicate(true))
	var before := _snapshot(session)
	var promote: Dictionary = session.promote_reserve_hero("h001")
	_check(not bool(promote.get("ok", true)) and String(promote.get("reason", "")) == "hero_already_in_party", "dup guard: promote duplicate rejected")
	var demote: Dictionary = session.demote_party_hero("h001")
	_check(not bool(demote.get("ok", true)) and String(demote.get("reason", "")) == "hero_already_in_reserve", "dup guard: demote duplicate rejected")
	var swap: Dictionary = session.swap_reserve_and_party("h001", "h002")
	_check(not bool(swap.get("ok", true)) and String(swap.get("reason", "")) == "hero_already_in_party", "dup guard: swap duplicate rejected")
	_check(_snapshot(session) == before, "dup guard: no mutation")

func _test_duplicate_ids_within_lists() -> void:
	# Дубль внутри резерва: promote/swap отклоняются и не разносят id по отряду и резерву.
	var session = _new_session()
	var templates := _templates()
	var g101: Dictionary = (templates["g101"] as Dictionary).duplicate(true)
	session.reserve.append(g101.duplicate(true))
	session.reserve.append(g101.duplicate(true))
	var before_reserve_dup := _snapshot(session)
	var promote_dup: Dictionary = session.promote_reserve_hero("g101")
	_check(not bool(promote_dup.get("ok", true)) and String(promote_dup.get("reason", "")) == "duplicate_hero_id", "within reserve: promote rejected as duplicate_hero_id")
	var swap_dup_reserve: Dictionary = session.swap_reserve_and_party("g101", "h001")
	_check(not bool(swap_dup_reserve.get("ok", true)) and String(swap_dup_reserve.get("reason", "")) == "duplicate_hero_id", "within reserve: swap rejected as duplicate_hero_id")
	_check(_snapshot(session) == before_reserve_dup, "within reserve: no mutation")
	# Дубль внутри отряда: demote/swap отклоняются.
	var session2 = _new_session()
	var h001_copy: Dictionary = (session2.heroes[0] as Dictionary).duplicate(true)
	session2.heroes[1] = h001_copy
	session2.reserve.append((templates["g101"] as Dictionary).duplicate(true))
	var before_party_dup := _snapshot(session2)
	var demote_dup: Dictionary = session2.demote_party_hero("h001")
	_check(not bool(demote_dup.get("ok", true)) and String(demote_dup.get("reason", "")) == "duplicate_hero_id", "within party: demote rejected as duplicate_hero_id")
	var swap_dup_party: Dictionary = session2.swap_reserve_and_party("g101", "h001")
	_check(not bool(swap_dup_party.get("ok", true)) and String(swap_dup_party.get("reason", "")) == "duplicate_hero_id", "within party: swap rejected as duplicate_hero_id")
	_check(_snapshot(session2) == before_party_dup, "within party: no mutation")
	# Дубль чужого id в резерве не мешает операции над другим героем.
	var session3 = _new_session()
	var h004_copy: Dictionary = (session3.heroes[3] as Dictionary).duplicate(true)
	session3.demote_party_hero("h002")
	session3.reserve.append(h004_copy.duplicate(true))
	session3.reserve.append(h004_copy.duplicate(true))
	var promote_other: Dictionary = session3.promote_reserve_hero("h002")
	_check(bool(promote_other.get("ok", false)), "other id: duplicate of another id does not block promote")
	_check(_ids(session3.heroes) == ["h001", "h003", "h004", "h002"], "other id: promote appends selected hero")

func _test_save_manager_id_invariants() -> void:
	var base := _base_payload()
	# Дубли id внутри heroes отклоняются.
	var dup_heroes := base.duplicate(true)
	dup_heroes["heroes"] = [_simple_hero("h001"), _simple_hero("h001")]
	_expect_invalid_payload(dup_heroes, "heroes duplicate id")
	var dup_heroes_trim := base.duplicate(true)
	dup_heroes_trim["heroes"] = [_simple_hero("h001"), _simple_hero(" h001 ")]
	_expect_invalid_payload(dup_heroes_trim, "heroes duplicate id after trim")
	# id героя нормализуется trim при загрузке (сейв с пробелами вокруг id).
	_cleanup()
	var padded := _base_payload()
	padded["heroes"] = [_simple_hero(" h001 ")]
	padded["reserve"] = [_simple_hero(" g101 ")]
	_check(_write_raw(TEST_PATH, JSON.stringify(padded)), "padded ids: raw save written")
	var manager = SaveManagerScript.new(TEST_PATH)
	var loaded: Dictionary = manager.load_game()
	_check(manager.last_load_status == SaveManagerScript.LOAD_OK, "padded ids: load OK")
	if not loaded.is_empty():
		_check(String((loaded.get("heroes", []) as Array)[0].get("id", "")) == "h001", "padded ids: hero id trimmed on load")
		_check(String((loaded.get("reserve", []) as Array)[0].get("id", "")) == "g101", "padded ids: reserve id trimmed on load")

# --- Представление коллекции ------------------------------------------------

func _test_collection_view_details_and_copy() -> void:
	var session = _new_session()
	var templates := _templates()
	session.reserve.append((templates["g101"] as Dictionary).duplicate(true))
	session.reserve.append((templates["g103"] as Dictionary).duplicate(true))
	session.gacha_state = {"total_pulls": 3, "banners": {}, "duplicates": {"g101": 2}}
	var view: Array = session.get_collection_view()
	_check(view.size() == 6, "view: party and reserve combined (4 + 2)")
	var party_ids := []
	for index in range(4):
		party_ids.append(String((view[index] as Dictionary).get("hero_id", "")))
	_check(party_ids == ["h001", "h002", "h003", "h004"], "view: party entries first in slot order")
	_check(String((view[4] as Dictionary).get("hero_id", "")) == "g101" and int((view[4] as Dictionary).get("slot", -1)) == 0, "view: reserve first entry slot 0")
	_check(String((view[5] as Dictionary).get("hero_id", "")) == "g103" and int((view[5] as Dictionary).get("slot", -1)) == 1, "view: reserve second entry slot 1")
	var g101: Dictionary = view[4]
	_check(String(g101.get("name", "")) == "Тим" and String(g101.get("class", "")) == "Лучник" and String(g101.get("rarity", "")) == "N", "view: reserve entry identity")
	_check(String(g101.get("location", "")) == "reserve" and not bool(g101.get("in_party", true)), "view: reserve entry location/in_party")
	_check(int(g101.get("duplicate_count", -1)) == 2, "view: duplicate count from gacha state")
	_check(int((view[5] as Dictionary).get("duplicate_count", -1)) == 0, "view: untouched reserve hero duplicate count 0")
	_check(int((view[0] as Dictionary).get("duplicate_count", -1)) == 0, "view: party hero duplicate count default 0")
	# Копия: мутация записи не меняет сессию.
	g101["name"] = "Изменён"
	g101["slot"] = 99
	g101["in_party"] = true
	var fresh: Array = session.get_collection_view()
	_check(String((fresh[4] as Dictionary).get("name", "")) == "Тим" and int((fresh[4] as Dictionary).get("slot", -1)) == 0 and not bool((fresh[4] as Dictionary).get("in_party", true)), "view: entries are copies")
	_check(String((session.reserve[0] as Dictionary).get("name", "")) == "Тим", "view: session data untouched")
	# Форматтер панели на реальном представлении (свежая копия после мутаций).
	var formatter = HeroCollectionFormatter.new()
	var summary: String = formatter.format_panel(fresh)
	_check(summary == "В отряде: 4 / 4   •   В резерве: 2 / 21   •   Всего героев: 6", "view: formatter summary (got '%s')" % summary)
	# Пустая коллекция.
	var empty_session = GameSession.new(TEST_PATH + ".empty")
	_check(empty_session.get_collection_view().is_empty(), "view: empty session yields empty view")

func _test_collection_view_malformed_fields() -> void:
	var session = GameSession.new(TEST_PATH + ".malformed")
	session.heroes.clear()
	session.heroes.append({
		"id": " x1 ",
		"name": "  ",
		"class": "",
		"rarity": 5,
		"level": -3,
		"xp": -1,
		"hp": -5,
		"max_hp": 0,
		"attack": "bad",
		"defense": null,
		"alive": false
	})
	session.reserve.clear()
	session.reserve.append({"id": "x2", "name": "Второй", "hp": 999, "max_hp": 10, "level": 0, "xp": 12.5, "alive": "false"})
	session.reserve.append({"id": "x3", "name": "Третий", "hp": 4, "max_hp": 10, "level": 7, "alive": true})
	session.reserve.append({"id": "x4", "name": "Четвёртый", "hp": 999, "max_hp": 0, "alive": 0})
	session.gacha_state = {"total_pulls": 0, "banners": {}, "duplicates": {"x2": -4, "x3": 1.9}}
	var view: Array = session.get_collection_view()
	_check(view.size() == 4, "malformed: all entries present")
	var first: Dictionary = view[0]
	_check(String(first.get("hero_id", "")) == "x1" and String(first.get("name", "")) == "x1", "malformed: id trimmed and empty name falls back to id")
	_check(int(first.get("level", -1)) == 1 and int(first.get("hp", -1)) == 0 and int(first.get("max_hp", -1)) == 0, "malformed: level/hp normalized")
	_check(int(first.get("xp", -1)) == 0 and int(first.get("attack", -1)) == 0 and int(first.get("defense", -1)) == 0, "malformed: numeric fields normalized")
	_check(not bool(first.get("alive", true)), "malformed: alive bool kept")
	var second: Dictionary = view[1]
	_check(int(second.get("hp", -1)) == 10 and int(second.get("max_hp", -1)) == 10, "malformed: hp clamped to max_hp")
	_check(int(second.get("level", -1)) == 1 and int(second.get("xp", -1)) == 12, "malformed: level min 1 and float xp to int")
	_check(int(second.get("duplicate_count", -1)) == 0, "malformed: negative duplicate count clamped to 0")
	var third: Dictionary = view[2]
	_check(int(third.get("level", -1)) == 7 and int(third.get("hp", -1)) == 4 and int(third.get("max_hp", -1)) == 10, "malformed: valid fields kept")
	_check(int(third.get("duplicate_count", -1)) == 1, "malformed: float duplicate count converted")
	_check(bool(second.get("alive", false)), "malformed: non-bool alive falls back to true")
	var fourth: Dictionary = view[3]
	_check(int(fourth.get("hp", -1)) == 0 and int(fourth.get("max_hp", -1)) == 0, "malformed: hp clamped to 0 when max_hp is 0")
	_check(bool(fourth.get("alive", true)), "malformed: numeric alive falls back to true")

# --- Сохранение -------------------------------------------------------------

func _test_persistence_roundtrip() -> void:
	var session = _new_session()
	var templates := _templates()
	session.reserve.append((templates["g101"] as Dictionary).duplicate(true))
	session.reserve.append((templates["g103"] as Dictionary).duplicate(true))
	var swap: Dictionary = session.swap_reserve_and_party("g101", "h002")
	_check(bool(swap.get("ok", false)), "persist: swap ok")
	var demote: Dictionary = session.demote_party_hero("h004")
	_check(bool(demote.get("ok", false)), "persist: demote ok")
	_check(session.save_progress(), "persist: save succeeds after roster changes")
	var reloaded = GameSession.new(TEST_PATH)
	reloaded.load_or_create()
	_check(_ids(reloaded.heroes) == ["h001", "g101", "h003"], "persist: party order restored")
	_check(_ids(reloaded.reserve) == ["h002", "g103", "h004"], "persist: reserve order restored")
	_check(JSON.stringify(reloaded.heroes) == JSON.stringify(session.heroes), "persist: party hero data identical")
	_check(JSON.stringify(reloaded.reserve) == JSON.stringify(session.reserve), "persist: reserve hero data identical")
	var view: Array = reloaded.get_collection_view()
	_check(view.size() == 6 and String((view[1] as Dictionary).get("hero_id", "")) == "g101", "persist: collection view after reload")
	# Продолжение операций после загрузки.
	var demote_after: Dictionary = reloaded.demote_party_hero("g101")
	_check(bool(demote_after.get("ok", false)), "persist: roster ops work after reload")
	var promote_after: Dictionary = reloaded.promote_reserve_hero("h002")
	_check(bool(promote_after.get("ok", false)) and int(promote_after.get("party_index", -1)) == 2, "persist: promote after reload")
	_check(reloaded.save_progress(), "persist: second save succeeds")
	var manager = SaveManagerScript.new(TEST_PATH)
	var loaded: Dictionary = manager.load_game()
	_check(manager.last_load_status == SaveManagerScript.LOAD_OK, "persist: save file valid")
	_check(_ids(loaded.get("heroes", [])) == ["h001", "h003", "h002"], "persist: final party persisted")
	_check(_ids(loaded.get("reserve", [])) == ["g103", "h004", "g101"], "persist: final reserve persisted")

# --- Новая игра: один сгенерированный герой, гильдия закрыта ----------------

func _test_solo_start_defaults_and_guild_lock() -> void:
	var session = _new_solo_session()
	_check(session.heroes.size() == 1, "solo: new game has one authored hero (got %d)" % session.heroes.size())
	_check(session.reserve.is_empty(), "solo: reserve empty on new game")
	_check(session.solo_start and session.starter_seed == 424242, "solo: solo flag and injected seed")
	_check(session.floor_number == 1 and session.gold == 100, "solo: floor 1 and 100 gold")
	_check(session.is_guild_locked(), "solo: guild locked at start")
	if session.heroes.size() != 1:
		return
	var starter_id := String(session.heroes[0].get("id", ""))
	# Этап H1: стартовый герой — авторский Магнус из стартового пула.
	_check(starter_id == "magnus", "solo: authored starter id magnus (%s)" % starter_id)
	_check(not ["h001", "h002", "h003", "h004", "h005", "g101", "g102", "g103", "g104"].has(starter_id), "solo: starter not from fixed legacy roster")
	_check(not (session.heroes[0] as Dictionary).has("generation_seed"), "solo: starter is not procedurally generated")
	var view: Array = session.get_collection_view()
	_check(view.size() == 1 and String((view[0] as Dictionary).get("hero_id", "")) == starter_id and String((view[0] as Dictionary).get("location", "")) == "party", "solo: collection shows single starter in party")
	# Операции состава закрыты до открытия гильдии и не меняют состояние.
	var before := _snapshot(session)
	var demote: Dictionary = session.demote_party_hero(starter_id)
	_check(not bool(demote.get("ok", true)) and String(demote.get("reason", "")) == "guild_locked", "solo: demote refused with guild_locked")
	var promote: Dictionary = session.promote_reserve_hero("any")
	_check(not bool(promote.get("ok", true)) and String(promote.get("reason", "")) == "guild_locked", "solo: promote refused with guild_locked")
	var swap: Dictionary = session.swap_reserve_and_party("a", "b")
	_check(not bool(swap.get("ok", true)) and String(swap.get("reason", "")) == "guild_locked", "solo: swap refused with guild_locked")
	_check(_snapshot(session) == before, "solo: refused roster operations do not mutate")
	# После пяти побед (этаж 6) гильдия открывается: отказы уже не guild_locked.
	for _i in range(5):
		session.apply_battle_result(true, {})
	_check(session.floor_number == 6 and not session.is_guild_locked(), "solo: guild unlocked at floor 6")
	var after_unlock_demote: Dictionary = session.demote_party_hero(starter_id)
	_check(String(after_unlock_demote.get("reason", "")) == "party_too_small", "solo: demote after unlock passes lock check (got %s)" % String(after_unlock_demote.get("reason", "")))
	var after_unlock_promote: Dictionary = session.promote_reserve_hero("any")
	_check(String(after_unlock_promote.get("reason", "")) == "reserve_hero_not_found", "solo: promote after unlock passes lock check (got %s)" % String(after_unlock_promote.get("reason", "")))
