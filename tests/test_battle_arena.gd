extends SceneTree
## Графическая боевая арена (этап 33): оригинальные процедурные спрайты и фон,
## AssetLibrary, раскладка слотов, детерминированная анимация событий боя,
## интеграция в UI (idle/бой/финал) и границы слоёв.

const HeroContentLoader = preload("res://scripts/infrastructure/hero_content_loader.gd")
const ProceduralArt = preload("res://scripts/presentation/ui/procedural_art.gd")
const AssetLibrary = preload("res://scripts/presentation/ui/asset_library.gd")
const BattleArena = preload("res://scripts/presentation/ui/battle_arena.gd")
const BattleManager = preload("res://scripts/combat/battle_manager.gd")

const SAVE_DIR := "user://battle_arena_tests"
const SAVE_PATH := "user://battle_arena_tests/battle_arena_save.json"

const ARENA_W := 600.0
const ARENA_H := 160.0

var _passed := 0
var _failed := 0
var _root_node: Node

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	var dir_error := DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(SAVE_DIR))
	if dir_error != OK and DirAccess.open(SAVE_DIR) == null:
		printerr("FAIL: unable to create test directory %s (error %d)" % [SAVE_DIR, dir_error])
		quit(1)
		return
	_cleanup()
	_test_layout_rules()
	_test_geometry_fit()
	_test_sprites_and_background()
	_test_asset_library_battle()
	_test_arena_events()
	_test_duplicate_enemy_names()
	_test_battle_manager_event_ids()
	_test_arena_determinism_and_robustness()
	_test_layer_boundaries_and_originality()
	await _test_ui_integration_wide()
	await _test_ui_integration_six_enemies_fit()
	await _test_ui_integration_compact()
	_cleanup()
	print("\nBattleArena tests: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)

func _check(condition: bool, message: String) -> void:
	if condition:
		_passed += 1
	else:
		_failed += 1
		printerr("FAIL: " + message)

func _cleanup() -> void:
	var dir := DirAccess.open(SAVE_DIR)
	if dir == null:
		return
	for file_name in dir.get_files():
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE_DIR + "/" + file_name))

# --- 1. Раскладка слотов ----------------------------------------------------

func _test_layout_rules() -> void:
	var rect := Rect2(0, 0, ARENA_W, ARENA_H)
	_check(BattleArena.layout_slots(rect, "heroes", 0).is_empty(), "layout: zero units -> empty")
	_check(BattleArena.layout_slots(rect, "heroes", -3).is_empty(), "layout: negative count -> empty")
	for count in range(1, 6):
		var slots: Array[Dictionary] = BattleArena.layout_slots(rect, "heroes", count)
		_check(slots.size() == count, "layout: heroes count %d slots" % count)
		var positions: Dictionary = {}
		var front := 0
		var back := 0
		for slot in slots:
			var pos: Vector2 = slot["position"]
			_check(pos.x >= 0.0 and pos.x <= ARENA_W and pos.y >= 0.0 and pos.y <= ARENA_H, "layout: hero slot inside rect (count %d)" % count)
			_check(pos.x < ARENA_W * 0.5, "layout: hero slot on left side (count %d, x=%.1f)" % [count, pos.x])
			_check(not positions.has(pos), "layout: unique hero slot position (count %d)" % count)
			positions[pos] = true
			if String(slot["row"]) == "front":
				front += 1
				_check(float(slot["scale"]) == 1.0, "layout: front row full scale")
			else:
				back += 1
				_check(absf(float(slot["scale"]) - 0.86) < 0.001, "layout: back row smaller scale")
		_check(front == int(ceil(count / 2.0)) and back == int(count / 2.0), "layout: front/back split for %d heroes (%d/%d)" % [count, front, back])
		var again: Array[Dictionary] = BattleArena.layout_slots(rect, "heroes", count)
		_check(str(slots) == str(again), "layout: deterministic hero slots (count %d)" % count)
	for count in range(1, 7):
		var slots: Array[Dictionary] = BattleArena.layout_slots(rect, "enemies", count)
		_check(slots.size() == count, "layout: enemies count %d slots" % count)
		for slot in slots:
			var pos: Vector2 = slot["position"]
			_check(pos.x > ARENA_W * 0.5 and pos.x <= ARENA_W, "layout: enemy slot on right side (count %d, x=%.1f)" % [count, pos.x])
			_check(pos.y >= 0.0 and pos.y <= ARENA_H, "layout: enemy slot inside vertical bounds (count %d)" % count)
	# Смещение прямоугольника учитывается.
	var shifted := Rect2(40, 10, ARENA_W, ARENA_H)
	var shifted_slots: Array[Dictionary] = BattleArena.layout_slots(shifted, "heroes", 2)
	_check(shifted_slots.size() == 2 and (shifted_slots[0]["position"] as Vector2).x > 40.0, "layout: rect offset respected")
	# Задний ряд выше переднего (y меньше), передний ближе к центру.
	var five: Array[Dictionary] = BattleArena.layout_slots(rect, "heroes", 5)
	var front_max_x := 0.0
	var back_max_x := 0.0
	for slot in five:
		if String(slot["row"]) == "front":
			front_max_x = maxf(front_max_x, (slot["position"] as Vector2).x)
		else:
			back_max_x = maxf(back_max_x, (slot["position"] as Vector2).x)
	_check(front_max_x > back_max_x, "layout: front row closer to center than back row")
	var front_y := 0.0
	var back_y := 0.0
	for slot in five:
		if String(slot["row"]) == "front":
			front_y = (slot["position"] as Vector2).y
		else:
			back_y = (slot["position"] as Vector2).y
	_check(front_y > back_y, "layout: front row lower on floor than back row")

# --- 1b. Геометрия: спрайты/полосы/подписи не наезжают друг на друга ---------

func _test_geometry_fit() -> void:
	for size_data in [[Vector2(600, 160), "wide 1280"], [Vector2(424, 160), "wide 1040"], [Vector2(744, 132), "compact 800x450"]]:
		var arena_size: Vector2 = size_data[0]
		var label := String(size_data[1])
		var rect := Rect2(Vector2.ZERO, arena_size)
		var sprite := BattleArena.sprite_size_for(arena_size)
		_check(sprite.x > 20.0 and sprite.x / sprite.y < 0.76 and sprite.x / sprite.y > 0.74, "geometry %s: sprite aspect 96:128 (%s)" % [label, str(sprite)])
		for side in ["heroes", "enemies"]:
			var slots: Array[Dictionary] = BattleArena.layout_slots(rect, side, 6)
			var front: Array[Dictionary] = []
			for slot in slots:
				if String(slot["row"]) == "front":
					front.append(slot)
			front.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return (a["position"] as Vector2).x < (b["position"] as Vector2).x)
			for i in range(front.size() - 1):
				var gap := (front[i + 1]["position"] as Vector2).x - (front[i]["position"] as Vector2).x
				_check(gap + 0.25 >= sprite.x, "geometry %s %s: front sprites do not overlap (gap %.2f >= width %.2f)" % [label, side, gap, sprite.x])
				var bar_w := BattleArena.bar_width_for(sprite.x, gap)
				_check(bar_w > 20.0 and bar_w <= gap * 0.92 + 0.01, "geometry %s %s: HP bars fit neighbour gap (bar %.2f <= %.2f)" % [label, side, bar_w, gap * 0.92])
				_check(gap >= bar_w + 1.0, "geometry %s %s: HP bars do not overlap (gap %.2f vs bar %.2f)" % [label, side, gap, bar_w])
		# Зазор между передними рядами героев и врагов больше ширины спрайта.
		var hero_front: Array[Dictionary] = BattleArena.layout_slots(rect, "heroes", 5)
		var enemy_front: Array[Dictionary] = BattleArena.layout_slots(rect, "enemies", 5)
		var hero_max_x := 0.0
		for slot in hero_front:
			if String(slot["row"]) == "front":
				hero_max_x = maxf(hero_max_x, (slot["position"] as Vector2).x)
		var enemy_min_x := arena_size.x
		for slot in enemy_front:
			if String(slot["row"]) == "front":
				enemy_min_x = minf(enemy_min_x, (slot["position"] as Vector2).x)
		_check(enemy_min_x - hero_max_x >= sprite.x - 0.25, "geometry %s: centre gap >= sprite width (%.2f vs %.2f)" % [label, enemy_min_x - hero_max_x, sprite.x])
		_check(hero_max_x + sprite.x * 0.5 < arena_size.x * 0.5, "geometry %s: front heroes stay left of centre" % label)
		_check(enemy_min_x - sprite.x * 0.5 > arena_size.x * 0.5, "geometry %s: front enemies stay right of centre" % label)
	# Подгонка длинных имён под ширину слота.
	var font: Font = ThemeDB.fallback_font
	_check(font != null, "geometry: fallback font available")
	if font != null:
		var fitted := BattleArena.fit_label_text(font, "Теневой охотник", 60.0, 11)
		var fitted_w := font.get_string_size(String(fitted["text"]), HORIZONTAL_ALIGNMENT_LEFT, -1, int(fitted["size"])).x
		_check(fitted_w <= 60.0 + 0.01, "geometry: long enemy name fits 60px slot (w=%.1f, size=%d)" % [fitted_w, int(fitted["size"])])
		_check(int(fitted["size"]) >= 8 and not String(fitted["text"]).is_empty(), "geometry: fitted label readable")
		var narrow := BattleArena.fit_label_text(font, "Теневой охотник", 34.0, 11, 9)
		var narrow_w := font.get_string_size(String(narrow["text"]), HORIZONTAL_ALIGNMENT_LEFT, -1, int(narrow["size"])).x
		_check(String(narrow["text"]).ends_with("…") and narrow_w <= 34.0 + 0.01, "geometry: ultra-narrow label truncated with ellipsis (w=%.1f, '%s')" % [narrow_w, String(narrow["text"])])
		var short_fit := BattleArena.fit_label_text(font, "Рейн", 80.0, 11)
		_check(String(short_fit["text"]) == "Рейн" and int(short_fit["size"]) == 11, "geometry: short name keeps base size")
	# Высота спрайта масштабируется и по ширине арены.
	_check(absf(BattleArena.sprite_height_for(Vector2(600, 160)) - 88.0) < 0.01, "geometry: wide 600x160 sprite height 88")
	_check(absf(BattleArena.sprite_height_for(Vector2(744, 132)) - 72.6) < 0.01, "geometry: compact 744x132 sprite height 72.6")
	_check(absf(BattleArena.sprite_height_for(Vector2(424, 160)) - 62.2008) < 0.05, "geometry: narrow 424x160 sprite height limited by width")
	_check(BattleArena.sprite_height_for(Vector2.ZERO) == 0.0, "geometry: zero arena -> zero sprite height")

# --- 2. Спрайты и фон -------------------------------------------------------

func _test_sprites_and_background() -> void:
	# Контракт размеров/формата.
	var hero: Image = ProceduralArt.battle_hero_sprite("h001", "Воин", "R")
	_check(hero.get_size() == Vector2i(96, 128), "sprite: hero 96x128")
	_check(hero.get_format() == Image.FORMAT_RGBA8, "sprite: hero RGBA8")
	var total := 96 * 128
	var opaque := _opaque_pixels(hero)
	_check(opaque > total * 0.25 and opaque < total * 0.9, "sprite: hero has transparent background (%d/%d opaque)" % [opaque, total])
	_check(_distinct_colors(hero) >= 16, "sprite: hero has at least 16 colors (%d)" % _distinct_colors(hero))
	var hero_same: Image = ProceduralArt.battle_hero_sprite("h001", "Воин", "R")
	_check(hero.get_data() == hero_same.get_data(), "sprite: deterministic")
	var hero_sr: Image = ProceduralArt.battle_hero_sprite("h001", "Воин", "SR")
	_check(hero.get_data() != hero_sr.get_data(), "sprite: rarity changes sparkle/ring")
	# Все 24 героя попарно различны.
	var hero_hashes: Dictionary = {}
	for spec in ProceduralArt.HERO_SPECS:
		var img: Image = ProceduralArt.battle_hero_sprite(String(spec["id"]), String(spec["class"]), String(spec["rarity"]))
		_check(img.get_size() == Vector2i(96, 128), "sprite: %s is 96x128" % String(spec["id"]))
		hero_hashes[_sha256_bytes(img.get_data())] = true
	_check(hero_hashes.size() == 24, "sprite: all 24 content hero battle sprites unique")
	# Классы различаются силуэтом.
	var class_hashes: Dictionary = {}
	for kind in ["Воин", "Лучник", "Маг", "Поддержка", "Страж", "Алхимик", "Кровавый охотник", "Шаман", "Воевода", "Звездочёт", "Магус", "Мистик", "Егерь", "Хранитель рун", "Савант", "Альтернативный Варвар", "Альтернативный Воин", "Альтернативный монах", "Альтернативный Плут", "Неупокоенная душа", "Неизвестный"]:
		var img: Image = ProceduralArt.battle_hero_sprite("probe", kind, "R")
		class_hashes[_sha256_bytes(img.get_data())] = true
	_check(class_hashes.size() == 21, "sprite: twenty-one class battle silhouettes distinct")
	# Враги.
	var enemy_hashes: Dictionary = {}
	for spec in ProceduralArt.ENEMY_SPECS:
		var img: Image = ProceduralArt.battle_enemy_sprite(String(spec["name"]))
		_check(img.get_size() == Vector2i(96, 128), "sprite: enemy %s 96x128" % String(spec["name"]))
		_check(img.get_data() == ProceduralArt.battle_enemy_sprite(String(spec["name"])).get_data(), "sprite: enemy %s deterministic" % String(spec["name"]))
		_check(_opaque_pixels(img) > total * 0.15 and _opaque_pixels(img) < total * 0.9, "sprite: enemy %s has transparent bg" % String(spec["name"]))
		enemy_hashes[_sha256_bytes(img.get_data())] = true
	_check(enemy_hashes.size() == 3, "sprite: three named enemy battle sprites distinct")
	var unknown_a: Image = ProceduralArt.battle_enemy_sprite("Неизвестный враг")
	var unknown_b: Image = ProceduralArt.battle_enemy_sprite("Другой враг")
	_check(unknown_a.get_data() == ProceduralArt.battle_enemy_sprite("Неизвестный враг").get_data(), "sprite: unknown enemy fallback deterministic")
	_check(unknown_a.get_data() != unknown_b.get_data(), "sprite: unknown enemy fallback differs by name")
	_check(unknown_a.get_data() != ProceduralArt.battle_enemy_sprite("Пещерный зверь").get_data(), "sprite: unknown enemy differs from known")
	# Фон арены.
	var bg: Image = ProceduralArt.arena_background()
	_check(bg.get_size() == Vector2i(720, 240), "arena bg: 720x240")
	_check(bg.get_data() == ProceduralArt.arena_background().get_data(), "arena bg: deterministic")
	_check(_opaque_pixels(bg) == 720 * 240, "arena bg: fully opaque")
	_check(_distinct_colors(bg) >= 24, "arena bg: detailed gradient/scene (%d colors)" % _distinct_colors(bg))
	# Луна (светлые пиксели около 588,74), тёплый огонь чаш (y 104..132), тёмный пол (y 150..238).
	var moon_px := 0
	for y in range(58, 92):
		for x in range(570, 606):
			if bg.get_pixel(x, y).v > 0.8:
				moon_px += 1
	_check(moon_px > 40, "arena bg: moon present (%d bright px)" % moon_px)
	var warm_px := 0
	for y in range(102, 134):
		for x in range(0, 720, 2):
			var c := bg.get_pixel(x, y)
			if c.r > 0.65 and c.g > 0.42 and c.b < 0.55:
				warm_px += 1
	_check(warm_px > 30, "arena bg: brazier glow present (%d warm px)" % warm_px)
	var floor_px := 0
	for y in range(150, 238, 2):
		for x in range(0, 720, 4):
			if bg.get_pixel(x, y).v < 0.35:
				floor_px += 1
	_check(floor_px > 500, "arena bg: dark stone floor present (%d px)" % floor_px)
	# Видимая полоса фона при cover-отрисовке: в wide 600×160 и compact 744×132
	# одновременно видны луна (57..91), верхушки шпилей (с 64) и линия пола (128).
	for target in [[Vector2(600, 160), "wide 600x160"], [Vector2(744, 132), "compact 744x132"], [Vector2(424, 160), "narrow 424x160"]]:
		var target_size: Vector2 = target[0]
		var target_label := String(target[1])
		var scale_factor := maxf(target_size.x / 720.0, target_size.y / 240.0)
		var visible_h_src := target_size.y / scale_factor
		var y0 := (240.0 - visible_h_src) * 0.5
		var y1 := y0 + visible_h_src
		_check(y0 <= 57.0 and y1 >= 91.0, "arena bg %s: moon fully visible (src y %.1f..%.1f)" % [target_label, y0, y1])
		_check(y0 <= 64.0, "arena bg %s: tower tops visible (src top %.1f)" % [target_label, y0])
		_check(y1 >= 150.0 and y0 <= 128.0, "arena bg %s: floor line and arena floor visible (src %.1f..%.1f)" % [target_label, y0, y1])

# --- 3. AssetLibrary: боевые ассеты -----------------------------------------

func _test_asset_library_battle() -> void:
	var library = AssetLibrary.new()
	for spec in ProceduralArt.HERO_SPECS:
		var hero_id := String(spec["id"])
		var texture: Texture2D = library.battle_hero_texture(hero_id, String(spec["class"]), String(spec["rarity"]))
		_check(texture != null and texture.get_size() == Vector2(96, 128), "library: battle hero %s 96x128" % hero_id)
		if texture != null:
			var expected: Image = ProceduralArt.battle_hero_sprite(hero_id, String(spec["class"]), String(spec["rarity"]))
			_check(_battle_images_equal(texture.get_image(), expected), "library: battle hero %s matches generator (disk PNG)" % hero_id)
	_check(library.disk_load_count() == 24 and library.fallback_count() == 0, "library: 24 battle heroes loaded from disk")
	var first: Texture2D = library.battle_hero_texture("h001", "Воин", "R")
	_check(is_same(first, library.battle_hero_texture("h001", "Воин", "R")), "library: battle hero cached")
	_check(is_same(first, library.battle_hero_texture(" H001 ", "Воин", "R")), "library: battle hero key normalized")
	for spec in ProceduralArt.ENEMY_SPECS:
		var enemy_name := String(spec["name"])
		var texture: Texture2D = library.battle_enemy_texture(enemy_name)
		_check(texture != null and texture.get_size() == Vector2(96, 128), "library: battle enemy %s 96x128" % enemy_name)
		if texture != null:
			_check(_battle_images_equal(texture.get_image(), ProceduralArt.battle_enemy_sprite(enemy_name)), "library: battle enemy %s matches generator" % enemy_name)
	_check(library.disk_load_count() == 27 and library.fallback_count() == 0, "library: 3 battle enemies loaded from disk")
	var arena_bg: Texture2D = library.arena_background()
	_check(arena_bg != null and arena_bg.get_size() == Vector2(720, 240), "library: arena background 720x240")
	if arena_bg != null:
		_check(arena_bg.get_image().get_data() == ProceduralArt.arena_background().get_data(), "library: arena background matches generator")
	_check(is_same(arena_bg, library.arena_background()), "library: arena background cached")
	_check(library.disk_load_count() == 28 and library.fallback_count() == 0, "library: 28 battle assets loaded from disk")
	# Fallback.
	var unknown_hero: Texture2D = library.battle_hero_texture("x_unknown", "Маг", "SR")
	_check(unknown_hero != null and unknown_hero.get_size() == Vector2(96, 128), "library: unknown battle hero fallback 96x128")
	_check(library.fallback_count() == 1, "library: unknown battle hero uses fallback")
	var unknown_enemy: Texture2D = library.battle_enemy_texture("Неизвестный враг")
	_check(unknown_enemy != null and unknown_enemy.get_size() == Vector2(96, 128), "library: unknown battle enemy fallback 96x128")
	_check(library.fallback_count() == 2, "library: unknown battle enemy uses fallback")
	var unsafe: Texture2D = library.battle_hero_texture("../evil", "Воин", "R")
	_check(unsafe != null and unsafe.get_size() == Vector2(96, 128), "library: unsafe battle hero id falls back safely")
	_check(ProceduralArt.battle_hero_path("../evil") == "", "library: unsafe battle hero id never maps to path")
	library.clear_cache()
	_check(library.cached_entry_count() == 0 and library.disk_load_count() == 0 and library.fallback_count() == 0, "library: clear_cache resets battle assets too")

# --- 4. События арены -------------------------------------------------------

func _make_arena() -> BattleArena:
	if _root_node == null:
		_root_node = Node.new()
		get_root().add_child(_root_node)
	var arena := BattleArena.new()
	arena.set_process(false)
	arena.set_assets(AssetLibrary.new())
	arena.size = Vector2(ARENA_W, ARENA_H)
	_root_node.add_child(arena)
	arena.size = Vector2(ARENA_W, ARENA_H)
	return arena

func _roster_fixture() -> Dictionary:
	var heroes: Array = [
		{"id": "h001", "name": "Рейн", "class": "Воин", "rarity": "R", "hp": 40, "max_hp": 40, "alive": true},
		{"id": "h002", "name": "Лира", "class": "Лучник", "rarity": "R", "hp": 30, "max_hp": 30, "alive": true},
		{"id": "h003", "name": "Элвин", "class": "Маг", "rarity": "SR", "hp": 24, "max_hp": 24, "alive": true},
	]
	var enemies: Array = [
		{"id": "e0", "name": "Пещерный зверь", "hp": 30, "max_hp": 30, "alive": true},
		{"id": "e1", "name": "Теневой охотник", "hp": 24, "max_hp": 24, "alive": true},
		{"id": "e2", "name": "Страж руин", "hp": 18, "max_hp": 18, "alive": true},
	]
	return {"heroes": heroes, "enemies": enemies}

func _find_effect(effects: Array, kind: String) -> Dictionary:
	for effect in effects:
		if typeof(effect) == TYPE_DICTIONARY and String((effect as Dictionary).get("kind", "")) == kind:
			return effect as Dictionary
	return {}

func _test_arena_events() -> void:
	var arena := _make_arena()
	var roster := _roster_fixture()
	arena.set_roster(roster["heroes"], roster["enemies"], 3)
	var units := arena.get_units()
	_check(int(units["floor"]) == 3 and String(units["status"]) == "idle", "arena: floor 3 and idle status")
	_check((units["heroes"] as Array).size() == 3 and (units["enemies"] as Array).size() == 3, "arena: roster units set")
	var all_sprites := true
	for unit in (units["heroes"] as Array):
		if not bool((unit as Dictionary).get("has_sprite", false)):
			all_sprites = false
	for unit in (units["enemies"] as Array):
		if not bool((unit as Dictionary).get("has_sprite", false)):
			all_sprites = false
	_check(all_sprites, "arena: every unit has a sprite texture")
	_check(arena.effect_count() == 0 and not arena.is_animating(), "arena: clean idle state")
	# Слоты внутри размеров арены.
	var slot0 := arena.unit_slot("heroes", 0)
	_check(not slot0.is_empty() and (slot0["position"] as Vector2).x < ARENA_W * 0.5, "arena: hero slot on left")
	var enemy_slot0 := arena.unit_slot("enemies", 0)
	_check(not enemy_slot0.is_empty() and (enemy_slot0["position"] as Vector2).x > ARENA_W * 0.5, "arena: enemy slot on right")
	_check(arena.unit_slot("heroes", 99).is_empty(), "arena: out-of-range slot empty")
	_check(arena.sprite_height() > 50.0, "arena: sprite height positive")

	# Старт боя: баннер этажа.
	var summary := arena.play_event({"type": "battle_started", "floor": 3})
	_check(String(summary.get("effect", "")) == "banner", "arena: battle_started -> banner summary")
	_check(String(arena.get_units()["status"]) == "battle", "arena: battle_started sets battle status")
	var effects := arena.get_effects()
	var banner := _find_effect(effects, "banner")
	_check(not banner.is_empty() and String(banner.get("text", "")) == "ЭТАЖ 3", "arena: floor banner created")
	_check(not bool(banner.get("persistent", false)), "arena: floor banner transient")
	_check(arena.event_count() == 1, "arena: event count after battle_started")

	# Удар героя (крит).
	summary = arena.play_event({
		"type": "hero_attack", "actor": "Рейн", "target": "Пещерный зверь", "target_id": "e0",
		"damage": 12, "target_hp": 18, "critical": true,
	})
	_check(String(summary.get("effect", "")) == "slash" and int(summary.get("actor_index", -1)) == 0 and int(summary.get("target_index", -1)) == 0, "arena: hero_attack mapping")
	_check(bool(summary.get("critical", false)) and int(summary.get("damage", 0)) == 12, "arena: hero_attack crit summary")
	var enemy0: Dictionary = (arena.get_units()["enemies"] as Array)[0]
	_check(int(enemy0.get("hp", -1)) == 18 and bool(enemy0.get("alive", false)), "arena: enemy hp updated by attack event")
	_check(is_equal_approx(float(enemy0.get("display_hp", 0.0)), 30.0), "arena: display hp starts draining from old value")
	effects = arena.get_effects()
	var floater := _find_effect(effects, "floater")
	_check(String(floater.get("text", "")) == "КРИТ -12", "arena: crit floater text")
	var slash := _find_effect(effects, "slash")
	_check(not slash.is_empty() and String(slash.get("target_kind", "")) == "enemy", "arena: slash effect created")
	_check(arena.is_animating(), "arena: animating after hit")
	arena.advance(0.1)
	var after_step: Dictionary = (arena.get_units()["enemies"] as Array)[0]
	_check(float(after_step.get("display_hp", 30.0)) < 30.0, "arena: advance drains display hp")
	arena.advance(3.0)
	after_step = (arena.get_units()["enemies"] as Array)[0]
	_check(is_equal_approx(float(after_step.get("display_hp", 0.0)), 18.0), "arena: display hp reaches target after advance")
	_check(not arena.is_animating(), "arena: transient effects expire after advance")
	_check(arena.effect_count() == 0, "arena: no transient effects remain")

	# Промах героя: без изменения HP.
	summary = arena.play_event({
		"type": "hero_attack", "actor": "Лира", "target": "Теневой охотник", "target_id": "e1",
		"damage": 0, "target_hp": 24, "miss": true,
	})
	_check(bool(summary.get("miss", false)) and String(summary.get("effect", "")) == "miss", "arena: hero miss summary")
	var enemy1: Dictionary = (arena.get_units()["enemies"] as Array)[1]
	_check(int(enemy1.get("hp", -1)) == 24 and bool(enemy1.get("alive", false)), "arena: miss keeps enemy hp/alive")
	floater = _find_effect(arena.get_effects(), "floater")
	_check(String(floater.get("text", "")) == "Промах", "arena: miss floater text")
	_check(int(summary.get("actor_index", -1)) == 1, "arena: miss maps actor")
	arena.advance(3.0)

	# Атака врага.
	summary = arena.play_event({
		"type": "enemy_attack", "actor": "Теневой охотник", "target": "Лира",
		"damage": 7, "target_hp": 23,
	})
	_check(String(summary.get("effect", "")) == "slash" and int(summary.get("actor_index", -1)) == 1 and int(summary.get("target_index", -1)) == 1, "arena: enemy_attack mapping")
	var hero1: Dictionary = (arena.get_units()["heroes"] as Array)[1]
	_check(int(hero1.get("hp", -1)) == 23, "arena: hero hp updated by enemy attack")
	floater = _find_effect(arena.get_effects(), "floater")
	_check(String(floater.get("text", "")) == "-7", "arena: enemy damage floater")
	arena.advance(3.0)

	# Промах врага.
	summary = arena.play_event({"type": "enemy_attack", "actor": "Пещерный зверь", "target": "Рейн", "damage": 0, "target_hp": 40, "miss": true})
	_check(bool(summary.get("miss", false)) and int((arena.get_units()["heroes"] as Array)[0].get("hp", -1)) == 40, "arena: enemy miss keeps hero hp")
	arena.advance(3.0)

	# Добивание врага: hp 0 + enemy_defeated.
	summary = arena.play_event({"type": "hero_attack", "actor": "Рейн", "target": "Страж руин", "target_id": "e2", "damage": 18, "target_hp": 0})
	_check(String(summary.get("effect", "")) == "slash", "arena: killing hit mapped")
	summary = arena.play_event({"type": "enemy_defeated", "target": "Страж руин"})
	_check(String(summary.get("effect", "")) == "defeat" and int(summary.get("target_index", -1)) == 2, "arena: enemy_defeated mapping")
	var enemy2: Dictionary = (arena.get_units()["enemies"] as Array)[2]
	_check(int(enemy2.get("hp", -1)) == 0 and not bool(enemy2.get("alive", true)), "arena: defeated enemy dead")
	_check(float(enemy2.get("defeat_t", 0.0)) > 0.0, "arena: defeat timer started")
	var defeat_effects := arena.get_effects()
	var has_defeat_text := false
	for effect in defeat_effects:
		if String(effect.get("kind", "")) == "floater" and String(effect.get("text", "")) == "Повержен":
			has_defeat_text = true
	_check(has_defeat_text, "arena: defeat floater")
	_check(not _find_effect(defeat_effects, "ring").is_empty(), "arena: defeat ring effect")
	arena.advance(1.0)
	enemy2 = (arena.get_units()["enemies"] as Array)[2]
	_check(float(enemy2.get("defeat_t", -1.0)) == 0.0 and not bool(enemy2.get("alive", true)), "arena: defeat timer finishes but unit stays dead")

	# Поражение героя.
	summary = arena.play_event({"type": "hero_defeated", "actor": "Пещерный зверь", "target": "Элвин", "damage": 24})
	_check(String(summary.get("effect", "")) == "defeat" and int(summary.get("target_index", -1)) == 2, "arena: hero_defeated mapping")
	var hero2: Dictionary = (arena.get_units()["heroes"] as Array)[2]
	_check(int(hero2.get("hp", -1)) == 0 and not bool(hero2.get("alive", true)) and float(hero2.get("defeat_t", 0.0)) > 0.0, "arena: defeated hero state")
	arena.advance(2.0)

	# Заклинание урона.
	summary = arena.play_event({
		"type": "spell_cast", "spell_id": "spell_ember_bolt", "spell_name": "Веер искр",
		"category": "damage", "actor": "Элвин", "target": "Пещерный зверь", "target_id": "e0",
		"damage": 9, "target_hp": 9, "area": true, "saved": true,
	})
	_check(String(summary.get("effect", "")) == "spell_damage" and bool(summary.get("area", false)) and bool(summary.get("saved", false)), "arena: spell damage summary")
	_check(int(((arena.get_units()["enemies"] as Array)[0] as Dictionary).get("hp", -1)) == 9, "arena: spell damage updates enemy hp")
	effects = arena.get_effects()
	_check(not _find_effect(effects, "projectile").is_empty(), "arena: spell projectile effect")
	_check(not _find_effect(effects, "slash").is_empty(), "arena: spell impact slash effect")
	arena.advance(3.0)

	# Заклинание лечения / защиты / баффа.
	summary = arena.play_event({
		"type": "spell_cast", "spell_id": "spell_mending_light", "spell_name": "Тёплый свет",
		"category": "heal", "actor": "Рейн", "target": "Рейн", "heal": 8, "hp": 40,
	})
	_check(String(summary.get("effect", "")) == "heal" and int((summary.get("heal", 0))) == 8, "arena: heal spell summary")
	_check(int(((arena.get_units()["heroes"] as Array)[0] as Dictionary).get("hp", -1)) == 40, "arena: heal spell updates actor hp")
	floater = _find_effect(arena.get_effects(), "floater")
	_check(String(floater.get("text", "")) == "+8", "arena: heal floater")
	arena.advance(3.0)
	summary = arena.play_event({
		"type": "spell_cast", "spell_id": "spell_warding_veil", "spell_name": "Мерцающая завеса",
		"category": "defense", "actor": "Рейн", "target": "Рейн", "defense_bonus": 5, "heal": 0, "damage": 0,
	})
	_check(String(summary.get("effect", "")) == "defense", "arena: defense spell summary")
	floater = _find_effect(arena.get_effects(), "floater")
	_check(String(floater.get("text", "")) == "Защита +5", "arena: defense floater")
	arena.advance(3.0)
	summary = arena.play_event({
		"type": "spell_cast", "spell_id": "spell_shield_of_faith", "spell_name": "Щит веры",
		"category": "buff", "actor": "Рейн", "target": "Рейн", "heal": 0, "damage": 0,
	})
	_check(String(summary.get("effect", "")) == "buff", "arena: buff spell summary")
	floater = _find_effect(arena.get_effects(), "floater")
	_check(String(floater.get("text", "")) == "Щит веры", "arena: buff floater uses spell name")
	arena.advance(3.0)

	# Способности.
	summary = arena.play_event({"type": "ability_used", "ability_id": "ability_second_wind", "ability_name": "Второе дыхание", "actor": "Рейн", "heal": 6, "hp": 38})
	_check(String(summary.get("effect", "")) == "heal" and int(summary.get("heal", 0)) == 6, "arena: heal ability summary")
	arena.advance(3.0)
	summary = arena.play_event({"type": "ability_used", "ability_id": "ability_action_surge", "ability_name": "Рывок действия", "actor": "Рейн", "heal": 0})
	_check(String(summary.get("effect", "")) == "buff", "arena: action surge ability summary")
	floater = _find_effect(arena.get_effects(), "floater")
	_check(String(floater.get("text", "")) == "Рывок действия", "arena: ability name floater")
	arena.advance(3.0)
	summary = arena.play_event({"type": "ability_used", "ability_id": "ability_arcane_recovery", "ability_name": "Магическое восстановление", "actor": "Рейн", "slot_restored": 1, "slot_level": 1})
	_check(String(summary.get("effect", "")) == "restore" and int(summary.get("slot_restored", 0)) == 1, "arena: slot restore ability summary")
	arena.advance(3.0)

	# Расходник.
	summary = arena.play_event({"type": "consumable_used", "item_id": "item_restoration_draught", "item_name": "Настой восстановления", "actor": "Лира", "heal": 5, "hp": 28})
	_check(String(summary.get("effect", "")) == "consume" and int(summary.get("heal", 0)) == 5, "arena: consumable summary")
	_check(int(((arena.get_units()["heroes"] as Array)[1] as Dictionary).get("hp", -1)) == 28, "arena: consumable updates hp")
	arena.advance(3.0)

	# Состояние на врага и на героя.
	summary = arena.play_event({"type": "condition_applied", "condition_id": "condition_helped", "condition_name": "Наведённая цель", "target": "Пещерный зверь", "duration_rounds": 0})
	_check(int(summary.get("enemy_index", -1)) == 0 and int(summary.get("hero_index", -2)) == -1, "arena: condition on enemy mapping")
	floater = _find_effect(arena.get_effects(), "floater")
	_check(String(floater.get("text", "")) == "«Наведённая цель»", "arena: condition floater")
	arena.advance(3.0)
	summary = arena.play_event({"type": "condition_applied", "condition_id": "condition_shielded", "condition_name": "Под защитой", "target": "Рейн"})
	_check(int(summary.get("hero_index", -1)) == 0, "arena: condition on hero mapping")
	arena.advance(3.0)
	summary = arena.play_event({"type": "condition_expired", "condition_name": "Под защитой", "target": "Рейн"})
	_check(String(summary.get("effect", "")) == "none", "arena: condition_expired is a no-op visually")

	# Тактический приказ: метка на живых врагах + баннер.
	summary = arena.play_event({"type": "focus_order"})
	_check(String(summary.get("effect", "")) == "focus", "arena: focus_order summary")
	effects = arena.get_effects()
	_check(not _find_effect(effects, "focus").is_empty(), "arena: focus effect created")
	_check(not _find_effect(effects, "banner").is_empty(), "arena: focus banner created")
	arena.advance(3.0)

	# Этап N4a: события боевых приказов — баннер приказа и баннер отказа.
	summary = arena.play_event({"type": "order_issued", "order_id": "focus_target", "order_name": "Атаковать приоритетную цель"})
	_check(String(summary.get("effect", "")) == "order" and String(summary.get("order", "")) == "focus_target", "arena: order_issued summary")
	effects = arena.get_effects()
	_check(not _find_effect(effects, "focus").is_empty(), "arena: focus_target order shows focus ring")
	_check(not _find_effect(effects, "banner").is_empty(), "arena: order_issued banner created")
	arena.advance(3.0)
	summary = arena.play_event({"type": "order_issued", "order_id": "hold_position", "order_name": "Удерживать позицию"})
	_check(String(summary.get("effect", "")) == "order" and _find_effect(arena.get_effects(), "focus").is_empty(), "arena: hold order banner without focus ring")
	arena.advance(3.0)
	summary = arena.play_event({"type": "order_refused", "hero_id": "h004", "hero_name": "Марк", "reason": "no_abandon_allies", "explanation": "Не бросает союзника в опасности."})
	_check(String(summary.get("effect", "")) == "refusal" and String(summary.get("hero_id", "")) == "h004" and String(summary.get("reason", "")) == "no_abandon_allies", "arena: order_refused summary")
	_check(not _find_effect(arena.get_effects(), "banner").is_empty(), "arena: order_refused banner created")
	arena.advance(3.0)
	_check(arena.play_event({"type": "intent_decided", "hero_id": "h001", "order_id": "hold_position"}).is_empty(), "arena: intent_decided is visually ignored")

	# Неизвестные/пустые события игнорируются.
	var before_events := arena.event_count()
	_check(arena.play_event({}).is_empty(), "arena: empty event ignored")
	_check(arena.play_event({"type": "no_such_event"}).is_empty(), "arena: unknown event ignored")
	_check(arena.event_count() == before_events, "arena: ignored events do not change event count")

	# sync_state обновляет HP, не сбрасывая эффекты.
	arena.play_event({"type": "battle_started", "floor": 3})
	arena.advance(0.2)
	var effects_before := arena.effect_count()
	arena.sync_state(
		[
			{"id": "h001", "name": "Рейн", "class": "Воин", "rarity": "R", "hp": 10, "max_hp": 40, "alive": true},
			{"id": "h002", "name": "Лира", "class": "Лучник", "rarity": "R", "hp": 23, "max_hp": 30, "alive": true},
			{"id": "h003", "name": "Элвин", "class": "Маг", "rarity": "SR", "hp": 0, "max_hp": 24, "alive": false},
		],
		[
			{"id": "e0", "name": "Пещерный зверь", "hp": 9, "max_hp": 30, "alive": true},
			{"id": "e1", "name": "Теневой охотник", "hp": 24, "max_hp": 24, "alive": true},
			{"id": "e2", "name": "Страж руин", "hp": 0, "max_hp": 18, "alive": false},
		]
	)
	_check(int(((arena.get_units()["heroes"] as Array)[0] as Dictionary).get("hp", -1)) == 10, "arena: sync_state updates hero hp")
	_check(int(((arena.get_units()["heroes"] as Array)[2] as Dictionary).get("max_hp", -1)) == 24, "arena: sync_state keeps max_hp")
	_check(arena.effect_count() >= effects_before, "arena: sync_state does not clear effects")
	arena.advance(0.1)
	_check(float(((arena.get_units()["heroes"] as Array)[0] as Dictionary).get("display_hp", 40.0)) > 10.0, "arena: sync_state drains display hp gradually")

	# Результат боя: постоянный баннер (с фактически пройденным этажом),
	# переживает advance и тот же состав; постоянный баннер — не анимация.
	arena.show_result(true)
	effects = arena.get_effects()
	var result_banner := _find_effect(effects, "banner")
	_check(not result_banner.is_empty() and String(result_banner.get("text", "")) == "ПОБЕДА" and bool(result_banner.get("persistent", false)), "arena: victory banner persistent")
	_check(String(result_banner.get("subtitle", "")) == "Этаж 3 пройден", "arena: victory subtitle uses own floor (got '%s')" % String(result_banner.get("subtitle", "")))
	_check(String(arena.get_units()["status"]) == "victory", "arena: status victory")
	arena.advance(10.0)
	_check(not _find_effect(arena.get_effects(), "banner").is_empty(), "arena: persistent banner survives advance")
	_check(not arena.is_animating(), "arena: persistent banner is not an animation")
	arena.set_roster(roster["heroes"], roster["enemies"], 3)
	_check(not _find_effect(arena.get_effects(), "banner").is_empty(), "arena: same roster keeps result banner")
	arena.show_result(true, 5)
	result_banner = _find_effect(arena.get_effects(), "banner")
	_check(String(result_banner.get("subtitle", "")) == "Этаж 5 пройден", "arena: completed_floor override for victory subtitle")
	arena.show_result(false)
	result_banner = _find_effect(arena.get_effects(), "banner")
	_check(String(result_banner.get("text", "")) == "ПОРАЖЕНИЕ" and String(result_banner.get("subtitle", "")) == "Отряд отступает" and String(arena.get_units()["status"]) == "defeat", "arena: defeat replaces victory banner")
	# Смена состава сбрасывает эффекты (новый бой / выход из боя).
	arena.set_roster(roster["heroes"], [], 3)
	_check(arena.effect_count() == 0, "arena: roster change clears effects")
	_check((arena.get_units()["enemies"] as Array).is_empty(), "arena: idle roster without enemies")
	arena.reset()
	_check((arena.get_units()["heroes"] as Array).is_empty(), "arena: reset clears units")
	arena.queue_free()

# --- 4b. Одинаковые имена врагов: привязка по id -----------------------------

func _test_duplicate_enemy_names() -> void:
	var arena := _make_arena()
	var heroes: Array = [
		{"id": "h001", "name": "Рейн", "class": "Воин", "rarity": "R", "hp": 40, "max_hp": 40},
		{"id": "h002", "name": "Лира", "class": "Лучник", "rarity": "R", "hp": 30, "max_hp": 30},
	]
	# Как на этаже 3+: e0 и e2 — один и тот же «Пещерный зверь».
	var enemies: Array = [
		{"id": "e0", "name": "Пещерный зверь", "hp": 30, "max_hp": 30},
		{"id": "e1", "name": "Теневой охотник", "hp": 24, "max_hp": 24},
		{"id": "e2", "name": "Пещерный зверь", "hp": 30, "max_hp": 30},
	]
	arena.set_roster(heroes, enemies, 3)
	# Удар по e2 (по target_id), затем enemy_defeated с target_id e2.
	var summary := arena.play_event({"type": "hero_attack", "actor": "Рейн", "target": "Пещерный зверь", "target_id": "e2", "damage": 30, "target_hp": 0})
	_check(int(summary.get("target_index", -1)) == 2, "dupes: hero_attack targets e2 by id")
	summary = arena.play_event({"type": "enemy_defeated", "target": "Пещерный зверь", "target_id": "e2"})
	_check(int(summary.get("target_index", -1)) == 2, "dupes: enemy_defeated marks e2 by id")
	var units := arena.get_units()
	var e0: Dictionary = (units["enemies"] as Array)[0]
	var e2: Dictionary = (units["enemies"] as Array)[2]
	_check(bool(e0.get("alive", false)) and int(e0.get("hp", -1)) == 30, "dupes: e0 stays alive with full hp")
	_check(not bool(e2.get("alive", true)) and float(e2.get("defeat_t", 0.0)) > 0.0, "dupes: e2 is defeated with animation timer")
	arena.advance(2.0)
	units = arena.get_units()
	_check(bool((units["enemies"] as Array)[0].get("alive", false)) and not bool((units["enemies"] as Array)[2].get("alive", true)), "dupes: after advance e0 alive, e2 dead")
	# Атака врага e2 (по actor_id) бьёт именно по e2, а не по e0.
	summary = arena.play_event({"type": "enemy_attack", "actor": "Пещерный зверь", "actor_id": "e2", "target": "Лира", "target_id": "h002", "damage": 5, "target_hp": 25})
	_check(int(summary.get("actor_index", -1)) == 2, "dupes: enemy_attack maps actor by actor_id")
	_check(int(((arena.get_units()["heroes"] as Array)[1] as Dictionary).get("hp", -1)) == 25, "dupes: enemy_attack updates hero hp")
	_check(not bool(((arena.get_units()["enemies"] as Array)[2] as Dictionary).get("alive", true)), "dupes: dead e2 stays dead after its attack event")
	# Состояние на e2 (по target_id) — эффект на e2, не на e0.
	summary = arena.play_event({"type": "condition_applied", "condition_id": "condition_helped", "condition_name": "Наведённая цель", "target": "Пещерный зверь", "target_id": "e2"})
	_check(int(summary.get("enemy_index", -1)) == 2 and int(summary.get("hero_index", -2)) == -1, "dupes: condition maps enemy by target_id")
	# Без id — прежний fallback по имени (первый живой).
	summary = arena.play_event({"type": "enemy_attack", "actor": "Пещерный зверь", "target": "Рейн", "damage": 3, "target_hp": 37})
	_check(int(summary.get("actor_index", -1)) == 0, "dupes: fallback by name picks first live (e0)")
	# sync_state не ломает соответствие id: e2 остаётся мёртвым, e0 жив.
	arena.sync_state(heroes, [
		{"id": "e0", "name": "Пещерный зверь", "hp": 30, "max_hp": 30, "alive": true},
		{"id": "e1", "name": "Теневой охотник", "hp": 24, "max_hp": 24, "alive": true},
		{"id": "e2", "name": "Пещерный зверь", "hp": 0, "max_hp": 30, "alive": false},
	])
	units = arena.get_units()
	_check(bool((units["enemies"] as Array)[0].get("alive", false)) and not bool((units["enemies"] as Array)[2].get("alive", true)), "dupes: sync_state keeps per-id alive state")
	arena.queue_free()

# --- 4c. BattleManager: id в событиях врагов --------------------------------

func _test_battle_manager_event_ids() -> void:
	var battle := BattleManager.new(7)
	var party: Array[Dictionary] = []
	for i in range(5):
		party.append({"id": "h%03d" % (i + 1), "name": "Боец %d" % (i + 1), "attack": 60, "defense": 10, "hp": 500, "max_hp": 500})
	battle.setup(party, 3, {}, {})
	var events: Array = []
	battle.battle_event.connect(func(event: Dictionary) -> void: events.append(event))
	battle.start()
	var guard := 0
	while not battle.finished and guard < 100:
		battle.advance(0.9)
		guard += 1
	_check(battle.finished, "manager ids: floor 3 battle finishes")
	_check(battle.enemies.size() == 4, "manager ids: floor 3 has 4 enemies (got %d)" % battle.enemies.size())
	var defeated_ids: Dictionary = {}
	var defeated_names: Dictionary = {}
	var enemy_attacks := 0
	var attacks_with_actor_id := 0
	var attacks_with_target_id := 0
	for event in events:
		if typeof(event) != TYPE_DICTIONARY:
			continue
		var event_type := String(event.get("type", ""))
		if event_type == "enemy_defeated":
			defeated_ids[String(event.get("target_id", ""))] = true
			defeated_names[String(event.get("target", ""))] = true
		elif event_type == "enemy_attack":
			enemy_attacks += 1
			if not String(event.get("actor_id", "")).is_empty():
				attacks_with_actor_id += 1
			if not String(event.get("target_id", "")).is_empty():
				attacks_with_target_id += 1
	_check(defeated_ids.size() == 4 and defeated_ids.has("e0") and defeated_ids.has("e1") and defeated_ids.has("e2") and defeated_ids.has("e3"), "manager ids: enemy_defeated carry unique target_id (got %s)" % str(defeated_ids.keys()))
	_check(defeated_names.size() < 4, "manager ids: floor 3 has duplicate enemy names (%d unique names)" % defeated_names.size())
	_check(enemy_attacks > 0, "manager ids: enemy_attack events observed (%d)" % enemy_attacks)
	_check(attacks_with_actor_id == enemy_attacks and attacks_with_target_id == enemy_attacks, "manager ids: every enemy_attack carries actor_id and target_id")

# --- 5. Детерминизм и устойчивость ------------------------------------------

func _test_arena_determinism_and_robustness() -> void:
	# Невалидные данные не ломают арену.
	var arena := _make_arena()
	arena.set_roster([null, 5, "bad", {"name": "  "}], ["bad", {}], -5)
	var units := arena.get_units()
	_check((units["heroes"] as Array).size() == 1 and (units["enemies"] as Array).size() == 1, "robust: malformed entries skipped/defaulted")
	_check(int(units["floor"]) == 1, "robust: floor clamped to >= 1")
	var lone_hero: Dictionary = (units["heroes"] as Array)[0]
	_check(String(lone_hero.get("name", "")) == "Герой" and int(lone_hero.get("max_hp", 0)) >= 1, "robust: fallback name and hp")
	arena.reset()
	arena.set_roster(
		[{"id": "h001", "name": "Рейн", "class": "Воин", "rarity": "R", "hp": 999, "max_hp": 40, "alive": true}],
		[{"id": "e0", "name": "Босс", "hp": 0, "max_hp": 20, "alive": true}],
		0
	)
	units = arena.get_units()
	_check(int(((units["heroes"] as Array)[0] as Dictionary).get("hp", -1)) == 40, "robust: hp clamped to max_hp")
	_check(not bool(((units["enemies"] as Array)[0] as Dictionary).get("alive", true)), "robust: hp 0 unit is not alive")
	arena.advance(0.0)
	arena.advance(-1.0)
	# NaN/INF не отравляют состояние арены.
	var before_nan := str(arena.get_units()) + "|" + str(arena.get_effects())
	arena.advance(NAN)
	arena.advance(INF)
	arena.advance(-INF)
	_check(str(arena.get_units()) + "|" + str(arena.get_effects()) == before_nan, "robust: NaN/INF delta ignored")
	_check(arena.play_event({"type": "hero_attack", "actor": "Нет такого", "target": "Нет такого", "damage": 5, "target_hp": 0}).get("actor_index", -2) == -1, "robust: unknown actor maps to -1")
	_check(arena.play_event({"type": "hero_attack", "actor": 42, "target": null, "damage": "x"}).has("effect"), "robust: malformed fields do not crash")
	# max_hp null/невалидный — fallback на hp, а не потеря HP.
	arena.set_roster([{"id": "h001", "name": "Рейн", "hp": 40, "max_hp": null}], [], 1)
	var fallback_unit: Dictionary = (arena.get_units()["heroes"] as Array)[0]
	_check(int(fallback_unit.get("hp", -1)) == 40 and int(fallback_unit.get("max_hp", -1)) == 40, "robust: invalid max_hp falls back to hp (hp=%d max=%d)" % [int(fallback_unit.get("hp", -1)), int(fallback_unit.get("max_hp", -1))])
	# sync_state с тем же размером, но другим составом — игнорируется.
	arena.play_event({"type": "enemy_attack", "actor": "Противник", "target": "Рейн", "damage": 10, "target_hp": 30})
	var hp_before_sync := int(((arena.get_units()["heroes"] as Array)[0] as Dictionary).get("hp", -1))
	arena.sync_state([{"id": "h999", "name": "Чужой", "hp": 1, "max_hp": 99}], [])
	_check(int(((arena.get_units()["heroes"] as Array)[0] as Dictionary).get("hp", -1)) == hp_before_sync, "robust: sync_state ignores different roster with same size")
	_check(int((arena.get_units()["heroes"] as Array)[0].get("max_hp", -1)) == 40, "robust: sync_state does not apply alien max_hp")
	arena.queue_free()

	# Детерминизм: две арены с одинаковым сценарием идентичны по состоянию.
	var roster := _roster_fixture()
	var a := _make_arena()
	var b := _make_arena()
	a.set_roster(roster["heroes"], roster["enemies"], 2)
	b.set_roster(roster["heroes"], roster["enemies"], 2)
	var events: Array = [
		{"type": "battle_started", "floor": 2},
		{"type": "hero_attack", "actor": "Рейн", "target": "Пещерный зверь", "target_id": "e0", "damage": 10, "target_hp": 20},
		{"type": "enemy_attack", "actor": "Пещерный зверь", "target": "Рейн", "damage": 4, "target_hp": 36},
		{"type": "spell_cast", "spell_id": "spell_cinder_fan", "spell_name": "Веер искр", "category": "damage", "actor": "Элвин", "target": "Теневой охотник", "target_id": "e1", "damage": 8, "target_hp": 16, "area": false},
		{"type": "hero_attack", "actor": "Лира", "target": "Страж руин", "target_id": "e2", "damage": 18, "target_hp": 0},
		{"type": "enemy_defeated", "target": "Страж руин"},
	]
	for event in events:
		a.play_event(event)
		b.play_event(event)
		a.advance(0.17)
		b.advance(0.17)
	_check(str(a.get_units()) == str(b.get_units()), "determinism: identical units after same scenario")
	_check(str(a.get_effects()) == str(b.get_effects()), "determinism: identical effects after same scenario")
	_check(str(a.last_summary()) == str(b.last_summary()), "determinism: identical last summary")
	a.advance(5.0)
	b.advance(5.0)
	_check(str(a.get_units()) == str(b.get_units()) and str(a.get_effects()) == str(b.get_effects()), "determinism: identical after settling")
	a.queue_free()
	b.queue_free()

# --- 6. Границы слоёв и оригинальность --------------------------------------

func _test_layer_boundaries_and_originality() -> void:
	var arena_source := FileAccess.get_file_as_string("res://scripts/presentation/ui/battle_arena.gd")
	_check(not arena_source.is_empty(), "boundary: battle_arena.gd readable")
	for forbidden in [
		"GameSession", "save_manager", "battle_manager", "BattleManager", "SaveManager",
		"FileAccess", "DirAccess", "scripts/application/", "scripts/combat/", "scripts/infrastructure/",
		"scripts/core/", "res://tools/", "res://tests/", "HTTPRequest", "HTTPClient",
		"RandomNumberGenerator", "Time.", "OS.get_ticks", "randi(", "randf("
	]:
		_check(not arena_source.contains(forbidden), "boundary: battle_arena.gd has no game logic/IO/RNG (%s)" % forbidden)
	_check(arena_source.contains("AssetLibrary") and arena_source.contains("arena_background") and arena_source.contains("battle_hero_texture") and arena_source.contains("battle_enemy_texture"), "boundary: arena uses AssetLibrary textures")
	var view_source := FileAccess.get_file_as_string("res://scripts/presentation/ui/game_view.gd")
	for forbidden in ["GameSession", "save_manager", "battle_manager", "BattleManager", "SaveManager", "FileAccess", "DirAccess", "scripts/application/", "scripts/combat/", "scripts/infrastructure/"]:
		_check(not view_source.contains(forbidden), "boundary: game_view.gd still free of game logic (%s)" % forbidden)
	_check(view_source.contains("BattleArena") and view_source.contains("sync_arena_roster") and view_source.contains("sync_arena_state") and view_source.contains("play_arena_event") and view_source.contains("show_arena_result"), "boundary: GameView exposes arena delegation")
	var game_source := FileAccess.get_file_as_string("res://scripts/core/game.gd")
	_check(game_source.contains("sync_arena_roster") and game_source.contains("play_arena_event") and game_source.contains("show_arena_result") and game_source.contains("sync_arena_state"), "boundary: controller wires arena events/state")
	for forbidden in ["Button.new()", "Label.new()", "Control.new()", "PanelContainer.new()", "VBoxContainer.new()", "HBoxContainer.new()"]:
		_check(not game_source.contains(forbidden), "boundary: game.gd still builds no UI nodes (%s)" % forbidden)
	# Оригинальность: в исходниках арены/генератора нет отсылок к сторонним играм.
	var art_source := FileAccess.get_file_as_string("res://scripts/presentation/ui/procedural_art.gd")
	for forbidden_name in ["Guardian Tales", "GuardianTales", "Genshin", "Zelda", "Nintendo", "Final Fantasy", "Dragon Quest", "Pokemon", "Pokémon"]:
		_check(not arena_source.contains(forbidden_name) and not art_source.contains(forbidden_name), "originality: no third-party game reference (%s)" % forbidden_name)

# --- 7. Интеграция в UI -----------------------------------------------------

func _scene_root_add(node: Node) -> void:
	if _root_node == null:
		_root_node = Node.new()
		get_root().add_child(_root_node)
	_root_node.add_child(node)

## Легаси-сохранение (без solo_start): 5 героев, гильдия открыта. UI-проверки
## арены ожидают полный отряд из 5 спрайтов и прежние групповые бои.
func _write_legacy_save() -> bool:
	var heroes := HeroContentLoader.new().load_starting_party()
	var payload := {
		"version": 1,
		"schema_version": 2,
		"heroes": heroes,
		"floor": 1,
		"gold": 100
	}
	var file := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify(payload))
	file.close()
	return true

func _spawn_game(viewport_size: Vector2i) -> Dictionary:
	_write_legacy_save()
	var viewport := SubViewport.new()
	viewport.size = viewport_size
	_scene_root_add(viewport)
	var scene: PackedScene = load("res://scenes/main.tscn")
	var game = scene.instantiate()
	game.save_manager.save_path = SAVE_PATH
	game.start_in_lobby = false
	# Этап N3a: сценарий без стартового обучения (см. test_tutorial_floor.gd).
	game.start_tutorial_on_new_game = false
	game.upgrade_legacy_save_on_start = false
	viewport.add_child(game)
	return {"viewport": viewport, "game": game}

func _test_ui_integration_wide() -> void:
	var spawned := _spawn_game(Vector2i(1280, 720))
	var viewport: SubViewport = spawned["viewport"]
	var game = spawned["game"]
	await process_frame
	await process_frame
	var label := "1280x720"
	var view = game.view
	var arena = view.battle_arena
	_check(arena != null, "%s: battle arena node built" % label)
	if arena == null:
		viewport.queue_free()
		await process_frame
		return
	_check(arena.get_parent() != null and view.center_scroll.is_ancestor_of(arena), "%s: arena lives inside battle panel" % label)
	_check(int(arena.custom_minimum_size.y) == 160, "%s: wide arena height 160" % label)
	_check(view.enemy_scroll != null and int(view.enemy_scroll.custom_minimum_size.y) == 136 and view.enemy_scroll.is_ancestor_of(game.enemy_container), "%s: wide enemy list height 136 in scroll" % label)
	_check(arena.size.x > 400.0 and arena.size.y >= 159.0, "%s: arena laid out (%.1f x %.1f)" % [label, arena.size.x, arena.size.y])
	_check(is_same(arena.assets, view.assets), "%s: arena shares AssetLibrary with view" % label)
	var bg_tex: Texture2D = arena.assets.arena_background()
	_check(bg_tex != null and bg_tex.get_size() == Vector2(720, 240), "%s: arena background texture available" % label)
	_check((arena.get_units()["heroes"] as Array).size() == 4 and (arena.get_units()["enemies"] as Array).size() == 0, "%s: idle arena previews the party (4 heroes, limit 4)" % label)
	_check(str(arena.get_units()["status"]) == "idle", "%s: idle status" % label)
	var preview_ok := true
	for unit in (arena.get_units()["heroes"] as Array):
		if not bool((unit as Dictionary).get("has_sprite", false)) or not bool((unit as Dictionary).get("alive", false)):
			preview_ok = false
	_check(preview_ok, "%s: idle party units have sprites and are alive" % label)
	# Центральная панель по-прежнему помещается без прокрутки, лог растягивается.
	_check(view.center_scroll.get_v_scroll_bar().max_value <= view.center_scroll.size.y + 1.0, "%s: battle panel fits without scroll with arena" % label)
	_check(view.log_box.size.y > 96.0, "%s: battle log expands with arena" % label)
	_check(game.enemy_container.get_child_count() == 1 and game.enemy_container.get_child(0) is Label, "%s: empty enemies placeholder preserved" % label)
	# Ручное событие через представление (контракт делегирования).
	var manual: Dictionary = view.play_arena_event({"type": "battle_started", "floor": 4})
	_check(String(manual.get("effect", "")) == "banner" and String(arena.get_units()["status"]) == "battle", "%s: view delegates arena events" % label)
	view.sync_arena_roster([], [], 4)
	_check(arena.effect_count() == 0, "%s: view delegates arena roster sync" % label)
	# Возврат к реальному бою: кнопка «Начать бой» + детерминированный seed.
	await process_frame
	game.battle_seed = 1
	game.start_button.pressed.emit()
	await process_frame
	_check(game.battle_running and game.battle != null, "%s: battle started" % label)
	var units: Dictionary = arena.get_units()
	_check((units["heroes"] as Array).size() == game.battle.party.size(), "%s: arena shows battle party (%d)" % [label, (units["heroes"] as Array).size()])
	_check((units["enemies"] as Array).size() == game.battle.enemies.size() and (units["enemies"] as Array).size() >= 1, "%s: arena shows battle enemies (%d)" % [label, (units["enemies"] as Array).size()])
	_check(String(units["status"]) == "battle", "%s: arena status battle" % label)
	var banner := _find_effect(arena.get_effects(), "banner")
	_check(String(banner.get("text", "")) == "ЭТАЖ %d" % game.floor_number, "%s: battle_started banner shown" % label)
	# Пауза и скорость боя синхронизируются с визуальными таймерами арены.
	game.pause_button.pressed.emit()
	_check(game.battle.paused and arena.paused, "%s: pause reaches arena" % label)
	game.pause_button.pressed.emit()
	_check(not game.battle.paused and not arena.paused, "%s: resume reaches arena" % label)
	game.speed_button.pressed.emit()
	_check(is_equal_approx(float(arena.time_scale), 2.0), "%s: battle speed reaches arena (%.1f)" % [label, float(arena.time_scale)])
	game.speed_button.pressed.emit()
	_check(is_equal_approx(float(arena.time_scale), 1.0), "%s: battle speed back to x1" % label)
	var events_before: int = int(arena.event_count())
	var heroes_hp_before: Array = []
	for unit in (arena.get_units()["heroes"] as Array):
		heroes_hp_before.append(int((unit as Dictionary).get("hp", -1)))
	game.battle.advance(0.9)
	_check(arena.event_count() > events_before, "%s: battle events reach arena (%d -> %d)" % [label, events_before, arena.event_count()])
	# Арена синхронизирует HP всего отряда с боевой копией; хотя бы один герой
	# реально потерял HP за первый раунд (seed 1).
	var expected_heroes: Array = game._arena_heroes(game.battle.party)
	var hp_all_match := true
	var hp_damage_seen := false
	for i in range(expected_heroes.size()):
		var expected_hp := int((expected_heroes[i] as Dictionary).get("hp", -1))
		var state: Dictionary = (arena.get_units()["heroes"] as Array)[i]
		if int(state.get("hp", -1)) != expected_hp:
			hp_all_match = false
		if i < heroes_hp_before.size() and expected_hp < int(heroes_hp_before[i]):
			hp_damage_seen = true
	_check(hp_all_match, "%s: arena hp of every hero matches battle party" % label)
	_check(hp_damage_seen, "%s: at least one hero lost hp during first round (seed 1)" % label)
	# Доводим бой до конца тем же детерминированным seed, что и test_game_flow.
	var floor_before_finish := int(game.floor_number)
	var guard := 0
	while not game.battle.finished and guard < 200:
		game.battle.advance(0.9)
		guard += 1
	_check(game.battle.finished and not game.battle_running, "%s: battle finished" % label)
	units = arena.get_units()
	_check(String(units["status"]) == "victory", "%s: arena status victory after win" % label)
	# Финальный кадр удерживается: враги (поверженные) и эффекты последнего
	# удара остаются под баннером победы до следующего действия игрока.
	_check((units["enemies"] as Array).size() == game.battle.enemies.size() and (units["enemies"] as Array).size() >= 1, "%s: final battle roster held after win" % label)
	var dead_enemies := 0
	for enemy_unit in (units["enemies"] as Array):
		if not bool((enemy_unit as Dictionary).get("alive", true)):
			dead_enemies += 1
	_check(dead_enemies == (units["enemies"] as Array).size(), "%s: all enemies shown defeated in final frame" % label)
	var final_effects: Array = arena.get_effects()
	var had_last_hit_fx := not _find_effect(final_effects, "floater").is_empty() or not _find_effect(final_effects, "slash").is_empty()
	_check(had_last_hit_fx, "%s: last hit effects kept on final frame" % label)
	var result_banner := _find_effect(final_effects, "banner")
	_check(String(result_banner.get("text", "")) == "ПОБЕДА" and bool(result_banner.get("persistent", false)), "%s: persistent victory banner shown" % label)
	_check(String(result_banner.get("subtitle", "")) == "Этаж %d пройден" % floor_before_finish, "%s: banner names completed floor, not next (got '%s')" % [label, String(result_banner.get("subtitle", ""))])
	_check(int(game.floor_number) == floor_before_finish + 1, "%s: session advanced to next floor" % label)
	arena.advance(10.0)
	_check(not arena.is_animating(), "%s: transient animation settled under persistent banner" % label)
	_check(not _find_effect(arena.get_effects(), "banner").is_empty(), "%s: victory banner persists" % label)
	_check((arena.get_units()["enemies"] as Array).size() >= 1, "%s: result frame still held after settle" % label)
	# Следующее действие игрока (сохранение) снимает удержание и возвращает
	# предпросмотр отряда.
	game.save_button.pressed.emit()
	await process_frame
	units = arena.get_units()
	_check((units["enemies"] as Array).is_empty() and (units["heroes"] as Array).size() == 4, "%s: idle preview restored on next action" % label)
	_check(arena.effect_count() == 0, "%s: result banner cleared on next action" % label)
	viewport.queue_free()
	await process_frame
	await process_frame

func _test_ui_integration_six_enemies_fit() -> void:
	var spawned := _spawn_game(Vector2i(1280, 720))
	var viewport: SubViewport = spawned["viewport"]
	var game = spawned["game"]
	await process_frame
	await process_frame
	var label := "1280x720 6 enemies"
	var view = game.view
	var arena = view.battle_arena
	_check(view.enemy_scroll != null and view.enemy_scroll.is_ancestor_of(game.enemy_container), "%s: enemy list wrapped in scroll" % label)
	# Новые правила: enemy_count_max = 5, поэтому реальный групповой этаж 9
	# ограничен пятью врагами (3 + 9/3 = 6 обрезается до 5).
	_check(int(game.battle_rules.get("enemy_count_max", 0)) == 5, "%s: real rules cap enemy_count_max at 5" % label)
	var capped_battle := BattleManager.new(1)
	var capped_party: Array[Dictionary] = []
	for hero in game.heroes:
		capped_party.append(hero.duplicate(true))
	capped_battle.setup(capped_party, 9, game.battle_rules, {})
	_check(capped_battle.enemies.size() == 5, "%s: real rules give 5 enemies on floor 9 (got %d)" % [label, capped_battle.enemies.size()])
	# Раскладка арены по-прежнему проверяется на шести врагах (как если бы
	# лимит контента был выше): временно поднимаем cap в копии правил боя.
	game.battle_rules = game.battle_rules.duplicate(true)
	game.battle_rules["enemy_count_max"] = 6
	# Этаж 9: 3 + 9/3 = 6 врагов (имена дублируются: e0/e3, e1/e4, e2/e5).
	game.floor_number = 9
	game.battle_seed = 1
	game.start_button.pressed.emit()
	await process_frame
	_check(game.battle_running and game.battle != null and game.battle.enemies.size() == 6, "%s: floor 9 has 6 enemies (%d)" % [label, 0 if game.battle == null else game.battle.enemies.size()])
	_check(game.enemy_container.get_child_count() == 6, "%s: six enemy rows rendered" % label)
	_check((arena.get_units()["enemies"] as Array).size() == 6, "%s: arena has six enemy units" % label)
	_check(view.enemy_scroll.get_v_scroll_bar().max_value > view.enemy_scroll.size.y, "%s: enemy list scrolls internally (%.1f > %.1f)" % [label, view.enemy_scroll.get_v_scroll_bar().max_value, view.enemy_scroll.size.y])
	_check(view.center_scroll.get_v_scroll_bar().max_value <= view.center_scroll.size.y + 1.0, "%s: battle panel fits without page scroll (%.1f vs %.1f)" % [label, view.center_scroll.get_v_scroll_bar().max_value, view.center_scroll.size.y])
	_check(view.log_box.size.y > 96.0, "%s: battle log expands with six enemies (%0.1f)" % [label, view.log_box.size.y])
	game.battle.advance(0.9)
	await process_frame
	_check(view.center_scroll.get_v_scroll_bar().max_value <= view.center_scroll.size.y + 1.0, "%s: still fits after first round" % label)
	viewport.queue_free()
	await process_frame
	await process_frame

func _test_ui_integration_compact() -> void:
	var spawned := _spawn_game(Vector2i(800, 450))
	var viewport: SubViewport = spawned["viewport"]
	var game = spawned["game"]
	await process_frame
	await process_frame
	var label := "800x450"
	var view = game.view
	var arena = view.battle_arena
	_check(game.layout_mode() == "compact", "%s: compact layout" % label)
	_check(arena != null, "%s: arena built in compact" % label)
	if arena == null:
		viewport.queue_free()
		await process_frame
		return
	_check(int(arena.custom_minimum_size.y) == 132, "%s: compact arena height 132" % label)
	_check(view.enemy_scroll != null and int(view.enemy_scroll.custom_minimum_size.y) == 120, "%s: compact enemy list height 120" % label)
	_check(arena.size.x > 500.0 and arena.size.y >= 131.0, "%s: compact arena laid out (%.1f x %.1f)" % [label, arena.size.x, arena.size.y])
	_check(view.center_panel.visible and view.center_panel.global_position.y + view.center_panel.size.y <= 450 - 10 + 1, "%s: battle panel inside bottom margin" % label)
	_check(view.log_box.size.y >= 60.0, "%s: battle log usable height" % label)
	_check((arena.get_units()["heroes"] as Array).size() == 4, "%s: compact arena shows party preview" % label)
	var slot: Dictionary = arena.unit_slot("heroes", 0)
	_check(not slot.is_empty() and (slot["position"] as Vector2).x > 0.0 and (slot["position"] as Vector2).x < arena.size.x, "%s: compact hero slot inside arena" % label)
	_check(arena.sprite_height() >= 54.0 and arena.sprite_height() <= 98.0, "%s: compact sprite height in range (%.1f)" % [label, arena.sprite_height()])
	# Смена вкладок не ломает арену.
	view.set_compact_tab("party")
	await process_frame
	view.set_compact_tab("battle")
	await process_frame
	_check(arena.is_inside_tree() and view.center_panel.visible, "%s: arena survives tab switches" % label)
	viewport.queue_free()
	await process_frame
	await process_frame

# --- Вспомогательные проверки ------------------------------------------------

func _distinct_colors(image: Image) -> int:
	var seen: Dictionary = {}
	var step := 1 if image.get_width() * image.get_height() <= 4096 else 3
	var w := image.get_width()
	var h := image.get_height()
	var y := 0
	while y < h:
		var x := 0
		while x < w:
			seen[image.get_pixel(x, y).to_rgba32()] = true
			x += step
		y += step
	return seen.size()

func _opaque_pixels(image: Image) -> int:
	var count := 0
	for y in range(image.get_height()):
		for x in range(image.get_width()):
			if image.get_pixel(x, y).a > 0.5:
				count += 1
	return count

## Сравнение боевых спрайтов с прозрачным фоном: импорт PNG в Godot может
## корректировать RGB у почти прозрачных пикселей (`fix_alpha_border`),
## поэтому alpha сравнивается всегда, а RGB — при alpha >= 0.1 (визуально
## значимые пиксели); полностью прозрачные пиксели равны.
func _battle_images_equal(a: Image, b: Image) -> bool:
	if a == null or b == null or a.get_size() != b.get_size():
		return false
	for y in range(a.get_height()):
		for x in range(a.get_width()):
			var ca := a.get_pixel(x, y)
			var cb := b.get_pixel(x, y)
			if absf(ca.a - cb.a) > 0.0001:
				return false
			if ca.a >= 0.1 and (ca.r != cb.r or ca.g != cb.g or ca.b != cb.b):
				return false
	return true

func _sha256_bytes(bytes: PackedByteArray) -> String:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(bytes)
	return ctx.finish().hex_encode()
