extends SceneTree

const BattleManager = preload("res://scripts/combat/battle_manager.gd")
const GameSession = preload("res://scripts/application/game_session.gd")
const SaveRepository = preload("res://scripts/infrastructure/save_repository.gd")
const SeedPolicy = preload("res://scripts/infrastructure/seed_policy.gd")

var _passed := 0
var _failed := 0

func _init() -> void:
	_run_tests()
	print("\nSeedPolicy tests: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)

func _run_tests() -> void:
	_test_policy_functions()
	_test_battle_manager_determinism()
	_test_session_seed_lifecycle()
	_test_session_derived_seeds()
	_test_source_guards()

func _check(condition: bool, message: String) -> void:
	if condition:
		_passed += 1
	else:
		_failed += 1
		printerr("FAIL: " + message)

class InMemoryRepository:
	extends "res://scripts/infrastructure/save_repository.gd"
	var store: Dictionary = {}
	func load_game() -> Dictionary:
		if store.is_empty():
			last_load_status = LOAD_NOT_FOUND
			return {}
		last_load_status = LOAD_OK
		return store.duplicate(true)
	func save_game(state: Dictionary) -> bool:
		store = state.duplicate(true)
		last_save_error = ""
		return true

func _make_hero(id: String, hero_name: String, hp: int, attack: int, defense: int) -> Dictionary:
	return {
		"id": id,
		"name": hero_name,
		"class": "Воин",
		"level": 1,
		"hp": hp,
		"max_hp": hp,
		"attack": attack,
		"defense": defense,
		"alive": true,
		"xp": 0
	}

func _test_policy_functions() -> void:
	_check(SeedPolicy.normalize_seed(0) == 1, "policy: normalize zero -> 1")
	_check(SeedPolicy.normalize_seed(-1) > 0, "policy: normalize negative -> positive")
	_check(SeedPolicy.normalize_seed(0) == SeedPolicy.normalize_seed(0), "policy: normalize deterministic")
	_check(SeedPolicy.DEFAULT_WORLD_SEED > 0 and SeedPolicy.DEFAULT_BATTLE_SEED > 0, "policy: defaults positive")
	var mixed_a := SeedPolicy.mix_int(42, "battle")
	var mixed_b := SeedPolicy.mix_int(42, "battle")
	_check(mixed_a == mixed_b and mixed_a > 0, "policy: mix_int deterministic positive")
	_check(SeedPolicy.mix_int(42, "battle") != SeedPolicy.mix_int(43, "battle"), "policy: mix_int differs by base")
	_check(SeedPolicy.mix_int(42, "battle") != SeedPolicy.mix_int(42, "gacha"), "policy: mix_int differs by key")
	var derived := SeedPolicy.derive_seed(42, "key", 0)
	_check(derived == SeedPolicy.derive_seed(42, "key", 0), "policy: derive deterministic")
	_check(derived != SeedPolicy.derive_seed(42, "key", 1), "policy: derive differs by counter")
	_check(SeedPolicy.world_seed_from_starter(0) == SeedPolicy.DEFAULT_WORLD_SEED, "policy: zero starter -> default world")
	_check(SeedPolicy.world_seed_from_starter(-5) == SeedPolicy.DEFAULT_WORLD_SEED, "policy: negative starter -> default world")
	var world_a := SeedPolicy.world_seed_from_starter(424242)
	_check(world_a > 0 and world_a == SeedPolicy.world_seed_from_starter(424242), "policy: world seed deterministic")
	_check(world_a != SeedPolicy.world_seed_from_starter(424243), "policy: different starter differs world")
	var battle_a := SeedPolicy.battle_seed_for(world_a, 1, 0)
	_check(battle_a == SeedPolicy.battle_seed_for(world_a, 1, 0) and battle_a > 0, "policy: battle seed deterministic")
	_check(battle_a != SeedPolicy.battle_seed_for(world_a, 2, 0), "policy: battle seed differs by floor")
	_check(battle_a != SeedPolicy.battle_seed_for(world_a, 1, 1), "policy: battle seed differs by day")
	_check(battle_a != SeedPolicy.battle_seed_for(world_a + 1, 1, 0), "policy: battle seed differs by world")
	var gacha_a := SeedPolicy.gacha_seed_for(world_a, "banner_tower_call", 0, 0)
	_check(gacha_a == SeedPolicy.gacha_seed_for(world_a, "banner_tower_call", 0, 0) and gacha_a > 0, "policy: gacha seed deterministic")
	_check(gacha_a != SeedPolicy.gacha_seed_for(world_a, "banner_foothold_call", 0, 0), "policy: gacha seed differs by banner")
	_check(gacha_a != SeedPolicy.gacha_seed_for(world_a, "banner_tower_call", 1, 0), "policy: gacha seed differs by pull count")
	var entropy := SeedPolicy.new_game_entropy_seed(123456789, 111, 222)
	_check(entropy == SeedPolicy.new_game_entropy_seed(123456789, 111, 222) and entropy > 0, "policy: entropy seed deterministic for inputs")
	_check(entropy != SeedPolicy.new_game_entropy_seed(987654321, 111, 222), "policy: entropy seed differs by time input")

func _simulate_battle(seed_value: int) -> Dictionary:
	var battle = BattleManager.new(seed_value)
	var events: Array = []
	battle.battle_event.connect(func(event: Dictionary) -> void: events.append(event.duplicate(true)))
	battle.setup([
		_make_hero("hero_a", "Первый", 80, 18, 5),
		_make_hero("hero_b", "Второй", 70, 15, 4)
	], 1, {})
	battle.start()
	var guard := 0
	while not battle.finished and guard < 80:
		battle.advance(0.9)
		guard += 1
	return {"events": events, "finished": battle.finished, "rng_seed": battle.rng.seed}

func _test_battle_manager_determinism() -> void:
	var zero_battle = BattleManager.new(0)
	_check(zero_battle.rng.seed == SeedPolicy.DEFAULT_BATTLE_SEED, "battle: zero seed uses deterministic default (no randomize)")
	var explicit_battle = BattleManager.new(12345)
	_check(explicit_battle.rng.seed == 12345, "battle: explicit seed preserved")
	var run_a := _simulate_battle(0)
	var run_b := _simulate_battle(0)
	_check(not (run_a["events"] as Array).is_empty(), "battle: seed 0 produces events")
	_check(JSON.stringify(run_a) == JSON.stringify(run_b), "battle: seed 0 is deterministic across runs")
	var run_c := _simulate_battle(1)
	var run_d := _simulate_battle(1)
	_check(JSON.stringify(run_c) == JSON.stringify(run_d), "battle: same explicit seed identical")
	_check(JSON.stringify(run_a) != JSON.stringify(run_c), "battle: different seed produces different result")
	var run_e := _simulate_battle(2)
	_check(JSON.stringify(run_c) != JSON.stringify(run_e), "battle: seeds 1 and 2 differ")

func _test_session_seed_lifecycle() -> void:
	var repo_a := InMemoryRepository.new()
	var session_a = GameSession.new("", repo_a)
	session_a.new_game_seed = 424242
	session_a.load_or_create()
	_check(session_a.starter_seed == 424242, "session: injected new_game_seed becomes starter_seed")
	_check(session_a.new_game_seed == 0, "session: new_game_seed consumed once")
	_check(session_a.world_seed == SeedPolicy.world_seed_from_starter(424242) and session_a.world_seed > 0, "session: world_seed derived from starter_seed")
	# Этап H1: новая игра стартует авторским героем из стартового пула (Магнус),
	# а не процедурно сгенерированным hero_<hex>.
	_check(session_a.heroes.size() == 1 and String(session_a.heroes[0].get("id", "")) == "magnus", "session: starter hero is authored Magnus")
	_check(session_a.save_progress(), "session: saved for roundtrip")
	var battle_seed_before := session_a.derive_battle_seed()
	var repo_b := InMemoryRepository.new()
	repo_b.store = repo_a.store.duplicate(true)
	var session_b = GameSession.new("", repo_b)
	session_b.load_or_create()
	_check(session_b.starter_seed == 424242, "session: starter_seed restored")
	_check(session_b.world_seed == session_a.world_seed, "session: world_seed restored identically")
	_check(session_b.derive_battle_seed() == battle_seed_before, "session: derived battle seed stable after reload")
	_check(JSON.stringify(session_b.heroes) == JSON.stringify(session_a.heroes), "session: restored hero identical")
	# Другой seed -> другой мир; при пуле из одного авторского героя стартовый
	# герой одинаков (выбор разных героев из пула 2+ проверяется в
	# test_authored_heroes.gd).
	var repo_c := InMemoryRepository.new()
	var session_c = GameSession.new("", repo_c)
	session_c.new_game_seed = 424243
	session_c.load_or_create()
	_check(session_c.starter_seed == 424243 and session_c.world_seed != session_a.world_seed, "session: different new_game_seed -> different world_seed")
	_check(JSON.stringify(session_c.heroes) == JSON.stringify(session_a.heroes), "session: single-hero starter pool yields same authored starter for another seed")
	# seed 0 (без инъекции): новая игра получает ненулевой seed явным действием, без randomize() в бою.
	var repo_d := InMemoryRepository.new()
	var session_d = GameSession.new("", repo_d)
	_check(session_d.new_game_seed == 0, "session: default new_game_seed is zero")
	session_d.load_or_create()
	_check(session_d.starter_seed > 0, "session: new game creates non-zero seed")
	_check(session_d.world_seed == SeedPolicy.world_seed_from_starter(session_d.starter_seed), "session: world_seed consistent for entropy seed")
	var session_d_battle = BattleManager.new(0)
	_check(session_d_battle.rng.seed == SeedPolicy.DEFAULT_BATTLE_SEED, "session: zero battle seed never randomizes")
	# TD-35: журнал применённых event_id сбрасывается при load_or_create.
	var ledger_hero_id := String(session_d.heroes[0].get("id", ""))
	session_d.character_life_service.apply_event(session_d.heroes[0], {"type": "rest", "event_id": "evt-ledger-check"})
	_check(session_d.character_life_service.has_applied_event(ledger_hero_id, "evt-ledger-check"), "session: event_id ledger records event")
	session_d.load_or_create()
	_check(not session_d.character_life_service.has_applied_event(ledger_hero_id, "evt-ledger-check"), "session: load_or_create resets event_id ledger")

func _test_session_derived_seeds() -> void:
	var repo := InMemoryRepository.new()
	var session = GameSession.new("", repo)
	session.new_game_seed = 777777
	session.load_or_create()
	_check(session.floor_number == 1 and session.guild_time == 0, "derive: initial floor/day")
	var base_seed: int = session.derive_battle_seed()
	_check(base_seed == SeedPolicy.battle_seed_for(session.world_seed, 1, 0), "derive: battle seed formula")
	_check(session.derive_battle_seed() == base_seed, "derive: repeated call stable")
	session.floor_number = 2
	var floor_seed: int = session.derive_battle_seed()
	_check(floor_seed != base_seed, "derive: floor changes battle seed")
	session.floor_number = 1
	session.guild_time = 3
	var day_seed: int = session.derive_battle_seed()
	_check(day_seed != base_seed, "derive: guild day changes battle seed")
	session.guild_time = 0
	_check(session.derive_battle_seed() == base_seed, "derive: restoring state restores seed")
	# Прочие случайности: gacha seed при seed=0 детерминирован от world_seed/состояния.
	session.gacha_state = {"total_pulls": 0, "banners": {}, "duplicates": {}}
	var gacha_a: int = session._generate_gacha_seed("banner_tower_call")
	var gacha_b: int = session._generate_gacha_seed("banner_tower_call")
	_check(gacha_a == gacha_b and gacha_a > 0, "derive: gacha seed deterministic")
	_check(gacha_a != session._generate_gacha_seed("banner_foothold_call"), "derive: gacha seed differs by banner")
	session.gacha_state = {"total_pulls": 1, "banners": {}, "duplicates": {}}
	_check(session._generate_gacha_seed("banner_tower_call") != gacha_a, "derive: gacha seed differs by pull state")
	# Эквивалентность с SeedPolicy.
	_check(gacha_a == SeedPolicy.gacha_seed_for(session.world_seed, "banner_tower_call", 0, 0), "derive: gacha seed uses SeedPolicy")

func _test_source_guards() -> void:
	var battle_source := FileAccess.get_file_as_string("res://scripts/combat/battle_manager.gd")
	_check(not battle_source.contains(".randomize()"), "guard: battle_manager has no randomize() call")
	_check(battle_source.contains("SeedPolicy.DEFAULT_BATTLE_SEED"), "guard: battle_manager uses deterministic default seed")
	var game_source := FileAccess.get_file_as_string("res://scripts/core/game.gd")
	_check(not game_source.contains(".randomize()"), "guard: game.gd has no randomize() call")
	_check(game_source.contains("derive_battle_seed") and not game_source.contains("Battle.new(battle_seed)"), "guard: game.gd derives battle seed when override is zero")
	_check(not game_source.contains("randi(") and not game_source.contains("randf(") and not game_source.contains("Time."), "guard: game.gd contains no entropy calls")
	_check(game_source.contains("session.derive_battle_seed()"), "guard: game.gd derives seed from session")
	var session_source := FileAccess.get_file_as_string("res://scripts/application/game_session.gd")
	_check(session_source.contains("SeedPolicy.gacha_seed_for") and session_source.contains("SeedPolicy.world_seed_from_starter"), "guard: session derives seeds via SeedPolicy")
	_check(session_source.contains("world_seed"), "guard: session exposes world_seed")
	var gacha_body := _func_body(session_source, "func _generate_gacha_seed(")
	_check(not gacha_body.is_empty(), "guard: gacha seed helper found")
	_check(not gacha_body.contains("randi(") and not gacha_body.contains("randf(") and not gacha_body.contains("Time.") and not gacha_body.contains("RandomNumberGenerator"), "guard: gacha seed helper has no entropy")
	_check(gacha_body.contains("SeedPolicy.gacha_seed_for"), "guard: gacha seed helper derives from SeedPolicy")
	var new_game_body := _func_body(session_source, "func _generate_new_game_seed(")
	_check(new_game_body.contains("SeedPolicy.new_game_entropy_seed"), "guard: entropy only in explicit new-game seed helper")
	var policy_source := FileAccess.get_file_as_string("res://scripts/infrastructure/seed_policy.gd")
	_check(not policy_source.contains("FileAccess") and not policy_source.contains("DirAccess") and not policy_source.contains("RandomNumberGenerator") and not policy_source.contains("Time.get") and not policy_source.contains("randi(") and not policy_source.contains("randf("), "guard: seed_policy pure (no I/O/entropy)")

func _func_body(source: String, signature_prefix: String) -> String:
	var start := source.find(signature_prefix)
	if start < 0:
		return ""
	var next_func := source.find("\nfunc ", start + signature_prefix.length())
	if next_func < 0:
		return source.substr(start)
	return source.substr(start, next_func - start)
