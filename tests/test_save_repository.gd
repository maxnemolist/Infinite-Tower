extends SceneTree

const GameSession = preload("res://scripts/application/game_session.gd")
const HeroContentLoader = preload("res://scripts/infrastructure/hero_content_loader.gd")
const SaveManagerScript = preload("res://scripts/core/save_manager.gd")
const SaveRepository = preload("res://scripts/infrastructure/save_repository.gd")
const SaveSeedPolicy = preload("res://scripts/infrastructure/seed_policy.gd")

const TEST_DIR := "user://save_manager_tests"
const TEST_PATH := "user://save_manager_tests/repository_test.json"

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
	print("\nSaveRepository tests: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)

func _run_tests() -> void:
	_test_interface_defaults()
	_test_save_manager_implements_interface()
	_test_game_session_with_in_memory_repository()
	_test_game_session_repository_injection()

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
		if file_name.begins_with("repository_test.json"):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_DIR + "/" + file_name))

class InMemoryRepository:
	extends SaveRepository
	var store: Dictionary = {}
	var next_load_status: int = LOAD_OK

	func load_game() -> Dictionary:
		if store.is_empty():
			last_load_status = LOAD_NOT_FOUND
			return {}
		last_load_status = next_load_status
		return store.duplicate(true)

	func save_game(state: Dictionary) -> bool:
		if not state.has("heroes"):
			last_save_error = "heroes missing"
			return false
		store = state.duplicate(true)
		last_save_error = ""
		return true

func _valid_hero() -> Dictionary:
	return {
		"id": "h001",
		"name": "Рейн",
		"class": "Воин",
		"level": 1,
		"hp": 145,
		"max_hp": 145,
		"attack": 22,
		"defense": 8,
		"alive": true,
		"xp": 0
	}

func _test_interface_defaults() -> void:
	var repo = SaveRepository.new()
	_check(repo.last_load_status == SaveRepository.LOAD_NOT_FOUND, "defaults: initial status NOT_FOUND")
	_check(repo.load_game().is_empty(), "defaults: load returns empty")
	_check(repo.last_load_status == SaveRepository.LOAD_READ_ERROR, "defaults: unimplemented load reports READ_ERROR")
	_check(not repo.save_game({}), "defaults: unimplemented save returns false")
	_check(not repo.last_save_error.is_empty(), "defaults: unimplemented save reports error")

func _test_save_manager_implements_interface() -> void:
	_cleanup()
	var repository = SaveManagerScript.new(TEST_PATH)
	_check(repository is SaveRepository, "manager: SaveManager is a SaveRepository")
	_check(repository.last_load_status == SaveRepository.LOAD_NOT_FOUND, "manager: default status is NOT_FOUND")
	var state := {"heroes": [_valid_hero()], "floor": 2, "gold": 130, "guild_time": 4}
	_check(repository.save_game(state), "manager: save via interface succeeds")
	_check(repository.last_load_status == SaveRepository.LOAD_NOT_FOUND, "manager: save does not change load status")
	var loaded: Dictionary = repository.load_game()
	_check(repository.last_load_status == SaveRepository.LOAD_OK, "manager: load via interface succeeds")
	_check(int(loaded.get("floor", 0)) == 2 and int(loaded.get("guild_time", 0)) == 4, "manager: normalized payload returned")
	_cleanup()

func _test_game_session_repository_injection() -> void:
	_cleanup()
	var default_session = GameSession.new(TEST_PATH)
	_check(default_session.save_repository is SaveManagerScript, "injection: default repository is SaveManager")
	_check(default_session.save_manager == default_session.save_repository, "injection: default manager and repository are the same object")
	var repository = InMemoryRepository.new()
	var session = GameSession.new(TEST_PATH, repository)
	_check(session.save_repository == repository, "injection: constructor repository stored")
	_check(session.save_manager == null, "injection: non-manager repository clears stale save_manager")
	session.save_repository = repository
	_check(session.save_manager == null, "injection: setter keeps non-manager repository without stale manager")
	_check(session.save_repository == repository, "injection: setter keeps repository reference")
	_cleanup()

func _legacy_party() -> Array[Dictionary]:
	return HeroContentLoader.new().load_starting_party()

func _test_game_session_with_in_memory_repository() -> void:
	_cleanup()
	var repository = InMemoryRepository.new()
	var session = GameSession.new(TEST_PATH)
	session.save_repository = repository
	session.new_game_seed = 424242
	session.load_or_create()
	_check(session.heroes.size() == 1, "in-memory: new session creates one authored starter hero")
	_check(session.solo_start and session.starter_seed == 424242, "in-memory: new session is a solo start")
	_check(session.reserve.is_empty(), "in-memory: new session reserve is empty")
	if session.heroes.size() == 1:
		var starter_id := String(session.heroes[0].get("id", ""))
		# Этап H1: новая игра стартует авторским героем из стартового пула (Магнус).
		_check(starter_id == "magnus", "in-memory: authored starter id magnus (%s)" % starter_id)
		_check(not (session.heroes[0] as Dictionary).has("generation_seed"), "in-memory: starter is not procedurally generated")
		_check(not starter_id in ["h001", "h002", "h003", "h004", "h005", "g101", "g102", "g103", "g104"], "in-memory: starter is not from fixed legacy roster")
	_check(repository.last_load_status == SaveRepository.LOAD_NOT_FOUND, "in-memory: missing snapshot status")
	_check(session.load_notice.is_empty(), "in-memory: no notice for clean new game")
	session.floor_number = 3
	session.gold = 220
	session.guild_time = 6
	_check(session.save_progress(), "in-memory: save_progress uses repository")
	_check(int((repository.store.get("floor", 0))) == 3 and int(repository.store.get("gold", 0)) == 220, "in-memory: state stored")
	_check(int(repository.store.get("guild_time", 0)) == 6, "in-memory: guild_time stored")
	_check((repository.store.get("heroes", []) as Array).size() == 1, "in-memory: starter hero stored")
	_check(bool(repository.store.get("solo_start", false)) and int(repository.store.get("starter_seed", 0)) == 424242, "in-memory: solo start fields stored")
	_check(repository.store.has("exploration") and repository.store.has("narrative") and repository.store.has("npcs") and repository.store.has("presentation") and repository.store.has("content_version") and repository.store.has("world_seed"), "in-memory: v3 sections stored")
	_check(int(repository.store.get("world_seed", 0)) == session.world_seed and int(repository.store.get("world_seed", 0)) > 0, "in-memory: world_seed stored")
	_check(String(repository.store.get("content_version", "")).length() > 0, "in-memory: content_version stored")
	_check(not FileAccess.file_exists(TEST_PATH), "in-memory: no disk save written")
	_check(session.save_manager == null, "in-memory: custom repository clears stale save_manager")
	repository.next_load_status = SaveRepository.LOAD_RECOVERED_FROM_BACKUP
	var loaded = GameSession.new(TEST_PATH, repository)
	loaded.load_or_create()
	_check(int(loaded.floor_number) == 3 and int(loaded.gold) == 220 and int(loaded.guild_time) == 6, "in-memory: session loads from repository")
	_check(loaded.heroes.size() == 1 and String(loaded.heroes[0].get("id", "")) == "magnus", "in-memory: authored starter loaded")
	_check(loaded.solo_start and loaded.starter_seed == 424242, "in-memory: solo start flags loaded")
	_check(int(loaded.world_seed) == session.world_seed, "in-memory: world_seed restored")
	_check(String(loaded.get_exploration_state().get("location_ref", "")) == "floors/camp_foothold", "in-memory: exploration defaults restored")
	_check(not loaded.load_notice.is_empty() and loaded.load_notice.contains("резервная копия"), "in-memory: recovered notice built from repository status")
	# Legacy snapshot (5 content heroes, no solo_start/starter_seed) loads as before.
	var legacy_repository = InMemoryRepository.new()
	legacy_repository.store = {
		"heroes": _legacy_party(),
		"reserve": [],
		"floor": 2,
		"gold": 130,
		"guild_time": 1
	}
	var legacy = GameSession.new(TEST_PATH, legacy_repository)
	legacy.load_or_create()
	# Этап N2: лимит отряда 4 — старый 5-геройный снимок даёт 4 + h005 в резерве.
	_check(legacy.heroes.size() == 4 and legacy.reserve.size() == 1, "in-memory legacy: five content heroes loaded (4 party + 1 reserve)")
	_check(not legacy.solo_start and legacy.starter_seed == 0, "in-memory legacy: not a solo start")
	_check(int(legacy.floor_number) == 2 and int(legacy.gold) == 130, "in-memory legacy: progress restored")
	_check(not legacy.is_guild_locked(), "in-memory legacy: guild never locked")
	_check(legacy.world_seed == SaveSeedPolicy.world_seed_from_starter(0), "in-memory legacy: world_seed derived from starter_seed")
	_check(String(legacy.get_exploration_state().get("location_ref", "")) == "floors/camp_foothold", "in-memory legacy: exploration default camp")
	var failing = GameSession.new(TEST_PATH, SaveRepository.new())
	_check(not failing.save_progress(), "in-memory: failing repository propagates false")
	_check(not failing.save_repository.last_save_error.is_empty(), "in-memory: failing repository exposes error")
	_cleanup()
