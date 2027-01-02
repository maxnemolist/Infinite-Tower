extends SceneTree
## Детерминированный генератор оригинальных пиксельных ресурсов мира (этап 2A):
## тайлсет 16 px и спрайты окружения лагеря «Приют Подножия» (docs/WORLD_EXPLORATION.md).
## Только процедурная графика проекта — сторонние ассеты не используются.
##
## Запись (по умолчанию):
##   Godot_v4.8-stable_win64.exe --headless --path . --script res://tools/build_world_assets.gd
## Проверка без записи (exit 0 — все файлы совпадают с бейкером, exit 1 — есть отличия/пропуски):
##   Godot_v4.8-stable_win64.exe --headless --path . --script res://tools/build_world_assets.gd -- --check
##
## Выходы (content/environments/env_camp_foothold/):
##   tileset.png — 8×2 тайлов 16×16 (128×32): grass, grass_flower, path, dirt,
##                 stone, stone_dark, water, water_deep, dark_grass, sand,
##                 wood, brick, moss_stone, leaves, path_dark, flowers
##   sprites/{tree,rock,fence,campfire,tent,gate,notice_board,signpost,chest,npc_gatekeeper}.png
##   этап 7a (пространственный хаб): sprites/{summon_circle,tavern,merchant,kitchen,
##                 forge,workshop,infirmary,lamp_post,flag_pole}.png — всего 19 спрайтов лагеря
##   окружение Башни (env_tower_floor_001: тайлсет 8×4 + 21 спрайт) и 3 спрайта существ
##   (content/creatures/*/sprites/idle.png); итог `-- --check` — 45 файлов.

const ENV_DIR := "res://content/environments/env_camp_foothold"
const TOWER_ENV_DIR := "res://content/environments/env_tower_floor_001"
const TILE_SIZE := 16
const ATLAS_COLUMNS := 8
const ATLAS_ROWS := 2
const TOWER_ATLAS_COLUMNS := 8
const TOWER_ATLAS_ROWS := 4
const GENERATOR_ID := "tools/build_world_assets.gd"

const TILE_IDS := [
	"grass", "grass_flower", "path", "dirt", "stone", "stone_dark", "water", "water_deep",
	"dark_grass", "sand", "wood", "brick", "moss_stone", "leaves", "path_dark", "flowers",
]

# Палитра окружения (синхронизирована с content/environments/env_camp_foothold.json).
const C_OUTLINE := Color("17211c")
const C_GRASS := Color("3f7d3f")
const C_GRASS_DARK := Color("2f5e3a")
const C_GRASS_LIGHT := Color("63a455")
const C_FLOWER_Y := Color("f2d24a")
const C_FLOWER_W := Color("f4f1e2")
const C_PATH := Color("a57d4e")
const C_PATH_DARK := Color("8a6338")
const C_PATH_LIGHT := Color("c39a66")
const C_DIRT := Color("7a5a3a")
const C_DIRT_DARK := Color("5e432b")
const C_STONE := Color("8e96a0")
const C_STONE_DARK := Color("4c525e")
const C_STONE_SHADE := Color("6a727e")
const C_WATER := Color("2f6fb0")
const C_WATER_DEEP := Color("1f4a86")
const C_WATER_LIGHT := Color("8fc7ea")
const C_SAND := Color("d6c288")
const C_WOOD := Color("8a5c34")
const C_WOOD_DARK := Color("5a3c26")
const C_WOOD_LIGHT := Color("b07a46")
const C_BRICK := Color("7b4a3a")
const C_MOSS := Color("4f8a4a")
const C_LEAF := Color("2b6a3a")
const C_LEAF_LIGHT := Color("4f9a52")
const C_LEAF_DARK := Color("1c3f26")
const C_CANVAS := Color("e8dcc0")
const C_CANVAS_SHADE := Color("b9ab8a")
const C_TENT_RED := Color("b8483a")
const C_FLAME_OUT := Color("e8651f")
const C_FLAME_MID := Color("f7a02c")
const C_FLAME_CORE := Color("ffe27a")
const C_GATE_STONE := Color("3a3f52")
const C_GATE_DARK := Color("232736")
const C_GATE_VOID := Color("11141f")
const C_RUNE := Color("6fe3e8")
const C_GOLD := Color("f0bf4a")
const C_CLOAK := Color("3a5a8a")
const C_CLOAK_DARK := Color("263c61")
const C_SKIN := Color("d8a878")
const C_PAPER := Color("f2ecd8")

func _init() -> void:
	var check_only := false
	for arg in OS.get_cmdline_user_args():
		if String(arg) == "--check":
			check_only = true
	var outputs := _build_outputs()
	if outputs.is_empty():
		printerr("World assets build failed: no outputs generated")
		quit(1)
		return
	if check_only:
		quit(_run_check(outputs))
		return
	var write_code := _write_outputs(outputs)
	if write_code != 0:
		quit(write_code)
		return
	var check_code := _run_check(outputs)
	if check_code == 0:
		print("World assets saved: %d files (%s)" % [outputs.size(), GENERATOR_ID])
	quit(check_code)

func _build_outputs() -> Dictionary:
	var outputs := {}
	outputs[ENV_DIR + "/tileset.png"] = _tileset_image().save_png_to_buffer()
	var sprite_builders := {
		"tree": _sprite_tree,
		"rock": _sprite_rock,
		"fence": _sprite_fence,
		"campfire": _sprite_campfire,
		"tent": _sprite_tent,
		"gate": _sprite_gate,
		"notice_board": _sprite_notice_board,
		"signpost": _sprite_signpost,
		"chest": _sprite_chest,
		"npc_gatekeeper": _sprite_gatekeeper,
		# Этап 7a: пространственный хаб «Приют Подножия» — здания/точки хаба и декор.
		"summon_circle": _sprite_summon_circle,
		"tavern": _sprite_tavern,
		"merchant": _sprite_merchant,
		"kitchen": _sprite_kitchen,
		"forge": _sprite_forge,
		"workshop": _sprite_workshop,
		"infirmary": _sprite_infirmary,
		"lamp_post": _sprite_lamp_post,
		"flag_pole": _sprite_flag_pole,
	}
	for key in sprite_builders.keys():
		var builder: Callable = sprite_builders[key]
		var image: Image = builder.call()
		outputs["%s/sprites/%s.png" % [ENV_DIR, String(key)]] = image.save_png_to_buffer()
	# Этап 2B: окружение Башни Завоевателей (этаж 1) и спрайты существ.
	outputs[TOWER_ENV_DIR + "/tileset.png"] = _tower_tileset_image().save_png_to_buffer()
	var tower_builders := {
		"arch": _tower_sprite_arch,
		"banner": _tower_sprite_banner,
		"torch": _tower_sprite_torch,
		"star_circle": _tower_sprite_star_circle,
		"waterfall": _tower_sprite_waterfall,
		"gear_mechanism": _tower_sprite_gear_mechanism,
		"lever": _tower_sprite_lever,
		"closed_door": _tower_sprite_closed_door,
		"chest": _tower_sprite_chest,
		"save_crystal": _tower_sprite_save_crystal,
		"blue_crystal": _tower_sprite_blue_crystal,
		"spike_trap": _tower_sprite_spike_trap,
		"secret_wall": _tower_sprite_secret_wall,
		"guardian_seal": _tower_sprite_guardian_seal,
		"statue_keeper": _tower_sprite_statue_keeper,
		"archive_shelf": _tower_sprite_archive_shelf,
		"training_dummy": _tower_sprite_training_dummy,
		"camp_remains": _tower_sprite_camp_remains,
		"note_scroll": _tower_sprite_note_scroll,
		"rubble": _tower_sprite_rubble,
		"pillar": _tower_sprite_pillar,
	}
	for key in tower_builders.keys():
		var tower_builder: Callable = tower_builders[key]
		var tower_image: Image = tower_builder.call()
		outputs["%s/sprites/%s.png" % [TOWER_ENV_DIR, String(key)]] = tower_image.save_png_to_buffer()
	var creature_builders := {
		"ruin_sentinel": _creature_sentinel_sprite,
		"training_automaton": _creature_automaton_sprite,
		"ruin_keeper": _creature_keeper_sprite,
	}
	for key in creature_builders.keys():
		var creature_builder: Callable = creature_builders[key]
		var creature_image: Image = creature_builder.call()
		outputs["res://content/creatures/%s/sprites/idle.png" % String(key)] = creature_image.save_png_to_buffer()
	return outputs

func _write_outputs(outputs: Dictionary) -> int:
	for path in outputs.keys():
		var full := String(path)
		var dir_path := full.get_base_dir()
		var dir_error := DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir_path))
		if dir_error != OK and DirAccess.open(dir_path) == null:
			printerr("World assets: unable to create directory %s (error %d)" % [dir_path, dir_error])
			return 1
		var file := FileAccess.open(full, FileAccess.WRITE)
		if file == null:
			printerr("World assets: unable to write %s (error %d)" % [full, FileAccess.get_open_error()])
			return 1
		file.store_buffer(outputs[path] as PackedByteArray)
		file.close()
	return 0

func _run_check(outputs: Dictionary) -> int:
	var missing: Array[String] = []
	var mismatched: Array[String] = []
	for path in outputs.keys():
		var full := String(path)
		if not FileAccess.file_exists(full):
			missing.append(full)
			continue
		var expected: PackedByteArray = outputs[path] as PackedByteArray
		var actual := FileAccess.get_file_as_bytes(full)
		if actual != expected:
			mismatched.append(full)
	for entry in missing:
		printerr("World assets check: missing %s" % entry)
	for entry in mismatched:
		printerr("World assets check: outdated %s" % entry)
	if not missing.is_empty() or not mismatched.is_empty():
		printerr("World assets check FAILED: %d missing, %d outdated (run tools/build_world_assets.gd)" % [missing.size(), mismatched.size()])
		return 1
	print("World assets check passed: %d files (%s)" % [outputs.size(), GENERATOR_ID])
	return 0

# --- Примитивы -----------------------------------------------------------------

func _new_image(width: int, height: int) -> Image:
	var image := Image.create(width, height, false, Image.FORMAT_RGBA8)
	image.fill(Color(0, 0, 0, 0))
	return image

func _px(img: Image, x: int, y: int, color: Color) -> void:
	if x < 0 or y < 0 or x >= img.get_width() or y >= img.get_height():
		return
	img.set_pixel(x, y, color)

func _rect(img: Image, x: int, y: int, w: int, h: int, color: Color) -> void:
	for yy in range(y, y + h):
		for xx in range(x, x + w):
			_px(img, xx, yy, color)

func _line(img: Image, x0: int, y0: int, x1: int, y1: int, color: Color, thick: int = 1) -> void:
	var dx := absi(x1 - x0)
	var dy := -absi(y1 - y0)
	var sx := 1 if x0 < x1 else -1
	var sy := 1 if y0 < y1 else -1
	var err := dx + dy
	var cx := x0
	var cy := y0
	var guard := 0
	while guard < 4096:
		guard += 1
		for oy in range(thick):
			for ox in range(thick):
				_px(img, cx + ox, cy + oy, color)
		if cx == x1 and cy == y1:
			break
		var e2 := 2 * err
		if e2 >= dy:
			err += dy
			cx += sx
		if e2 <= dx:
			err += dx
			cy += sy

func _disc(img: Image, cx: int, cy: int, r: int, color: Color) -> void:
	for yy in range(cy - r, cy + r + 1):
		for xx in range(cx - r, cx + r + 1):
			var dx := xx - cx
			var dy := yy - cy
			if dx * dx + dy * dy <= r * r:
				_px(img, xx, yy, color)

func _hash(x: int, y: int, salt: int) -> int:
	var value := (x * 73856093) ^ (y * 19349663) ^ (salt * 83492791)
	value = (value ^ (value >> 13)) * 1274126177
	return absi(value ^ (value >> 16))

# --- Тайлсет ---------------------------------------------------------------------

func _tileset_image() -> Image:
	var image := _new_image(ATLAS_COLUMNS * TILE_SIZE, ATLAS_ROWS * TILE_SIZE)
	for index in range(TILE_IDS.size()):
		var col := index % ATLAS_COLUMNS
		var row := index / ATLAS_COLUMNS
		_draw_tile(image, col * TILE_SIZE, row * TILE_SIZE, String(TILE_IDS[index]))
	return image

func _speckle(img: Image, ox: int, oy: int, base: Color, accents: Array, salt: int, density: int = 5) -> void:
	_rect(img, ox, oy, TILE_SIZE, TILE_SIZE, base)
	for yy in range(TILE_SIZE):
		for xx in range(TILE_SIZE):
			if _hash(xx, yy, salt) % density == 0:
				var accent: Color = accents[_hash(xx, yy, salt + 7) % accents.size()]
				_px(img, ox + xx, oy + yy, accent)

func _draw_tile(img: Image, ox: int, oy: int, tile_id: String) -> void:
	match tile_id:
		"grass":
			_speckle(img, ox, oy, C_GRASS, [C_GRASS_DARK, C_GRASS_LIGHT], 1, 4)
		"grass_flower":
			_speckle(img, ox, oy, C_GRASS, [C_GRASS_DARK, C_GRASS_LIGHT], 2, 5)
			_px(img, ox + 4, oy + 5, C_FLOWER_W)
			_px(img, ox + 4, oy + 6, C_FLOWER_Y)
			_px(img, ox + 11, oy + 10, C_FLOWER_Y)
			_px(img, ox + 12, oy + 11, C_FLOWER_W)
		"flowers":
			_speckle(img, ox, oy, C_GRASS, [C_GRASS_DARK, C_GRASS_LIGHT], 9, 6)
			for i in range(3):
				var fx := 3 + i * 4
				var fy := 4 + (i * 5) % 9
				_px(img, ox + fx, oy + fy, C_FLOWER_Y if i % 2 == 0 else C_FLOWER_W)
				_px(img, ox + fx + 1, oy + fy, C_FLOWER_Y)
		"dark_grass":
			_speckle(img, ox, oy, C_GRASS_DARK, [Color("24492e"), Color("3c7446")], 3, 5)
		"path":
			_speckle(img, ox, oy, C_PATH, [C_PATH_DARK, C_PATH_LIGHT], 4, 5)
		"path_dark":
			_speckle(img, ox, oy, C_PATH_DARK, [Color("6e4d2a"), C_PATH], 14, 5)
		"dirt":
			_speckle(img, ox, oy, C_DIRT, [C_DIRT_DARK, Color("93704a")], 5, 5)
		"stone":
			_rect(img, ox, oy, TILE_SIZE, TILE_SIZE, C_STONE)
			for yy in range(TILE_SIZE):
				for xx in range(TILE_SIZE):
					if yy % 8 == 0 or (xx + (yy / 8) * 4) % 8 == 0:
						_px(img, ox + xx, oy + yy, C_STONE_SHADE)
					elif _hash(xx, yy, 6) % 7 == 0:
						_px(img, ox + xx, oy + yy, Color("a4acb6"))
		"stone_dark":
			_rect(img, ox, oy, TILE_SIZE, TILE_SIZE, C_STONE_DARK)
			for yy in range(TILE_SIZE):
				for xx in range(TILE_SIZE):
					if yy % 8 == 7 or (xx + (yy / 8) * 8) % 8 == 7:
						_px(img, ox + xx, oy + yy, C_GATE_DARK)
					elif _hash(xx, yy, 8) % 9 == 0:
						_px(img, ox + xx, oy + yy, C_STONE_SHADE)
		"moss_stone":
			_rect(img, ox, oy, TILE_SIZE, TILE_SIZE, C_STONE)
			for yy in range(TILE_SIZE):
				for xx in range(TILE_SIZE):
					if yy % 8 == 0 or (xx + (yy / 8) * 4) % 8 == 0:
						_px(img, ox + xx, oy + yy, C_STONE_SHADE)
					elif _hash(xx, yy, 12) % 5 == 0 and yy < 10:
						_px(img, ox + xx, oy + yy, C_MOSS)
		"water":
			_speckle(img, ox, oy, C_WATER, [Color("2a62a0"), Color("3a7ec4")], 10, 4)
			for xx in range(2, TILE_SIZE - 4, 2):
				_px(img, ox + xx, oy + 5, C_WATER_LIGHT)
				_px(img, ox + xx + 1, oy + 11, C_WATER_LIGHT)
		"water_deep":
			_speckle(img, ox, oy, C_WATER_DEEP, [Color("183c70"), C_WATER], 11, 4)
			for xx in range(3, TILE_SIZE - 3, 3):
				_px(img, ox + xx, oy + 8, C_WATER)
		"sand":
			_speckle(img, ox, oy, C_SAND, [Color("c2ad72"), Color("e8d7a2")], 7, 5)
		"wood":
			_rect(img, ox, oy, TILE_SIZE, TILE_SIZE, C_WOOD)
			for yy in range(0, TILE_SIZE, 4):
				_line(img, ox, oy + yy, ox + TILE_SIZE - 1, oy + yy, C_WOOD_DARK)
			for xx in range(3, TILE_SIZE, 6):
				_px(img, ox + xx, oy + 2, C_WOOD_LIGHT)
		"brick":
			_rect(img, ox, oy, TILE_SIZE, TILE_SIZE, C_BRICK)
			for yy in range(0, TILE_SIZE, 4):
				_line(img, ox, oy + yy, ox + TILE_SIZE - 1, oy + yy, C_WOOD_DARK)
				var shift := 0 if (yy / 4) % 2 == 0 else 4
				for xx in range(shift, TILE_SIZE, 8):
					_line(img, ox + xx, oy + yy, ox + xx, oy + yy + 3, C_WOOD_DARK)
		"leaves":
			_speckle(img, ox, oy, C_LEAF, [C_LEAF_LIGHT, C_LEAF_DARK], 13, 3)
		_:
			_rect(img, ox, oy, TILE_SIZE, TILE_SIZE, Color("ff00ff"))

# --- Спрайты окружения -------------------------------------------------------------

func _outlined_blob(img: Image, cx: int, cy: int, r: int, fill: Color, outline: Color, highlight: Color) -> void:
	_disc(img, cx, cy, r + 1, outline)
	_disc(img, cx, cy, r, fill)
	_disc(img, cx - r / 3, cy - r / 3, maxi(1, r / 3), highlight)

func _sprite_tree() -> Image:
	var img := _new_image(32, 48)
	_rect(img, 12, 30, 8, 18, C_OUTLINE)
	_rect(img, 13, 30, 6, 17, C_WOOD_DARK)
	_rect(img, 14, 31, 2, 15, C_WOOD)
	_outlined_blob(img, 16, 16, 13, C_LEAF, C_LEAF_DARK, C_LEAF_LIGHT)
	_outlined_blob(img, 8, 22, 7, C_LEAF, C_LEAF_DARK, C_LEAF_LIGHT)
	_outlined_blob(img, 24, 22, 7, C_LEAF, C_LEAF_DARK, C_LEAF_LIGHT)
	_outlined_blob(img, 16, 10, 9, C_LEAF, C_LEAF_DARK, C_LEAF_LIGHT)
	# Корни и тень у основания.
	_rect(img, 10, 45, 12, 2, Color(0.07, 0.12, 0.09, 0.55))
	_px(img, 11, 43, C_WOOD_DARK)
	_px(img, 20, 43, C_WOOD_DARK)
	return img

func _sprite_rock() -> Image:
	var img := _new_image(24, 16)
	_rect(img, 3, 13, 18, 2, Color(0.07, 0.1, 0.09, 0.5))
	_disc(img, 12, 10, 7, C_OUTLINE)
	_disc(img, 12, 10, 6, C_STONE)
	_disc(img, 9, 7, 3, Color("a4acb6"))
	_rect(img, 5, 12, 14, 3, C_STONE_SHADE)
	_line(img, 10, 6, 15, 9, C_STONE_SHADE)
	return img

func _sprite_fence() -> Image:
	var img := _new_image(16, 16)
	_rect(img, 2, 3, 3, 12, C_OUTLINE)
	_rect(img, 3, 4, 1, 10, C_WOOD)
	_rect(img, 11, 3, 3, 12, C_OUTLINE)
	_rect(img, 12, 4, 1, 10, C_WOOD)
	_rect(img, 0, 5, 16, 3, C_OUTLINE)
	_rect(img, 0, 6, 16, 1, C_WOOD)
	_rect(img, 0, 10, 16, 3, C_OUTLINE)
	_rect(img, 0, 11, 16, 1, C_WOOD)
	_rect(img, 4, 6, 2, 1, C_WOOD_LIGHT)
	_rect(img, 6, 11, 2, 1, C_WOOD_LIGHT)
	return img

func _sprite_campfire() -> Image:
	var img := _new_image(16, 16)
	_rect(img, 3, 13, 10, 2, Color(0.1, 0.08, 0.06, 0.5))
	# Каменное кольцо.
	for x in [2, 6, 10, 13]:
		_rect(img, x, 12, 2, 2, C_STONE_SHADE)
	_rect(img, 3, 11, 2, 1, C_STONE)
	_rect(img, 11, 11, 2, 1, C_STONE)
	# Поленья.
	_line(img, 4, 12, 11, 9, C_WOOD_DARK, 2)
	_line(img, 11, 12, 4, 9, C_WOOD_DARK, 2)
	# Пламя.
	_disc(img, 8, 7, 4, C_FLAME_OUT)
	_disc(img, 8, 6, 3, C_FLAME_MID)
	_disc(img, 8, 7, 2, C_FLAME_CORE)
	_px(img, 8, 1, C_FLAME_OUT)
	_px(img, 6, 3, C_FLAME_MID)
	_px(img, 10, 2, C_FLAME_MID)
	_px(img, 8, 2, C_FLAME_CORE)
	return img

func _sprite_tent() -> Image:
	var img := _new_image(48, 40)
	_rect(img, 4, 37, 40, 3, Color(0.07, 0.1, 0.09, 0.45))
	# Треугольный шатёр.
	for y in range(0, 34):
		var half := int(round(float(y) * 20.0 / 34.0))
		_line(img, 24 - half, 4 + y, 24 + half, 4 + y, C_CANVAS_SHADE if y < 2 else C_CANVAS)
		_px(img, 24 - half, 4 + y, C_OUTLINE)
		_px(img, 24 + half, 4 + y, C_OUTLINE)
	_line(img, 4, 38, 24, 4, C_OUTLINE)
	_line(img, 44, 38, 24, 4, C_OUTLINE)
	_line(img, 4, 38, 44, 38, C_OUTLINE)
	# Полоса-узор и вход.
	for y in range(6, 34):
		var half := int(round(float(y - 4) * 20.0 / 34.0))
		if half > 4:
			_line(img, 24 - half + 3, 4 + y, 24 - half + 5, 4 + y, C_TENT_RED)
	for y in range(16, 38):
		var half := int(round(float(y - 16) * 7.0 / 22.0))
		_line(img, 24 - half, 4 + y, 24 + half, 4 + y, C_WOOD_DARK)
	# Флажок на вершине.
	_rect(img, 24, 0, 1, 4, C_WOOD_DARK)
	_rect(img, 25, 0, 4, 3, C_TENT_RED)
	return img

func _sprite_gate() -> Image:
	var img := _new_image(64, 64)
	# Ступени.
	_rect(img, 2, 56, 60, 8, C_GATE_DARK)
	_rect(img, 6, 54, 52, 4, C_GATE_STONE)
	_rect(img, 10, 52, 44, 4, C_GATE_STONE)
	# Пилоны.
	_rect(img, 8, 12, 14, 42, C_GATE_DARK)
	_rect(img, 10, 12, 10, 42, C_GATE_STONE)
	_rect(img, 42, 12, 14, 42, C_GATE_DARK)
	_rect(img, 44, 12, 10, 42, C_GATE_STONE)
	# Арка.
	_rect(img, 8, 4, 48, 12, C_GATE_DARK)
	_rect(img, 12, 6, 40, 8, C_GATE_STONE)
	for i in range(8):
		var half := 22 - i * 2
		_line(img, 32 - half, 16 + i, 32 + half, 16 + i, C_GATE_DARK if i < 2 else C_GATE_VOID)
	# Тёмный проём с рунами.
	_rect(img, 22, 24, 20, 30, C_GATE_VOID)
	_rect(img, 24, 26, 2, 26, C_GATE_DARK)
	_rect(img, 38, 26, 2, 26, C_GATE_DARK)
	for yy in range(28, 48, 6):
		_px(img, 32, yy, C_RUNE)
		_px(img, 31, yy + 1, C_RUNE)
		_px(img, 33, yy + 1, C_RUNE)
		_px(img, 32, yy + 2, C_RUNE)
	_px(img, 30, 8, C_RUNE)
	_px(img, 31, 7, C_RUNE)
	_px(img, 32, 8, C_RUNE)
	_px(img, 33, 7, C_RUNE)
	_px(img, 34, 8, C_RUNE)
	# Блик на камне.
	_rect(img, 12, 14, 1, 22, C_STONE_SHADE)
	_rect(img, 46, 14, 1, 22, C_STONE_SHADE)
	return img

func _sprite_notice_board() -> Image:
	var img := _new_image(24, 24)
	_rect(img, 3, 21, 18, 2, Color(0.07, 0.1, 0.08, 0.45))
	_rect(img, 5, 8, 2, 14, C_OUTLINE)
	_rect(img, 6, 9, 1, 12, C_WOOD_DARK)
	_rect(img, 17, 8, 2, 14, C_OUTLINE)
	_rect(img, 18, 9, 1, 12, C_WOOD_DARK)
	_rect(img, 3, 3, 18, 12, C_OUTLINE)
	_rect(img, 4, 4, 16, 10, C_WOOD)
	_rect(img, 5, 5, 6, 6, C_PAPER)
	_rect(img, 12, 5, 7, 4, C_PAPER)
	_rect(img, 12, 10, 7, 3, C_FLOWER_Y)
	for i in range(3):
		_line(img, 6, 7 + i * 2, 10, 7 + i * 2, C_STONE_SHADE)
	# Крыша-козырёк.
	_rect(img, 2, 1, 20, 3, C_TENT_RED)
	_rect(img, 2, 3, 20, 1, C_OUTLINE)
	return img

func _sprite_signpost() -> Image:
	var img := _new_image(16, 24)
	_rect(img, 4, 22, 8, 2, Color(0.07, 0.1, 0.08, 0.45))
	_rect(img, 7, 8, 3, 15, C_OUTLINE)
	_rect(img, 8, 9, 1, 13, C_WOOD_DARK)
	_rect(img, 1, 3, 14, 8, C_OUTLINE)
	_rect(img, 2, 4, 12, 6, C_WOOD)
	_rect(img, 14, 6, 2, 2, C_WOOD)
	_rect(img, 13, 5, 1, 1, C_WOOD)
	_rect(img, 13, 8, 1, 1, C_WOOD)
	_line(img, 4, 6, 11, 6, C_WOOD_LIGHT)
	_line(img, 4, 8, 9, 8, C_WOOD_LIGHT)
	return img

func _sprite_chest() -> Image:
	var img := _new_image(16, 16)
	_rect(img, 2, 14, 12, 2, Color(0.07, 0.1, 0.08, 0.45))
	_rect(img, 2, 4, 12, 10, C_OUTLINE)
	_rect(img, 3, 5, 10, 8, C_WOOD)
	_rect(img, 3, 5, 10, 3, C_WOOD_DARK)
	_rect(img, 3, 5, 10, 1, C_GOLD)
	_rect(img, 7, 7, 2, 3, C_GOLD)
	_px(img, 8, 8, C_OUTLINE)
	_rect(img, 3, 12, 10, 1, C_WOOD_DARK)
	_px(img, 4, 6, C_WOOD_LIGHT)
	_px(img, 11, 6, C_WOOD_LIGHT)
	return img

func _sprite_gatekeeper() -> Image:
	var img := _new_image(24, 32)
	_rect(img, 5, 29, 14, 3, Color(0.07, 0.1, 0.09, 0.45))
	# Плащ.
	_rect(img, 6, 14, 12, 15, C_OUTLINE)
	_rect(img, 7, 15, 10, 13, C_CLOAK)
	_rect(img, 7, 15, 3, 13, C_CLOAK_DARK)
	_rect(img, 15, 16, 2, 12, C_CLOAK_DARK)
	# Капюшон и лицо.
	_rect(img, 7, 4, 10, 11, C_OUTLINE)
	_rect(img, 8, 5, 8, 10, C_CLOAK)
	_rect(img, 10, 8, 5, 6, C_SKIN)
	_px(img, 11, 10, C_OUTLINE)
	_px(img, 14, 10, C_OUTLINE)
	_rect(img, 10, 12, 5, 2, C_STONE_SHADE)
	# Пояс и фонарь.
	_rect(img, 7, 22, 10, 2, C_WOOD_DARK)
	_rect(img, 15, 23, 2, 2, C_GOLD)
	# Посох.
	_rect(img, 19, 6, 2, 24, C_OUTLINE)
	_rect(img, 20, 7, 1, 22, C_WOOD)
	_disc(img, 20, 5, 2, C_GOLD)
	_px(img, 20, 5, C_FLAME_CORE)
	# Ноги.
	_rect(img, 8, 28, 3, 2, C_CANVAS_SHADE)
	_rect(img, 13, 28, 3, 2, C_CANVAS_SHADE)
	return img

# --- Этап 7a: спрайты пространственного хаба (пиксель-арт, палитра лагеря) ------------

func _sprite_summon_circle() -> Image:
	var img := _new_image(64, 48)
	# Тень и каменное кольцо на земле.
	for x in range(4, 60):
		var r := minf(1.0, float(x - 4) / 6.0) * minf(1.0, float(60 - x) / 6.0)
		for y in range(30, 43):
			if r > 0.0 and (x + y) % 3 != 0:
				img.set_pixel(x, y, Color(0.06, 0.09, 0.08, 0.35 * r))
	_ring_ellipse(img, 32, 34, 26, 10, C_STONE_SHADE)
	_ring_ellipse(img, 32, 34, 23, 8, C_STONE)
	_ring_ellipse(img, 32, 34, 16, 5, C_RUNE)
	_ring_ellipse(img, 32, 34, 11, 3, C_GOLD)
	# Звезда-руна в центре кольца.
	for i in range(4):
		var dx := 10 if i % 2 == 0 else 0
		var dy := 0 if i % 2 == 0 else 4
		_px(img, 32 + dx, 34 + dy, C_FLAME_CORE)
		_px(img, 32 - dx, 34 - dy, C_FLAME_CORE)
		_px(img, 32 + dx, 34 - dy, C_RUNE)
		_px(img, 32 - dx, 34 + dy, C_RUNE)
	# Обелиск-фокус над кольцом.
	_rect(img, 28, 8, 8, 22, C_OUTLINE)
	_rect(img, 29, 9, 6, 20, C_GATE_STONE)
	_rect(img, 30, 10, 2, 18, C_STONE_SHADE)
	_rect(img, 29, 8, 6, 2, C_GATE_DARK)
	for y in range(13, 26, 4):
		_px(img, 32, y, C_RUNE)
		_px(img, 31, y + 1, C_RUNE)
		_px(img, 33, y + 1, C_RUNE)
	_px(img, 32, 6, C_FLAME_CORE)
	_px(img, 32, 5, C_RUNE)
	_px(img, 31, 7, C_FLAME_MID)
	_px(img, 33, 7, C_FLAME_MID)
	# Рунические искры.
	for i in range(6):
		var sx := 12 + (i * 9) % 40
		var sy := 26 - (i * 5) % 18
		_px(img, sx, sy, C_RUNE if i % 2 == 0 else C_FLAME_CORE)
	return img

func _ring_ellipse(img: Image, cx: int, cy: int, rx: int, ry: int, color: Color) -> void:
	# Контур эллипса (толщиной 1-2 px) для рунных колец/площадок.
	for deg in range(0, 360, 2):
		var rad := float(deg) * PI / 180.0
		var x := cx + int(round(float(rx) * cos(rad)))
		var y := cy + int(round(float(ry) * sin(rad)))
		if x >= 0 and y >= 0 and x < img.get_width() and y < img.get_height():
			_px(img, x, y, color)

func _sprite_tavern() -> Image:
	var img := _new_image(96, 80)
	_rect(img, 6, 74, 84, 5, Color(0.06, 0.09, 0.08, 0.45))
	# Каменный фундамент и бревенчатые стены.
	_rect(img, 14, 40, 68, 36, C_OUTLINE)
	_rect(img, 16, 42, 64, 32, C_WOOD)
	for x in range(18, 80, 6):
		_rect(img, x, 42, 1, 32, C_WOOD_DARK)
	_rect(img, 16, 66, 64, 8, C_STONE_SHADE)
	_rect(img, 16, 66, 64, 1, C_STONE)
	# Двускатная крыша.
	for y in range(8, 42):
		var half := 8 + int(round(float(y - 8) * 36.0 / 34.0))
		_line(img, 48 - half, y, 48 + half, y, C_TENT_RED if (y % 6) < 4 else C_BRICK)
		_px(img, 48 - half, y, C_OUTLINE)
		_px(img, 48 + half, y, C_OUTLINE)
	_line(img, 10, 42, 86, 42, C_OUTLINE)
	_rect(img, 40, 4, 16, 5, C_GATE_DARK)
	_rect(img, 40, 6, 16, 3, C_STONE_SHADE)
	# Труба и дым.
	_rect(img, 68, 2, 8, 14, C_OUTLINE)
	_rect(img, 69, 3, 6, 13, C_STONE_SHADE)
	_rect(img, 69, 3, 2, 13, C_STONE)
	for i in range(4):
		_px(img, 72 + (i % 2), i * 2 + 1, Color(C_CANVAS_SHADE.r, C_CANVAS_SHADE.g, C_CANVAS_SHADE.b, 0.5))
	# Тёплые окна.
	for wx in [22, 64]:
		_rect(img, wx, 48, 12, 12, C_OUTLINE)
		_rect(img, wx + 1, 49, 10, 10, C_FLAME_MID)
		_rect(img, wx + 2, 50, 8, 5, C_FLAME_CORE)
		_rect(img, wx + 6, 49, 1, 10, C_WOOD_DARK)
		_rect(img, wx + 1, 54, 10, 1, C_WOOD_DARK)
		_rect(img, wx - 1, 60, 14, 2, C_WOOD_DARK)
	# Дверь с тёплым светом и вывеска-кружка.
	_rect(img, 40, 50, 16, 22, C_OUTLINE)
	_rect(img, 41, 51, 14, 21, C_WOOD_DARK)
	_rect(img, 43, 53, 10, 19, C_PATH_DARK)
	_px(img, 51, 61, C_GOLD)
	_rect(img, 58, 44, 2, 10, C_OUTLINE)
	_rect(img, 56, 52, 12, 10, C_OUTLINE)
	_rect(img, 57, 53, 10, 8, C_GOLD)
	_rect(img, 59, 55, 6, 4, C_FLAME_CORE)
	_rect(img, 68, 54, 3, 5, C_OUTLINE)
	_rect(img, 68, 55, 2, 3, C_FLAME_CORE)
	# Фонарь у входа.
	_rect(img, 32, 56, 3, 10, C_OUTLINE)
	_rect(img, 32, 57, 3, 3, C_FLAME_MID)
	_px(img, 33, 58, C_FLAME_CORE)
	return img

func _sprite_merchant() -> Image:
	var img := _new_image(80, 64)
	_rect(img, 4, 59, 72, 4, Color(0.06, 0.09, 0.08, 0.45))
	# Столбы навеса.
	for px_x in [8, 68]:
		_rect(img, px_x, 18, 4, 42, C_OUTLINE)
		_rect(img, px_x + 1, 19, 2, 40, C_WOOD_DARK)
	# Полосатый навес.
	for y in range(4, 20):
		var half := 22 + int(round(float(y) / 2.0))
		for x in range(40 - half, 40 + half):
			var stripe := int((x + 80) / 7) % 2 == 0
			var color := C_TENT_RED if stripe else C_CANVAS
			if y < 6 or y == 19 or x == 40 - half or x == 40 + half - 1:
				color = C_OUTLINE
			_px(img, x, y, color)
	# Прилавок и ящики.
	_rect(img, 12, 40, 56, 16, C_OUTLINE)
	_rect(img, 13, 41, 54, 6, C_WOOD_LIGHT)
	_rect(img, 13, 47, 54, 8, C_WOOD)
	for x in range(17, 66, 9):
		_rect(img, x, 49, 1, 5, C_WOOD_DARK)
	# Товары на прилавке: склянки и кошель.
	for bx in [18, 28, 44, 54]:
		var color := C_TENT_RED if bx % 4 == 0 else C_RUNE
		_rect(img, bx, 33, 5, 8, C_OUTLINE)
		_rect(img, bx + 1, 34, 3, 6, color)
		_rect(img, bx + 1, 32, 3, 2, C_CANVAS_SHADE)
	_rect(img, 36, 36, 6, 5, C_GOLD)
	_rect(img, 37, 35, 4, 2, C_FLAME_CORE)
	# Вывеска-«медный гвоздь» и фонарь.
	_rect(img, 62, 16, 2, 10, C_OUTLINE)
	_rect(img, 58, 26, 12, 6, C_OUTLINE)
	_rect(img, 59, 27, 10, 4, C_GOLD)
	_rect(img, 64, 28, 1, 3, C_STONE_DARK)
	_rect(img, 6, 30, 2, 12, C_OUTLINE)
	_rect(img, 5, 28, 4, 4, C_FLAME_MID)
	_px(img, 6, 29, C_FLAME_CORE)
	# Корзины/мешки у прилавка.
	_disc(img, 70, 54, 6, C_OUTLINE)
	_disc(img, 70, 54, 5, C_CANVAS_SHADE)
	_disc(img, 68, 52, 2, C_CANVAS)
	_disc(img, 14, 56, 5, C_OUTLINE)
	_disc(img, 14, 56, 4, C_WOOD_LIGHT)
	return img

func _sprite_kitchen() -> Image:
	var img := _new_image(80, 64)
	_rect(img, 4, 59, 72, 4, Color(0.06, 0.09, 0.08, 0.45))
	# Навес-полотно на столбах.
	for px_x in [8, 68]:
		_rect(img, px_x, 16, 4, 44, C_OUTLINE)
		_rect(img, px_x + 1, 17, 2, 42, C_WOOD_DARK)
	for y in range(2, 18):
		var half := 26 - y / 3
		for x in range(40 - half, 40 + half):
			var color := C_CANVAS if (x / 8 + y / 6) % 2 == 0 else C_CANVAS_SHADE
			if y < 4 or y == 17 or x == 40 - half or x == 40 + half - 1:
				color = C_OUTLINE
			_px(img, x, y, color)
	# Котёл на треноге и огонь под ним.
	_rect(img, 28, 30, 3, 26, C_OUTLINE)
	_rect(img, 49, 30, 3, 26, C_OUTLINE)
	_line(img, 20, 30, 60, 30, C_OUTLINE, 2)
	_disc(img, 40, 36, 13, C_OUTLINE)
	_disc(img, 40, 36, 11, C_STONE_DARK)
	_disc(img, 40, 33, 10, C_STONE_SHADE)
	_disc(img, 40, 31, 9, C_STONE)
	_rect(img, 30, 28, 20, 3, C_GATE_DARK)
	_disc(img, 40, 33, 6, C_BRICK)
	_disc(img, 37, 30, 2, C_FLAME_MID)
	_disc(img, 43, 31, 2, C_FLAME_CORE)
	_disc(img, 40, 55, 7, C_FLAME_OUT)
	_disc(img, 40, 56, 4, C_FLAME_MID)
	_disc(img, 40, 57, 2, C_FLAME_CORE)
	# Пар над котлом.
	for i in range(5):
		_px(img, 36 + (i * 3) % 10, 12 - i * 2, Color(C_CANVAS.r, C_CANVAS.g, C_CANVAS.b, 0.55))
		_px(img, 38 + (i * 5) % 8, 10 - i * 2, Color(C_CANVAS.r, C_CANVAS.g, C_CANVAS.b, 0.35))
	# Стол с мисками и половник.
	_rect(img, 56, 46, 20, 4, C_OUTLINE)
	_rect(img, 57, 47, 18, 2, C_WOOD_LIGHT)
	_rect(img, 58, 50, 2, 10, C_OUTLINE)
	_rect(img, 71, 50, 2, 10, C_OUTLINE)
	_disc(img, 61, 44, 3, C_OUTLINE)
	_disc(img, 61, 44, 2, C_PAPER)
	_disc(img, 69, 44, 3, C_OUTLINE)
	_disc(img, 69, 44, 2, C_PAPER)
	_line(img, 64, 44, 68, 34, C_WOOD_DARK, 1)
	# Мешок с овощами.
	_disc(img, 14, 55, 5, C_OUTLINE)
	_disc(img, 14, 55, 4, C_CANVAS_SHADE)
	_disc(img, 12, 53, 2, C_LEAF_LIGHT)
	_disc(img, 16, 54, 2, C_FLAME_OUT)
	return img

func _sprite_forge() -> Image:
	var img := _new_image(96, 80)
	_rect(img, 4, 74, 88, 5, Color(0.06, 0.09, 0.08, 0.45))
	# Каменная кузница с трубой.
	_rect(img, 10, 24, 56, 50, C_OUTLINE)
	_rect(img, 12, 26, 52, 46, C_STONE_SHADE)
	for row in range(0, 5):
		for col in range(0, 5):
			if col % 2 == row % 2:
				_rect(img, 14 + col * 10, 28 + row * 9, 8, 7, C_STONE)
			else:
				_rect(img, 14 + col * 10, 28 + row * 9, 8, 7, C_BRICK)
	# Труба и дым.
	_rect(img, 44, 2, 14, 26, C_OUTLINE)
	_rect(img, 46, 4, 10, 22, C_GATE_STONE)
	_rect(img, 48, 4, 3, 22, C_STONE_SHADE)
	for i in range(4):
		_disc(img, 50 + i, 4 - i, 3 + i / 2, Color(C_STONE_SHADE.r, C_STONE_SHADE.g, C_STONE_SHADE.b, 0.35))
	# Горн: пылающее устье.
	_rect(img, 18, 44, 28, 26, C_OUTLINE)
	_rect(img, 20, 46, 24, 22, C_GATE_DARK)
	_disc(img, 32, 58, 11, C_FLAME_OUT)
	_disc(img, 32, 59, 8, C_FLAME_MID)
	_disc(img, 32, 60, 5, C_FLAME_CORE)
	_rect(img, 14, 42, 36, 4, C_STONE_DARK)
	# Козырёк-крыша.
	for y in range(20, 26):
		_line(img, 6 + (26 - y), y, 70 - (26 - y), y, C_GATE_STONE)
	_line(img, 6, 26, 70, 26, C_OUTLINE)
	# Наковальня на пне и молот.
	_rect(img, 70, 58, 16, 12, C_OUTLINE)
	_rect(img, 71, 59, 14, 10, C_WOOD_DARK)
	_rect(img, 66, 50, 24, 6, C_OUTLINE)
	_rect(img, 67, 51, 22, 4, C_STONE_DARK)
	_rect(img, 84, 50, 8, 5, C_OUTLINE)
	_rect(img, 85, 51, 6, 3, C_STONE_SHADE)
	_line(img, 72, 47, 78, 40, C_WOOD, 2)
	_rect(img, 76, 36, 7, 5, C_OUTLINE)
	_rect(img, 77, 37, 5, 3, C_STONE)
	# Стойка с заготовками у входа.
	_rect(img, 70, 30, 2, 20, C_OUTLINE)
	_line(img, 58, 34, 70, 34, C_OUTLINE, 1)
	_rect(img, 60, 35, 2, 8, C_STONE_SHADE)
	_rect(img, 65, 35, 2, 6, C_STONE)
	_px(img, 66, 34, C_FLAME_CORE)
	return img

func _sprite_workshop() -> Image:
	var img := _new_image(80, 64)
	_rect(img, 4, 59, 72, 4, Color(0.06, 0.09, 0.08, 0.45))
	# Односкатный навес на столбах.
	for px_x in [6, 70]:
		_rect(img, px_x, 14, 4, 46, C_OUTLINE)
		_rect(img, px_x + 1, 15, 2, 44, C_WOOD_DARK)
	for x in range(2, 78):
		var top := 6 + int(round(float(x - 2) * 8.0 / 76.0))
		for y in range(top, top + 6):
			var color := C_WOOD_LIGHT if y == top else (C_WOOD if y < top + 5 else C_WOOD_DARK)
			if x == 2 or x == 77 or y == top:
				color = C_OUTLINE
			_px(img, x, y, color)
	# Верстак.
	_rect(img, 10, 40, 48, 6, C_OUTLINE)
	_rect(img, 11, 41, 46, 4, C_WOOD_LIGHT)
	_rect(img, 12, 46, 4, 14, C_OUTLINE)
	_rect(img, 13, 47, 2, 12, C_WOOD_DARK)
	_rect(img, 52, 46, 4, 14, C_OUTLINE)
	_rect(img, 53, 47, 2, 12, C_WOOD_DARK)
	_rect(img, 20, 47, 28, 3, C_OUTLINE)
	# Инструменты: пила, рубанок, доска.
	_line(img, 18, 38, 36, 38, C_STONE_SHADE, 2)
	_rect(img, 36, 36, 8, 5, C_OUTLINE)
	_rect(img, 37, 37, 6, 3, C_WOOD)
	for i in range(4):
		_px(img, 20 + i * 4, 40, C_STONE_DARK)
	_rect(img, 42, 34, 12, 5, C_OUTLINE)
	_rect(img, 43, 35, 10, 3, C_WOOD_LIGHT)
	# Стопка досок и чертёж.
	_rect(img, 60, 46, 18, 14, C_OUTLINE)
	for i in range(3):
		_rect(img, 61, 47 + i * 4, 16, 3, C_WOOD if i % 2 == 0 else C_WOOD_LIGHT)
	_rect(img, 12, 30, 12, 10, C_PAPER)
	_rect(img, 13, 31, 10, 8, C_CANVAS)
	_line(img, 15, 34, 21, 34, C_STONE_SHADE)
	_line(img, 15, 37, 19, 37, C_STONE_SHADE)
	# Готовая поделка — скворечник/щит на стойке.
	_rect(img, 68, 26, 2, 22, C_OUTLINE)
	_rect(img, 62, 22, 14, 10, C_OUTLINE)
	_rect(img, 63, 23, 12, 8, C_TENT_RED)
	_rect(img, 67, 26, 4, 3, C_GATE_VOID)
	return img

func _sprite_infirmary() -> Image:
	var img := _new_image(80, 64)
	_rect(img, 4, 59, 72, 4, Color(0.06, 0.09, 0.08, 0.45))
	# Полотняный навес-палатка с зелёной полосой.
	for y in range(4, 26):
		var half := 14 + int(round(float(y - 4) * 20.0 / 22.0))
		for x in range(40 - half, 40 + half):
			var color := C_CANVAS
			if (x - (40 - half)) % 14 < 3:
				color = C_MOSS
			if y == 4 or x == 40 - half or x == 40 + half - 1:
				color = C_OUTLINE
			_px(img, x, y, color)
	_rect(img, 40, 0, 2, 6, C_WOOD_DARK)
	_rect(img, 42, 1, 6, 4, C_TENT_RED)
	# Столбы и задняя стенка.
	for px_x in [8, 68]:
		_rect(img, px_x, 24, 4, 36, C_OUTLINE)
		_rect(img, px_x + 1, 25, 2, 34, C_WOOD_DARK)
	_rect(img, 14, 26, 52, 30, C_OUTLINE)
	_rect(img, 16, 28, 48, 26, C_CANVAS_SHADE)
	_rect(img, 16, 28, 48, 4, C_CANVAS)
	_rect(img, 38, 32, 4, 20, C_CANVAS)
	# Койка с подушкой и одеялом.
	_rect(img, 18, 46, 30, 8, C_OUTLINE)
	_rect(img, 19, 47, 28, 6, C_CANVAS)
	_rect(img, 19, 47, 28, 3, C_LEAF_LIGHT)
	_rect(img, 20, 45, 8, 4, C_PAPER)
	# Столик с травами и котёлком настоя.
	_rect(img, 52, 46, 20, 4, C_OUTLINE)
	_rect(img, 53, 47, 18, 2, C_WOOD_LIGHT)
	_rect(img, 55, 52, 2, 8, C_OUTLINE)
	_rect(img, 67, 52, 2, 8, C_OUTLINE)
	_disc(img, 58, 42, 4, C_OUTLINE)
	_disc(img, 58, 42, 3, C_LEAF)
	_disc(img, 64, 42, 4, C_OUTLINE)
	_disc(img, 64, 42, 3, C_MOSS)
	_disc(img, 60, 36, 2, C_LEAF_LIGHT)
	_disc(img, 65, 34, 2, C_LEAF_LIGHT)
	_line(img, 58, 36, 64, 38, C_CANVAS, 1)
	_line(img, 64, 36, 58, 38, C_CANVAS, 1)
	_px(img, 61, 37, C_TENT_RED)
	# Пучок трав на столбе и фонарь.
	_line(img, 10, 30, 12, 40, C_LEAF, 1)
	_line(img, 12, 30, 10, 40, C_LEAF_LIGHT, 1)
	_rect(img, 70, 34, 2, 8, C_OUTLINE)
	_rect(img, 69, 36, 4, 4, C_LEAF_LIGHT)
	# Пар над котлом.
	for i in range(3):
		_px(img, 56 + i * 3, 28 - i * 2, Color(C_CANVAS.r, C_CANVAS.g, C_CANVAS.b, 0.5))
	return img

func _sprite_lamp_post() -> Image:
	var img := _new_image(16, 32)
	_rect(img, 3, 29, 10, 3, Color(0.06, 0.09, 0.08, 0.45))
	_rect(img, 7, 6, 2, 24, C_OUTLINE)
	_rect(img, 8, 7, 1, 22, C_WOOD_DARK)
	_rect(img, 5, 10, 6, 2, C_OUTLINE)
	_rect(img, 6, 11, 4, 1, C_WOOD)
	_rect(img, 4, 2, 8, 8, C_OUTLINE)
	_rect(img, 5, 3, 6, 6, C_FLAME_MID)
	_rect(img, 6, 4, 4, 4, C_FLAME_CORE)
	_rect(img, 6, 0, 4, 2, C_OUTLINE)
	_rect(img, 7, 0, 2, 2, C_WOOD_DARK)
	_px(img, 3, 6, Color(C_FLAME_CORE.r, C_FLAME_CORE.g, C_FLAME_CORE.b, 0.55))
	_px(img, 12, 6, Color(C_FLAME_CORE.r, C_FLAME_CORE.g, C_FLAME_CORE.b, 0.55))
	return img

func _sprite_flag_pole() -> Image:
	var img := _new_image(16, 32)
	_rect(img, 3, 29, 10, 3, Color(0.06, 0.09, 0.08, 0.45))
	_rect(img, 6, 2, 2, 28, C_OUTLINE)
	_rect(img, 7, 3, 1, 26, C_WOOD_DARK)
	_rect(img, 9, 3, 6, 9, C_OUTLINE)
	_rect(img, 9, 4, 5, 7, C_GOLD)
	_rect(img, 9, 6, 5, 3, C_TENT_RED)
	_rect(img, 9, 7, 5, 1, C_FLAME_CORE)
	_px(img, 7, 1, C_GOLD)
	return img

# TOWER_ASSETS_BEGIN (этап 2B: env_tower_floor_001 и спрайты существ)

const TOWER_TILE_IDS := [
	"floor_stone", "floor_stone_alt", "floor_crack", "floor_moss", "floor_dark", "floor_brick", "floor_rune", "floor_gold",
	"water", "water_deep", "waterfall", "water_foam", "abyss", "bridge_wood", "bridge_rope", "stairs",
	"wall_stone", "wall_moss", "wall_crack", "wall_top", "wall_top_moss", "pillar_tile", "banner_tile", "rune_wall",
	"carpet_red", "carpet_gold", "moss_floor", "leaves_floor", "vine_wall", "pit_edge", "gold_tile", "void_tile",
]

const C_T_OUTLINE := Color("141821")
const C_T_FLOOR := Color("8d8a9c")
const C_T_FLOOR_ALT := Color("7a778c")
const C_T_FLOOR_DARK := Color("5e5b72")
const C_T_FLOOR_LIGHT := Color("a8a4b8")
const C_T_CRACK := Color("4a4759")
const C_T_MOSS := Color("4e7f48")
const C_T_MOSS_DARK := Color("335c36")
const C_T_MOSS_LIGHT := Color("6fa35a")
const C_T_BRICK := Color("6f6a84")
const C_T_RUNE := Color("6fe3e8")
const C_T_RUNE_DARK := Color("2f8a9a")
const C_T_GOLD := Color("f0bf4a")
const C_T_GOLD_LIGHT := Color("ffe9a0")
const C_T_GOLD_DARK := Color("a9782a")
const C_T_WATER := Color("2f6fb0")
const C_T_WATER_DEEP := Color("1f4a86")
const C_T_WATER_LIGHT := Color("8fc7ea")
const C_T_WATER_FOAM := Color("e8f6ff")
const C_T_ABYSS := Color("0b0e18")
const C_T_WALL := Color("6b6580")
const C_T_WALL_DARK := Color("46415a")
const C_T_WALL_LIGHT := Color("8f88a4")
const C_T_WALL_TOP := Color("a29bb8")
const C_T_WOOD := Color("8a5c34")
const C_T_WOOD_DARK := Color("5a3c26")
const C_T_WOOD_LIGHT := Color("b07a46")
const C_T_ROPE := Color("c9a25e")
const C_T_BLUE := Color("2f5fb0")
const C_T_BLUE_DARK := Color("1d3a75")
const C_T_BLUE_LIGHT := Color("5f8fe0")
const C_T_CLOTH := Color("e8dcc0")
const C_T_CLOTH_DARK := Color("b9ab8a")
const C_T_RED := Color("a83a3a")
const C_T_RED_DARK := Color("6f2424")
const C_T_TORCH_OUT := Color("e8651f")
const C_T_TORCH_MID := Color("f7a02c")
const C_T_TORCH_CORE := Color("ffe27a")
const C_T_STONE := Color("7b788c")
const C_T_STONE_LIGHT := Color("b3afc4")
const C_T_STONE_DARK := Color("3f3c50")
const C_T_STEEL := Color("9aa2b4")
const C_T_BEAM := Color("c8cfe0")
const C_T_CRYSTAL := Color("4fc3ff")
const C_T_CRYSTAL_LIGHT := Color("c8f0ff")
const C_T_CRYSTAL_DARK := Color("1f5f9a")
const C_T_TEAL := Color("3a8a8a")

func _tower_tileset_image() -> Image:
	var image := _new_image(TOWER_ATLAS_COLUMNS * TILE_SIZE, TOWER_ATLAS_ROWS * TILE_SIZE)
	for index in range(TOWER_TILE_IDS.size()):
		var col := index % TOWER_ATLAS_COLUMNS
		var row := index / TOWER_ATLAS_COLUMNS
		_tower_draw_tile(image, col * TILE_SIZE, row * TILE_SIZE, String(TOWER_TILE_IDS[index]))
	return image

func _tower_draw_tile(img: Image, ox: int, oy: int, tile_id: String) -> void:
	match tile_id:
		"floor_stone":
			_speckle(img, ox, oy, C_T_FLOOR, [C_T_FLOOR_ALT, C_T_FLOOR_LIGHT], 101, 5)
			_line(img, ox, oy + 15, ox + 15, oy + 15, C_T_FLOOR_DARK)
		"floor_stone_alt":
			_speckle(img, ox, oy, C_T_FLOOR_ALT, [C_T_FLOOR, C_T_FLOOR_DARK], 102, 6)
			_line(img, ox + 15, oy, ox + 15, oy + 15, C_T_CRACK)
		"floor_crack":
			_speckle(img, ox, oy, C_T_FLOOR, [C_T_FLOOR_ALT], 103, 6)
			_line(img, ox + 4, oy + 3, ox + 8, oy + 8, C_T_CRACK)
			_line(img, ox + 8, oy + 8, ox + 6, oy + 12, C_T_FLOOR_DARK)
			_line(img, ox + 8, oy + 8, ox + 12, oy + 10, C_T_CRACK)
		"floor_moss":
			_speckle(img, ox, oy, C_T_FLOOR, [C_T_FLOOR_ALT], 104, 7)
			for xx in range(1, 12, 3):
				for yy in range(2, 9, 2):
					if _hash(xx, yy, 104) % 3 == 0:
						_px(img, ox + xx, oy + yy, C_T_MOSS)
			_px(img, ox + 4, oy + 5, C_T_MOSS_LIGHT)
			_px(img, ox + 10, oy + 11, C_T_MOSS_DARK)
		"floor_dark":
			_speckle(img, ox, oy, C_T_FLOOR_DARK, [C_T_CRACK, C_T_STONE_DARK], 105, 5)
		"floor_brick":
			_speckle(img, ox, oy, C_T_BRICK, [C_T_FLOOR_DARK, C_T_STONE_DARK], 106, 7)
			for yy in range(0, 16, 4):
				_line(img, ox, oy + yy, ox + 15, oy + yy, C_T_FLOOR_DARK)
				var shift := 0 if (yy / 4) % 2 == 0 else 4
				for xx in range(shift, 16, 8):
					_line(img, ox + xx, oy + yy, ox + xx, oy + yy + 3, C_T_FLOOR_DARK)
		"floor_rune":
			_speckle(img, ox, oy, C_T_FLOOR_DARK, [C_T_FLOOR], 107, 6)
			_line(img, ox + 8, oy + 3, ox + 8, oy + 12, C_T_RUNE_DARK)
			_line(img, ox + 4, oy + 7, ox + 12, oy + 7, C_T_RUNE_DARK)
			_px(img, ox + 8, oy + 7, C_T_RUNE)
			_px(img, ox + 8, oy + 4, C_T_RUNE)
			_px(img, ox + 8, oy + 11, C_T_RUNE)
		"floor_gold":
			_speckle(img, ox, oy, C_T_GOLD_DARK, [C_T_GOLD], 108, 7)
			_line(img, ox, oy, ox + 15, oy + 15, C_T_GOLD)
			_line(img, ox + 15, oy, ox + 0, oy + 15, C_T_GOLD)
			_px(img, ox + 8, oy + 8, C_T_GOLD_LIGHT)
		"water":
			_speckle(img, ox, oy, C_T_WATER, [C_T_WATER_DEEP, C_T_WATER_LIGHT], 110, 6)
			for xx in range(2, 14, 4):
				_line(img, ox + xx, oy + 5, ox + xx + 1, oy + 5, C_T_WATER_LIGHT)
				_line(img, ox + xx, oy + 11, ox + xx + 1, oy + 11, C_T_WATER_LIGHT)
		"water_deep":
			_speckle(img, ox, oy, C_T_WATER_DEEP, [C_T_ABYSS, C_T_WATER], 111, 6)
		"waterfall":
			_rect(img, ox, oy, 16, 16, C_T_WATER)
			for xx in range(0, 16, 3):
				_rect(img, ox + xx, oy, 1, 16, C_T_WATER_LIGHT)
				_rect(img, ox + xx + 1, oy, 1, 16, C_T_WATER_FOAM)
			_rect(img, ox, oy + 13, 16, 3, C_T_WATER_FOAM)
		"water_foam":
			_speckle(img, ox, oy, C_T_WATER, [C_T_WATER_LIGHT], 112, 5)
			_rect(img, ox, oy, 16, 3, C_T_WATER_FOAM)
			for xx in range(1, 15, 3):
				_px(img, ox + xx, oy + 4, C_T_WATER_FOAM)
		"abyss":
			_rect(img, ox, oy, 16, 16, C_T_ABYSS)
			for xx in range(3, 14, 5):
				_px(img, ox + xx, oy + 6, C_T_STONE_DARK)
				_px(img, ox + xx + 2, oy + 10, C_T_WALL_DARK)
		"bridge_wood":
			_rect(img, ox, oy, 16, 16, C_T_WOOD)
			for yy in range(2, 16, 4):
				_line(img, ox, oy + yy, ox + 15, oy + yy, C_T_WOOD_DARK)
			for xx in range(3, 16, 5):
				_px(img, ox + xx, oy + 1, C_T_WOOD_LIGHT)
			_rect(img, ox, oy, 2, 16, C_T_WOOD_DARK)
			_rect(img, ox + 14, oy, 2, 16, C_T_WOOD_DARK)
		"bridge_rope":
			_rect(img, ox, oy + 2, 16, 3, C_T_ROPE)
			_rect(img, ox, oy + 5, 16, 1, C_T_WOOD_DARK)
			_rect(img, ox, oy + 11, 16, 1, C_T_WOOD_DARK)
			_rect(img, ox, oy + 12, 16, 2, C_T_ROPE)
		"stairs":
			for yy in range(0, 16, 4):
				_rect(img, ox, oy + yy, 16, 3, C_T_FLOOR_ALT if (yy / 4) % 2 == 0 else C_T_FLOOR)
				_line(img, ox, oy + yy, ox + 15, oy + yy, C_T_FLOOR_DARK)
				_line(img, ox, oy + yy + 1, ox + 15, oy + yy + 1, C_T_FLOOR_LIGHT)
		"wall_stone":
			_tower_wall_base(img, ox, oy)
		"wall_moss":
			_tower_wall_base(img, ox, oy)
			for xx in range(2, 14, 3):
				_rect(img, ox + xx, oy, 1, 4 + (_hash(xx, 1, 120) % 5), C_T_MOSS)
			_px(img, ox + 5, oy + 7, C_T_MOSS_LIGHT)
		"wall_crack":
			_tower_wall_base(img, ox, oy)
			_line(img, ox + 5, oy + 1, ox + 9, oy + 8, C_T_CRACK)
			_line(img, ox + 9, oy + 8, ox + 7, oy + 15, C_T_CRACK)
		"wall_top":
			_rect(img, ox, oy, 16, 16, C_T_WALL_TOP)
			_rect(img, ox, oy, 16, 2, C_T_STONE_LIGHT)
			_rect(img, ox, oy + 13, 16, 3, C_T_WALL_DARK)
			for xx in range(3, 16, 6):
				_line(img, ox + xx, oy + 3, ox + xx, oy + 12, C_T_WALL)
		"wall_top_moss":
			_rect(img, ox, oy, 16, 16, C_T_WALL_TOP)
			_rect(img, ox, oy, 16, 2, C_T_STONE_LIGHT)
			_rect(img, ox, oy + 13, 16, 3, C_T_WALL_DARK)
			for xx in range(1, 15, 3):
				_px(img, ox + xx, oy + 3, C_T_MOSS)
				_px(img, ox + xx + 1, oy + 4, C_T_MOSS_DARK)
		"pillar_tile":
			_rect(img, ox, oy, 16, 16, C_T_WALL_DARK)
			_rect(img, ox + 3, oy, 10, 16, C_T_STONE)
			_rect(img, ox + 4, oy, 2, 16, C_T_STONE_LIGHT)
			_rect(img, ox + 11, oy, 2, 16, C_T_STONE_DARK)
			_rect(img, ox, oy, 16, 2, C_T_WALL_TOP)
			_rect(img, ox, oy + 14, 16, 2, C_T_WALL_DARK)
		"banner_tile":
			_rect(img, ox, oy, 16, 16, C_T_WALL_DARK)
			_rect(img, ox + 3, oy, 10, 16, C_T_BLUE_DARK)
			_rect(img, ox + 4, oy, 8, 16, C_T_BLUE)
			_rect(img, ox + 7, oy + 4, 2, 8, C_T_GOLD)
			_rect(img, ox + 5, oy + 7, 6, 2, C_T_GOLD)
			_rect(img, ox + 3, oy, 10, 2, C_T_GOLD_DARK)
		"rune_wall":
			_tower_wall_base(img, ox, oy)
			_rect(img, ox + 6, oy + 4, 4, 8, C_T_STONE_DARK)
			_line(img, ox + 8, oy + 5, ox + 8, oy + 10, C_T_RUNE)
			_line(img, ox + 6, oy + 8, ox + 10, oy + 8, C_T_RUNE)
		"carpet_red":
			_speckle(img, ox, oy, C_T_RED, [C_T_RED_DARK, C_T_RED], 130, 8)
			_line(img, ox, oy + 1, ox + 15, oy + 1, C_T_GOLD)
			_line(img, ox, oy + 14, ox + 15, oy + 14, C_T_GOLD)
		"carpet_gold":
			_speckle(img, ox, oy, C_T_GOLD_DARK, [C_T_GOLD, C_T_RED_DARK], 131, 8)
			_line(img, ox, oy + 2, ox + 15, oy + 2, C_T_GOLD_LIGHT)
			_line(img, ox, oy + 13, ox + 15, oy + 13, C_T_GOLD_LIGHT)
		"moss_floor":
			_speckle(img, ox, oy, C_T_MOSS_DARK, [C_T_MOSS, C_T_FLOOR_DARK], 132, 5)
			_px(img, ox + 6, oy + 5, C_T_MOSS_LIGHT)
			_px(img, ox + 11, oy + 10, C_T_MOSS_LIGHT)
		"leaves_floor":
			_speckle(img, ox, oy, C_T_MOSS, [C_T_MOSS_LIGHT, C_T_MOSS_DARK], 133, 4)
			for xx in range(2, 14, 4):
				_line(img, ox + xx, oy + 4, ox + xx + 2, oy + 6, C_T_MOSS_LIGHT)
		"vine_wall":
			_tower_wall_base(img, ox, oy)
			for xx in range(2, 15, 4):
				_line(img, ox + xx, oy, ox + xx - 1, oy + 12, C_T_MOSS_DARK)
				_px(img, ox + xx, oy + 5, C_T_MOSS_LIGHT)
				_px(img, ox + xx - 1, oy + 9, C_T_MOSS)
		"pit_edge":
			_speckle(img, ox, oy, C_T_FLOOR_DARK, [C_T_CRACK], 134, 7)
			_rect(img, ox, oy + 8, 16, 8, C_T_ABYSS)
			for xx in range(0, 16, 3):
				_px(img, ox + xx, oy + 8, C_T_STONE_DARK)
		"gold_tile":
			_rect(img, ox, oy, 16, 16, C_T_GOLD_DARK)
			_disc(img, ox + 8, oy + 8, 5, C_T_GOLD)
			_disc(img, ox + 8, oy + 8, 2, C_T_GOLD_LIGHT)
			_px(img, ox + 8, oy + 1, C_T_GOLD)
			_px(img, ox + 8, oy + 15, C_T_GOLD)
		"void_tile":
			_rect(img, ox, oy, 16, 16, C_T_ABYSS)
			_px(img, ox + 4, oy + 5, C_T_STONE_DARK)
			_px(img, ox + 11, oy + 11, C_T_WALL_DARK)
		_:
			_rect(img, ox, oy, TILE_SIZE, TILE_SIZE, Color("ff00ff"))

func _tower_wall_base(img: Image, ox: int, oy: int) -> void:
	_rect(img, ox, oy, 16, 16, C_T_WALL)
	for yy in range(0, 16, 4):
		_line(img, ox, oy + yy, ox + 15, oy + yy, C_T_WALL_DARK)
		var shift := 0 if (yy / 4) % 2 == 0 else 4
		for xx in range(shift, 16, 8):
			_line(img, ox + xx, oy + yy, ox + xx, oy + yy + 3, C_T_WALL_DARK)
	for i in range(3):
		var bx := 2 + i * 5
		_px(img, ox + bx, oy + 6, C_T_WALL_LIGHT)
		_px(img, ox + bx, oy + 14, C_T_WALL_LIGHT)

func _tower_ring(img: Image, cx: int, cy: int, r_outer: int, r_inner: int, color: Color) -> void:
	for yy in range(cy - r_outer, cy + r_outer + 1):
		for xx in range(cx - r_outer, cx + r_outer + 1):
			var dx := xx - cx
			var dy := yy - cy
			var d2 := dx * dx + dy * dy
			if d2 <= r_outer * r_outer and d2 >= r_inner * r_inner:
				_px(img, xx, yy, color)

func _tower_star_points(img: Image, cx: int, cy: int, long_r: int, short_r: int, color: Color, points: int) -> void:
	for p in range(points):
		var angle := float(p) * (PI * 2.0 / float(points))
		var x := cx + int(round(cos(angle) * float(long_r)))
		var y := cy + int(round(sin(angle) * float(long_r)))
		_line(img, cx, cy, x, y, color, 2 if long_r >= 30 else 1)
		var mid_x := cx + int(round(cos(angle + PI / float(points)) * float(short_r)))
		var mid_y := cy + int(round(sin(angle + PI / float(points)) * float(short_r)))
		_line(img, cx, cy, mid_x, mid_y, color)

func _tower_sprite_arch() -> Image:
	var img := _new_image(64, 64)
	_rect(img, 4, 58, 56, 6, Color(0.05, 0.06, 0.1, 0.5))
	_rect(img, 6, 18, 14, 42, C_T_OUTLINE)
	_rect(img, 8, 20, 10, 40, C_T_WALL)
	_rect(img, 8, 20, 3, 40, C_T_WALL_LIGHT)
	_rect(img, 44, 18, 14, 42, C_T_OUTLINE)
	_rect(img, 46, 20, 10, 40, C_T_WALL)
	_rect(img, 46, 20, 3, 40, C_T_WALL_LIGHT)
	_rect(img, 6, 60, 52, 4, C_T_WALL_DARK)
	for i in range(10):
		var half := 26 - i * 2
		_rect(img, 32 - half, 6 + i * 2, half * 2, 2, C_T_OUTLINE if i % 2 == 0 else C_T_WALL)
	_line(img, 10, 22, 32, 6, C_T_OUTLINE)
	_line(img, 54, 22, 32, 6, C_T_OUTLINE)
	_rect(img, 20, 26, 24, 36, C_T_WALL_DARK)
	_rect(img, 22, 28, 20, 34, C_T_STONE_DARK)
	_disc(img, 32, 42, 7, C_T_GOLD_DARK)
	_disc(img, 32, 42, 5, C_T_GOLD_LIGHT)
	_disc(img, 32, 42, 2, C_T_GOLD)
	_rect(img, 30, 30, 4, 8, C_T_BLUE)
	_px(img, 32, 32, C_T_GOLD)
	return img

func _tower_sprite_banner() -> Image:
	var img := _new_image(16, 32)
	_rect(img, 7, 2, 2, 29, C_T_OUTLINE)
	_rect(img, 8, 3, 1, 27, C_T_WOOD)
	_rect(img, 2, 5, 12, 3, C_T_GOLD_DARK)
	_rect(img, 2, 8, 12, 18, C_T_BLUE_DARK)
	_rect(img, 3, 8, 10, 17, C_T_BLUE)
	_rect(img, 7, 11, 2, 9, C_T_GOLD)
	_rect(img, 5, 14, 6, 2, C_T_GOLD)
	_px(img, 8, 13, C_T_GOLD_LIGHT)
	_rect(img, 2, 25, 4, 4, C_T_BLUE_DARK)
	_rect(img, 10, 25, 4, 4, C_T_BLUE_DARK)
	_rect(img, 6, 25, 4, 2, C_T_BLUE_DARK)
	return img

func _tower_sprite_torch() -> Image:
	var img := _new_image(16, 32)
	_rect(img, 7, 16, 2, 14, C_T_OUTLINE)
	_rect(img, 8, 17, 1, 12, C_T_STEEL)
	_rect(img, 5, 28, 6, 2, C_T_WALL_DARK)
	_disc(img, 8, 10, 4, C_T_TORCH_OUT)
	_disc(img, 8, 9, 3, C_T_TORCH_MID)
	_disc(img, 8, 10, 2, C_T_TORCH_CORE)
	_px(img, 8, 3, C_T_TORCH_OUT)
	_px(img, 7, 5, C_T_TORCH_MID)
	_px(img, 9, 6, C_T_TORCH_OUT)
	return img

func _tower_sprite_star_circle() -> Image:
	var img := _new_image(96, 96)
	var cx := 48
	var cy := 48
	_tower_ring(img, cx, cy, 46, 43, C_T_GOLD_DARK)
	_tower_ring(img, cx, cy, 42, 40, C_T_GOLD)
	_tower_ring(img, cx, cy, 30, 28, C_T_GOLD_DARK)
	_tower_star_points(img, cx, cy, 38, 12, C_T_GOLD, 8)
	_tower_star_points(img, cx, cy, 16, 7, C_T_GOLD_LIGHT, 4)
	_disc(img, cx, cy, 9, C_T_GOLD_DARK)
	_disc(img, cx, cy, 7, C_T_GOLD)
	_disc(img, cx, cy, 3, C_T_GOLD_LIGHT)
	for p in range(8):
		var angle := float(p) * (PI * 2.0 / 8.0)
		var x := cx + int(round(cos(angle) * 34.0))
		var y := cy + int(round(sin(angle) * 34.0))
		_disc(img, x, y, 2, C_T_GOLD_LIGHT)
	return img

func _tower_sprite_waterfall() -> Image:
	var img := _new_image(32, 48)
	_rect(img, 4, 0, 6, 48, C_T_WALL_DARK)
	_rect(img, 22, 0, 6, 48, C_T_WALL_DARK)
	_rect(img, 4, 0, 2, 48, C_T_WALL)
	_rect(img, 22, 0, 2, 48, C_T_WALL)
	_rect(img, 10, 0, 12, 48, C_T_WATER)
	for xx in range(10, 22, 3):
		_rect(img, xx, 0, 1, 44, C_T_WATER_LIGHT)
		_rect(img, xx + 1, 0, 1, 46, C_T_WATER_FOAM)
	_rect(img, 6, 44, 20, 4, C_T_WATER_FOAM)
	_rect(img, 12, 2, 8, 2, C_T_WATER_DEEP)
	return img

func _tower_sprite_gear_mechanism() -> Image:
	var img := _new_image(32, 32)
	_disc(img, 16, 16, 13, C_T_OUTLINE)
	_disc(img, 16, 16, 11, C_T_STEEL)
	_disc(img, 16, 16, 8, C_T_STONE_DARK)
	_disc(img, 16, 16, 5, C_T_GOLD_DARK)
	_disc(img, 16, 16, 3, C_T_GOLD)
	for p in range(8):
		var angle := float(p) * (PI * 2.0 / 8.0)
		var x := 16 + int(round(cos(angle) * 13.0))
		var y := 16 + int(round(sin(angle) * 13.0))
		_disc(img, x, y, 2, C_T_OUTLINE)
		_px(img, x, y, C_T_STEEL)
	_px(img, 16, 16, C_T_GOLD_LIGHT)
	return img

func _tower_sprite_lever() -> Image:
	var img := _new_image(16, 24)
	_rect(img, 3, 20, 10, 3, C_T_OUTLINE)
	_rect(img, 4, 19, 8, 2, C_T_STONE)
	_rect(img, 7, 8, 2, 12, C_T_WOOD_DARK)
	_line(img, 8, 10, 12, 4, C_T_STEEL, 2)
	_disc(img, 12, 4, 3, C_T_OUTLINE)
	_disc(img, 12, 4, 2, C_T_GOLD)
	_px(img, 11, 3, C_T_GOLD_LIGHT)
	return img

func _tower_sprite_closed_door() -> Image:
	var img := _new_image(32, 32)
	_rect(img, 2, 2, 28, 29, C_T_OUTLINE)
	_rect(img, 4, 4, 24, 27, C_T_WOOD_DARK)
	_rect(img, 5, 5, 22, 25, C_T_WOOD)
	for yy in range(8, 30, 5):
		_line(img, 5, yy, 26, yy, C_T_WOOD_DARK)
	_rect(img, 4, 4, 24, 2, C_T_STEEL)
	_rect(img, 4, 28, 24, 2, C_T_STEEL)
	_rect(img, 14, 14, 4, 5, C_T_GOLD_DARK)
	_rect(img, 15, 15, 2, 3, C_T_GOLD)
	_px(img, 16, 16, C_T_OUTLINE)
	_rect(img, 24, 17, 2, 3, C_T_STEEL)
	return img

func _tower_sprite_chest() -> Image:
	var img := _new_image(16, 16)
	_rect(img, 2, 14, 12, 2, Color(0.05, 0.06, 0.1, 0.5))
	_rect(img, 2, 4, 12, 10, C_T_OUTLINE)
	_rect(img, 3, 5, 10, 8, C_T_WOOD)
	_rect(img, 3, 5, 10, 2, C_T_WOOD_DARK)
	_rect(img, 3, 5, 10, 1, C_T_GOLD)
	_rect(img, 7, 7, 2, 3, C_T_GOLD)
	_px(img, 8, 8, C_T_OUTLINE)
	_rect(img, 3, 12, 10, 1, C_T_WOOD_DARK)
	_px(img, 4, 6, C_T_BLUE_LIGHT)
	_px(img, 11, 6, C_T_BLUE_LIGHT)
	return img

func _tower_sprite_save_crystal() -> Image:
	var img := _new_image(24, 32)
	_rect(img, 6, 29, 12, 3, Color(0.05, 0.06, 0.1, 0.45))
	_rect(img, 5, 25, 14, 4, C_T_OUTLINE)
	_rect(img, 6, 25, 12, 3, C_T_STONE)
	_rect(img, 8, 20, 8, 5, C_T_STONE_DARK)
	_line(img, 8, 22, 8, 24, C_T_RUNE)
	_line(img, 15, 22, 15, 24, C_T_RUNE)
	# Кристалл.
	for i in range(16):
		var half := 1 + i / 3
		_line(img, 12 - half, 4 + i, 12 + half, 4 + i, C_T_CRYSTAL)
	_line(img, 12, 3, 12, 19, C_T_CRYSTAL_LIGHT)
	_line(img, 9, 8, 9, 16, C_T_CRYSTAL_DARK)
	_line(img, 15, 8, 15, 16, C_T_CRYSTAL_DARK)
	_rect(img, 11, 1, 2, 3, C_T_OUTLINE)
	_px(img, 12, 2, C_T_CRYSTAL_LIGHT)
	_disc(img, 12, 10, 2, C_T_CRYSTAL_LIGHT)
	return img

func _tower_sprite_blue_crystal() -> Image:
	var img := _new_image(16, 24)
	for i in range(18):
		var half := 1 + i / 4
		_line(img, 8 - half, 3 + i, 8 + half, 3 + i, C_T_CRYSTAL)
	_line(img, 8, 2, 8, 20, C_T_CRYSTAL_LIGHT)
	_line(img, 5, 8, 5, 16, C_T_CRYSTAL_DARK)
	_line(img, 11, 8, 11, 16, C_T_CRYSTAL_DARK)
	_px(img, 8, 21, C_T_CRYSTAL_LIGHT)
	_px(img, 7, 22, C_T_CRYSTAL)
	_px(img, 9, 22, C_T_CRYSTAL_DARK)
	return img

func _tower_sprite_spike_trap() -> Image:
	var img := _new_image(24, 16)
	_rect(img, 2, 12, 20, 3, C_T_OUTLINE)
	_rect(img, 3, 11, 18, 2, C_T_STONE_DARK)
	for i in range(4):
		var sx := 4 + i * 5
		_line(img, sx + 2, 3, sx, 11, C_T_STEEL)
		_line(img, sx + 2, 3, sx + 4, 11, C_T_STONE_LIGHT)
		_px(img, sx + 2, 3, C_T_STEEL)
		_rect(img, sx, 10, 5, 2, C_T_WALL_DARK)
	_px(img, 3, 13, C_T_CRACK)
	_px(img, 20, 13, C_T_CRACK)
	return img

func _tower_sprite_secret_wall() -> Image:
	var img := _new_image(32, 32)
	_rect(img, 1, 1, 30, 30, C_T_WALL)
	for yy in range(0, 32):
		for xx in range(0, 32):
			if xx == 0 or yy == 0 or xx == 31 or (yy == 31 and (xx < 4 or xx > 27)):
				_px(img, xx, yy, Color(0, 0, 0, 0))
			elif (xx + yy) % 17 == 0 and yy < 3:
				_px(img, xx, yy, Color(0, 0, 0, 0))
			elif yy == 31 and xx % 7 == 0:
				_px(img, xx, yy, Color(0, 0, 0, 0))
	for yy in range(0, 32, 6):
		_line(img, 0, yy, 31, yy, C_T_WALL_DARK)
		var shift := 0 if (yy / 6) % 2 == 0 else 5
		for xx in range(shift, 32, 10):
			_line(img, xx, yy, xx, yy + 5, C_T_WALL_DARK)
	_line(img, 12, 4, 16, 14, C_T_CRACK)
	_line(img, 16, 14, 14, 24, C_T_CRACK)
	_line(img, 16, 14, 22, 18, C_T_CRACK)
	_rect(img, 10, 18, 4, 5, C_T_STONE_DARK)
	_rect(img, 11, 19, 2, 3, C_T_GOLD_DARK)
	_px(img, 11, 20, C_T_RUNE)
	return img

func _tower_sprite_guardian_seal() -> Image:
	var img := _new_image(32, 32)
	_disc(img, 16, 16, 15, C_T_STONE_DARK)
	_tower_ring(img, 16, 16, 14, 11, C_T_GOLD_DARK)
	_tower_ring(img, 16, 16, 11, 9, C_T_GOLD)
	_tower_star_points(img, 16, 16, 9, 4, C_T_GOLD_LIGHT, 4)
	_disc(img, 16, 16, 4, C_T_GOLD_DARK)
	_disc(img, 16, 16, 2, C_T_GOLD_LIGHT)
	for p in range(4):
		var angle := float(p) * (PI * 2.0 / 4.0) + PI / 4.0
		_px(img, 16 + int(round(cos(angle) * 12.0)), 16 + int(round(sin(angle) * 12.0)), C_T_RUNE)
	return img

func _tower_sprite_statue_keeper() -> Image:
	var img := _new_image(32, 48)
	_rect(img, 4, 44, 24, 4, Color(0.05, 0.06, 0.1, 0.45))
	_rect(img, 6, 36, 20, 8, C_T_OUTLINE)
	_rect(img, 7, 36, 18, 7, C_T_STONE)
	_rect(img, 7, 36, 18, 2, C_T_STONE_LIGHT)
	# Статуя: мантия и меч.
	_rect(img, 10, 12, 12, 24, C_T_OUTLINE)
	_rect(img, 11, 13, 10, 22, C_T_STONE_DARK)
	_rect(img, 11, 13, 3, 22, C_T_STONE)
	_rect(img, 14, 4, 5, 9, C_T_OUTLINE)
	_rect(img, 15, 5, 3, 7, C_T_STONE_LIGHT)
	_rect(img, 13, 8, 7, 4, C_T_STONE_DARK)
	_rect(img, 22, 6, 3, 30, C_T_OUTLINE)
	_rect(img, 23, 7, 1, 28, C_T_STEEL)
	_rect(img, 20, 30, 7, 2, C_T_GOLD_DARK)
	_rect(img, 22, 30, 3, 2, C_T_GOLD)
	_px(img, 16, 9, C_T_CRYSTAL)
	return img

func _tower_sprite_archive_shelf() -> Image:
	var img := _new_image(32, 32)
	_rect(img, 2, 2, 28, 29, C_T_OUTLINE)
	_rect(img, 3, 3, 26, 27, C_T_WOOD_DARK)
	_rect(img, 4, 4, 24, 3, C_T_WOOD)
	_rect(img, 4, 13, 24, 2, C_T_WOOD)
	_rect(img, 4, 24, 24, 2, C_T_WOOD)
	var book_colors := [C_T_BLUE, C_T_RED, C_T_GOLD, C_T_TEAL, C_T_BLUE_LIGHT]
	for row in range(2):
		var base_y := 7 + row * 10
		for i in range(7):
			var bx := 5 + i * 3
			var color: Color = book_colors[(i + row * 2) % book_colors.size()]
			_rect(img, bx, base_y + (i % 2), 2, 6, color)
			_px(img, bx, base_y + 2 + (i % 2), C_T_CLOTH)
	_rect(img, 4, 28, 24, 3, C_T_WOOD_DARK)
	_px(img, 6, 29, C_T_GOLD)
	_px(img, 25, 29, C_T_GOLD)
	return img

func _tower_sprite_training_dummy() -> Image:
	var img := _new_image(24, 32)
	_rect(img, 6, 29, 12, 3, Color(0.05, 0.06, 0.1, 0.45))
	_rect(img, 10, 16, 4, 14, C_T_OUTLINE)
	_rect(img, 11, 16, 2, 13, C_T_WOOD)
	_rect(img, 4, 18, 16, 3, C_T_OUTLINE)
	_rect(img, 5, 18, 14, 2, C_T_WOOD_DARK)
	_disc(img, 12, 10, 8, C_T_OUTLINE)
	_disc(img, 12, 10, 7, C_T_CLOTH_DARK)
	_tower_ring(img, 12, 10, 6, 4, C_T_RED)
	_disc(img, 12, 10, 2, C_T_RED_DARK)
	_px(img, 12, 10, C_T_GOLD)
	return img

func _tower_sprite_camp_remains() -> Image:
	var img := _new_image(24, 16)
	_rect(img, 2, 13, 20, 2, Color(0.05, 0.06, 0.1, 0.45))
	_rect(img, 3, 5, 10, 9, C_T_OUTLINE)
	_rect(img, 4, 6, 8, 7, C_T_WOOD)
	_line(img, 4, 9, 11, 9, C_T_WOOD_DARK)
	_line(img, 7, 6, 7, 12, C_T_WOOD_DARK)
	_rect(img, 15, 8, 6, 6, C_T_OUTLINE)
	_rect(img, 16, 9, 4, 4, C_T_BLUE_DARK)
	_rect(img, 17, 10, 2, 2, C_T_GOLD)
	_line(img, 14, 4, 21, 7, C_T_BLUE)
	_line(img, 14, 5, 21, 8, C_T_BLUE_DARK)
	return img

func _tower_sprite_note_scroll() -> Image:
	var img := _new_image(16, 16)
	_rect(img, 2, 14, 12, 2, Color(0.05, 0.06, 0.1, 0.45))
	_rect(img, 3, 3, 10, 11, C_T_OUTLINE)
	_rect(img, 4, 4, 8, 9, C_T_CLOTH)
	_rect(img, 4, 4, 8, 2, C_T_CLOTH_DARK)
	for yy in range(7, 12, 2):
		_line(img, 5, yy, 10, yy, C_T_STONE_DARK)
	_px(img, 11, 4, C_T_GOLD)
	return img

func _tower_sprite_rubble() -> Image:
	var img := _new_image(16, 16)
	_rect(img, 2, 13, 12, 2, Color(0.05, 0.06, 0.1, 0.4))
	_disc(img, 6, 10, 4, C_T_OUTLINE)
	_disc(img, 6, 10, 3, C_T_STONE)
	_disc(img, 12, 11, 3, C_T_OUTLINE)
	_disc(img, 12, 11, 2, C_T_STONE_DARK)
	_disc(img, 9, 7, 2, C_T_WALL)
	_px(img, 5, 8, C_T_STONE_LIGHT)
	_px(img, 10, 6, C_T_MOSS)
	return img

func _tower_sprite_pillar() -> Image:
	var img := _new_image(16, 48)
	_rect(img, 1, 46, 14, 2, Color(0.05, 0.06, 0.1, 0.4))
	_rect(img, 1, 4, 14, 4, C_T_OUTLINE)
	_rect(img, 2, 5, 12, 2, C_T_WALL_TOP)
	_rect(img, 3, 8, 10, 36, C_T_OUTLINE)
	_rect(img, 4, 8, 8, 35, C_T_STONE)
	_rect(img, 5, 8, 2, 35, C_T_STONE_LIGHT)
	_rect(img, 10, 8, 2, 35, C_T_STONE_DARK)
	_rect(img, 2, 41, 12, 5, C_T_OUTLINE)
	_rect(img, 3, 42, 10, 3, C_T_WALL)
	_px(img, 6, 16, C_T_MOSS)
	_px(img, 5, 17, C_T_MOSS_DARK)
	_px(img, 7, 28, C_T_MOSS)
	_line(img, 1, 14, 14, 14, C_T_WALL_DARK)
	return img

func _creature_base_shadow(img: Image, y: int = 45) -> void:
	for yy in range(y, y + 3):
		for xx in range(10, 38):
			if (xx - 24) * (xx - 24) + (yy - (y + 1)) * (yy - (y + 1)) * 4 < 150:
				_px(img, xx, yy, Color(0.04, 0.05, 0.08, 0.45))

func _creature_sentinel_sprite() -> Image:
	var img := _new_image(48, 48)
	_creature_base_shadow(img)
	# Ноги-тумбы.
	_rect(img, 16, 34, 6, 11, C_T_OUTLINE)
	_rect(img, 17, 35, 4, 9, C_T_STONE)
	_rect(img, 26, 34, 6, 11, C_T_OUTLINE)
	_rect(img, 27, 35, 4, 9, C_T_STONE)
	# Корпус-голем.
	_rect(img, 14, 18, 20, 18, C_T_OUTLINE)
	_rect(img, 15, 19, 18, 16, C_T_FLOOR_DARK)
	_rect(img, 15, 19, 4, 16, C_T_STONE)
	_rect(img, 29, 20, 4, 14, C_T_WALL_DARK)
	_rect(img, 20, 24, 8, 6, C_T_STONE_DARK)
	_rect(img, 22, 26, 4, 2, C_T_RUNE)
	_px(img, 21, 25, C_T_RUNE)
	_px(img, 26, 28, C_T_RUNE)
	# Плечи и руки.
	_rect(img, 8, 20, 7, 10, C_T_OUTLINE)
	_rect(img, 9, 21, 5, 8, C_T_STONE)
	_rect(img, 33, 20, 7, 10, C_T_OUTLINE)
	_rect(img, 34, 21, 5, 8, C_T_STONE_DARK)
	_px(img, 11, 22, C_T_STONE_LIGHT)
	# Голова.
	_rect(img, 17, 8, 14, 11, C_T_OUTLINE)
	_rect(img, 18, 9, 12, 9, C_T_STONE)
	_rect(img, 18, 9, 12, 3, C_T_WALL)
	_rect(img, 20, 13, 3, 2, C_T_RUNE)
	_rect(img, 25, 13, 3, 2, C_T_RUNE)
	_px(img, 21, 13, C_T_CRYSTAL_LIGHT)
	_px(img, 26, 13, C_T_CRYSTAL_LIGHT)
	_px(img, 24, 19, C_T_OUTLINE)
	return img

func _creature_automaton_sprite() -> Image:
	var img := _new_image(48, 48)
	_creature_base_shadow(img)
	# Массивные ноги.
	_rect(img, 12, 34, 9, 11, C_T_OUTLINE)
	_rect(img, 13, 35, 7, 9, C_T_WALL)
	_rect(img, 27, 34, 9, 11, C_T_OUTLINE)
	_rect(img, 28, 35, 7, 9, C_T_WALL)
	# Массивный корпус.
	_rect(img, 10, 16, 28, 20, C_T_OUTLINE)
	_rect(img, 11, 17, 26, 18, C_T_STONE)
	_rect(img, 11, 17, 6, 18, C_T_STONE_LIGHT)
	_rect(img, 31, 18, 6, 16, C_T_STONE_DARK)
	_disc(img, 24, 26, 5, C_T_STONE_DARK)
	_disc(img, 24, 26, 3, C_T_GOLD_DARK)
	_rect(img, 23, 24, 2, 4, C_T_GOLD)
	_rect(img, 21, 26, 6, 2, C_T_GOLD)
	# Кулаки.
	_rect(img, 4, 22, 8, 12, C_T_OUTLINE)
	_rect(img, 5, 23, 6, 10, C_T_WALL)
	_rect(img, 36, 22, 8, 12, C_T_OUTLINE)
	_rect(img, 37, 23, 6, 10, C_T_WALL)
	_px(img, 7, 26, C_T_STONE_LIGHT)
	_px(img, 39, 26, C_T_STONE_LIGHT)
	# Голова-блок с руной.
	_rect(img, 16, 5, 16, 12, C_T_OUTLINE)
	_rect(img, 17, 6, 14, 10, C_T_WALL)
	_rect(img, 17, 6, 14, 3, C_T_WALL_TOP)
	_rect(img, 21, 10, 6, 4, C_T_STONE_DARK)
	_px(img, 22, 11, C_T_TORCH_CORE)
	_px(img, 25, 11, C_T_TORCH_CORE)
	_px(img, 23, 12, C_T_TORCH_MID)
	_px(img, 24, 12, C_T_TORCH_MID)
	# Трещины и мох.
	_line(img, 15, 20, 18, 24, C_T_CRACK)
	_px(img, 28, 17, C_T_MOSS)
	_px(img, 29, 18, C_T_MOSS_DARK)
	return img

func _creature_keeper_sprite() -> Image:
	var img := _new_image(48, 48)
	_creature_base_shadow(img)
	# Тёмная мантия-основа.
	_rect(img, 14, 16, 20, 29, C_T_OUTLINE)
	_rect(img, 15, 17, 18, 27, C_T_BLUE_DARK)
	_rect(img, 15, 17, 5, 27, C_T_BLUE)
	_rect(img, 29, 18, 4, 26, C_T_STONE_DARK)
	_rect(img, 20, 18, 8, 4, C_T_OUTLINE)
	# Золотые наплечники.
	_rect(img, 9, 16, 8, 7, C_T_OUTLINE)
	_rect(img, 10, 17, 6, 5, C_T_GOLD_DARK)
	_rect(img, 10, 17, 6, 2, C_T_GOLD)
	_rect(img, 31, 16, 8, 7, C_T_OUTLINE)
	_rect(img, 32, 17, 6, 5, C_T_GOLD_DARK)
	_rect(img, 32, 17, 6, 2, C_T_GOLD)
	# Капюшон-корона и светящиеся глаза.
	_rect(img, 16, 5, 16, 12, C_T_OUTLINE)
	_rect(img, 17, 6, 14, 11, C_T_STONE_DARK)
	_rect(img, 19, 9, 10, 7, C_T_ABYSS)
	_rect(img, 20, 11, 2, 2, C_T_CRYSTAL)
	_rect(img, 26, 11, 2, 2, C_T_CRYSTAL)
	_px(img, 20, 11, C_T_CRYSTAL_LIGHT)
	_px(img, 26, 11, C_T_CRYSTAL_LIGHT)
	for i in range(3):
		_rect(img, 19 + i * 5, 3, 2, 4, C_T_GOLD)
	# Меч Хранителя.
	_rect(img, 36, 10, 3, 28, C_T_OUTLINE)
	_rect(img, 37, 11, 1, 26, C_T_BEAM)
	_rect(img, 33, 36, 9, 3, C_T_GOLD_DARK)
	_rect(img, 35, 35, 5, 2, C_T_GOLD)
	_px(img, 37, 12, C_T_GOLD_LIGHT)
	# Печать на груди.
	_rect(img, 22, 24, 4, 4, C_T_GOLD)
	_px(img, 23, 25, C_T_GOLD_LIGHT)
	_px(img, 24, 26, C_T_GOLD_DARK)
	return img

# TOWER_ASSETS_END
