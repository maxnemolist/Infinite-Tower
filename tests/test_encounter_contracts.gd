extends SceneTree
## Этап 4: контракты EncounterRequest/EncounterResult, EncounterBuilder (контент
## floor_001 + content/creatures), детерминизм seed/attempt, идентичность существ
## (creature_id/variant/enemy_id) в BattleManager/BattleArena при одинаковых именах.

const ContentRegistry = preload("res://scripts/infrastructure/content/content_registry.gd")
const FloorContentAdapter = preload("res://scripts/infrastructure/content/floor_content_adapter.gd")
const CreatureContentAdapter = preload("res://scripts/infrastructure/content/creature_content_adapter.gd")
const EncounterBuilder = preload("res://scripts/domain/combat/encounter_builder.gd")
const EncounterContracts = preload("res://scripts/domain/combat/encounter_contracts.gd")
const SeedPolicy = preload("res://scripts/infrastructure/seed_policy.gd")
const BattleManager = preload("res://scripts/combat/battle_manager.gd")
const BattleArena = preload("res://scripts/presentation/ui/battle_arena.gd")
const AssetLibrary = preload("res://scripts/presentation/ui/asset_library.gd")

const CREATURE_IDS := ["ruin_sentinel", "training_automaton", "ruin_keeper"]

var _passed := 0
var _failed := 0
var _root_node: Node = null

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	_test_seed_policy()
	_test_builder_real_content()
	_test_builder_variants_and_errors()
	_test_contracts_validation_and_result()
	_test_battle_manager_explicit_roster()
	_test_duplicate_names_identity()
	_test_arena_content_sprites_and_identity()
	print("\nEncounter contracts/builder tests: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)

func _check(condition: bool, message: String) -> void:
	if condition:
		_passed += 1
	else:
		_failed += 1
		printerr("FAIL: " + message)

func _load_context() -> Dictionary:
	var registry = ContentRegistry.new()
	var floor_adapter = FloorContentAdapter.new()
	floor_adapter.register(registry)
	var creature_adapter = CreatureContentAdapter.new()
	creature_adapter.register(registry)
	if not registry.load_manifest():
		return {}
	var model_result: Dictionary = floor_adapter.load_floor(registry, "floor_001")
	if not bool(model_result.get("ok", false)):
		return {}
	var creatures := {}
	for creature_id in CREATURE_IDS:
		var loaded: Dictionary = creature_adapter.load_creature(registry, creature_id)
		if bool(loaded.get("ok", false)):
			creatures[creature_id] = loaded.get("model", {})
	return {"registry": registry, "model": model_result.get("model", {}), "creatures": creatures}

func _test_seed_policy() -> void:
	var a := SeedPolicy.encounter_seed_for(20260101, "floors/floor_001/encounters/encounter_patrol_corridors", "floor_001_patrol", 1)
	var b := SeedPolicy.encounter_seed_for(20260101, "floors/floor_001/encounters/encounter_patrol_corridors", "floor_001_patrol", 1)
	_check(a == b and a > 0, "seed: deterministic for same world/ref/salt/attempt")
	var attempt2 := SeedPolicy.encounter_seed_for(20260101, "floors/floor_001/encounters/encounter_patrol_corridors", "floor_001_patrol", 2)
	_check(attempt2 != a and attempt2 > 0, "seed: attempt changes battle seed")
	var other_ref := SeedPolicy.encounter_seed_for(20260101, "floors/floor_001/encounters/encounter_training_hall", "floor_001_patrol", 1)
	_check(other_ref != a, "seed: encounter_ref changes seed")
	var other_world := SeedPolicy.encounter_seed_for(20260102, "floors/floor_001/encounters/encounter_patrol_corridors", "floor_001_patrol", 1)
	_check(other_world != a, "seed: world_seed changes seed")
	var empty_salt := SeedPolicy.encounter_seed_for(7, "floors/f/encounters/e", "", 1)
	var empty_salt_again := SeedPolicy.encounter_seed_for(7, "floors/f/encounters/e", "e", 1)
	_check(empty_salt == empty_salt_again, "seed: empty salt falls back to encounter id")
	var zero_attempt := SeedPolicy.encounter_seed_for(7, "floors/f/encounters/e", "s", 0)
	var one_attempt := SeedPolicy.encounter_seed_for(7, "floors/f/encounters/e", "s", 1)
	_check(zero_attempt == one_attempt, "seed: attempt < 1 clamps to 1")

func _test_builder_real_content() -> void:
	var ctx := _load_context()
	_check(not ctx.is_empty(), "builder: content loaded")
	if ctx.is_empty():
		return
	var model: Dictionary = ctx["model"]
	var creatures: Dictionary = ctx["creatures"]
	_check((model.get("encounters", {}) as Dictionary).size() == 3, "builder: floor_001 has 3 encounters")
	var builder = EncounterBuilder.new()
	# Патруль: 2 × ruin_sentinel/patrol, уровень 2.
	var patrol_options := {
		"encounter_ref": "floors/floor_001/encounters/encounter_patrol_corridors",
		"room_ref": "floors/floor_001/rooms/room_ruined_corridors",
		"trigger_id": "trigger_patrol_corridors",
		"source": "trigger",
		"party": ["h001"],
		"leader_id": "h001",
		"world_seed": 20260101,
		"attempt": 1,
		"context": {"guild_day": 0, "floor": "floor_001"},
	}
	var patrol: Dictionary = builder.build_request((model["encounters"] as Dictionary)["encounter_patrol_corridors"], creatures, patrol_options)
	_check(bool(patrol.get("ok", false)), "patrol: request built (%s)" % str(patrol.get("errors", [])))
	if bool(patrol.get("ok", false)):
		var req: Dictionary = patrol["request"]
		_check(String(req.get("request_id", "")) == "enc_floor_001_encounter_patrol_corridors_a1", "patrol: deterministic request_id")
		_check(String(req.get("encounter_ref", "")) == "floors/floor_001/encounters/encounter_patrol_corridors", "patrol: encounter_ref")
		_check(String(req.get("encounter_id", "")) == "encounter_patrol_corridors", "patrol: encounter_id")
		_check(String(req.get("floor_id", "")) == "floor_001", "patrol: floor_id")
		_check(String(req.get("room_ref", "")) == "floors/floor_001/rooms/room_ruined_corridors", "patrol: room_ref")
		_check(String(req.get("trigger_id", "")) == "trigger_patrol_corridors", "patrol: trigger_id")
		_check(String(req.get("source", "")) == "trigger", "patrol: source")
		_check(String(req.get("leader_id", "")) == "h001" and (req.get("party", []) as Array) == ["h001"], "patrol: party/leader")
		_check(int(req.get("world_seed", 0)) == 20260101, "patrol: world_seed")
		_check(int(req.get("attempt", 0)) == 1, "patrol: attempt 1")
		var expected_seed := SeedPolicy.encounter_seed_for(20260101, "floors/floor_001/encounters/encounter_patrol_corridors", "floor_001_patrol", 1)
		_check(int(req.get("seed", 0)) == expected_seed, "patrol: seed derived deterministically")
		_check(String(req.get("title", "")) == "Патруль стражей" and int(req.get("level", 0)) == 2, "patrol: title/level")
		_check((req.get("context", {}) as Dictionary).get("floor", "") == "floor_001" and (req.get("context", {}) as Dictionary).get("guild_day", -1) == 0, "patrol: context")
		_check(typeof(req.get("flags")) == TYPE_DICTIONARY and typeof(req.get("modifiers")) == TYPE_DICTIONARY, "patrol: flags/modifiers dicts present")
		var enemies: Array = req.get("enemies", [])
		_check(enemies.size() == 2, "patrol: roster 2 enemies")
		if enemies.size() == 2:
			for i in range(2):
				var enemy: Dictionary = enemies[i]
				_check(String(enemy.get("enemy_id", "")) == "e%d" % i and String(enemy.get("id", "")) == "e%d" % i, "patrol: enemy %d id" % i)
				_check(String(enemy.get("creature_id", "")) == "ruin_sentinel", "patrol: enemy %d creature_id" % i)
				_check(String(enemy.get("variant", "")) == "patrol", "patrol: enemy %d variant" % i)
				_check(String(enemy.get("name", "")) == "Патрульный страж", "patrol: enemy %d variant name" % i)
				_check(int(enemy.get("hp", 0)) == 38 and int(enemy.get("max_hp", 0)) == 38 and int(enemy.get("attack", 0)) == 8 and int(enemy.get("defense", 0)) == 2, "patrol: enemy %d stats from content" % i)
				_check(int(enemy.get("level", 0)) == 2 and not bool(enemy.get("is_elite", true)) and not bool(enemy.get("is_boss", true)), "patrol: enemy %d level/elite/boss" % i)
				_check(String(enemy.get("sprite_path", "")).ends_with("content/creatures/ruin_sentinel/sprites/idle.png"), "patrol: enemy %d sprite_path" % i)
				_check((enemy.get("abilities", []) as Array).size() == 2, "patrol: enemy %d abilities carried" % i)
				_check(String((enemy.get("tactical_preferences", {}) as Dictionary).get("targeting", "")) == "nearest", "patrol: enemy %d tactics" % i)
				_check(bool((enemy.get("behavior", {}) as Dictionary).get("patrol", false)), "patrol: enemy %d behavior" % i)
	# Повторная сборка при том же входе — идентичный запрос (детерминизм).
	var patrol_again: Dictionary = builder.build_request((model["encounters"] as Dictionary)["encounter_patrol_corridors"], creatures, patrol_options)
	_check(bool(patrol_again.get("ok", false)) and JSON.stringify(patrol_again.get("request", {})) == JSON.stringify(patrol.get("request", {})), "patrol: deterministic request across builds")
	# Учебный зал: training_automaton/stone_guard + ruin_sentinel/patrol.
	var training: Dictionary = builder.build_request((model["encounters"] as Dictionary)["encounter_training_hall"], creatures, {
		"encounter_ref": "floors/floor_001/encounters/encounter_training_hall",
		"world_seed": 20260101,
		"attempt": 1,
		"party": ["h001", "h002"],
	})
	_check(bool(training.get("ok", false)), "training: request built")
	if bool(training.get("ok", false)):
		var req2: Dictionary = training["request"]
		_check(String(req2.get("request_id", "")) == "enc_floor_001_encounter_training_hall_a1", "training: request_id")
		_check(String(req2.get("leader_id", "")) == "h001", "training: leader defaults to first party member")
		var enemies2: Array = req2.get("enemies", [])
		_check(enemies2.size() == 2, "training: roster 2 enemies")
		if enemies2.size() == 2:
			_check(String((enemies2[0] as Dictionary).get("creature_id", "")) == "training_automaton" and String((enemies2[0] as Dictionary).get("variant", "")) == "stone_guard", "training: first enemy automaton/stone_guard")
			_check(String((enemies2[0] as Dictionary).get("name", "")) == "Каменный страж", "training: first enemy variant name")
			_check(int((enemies2[0] as Dictionary).get("hp", 0)) == 56 and int((enemies2[0] as Dictionary).get("attack", 0)) == 10 and int((enemies2[0] as Dictionary).get("defense", 0)) == 4, "training: automaton stats")
			_check((enemies2[0] as Dictionary).get("abilities", []).size() == 3, "training: automaton 3 abilities")
			_check(String((enemies2[1] as Dictionary).get("creature_id", "")) == "ruin_sentinel" and String((enemies2[1] as Dictionary).get("enemy_id", "")) == "e1", "training: second enemy sentinel e1")
	# Хранитель: ruin_keeper/keeper (босс/элита, hp 96/atk 14/def 5).
	var keeper: Dictionary = builder.build_request((model["encounters"] as Dictionary)["encounter_ruin_keeper"], creatures, {
		"encounter_ref": "floors/floor_001/encounters/encounter_ruin_keeper",
		"world_seed": 20260101,
		"attempt": 1,
		"party": ["h001"],
	})
	_check(bool(keeper.get("ok", false)), "keeper: request built")
	if bool(keeper.get("ok", false)):
		var keeper_enemies: Array = (keeper["request"] as Dictionary).get("enemies", [])
		_check(keeper_enemies.size() == 1, "keeper: roster 1 boss")
		if keeper_enemies.size() == 1:
			var boss: Dictionary = keeper_enemies[0]
			_check(String(boss.get("creature_id", "")) == "ruin_keeper" and String(boss.get("variant", "")) == "keeper", "keeper: creature/variant")
			_check(bool(boss.get("is_boss", false)) and bool(boss.get("is_elite", false)), "keeper: boss+elite flags from variant")
			_check(int(boss.get("hp", 0)) == 96 and int(boss.get("attack", 0)) == 14 and int(boss.get("defense", 0)) == 5, "keeper: stats from content")
			_check((boss.get("flags", []) as Array).has("keeper"), "keeper: variant flags carried")
		_check(int((keeper["request"] as Dictionary).get("level", 0)) == 5, "keeper: encounter level 5")

func _test_builder_variants_and_errors() -> void:
	var builder = EncounterBuilder.new()
	var creature := {
		"id": "test_slime",
		"ref": "creatures/test_slime",
		"name": "Слизень",
		"type": "beast",
		"level": 2,
		"stats": {"hp": 20, "attack": 5, "defense": 1, "speed": 2},
		"abilities": [],
		"tactical_preferences": {},
		"behavior": {},
		"visuals": {"sprite_path": "res://content/creatures/test_slime/sprites/idle.png"},
		"variants": [
			{"id": "alpha", "name": "Двойник", "level": 4, "stat_multiplier": 1.5, "is_elite": true, "is_boss": false, "flags": ["elite"]},
			{"id": "beta", "name": "Двойник", "level": 2, "stat_multiplier": 1.0, "is_elite": false, "is_boss": false, "flags": []},
		],
	}
	var encounter := {
		"id": "enc_dup",
		"title": "Двойники",
		"level": 3,
		"waves": [{"entries": [
			{"creature_ref": "creatures/test_slime", "count": 1, "variant": "alpha", "level": 4},
			{"creature_ref": "creatures/test_slime", "count": 1, "variant": "beta", "level": 2},
		]}],
		"seed_salt": "dup_salt",
	}
	var built: Dictionary = builder.build_request(encounter, {"test_slime": creature}, {
		"encounter_ref": "floors/f/encounters/enc_dup",
		"world_seed": 99,
		"attempt": 1,
	})
	_check(bool(built.get("ok", false)), "synthetic: request built")
	if bool(built.get("ok", false)):
		var enemies: Array = (built["request"] as Dictionary).get("enemies", [])
		_check(enemies.size() == 2, "synthetic: two enemies")
		var a: Dictionary = enemies[0]
		var b: Dictionary = enemies[1]
		_check(String(a.get("name", "")) == "Двойник" and String(b.get("name", "")) == "Двойник", "synthetic: same display name")
		_check(String(a.get("enemy_id", "")) == "e0" and String(b.get("enemy_id", "")) == "e1", "synthetic: distinct enemy ids")
		_check(String(a.get("variant", "")) == "alpha" and String(b.get("variant", "")) == "beta", "synthetic: distinct variants")
		# alpha: level 4, mult 1.5, дельта уровня 2 → hp round(20*1.5)=30 + 2*6=42; atk round(5*1.5)=8 +2*1=10; def round(1*1.5)=2.
		_check(int(a.get("hp", 0)) == 42 and int(a.get("max_hp", 0)) == 42, "synthetic: alpha level+multiplier hp scaling (%d)" % int(a.get("hp", 0)))
		_check(int(a.get("attack", 0)) == 10 and int(a.get("defense", 0)) == 2, "synthetic: alpha atk/def scaling")
		_check(bool(a.get("is_elite", false)) and not bool(a.get("is_boss", true)), "synthetic: alpha elite flag")
		_check(int(b.get("hp", 0)) == 20 and int(b.get("attack", 0)) == 5 and int(b.get("defense", 0)) == 1, "synthetic: beta base stats")
		_check(not bool(b.get("is_elite", true)), "synthetic: beta not elite")
	# Негативные случаи — безопасные ошибки без исключений.
	var missing_creature: Dictionary = builder.build_request(encounter, {}, {"encounter_ref": "floors/f/encounters/enc_dup", "world_seed": 1, "attempt": 1})
	_check(not bool(missing_creature.get("ok", true)) and String(((missing_creature.get("errors", []) as Array)[0] as Dictionary).get("code", "")) == "unknown_creature", "negative: missing creature reported")
	var bad_variant_encounter := {"id": "e", "title": "x", "level": 1, "waves": [{"entries": [{"creature_ref": "creatures/test_slime", "count": 1, "variant": "ghost", "level": 2}]}]}
	var bad_variant: Dictionary = builder.build_request(bad_variant_encounter, {"test_slime": creature}, {"encounter_ref": "floors/f/encounters/e", "world_seed": 1, "attempt": 1})
	_check(not bool(bad_variant.get("ok", true)) and String(((bad_variant.get("errors", []) as Array)[0] as Dictionary).get("code", "")) == "unknown_variant", "negative: unknown variant reported")
	var empty_waves: Dictionary = builder.build_request({"id": "e", "title": "x", "waves": []}, {"test_slime": creature}, {"encounter_ref": "floors/f/encounters/e", "world_seed": 1, "attempt": 1})
	_check(not bool(empty_waves.get("ok", true)) and String(((empty_waves.get("errors", []) as Array)[0] as Dictionary).get("code", "")) == "empty_waves", "negative: empty waves rejected")
	var too_many: Dictionary = builder.build_request({"id": "e", "title": "x", "level": 1, "waves": [{"entries": [{"creature_ref": "creatures/test_slime", "count": 99, "variant": "beta"}]}]}, {"test_slime": creature}, {"encounter_ref": "floors/f/encounters/e", "world_seed": 1, "attempt": 1})
	_check(not bool(too_many.get("ok", true)), "negative: count out of range rejected")
	var bad_ref: Dictionary = builder.build_request({}, {"test_slime": creature}, {"encounter_ref": "bad"})
	_check(not bool(bad_ref.get("ok", true)), "negative: missing encounter model rejected")
	# Пустой/нулевой seed заменяется детерминированным.
	var seed_built: Dictionary = builder.build_request(encounter, {"test_slime": creature}, {"encounter_ref": "floors/f/encounters/enc_dup", "world_seed": 5, "attempt": 2})
	_check(bool(seed_built.get("ok", false)) and int((seed_built["request"] as Dictionary).get("seed", 0)) == SeedPolicy.encounter_seed_for(5, "floors/f/encounters/enc_dup", "dup_salt", 2), "synthetic: attempt 2 seed")
	_check(String((seed_built["request"] as Dictionary).get("request_id", "")) == "enc_f_enc_dup_a2", "synthetic: request_id includes attempt")

func _test_contracts_validation_and_result() -> void:
	var request := EncounterContracts.make_request({
		"request_id": "enc_1",
		"encounter_ref": "floors/floor_001/encounters/encounter_1",
		"encounter_id": "encounter_1",
		"floor_id": "floor_001",
		"title": "Тест",
		"level": 2,
		"party": ["h001", "h002"],
		"leader_id": "h001",
		"seed": 12345,
		"world_seed": 777,
		"attempt": 1,
		"enemies": [{"enemy_id": "e0", "creature_id": "ruin_sentinel", "variant": "patrol", "name": "Страж", "hp": 10}],
	})
	_check(bool(EncounterContracts.validate_request(request).get("ok", false)), "contracts: valid request passes")
	_check(String(EncounterContracts.validate_request({"encounter_ref": "", "request_id": "x", "seed": 1, "enemies": [{}]}).get("error", "")) == "missing_encounter_ref", "contracts: missing encounter_ref rejected")
	_check(String(EncounterContracts.validate_request({"encounter_ref": "x", "request_id": "", "seed": 1, "enemies": [{}]}).get("error", "")) == "missing_request_id", "contracts: missing request_id rejected")
	_check(String(EncounterContracts.validate_request({"encounter_ref": "x", "request_id": "id", "seed": 0, "enemies": [{}]}).get("error", "")) == "invalid_seed", "contracts: zero seed rejected")
	_check(String(EncounterContracts.validate_request({"encounter_ref": "x", "request_id": "id", "seed": 5, "enemies": []}).get("error", "")) == "empty_enemy_roster", "contracts: empty roster rejected")
	var result := EncounterContracts.make_result({
		"request": request,
		"outcome": "victory",
		"rounds": 3,
		"elapsed_seconds": 2.55,
		"party": [
			{"hero_id": "h001", "name": "Магнус", "hp_after": 12, "max_hp": 20, "alive": true},
			{"hero_id": "h002", "name": "Лира", "hp_after": 0, "max_hp": 14, "alive": false},
		],
		"enemies": [
			{"enemy_id": "e0", "creature_id": "ruin_sentinel", "variant": "patrol", "name": "Страж", "hp_after": 0, "max_hp": 38, "defeated": true},
			{"enemy_id": "e1", "creature_id": "ruin_sentinel", "variant": "veteran", "name": "Страж", "hp_after": 9, "max_hp": 46, "defeated": false},
		],
		"consumables_used": {"h001": {"item_restoration_draught": 1}},
	})
	_check(String(result.get("request_id", "")) == "enc_1" and String(result.get("encounter_ref", "")) == "floors/floor_001/encounters/encounter_1", "result: request identity copied")
	_check(String(result.get("outcome", "")) == "victory" and bool(result.get("victory", false)), "result: outcome/victory")
	_check(int(result.get("rounds", 0)) == 3 and int(result.get("seed", 0)) == 12345 and int(result.get("attempt", 0)) == 1, "result: rounds/seed/attempt")
	_check((result.get("survivors", []) as Array) == ["h001"], "result: party survivors")
	_check((result.get("enemy_survivors", []) as Array) == ["e1"] and int(result.get("enemies_defeated", 0)) == 1, "result: enemy survivors/defeated")
	var out_enemies: Array = result.get("enemies", [])
	_check(out_enemies.size() == 2, "result: enemies carried")
	if out_enemies.size() == 2:
		_check(String((out_enemies[0] as Dictionary).get("enemy_id", "")) == "e0" and String((out_enemies[0] as Dictionary).get("creature_id", "")) == "ruin_sentinel" and String((out_enemies[0] as Dictionary).get("variant", "")) == "patrol" and bool((out_enemies[0] as Dictionary).get("defeated", false)), "result: enemy 0 identity/defeated")
		_check(String((out_enemies[1] as Dictionary).get("enemy_id", "")) == "e1" and String((out_enemies[1] as Dictionary).get("variant", "")) == "veteran" and not bool((out_enemies[1] as Dictionary).get("defeated", true)), "result: enemy 1 identity/survivor")
	_check(int(((result.get("consumables_used", {}) as Dictionary).get("h001", {}) as Dictionary).get("item_restoration_draught", 0)) == 1, "result: consumables used nested hero→item")
	var flat_result := EncounterContracts.make_result({"request": request, "outcome": "victory", "consumables_used": {"item_restoration_draught": 2}})
	_check(int((flat_result.get("consumables_used", {}) as Dictionary).get("item_restoration_draught", 0)) == 2, "result: flat consumables form normalized safely")
	_check(bool(EncounterContracts.validate_result(result).get("ok", false)), "result: valid")
	_check(String(EncounterContracts.validate_result({"outcome": "weird", "encounter_ref": "x"}).get("error", "")) == "invalid_outcome", "result: invalid outcome rejected")
	_check(String(EncounterContracts.validate_result({"outcome": "victory", "encounter_ref": ""}).get("error", "")) == "missing_encounter_ref", "result: missing ref rejected")
	var defeat := EncounterContracts.make_result({"request": request, "victory": false, "rounds": 1})
	_check(String(defeat.get("outcome", "")) == "defeat" and not bool(defeat.get("victory", true)), "result: outcome derived from victory=false")

func _make_hero(id: String, hero_name: String, attack: int, hp: int = 60) -> Dictionary:
	return {"id": id, "name": hero_name, "attack": attack, "defense": 5, "hp": hp, "max_hp": hp, "alive": true}

func _test_battle_manager_explicit_roster() -> void:
	var battle = BattleManager.new(111)
	var events: Array = []
	battle.battle_event.connect(func(event: Dictionary) -> void: events.append(event))
	battle.setup([_make_hero("h001", "Магнус", 40, 200)], 1, {}, {}, [
		{"id": "e0", "creature_id": "ruin_sentinel", "variant": "patrol", "name": "Патрульный страж", "level": 2, "hp": 38, "max_hp": 38, "attack": 8, "defense": 2, "is_elite": false, "is_boss": false, "abilities": [{"id": "clay_fist"}], "tactical_preferences": {"targeting": "nearest"}, "behavior": {"patrol": true}, "sprite_path": "res://content/creatures/ruin_sentinel/sprites/idle.png"},
		{"id": "e1", "creature_id": "ruin_keeper", "variant": "keeper", "name": "Хранитель руин", "level": 5, "hp": 60, "max_hp": 60, "attack": 6, "defense": 5, "is_elite": true, "is_boss": true, "abilities": [], "sprite_path": "res://content/creatures/ruin_keeper/sprites/idle.png"},
	])
	_check(bool(battle.explicit_enemy_roster), "manager roster: explicit roster flag")
	_check(battle.enemies.size() == 2, "manager roster: 2 enemies built")
	if battle.enemies.size() == 2:
		var e0: Dictionary = battle.enemies[0]
		var e1: Dictionary = battle.enemies[1]
		_check(String(e0.get("id", "")) == "e0" and String(e0.get("creature_id", "")) == "ruin_sentinel" and String(e0.get("variant", "")) == "patrol" and int(e0.get("hp", 0)) == 38, "manager roster: e0 identity/stats")
		_check(String(e1.get("id", "")) == "e1" and String(e1.get("creature_id", "")) == "ruin_keeper" and bool(e1.get("is_boss", false)) and int(e1.get("hp", 0)) == 60, "manager roster: e1 identity/stats")
		_check((e0.get("abilities", []) as Array).size() == 1 and (e0.get("behavior", {}) as Dictionary).get("patrol", false) == true, "manager roster: abilities/behavior copied")
		_check(String(e0.get("sprite_path", "")).ends_with("ruin_sentinel/sprites/idle.png"), "manager roster: sprite_path preserved")
	battle.start()
	var guard := 0
	while not battle.finished and guard < 40:
		battle.advance(0.9)
		guard += 1
	_check(battle.finished and battle.rounds_played > 0, "manager roster: battle finishes with rounds (%d)" % battle.rounds_played)
	var attack_events: Array = []
	var defeated_events: Array = []
	for event in events:
		if typeof(event) != TYPE_DICTIONARY:
			continue
		if String(event.get("type", "")) == "hero_attack":
			attack_events.append(event)
		elif String(event.get("type", "")) == "enemy_defeated":
			defeated_events.append(event)
	_check(not attack_events.is_empty(), "manager roster: hero_attack events present")
	var actor_ids_ok := true
	for event in attack_events:
		if String((event as Dictionary).get("actor_id", "")) != "h001":
			actor_ids_ok = false
	_check(actor_ids_ok, "manager roster: hero events carry actor_id")
	var identity_ok := true
	for event in attack_events:
		var target_id := String((event as Dictionary).get("target_id", ""))
		var creature_id := String((event as Dictionary).get("target_creature_id", ""))
		var variant := String((event as Dictionary).get("target_variant", ""))
		if target_id == "e0" and (creature_id != "ruin_sentinel" or variant != "patrol"):
			identity_ok = false
		if target_id == "e1" and (creature_id != "ruin_keeper" or variant != "keeper"):
			identity_ok = false
	_check(identity_ok, "manager roster: hero_attack carries target_creature_id/target_variant")
	_check(not defeated_events.is_empty(), "manager roster: enemy_defeated events present")
	for event in defeated_events:
		var ev: Dictionary = event
		_check(not String(ev.get("enemy_id", "")).is_empty() and not String(ev.get("creature_id", "")).is_empty() and not String(ev.get("variant", "")).is_empty(), "manager roster: enemy_defeated carries enemy_id/creature_id/variant")
	# Невалидный явный roster не подменяется legacy-врагами.
	var invalid_roster = BattleManager.new(111)
	invalid_roster.setup([_make_hero("h001", "Магнус", 40, 200)], 1, {}, {}, ["bad", 5, null])
	_check(bool(invalid_roster.explicit_enemy_roster) and invalid_roster.enemies.is_empty(), "manager roster: invalid explicit roster does not fall back to legacy enemies")
	# Legacy setup без roster сохраняет прежнее поведение.
	var legacy = BattleManager.new(111)
	legacy.setup([_make_hero("h001", "Магнус", 40, 200)], 1, {})
	_check(not legacy.explicit_enemy_roster and legacy.enemies.size() == 3, "manager legacy: default roster path unchanged")

func _test_duplicate_names_identity() -> void:
	# Два врага с одинаковым name, но разными id/variant/creature_id.
	var battle = BattleManager.new(2024)
	var events: Array = []
	battle.battle_event.connect(func(event: Dictionary) -> void: events.append(event))
	battle.setup([_make_hero("h001", "Магнус", 500, 500), _make_hero("h002", "Лира", 500, 500)], 1, {}, {}, [
		{"id": "e0", "creature_id": "ruin_sentinel", "variant": "alpha", "name": "Двойник", "level": 2, "hp": 5, "max_hp": 5, "attack": 1, "defense": 0},
		{"id": "e1", "creature_id": "ruin_sentinel", "variant": "beta", "name": "Двойник", "level": 2, "hp": 5, "max_hp": 5, "attack": 1, "defense": 0},
	])
	battle.start()
	var guard := 0
	while not battle.finished and guard < 20:
		battle.advance(0.9)
		guard += 1
	_check(battle.finished, "dupes manager: battle finishes")
	var defeated: Dictionary = {}
	for event in events:
		if typeof(event) == TYPE_DICTIONARY and String(event.get("type", "")) == "enemy_defeated":
			defeated[String(event.get("enemy_id", ""))] = event
	_check(defeated.has("e0") and defeated.has("e1"), "dupes manager: both same-name enemies defeated by distinct ids")
	if defeated.has("e0") and defeated.has("e1"):
		_check(String((defeated["e0"] as Dictionary).get("variant", "")) == "alpha" and String((defeated["e0"] as Dictionary).get("creature_id", "")) == "ruin_sentinel", "dupes manager: e0 carries alpha")
		_check(String((defeated["e1"] as Dictionary).get("variant", "")) == "beta" and String((defeated["e1"] as Dictionary).get("creature_id", "")) == "ruin_sentinel", "dupes manager: e1 carries beta")
		_check(String((defeated["e0"] as Dictionary).get("target", "")) == "Двойник" and String((defeated["e1"] as Dictionary).get("target", "")) == "Двойник", "dupes manager: display name identical")

func _test_arena_content_sprites_and_identity() -> void:
	if _root_node == null:
		_root_node = Node.new()
		get_root().add_child(_root_node)
	var arena := BattleArena.new()
	arena.set_process(false)
	arena.set_assets(AssetLibrary.new())
	arena.size = Vector2(600, 160)
	_root_node.add_child(arena)
	arena.size = Vector2(600, 160)
	var heroes: Array = [
		{"id": "h001", "name": "Магнус", "class": "Воин", "rarity": "R", "hp": 30, "max_hp": 30},
	]
	var enemies: Array = [
		{"id": "e0", "name": "Двойник", "creature_id": "ruin_sentinel", "variant": "alpha", "level": 2, "hp": 38, "max_hp": 38, "sprite_path": "res://content/creatures/ruin_sentinel/sprites/idle.png"},
		{"id": "e1", "name": "Двойник", "creature_id": "ruin_keeper", "variant": "beta", "level": 5, "hp": 60, "max_hp": 60, "sprite_path": "res://content/creatures/ruin_keeper/sprites/idle.png"},
	]
	arena.set_roster(heroes, enemies, 1)
	var units: Dictionary = arena.get_units()
	var arena_enemies: Array = units["enemies"]
	_check(arena_enemies.size() == 2, "arena content: 2 enemies normalized")
	_check(String((arena_enemies[0] as Dictionary).get("creature_id", "")) == "ruin_sentinel" and String((arena_enemies[0] as Dictionary).get("variant", "")) == "alpha", "arena content: e0 identity preserved")
	_check(String((arena_enemies[1] as Dictionary).get("creature_id", "")) == "ruin_keeper" and String((arena_enemies[1] as Dictionary).get("variant", "")) == "beta", "arena content: e1 identity preserved")
	_check(bool((arena_enemies[0] as Dictionary).get("has_sprite", false)) and bool((arena_enemies[1] as Dictionary).get("has_sprite", false)), "arena content: creature PNG sprites loaded")
	# Урон/поражение по id: e1 получает урон, e0 не тронут, несмотря на одинаковое имя.
	var summary: Dictionary = arena.play_event({"type": "hero_attack", "actor": "Магнус", "target": "Двойник", "target_id": "e1", "target_creature_id": "ruin_keeper", "target_variant": "beta", "damage": 10, "target_hp": 50})
	_check(int(summary.get("target_index", -1)) == 1, "arena content: hero_attack e1 targeted by id")
	summary = arena.play_event({"type": "enemy_defeated", "target": "Двойник", "target_id": "e1", "enemy_id": "e1", "creature_id": "ruin_keeper", "variant": "beta"})
	_check(int(summary.get("target_index", -1)) == 1, "arena content: enemy_defeated e1 by id")
	units = arena.get_units()
	arena_enemies = units["enemies"]
	_check(bool((arena_enemies[0] as Dictionary).get("alive", false)) and int((arena_enemies[0] as Dictionary).get("hp", -1)) == 38, "arena content: e0 untouched")
	_check(not bool((arena_enemies[1] as Dictionary).get("alive", true)), "arena content: e1 defeated")
	# Атака врага e0 по actor_id и state sync по id.
	summary = arena.play_event({"type": "enemy_attack", "actor": "Двойник", "actor_id": "e0", "actor_creature_id": "ruin_sentinel", "actor_variant": "alpha", "target": "Магнус", "target_id": "h001", "damage": 3, "target_hp": 27})
	_check(int(summary.get("actor_index", -1)) == 0, "arena content: enemy_attack actor e0 by id")
	arena.sync_state(heroes, [
		{"id": "e0", "name": "Двойник", "creature_id": "ruin_sentinel", "variant": "alpha", "hp": 38, "max_hp": 38, "alive": true},
		{"id": "e1", "name": "Двойник", "creature_id": "ruin_keeper", "variant": "beta", "hp": 0, "max_hp": 60, "alive": false},
	])
	units = arena.get_units()
	arena_enemies = units["enemies"]
	_check(bool((arena_enemies[0] as Dictionary).get("alive", false)) and not bool((arena_enemies[1] as Dictionary).get("alive", true)), "arena content: sync_state keeps per-id alive state")
	arena.queue_free()
	# Герои с одинаковым именем: событие героя матчится по actor_id, а не по имени.
	var arena2 := BattleArena.new()
	arena2.set_process(false)
	arena2.set_assets(AssetLibrary.new())
	arena2.size = Vector2(600, 160)
	_root_node.add_child(arena2)
	arena2.size = Vector2(600, 160)
	var twin_heroes: Array = [
		{"id": "h001", "name": "Двойник", "class": "Воин", "rarity": "R", "hp": 30, "max_hp": 30},
		{"id": "h002", "name": "Двойник", "class": "Воин", "rarity": "R", "hp": 20, "max_hp": 28},
	]
	arena2.set_roster(twin_heroes, [{"id": "e0", "name": "Страж", "creature_id": "ruin_sentinel", "variant": "patrol", "hp": 30, "max_hp": 30}], 1)
	var hero_summary: Dictionary = arena2.play_event({"type": "hero_attack", "actor": "Двойник", "actor_id": "h002", "target": "Страж", "target_id": "e0", "damage": 5, "target_hp": 25})
	_check(int(hero_summary.get("actor_index", -1)) == 1, "arena content: hero_attack actor matched by actor_id for same-name heroes")
	arena2.play_event({"type": "ability_used", "ability_id": "ability_mending_prayer", "ability_name": "Молитва лечения", "actor": "Двойник", "actor_id": "h002", "heal": 5, "hp": 25})
	var twin_units: Dictionary = arena2.get_units()
	var twin_heroes_out: Array = twin_units["heroes"]
	_check(int((twin_heroes_out[1] as Dictionary).get("hp", -1)) == 25 and int((twin_heroes_out[0] as Dictionary).get("hp", -1)) == 30, "arena content: same-name hero heal applied by id")
	arena2.queue_free()
