extends SceneTree
## build_citizen_assets.gd — оригинальные процедурные портреты авторских
## не-бойцов (этап N3a): content/citizens/<id>/portrait.png (48×48, RGBA8).
## Детерминированно от id: фон-панель (цвет редкости), силуэт, волосы, глаза,
## деталь-особенность. Без сторонних ассетов.
##
## Запуск:
##   Godot_v4.8-stable_win64.exe --headless --path . --script res://tools/build_citizen_assets.gd
## Проверка (без записи):
##   Godot_v4.8-stable_win64.exe --headless --path . --script res://tools/build_citizen_assets.gd -- --check

const CITIZENS_DIR := "res://content/citizens"
const SIZE := 48
const GENERATOR_ID := "tools/build_citizen_assets.gd"
const CITIZEN_IDS := ["cit_marfa", "cit_gundar", "cit_vesnyana", "cit_luka", "cit_terna", "cit_yan"]
const RARITY_BG := {"N": Color("3d4a5c"), "R": Color("4a3f6b")}
const SKIN_TONES := [Color("f0c8a0"), Color("d9a878"), Color("b98560"), Color("8d5f42")]
const HAIR_COLORS := [Color("2e2320"), Color("5a3a24"), Color("8a6a3a"), Color("b8b0a0"), Color("3a4a6a"), Color("6a2a2a")]
const CLOTH_COLORS := [Color("7a4a3a"), Color("3a5a7a"), Color("4a6a3a"), Color("6a5a3a"), Color("5a3a6a"), Color("3a6a6a")]

func _init() -> void:
	var check_only := false
	for arg in OS.get_cmdline_user_args():
		if String(arg) == "--check":
			check_only = true
	var outputs := {}
	for citizen_id in CITIZEN_IDS:
		var image := _build_portrait(citizen_id)
		outputs["%s/%s/portrait.png" % [CITIZENS_DIR, citizen_id]] = image.save_png_to_buffer()
	if check_only:
		quit(_run_check(outputs))
		return
	var written := 0
	for path in outputs.keys():
		var dir_path := String(path).get_base_dir()
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir_path))
		var file := FileAccess.open(String(path), FileAccess.WRITE)
		if file == null:
			printerr("Citizen assets: unable to write %s" % String(path))
			quit(1)
			return
		file.store_buffer(outputs[path])
		file.close()
		written += 1
	quit(_run_check(outputs) if written > 0 else 1)
	print("Citizen assets saved: %d files (%s)" % [written, GENERATOR_ID])

func _run_check(outputs: Dictionary) -> int:
	var missing := 0
	var outdated := 0
	for path in outputs.keys():
		var global_path := ProjectSettings.globalize_path(String(path))
		if not FileAccess.file_exists(global_path):
			printerr("Citizen assets check: missing %s" % String(path))
			missing += 1
			continue
		if FileAccess.get_file_as_bytes(global_path) != outputs[path]:
			printerr("Citizen assets check: outdated %s" % String(path))
			outdated += 1
	if missing > 0 or outdated > 0:
		printerr("Citizen assets check FAILED: %d missing, %d outdated (run %s)" % [missing, outdated, GENERATOR_ID])
		return 1
	print("Citizen assets check passed: %d files (%s)" % [outputs.size(), GENERATOR_ID])
	return 0

func _build_portrait(citizen_id: String) -> Image:
	var hash_value := _stable_hash(citizen_id)
	var image := Image.create(SIZE, SIZE, false, Image.FORMAT_RGBA8)
	var bg: Color = RARITY_BG["R"] if (hash_value & 3) == 0 else RARITY_BG["N"]
	_fill(image, bg)
	# Рамка и внутренняя панель.
	_rect(image, 0, 0, SIZE, 1, Color("1a2030"))
	_rect(image, 0, SIZE - 1, SIZE, 1, Color("1a2030"))
	_rect(image, 0, 0, 1, SIZE, Color("1a2030"))
	_rect(image, SIZE - 1, 0, 1, SIZE, Color("1a2030"))
	_rect(image, 3, 3, SIZE - 6, SIZE - 6, bg.lightened(0.12))
	# Плечи и одежда.
	var cloth: Color = CLOTH_COLORS[(hash_value >> 4) % CLOTH_COLORS.size()]
	_rect(image, 10, 34, 28, 12, cloth)
	_rect(image, 14, 34, 20, 3, cloth.lightened(0.2))
	_rect(image, 23, 36, 2, 10, cloth.darkened(0.25))
	# Шея и голова.
	var skin: Color = SKIN_TONES[(hash_value >> 7) % SKIN_TONES.size()]
	_rect(image, 21, 30, 6, 5, skin.darkened(0.12))
	_rect(image, 17, 13, 14, 18, skin)
	_rect(image, 18, 31, 12, 2, skin.darkened(0.2))
	_rect(image, 15, 18, 2, 6, skin)
	_rect(image, 31, 18, 2, 6, skin)
	# Волосы.
	var hair: Color = HAIR_COLORS[(hash_value >> 10) % HAIR_COLORS.size()]
	_rect(image, 15, 9, 18, 9, hair)
	_rect(image, 14, 12, 3, 12, hair)
	_rect(image, 31, 12, 3, 12, hair)
	_rect(image, 17, 8, 14, 2, hair.lightened(0.15))
	# Глаза и брови.
	var eye: Color = Color("1c2430")
	_rect(image, 19, 21, 3, 2, eye)
	_rect(image, 26, 21, 3, 2, eye)
	_rect(image, 19, 19, 4, 1, hair.darkened(0.1))
	_rect(image, 25, 19, 4, 1, hair.darkened(0.1))
	# Рот.
	_rect(image, 21, 27, 6, 1, skin.darkened(0.35))
	# Деталь-особенность (румянец/бакенбарды/повязка — по hash).
	var accent: Color = Color("d87a6a")
	match hash_value % 3:
		0:
			_rect(image, 17, 24, 2, 1, accent)
			_rect(image, 29, 24, 2, 1, accent)
		1:
			_rect(image, 17, 25, 2, 3, hair)
			_rect(image, 29, 25, 2, 3, hair)
		_:
			_rect(image, 16, 14, 16, 1, Color("e8dcc0"))
	# Блик.
	_rect(image, 4, 4, 2, 2, bg.lightened(0.35))
	return image

func _stable_hash(text: String) -> int:
	var h := 2166136261
	for index in range(text.length()):
		h = h ^ text.unicode_at(index)
		h = (h * 16777619) & 0xFFFFFFFF
	return h & 0x7fffffff

func _fill(image: Image, color: Color) -> void:
	for y in range(SIZE):
		for x in range(SIZE):
			image.set_pixel(x, y, color)

func _rect(image: Image, x: int, y: int, w: int, h: int, color: Color) -> void:
	for py in range(maxi(0, y), mini(SIZE, y + h)):
		for px in range(maxi(0, x), mini(SIZE, x + w)):
			image.set_pixel(px, py, color)
