extends SceneTree
## Офлайн-генератор оригинального эталонного пиксельного комплекта героя
## (этап H1: docs/AUTHORED_HEROES.md). Первый герой — Магнус (content/heroes/magnus).
##
## Запуск из корня проекта:
##   Godot_v4.8-stable_win64.exe --headless --path . --script res://tools/build_hero_assets.gd
## Проверка актуальности БЕЗ записи (exit 1 при расхождении/отсутствии файла):
##   Godot_v4.8-stable_win64.exe --headless --path . --script res://tools/build_hero_assets.gd -- --check
##
## Что создаётся (все ресурсы — оригинальные, процедурные, детерминированные):
##   identity/{portrait 64x64, card 96x128, full_art 128x192, icon 24x24}.png
##   sprites/{idle 4, walk 6, attack 5, skill 6, hurt 2, death 5}/NNN.png (48x48, RGBA, прозрачный фон)
##   audio/voice/*.wav (короткие вокальные «подсказки»-заглушки, не запись голоса)
##   audio/effects/*.wav (короткие WAV-эффекты, 16-bit PCM mono 22050 Hz)
## Данные (hero.json, animations/animations.json, dialogue/*.json) пишутся вручную и
## проверяются валидатором tools/validate_content.gd; этот инструмент отвечает за бинарные ресурсы.
## Runtime на tools/ не ссылается: игра читает только content/heroes/magnus/.

const HERO_DIR := "res://content/heroes/magnus"
const FRAME_SIZE := 48
const FEET_Y := 46
const GENERATOR_ID := "tools/build_hero_assets.gd"

# --- Палитра (совпадает с identity.appearance.palette в hero.json) -----------
const C_OUTLINE := Color("14121c")
const C_COAT := Color("2d3246")
const C_COAT_LIGHT := Color("3c4360")
const C_COAT_DARK := Color("232738")
const C_SCARF := Color("c94f2c")
const C_TRIM := Color("e2853a")
const C_HAIR := Color("b8b2a8")
const C_HAIR_DARK := Color("8e887f")
const C_EMBER_HAIR := Color("e2632b")
const C_SKIN := Color("d9a07a")
const C_SKIN_SHADE := Color("b0765a")
const C_EYE := Color("ffb347")
const C_RUNE := Color("ffb347")
const C_RUNE_COOL := Color("7ed8e8")
const C_BLADE := Color("cfd6e6")
const C_BLADE_DARK := Color("8a93a8")
const C_GUARD := Color("c9a24a")
const C_GLOVE := Color("6b4a33")
const C_TROUSER := Color("3a3f55")
const C_BOOT := Color("2a2230")
const C_BOOT_LIGHT := Color("453648")
const C_SOOT := Color("1c1a22")
const C_HURT := Color("ff6b6b")
const C_SPARK := Color("fff0c2")

const ANIMATION_COUNTS := {
	"idle": 4,
	"walk": 6,
	"attack": 5,
	"skill": 6,
	"hurt": 2,
	"death": 5,
}

const VOICE_SPECS := [
	{"file": "line_intro_01.wav", "kind": "voice", "dur": 0.46, "f0": 182.0, "f1": 168.0, "syllables": 3},
	{"file": "line_battle_01.wav", "kind": "voice", "dur": 0.32, "f0": 212.0, "f1": 176.0, "syllables": 2},
	{"file": "line_story_01.wav", "kind": "voice", "dur": 0.52, "f0": 158.0, "f1": 146.0, "syllables": 4},
	{"file": "cast_arcane.wav", "kind": "effect_sweep", "dur": 0.40, "f0": 320.0, "f1": 940.0},
	{"file": "blade_strike.wav", "kind": "effect_hit", "dur": 0.18, "f0": 190.0, "f1": 90.0},
	{"file": "hurt_01.wav", "kind": "effect_sweep", "dur": 0.22, "f0": 310.0, "f1": 120.0},
	{"file": "step_01.wav", "kind": "effect_hit", "dur": 0.11, "f0": 110.0, "f1": 70.0},
	{"file": "death_01.wav", "kind": "effect_sweep", "dur": 0.46, "f0": 210.0, "f1": 68.0},
]

func _init() -> void:
	var check_only := false
	for arg in OS.get_cmdline_user_args():
		if String(arg) == "--check":
			check_only = true
	var outputs := _build_outputs()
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
	var outputs := {}
	outputs[HERO_DIR + "/identity/portrait.png"] = _portrait_image().save_png_to_buffer()
	outputs[HERO_DIR + "/identity/card.png"] = _card_image().save_png_to_buffer()
	outputs[HERO_DIR + "/identity/full_art.png"] = _full_art_image().save_png_to_buffer()
	outputs[HERO_DIR + "/identity/icon.png"] = _icon_image().save_png_to_buffer()
	for anim_name in ANIMATION_COUNTS.keys():
		var count := int(ANIMATION_COUNTS[anim_name])
		for index in range(count):
			var img := _frame_image(String(anim_name), index)
			outputs[HERO_DIR + "/sprites/%s/%03d.png" % [String(anim_name), index]] = img.save_png_to_buffer()
	for spec in VOICE_SPECS:
		var sub := "voice" if String(spec["kind"]).begins_with("voice") else "effects"
		outputs[HERO_DIR + "/audio/%s/%s" % [sub, String(spec["file"])]] = _wav_bytes(_synth(spec))
	return outputs

func _write_outputs(outputs: Dictionary) -> int:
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
			_rect(img, x, y, thick, thick, color)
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

func _ellipse_ring(img: Image, cx: int, cy: int, rx: int, ry: int, color: Color, step: int = 1) -> void:
	var steps := maxi(24, (rx + ry) * 4)
	for i in range(0, steps, step):
		var angle := TAU * float(i) / float(steps)
		var x := cx + int(round(float(rx) * cos(angle)))
		var y := cy + int(round(float(ry) * sin(angle)))
		_px(img, x, y, color)

# =============================================================================
# 48x48 кадры спрайта: Магнус (оригинальный персонаж)
# =============================================================================

func _frame_image(anim_name: String, index: int) -> Image:
	var img := _new_image(FRAME_SIZE, FRAME_SIZE)
	match anim_name:
		"idle":
			_draw_standing(img, {"bob": 1 if index == 2 or index == 3 else 0, "blade_angle": -72.0,
				"scarf_sway": [0, 1, 1, 0][index], "blink": index == 3})
			if index == 1 or index == 3:
				_px(img, 34, 14 + (1 if index == 3 else 0), C_SPARK)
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

func _draw_body(img: Image, o: Dictionary) -> void:
	# Универсальный рисунок стоящего Магнуса. o: bob, lean, leg_left_dx/right_dx,
	# leg_lift_l/leg_lift_r, blade_angle (град., 0 = вправо, -90 = вверх),
	# hand_dx/hand_dy, blink, hurt, scarf_sway, arm_out.
	var bob := int(o.get("bob", 0))
	var lean := int(o.get("lean", 0))
	var leg_l_dx := int(o.get("leg_l_dx", 0))
	var leg_r_dx := int(o.get("leg_r_dx", 0))
	var leg_l_lift := int(o.get("leg_l_lift", 0))
	var leg_r_lift := int(o.get("leg_r_lift", 0))
	var blade_deg := float(o.get("blade_angle", -72.0))
	var hand_dx := int(o.get("hand_dx", 0))
	var hand_dy := int(o.get("hand_dy", 0))
	var blink := bool(o.get("blink", false))
	var hurt := bool(o.get("hurt", false))
	var scarf_sway := int(o.get("scarf_sway", 0))
	var arm_out := bool(o.get("arm_out", false))
	var cx := 24 + lean
	var top := bob

	# --- Плащ: задние полы ---
	_rect(img, cx - 6, 24 + top, 3, 10, C_COAT_DARK)
	_rect(img, cx + 4, 24 + top, 3, 10, C_COAT_DARK)
	# --- Ноги ---
	var hip_row := 30 + top
	var left_x := 21 + leg_l_dx
	var right_x := 25 + leg_r_dx
	var left_bottom := FEET_Y - 1 - leg_l_lift
	var right_bottom := FEET_Y - 1 - leg_r_lift
	_rect(img, left_x, hip_row, 3, left_bottom - hip_row - 1, C_TROUSER)
	_rect(img, right_x, hip_row, 3, right_bottom - hip_row - 1, C_TROUSER)
	_rect(img, left_x - 1, left_bottom - 1, 4, 2, C_BOOT)
	_px(img, left_x - 1, left_bottom - 1, C_BOOT_LIGHT)
	_rect(img, right_x - 1, right_bottom - 1, 4, 2, C_BOOT)
	_px(img, right_x, right_bottom - 1, C_BOOT_LIGHT)
	# --- Торс (пальто) ---
	_rect(img, cx - 5, 18 + top, 10, 12, C_COAT)
	_rect(img, cx - 5, 18 + top, 2, 12, C_COAT_LIGHT)
	_rect(img, cx - 4, 18 + top, 8, 2, C_COAT_LIGHT)
	# Отделка плаща и застёжка-руна
	_rect(img, cx, 19 + top, 1, 9, C_TRIM)
	_px(img, cx, 21 + top, C_RUNE_COOL)
	_rect(img, cx - 5, 27 + top, 10, 1, C_COAT_DARK)
	# Наплечники
	_rect(img, cx - 7, 18 + top, 3, 2, C_COAT_LIGHT)
	_rect(img, cx + 4, 18 + top, 3, 2, C_COAT_LIGHT)
	# --- Шарф ---
	_rect(img, cx - 4, 16 + top, 9, 2, C_SCARF)
	_rect(img, cx - 4, 17 + top, 2, 1, C_TRIM)
	var tail_x := cx - 9 - scarf_sway
	_rect(img, tail_x, 17 + top, 5, 2, C_SCARF)
	_rect(img, tail_x - 1, 19 + top, 3, 1, C_TRIM)
	# --- Руки ---
	if arm_out:
		_rect(img, cx - 9, 19 + top, 3, 5, C_COAT)
		_rect(img, cx - 10, 24 + top, 2, 2, C_GLOVE)
	else:
		_rect(img, cx - 7, 20 + top, 2, 8, C_COAT)
		_rect(img, cx - 7, 28 + top, 2, 2, C_GLOVE)
	var hand_x := cx + 7 + hand_dx
	var hand_y := 27 + top + hand_dy
	_rect(img, cx + 5, 20 + top, 2, 5, C_COAT)
	_rect(img, cx + 6, 25 + top, 2, hand_y - (25 + top), C_COAT)
	_rect(img, hand_x - 1, hand_y - 1, 2, 2, C_GLOVE)
	# --- Голова ---
	var head_y := 8 + top
	_rect(img, cx - 3, head_y + 2, 7, 5, C_SKIN)
	_rect(img, cx - 4, head_y + 3, 9, 3, C_SKIN)
	_rect(img, cx - 3, head_y + 7, 7, 1, C_SKIN_SHADE)
	_rect(img, cx - 1, head_y + 8, 3, 1, C_SKIN_SHADE)
	# Волосы: зачёс назад + рыжая прядь у виска
	_rect(img, cx - 4, head_y, 8, 2, C_HAIR)
	_rect(img, cx - 4, head_y + 2, 2, 3, C_HAIR)
	_rect(img, cx + 3, head_y + 1, 2, 3, C_HAIR_DARK)
	_px(img, cx - 3, head_y + 1, C_EMBER_HAIR)
	_px(img, cx - 2, head_y + 1, C_EMBER_HAIR)
	_px(img, cx - 4, head_y + 2, C_EMBER_HAIR)
	# Глаза и брови
	if blink or hurt:
		_rect(img, cx - 2, head_y + 4, 2, 1, C_OUTLINE)
		_rect(img, cx + 1, head_y + 4, 2, 1, C_OUTLINE)
	else:
		_px(img, cx - 2, head_y + 4, C_EYE)
		_px(img, cx + 1, head_y + 4, C_EYE)
	_rect(img, cx - 3, head_y + 3, 2, 1, C_HAIR_DARK)
	_rect(img, cx + 1, head_y + 3, 3, 1, C_HAIR_DARK)
	# Шрам у левой брови
	_px(img, cx - 3, head_y + 2, C_SKIN_SHADE)
	_px(img, cx - 2, head_y + 2, C_SKIN_SHADE)
	# --- Клинок ---
	_draw_blade(img, hand_x, hand_y, blade_deg, int(o.get("blade_len", 15)))

func _draw_blade(img: Image, hand_x: int, hand_y: int, deg: float, length: int) -> void:
	var rad := deg_to_rad(deg)
	var tip_x := hand_x + int(round(cos(rad) * float(length)))
	var tip_y := hand_y + int(round(sin(rad) * float(length)))
	# Гарда и рукоять
	_rect(img, hand_x - 1, hand_y - 1, 2, 2, C_GUARD)
	_line(img, hand_x, hand_y, tip_x, tip_y, C_BLADE, 2)
	_line(img, hand_x, hand_y + 1, tip_x, tip_y + 1, C_BLADE_DARK, 1)
	# Руна у основания клинка
	var rx := hand_x + int(round(cos(rad) * 4.0))
	var ry := hand_y + int(round(sin(rad) * 4.0))
	_px(img, rx, ry, C_RUNE)
	_px(img, tip_x, tip_y, C_SPARK)

func _draw_walk(img: Image, index: int) -> void:
	# 6-фазный цикл ходьбы: левая/правая нога попеременно выносится вперёд.
	var phases := [
		{"leg_l_dx": -1, "leg_r_dx": 1, "leg_l_lift": 0, "leg_r_lift": 1, "bob": 0, "sway": 1, "blade": -70.0},
		{"leg_l_dx": -1, "leg_r_dx": 1, "leg_l_lift": 1, "leg_r_lift": 0, "bob": 0, "sway": 2, "blade": -74.0},
		{"leg_l_dx": 0, "leg_r_dx": 0, "leg_l_lift": 0, "leg_r_lift": 0, "bob": -1, "sway": 1, "blade": -68.0},
		{"leg_l_dx": 1, "leg_r_dx": -1, "leg_l_lift": 1, "leg_r_lift": 0, "bob": 0, "sway": -1, "blade": -72.0},
		{"leg_l_dx": 1, "leg_r_dx": -1, "leg_l_lift": 0, "leg_r_lift": 1, "bob": 0, "sway": -2, "blade": -76.0},
		{"leg_l_dx": 0, "leg_r_dx": 0, "leg_l_lift": 0, "leg_r_lift": 0, "bob": -1, "sway": -1, "blade": -70.0},
	]
	var phase: Dictionary = phases[index % phases.size()]
	_draw_body(img, phase)
	# Пыль/шаг у ног
	if index == 1 or index == 4:
		_px(img, 18, 46, C_HAIR_DARK)
		_px(img, 30, 46, C_HAIR_DARK)

func _draw_attack(img: Image, index: int) -> void:
	# 5 кадров: замах -> разгон -> удар (событие hit, кадр 2) -> проводка -> возврат.
	match index:
		0:
			_draw_body(img, {"bob": 0, "lean": 1, "blade_angle": -135.0, "hand_dy": -1, "scarf_sway": 1, "blade_len": 15})
			_px(img, 22, 4, C_RUNE)
		1:
			_draw_body(img, {"bob": 0, "lean": 2, "blade_angle": -80.0, "hand_dx": 1, "hand_dy": -1, "scarf_sway": 2, "blade_len": 16})
			_px(img, 33, 8, C_RUNE)
			_px(img, 35, 9, C_SPARK)
		2:
			_draw_body(img, {"bob": 0, "lean": 2, "leg_l_dx": -1, "leg_r_dx": 1, "blade_angle": 18.0, "hand_dx": 1, "scarf_sway": 2, "blade_len": 16})
			_draw_slash_arc(img, 30, 26, 15, -58.0, 48.0, C_SPARK)
			_draw_slash_arc(img, 30, 26, 16, -48.0, 36.0, C_RUNE)
		3:
			_draw_body(img, {"bob": 0, "lean": 1, "leg_l_dx": -1, "leg_r_dx": 1, "blade_angle": 62.0, "hand_dx": 1, "scarf_sway": 0, "blade_len": 15})
			_draw_slash_arc(img, 27, 30, 16, 28.0, 78.0, C_RUNE)
			_px(img, 36, 42, C_SPARK)
		4:
			_draw_body(img, {"bob": 0, "lean": 0, "blade_angle": -48.0, "scarf_sway": -1, "blade_len": 15})

func _draw_slash_arc(img: Image, cx: int, cy: int, radius: int, from_deg: float, to_deg: float, color: Color) -> void:
	var steps := int(maxf(4.0, absf(to_deg - from_deg)))
	for i in range(steps + 1):
		var deg := from_deg + (to_deg - from_deg) * float(i) / float(steps)
		var rad := deg_to_rad(deg)
		var x := cx + int(round(cos(rad) * float(radius)))
		var y := cy + int(round(sin(rad) * float(radius)))
		_px(img, x, y, color)

func _draw_skill(img: Image, index: int) -> void:
	# 6 кадров: сосредоточение -> рунная преграда растёт -> вспышка (cast, кадр 4) -> спад.
	var stage := index
	# Круг руны под ногами (эллипс, растёт к кадру 3 и гаснет к 5)
	var ring_rx := 0
	var ring_ry := 0
	match stage:
		0: ring_rx = 10; ring_ry = 3
		1: ring_rx = 13; ring_ry = 4
		2: ring_rx = 15; ring_ry = 5
		3: ring_rx = 16; ring_ry = 5
		4: ring_rx = 18; ring_ry = 6
		5: ring_rx = 14; ring_ry = 4
	var ring_color := C_RUNE_COOL if stage < 4 else C_RUNE
	_ellipse_ring(img, 24, 45, ring_rx, ring_ry, ring_color, 1)
	_ellipse_ring(img, 24, 45, maxi(1, ring_rx - 4), maxi(1, ring_ry - 1), C_RUNE, 2)
	match stage:
		0:
			_draw_body(img, {"bob": 1, "blade_angle": -96.0, "hand_dy": -1, "blink": true, "scarf_sway": 0, "blade_len": 16})
			_px(img, 25, 4, C_RUNE_COOL)
		1:
			_draw_body(img, {"bob": 0, "blade_angle": -94.0, "hand_dy": -1, "scarf_sway": 1, "blade_len": 16})
			_draw_rune_sparks(img, 1)
		2:
			_draw_body(img, {"bob": 0, "blade_angle": -90.0, "hand_dy": -1, "scarf_sway": 1, "blade_len": 16})
			_draw_rune_sparks(img, 2)
		3:
			_draw_body(img, {"bob": 0, "blade_angle": -86.0, "hand_dy": -1, "scarf_sway": 0, "blade_len": 16})
			_draw_rune_sparks(img, 3)
			_rect(img, 23, 3, 2, 8, C_RUNE)
		4:
			_draw_body(img, {"bob": 0, "blade_angle": -30.0, "hand_dx": 1, "scarf_sway": 2, "blade_len": 16})
			# Вспышка рунной преграды: щит-дуга перед героем
			_draw_slash_arc(img, 24, 27, 18, -70.0, 70.0, C_RUNE)
			_draw_slash_arc(img, 24, 27, 16, -60.0, 60.0, C_RUNE_COOL)
			_draw_rune_sparks(img, 4)
		5:
			_draw_body(img, {"bob": 0, "blade_angle": -56.0, "scarf_sway": -1, "blade_len": 15})
			_px(img, 39, 20, C_RUNE)
			_px(img, 40, 25, C_RUNE_COOL)

func _draw_rune_sparks(img: Image, stage: int) -> void:
	var count := stage + 2
	for i in range(count):
		var angle := TAU * float(i) / float(count) + float(stage) * 0.6
		var radius := 12.0 + float(stage) * 1.6
		var x := 24 + int(round(cos(angle) * radius))
		var y := 26 + int(round(sin(angle) * radius * 0.85))
		if i % 2 == 0:
			_px(img, x, y, C_RUNE_COOL)
		else:
			_px(img, x, y, C_RUNE)

func _draw_hurt(img: Image, index: int) -> void:
	if index == 0:
		_draw_body(img, {"bob": 0, "lean": -2, "blade_angle": -50.0, "arm_out": true, "blink": true, "hurt": true, "scarf_sway": -2, "blade_len": 14})
		_rect(img, 15, 20, 2, 2, C_HURT)
		_px(img, 13, 24, C_HURT)
		_px(img, 37, 16, C_HURT)
		_px(img, 38, 17, C_SPARK)
	else:
		_draw_body(img, {"bob": 0, "lean": -1, "blade_angle": -60.0, "blink": true, "hurt": true, "scarf_sway": -1, "blade_len": 15})
		_px(img, 38, 18, C_HURT)

func _draw_death(img: Image, index: int) -> void:
	match index:
		0:
			# Пошатнулся
			_draw_body(img, {"bob": 1, "lean": -3, "blade_angle": 24.0, "arm_out": true, "blink": true, "hurt": true, "scarf_sway": -2, "blade_len": 14})
			_px(img, 13, 26, C_HURT)
			_px(img, 14, 22, C_HURT)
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
	var lift := 6 + depth * 4
	# Ноги: бедро + голень у земли
	_rect(img, 22, 34 + depth * 2, 3, 11 - depth * 3, C_TROUSER)
	_rect(img, 26, 34 + depth * 2, 3, 11 - depth * 3, C_TROUSER)
	_rect(img, 20, 44, 8, 2, C_BOOT)
	_rect(img, 27, 44, 8, 2, C_BOOT)
	# Торс наклонён вперёд
	_rect(img, 20, 20 + lift, 10, 12, C_COAT)
	_rect(img, 20, 20 + lift, 2, 12, C_COAT_LIGHT)
	_rect(img, 24, 21 + lift, 1, 9, C_TRIM)
	# Руки: одна опирается о землю
	_rect(img, 18, 25 + lift, 2, 12 - depth * 2, C_COAT)
	_rect(img, 22, 35 + depth * 2, 2, 2, C_GLOVE)
	_rect(img, 28, 23 + lift, 2, 8, C_COAT)
	# Шарф
	_rect(img, 21, 18 + lift, 8, 2, C_SCARF)
	_rect(img, 17, 19 + lift, 4, 1, C_TRIM)
	# Голова наклонена
	var hy := 10 + lift
	_rect(img, 21, hy + 2, 7, 5, C_SKIN)
	_rect(img, 20, hy + 3, 9, 3, C_SKIN)
	_rect(img, 20, hy, 8, 2, C_HAIR)
	_rect(img, 20, hy + 2, 2, 3, C_HAIR)
	_px(img, 21, hy + 1, C_EMBER_HAIR)
	_rect(img, 22, hy + 4, 2, 1, C_OUTLINE)
	_rect(img, 25, hy + 4, 2, 1, C_OUTLINE)
	# Клинок опущен, опирается о землю
	_draw_blade(img, 30, 33 + depth * 2, 58.0, 14)

func _draw_lie(img: Image, stage: int) -> void:
	# Лежит на земле: голова слева, ноги справа; во второй фазе глаза закрыты, краски тускнеют.
	var dim := stage == 1
	var coat := C_COAT_DARK if dim else C_COAT
	var skin := C_SKIN_SHADE if dim else C_SKIN
	# Тень под телом
	_rect(img, 10, 46, 31, 1, Color(0.08, 0.08, 0.12, 0.55))
	# Плащ/ноги
	_rect(img, 22, 41, 12, 5, coat)
	_rect(img, 32, 42, 9, 4, C_TROUSER)
	_rect(img, 39, 43, 4, 3, C_BOOT)
	_px(img, 40, 44, C_BOOT_LIGHT)
	# Торс и рука
	_rect(img, 20, 40, 8, 6, C_COAT_LIGHT if not dim else C_COAT)
	_rect(img, 24, 41, 1, 4, C_TRIM)
	_rect(img, 25, 45, 6, 2, coat)
	_px(img, 30, 46, C_GLOVE)
	# Шарф
	_rect(img, 17, 42, 4, 2, C_SCARF)
	_px(img, 16, 44, C_TRIM)
	# Голова
	_rect(img, 11, 39, 7, 6, skin)
	_rect(img, 10, 40, 9, 4, skin)
	_rect(img, 10, 38, 8, 2, C_HAIR)
	_rect(img, 9, 40, 2, 3, C_HAIR_DARK)
	_px(img, 11, 39, C_EMBER_HAIR)
	_px(img, 12, 39, C_EMBER_HAIR)
	if dim:
		_rect(img, 12, 42, 2, 1, C_OUTLINE)
		_rect(img, 15, 42, 2, 1, C_OUTLINE)
	else:
		_rect(img, 12, 41, 2, 1, C_HAIR_DARK)
		_rect(img, 15, 41, 2, 1, C_HAIR_DARK)
	# Упавший клинок рядом
	_line(img, 28, 46, 42, 45, C_BLADE if not dim else C_BLADE_DARK, 1)
	_px(img, 27, 46, C_GUARD)
	if dim:
		_px(img, 28, 34, C_RUNE)
		_px(img, 29, 32, C_TRIM)
		_px(img, 27, 30, Color(C_RUNE, 0.6))

# =============================================================================
# Identity-ассеты: портрет, карточка, полный арт, иконка
# =============================================================================

func _portrait_image() -> Image:
	var img := _new_image(64, 64)
	# Плечи и пальто (низ композиции, обрез по нижнему краю)
	_rect(img, 6, 52, 52, 12, C_COAT)
	_rect(img, 6, 52, 10, 12, C_COAT_LIGHT)
	_rect(img, 48, 52, 10, 12, C_COAT_LIGHT)
	_rect(img, 30, 54, 4, 10, C_TRIM)
	_px(img, 31, 58, C_RUNE_COOL)
	# Воротник
	_rect(img, 22, 48, 8, 6, C_COAT_LIGHT)
	_rect(img, 34, 48, 8, 6, C_COAT_LIGHT)
	# Шарф
	_rect(img, 20, 44, 24, 5, C_SCARF)
	_rect(img, 22, 45, 20, 1, C_TRIM)
	_rect(img, 12, 46, 8, 3, C_SCARF)
	_rect(img, 10, 49, 6, 2, C_TRIM)
	# Шея
	_rect(img, 25, 38, 14, 8, C_SKIN_SHADE)
	# Голова
	_rect(img, 20, 14, 24, 24, C_SKIN)
	_rect(img, 18, 18, 28, 18, C_SKIN)
	_rect(img, 21, 38, 22, 2, C_SKIN_SHADE)
	# Тень на щеке
	_rect(img, 41, 22, 4, 14, C_SKIN_SHADE)
	# Волосы: зачёс назад, прядь у виска, седина
	_rect(img, 18, 8, 28, 8, C_HAIR)
	_rect(img, 16, 12, 6, 14, C_HAIR)
	_rect(img, 20, 6, 20, 3, C_HAIR)
	_rect(img, 42, 12, 4, 16, C_HAIR_DARK)
	_rect(img, 24, 12, 14, 3, C_HAIR_DARK)
	for i in range(4):
		_px(img, 18 + i * 2, 13 + i, C_EMBER_HAIR)
	_px(img, 17, 16, C_EMBER_HAIR)
	_px(img, 18, 17, C_EMBER_HAIR)
	_px(img, 19, 18, C_EMBER_HAIR)
	# Брови
	_rect(img, 23, 22, 7, 2, C_HAIR_DARK)
	_rect(img, 34, 22, 7, 2, C_HAIR_DARK)
	# Глаза (янтарные)
	_rect(img, 24, 26, 5, 4, C_OUTLINE)
	_rect(img, 35, 26, 5, 4, C_OUTLINE)
	_rect(img, 25, 27, 3, 2, C_EYE)
	_rect(img, 36, 27, 3, 2, C_EYE)
	_px(img, 25, 27, C_SPARK)
	_px(img, 36, 27, C_SPARK)
	# Нос и линия рта
	_rect(img, 31, 28, 2, 6, C_SKIN_SHADE)
	_rect(img, 27, 39, 10, 2, C_SKIN_SHADE)
	# Шрам у левой брови (зеркально: правый висок на портрете)
	_rect(img, 34, 18, 2, 3, C_SKIN_SHADE)
	_px(img, 35, 21, C_SKIN_SHADE)
	# Сажа на скуле
	_px(img, 22, 34, C_SOOT)
	_px(img, 23, 35, C_SOOT)
	_px(img, 21, 35, C_SOOT)
	return img

func _card_image() -> Image:
	var img := _new_image(96, 128)
	# Рунная рамка-карточка (прозрачный фон вокруг персонажа и знаков)
	_ellipse_ring(img, 48, 104, 34, 10, C_RUNE, 2)
	_ellipse_ring(img, 48, 104, 28, 8, C_RUNE_COOL, 3)
	# Знак Башни-спирали в верхнем углу
	_line(img, 12, 14, 20, 14, C_TRIM, 1)
	_line(img, 20, 14, 22, 20, C_TRIM, 1)
	_line(img, 22, 20, 16, 24, C_TRIM, 1)
	_line(img, 16, 24, 12, 20, C_TRIM, 1)
	_px(img, 15, 18, C_RUNE)
	# Уголки-ограничители
	_rect(img, 6, 6, 6, 1, C_GOLD_DIM())
	_rect(img, 6, 6, 1, 6, C_GOLD_DIM())
	_rect(img, 84, 6, 6, 1, C_GOLD_DIM())
	_rect(img, 89, 6, 1, 6, C_GOLD_DIM())
	_rect(img, 6, 121, 6, 1, C_GOLD_DIM())
	_rect(img, 6, 116, 1, 6, C_GOLD_DIM())
	_rect(img, 84, 121, 6, 1, C_GOLD_DIM())
	_rect(img, 89, 116, 1, 6, C_GOLD_DIM())
	# Персонаж: idle-кадр x2 (96x96), ноги на рунном круге (y = 24 + 46*2 = 116)
	var frame := _new_image(FRAME_SIZE, FRAME_SIZE)
	_draw_standing(frame, {"blade_angle": -72.0, "scarf_sway": 1})
	var scaled := frame.duplicate() as Image
	scaled.resize(96, 96, Image.INTERPOLATE_NEAREST)
	img.blend_rect(scaled, Rect2i(0, 0, 96, 96), Vector2i(0, 22))
	# Искры вокруг
	for i in range(7):
		var angle := TAU * float(i) / 7.0 + 0.4
		var x := 48 + int(round(cos(angle) * 40.0))
		var y := 64 + int(round(sin(angle) * 46.0))
		_px(img, x, y, C_RUNE if i % 2 == 0 else C_SPARK)
	return img

func _full_art_image() -> Image:
	var img := _new_image(128, 192)
	# Задник: рунный круг и силуэт Башни (полупрозрачно, оригинально)
	for y in range(26, 172):
		var half := int(float(y - 26) * 0.10) + 6
		for x in range(64 - half, 64 + half):
			if (x + y) % 7 == 0:
				_px(img, x, y, Color(C_RUNE, 0.28))
	_ellipse_ring(img, 64, 168, 52, 14, C_RUNE, 2)
	_ellipse_ring(img, 64, 168, 42, 11, C_RUNE_COOL, 3)
	_ellipse_ring(img, 64, 168, 32, 8, C_TRIM, 4)
	# Персонаж: idle-кадр x3 (144x144), ноги на y = 34 + 46*3 = 172
	var frame := _new_image(FRAME_SIZE, FRAME_SIZE)
	_draw_standing(frame, {"blade_angle": -68.0, "scarf_sway": 1})
	var scaled := frame.duplicate() as Image
	scaled.resize(144, 144, Image.INTERPOLATE_NEAREST)
	img.blend_rect(scaled, Rect2i(0, 0, 144, 144), Vector2i(-8, 30))
	# Парящие обугленные страницы и искры
	_rect(img, 22, 52, 14, 18, Color(C_HAIR, 0.55))
	_rect(img, 24, 54, 10, 14, Color(C_SOOT, 0.55))
	_px(img, 24, 52, C_TRIM)
	_px(img, 33, 67, C_TRIM)
	_rect(img, 92, 40, 12, 16, Color(C_HAIR, 0.5))
	_rect(img, 94, 42, 8, 12, Color(C_SOOT, 0.5))
	_px(img, 92, 53, C_TRIM)
	for i in range(14):
		var x := 20 + (i * 23) % 92
		var y := 28 + (i * 37) % 120
		_px(img, x, y, C_RUNE if i % 3 == 0 else (C_SPARK if i % 3 == 1 else C_TRIM))
	return img

func _icon_image() -> Image:
	var img := _new_image(24, 24)
	# Мини-бюст: волосы, лицо, янтарные глаза, шарф; справа — блик клинка.
	_rect(img, 7, 4, 10, 4, C_HAIR)
	_rect(img, 6, 6, 4, 5, C_HAIR)
	_rect(img, 7, 8, 10, 7, C_SKIN)
	_rect(img, 16, 7, 2, 5, C_HAIR_DARK)
	_px(img, 7, 5, C_EMBER_HAIR)
	_px(img, 8, 5, C_EMBER_HAIR)
	_px(img, 9, 8, C_OUTLINE)
	_px(img, 14, 8, C_OUTLINE)
	_px(img, 9, 9, C_EYE)
	_px(img, 14, 9, C_EYE)
	_rect(img, 11, 9, 2, 3, C_SKIN_SHADE)
	_rect(img, 10, 12, 5, 1, C_SKIN_SHADE)
	_rect(img, 6, 15, 12, 3, C_SCARF)
	_rect(img, 7, 16, 10, 1, C_TRIM)
	_rect(img, 5, 18, 14, 4, C_COAT)
	_rect(img, 9, 18, 6, 1, C_COAT_LIGHT)
	_px(img, 18, 6, C_BLADE)
	_px(img, 19, 5, C_BLADE)
	_px(img, 20, 4, C_SPARK)
	_px(img, 18, 7, C_GUARD)
	return img

func C_GOLD_DIM() -> Color:
	return Color("8a6a3a")

func _draw_standing(img: Image, opts: Dictionary) -> void:
	_draw_body(img, opts)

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
			# effect_hit: шумовой щелчок + низкий тон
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
