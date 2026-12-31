extends RefCounted
## Оригинальная процедурная плейсхолдер-графика INFINITE TOWER: портреты
## героев, портреты врагов, фон Башни и иконки.
##
## Чистые детерминированные функции: одинаковые входные данные всегда дают
## одинаковые пиксели (собственный FNV-1a-хэш + xorshift-подмешивание, без
## встроенного ГПСЧ, времени и состояния). Модуль не читает и не пишет
## файлы, не создаёт узлы сцены и не знает об игровых правилах — только
## `Image`. Офлайн-генератор `tools/build_placeholder_assets.gd` сохраняет
## результат в `assets/generated/`, а runtime (`asset_library.gd`) загружает
## готовые PNG и при отсутствии/повреждении файла строит изображение заново
## этими же функциями.
##
## Слой: Presentation. Runtime не зависит от `tools/` и `tests/`.
##
## Стиль: оригинальные геометрические силуэты в палитре «ночная башня»
## (тёмный фон, акцентный циан, золото, приглушённый синий). Никакие
## защищённые материалы, логотипы или персонажи сторонних игр не
## используются и не копируются.

const HERO_PORTRAIT_SIZE := 96
const ENEMY_PORTRAIT_SIZE := 96
# Аспект фона согласован с верхним баннером UI (wide 1232×84 ≈ 14.7:1,
# compact 772×52 ≈ 14.8:1), чтобы `STRETCH_KEEP_ASPECT_COVERED` не обрезал
# луну, шпиль Башни и передний план.
const TOWER_BACKGROUND_SIZE := Vector2i(1024, 72)
const ICON_SIZE := 32
const SUPERSAMPLE := 2

const GENERATED_DIR := "res://assets/generated"
const HERO_PORTRAIT_DIR := GENERATED_DIR + "/portraits/heroes"
const ENEMY_PORTRAIT_DIR := GENERATED_DIR + "/portraits/enemies"
const BACKGROUND_DIR := GENERATED_DIR + "/backgrounds"
const ICON_DIR := GENERATED_DIR + "/icons"
const MANIFEST_PATH := GENERATED_DIR + "/manifest.json"
const TOWER_BACKGROUND_FILE := BACKGROUND_DIR + "/tower_banner.png"

# Палитра «ночная башня» (согласована с `ui_theme.gd`).
const COLOR_BG_TOP := Color("060a13")
const COLOR_BG_BOTTOM := Color("1c2e4a")
const COLOR_ACCENT := Color("7ed8e8")
const COLOR_ACCENT_STRONG := Color("3aa8c4")
const COLOR_TEXT := Color("e6eefc")
const COLOR_MUTED := Color("8ea2c8")
const COLOR_GOLD := Color("f2c46d")
const COLOR_DANGER := Color("ff9d9d")
const COLOR_SUCCESS := Color("6fd69a")
const COLOR_PURPLE := Color("b07cf0")
const COLOR_DARK := Color("0b1220")

const RARITY_COLORS := {
	"N": Color("8ea2c8"),
	"R": Color("5aa9e6"),
	"SR": COLOR_PURPLE,
	"SSR": Color("f2c46d"),
}

# Контентные герои: id → класс и редкость (синхронизировано с `data/heroes.json`
# и `data/gacha_heroes.json`; тест сверяет список с данными).
const HERO_SPECS: Array[Dictionary] = [
	{"id": "h001", "class": "Воин", "rarity": "R"},
	{"id": "h002", "class": "Лучник", "rarity": "R"},
	{"id": "h003", "class": "Маг", "rarity": "SR"},
	{"id": "h004", "class": "Поддержка", "rarity": "SR"},
	{"id": "h005", "class": "Страж", "rarity": "R"},
	{"id": "g101", "class": "Лучник", "rarity": "N"},
	{"id": "g102", "class": "Воин", "rarity": "R"},
	{"id": "g103", "class": "Поддержка", "rarity": "SR"},
	{"id": "g104", "class": "Маг", "rarity": "SSR"},
]

# Враги из `data/battle_rules.json` (`enemy_names`).
const ENEMY_SPECS: Array[Dictionary] = [
	{"name": "Пещерный зверь", "key": "enemy_cave_beast"},
	{"name": "Теневой охотник", "key": "enemy_shadow_hunter"},
	{"name": "Страж руин", "key": "enemy_ruin_guardian"},
]

const ICON_NAMES: Array[String] = [
	"start", "pause", "speed", "focus", "guild_day", "summon", "summon_multi",
	"missions", "buy", "sell", "transfer", "promote", "demote", "praise",
	"reprimand", "rest", "save", "floor", "gold", "guild", "party", "battle",
	"controls",
]

# --- Публичный контракт -----------------------------------------------------

static func manifest_path() -> String:
	return MANIFEST_PATH

static func tower_background_path() -> String:
	return TOWER_BACKGROUND_FILE

## Безопасный слаг для имени файла: только [a-z0-9_], иначе пустая строка.
## Защищает от обхода каталогов (`..`, `/`, `\`, `:` и т.п.).
static func safe_slug(text: String) -> String:
	var source := text.strip_edges().to_lower()
	if source.is_empty():
		return ""
	var result := ""
	for i in range(source.length()):
		var code := source.unicode_at(i)
		var is_digit := code >= 48 and code <= 57
		var is_lower := code >= 97 and code <= 122
		if is_digit or is_lower or code == 95:
			result += String.chr(code)
		else:
			return ""
	return result

static func hero_asset_path(hero_id: String) -> String:
	var slug := safe_slug(hero_id)
	if slug.is_empty():
		return ""
	return "%s/%s.png" % [HERO_PORTRAIT_DIR, slug]

## Имя файла известного врага; пустая строка для неизвестного имени
## (такой враг рисуется fallback-портретом в памяти по хэшу имени).
static func enemy_file_key(enemy_name: String) -> String:
	var normalized := enemy_name.strip_edges()
	for spec in ENEMY_SPECS:
		if String(spec["name"]) == normalized:
			return String(spec["key"])
	return ""

static func enemy_asset_path(enemy_name: String) -> String:
	var key := enemy_file_key(enemy_name)
	if key.is_empty():
		return ""
	return "%s/%s.png" % [ENEMY_PORTRAIT_DIR, key]

static func icon_asset_path(icon_name: String) -> String:
	var slug := safe_slug(icon_name)
	if slug.is_empty() or not ICON_NAMES.has(slug):
		return ""
	return "%s/%s.png" % [ICON_DIR, slug]

## Описание всех ассетов для офлайн-генератора и тестов паритета.
static func asset_specs() -> Array[Dictionary]:
	var specs: Array[Dictionary] = []
	for hero in HERO_SPECS:
		var hero_id := String(hero["id"])
		specs.append({
			"kind": "hero",
			"path": hero_asset_path(hero_id),
			"params": {
				"hero_id": hero_id,
				"hero_class": String(hero["class"]),
				"rarity": String(hero["rarity"]),
			},
			"width": HERO_PORTRAIT_SIZE,
			"height": HERO_PORTRAIT_SIZE,
		})
	for enemy in ENEMY_SPECS:
		var enemy_name := String(enemy["name"])
		specs.append({
			"kind": "enemy",
			"path": enemy_asset_path(enemy_name),
			"params": {"enemy_name": enemy_name},
			"width": ENEMY_PORTRAIT_SIZE,
			"height": ENEMY_PORTRAIT_SIZE,
		})
	specs.append({
		"kind": "background",
		"path": tower_background_path(),
		"params": {},
		"width": TOWER_BACKGROUND_SIZE.x,
		"height": TOWER_BACKGROUND_SIZE.y,
	})
	for icon_name in ICON_NAMES:
		specs.append({
			"kind": "icon",
			"path": icon_asset_path(icon_name),
			"params": {"icon_name": icon_name},
			"width": ICON_SIZE,
			"height": ICON_SIZE,
		})
	return specs

static func render_spec(spec: Dictionary) -> Image:
	var kind := String(spec.get("kind", ""))
	var params: Dictionary = spec.get("params", {})
	match kind:
		"hero":
			return hero_portrait(
				String(params.get("hero_id", "")),
				String(params.get("hero_class", "")),
				String(params.get("rarity", ""))
			)
		"enemy":
			return enemy_portrait(String(params.get("enemy_name", "")))
		"background":
			return tower_background()
		"icon":
			return icon(String(params.get("icon_name", "")))
	return Image.create(1, 1, false, Image.FORMAT_RGBA8)

# --- Детерминированный хэш --------------------------------------------------

## FNV-1a (32 бита) по UTF-16-кодовым единицам строки. Не зависит от
## `String.hash()` и версии движка, не использует глобальный RNG.
static func stable_hash(text: String) -> int:
	var h := 2166136261
	for i in range(text.length()):
		var code := text.unicode_at(i)
		h = ((h ^ (code & 0xFF)) * 16777619) & 0xFFFFFFFF
		h = ((h ^ ((code >> 8) & 0xFF)) * 16777619) & 0xFFFFFFFF
	return h

## Псевдослучайное число 0..1 из хэша и соли (xorshift-подмешивание).
static func _unit(h: int, salt: int) -> float:
	var x := (h + ((salt * 2654435761) & 0xFFFFFFFF)) & 0xFFFFFFFF
	x = ((x ^ (x >> 16)) * 16777619) & 0xFFFFFFFF
	x = ((x ^ (x >> 13)) * 374761393) & 0xFFFFFFFF
	x = (x ^ (x >> 16)) & 0xFFFFFFFF
	return float(x & 0xFFFF) / 65535.0

static func _shift_hue(color: Color, delta: float) -> Color:
	return Color.from_hsv(fposmod(color.h + delta, 1.0), color.s, color.v, color.a)

static func _with_alpha(color: Color, alpha: float) -> Color:
	return Color(color.r, color.g, color.b, clampf(alpha, 0.0, 1.0))

# --- Мини-растр (дизайн-единицы → пиксели с суперсэмплингом) ----------------

class Canvas:
	var img: Image
	var k: float
	var dw: int
	var dh: int

	func _init(design_w: int, design_h: int, scale_px: float) -> void:
		dw = design_w
		dh = design_h
		k = scale_px
		img = Image.create(maxi(1, int(round(design_w * scale_px))), maxi(1, int(round(design_h * scale_px))), false, Image.FORMAT_RGBA8)
		img.fill(Color(0, 0, 0, 0))

	func _plot(px: int, py: int, color: Color) -> void:
		if px < 0 or py < 0 or px >= img.get_width() or py >= img.get_height():
			return
		if color.a >= 0.999:
			img.set_pixel(px, py, color)
			return
		if color.a <= 0.0001:
			return
		var dst := img.get_pixel(px, py)
		var out_a := color.a + dst.a * (1.0 - color.a)
		if out_a <= 0.0001:
			img.set_pixel(px, py, Color(0, 0, 0, 0))
			return
		var inv := (1.0 - color.a) * dst.a
		var r := (color.r * color.a + dst.r * inv) / out_a
		var g := (color.g * color.a + dst.g * inv) / out_a
		var b := (color.b * color.a + dst.b * inv) / out_a
		img.set_pixel(px, py, Color(r, g, b, out_a))

	func rect(x: float, y: float, w: float, h: float, color: Color) -> void:
		var x0 := int(round(x * k))
		var y0 := int(round(y * k))
		var x1 := int(round((x + w) * k))
		var y1 := int(round((y + h) * k))
		x0 = clampi(x0, 0, img.get_width())
		y0 = clampi(y0, 0, img.get_height())
		x1 = clampi(x1, 0, img.get_width())
		y1 = clampi(y1, 0, img.get_height())
		if x1 <= x0 or y1 <= y0:
			return
		if color.a >= 0.999:
			img.fill_rect(Rect2i(x0, y0, x1 - x0, y1 - y0), color)
			return
		for py in range(y0, y1):
			for px in range(x0, x1):
				_plot(px, py, color)

	func gradient_rect(x: float, y: float, w: float, h: float, top: Color, bottom: Color) -> void:
		var x0 := int(round(x * k))
		var y0 := int(round(y * k))
		var x1 := int(round((x + w) * k))
		var y1 := int(round((y + h) * k))
		x0 = clampi(x0, 0, img.get_width())
		y0 = clampi(y0, 0, img.get_height())
		x1 = clampi(x1, 0, img.get_width())
		y1 = clampi(y1, 0, img.get_height())
		if x1 <= x0 or y1 <= y0:
			return
		var span := maxi(1, y1 - y0 - 1)
		for py in range(y0, y1):
			var t := float(py - y0) / float(span)
			img.fill_rect(Rect2i(x0, py, x1 - x0, 1), top.lerp(bottom, t))

	func ellipse(cx: float, cy: float, rx: float, ry: float, color: Color) -> void:
		if rx <= 0.0 or ry <= 0.0:
			return
		var inv_rx2 := 1.0 / (rx * rx)
		var inv_ry2 := 1.0 / (ry * ry)
		var px0 := maxi(0, int(floor((cx - rx) * k)))
		var py0 := maxi(0, int(floor((cy - ry) * k)))
		var px1 := mini(img.get_width() - 1, int(ceil((cx + rx) * k)))
		var py1 := mini(img.get_height() - 1, int(ceil((cy + ry) * k)))
		for py in range(py0, py1 + 1):
			var dy := (float(py) + 0.5) / k - cy
			var dy2 := dy * dy * inv_ry2
			if dy2 > 1.0:
				continue
			for px in range(px0, px1 + 1):
				var dx := (float(px) + 0.5) / k - cx
				if dx * dx * inv_rx2 + dy2 <= 1.0:
					_plot(px, py, color)

	func circle(cx: float, cy: float, r: float, color: Color) -> void:
		ellipse(cx, cy, r, r, color)

	func ring(cx: float, cy: float, rx: float, ry: float, width: float, color: Color) -> void:
		if rx <= 0.0 or ry <= 0.0 or width <= 0.0:
			return
		var outer_rx := rx + width * 0.5
		var outer_ry := ry + width * 0.5
		var inner_rx := maxf(0.0, rx - width * 0.5)
		var inner_ry := maxf(0.0, ry - width * 0.5)
		var inv_orx2 := 1.0 / (outer_rx * outer_rx)
		var inv_ory2 := 1.0 / (outer_ry * outer_ry)
		var has_inner := inner_rx > 0.0 and inner_ry > 0.0
		var inv_irx2 := 1.0 / maxf(0.0001, inner_rx * inner_rx)
		var inv_iry2 := 1.0 / maxf(0.0001, inner_ry * inner_ry)
		var px0 := maxi(0, int(floor((cx - outer_rx) * k)))
		var py0 := maxi(0, int(floor((cy - outer_ry) * k)))
		var px1 := mini(img.get_width() - 1, int(ceil((cx + outer_rx) * k)))
		var py1 := mini(img.get_height() - 1, int(ceil((cy + outer_ry) * k)))
		for py in range(py0, py1 + 1):
			var dy := (float(py) + 0.5) / k - cy
			for px in range(px0, px1 + 1):
				var dx := (float(px) + 0.5) / k - cx
				if dx * dx * inv_orx2 + dy * dy * inv_ory2 > 1.0:
					continue
				if has_inner and dx * dx * inv_irx2 + dy * dy * inv_iry2 < 1.0:
					continue
				_plot(px, py, color)

	func triangle(a: Vector2, b: Vector2, c: Vector2, color: Color) -> void:
		var min_x := minf(a.x, minf(b.x, c.x))
		var max_x := maxf(a.x, maxf(b.x, c.x))
		var min_y := minf(a.y, minf(b.y, c.y))
		var max_y := maxf(a.y, maxf(b.y, c.y))
		var area := (b.x - a.x) * (c.y - a.y) - (c.x - a.x) * (b.y - a.y)
		if absf(area) < 0.00001:
			return
		var px0 := maxi(0, int(floor(min_x * k)))
		var py0 := maxi(0, int(floor(min_y * k)))
		var px1 := mini(img.get_width() - 1, int(ceil(max_x * k)))
		var py1 := mini(img.get_height() - 1, int(ceil(max_y * k)))
		for py in range(py0, py1 + 1):
			var y := (float(py) + 0.5) / k
			for px in range(px0, px1 + 1):
				var x := (float(px) + 0.5) / k
				var w0 := ((b.x - x) * (c.y - y) - (c.x - x) * (b.y - y)) / area
				var w1 := ((c.x - x) * (a.y - y) - (a.x - x) * (c.y - y)) / area
				var w2 := 1.0 - w0 - w1
				if w0 >= 0.0 and w1 >= 0.0 and w2 >= 0.0:
					_plot(px, py, color)

	func polygon(points: Array, color: Color) -> void:
		if points.size() < 3:
			return
		var center := Vector2.ZERO
		for point in points:
			center += point as Vector2
		center /= float(points.size())
		for i in range(points.size()):
			triangle(center, points[i] as Vector2, points[(i + 1) % points.size()] as Vector2, color)

	func line(a: Vector2, b: Vector2, width: float, color: Color) -> void:
		var half := width * 0.5
		var min_x := minf(a.x, b.x) - half
		var max_x := maxf(a.x, b.x) + half
		var min_y := minf(a.y, b.y) - half
		var max_y := maxf(a.y, b.y) + half
		var px0 := maxi(0, int(floor(min_x * k)))
		var py0 := maxi(0, int(floor(min_y * k)))
		var px1 := mini(img.get_width() - 1, int(ceil(max_x * k)))
		var py1 := mini(img.get_height() - 1, int(ceil(max_y * k)))
		var ab := b - a
		var ab_len2 := ab.length_squared()
		for py in range(py0, py1 + 1):
			var y := (float(py) + 0.5) / k
			for px in range(px0, px1 + 1):
				var x := (float(px) + 0.5) / k
				var p := Vector2(x, y)
				var t := 0.0
				if ab_len2 > 0.000001:
					t = clampf((p - a).dot(ab) / ab_len2, 0.0, 1.0)
				var closest := a + ab * t
				if p.distance_squared_to(closest) <= half * half:
					_plot(px, py, color)

	func radial_glow(cx: float, cy: float, radius: float, color: Color) -> void:
		if radius <= 0.0:
			return
		var px0 := maxi(0, int(floor((cx - radius) * k)))
		var py0 := maxi(0, int(floor((cy - radius) * k)))
		var px1 := mini(img.get_width() - 1, int(ceil((cx + radius) * k)))
		var py1 := mini(img.get_height() - 1, int(ceil((cy + radius) * k)))
		var inv_r := 1.0 / radius
		for py in range(py0, py1 + 1):
			var dy := (float(py) + 0.5) / k - cy
			for px in range(px0, px1 + 1):
				var dx := (float(px) + 0.5) / k - cx
				var d := sqrt(dx * dx + dy * dy) * inv_r
				if d < 1.0:
					_plot(px, py, Color(color.r, color.g, color.b, color.a * (1.0 - d)))

	func crescent(cx: float, cy: float, radius: float, cut_cx: float, cut_cy: float, cut_radius: float, color: Color) -> void:
		var px0 := maxi(0, int(floor((cx - radius) * k)))
		var py0 := maxi(0, int(floor((cy - radius) * k)))
		var px1 := mini(img.get_width() - 1, int(ceil((cx + radius) * k)))
		var py1 := mini(img.get_height() - 1, int(ceil((cy + radius) * k)))
		for py in range(py0, py1 + 1):
			var y := (float(py) + 0.5) / k
			for px in range(px0, px1 + 1):
				var x := (float(px) + 0.5) / k
				if Vector2(x, y).distance_to(Vector2(cx, cy)) > radius:
					continue
				if Vector2(x, y).distance_to(Vector2(cut_cx, cut_cy)) < cut_radius:
					continue
				_plot(px, py, color)

	func finish(out_w: int, out_h: int) -> Image:
		if img.get_width() != out_w or img.get_height() != out_h:
			img.resize(out_w, out_h, Image.INTERPOLATE_BILINEAR)
		return img

# --- Герои: портреты --------------------------------------------------------

static func _hero_kind(hero_class: String) -> String:
	match hero_class.strip_edges():
		"Воин":
			return "warrior"
		"Лучник":
			return "archer"
		"Маг":
			return "mage"
		"Поддержка":
			return "support"
		"Страж":
			return "guardian"
	return "warden"

static func _hero_style(hero_id: String, hero_class: String, rarity: String) -> Dictionary:
	var h := stable_hash(hero_id + "|" + hero_class)
	var kind := _hero_kind(hero_class)
	var hue_delta := (_unit(h, 1) - 0.5) * 0.07
	var primary := Color("4c6fa8")
	var primary_dark := Color("27395c")
	var accent := COLOR_ACCENT
	var skin := Color("e3b58a")
	var skin_dark := Color("b98863")
	var metal := Color("b8c4d6")
	var metal_dark := Color("6f7d93")
	var hair := Color("3a2a24")
	var emblem := "diamond"
	match kind:
		"warrior":
			primary = Color("b34a45")
			primary_dark = Color("6c2a2c")
			accent = COLOR_GOLD
			metal = Color("c3ccd9")
			metal_dark = Color("6b788d")
			emblem = "blade"
		"archer":
			primary = Color("3f8f6a")
			primary_dark = Color("22553f")
			accent = Color("9be3b0")
			metal = Color("9a7a4f")
			metal_dark = Color("5c4630")
			skin = Color("d9b088")
			skin_dark = Color("ab8060")
			hair = Color("5a3b22")
			emblem = "feather"
		"mage":
			primary = Color("6a55c9")
			primary_dark = Color("372b78")
			accent = Color("7ed8e8")
			skin = Color("e7c6a8")
			skin_dark = Color("b99374")
			hair = Color("d9d4ee")
			emblem = "star"
		"support":
			primary = Color("c9a85c")
			primary_dark = Color("7d6533")
			accent = Color("fff1c4")
			skin = Color("e9bf95")
			skin_dark = Color("bd9167")
			hair = Color("8a5f38")
			metal = Color("efe6d2")
			metal_dark = Color("b8a98b")
			emblem = "leaf"
		"guardian":
			primary = Color("5f7a58")
			primary_dark = Color("354a33")
			accent = COLOR_GOLD
			skin = Color("c99b78")
			skin_dark = Color("966f52")
			metal = Color("a7b29a")
			metal_dark = Color("56624f")
			emblem = "shield"
		_:
			pass
	primary = _shift_hue(primary, hue_delta)
	primary_dark = _shift_hue(primary_dark, hue_delta)
	accent = _shift_hue(accent, hue_delta * 0.5)
	var rarity_key := rarity.strip_edges().to_upper()
	var rarity_color: Color = RARITY_COLORS.get(rarity_key, COLOR_MUTED)
	return {
		"kind": kind,
		"hero_hash": h,
		"primary": primary,
		"primary_dark": primary_dark,
		"accent": accent,
		"skin": skin,
		"skin_dark": skin_dark,
		"metal": metal,
		"metal_dark": metal_dark,
		"hair": hair,
		"emblem": emblem,
		"rarity_color": rarity_color,
		"bg_top": Color("0d1526"),
		"bg_bottom": _shift_hue(Color("1b2c47"), hue_delta * 1.4),
	}

static func hero_portrait(hero_id: String, hero_class: String = "", rarity: String = "") -> Image:
	var style := _hero_style(hero_id, hero_class, rarity)
	var h := int(style["hero_hash"])
	var c := Canvas.new(HERO_PORTRAIT_SIZE, HERO_PORTRAIT_SIZE, float(SUPERSAMPLE))
	_draw_portrait_backdrop(c, style, h)
	match String(style["kind"]):
		"warrior":
			_draw_hero_warrior(c, style, h)
		"archer":
			_draw_hero_archer(c, style, h)
		"mage":
			_draw_hero_mage(c, style, h)
		"support":
			_draw_hero_support(c, style, h)
		"guardian":
			_draw_hero_guardian(c, style, h)
		_:
			_draw_hero_warden(c, style, h)
	_draw_portrait_frame(c, style["rarity_color"] as Color, h)
	return c.finish(HERO_PORTRAIT_SIZE, HERO_PORTRAIT_SIZE)

static func _draw_portrait_backdrop(c: Canvas, style: Dictionary, h: int) -> void:
	var bg_top: Color = style["bg_top"]
	var bg_bottom: Color = style["bg_bottom"]
	var accent: Color = style["accent"]
	var primary: Color = style["primary"]
	c.gradient_rect(0, 0, HERO_PORTRAIT_SIZE, HERO_PORTRAIT_SIZE, bg_top, bg_bottom)
	c.radial_glow(48, 46, 46, _with_alpha(accent, 0.16))
	c.radial_glow(48 + (_unit(h, 2) - 0.5) * 12.0, 40, 30, _with_alpha(primary, 0.14))
	# Дальний контур башни/арки на фоне (узнаваемый силуэт).
	c.rect(6, 62, 10, 34, _with_alpha(COLOR_DARK, 0.45))
	c.polygon([Vector2(6, 62), Vector2(11, 52), Vector2(16, 62)], _with_alpha(COLOR_DARK, 0.45))
	c.rect(82, 68, 9, 28, _with_alpha(COLOR_DARK, 0.4))
	c.polygon([Vector2(82, 68), Vector2(86.5, 59), Vector2(91, 68)], _with_alpha(COLOR_DARK, 0.4))
	for i in range(5):
		var sx := 8.0 + _unit(h, 10 + i) * 80.0
		var sy := 8.0 + _unit(h, 20 + i) * 26.0
		c.rect(sx, sy, 1.2, 1.2, _with_alpha(accent, 0.5 + _unit(h, 30 + i) * 0.35))

static func _draw_head(c: Canvas, style: Dictionary, y: float = 46.0) -> void:
	c.ellipse(48, y, 16.5, 18.0, style["skin"] as Color)
	# Лёгкая тень по правому краю лица.
	c.ellipse(53, y + 2.0, 11.0, 15.5, _with_alpha(style["skin_dark"] as Color, 0.55))
	c.ellipse(48, y, 14.0, 16.0, style["skin"] as Color)
	c.rect(42, y + 12.0, 12, 12, style["skin_dark"] as Color)
	c.rect(42, y + 8.0, 12, 10, style["skin"] as Color)

static func _draw_eyes(c: Canvas, color: Color, y: float = 46.0, spacing: float = 7.0) -> void:
	c.ellipse(48 - spacing, y + 1.0, 1.9, 2.3, Color("101724"))
	c.ellipse(48 + spacing, y + 1.0, 1.9, 2.3, Color("101724"))
	c.circle(48 - spacing, y + 0.3, 0.9, color)
	c.circle(48 + spacing, y + 0.3, 0.9, color)

static func _draw_chest_emblem(c: Canvas, style: Dictionary, color: Color) -> void:
	var emblem := String(style["emblem"])
	match emblem:
		"blade":
			c.line(Vector2(48, 78), Vector2(48, 92), 2.4, color)
			c.line(Vector2(42, 82), Vector2(54, 82), 2.0, color)
		"feather":
			c.line(Vector2(44, 92), Vector2(52, 78), 2.0, color)
			c.ellipse(53, 78, 3.2, 5.0, color)
		"star":
			_draw_star(c, 48, 85, 6.5, 2.6, 5, -90.0, color)
		"leaf":
			c.ellipse(44.5, 85, 3.4, 5.6, color)
			c.ellipse(51.5, 85, 3.4, 5.6, color)
			c.line(Vector2(48, 79), Vector2(48, 92), 1.4, style["primary_dark"] as Color)
		"shield":
			c.polygon([Vector2(40, 79), Vector2(56, 79), Vector2(56, 87), Vector2(48, 93), Vector2(40, 87)], color)
			c.polygon([Vector2(44, 82), Vector2(52, 82), Vector2(48, 89)], style["primary_dark"] as Color)
		_:
			c.polygon([Vector2(48, 78), Vector2(55, 85), Vector2(48, 92), Vector2(41, 85)], color)

static func _draw_hero_warrior(c: Canvas, style: Dictionary, h: int) -> void:
	var primary: Color = style["primary"]
	var primary_dark: Color = style["primary_dark"]
	var metal: Color = style["metal"]
	var metal_dark: Color = style["metal_dark"]
	var accent: Color = style["accent"]
	var skin: Color = style["skin"]
	var skin_dark: Color = style["skin_dark"]
	# Плащ и наплечники.
	c.ellipse(48, 98, 43, 26, primary_dark)
	c.ellipse(21, 80, 12, 11, metal_dark)
	c.ellipse(75, 80, 12, 11, metal_dark)
	c.ellipse(21, 79, 10, 9, metal)
	c.ellipse(75, 79, 10, 9, metal)
	c.ellipse(21, 77, 5.5, 4.5, _with_alpha(Color.WHITE, 0.18))
	c.ellipse(75, 77, 5.5, 4.5, _with_alpha(Color.WHITE, 0.18))
	# Шея и голова.
	c.rect(41, 60, 14, 16, skin_dark)
	_draw_head(c, style)
	# Шлем: купол, нащёчники, наносник и гребень.
	c.ellipse(48, 36, 18.5, 15.5, metal)
	c.rect(29.5, 36, 37, 10, metal)
	c.rect(29.5, 42, 6, 17, metal_dark)
	c.rect(60.5, 42, 6, 17, metal_dark)
	c.rect(46.2, 36, 3.6, 18, metal_dark)
	c.rect(32, 42, 32, 5.5, _with_alpha(metal_dark, 0.75))
	# Гребень-плюмаж.
	c.polygon([Vector2(44, 32), Vector2(48, 6), Vector2(52, 32)], accent)
	c.polygon([Vector2(46, 30), Vector2(48, 12), Vector2(50, 30)], _with_alpha(Color.WHITE, 0.25))
	# Глаза под кромкой шлема.
	_draw_eyes(c, accent, 46.0, 7.5)
	# Декоративная кромка щита-плаща и эмблема.
	c.rect(30, 84, 36, 3, _with_alpha(accent, 0.7))
	_draw_chest_emblem(c, style, accent)
	# Небольшие вариации шлема от id героя.
	if _unit(h, 5) > 0.5:
		c.circle(48, 36, 3.0, accent)
		c.circle(48, 36, 1.4, primary)

static func _draw_hero_archer(c: Canvas, style: Dictionary, h: int) -> void:
	var primary: Color = style["primary"]
	var primary_dark: Color = style["primary_dark"]
	var accent: Color = style["accent"]
	var skin: Color = style["skin"]
	# Плащ.
	c.ellipse(48, 98, 43, 26, primary_dark)
	c.polygon([Vector2(18, 92), Vector2(34, 76), Vector2(48, 92)], primary)
	# Капюшон сзади и остроконечный верх.
	c.polygon([Vector2(48, 5), Vector2(33, 34), Vector2(63, 34)], primary)
	c.ellipse(48, 44, 24, 25, primary)
	c.ellipse(48, 46, 19, 21, primary_dark)
	# Лицо в проёме капюшона; эльфийские уши.
	c.polygon([Vector2(27, 46), Vector2(21, 39), Vector2(31, 41)], skin)
	c.polygon([Vector2(69, 46), Vector2(75, 39), Vector2(65, 41)], skin)
	_draw_head(c, style, 47.0)
	c.rect(35, 30, 26, 13, primary)
	c.ellipse(48, 35, 16, 9, primary)
	c.rect(39, 38, 18, 3.4, _with_alpha(primary_dark, 0.8))
	# Глаза.
	_draw_eyes(c, accent, 46.5, 6.5)
	# Перо на капюшоне и ремень колчана.
	c.line(Vector2(66, 62), Vector2(78, 46), 2.2, accent)
	c.ellipse(78, 46, 3.0, 5.2, accent)
	c.line(Vector2(28, 76), Vector2(68, 94), 4.0, Color("7a5a3a"))
	c.circle(68, 92, 2.4, style["metal"] as Color)
	_draw_chest_emblem(c, style, accent)
	# Вариация: прядь волос или оперение.
	if _unit(h, 5) > 0.5:
		c.circle(37, 40, 2.6, accent)
	else:
		c.circle(59, 40, 2.6, accent)

static func _draw_hero_mage(c: Canvas, style: Dictionary, h: int) -> void:
	var primary: Color = style["primary"]
	var primary_dark: Color = style["primary_dark"]
	var accent: Color = style["accent"]
	var hair: Color = style["hair"]
	# Мантия.
	c.ellipse(48, 98, 44, 26, primary_dark)
	c.polygon([Vector2(30, 92), Vector2(48, 74), Vector2(66, 92)], primary)
	c.rect(46.5, 74, 3, 22, accent)
	# Шея, волосы, лицо.
	c.rect(41, 60, 14, 14, style["skin_dark"] as Color)
	c.ellipse(48, 48, 20, 20, hair)
	_draw_head(c, style, 47.0)
	c.ellipse(33, 52, 5.5, 12, hair)
	c.ellipse(63, 52, 5.5, 12, hair)
	# Остроконечная шляпа.
	c.polygon([Vector2(48, 2), Vector2(32, 34), Vector2(64, 34)], primary)
	c.ellipse(48, 35, 27, 7, primary_dark)
	c.ellipse(48, 33, 18, 4.2, primary)
	c.ellipse(48, 35, 27, 3.0, _with_alpha(accent, 0.6))
	_draw_eyes(c, accent, 47.0, 6.5)
	# Звёзды и руна на шляпе.
	_draw_star(c, 48, 10, 4.2, 1.8, 4, 0.0, accent)
	if _unit(h, 5) > 0.5:
		c.circle(38, 24, 1.8, accent)
		c.circle(58, 26, 1.4, COLOR_TEXT)
	# Парящая сфера.
	c.radial_glow(79, 64, 10, _with_alpha(accent, 0.35))
	c.circle(79, 64, 4.2, accent)
	c.circle(77.6, 62.6, 1.5, _with_alpha(Color.WHITE, 0.75))
	_draw_chest_emblem(c, style, accent)

static func _draw_hero_support(c: Canvas, style: Dictionary, h: int) -> void:
	var primary: Color = style["primary"]
	var primary_dark: Color = style["primary_dark"]
	var accent: Color = style["accent"]
	var hair: Color = style["hair"]
	var light: Color = style["metal"] as Color
	# Светлая мантия и вуаль.
	c.ellipse(48, 98, 44, 26, primary)
	c.ellipse(48, 100, 28, 20, light)
	c.polygon([Vector2(26, 78), Vector2(48, 90), Vector2(70, 78), Vector2(70, 96), Vector2(26, 96)], light)
	c.ellipse(48, 44, 24, 25, light)
	c.ellipse(48, 48, 20, 21, _with_alpha(primary_dark, 0.25))
	# Волосы и лицо.
	c.ellipse(48, 48, 20, 21, hair)
	c.ellipse(48, 51, 16, 18, style["skin"] as Color)
	_draw_head(c, style, 48.0)
	c.ellipse(31, 58, 5.5, 13, hair)
	c.ellipse(65, 58, 5.5, 13, hair)
	_draw_eyes(c, primary_dark.lightened(0.1), 47.5, 6.5)
	# Венец-нимб и самоцвет.
	c.ring(48, 20, 11, 11, 2.2, accent)
	c.circle(48, 20, 3.2, accent)
	c.circle(48, 20, 1.5, Color.WHITE)
	# Глаз-руна на груди и пояс.
	c.ellipse(48, 84, 4.4, 5.6, primary_dark)
	c.ellipse(48, 84, 2.2, 3.0, accent)
	_draw_chest_emblem(c, style, primary_dark)
	# Светящиеся искры вокруг.
	var sparkle := 1.0 if _unit(h, 5) > 0.5 else 0.0
	for i in range(3):
		c.circle(20 + i * 28 + sparkle * 4.0, 26 + (i % 2) * 12, 1.4, _with_alpha(accent, 0.85))

static func _draw_hero_guardian(c: Canvas, style: Dictionary, h: int) -> void:
	var primary: Color = style["primary"]
	var primary_dark: Color = style["primary_dark"]
	var metal: Color = style["metal"] as Color
	var metal_dark: Color = style["metal_dark"] as Color
	var accent: Color = style["accent"]
	# Массивные каменные плечи.
	c.ellipse(48, 99, 47, 26, primary_dark)
	c.ellipse(17, 82, 14, 13, metal_dark)
	c.ellipse(79, 82, 14, 13, metal_dark)
	c.ellipse(17, 80, 11.5, 10.5, metal)
	c.ellipse(79, 80, 11.5, 10.5, metal)
	# Мох на плечах.
	c.ellipse(14, 73, 5.5, 3.0, primary)
	c.ellipse(82, 75, 4.5, 2.6, primary)
	c.rect(41, 60, 14, 16, metal_dark)
	# Шлем-маска.
	c.ellipse(48, 40, 21, 18, metal_dark)
	c.rect(27, 38, 42, 20, metal_dark)
	c.ellipse(48, 42, 18.5, 14, metal)
	c.rect(30, 42, 36, 14, metal)
	# Рога-обломки.
	c.polygon([Vector2(29, 34), Vector2(18, 12), Vector2(36, 28)], metal)
	c.polygon([Vector2(67, 34), Vector2(78, 12), Vector2(60, 28)], metal)
	c.polygon([Vector2(27, 32), Vector2(21, 18), Vector2(32, 28)], accent)
	c.polygon([Vector2(69, 32), Vector2(75, 18), Vector2(64, 28)], accent)
	# Смотровая щель с горящими глазами.
	c.rect(32, 44, 32, 6.5, Color("101724"))
	c.circle(40, 47.2, 2.6, accent)
	c.circle(56, 47.2, 2.6, accent)
	c.circle(40, 47.2, 1.1, Color.WHITE)
	c.circle(56, 47.2, 1.1, Color.WHITE)
	c.rect(46.5, 50, 3, 10, Color("101724"))
	# Трещина/руны.
	c.line(Vector2(33, 56), Vector2(40, 61), 1.2, _with_alpha(Color("101724"), 0.6))
	c.line(Vector2(62, 55), Vector2(57, 61), 1.2, _with_alpha(Color("101724"), 0.6))
	# Нагрудная пластина и эмблема.
	c.rect(28, 84, 40, 3.5, _with_alpha(metal_dark, 0.9))
	_draw_chest_emblem(c, style, accent)
	if _unit(h, 5) > 0.5:
		c.circle(48, 22, 3.0, accent)

static func _draw_hero_warden(c: Canvas, style: Dictionary, h: int) -> void:
	var primary: Color = style["primary"]
	var primary_dark: Color = style["primary_dark"]
	var accent: Color = style["accent"]
	c.ellipse(48, 98, 43, 26, primary_dark)
	c.polygon([Vector2(48, 8), Vector2(28, 40), Vector2(68, 40)], primary)
	c.ellipse(48, 46, 23, 24, primary)
	c.ellipse(48, 48, 18, 20, primary_dark)
	_draw_head(c, style, 47.0)
	_draw_eyes(c, accent, 47.0, 6.5)
	c.rect(34, 73, 28, 5, _with_alpha(primary, 0.75))
	_draw_chest_emblem(c, style, accent)
	if _unit(h, 5) > 0.5:
		c.line(Vector2(66, 60), Vector2(78, 44), 2.2, accent)

static func _draw_portrait_frame(c: Canvas, rarity_color: Color, _h: int) -> void:
	var thickness := 2.6
	c.rect(0, 0, HERO_PORTRAIT_SIZE, thickness, rarity_color)
	c.rect(0, HERO_PORTRAIT_SIZE - thickness, HERO_PORTRAIT_SIZE, thickness, rarity_color)
	c.rect(0, 0, thickness, HERO_PORTRAIT_SIZE, rarity_color)
	c.rect(HERO_PORTRAIT_SIZE - thickness, 0, thickness, HERO_PORTRAIT_SIZE, rarity_color)
	c.ring(48, 48, 46.2, 46.2, 0.9, _with_alpha(rarity_color, 0.45))
	for corner in [Vector2(0, 0), Vector2(91, 0), Vector2(0, 91), Vector2(91, 91)]:
		c.rect(corner.x, corner.y, 5, 5, rarity_color)

# --- Враги: портреты --------------------------------------------------------

static func enemy_portrait(enemy_name: String) -> Image:
	var key := enemy_file_key(enemy_name)
	var c := Canvas.new(ENEMY_PORTRAIT_SIZE, ENEMY_PORTRAIT_SIZE, float(SUPERSAMPLE))
	match key:
		"enemy_cave_beast":
			_draw_enemy_cave_beast(c)
		"enemy_shadow_hunter":
			_draw_enemy_shadow_hunter(c)
		"enemy_ruin_guardian":
			_draw_enemy_ruin_guardian(c)
		_:
			_draw_enemy_fallback(c, enemy_name)
	_draw_enemy_frame(c, enemy_name)
	return c.finish(ENEMY_PORTRAIT_SIZE, ENEMY_PORTRAIT_SIZE)

static func _draw_enemy_frame(c: Canvas, enemy_name: String) -> void:
	var border: Color = Color("d96a5a")
	if enemy_file_key(enemy_name).is_empty():
		# Неизвестный враг: оттенок рамки зависит от имени (детерминированно).
		border = _shift_hue(border, (_unit(stable_hash(enemy_name), 7) - 0.5) * 0.2)
	var thickness := 2.6
	c.rect(0, 0, ENEMY_PORTRAIT_SIZE, thickness, border)
	c.rect(0, ENEMY_PORTRAIT_SIZE - thickness, ENEMY_PORTRAIT_SIZE, thickness, border)
	c.rect(0, 0, thickness, ENEMY_PORTRAIT_SIZE, border)
	c.rect(ENEMY_PORTRAIT_SIZE - thickness, 0, thickness, ENEMY_PORTRAIT_SIZE, border)

static func _draw_enemy_cave_beast(c: Canvas) -> void:
	var fur_dark := Color("3b3324")
	var fur_mid := Color("6b5a3a")
	var fur_light := Color("9a8352")
	var accent := Color("ffb454")
	c.gradient_rect(0, 0, 96, 96, Color("120f0a"), Color("2a2114"))
	c.radial_glow(48, 52, 46, _with_alpha(accent, 0.14))
	# Шерстяная масса и шипы.
	c.ellipse(48, 58, 36, 38, fur_dark)
	for i in range(7):
		var sx := 18.0 + i * 10.0
		var sh := 9.0 + _unit(stable_hash("beast"), 40 + i) * 7.0
		c.polygon([Vector2(sx - 6, 26), Vector2(sx, 26 - sh), Vector2(sx + 6, 26)], fur_dark)
	# Уши.
	c.polygon([Vector2(18, 34), Vector2(12, 8), Vector2(37, 22)], fur_dark)
	c.polygon([Vector2(78, 34), Vector2(84, 8), Vector2(59, 22)], fur_dark)
	c.polygon([Vector2(20, 30), Vector2(16, 15), Vector2(32, 23)], fur_mid)
	c.polygon([Vector2(76, 30), Vector2(80, 15), Vector2(64, 23)], fur_mid)
	# Морда.
	c.ellipse(48, 54, 29, 27, fur_mid)
	c.ellipse(48, 62, 22, 17, fur_light)
	c.ellipse(48, 70, 15, 12, fur_mid)
	# Нос и пасть.
	c.polygon([Vector2(43, 65), Vector2(53, 65), Vector2(48, 71)], Color("1c1410"))
	c.rect(34, 76, 28, 4, Color("1c1410"))
	# Клыки.
	c.polygon([Vector2(36, 76), Vector2(42, 78), Vector2(38, 92)], Color("f2ead4"))
	c.polygon([Vector2(60, 76), Vector2(54, 78), Vector2(58, 92)], Color("f2ead4"))
	c.polygon([Vector2(44, 78), Vector2(47, 79), Vector2(45.5, 86)], Color("f2ead4"))
	c.polygon([Vector2(52, 78), Vector2(49, 79), Vector2(50.5, 86)], Color("f2ead4"))
	# Глаза и надбровья.
	c.polygon([Vector2(26, 42), Vector2(42, 47), Vector2(30, 50)], fur_dark)
	c.polygon([Vector2(70, 42), Vector2(54, 47), Vector2(66, 50)], fur_dark)
	c.circle(35, 50, 5.0, Color("20140a"))
	c.circle(61, 50, 5.0, Color("20140a"))
	c.circle(35, 50, 3.6, accent)
	c.circle(61, 50, 3.6, accent)
	c.ellipse(35, 50, 1.0, 3.0, Color("1a0f06"))
	c.ellipse(61, 50, 1.0, 3.0, Color("1a0f06"))
	c.circle(34, 48.6, 1.0, Color.WHITE)
	c.circle(60, 48.6, 1.0, Color.WHITE)

static func _draw_enemy_shadow_hunter(c: Canvas) -> void:
	var cloak := Color("2c2247")
	var cloak_dark := Color("171028")
	var rim := Color("6b57b8")
	var glow := Color("9ef0ff")
	c.gradient_rect(0, 0, 96, 96, Color("090714"), Color("1b1430"))
	c.radial_glow(48, 48, 44, _with_alpha(glow, 0.12))
	# Клубящаяся тень.
	c.ellipse(20, 86, 24, 8, _with_alpha(rim, 0.22))
	c.ellipse(76, 82, 26, 9, _with_alpha(rim, 0.18))
	c.ellipse(48, 96, 42, 22, cloak_dark)
	# Плащ-капюшон.
	c.polygon([Vector2(48, 6), Vector2(14, 90), Vector2(82, 90)], cloak_dark)
	c.polygon([Vector2(48, 12), Vector2(22, 84), Vector2(74, 84)], cloak)
	c.ellipse(48, 44, 23, 25, cloak)
	# Обод капюшона и пустота внутри.
	c.ellipse(48, 48, 18, 21, rim)
	c.ellipse(48, 49, 14.5, 17.5, Color("060810"))
	c.ellipse(48, 52, 11.5, 14.0, Color("0b0e1c"))
	# Светящиеся глаза.
	c.radial_glow(40, 48, 8, _with_alpha(glow, 0.45))
	c.radial_glow(56, 48, 8, _with_alpha(glow, 0.45))
	c.ellipse(40, 48, 3.4, 2.2, glow)
	c.ellipse(56, 48, 3.4, 2.2, glow)
	c.circle(40, 48, 1.3, Color.WHITE)
	c.circle(56, 48, 1.3, Color.WHITE)
	# Когтистые пальцы у края плаща.
	c.polygon([Vector2(22, 88), Vector2(26, 70), Vector2(30, 88)], cloak)
	c.polygon([Vector2(70, 88), Vector2(74, 70), Vector2(78, 88)], cloak)
	c.polygon([Vector2(25, 72), Vector2(27, 62), Vector2(28, 72)], glow)
	c.polygon([Vector2(68, 72), Vector2(69, 62), Vector2(71, 72)], glow)
	# Руна на груди.
	c.polygon([Vector2(48, 74), Vector2(53, 81), Vector2(48, 88), Vector2(43, 81)], _with_alpha(glow, 0.8))

static func _draw_enemy_ruin_guardian(c: Canvas) -> void:
	var stone := Color("7f8a76")
	var stone_dark := Color("4a5346")
	var stone_light := Color("a5ae93")
	var moss := Color("5f8a58")
	var accent := Color("ffc46b")
	c.gradient_rect(0, 0, 96, 96, Color("0d120f"), Color("1d261d"))
	c.radial_glow(48, 48, 46, _with_alpha(accent, 0.12))
	# Каменные плечи.
	c.ellipse(48, 98, 47, 26, stone_dark)
	c.ellipse(16, 84, 14, 13, stone_dark)
	c.ellipse(80, 84, 14, 13, stone_dark)
	c.ellipse(16, 82, 11, 10, stone)
	c.ellipse(80, 82, 11, 10, stone)
	# Глыба-голова.
	c.rect(26, 24, 44, 56, stone_dark)
	c.ellipse(48, 26, 22, 12, stone_dark)
	c.rect(29, 26, 38, 48, stone)
	c.ellipse(48, 28, 19, 9, stone)
	# Обломки-рога.
	c.polygon([Vector2(29, 26), Vector2(14, 6), Vector2(36, 20)], stone_dark)
	c.polygon([Vector2(67, 26), Vector2(82, 6), Vector2(60, 20)], stone_dark)
	c.polygon([Vector2(29, 24), Vector2(19, 11), Vector2(33, 20)], stone_light)
	c.polygon([Vector2(67, 24), Vector2(77, 11), Vector2(63, 20)], stone_light)
	# Надбровная плита и глаза.
	c.rect(27, 36, 42, 6, stone_dark)
	c.rect(32, 45, 32, 7, Color("0b110d"))
	c.radial_glow(40, 48.5, 7, _with_alpha(accent, 0.45))
	c.radial_glow(56, 48.5, 7, _with_alpha(accent, 0.45))
	c.circle(40, 48.5, 3.0, accent)
	c.circle(56, 48.5, 3.0, accent)
	c.circle(39.2, 47.6, 1.1, Color.WHITE)
	c.circle(55.2, 47.6, 1.1, Color.WHITE)
	# Решётка рта и трещины.
	c.rect(38, 62, 20, 3, Color("0b110d"))
	for i in range(3):
		c.rect(41 + i * 6, 60, 1.6, 7, stone_dark)
	c.line(Vector2(32, 30), Vector2(40, 34), 1.2, stone_dark)
	c.line(Vector2(63, 28), Vector2(58, 33), 1.2, stone_dark)
	c.line(Vector2(66, 60), Vector2(69, 72), 1.4, stone_dark)
	c.line(Vector2(30, 66), Vector2(27, 76), 1.2, stone_dark)
	# Мох.
	c.ellipse(37, 22, 8, 4, moss)
	c.ellipse(61, 24, 6, 3.4, moss)
	c.ellipse(14, 74, 6, 3.2, moss)
	c.ellipse(82, 76, 5, 3.0, moss)
	c.circle(46, 68, 2.2, moss)
	# Символ на груди.
	c.rect(42, 76, 12, 12, stone_dark)
	c.polygon([Vector2(48, 78), Vector2(52, 84), Vector2(48, 90), Vector2(44, 84)], accent)

static func _draw_enemy_fallback(c: Canvas, enemy_name: String) -> void:
	var h := stable_hash(enemy_name)
	var hue := _unit(h, 1) * 0.16 + 0.94
	var accent := _shift_hue(Color("ffb454"), hue - 0.96)
	var body := _shift_hue(Color("4a3a52"), hue - 0.96)
	var body_dark := _shift_hue(Color("241a2c"), hue - 0.96)
	c.gradient_rect(0, 0, 96, 96, Color("0d0a12"), body_dark)
	c.radial_glow(48, 50, 44, _with_alpha(accent, 0.15))
	c.ellipse(48, 98, 44, 26, body_dark)
	c.ellipse(48, 54, 28, 30, body_dark)
	c.ellipse(48, 58, 22, 24, body)
	c.polygon([Vector2(26, 34), Vector2(16, 8), Vector2(40, 26)], body_dark)
	c.polygon([Vector2(70, 34), Vector2(80, 8), Vector2(56, 26)], body_dark)
	c.polygon([Vector2(29, 32), Vector2(21, 15), Vector2(38, 27)], accent)
	c.polygon([Vector2(67, 32), Vector2(75, 15), Vector2(58, 27)], accent)
	# Глаза и клыкастая пасть.
	c.circle(38, 52, 4.6, Color("120c14"))
	c.circle(58, 52, 4.6, Color("120c14"))
	c.circle(38, 52, 3.2, accent)
	c.circle(58, 52, 3.2, accent)
	c.ellipse(50, 70, 12, 6, Color("120c14"))
	for i in range(4):
		var tx := 40.0 + i * 5.6
		var direction := 1.0 if i % 2 == 0 else -1.0
		c.polygon([Vector2(tx, 68), Vector2(tx + 3.4, 68), Vector2(tx + 1.7, 68 + 7.0 * direction)], Color("f2ead4"))
	# Вариативная деталь от имени.
	if _unit(h, 3) > 0.5:
		c.polygon([Vector2(48, 30), Vector2(54, 40), Vector2(48, 50), Vector2(42, 40)], _with_alpha(accent, 0.85))
	else:
		c.line(Vector2(30, 78), Vector2(38, 66), 2.0, accent)
		c.line(Vector2(66, 78), Vector2(58, 66), 2.0, accent)

# --- Фон Башни --------------------------------------------------------------

static func tower_background() -> Image:
	var w := TOWER_BACKGROUND_SIZE.x
	var h := TOWER_BACKGROUND_SIZE.y
	var c := Canvas.new(w, h, 1.0)
	# Небо: вертикальный градиент «ночная башня» (три опорных цвета, весь
	# холст непрозрачен — баннер всегда перекрывает фон под ним).
	var sky_mid := Color("0e192c")
	var half_h := int(h / 2)
	c.gradient_rect(0, 0, w, half_h + 1, COLOR_BG_TOP, sky_mid)
	c.gradient_rect(0, half_h, w, h - half_h, sky_mid, COLOR_BG_BOTTOM)
	var hh := stable_hash("infinite-tower-banner")
	# Луна и ореол (в видимой зоне баннера).
	var moon_x := float(w) * 0.855
	var moon_y := float(h) * 0.24
	c.radial_glow(moon_x, moon_y, float(h) * 0.34, _with_alpha(Color("bfe3f2"), 0.14))
	c.circle(moon_x, moon_y, float(h) * 0.095, Color("dfe9f5"))
	c.circle(moon_x - float(h) * 0.035, moon_y - float(h) * 0.03, float(h) * 0.03, Color("f7fcff"))
	c.circle(moon_x + float(h) * 0.04, moon_y + float(h) * 0.035, float(h) * 0.018, _with_alpha(Color("b9cbe0"), 0.7))
	# Звёзды.
	for i in range(150):
		var sx := int(_unit(hh, 100 + i) * float(w - 2)) + 1
		var sy := int(_unit(hh, 200 + i) * float(h) * 0.62) + 1
		var bright := _unit(hh, 300 + i)
		var star_color := Color("dce9ff") if i % 5 != 0 else Color("9fe6f2")
		var alpha := 0.25 + bright * 0.6
		c.rect(sx, sy, 1, 1, _with_alpha(star_color, alpha))
		if bright > 0.9:
			c.rect(sx - 1, sy, 1, 1, _with_alpha(star_color, alpha * 0.45))
			c.rect(sx + 1, sy, 1, 1, _with_alpha(star_color, alpha * 0.45))
			c.rect(sx, sy - 1, 1, 1, _with_alpha(star_color, alpha * 0.45))
			c.rect(sx, sy + 1, 1, 1, _with_alpha(star_color, alpha * 0.45))
	# Дальние гряды холмов у нижнего края.
	c.polygon([Vector2(0, 62), Vector2(120, 53), Vector2(280, 59), Vector2(460, 52), Vector2(660, 58), Vector2(840, 52), Vector2(1024, 57), Vector2(1024, 72), Vector2(0, 72)], Color("0a1322"))
	# Дальние башни-силуэты.
	_draw_tower_silhouette(c, 150, 72, 22, 44, Color("0b1526"), Color("0f1f36"), hh, 400)
	_draw_tower_silhouette(c, 860, 72, 24, 50, Color("0b1526"), Color("0f1f36"), hh, 500)
	_draw_tower_silhouette(c, 310, 72, 16, 34, Color("0c1728"), Color("10203a"), hh, 600)
	_draw_tower_silhouette(c, 700, 72, 18, 38, Color("0c1728"), Color("10203a"), hh, 700)
	# Центральная Башня (главный силуэт): ступенчатые ярусы + шпиль.
	_draw_tower_silhouette(c, 512, 72, 46, 68, Color("101d33"), Color("1b3152"), hh, 800)
	# Арки-мостики к боковым башням.
	c.rect(170, 58, 344, 3, Color("0d182b"))
	c.rect(556, 60, 264, 3, Color("0d182b"))
	for i in range(6):
		c.rect(196 + i * 54, 61, 2, 11, Color("0d182b"))
		c.rect(580 + i * 42, 63, 2, 9, Color("0d182b"))
	# Светящееся рунное кольцо вокруг центральной Башни.
	c.ring(512, 42, 21, 21, 1.2, _with_alpha(COLOR_ACCENT, 0.4))
	c.ring(512, 42, 25, 25, 0.8, _with_alpha(COLOR_ACCENT_STRONG, 0.24))
	for i in range(8):
		var angle := float(i) / 8.0 * TAU + 0.35
		var rx := 512.0 + cos(angle) * 21.0
		var ry := 42.0 + sin(angle) * 21.0
		c.circle(rx, ry, 1.1, _with_alpha(COLOR_ACCENT, 0.8))
	# Туман у основания и передний план.
	c.ellipse(220, 66, 180, 6, _with_alpha(Color("3d6488"), 0.10))
	c.ellipse(800, 67, 190, 6, _with_alpha(Color("3d6488"), 0.09))
	c.ellipse(512, 64, 150, 5, _with_alpha(Color("7ed8e8"), 0.07))
	c.polygon([Vector2(0, 68), Vector2(90, 65), Vector2(230, 70), Vector2(420, 67), Vector2(620, 70), Vector2(820, 66), Vector2(1024, 69), Vector2(1024, 72), Vector2(0, 72)], Color("05080f"))
	return c.finish(w, h)

static func _draw_tower_silhouette(c: Canvas, cx: float, base_y: float, width: float, height: float, body: Color, edge: Color, h: int, salt: int) -> void:
	var half := width * 0.5
	var top_y := base_y - height
	# Основание (нижний ярус).
	var base_h := height * 0.48
	c.rect(cx - half, base_y - base_h, width, base_h, body)
	c.rect(cx - half, base_y - base_h, width * 0.28, base_h, edge)
	# Средний ярус.
	var mid_w := width * 0.64
	var mid_h := height * 0.30
	var mid_y := base_y - base_h - mid_h
	c.rect(cx - mid_w * 0.5, mid_y, mid_w, mid_h + 1.0, body)
	c.rect(cx - mid_w * 0.5, mid_y, mid_w * 0.26, mid_h, edge)
	# Верхний ярус и шпиль.
	var top_w := width * 0.36
	var top_h := height * 0.14
	var top_y2 := mid_y - top_h
	c.rect(cx - top_w * 0.5, top_y2, top_w, top_h + 1.0, body)
	c.polygon([Vector2(cx - top_w * 0.5, top_y2), Vector2(cx, top_y - height * 0.08), Vector2(cx + top_w * 0.5, top_y2)], body)
	# Зубцы на ярусах.
	var tooth := maxf(1.6, width * 0.09)
	var tooth_h := maxf(1.6, height * 0.035)
	for i in range(4):
		var tx := cx - half + (width - tooth) * float(i) / 3.0
		c.rect(tx, base_y - base_h - tooth_h, tooth, tooth_h, body)
	# Окна: детерминированно зажжённые.
	var rows := maxi(2, int(height / 9.0))
	var cols := 3
	for row in range(rows):
		for col in range(cols):
			if _unit(h, salt + row * 7 + col) < 0.42:
				continue
			var cw := maxf(1.6, width * 0.07)
			var ch := maxf(2.0, height * 0.045)
			var frac := float(col + 0.5) / float(cols)
			var wx := cx - width * 0.5 * 0.62 + width * 0.62 * frac - cw * 0.5
			var wy := base_y - height * 0.10 - float(row) * height * 0.115
			if wy < top_y + height * 0.22:
				continue
			var warm := _unit(h, salt + row * 11 + col + 50) > 0.35
			c.rect(wx, wy, cw, ch, _with_alpha(Color("f2c46d") if warm else Color("7ed8e8"), 0.85))

# --- Иконки ----------------------------------------------------------------

static func icon(icon_name: String) -> Image:
	var c := Canvas.new(ICON_SIZE, ICON_SIZE, float(SUPERSAMPLE))
	var light := COLOR_TEXT
	var accent := COLOR_ACCENT
	var gold := COLOR_GOLD
	var danger := COLOR_DANGER
	var muted := COLOR_MUTED
	var success := COLOR_SUCCESS
	match icon_name:
		"start":
			# Скрещённые клинки.
			c.line(Vector2(7.5, 24.5), Vector2(23.5, 8.5), 3.0, light)
			c.line(Vector2(10.0, 21.5), Vector2(16.5, 22.0), 2.4, gold)
			c.line(Vector2(24.5, 24.5), Vector2(8.5, 8.5), 3.0, accent)
			c.line(Vector2(22.0, 21.5), Vector2(15.5, 22.0), 2.4, gold)
			c.circle(16, 16.5, 1.8, gold)
		"pause":
			c.rect(9, 7, 4.5, 18, accent)
			c.rect(18.5, 7, 4.5, 18, accent)
		"speed":
			c.line(Vector2(7, 7.5), Vector2(15, 16), 2.8, accent)
			c.line(Vector2(15, 16), Vector2(7, 24.5), 2.8, accent)
			c.line(Vector2(16.5, 7.5), Vector2(24.5, 16), 2.8, light)
			c.line(Vector2(24.5, 16), Vector2(16.5, 24.5), 2.8, light)
		"focus":
			c.ring(16, 16, 8.5, 8.5, 2.2, danger)
			c.line(Vector2(16, 2.5), Vector2(16, 8.5), 2.0, danger)
			c.line(Vector2(16, 23.5), Vector2(16, 29.5), 2.0, danger)
			c.line(Vector2(2.5, 16), Vector2(8.5, 16), 2.0, danger)
			c.line(Vector2(23.5, 16), Vector2(29.5, 16), 2.0, danger)
			c.circle(16, 16, 2.6, light)
		"guild_day":
			c.circle(16, 16, 5.6, gold)
			for i in range(8):
				var angle := float(i) / 8.0 * TAU
				var from := Vector2(16, 16) + Vector2(cos(angle), sin(angle)) * 8.6
				var to := Vector2(16, 16) + Vector2(cos(angle), sin(angle)) * 12.6
				c.line(from, to, 2.2, gold)
			c.circle(13.8, 13.8, 1.8, Color("fff1c4"))
		"summon":
			_draw_star(c, 15.5, 16, 11.5, 4.8, 5, -90.0, gold)
			_draw_star(c, 25.5, 7.0, 3.4, 1.3, 4, 0.0, accent)
		"summon_multi":
			_draw_star(c, 8.5, 10.0, 5.2, 2.2, 5, -90.0, gold)
			_draw_star(c, 21.5, 8.5, 6.2, 2.6, 5, -90.0, gold)
			_draw_star(c, 16.0, 21.5, 6.8, 2.9, 5, -90.0, accent)
		"missions":
			c.rect(8, 6, 16, 20, Color("e8dcc0"))
			c.rect(6, 5, 20, 3.6, Color("c9b48a"))
			c.rect(6, 23.4, 20, 3.6, Color("c9b48a"))
			c.rect(11, 11.5, 10, 1.8, Color("6b5a3a"))
			c.rect(11, 15.5, 8, 1.8, Color("6b5a3a"))
			c.rect(11, 19.5, 10, 1.8, Color("6b5a3a"))
			c.circle(22.5, 21.5, 2.2, Color("d96a5a"))
		"buy":
			c.rect(13.2, 6.5, 5.6, 3.2, gold)
			c.rect(13.8, 9.5, 4.4, 5.0, light)
			c.circle(16, 20.5, 7.2, accent)
			c.circle(16, 21.0, 5.6, Color("ff9d9d"))
			c.circle(13.8, 19.0, 1.4, Color("ffd7d7"))
		"sell":
			c.rect(9.4, 8.0, 4.2, 2.6, gold)
			c.rect(9.8, 10.4, 3.4, 4.0, light)
			c.circle(11.5, 20.0, 5.6, accent)
			c.circle(11.5, 20.4, 4.3, Color("ff9d9d"))
			c.circle(22.5, 22.0, 5.6, gold)
			c.ring(22.5, 22.0, 3.4, 3.4, 1.3, Color("a87b2f"))
			c.circle(22.5, 22.0, 1.2, Color("fff1c4"))
		"transfer":
			c.line(Vector2(5, 11), Vector2(24, 11), 2.6, accent)
			c.polygon([Vector2(21, 6), Vector2(21, 16), Vector2(28, 11)], accent)
			c.line(Vector2(27, 21), Vector2(8, 21), 2.6, light)
			c.polygon([Vector2(11, 16), Vector2(11, 26), Vector2(4, 21)], light)
		"promote":
			# Стрелка вверх из резерва в отряд: подъём к строю.
			c.line(Vector2(16, 27), Vector2(16, 10), 3.0, accent)
			c.polygon([Vector2(16, 4), Vector2(24.5, 13.5), Vector2(7.5, 13.5)], accent)
			c.line(Vector2(7, 28), Vector2(25, 28), 2.4, light)
			c.circle(16, 21.5, 2.2, gold)
		"demote":
			# Стрелка вниз из отряда в резерв: спуск в запас.
			c.line(Vector2(16, 5), Vector2(16, 22), 3.0, light)
			c.polygon([Vector2(16, 28), Vector2(24.5, 18.5), Vector2(7.5, 18.5)], light)
			c.line(Vector2(7, 4), Vector2(25, 4), 2.4, accent)
			c.circle(16, 10.5, 2.2, gold)
		"praise":
			c.line(Vector2(7, 18), Vector2(15, 10), 3.0, success)
			c.line(Vector2(15, 10), Vector2(23, 18), 3.0, success)
			c.line(Vector2(7, 25), Vector2(15, 17), 2.2, success)
			c.line(Vector2(15, 17), Vector2(23, 25), 2.2, success)
			_draw_star(c, 25, 7.5, 3.4, 1.3, 4, 0.0, gold)
		"reprimand":
			c.line(Vector2(7, 13), Vector2(15, 21), 3.0, danger)
			c.line(Vector2(15, 21), Vector2(23, 13), 3.0, danger)
			c.line(Vector2(7, 21), Vector2(15, 29), 2.2, danger)
			c.line(Vector2(15, 29), Vector2(23, 21), 2.2, danger)
		"rest":
			c.crescent(15, 16.5, 10.5, 20.5, 12.5, 8.6, gold)
			_draw_star(c, 24.5, 8.0, 2.8, 1.1, 4, 0.0, light)
		"save":
			c.rect(5, 5, 22, 22, Color("3a8ca6"))
			c.rect(5, 5, 22, 2.2, accent)
			c.rect(9, 17, 14, 7.5, light)
			c.rect(10.5, 5.5, 11, 8.5, Color("1b2740"))
			c.rect(16.5, 7.5, 2.6, 4.5, light)
		"floor":
			c.polygon([Vector2(12, 28), Vector2(12, 13), Vector2(9, 13), Vector2(9, 8), Vector2(12.5, 8), Vector2(12.5, 5), Vector2(19.5, 5), Vector2(19.5, 8), Vector2(23, 8), Vector2(23, 13), Vector2(20, 13), Vector2(20, 28)], accent)
			c.rect(13.5, 13.5, 5, 5.5, gold)
			c.rect(14.5, 21.5, 3, 6.5, Color("10263a"))
		"gold":
			c.circle(16, 16, 11, gold)
			c.ring(16, 16, 8.3, 8.3, 1.4, Color("a87b2f"))
			_draw_star(c, 16, 16, 4.2, 1.9, 4, 0.0, Color("fff1c4"))
		"guild":
			c.rect(7.5, 4, 2.6, 24, light)
			c.polygon([Vector2(10.5, 6), Vector2(26, 9.5), Vector2(21, 13.5), Vector2(26, 17.5), Vector2(10.5, 20)], accent)
			c.circle(14.5, 12.2, 2.0, gold)
		"party":
			c.circle(16, 9.5, 4.0, light)
			c.polygon([Vector2(8.5, 28), Vector2(10.5, 18.5), Vector2(16, 15.5), Vector2(21.5, 18.5), Vector2(23.5, 28)], accent)
			c.circle(6.5, 13, 2.7, muted)
			c.polygon([Vector2(2.5, 28), Vector2(4, 21), Vector2(9, 19.5), Vector2(9, 28)], muted)
			c.circle(25.5, 13, 2.7, muted)
			c.polygon([Vector2(29.5, 28), Vector2(28, 21), Vector2(23, 19.5), Vector2(23, 28)], muted)
		"battle":
			c.line(Vector2(7.5, 24.5), Vector2(24.5, 7.5), 3.0, light)
			c.line(Vector2(24.5, 24.5), Vector2(7.5, 7.5), 3.0, danger)
			c.line(Vector2(9, 19), Vector2(13, 23), 2.4, gold)
			c.line(Vector2(23, 19), Vector2(19, 23), 2.4, gold)
		"controls":
			c.line(Vector2(4.5, 9), Vector2(27.5, 9), 1.8, muted)
			c.line(Vector2(4.5, 16), Vector2(27.5, 16), 1.8, muted)
			c.line(Vector2(4.5, 23), Vector2(27.5, 23), 1.8, muted)
			c.circle(12, 9, 3.0, accent)
			c.circle(21, 16, 3.0, light)
			c.circle(10, 23, 3.0, gold)
		_:
			# Неизвестная иконка: нейтральный ромб-заглушка.
			c.polygon([Vector2(16, 4), Vector2(28, 16), Vector2(16, 28), Vector2(4, 16)], muted)
			c.polygon([Vector2(16, 9), Vector2(23, 16), Vector2(16, 23), Vector2(9, 16)], Color("0d1422"))
	return c.finish(ICON_SIZE, ICON_SIZE)

static func _draw_star(c: Canvas, cx: float, cy: float, outer_r: float, inner_r: float, points: int, rotation_deg: float, color: Color) -> void:
	var verts: Array = []
	var start := deg_to_rad(rotation_deg)
	for i in range(points * 2):
		var angle := start + float(i) * PI / float(points)
		var radius := outer_r if i % 2 == 0 else inner_r
		verts.append(Vector2(cx + cos(angle) * radius, cy + sin(angle) * radius))
	c.polygon(verts, color)
