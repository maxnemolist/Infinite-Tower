extends SceneTree
## Офлайн-генератор игрового комплекта авторского героя
## (этап H1: эталон; этап H2: концепт-пакет владельца — docs/AUTHORED_HEROES.md).
## Герой — Магнус (content/heroes/magnus): гифф-паладин, 5★/SSR.
##
## Запуск из корня проекта (для побайтового `--check` identity используется
## Godot 4.8-stable: LANCZOS-ресайз и PNG-энкодер могут отличаться в других версиях):
##   Godot_v4.8-stable_win64.exe --headless --path . --script res://tools/build_hero_assets.gd
## Проверка актуальности БЕЗ записи (exit 1 при расхождении/отсутствии файла):
##   Godot_v4.8-stable_win64.exe --headless --path . --script res://tools/build_hero_assets.gd -- --check
## Запись также удаляет известные устаревшие файлы (H1: blade_strike.wav/cast_arcane.wav и их .import).
##
## Что создаётся (40 файлов):
##   identity/full_art.png  — 480x519 из исходника владельца docs/art/magnus/identity/magnus_full_art.png
##                            (уменьшение LANCZOS, пропорции исходника 1206x1305 сохранены);
##   identity/portrait.png  — 64x64: кроп головы/бюста из исходника владельца (прозрачный фон);
##   identity/card.png      — 96x128: сине-золотая рамка карточки + персонаж из исходника (fit по аспекту);
##   identity/icon.png      — 24x24: голова-эмблема из исходника владельца;
##   sprites/{idle 4, walk 6, attack 5, skill 6, hurt 2, death 5}/NNN.png — 48x48, RGBA, прозрачный фон,
##                            оригинальная процедурная пиксельная графика в образе концепта:
##                            лев-гифф, грива, серебряные латы с золотом, синяя накидка/табард,
##                            белый меховой воротник, двуручный молот со светящейся звездой,
##                            золотой щит веры/аура в skill;
##   audio/voice/*.wav, audio/effects/*.wav — синтезированные заглушки (не запись голоса),
##                            16-bit PCM mono 22050 Hz, детерминированно.
## Данные (hero.json, animations/animations.json, dialogue/*.json) пишутся вручную и
## проверяются валидатором tools/validate_content.gd; этот инструмент отвечает за бинарные ресурсы.
## Runtime на tools/ не ссылается: игра читает только content/heroes/magnus/.
## Исходники владельца лежат в docs/art/magnus/ (docs/* исключён из экспорта, .gdignore).

const HERO_DIR := "res://content/heroes/magnus"
const SOURCE_FULL_ART := "res://docs/art/magnus/identity/magnus_full_art.png"
const FULL_ART_WIDTH := 480
const FULL_ART_HEIGHT := 519
const FRAME_SIZE := 48
const FEET_Y := 46
const GENERATOR_ID := "tools/build_hero_assets.gd"

# --- Исходник владельца: области кропа (координаты в 1206x1305) ---------------
const PORTRAIT_CROP := Rect2i(400, 10, 400, 400)
const ICON_CROP := Rect2i(490, 10, 260, 280)
const CHARACTER_CROP := Rect2i(6, 6, 1196, 1292)

# --- Палитра (совпадает с identity.appearance.palette в hero.json) -----------
const C_OUTLINE := Color("1c1524")
const C_FUR := Color("c98a3a")
const C_FUR_LIGHT := Color("e8b25e")
const C_FUR_DARK := Color("8f5a24")
const C_FACE := Color("dba355")
const C_MUZZLE := Color("f2cf96")
const C_NOSE := Color("3a2418")
const C_EYE := Color("ffd24a")
const C_STEEL := Color("c6ccd8")
const C_STEEL_LIGHT := Color("eef2f7")
const C_STEEL_DARK := Color("8a93a3")
const C_STEEL_SHADE := Color("5c6474")
const C_GOLD := Color("f0bf4a")
const C_GOLD_DARK := Color("a9782a")
const C_GOLD_LIGHT := Color("ffe08a")
const C_BLUE := Color("2f55ad")
const C_BLUE_LIGHT := Color("4d78d8")
const C_BLUE_DARK := Color("1d3168")
const C_COLLAR := Color("f1e8d8")
const C_COLLAR_SHADE := Color("cbbfa9")
const C_LEATHER := Color("6b4630")
const C_LEATHER_DARK := Color("44291c")
const C_BOOT := Color("5a3926")
const C_WOOD := Color("7a5232")
const C_GLOW := Color("ffe27a")
const C_GLOW_LIGHT := Color("fff6c8")
const C_HURT := Color("ff6b6b")
const C_SHADOW := Color(0.06, 0.07, 0.10, 0.55)

const ANIMATION_COUNTS := {
	"idle": 4,
	"walk": 6,
	"attack": 5,
	"skill": 6,
	"hurt": 2,
	"death": 5,
}

const VOICE_SPECS := [
	{"file": "line_intro_01.wav", "kind": "voice", "dur": 0.50, "f0": 132.0, "f1": 116.0, "syllables": 4},
	{"file": "line_battle_01.wav", "kind": "voice", "dur": 0.36, "f0": 148.0, "f1": 122.0, "syllables": 3},
	{"file": "line_story_01.wav", "kind": "voice", "dur": 0.56, "f0": 118.0, "f1": 104.0, "syllables": 4},
	{"file": "cast_light.wav", "kind": "effect_sweep", "dur": 0.46, "f0": 280.0, "f1": 1180.0},
	{"file": "hammer_strike.wav", "kind": "effect_hit", "dur": 0.26, "f0": 140.0, "f1": 52.0},
	{"file": "hurt_01.wav", "kind": "effect_sweep", "dur": 0.22, "f0": 310.0, "f1": 120.0},
	{"file": "step_01.wav", "kind": "effect_hit", "dur": 0.12, "f0": 90.0, "f1": 55.0},
	{"file": "death_01.wav", "kind": "effect_sweep", "dur": 0.50, "f0": 190.0, "f1": 60.0},
]

# Устаревшие файлы H1 (удаляются при записи, чтобы не оставались сироты).
const OBSOLETE_FILES := [
	HERO_DIR + "/audio/effects/blade_strike.wav",
	HERO_DIR + "/audio/effects/blade_strike.wav.import",
	HERO_DIR + "/audio/effects/cast_arcane.wav",
	HERO_DIR + "/audio/effects/cast_arcane.wav.import",
]

func _init() -> void:
	var check_only := false
	for arg in OS.get_cmdline_user_args():
		if String(arg) == "--check":
			check_only = true
	var outputs := _build_outputs()
	if outputs.is_empty():
		printerr("Hero assets build failed: owner source art unavailable (%s)" % SOURCE_FULL_ART)
		quit(1)
		return
	if check_only:
		quit(_run_check(outputs))
		return
	var write_code := _write_outputs(outputs)
	if write_code != 0:
		quit(write_code)
		return
	print("Hero assets saved: %d files under %s (%s)" % [outputs.size(), HERO_DIR, GENERATOR_ID])
	quit(_run_check(outputs))

func _build_outputs() -> Dictionary:
	var source := _load_source_art()
	if source == null:
		return {}
	var outputs := {}
	outputs[HERO_DIR + "/identity/portrait.png"] = _portrait_image(source).save_png_to_buffer()
	outputs[HERO_DIR + "/identity/card.png"] = _card_image(source).save_png_to_buffer()
	outputs[HERO_DIR + "/identity/full_art.png"] = _full_art_image(source).save_png_to_buffer()
	outputs[HERO_DIR + "/identity/icon.png"] = _icon_image(source).save_png_to_buffer()
	for anim_name in ANIMATION_COUNTS.keys():
		var count := int(ANIMATION_COUNTS[anim_name])
		for index in range(count):
			var img := _frame_image(String(anim_name), index)
			outputs[HERO_DIR + "/sprites/%s/%03d.png" % [String(anim_name), index]] = img.save_png_to_buffer()
	for spec in VOICE_SPECS:
		var sub := "voice" if String(spec["kind"]).begins_with("voice") else "effects"
		outputs[HERO_DIR + "/audio/%s/%s" % [sub, String(spec["file"])]] = _wav_bytes(_synth(spec))
	return outputs

func _load_source_art() -> Image:
	if not FileAccess.file_exists(SOURCE_FULL_ART):
		return null
	var bytes := FileAccess.get_file_as_bytes(SOURCE_FULL_ART)
	if bytes.is_empty():
		return null
	var img := Image.new()
	if img.load_png_from_buffer(bytes) != OK:
		return null
	if img.get_format() != Image.FORMAT_RGBA8:
		img.convert(Image.FORMAT_RGBA8)
	return img

func _write_outputs(outputs: Dictionary) -> int:
	for obsolete_path in OBSOLETE_FILES:
		var obsolete_abs := ProjectSettings.globalize_path(String(obsolete_path))
		if FileAccess.file_exists(String(obsolete_path)):
			DirAccess.remove_absolute(obsolete_abs)
	var paths := outputs.keys()
	paths.sort()
	for raw_path in paths:
		var path := String(raw_path)
		var dir_error := DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(path.get_base_dir()))
		if dir_error != OK and DirAccess.open(path.get_base_dir()) == null:
			printerr("Hero assets build failed: unable to create directory for %s (error %d)" % [path, dir_error])
			return 1
		var buffer: PackedByteArray = outputs[raw_path]
		if buffer.is_empty():
			printerr("Hero assets build failed: empty payload for %s" % path)
			return 1
		var file := FileAccess.open(path, FileAccess.WRITE)
		if file == null:
			printerr("Hero assets build failed: unable to write %s (error %d)" % [path, FileAccess.get_open_error()])
			return 1
		file.store_buffer(buffer)
		file.close()
	return 0

func _run_check(outputs: Dictionary) -> int:
	var failures := 0
	var paths := outputs.keys()
	paths.sort()
	for raw_path in paths:
		var path := String(raw_path)
		var expected: PackedByteArray = outputs[raw_path]
		if not FileAccess.file_exists(path):
			printerr("Hero assets check failed: missing file %s" % path)
			failures += 1
			continue
		var actual := FileAccess.get_file_as_bytes(path)
		if actual != expected:
			printerr("Hero assets check failed: content differs for %s (%d bytes vs expected %d)" % [path, actual.size(), expected.size()])
			failures += 1
	# Лишние/устаревшие бинарные ресурсы в каталогах героя (кроме .import sidecar).
	var checked_dirs := {}
	for raw_path in paths:
		var dir_path := String(raw_path).get_base_dir()
		if not checked_dirs.has(dir_path):
			checked_dirs[dir_path] = true
			for file_name in _list_binary_files(dir_path):
				var unexpected := dir_path.path_join(file_name)
				if not outputs.has(unexpected):
					printerr("Hero assets check failed: unexpected file %s" % unexpected)
					failures += 1
	if failures > 0:
		printerr("Hero assets check FAILED: %d mismatches. Regenerate with %s" % [failures, GENERATOR_ID])
		return 1
	print("Hero assets check passed: %d files match generator (%s)" % [outputs.size(), GENERATOR_ID])
	return 0

func _list_binary_files(dir_path: String) -> Array[String]:
	var result: Array[String] = []
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return result
	dir.list_dir_begin()
	var entry_name := dir.get_next()
	while not entry_name.is_empty():
		if not dir.current_is_dir() and not entry_name.begins_with("."):
			var lower := entry_name.to_lower()
			if lower.ends_with(".png") or lower.ends_with(".wav") or lower.ends_with(".ogg"):
				result.append(entry_name)
		entry_name = dir.get_next()
	dir.list_dir_end()
	result.sort()
	return result

# =============================================================================
# Примитивы пиксельной графики
# =============================================================================

func _new_image(w: int, h: int) -> Image:
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	return img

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
	var x := x0
	var y := y0
	while true:
		if thick <= 1:
			_px(img, x, y, color)
		else:
			_rect(img, x - int(thick / 2), y - int(thick / 2), thick, thick, color)
		if x == x1 and y == y1:
			break
		var e2 := 2 * err
		if e2 >= dy:
			err += dy
			x += sx
		if e2 <= dx:
			err += dx
			y += sy

func _disc(img: Image, cx: int, cy: int, r: int, color: Color) -> void:
	for yy in range(cy - r, cy + r + 1):
		for xx in range(cx - r, cx + r + 1):
			var dx := xx - cx
			var dy := yy - cy
			if dx * dx + dy * dy <= r * r:
				_px(img, xx, yy, color)

func _ellipse_ring(img: Image, cx: int, cy: int, rx: int, ry: int, color: Color, step: int = 1, thick: int = 1, from_deg: float = 0.0, to_deg: float = 360.0) -> void:
	var steps := maxi(48, (rx + ry) * 6)
	var span := to_deg - from_deg
	var limit := int(float(steps) * absf(span) / 360.0)
	for i in range(0, limit, maxi(1, step)):
		var angle := deg_to_rad(from_deg + span * float(i) / float(maxi(1, limit)))
		var x := cx + int(round(float(rx) * cos(angle)))
		var y := cy + int(round(float(ry) * sin(angle)))
		if thick <= 1:
			_px(img, x, y, color)
		else:
			_rect(img, x - int(thick / 2), y - int(thick / 2), thick, thick, color)

func _draw_arc(img: Image, cx: int, cy: int, r: int, from_deg: float, to_deg: float, color: Color, thick: int = 1) -> void:
	var steps := int(maxf(4.0, absf(to_deg - from_deg)))
	for i in range(steps + 1):
		var deg := from_deg + (to_deg - from_deg) * float(i) / float(steps)
		var rad := deg_to_rad(deg)
		var x := cx + int(round(cos(rad) * float(r)))
		var y := cy + int(round(sin(rad) * float(r)))
		if thick <= 1:
			_px(img, x, y, color)
		else:
			_rect(img, x - int(thick / 2), y - int(thick / 2), thick, thick, color)

func _dim(color: Color, dimmed: bool) -> Color:
	if not dimmed:
		return color
	return Color(color.r * 0.52, color.g * 0.52, color.b * 0.58, color.a)

# =============================================================================
# 48x48 кадры спрайта: Магнус — гифф-паладин (концепт владельца, H2)
# =============================================================================

func _frame_image(anim_name: String, index: int) -> Image:
	var img := _new_image(FRAME_SIZE, FRAME_SIZE)
	match anim_name:
		"idle":
			_draw_knight(img, {
				"bob": 1 if index == 2 or index == 3 else 0,
				"cape_sway": [0, 1, 1, 0][index],
				"blink": index == 3,
				"glow": [1, 2, 1, 2][index],
			})
			if index == 1:
				_px(img, 40, 9, C_GLOW_LIGHT)
				_px(img, 43, 15, C_GLOW)
			elif index == 3:
				_px(img, 42, 8, C_GLOW)
		"walk":
			_draw_walk(img, index)
		"attack":
			_draw_attack(img, index)
		"skill":
			_draw_skill(img, index)
		"hurt":
			_draw_hurt(img, index)
		"death":
			_draw_death(img, index)
	return img

func _draw_knight(img: Image, o: Dictionary) -> void:
	var bob := int(o.get("bob", 0))
	var lean := int(o.get("lean", 0))
	var ldx := int(o.get("leg_l_dx", 0))
	var rdx := int(o.get("leg_r_dx", 0))
	var llift := int(o.get("leg_l_lift", 0))
	var rlift := int(o.get("leg_r_lift", 0))
	var sway := int(o.get("cape_sway", 0))
	var hammer_deg := float(o.get("hammer_deg", -74.0))
	var hammer_len := int(o.get("hammer_len", 15))
	var hand_dx := int(o.get("hand_dx", 0))
	var hand_dy := int(o.get("hand_dy", 0))
	var arm_out := bool(o.get("arm_out", false))
	var blink := bool(o.get("blink", false))
	var hurt := bool(o.get("hurt", false))
	var glow := int(o.get("glow", 1))
	var dim := bool(o.get("dim", false))
	var cx := 24 + lean
	var top := bob

	var fur := _dim(C_FUR, dim)
	var fur_light := _dim(C_FUR_LIGHT, dim)
	var fur_dark := _dim(C_FUR_DARK, dim)
	var face := _dim(C_FACE, dim)
	var muzzle := _dim(C_MUZZLE, dim)
	var nose := _dim(C_NOSE, dim)
	var eye := _dim(C_EYE, dim)
	var steel := _dim(C_STEEL, dim)
	var steel_light := _dim(C_STEEL_LIGHT, dim)
	var steel_dark := _dim(C_STEEL_DARK, dim)
	var gold := _dim(C_GOLD, dim)
	var gold_dark := _dim(C_GOLD_DARK, dim)
	var blue := _dim(C_BLUE, dim)
	var blue_light := _dim(C_BLUE_LIGHT, dim)
	var blue_dark := _dim(C_BLUE_DARK, dim)
	var collar := _dim(C_COLLAR, dim)
	var collar_shade := _dim(C_COLLAR_SHADE, dim)
	var leather := _dim(C_LEATHER, dim)
	var leather_dark := _dim(C_LEATHER_DARK, dim)
	var boot := _dim(C_BOOT, dim)

	# --- Плащ за спиной (синий с золотой каймой) ---
	for i in range(0, 24):
		var y := 18 + top + i
		if y > 44:
			break
		var spread := int(i / 4)
		var left := cx - 8 - spread - maxi(0, sway)
		if sway < 0:
			left = cx - 8 - spread - sway
		var right := cx - 5
		if i >= 3:
			_rect(img, left, y, right - left + 1, 1, blue_dark if i < 15 else blue)
			if i >= 3 and i < 19:
				_px(img, left + 1, y, blue)
		# золотая кайма внизу плаща
		if i >= 20 and i <= 22:
			_rect(img, left, y, right - left + 1, 1, gold_dark)
			_px(img, left + 1, y, gold)
	# правый край плаща (за рукой/молотом)
	_rect(img, cx + 5, 19 + top, 4, 12, blue_dark)

	# --- Ноги (поножи, наколенники, сапоги) ---
	_draw_leg(img, cx - 5 + ldx, llift, steel, steel_light, steel_dark, gold_dark, boot, leather_dark)
	_draw_leg(img, cx + 2 + rdx, rlift, steel, steel_light, steel_dark, gold_dark, boot, leather_dark)

	# --- Табард (синяя ткань с золотой звездой) ---
	_rect(img, cx - 3, 33 + top, 7, 7, blue)
	_rect(img, cx - 3, 33 + top, 1, 7, gold_dark)
	_rect(img, cx + 3, 33 + top, 1, 7, gold_dark)
	_rect(img, cx - 2, 39 + top, 5, 1, gold)
	_px(img, cx, 40 + top, gold_dark)
	_px(img, cx, 35 + top, gold)
	_px(img, cx - 1, 36 + top, gold_dark)
	_px(img, cx + 1, 36 + top, gold_dark)

	# --- Торс: серебряные латы ---
	_rect(img, cx - 6, 19 + top, 13, 13, steel)
	_rect(img, cx - 6, 21 + top, 2, 7, steel_light)
	_rect(img, cx + 5, 22 + top, 2, 9, steel_dark)
	_rect(img, cx - 6, 19 + top, 13, 1, gold_dark)
	_px(img, cx - 4, 19 + top, gold)
	_px(img, cx + 3, 19 + top, gold)
	# Синий нагрудник/табард с золотой звездой
	_rect(img, cx - 3, 21 + top, 7, 10, blue)
	_rect(img, cx - 3, 21 + top, 1, 10, gold_dark)
	_rect(img, cx + 3, 21 + top, 1, 10, gold_dark)
	_px(img, cx, 22 + top, gold)
	_rect(img, cx - 1, 23 + top, 3, 1, gold)
	_px(img, cx, 24 + top, _dim(C_GOLD_LIGHT, dim))
	_rect(img, cx - 1, 25 + top, 3, 1, gold_dark)
	_px(img, cx, 26 + top, gold)
	# Пояс с пряжкой и сумка
	_rect(img, cx - 6, 30 + top, 13, 2, leather)
	_rect(img, cx - 1, 30 + top, 3, 2, gold)
	_px(img, cx, 30 + top, _dim(C_GOLD_LIGHT, dim))
	_rect(img, cx - 8, 30 + top, 3, 4, leather)
	_rect(img, cx - 8, 30 + top, 3, 1, leather_dark)
	_px(img, cx - 7, 32 + top, gold_dark)

	# --- Наплечники ---
	_rect(img, cx - 10, 18 + top, 5, 2, steel_light)
	_rect(img, cx - 11, 20 + top, 6, 4, steel)
	_rect(img, cx - 11, 20 + top, 1, 4, steel_dark)
	_rect(img, cx - 11, 23 + top, 6, 1, gold_dark)
	_px(img, cx - 9, 23 + top, gold)
	_rect(img, cx + 6, 18 + top, 5, 2, steel_light)
	_rect(img, cx + 6, 20 + top, 6, 4, steel)
	_rect(img, cx + 11, 20 + top, 1, 4, steel_dark)
	_rect(img, cx + 6, 23 + top, 6, 1, gold_dark)
	_px(img, cx + 8, 23 + top, gold)

	# --- Белый меховой воротник ---
	_rect(img, cx - 6, 15 + top, 12, 3, collar)
	_rect(img, cx - 7, 16 + top, 2, 2, collar)
	_rect(img, cx + 5, 16 + top, 2, 2, collar)
	_rect(img, cx - 6, 17 + top, 12, 1, collar_shade)
	_px(img, cx - 4, 15 + top, collar_shade)
	_px(img, cx + 2, 15 + top, collar_shade)
	_px(img, cx - 7, 17 + top, collar_shade)
	_px(img, cx + 6, 17 + top, collar_shade)

	# --- Левая рука ---
	if arm_out:
		_rect(img, cx - 14, 22 + top, 4, 3, steel)
		_rect(img, cx - 15, 21 + top, 3, 3, steel_dark)
		_px(img, cx - 14, 21 + top, gold_dark)
		_rect(img, cx - 11, 24 + top, 3, 3, steel)
	else:
		_rect(img, cx - 10, 24 + top, 3, 6, steel)
		_rect(img, cx - 10, 24 + top, 1, 6, steel_light)
		_rect(img, cx - 11, 30 + top, 3, 3, steel_dark)
		_px(img, cx - 10, 30 + top, gold_dark)

	# --- Правая рука с молотом ---
	var hand_x := cx + 11 + hand_dx
	var hand_y := 30 + top + hand_dy
	_line(img, cx + 8, 25 + top, hand_x, hand_y, steel, 3)
	_line(img, cx + 8, 25 + top, hand_x, hand_y, steel_light, 1)
	_draw_hammer(img, hand_x, hand_y, hammer_deg, hammer_len, glow, dim)
	_rect(img, hand_x - 1, hand_y - 1, 3, 3, steel_dark)
	_px(img, hand_x, hand_y - 1, gold_dark)
	_px(img, hand_x - 1, hand_y, steel_light)

	# --- Голова льва: грива, морда, янтарные глаза ---
	_draw_lion_head(img, cx, 11 + top, fur, fur_light, fur_dark, face, muzzle, nose, eye, blink or hurt or dim)

func _draw_leg(img: Image, x0: int, lift: int, steel: Color, steel_light: Color, steel_dark: Color, gold_dark: Color, boot: Color, leather_dark: Color) -> void:
	var foot_bottom := 45 - lift
	var greave_top := 33
	var greave_bottom := foot_bottom - 2
	if greave_bottom < greave_top:
		greave_bottom = greave_top
	_rect(img, x0, greave_top, 4, greave_bottom - greave_top, steel)
	_rect(img, x0, greave_top, 1, greave_bottom - greave_top, steel_light)
	_rect(img, x0 + 3, greave_top, 1, greave_bottom - greave_top, steel_dark)
	_rect(img, x0, 37, 4, 1, gold_dark)
	_px(img, x0 + 1, 37, steel_light)
	# Сапог
	_rect(img, x0 - 1, foot_bottom - 2, 5, 2, boot)
	_rect(img, x0 - 1, foot_bottom, 5, 1, leather_dark)
	_px(img, x0, foot_bottom - 2, Color("7a5236"))
	_px(img, x0 + 3, foot_bottom - 1, gold_dark)

func _draw_lion_head(img: Image, hx: int, cy: int, fur: Color, fur_light: Color, fur_dark: Color, face: Color, muzzle: Color, nose: Color, eye: Color, eyes_closed: bool) -> void:
	# Грива (диск + рваные пряди по краю)
	_disc(img, hx, cy, 7, fur)
	for i in range(12):
		var ang := TAU * float(i) / 12.0 + 0.26
		var px := hx + int(round(cos(ang) * 7.6))
		var py := cy + int(round(sin(ang) * 7.6))
		if py > cy + 6:
			continue
		_px(img, px, py, fur_light if i % 3 == 0 else fur_dark)
	# Пряди сверху и по бокам
	_px(img, hx - 5, cy - 7, fur_light)
	_px(img, hx - 2, cy - 8, fur)
	_px(img, hx + 2, cy - 8, fur_light)
	_px(img, hx + 5, cy - 6, fur_dark)
	_px(img, hx - 8, cy - 1, fur_dark)
	_px(img, hx - 8, cy + 3, fur_light)
	_px(img, hx + 7, cy - 2, fur_light)
	# Уши
	_rect(img, hx - 7, cy - 5, 2, 2, fur)
	_px(img, hx - 7, cy - 4, fur_dark)
	_rect(img, hx + 6, cy - 6, 2, 2, fur)
	_px(img, hx + 6, cy - 5, fur_dark)
	# Тёмный внутренний контур вокруг морды
	_disc(img, hx, cy, 5, fur_dark)
	# Морда (светлее) — 3/4 вправо
	_rect(img, hx - 2, cy - 4, 5, 1, face)
	_rect(img, hx - 3, cy - 3, 7, 7, face)
	_rect(img, hx - 2, cy + 4, 5, 1, face)
	# Щека/скула
	_px(img, hx - 3, cy + 1, fur_light)
	# Муфта/морда
	_rect(img, hx - 1, cy, 6, 4, muzzle)
	_rect(img, hx, cy + 3, 5, 1, muzzle)
	# Нос и рот
	_rect(img, hx + 2, cy, 2, 1, nose)
	_rect(img, hx + 1, cy + 3, 4, 1, fur_dark)
	_px(img, hx + 3, cy + 3, nose)
	# Борода-кисточка под мордой
	_rect(img, hx, cy + 5, 4, 2, fur)
	_px(img, hx + 1, cy + 5, fur_light)
	_px(img, hx + 3, cy + 6, fur_dark)
	# Брови
	_rect(img, hx - 3, cy - 2, 2, 1, fur_dark)
	_rect(img, hx + 1, cy - 3, 2, 1, fur_dark)
	# Глаза (янтарные)
	if eyes_closed:
		_rect(img, hx - 3, cy - 1, 2, 1, C_OUTLINE)
		_rect(img, hx + 1, cy - 2, 2, 1, C_OUTLINE)
	else:
		_rect(img, hx - 3, cy - 1, 2, 1, eye)
		_rect(img, hx + 1, cy - 2, 2, 1, eye)
		_px(img, hx - 3, cy - 2, C_OUTLINE)
		_px(img, hx + 1, cy - 3, C_OUTLINE)
		_px(img, hx - 2, cy - 1, C_GLOW_LIGHT)
		_px(img, hx + 2, cy - 2, C_GLOW_LIGHT)

func _draw_hammer(img: Image, hand_x: int, hand_y: int, deg: float, length: int, glow: int, dim: bool = false) -> void:
	var rad := deg_to_rad(deg)
	var dir_x := cos(rad)
	var dir_y := sin(rad)
	var head_cx := hand_x + int(round(dir_x * float(length)))
	var head_cy := hand_y + int(round(dir_y * float(length)))
	var wood := _dim(C_WOOD, dim)
	var steel := _dim(C_STEEL, dim)
	var steel_light := _dim(C_STEEL_LIGHT, dim)
	var steel_dark := _dim(C_STEEL_DARK, dim)
	var gold := _dim(C_GOLD, dim)
	var gold_dark := _dim(C_GOLD_DARK, dim)
	var glow_col := _dim(C_GLOW, dim)
	var glow_light := _dim(C_GLOW_LIGHT, dim)
	# Рукоять (дерево с золотыми кольцами) и навершие
	_line(img, hand_x, hand_y, head_cx, head_cy, wood, 2)
	_line(img, hand_x, hand_y, head_cx, head_cy, _dim(C_LEATHER_DARK, dim), 1)
	var pommel_x := hand_x - int(round(dir_x * 3.0))
	var pommel_y := hand_y - int(round(dir_y * 3.0))
	_rect(img, pommel_x - 1, pommel_y - 1, 3, 3, gold_dark)
	_px(img, pommel_x, pommel_y, gold)
	var grip_x := hand_x + int(round(dir_x * 4.0))
	var grip_y := hand_y + int(round(dir_y * 4.0))
	_rect(img, grip_x - 1, grip_y - 1, 2, 2, gold_dark)
	# Голова молота: массивная стальная поперечина с золотыми торцами
	var perp_x := -dir_y
	var perp_y := dir_x
	var half := 5.0
	for i in range(-int(half), int(half) + 1):
		var bx := head_cx + int(round(perp_x * float(i)))
		var by := head_cy + int(round(perp_y * float(i)))
		var thick := 3
		_rect(img, bx - 1, by - 1, thick, thick, steel)
		_px(img, bx - 1, by - 1, steel_light)
		_px(img, bx + 1, by + 1, steel_dark)
		if absi(i) == int(half):
			_rect(img, bx - 1, by - 1, 3, 3, gold_dark)
			_px(img, bx, by, gold)
		elif absi(i) == int(half) - 1:
			_px(img, bx, by, gold_dark)
	# Светящаяся звезда/крест на голове молота
	_px(img, head_cx, head_cy, glow_light if glow <= 1 else _dim(C_GLOW_LIGHT, dim))
	_px(img, head_cx - 1, head_cy, glow_col)
	_px(img, head_cx + 1, head_cy, glow_col)
	_px(img, head_cx, head_cy - 1, glow_col)
	_px(img, head_cx, head_cy + 1, glow_col)
	if glow >= 2 and not dim:
		_px(img, head_cx - 2, head_cy, C_GOLD_LIGHT)
		_px(img, head_cx + 2, head_cy, C_GOLD_LIGHT)
		_px(img, head_cx, head_cy - 2, C_GOLD_LIGHT)
		_px(img, head_cx, head_cy + 2, C_GOLD_LIGHT)
		_px(img, head_cx - 2, head_cy - 2, C_GLOW)
		_px(img, head_cx + 2, head_cy + 2, C_GLOW)
	if dim:
		_px(img, head_cx, head_cy, Color(C_GLOW, 0.5))

func _draw_walk(img: Image, index: int) -> void:
	var phases := [
		{"leg_l_dx": -2, "leg_r_dx": 2, "leg_l_lift": 0, "leg_r_lift": 2, "bob": 0, "cape_sway": 1, "hammer_deg": -72.0},
		{"leg_l_dx": -2, "leg_r_dx": 2, "leg_l_lift": 2, "leg_r_lift": 0, "bob": 0, "cape_sway": 2, "hammer_deg": -68.0},
		{"leg_l_dx": 0, "leg_r_dx": 0, "leg_l_lift": 0, "leg_r_lift": 0, "bob": -1, "cape_sway": 1, "hammer_deg": -74.0},
		{"leg_l_dx": 2, "leg_r_dx": -2, "leg_l_lift": 2, "leg_r_lift": 0, "bob": 0, "cape_sway": -1, "hammer_deg": -78.0},
		{"leg_l_dx": 2, "leg_r_dx": -2, "leg_l_lift": 0, "leg_r_lift": 2, "bob": 0, "cape_sway": -2, "hammer_deg": -82.0},
		{"leg_l_dx": 0, "leg_r_dx": 0, "leg_l_lift": 0, "leg_r_lift": 0, "bob": -1, "cape_sway": -1, "hammer_deg": -76.0},
	]
	var phase: Dictionary = phases[index % phases.size()]
	phase["glow"] = 1 + (index % 2)
	_draw_knight(img, phase)
	if index == 1 or index == 4:
		_px(img, 15, 45, C_STEEL_SHADE)
		_px(img, 16, 46, C_STEEL_DARK)
		_px(img, 32, 45, C_STEEL_SHADE)
		_px(img, 33, 46, C_STEEL_DARK)

func _draw_attack(img: Image, index: int) -> void:
	match index:
		0:
			# Замах: молот поднят над правым плечом
			_draw_knight(img, {"bob": 0, "lean": -1, "hammer_deg": -82.0, "hammer_len": 17, "hand_dx": 2, "hand_dy": -2, "cape_sway": 1, "glow": 2})
			_px(img, 42, 6, C_GLOW)
		1:
			# Разгон: молот идёт вперёд
			_draw_knight(img, {"bob": 0, "lean": 1, "hammer_deg": -65.0, "hammer_len": 15, "hand_dx": 1, "hand_dy": -1, "cape_sway": 2, "glow": 2})
			_draw_arc(img, 36, 18, 16, -95.0, -45.0, C_GLOW)
			_px(img, 45, 24, C_GLOW_LIGHT)
		2:
			# Удар (hit, кадр 2): молот опущен вперёд, золотая вспышка
			_draw_knight(img, {"bob": 0, "lean": 2, "leg_l_dx": -1, "leg_r_dx": 1, "hammer_deg": 42.0, "hammer_len": 11, "hand_dy": 2, "cape_sway": 2, "glow": 2})
			_draw_arc(img, 32, 30, 15, -65.0, 50.0, C_GLOW_LIGHT, 2)
			_draw_arc(img, 32, 30, 18, -55.0, 42.0, C_GLOW)
			for i in range(5):
				var ang := deg_to_rad(-78.0 + float(i) * 18.0)
				_px(img, 32 + int(round(cos(ang) * 20.0)), 30 + int(round(sin(ang) * 20.0)), C_GLOW_LIGHT)
		3:
			# Проводка
			_draw_knight(img, {"bob": 0, "lean": 1, "leg_l_dx": -1, "leg_r_dx": 1, "hammer_deg": 64.0, "hammer_len": 11, "hand_dy": 1, "cape_sway": 0, "glow": 1})
			_draw_arc(img, 29, 34, 13, 40.0, 88.0, C_GOLD)
			_px(img, 37, 42, C_GLOW_LIGHT)
		4:
			# Возврат в стойку
			_draw_knight(img, {"bob": 0, "lean": 0, "hammer_deg": -52.0, "hammer_len": 14, "cape_sway": -1, "glow": 1})

func _draw_skill(img: Image, index: int) -> void:
	# 6 кадров: сосредоточение -> золотой щит веры/аура растёт -> вспышка (cast, кадр 4) -> спад.
	var ring_rx := 0
	var ring_ry := 0
	match index:
		0: ring_rx = 12; ring_ry = 4
		1: ring_rx = 15; ring_ry = 5
		2: ring_rx = 17; ring_ry = 6
		3: ring_rx = 19; ring_ry = 7
		4: ring_rx = 21; ring_ry = 8
		5: ring_rx = 17; ring_ry = 6
	_ellipse_ring(img, 24, 44, ring_rx, ring_ry, C_GOLD if index >= 3 else C_GOLD_DARK, 1, 1)
	if index >= 2:
		_ellipse_ring(img, 24, 44, maxi(2, ring_rx - 5), maxi(1, ring_ry - 1), C_GLOW, 2, 1)
	match index:
		0:
			_draw_knight(img, {"bob": 1, "hammer_deg": -94.0, "hammer_len": 14, "hand_dy": -1, "blink": true, "glow": 2})
			_px(img, 24, 3, C_GLOW)
		1:
			_draw_knight(img, {"bob": 0, "hammer_deg": -92.0, "hammer_len": 14, "hand_dy": -1, "cape_sway": 1, "glow": 2})
			_draw_sparkles(img, 1)
		2:
			_draw_knight(img, {"bob": 0, "hammer_deg": -90.0, "hammer_len": 14, "hand_dy": -1, "cape_sway": 1, "glow": 2})
			_draw_sparkles(img, 2)
		3:
			_draw_knight(img, {"bob": 0, "hammer_deg": -86.0, "hammer_len": 14, "hand_dy": -1, "cape_sway": 0, "glow": 2})
			# Золотой щит веры: полукольцо-барьер перед отрядом
			_ellipse_ring(img, 24, 27, 16, 19, C_GOLD, 1, 1, -120.0, 120.0)
			_draw_sparkles(img, 3)
		4:
			_draw_knight(img, {"bob": 0, "hammer_deg": -60.0, "hammer_len": 14, "hand_dx": 1, "cape_sway": 2, "glow": 2})
			# Вспышка: двойной золотой барьер + лучи
			_ellipse_ring(img, 24, 25, 18, 21, C_GLOW_LIGHT, 1, 2)
			_ellipse_ring(img, 24, 25, 15, 18, C_GOLD, 1, 1)
			for i in range(8):
				var ang := TAU * float(i) / 8.0 + 0.39
				var x0 := 24 + int(round(cos(ang) * 20.0))
				var y0 := 25 + int(round(sin(ang) * 22.0))
				var x1 := 24 + int(round(cos(ang) * 23.0))
				var y1 := 25 + int(round(sin(ang) * 24.0))
				_px(img, x0, y0, C_GLOW_LIGHT)
				_px(img, x1, y1, C_GLOW)
			_draw_sparkles(img, 4)
		5:
			_draw_knight(img, {"bob": 0, "hammer_deg": -64.0, "hammer_len": 13, "cape_sway": 0, "glow": 1})
			_ellipse_ring(img, 24, 27, 15, 18, C_GOLD_DARK, 2, 1, -120.0, 120.0)
			_px(img, 39, 16, C_GLOW)
			_px(img, 41, 28, C_GLOW)
			_px(img, 10, 22, C_GLOW)

func _draw_sparkles(img: Image, stage: int) -> void:
	var count := stage + 3
	for i in range(count):
		var angle := TAU * float(i) / float(count) + float(stage) * 0.5
		var radius_x := 12.0 + float(stage) * 1.8
		var radius_y := 14.0 + float(stage) * 1.8
		var x := 24 + int(round(cos(angle) * radius_x))
		var y := 26 + int(round(sin(angle) * radius_y))
		if i % 2 == 0:
			_px(img, x, y, C_GLOW_LIGHT)
		else:
			_px(img, x, y, C_GOLD)

func _draw_hurt(img: Image, index: int) -> void:
	if index == 0:
		_draw_knight(img, {"bob": 0, "lean": -2, "hammer_deg": -58.0, "hammer_len": 13, "arm_out": true, "blink": true, "hurt": true, "cape_sway": -2, "glow": 1})
		_rect(img, 15, 18, 2, 3, C_HURT)
		_px(img, 13, 24, C_HURT)
		_px(img, 39, 14, C_HURT)
		_px(img, 40, 15, C_GLOW_LIGHT)
		_px(img, 33, 20, C_HURT)
	else:
		_draw_knight(img, {"bob": 0, "lean": -1, "hammer_deg": -66.0, "hammer_len": 13, "blink": true, "hurt": true, "cape_sway": -1, "glow": 1})
		_px(img, 40, 16, C_HURT)
		_px(img, 38, 22, C_HURT)

func _draw_death(img: Image, index: int) -> void:
	match index:
		0:
			# Пошатнулся, молот опускается
			_draw_knight(img, {"bob": 1, "lean": -3, "hammer_deg": 30.0, "hammer_len": 13, "arm_out": true, "blink": true, "hurt": true, "cape_sway": -2, "glow": 1})
			_px(img, 12, 24, C_HURT)
			_px(img, 13, 21, C_HURT)
		1:
			# Опускается на колено
			_draw_kneel(img, 0)
		2:
			# Оседает на колени
			_draw_kneel(img, 1)
		3:
			_draw_lie(img, 0)
		4:
			_draw_lie(img, 1)

func _draw_kneel(img: Image, depth: int) -> void:
	var dy := depth * 4
	var ty := 24 + dy
	# Тень под телом
	_rect(img, 10, 46, 30, 1, C_SHADOW)
	# Плащ позади
	_rect(img, 13, 28 + dy, 7, 17 - dy, C_BLUE_DARK)
	_rect(img, 12, 43, 10, 2, C_GOLD_DARK)
	_px(img, 13, 43, C_GOLD)
	# Задняя нога: бедро и голень на земле
	_rect(img, 16, 40, 8, 4, C_STEEL_DARK)
	_rect(img, 13, 44, 11, 2, C_STEEL)
	_rect(img, 13, 44, 11, 1, C_STEEL_LIGHT)
	_rect(img, 12, 46, 13, 1, C_LEATHER_DARK)
	# Передняя нога: колено вверх
	_rect(img, 26, 39, 4, 5, C_STEEL)
	_rect(img, 26, 39, 1, 5, C_STEEL_LIGHT)
	_rect(img, 29, 40, 1, 4, C_STEEL_DARK)
	_rect(img, 25, 43, 6, 2, C_BOOT)
	_rect(img, 25, 45, 6, 1, C_LEATHER_DARK)
	_px(img, 29, 43, C_GOLD_DARK)
	# Торс, наклонённый вперёд
	_rect(img, 19, ty, 12, 12, C_STEEL)
	_rect(img, 19, ty, 2, 12, C_STEEL_LIGHT)
	_rect(img, 30, ty + 1, 1, 10, C_STEEL_DARK)
	_rect(img, 21, ty + 2, 6, 8, C_BLUE)
	_rect(img, 20, ty + 2, 1, 8, C_GOLD_DARK)
	_rect(img, 27, ty + 2, 1, 8, C_GOLD_DARK)
	_rect(img, 23, ty + 4, 2, 2, C_GOLD)
	_px(img, 24, ty + 3, C_GOLD_LIGHT)
	# Пояс
	_rect(img, 19, ty + 11, 12, 2, C_LEATHER)
	_rect(img, 24, ty + 11, 2, 2, C_GOLD)
	# Опирающаяся рука
	_rect(img, 17, ty + 3, 3, 9, C_STEEL)
	_rect(img, 16, ty + 11, 4, 3, C_STEEL_DARK)
	_px(img, 17, ty + 11, C_GOLD_DARK)
	# Наплечники
	_rect(img, 15, ty, 5, 4, C_STEEL)
	_rect(img, 15, ty + 3, 5, 1, C_GOLD_DARK)
	_rect(img, 30, ty, 5, 4, C_STEEL_DARK)
	_rect(img, 30, ty + 3, 5, 1, C_GOLD_DARK)
	# Меховой воротник
	_rect(img, 18, ty - 3, 12, 3, C_COLLAR)
	_rect(img, 18, ty - 1, 12, 1, C_COLLAR_SHADE)
	# Опущенная голова
	_draw_lion_head(img, 25 - depth, ty - 8, C_FUR, C_FUR_LIGHT, C_FUR_DARK, C_FACE, C_MUZZLE, C_NOSE, C_EYE, true)
	# Молот опирается на землю
	_draw_hammer(img, 32, ty + 6, 66.0, 11, 1, depth >= 1)

func _draw_lie(img: Image, stage: int) -> void:
	# Лежит на земле: голова слева, ноги справа; во второй фазе краски тускнеют.
	var dim := stage == 1
	var steel := _dim(C_STEEL, dim)
	var steel_light := _dim(C_STEEL_LIGHT, dim)
	var steel_dark := _dim(C_STEEL_DARK, dim)
	var gold := _dim(C_GOLD, dim)
	var gold_dark := _dim(C_GOLD_DARK, dim)
	var blue := _dim(C_BLUE, dim)
	var blue_dark := _dim(C_BLUE_DARK, dim)
	var fur := _dim(C_FUR, dim)
	var fur_light := _dim(C_FUR_LIGHT, dim)
	var fur_dark := _dim(C_FUR_DARK, dim)
	var face := _dim(C_FACE, dim)
	var muzzle := _dim(C_MUZZLE, dim)
	var boot := _dim(C_BOOT, dim)
	# Тень под телом
	_rect(img, 8, 45, 34, 1, C_SHADOW)
	# Плащ-подложка
	_rect(img, 18, 40, 16, 5, blue_dark)
	_rect(img, 20, 39, 10, 1, blue)
	_rect(img, 30, 44, 5, 1, gold_dark)
	# Ноги справа
	_rect(img, 32, 40, 9, 4, steel_dark)
	_rect(img, 33, 40, 7, 1, steel)
	_rect(img, 39, 41, 4, 3, boot)
	_px(img, 40, 43, _dim(C_LEATHER_DARK, dim))
	# Торс
	_rect(img, 19, 38, 12, 6, steel)
	_rect(img, 19, 38, 10, 1, steel_light)
	_rect(img, 23, 39, 6, 4, blue)
	_rect(img, 25, 40, 2, 2, gold)
	_rect(img, 22, 43, 9, 1, _dim(C_LEATHER, dim))
	# Наплечник и воротник
	_rect(img, 21, 36, 6, 3, _dim(C_COLLAR, dim))
	_rect(img, 21, 38, 6, 1, _dim(C_COLLAR_SHADE, dim))
	# Рука
	_rect(img, 27, 44, 6, 2, steel_dark)
	_px(img, 32, 45, gold_dark)
	# Голова слева
	_disc(img, 13, 40, 5, fur)
	_px(img, 9, 36, fur_light)
	_px(img, 16, 36, fur_dark)
	_px(img, 8, 41, fur_dark)
	_rect(img, 11, 38, 5, 4, face)
	_rect(img, 12, 40, 4, 2, muzzle)
	_rect(img, 14, 40, 2, 1, _dim(C_NOSE, dim))
	if dim:
		_rect(img, 11, 39, 2, 1, C_OUTLINE)
		_rect(img, 14, 39, 2, 1, C_OUTLINE)
	else:
		_px(img, 11, 39, C_EYE)
		_px(img, 14, 39, C_EYE)
		_px(img, 11, 38, C_OUTLINE)
		_px(img, 14, 38, C_OUTLINE)
	# Упавший молот рядом
	_draw_hammer(img, 39, 39, 8.0, 12, 1, dim)
	if dim:
		_px(img, 44, 34, _dim(C_GLOW, true))

# =============================================================================
# Identity-ассеты из исходника владельца (docs/art/magnus/identity/magnus_full_art.png)
# =============================================================================

func _portrait_image(source: Image) -> Image:
	var region: Image = source.get_region(PORTRAIT_CROP)
	region.resize(64, 64, Image.INTERPOLATE_LANCZOS)
	return region

func _icon_image(source: Image) -> Image:
	var region: Image = source.get_region(ICON_CROP)
	region.resize(24, 24, Image.INTERPOLATE_LANCZOS)
	return region

func _full_art_image(source: Image) -> Image:
	var img: Image = source.duplicate()
	img.resize(FULL_ART_WIDTH, FULL_ART_HEIGHT, Image.INTERPOLATE_LANCZOS)
	return img

func _card_image(source: Image) -> Image:
	var w := 96
	var h := 128
	var img := _new_image(w, h)
	# Рамка: золото снаружи, тёмно-синяя панель, синий градиент с диагональной штриховкой.
	for y in range(h):
		for x in range(w):
			# Скруглённые прозрачные углы (карточка на прозрачном фоне).
			var corner_dx := mini(x, w - 1 - x)
			var corner_dy := mini(y, h - 1 - y)
			if corner_dx < 5 and corner_dy < 5:
				var cdx := 4 - corner_dx
				var cdy := 4 - corner_dy
				if cdx * cdx + cdy * cdy > 17:
					continue
			if x == 0 or y == 0 or x == w - 1 or y == h - 1:
				_px(img, x, y, C_GOLD)
				continue
			if x == 1 or y == 1 or x == w - 2 or y == h - 2:
				_px(img, x, y, C_GOLD_DARK)
				continue
			if x == 2 or y == 2 or x == w - 3 or y == h - 3:
				_px(img, x, y, C_BLUE_DARK)
				continue
			var dx := (float(x) - float(w) * 0.5) / (float(w) * 0.5)
			var dy := (float(y) - float(h) * 0.5) / (float(h) * 0.5)
			var v := maxf(0.0, 1.0 - (dx * dx + dy * dy) * 0.9)
			var r := 20.0 + 26.0 * v
			var g := 30.0 + 38.0 * v
			var b := 66.0 + 70.0 * v
			if (x + y) % 6 == 0 and v < 0.25:
				r = 30.0
				g = 44.0
				b = 92.0
			_px(img, x, y, Color(r / 255.0, g / 255.0, b / 255.0, 1.0))
	# Уголки рамки (внутри скруглённых прозрачных углов)
	for corner in [Vector2i(4, 4), Vector2i(w - 12, 4), Vector2i(4, h - 12), Vector2i(w - 12, h - 12)]:
		_rect(img, corner.x, corner.y, 8, 2, C_GOLD_LIGHT)
		_rect(img, corner.x, corner.y, 2, 8, C_GOLD_LIGHT)
		_rect(img, corner.x + 1, corner.y + 2, 7, 1, C_GOLD_DARK)
		_rect(img, corner.x + 2, corner.y + 1, 1, 7, C_GOLD_DARK)
	# Персонаж из исходника: кроп персонажа (без прозрачных полей), fit 86x116 по аспекту.
	var character: Image = source.get_region(CHARACTER_CROP)
	var max_w := 86
	var max_h := 116
	var scale_w := float(max_w) / float(character.get_width())
	var scale_h := float(max_h) / float(character.get_height())
	var scale := minf(scale_w, scale_h)
	var nw := maxi(1, int(floor(float(character.get_width()) * scale)))
	var nh := maxi(1, int(floor(float(character.get_height()) * scale)))
	character.resize(nw, nh, Image.INTERPOLATE_LANCZOS)
	var px := int((w - nw) / 2)
	var py := 124 - nh
	img.blend_rect(character, Rect2i(0, 0, nw, nh), Vector2i(px, py))
	return img

# =============================================================================
# WAV-синтез (16-bit PCM mono 22050 Hz, детерминированно)
# =============================================================================

const SAMPLE_RATE := 22050

func _synth(spec: Dictionary) -> PackedFloat32Array:
	var dur := float(spec.get("dur", 0.25))
	var count := int(round(dur * float(SAMPLE_RATE)))
	var samples := PackedFloat32Array()
	samples.resize(count)
	var kind := String(spec.get("kind", "voice"))
	var f0 := float(spec.get("f0", 200.0))
	var f1 := float(spec.get("f1", 150.0))
	var seed_state := 104729
	for i in range(count):
		var t := float(i) / float(SAMPLE_RATE)
		var u := float(i) / float(maxi(1, count - 1))
		var value := 0.0
		if kind == "voice":
			var syllables := int(spec.get("syllables", 3))
			var pos := u * float(syllables)
			var syl := int(floor(pos))
			var local := pos - float(syl)
			# Пауза между слогами и мягкая атака/затухание каждого слога
			var env := 0.0
			if local < 0.82:
				env = sin(PI * local / 0.82)
				env = env * env
			var base := lerpf(f0, f1, u)
			var vibrato := 1.0 + 0.014 * sin(TAU * 5.5 * t + float(syl))
			var freq := base * vibrato * (1.0 + 0.06 * float(syl % 2))
			# Формантно-подобные гармоники (не запись голоса, а синтезированная подсказка)
			var s := sin(TAU * freq * t)
			s += 0.45 * sin(TAU * freq * 2.0 * t + 0.3)
			s += 0.22 * sin(TAU * freq * 3.0 * t + 0.9)
			s += 0.10 * sin(TAU * freq * 4.0 * t + 1.4)
			value = env * s * 0.17
		elif kind == "effect_sweep":
			var freq := lerpf(f0, f1, u * u)
			var phase := TAU * freq * t
			var env := pow(1.0 - u, 0.7) * minf(1.0, u * 24.0)
			var shimmer := 1.0 + 0.18 * sin(TAU * 11.0 * t)
			value = env * shimmer * 0.22 * (sin(phase) + 0.3 * sin(phase * 2.0))
		else:
			# effect_hit: шумовой щелчок + низкий тон (удар молотом)
			seed_state = (seed_state * 1103515245 + 12345) & 0x7fffffff
			var noise := (float(seed_state % 2001) / 1000.0) - 1.0
			var freq := lerpf(f0, f1, u)
			var env := pow(1.0 - u, 2.4)
			var thump := sin(TAU * freq * t) * 0.30
			value = env * (noise * 0.24 + thump) * minf(1.0, u * 60.0)
		samples[i] = clampf(value, -1.0, 1.0)
	return samples

func _wav_bytes(samples: PackedFloat32Array) -> PackedByteArray:
	var data_size := samples.size() * 2
	var header := PackedByteArray()
	header.append_array("RIFF".to_ascii_buffer())
	header.append_array(_u32_bytes(36 + data_size))
	header.append_array("WAVE".to_ascii_buffer())
	header.append_array("fmt ".to_ascii_buffer())
	header.append_array(_u32_bytes(16))
	header.append_array(_u16_bytes(1))       # PCM
	header.append_array(_u16_bytes(1))       # mono
	header.append_array(_u32_bytes(SAMPLE_RATE))
	header.append_array(_u32_bytes(SAMPLE_RATE * 2))
	header.append_array(_u16_bytes(2))
	header.append_array(_u16_bytes(16))
	header.append_array("data".to_ascii_buffer())
	header.append_array(_u32_bytes(data_size))
	var data := PackedByteArray()
	data.resize(data_size)
	for i in range(samples.size()):
		var sample := int(round(clampf(samples[i], -1.0, 1.0) * 32000.0))
		data.encode_s16(i * 2, sample)
	header.append_array(data)
	return header

func _u16_bytes(value: int) -> PackedByteArray:
	var out := PackedByteArray()
	out.resize(2)
	out.encode_u16(0, value & 0xffff)
	return out

func _u32_bytes(value: int) -> PackedByteArray:
	var out := PackedByteArray()
	out.resize(4)
	out.encode_u32(0, value & 0xffffffff)
	return out
