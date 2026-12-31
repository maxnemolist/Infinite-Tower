extends SceneTree

const GameSession = preload("res://scripts/application/game_session.gd")
const SaveManagerScript = preload("res://scripts/core/save_manager.gd")
const SaveRepository = preload("res://scripts/infrastructure/save_repository.gd")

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

func _test_game_session_with_in_memory_repository() -> void:
	_cleanup()
	var repository = InMemoryRepository.new()
	var session = GameSession.new(TEST_PATH)
	session.save_repository = repository
	session.load_or_create()
	_check(session.heroes.size() == 5, "in-memory: new session creates party from content")
	_check(repository.last_load_status == SaveRepository.LOAD_NOT_FOUND, "in-memory: missing snapshot status")
	_check(session.load_notice.is_empty(), "in-memory: no notice for clean new game")
	session.floor_number = 3
	session.gold = 220
	session.guild_time = 6
	_check(session.save_progress(), "in-memory: save_progress uses repository")
	_check(int((repository.store.get("floor", 0))) == 3 and int(repository.store.get("gold", 0)) == 220, "in-memory: state stored")
	_check(int(repository.store.get("guild_time", 0)) == 6, "in-memory: guild_time stored")
	_check((repository.store.get("heroes", []) as Array).size() == 5, "in-memory: heroes stored")
	_check(not FileAccess.file_exists(TEST_PATH), "in-memory: no disk save written")
	_check(session.save_manager == null, "in-memory: custom repository clears stale save_manager")
	repository.next_load_status = SaveRepository.LOAD_RECOVERED_FROM_BACKUP
	var loaded = GameSession.new(TEST_PATH, repository)
	loaded.load_or_create()
	_check(int(loaded.floor_number) == 3 and int(loaded.gold) == 220 and int(loaded.guild_time) == 6, "in-memory: session loads from repository")
	_check(loaded.heroes.size() == 5, "in-memory: heroes loaded")
	_check(not loaded.load_notice.is_empty() and loaded.load_notice.contains("резервная копия"), "in-memory: recovered notice built from repository status")
	var failing = GameSession.new(TEST_PATH, SaveRepository.new())
	_check(not failing.save_progress(), "in-memory: failing repository propagates false")
	_check(not failing.save_repository.last_save_error.is_empty(), "in-memory: failing repository exposes error")
	_cleanup()
