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
# Боевая арена (этап 33): полноростовые оригинальные спрайты бойцов и фон
# арены в духе 2D anime RPG. Спрайты рисуются на прозрачном фоне (RGBA),
# фон арены — полностью непрозрачный.
const BATTLE_SPRITE_SIZE := Vector2i(96, 128)
const ARENA_BACKGROUND_SIZE := Vector2i(720, 240)
# Хаб-лобби (этап 36): оригинальный фон лагеря у подножия Башни и иконки
# интерактивных точек (место призыва, таверна, торговец, доска заказов,
# шатёр отряда, врата Башни, переключатель хаба).
const HUB_BACKGROUND_SIZE := Vector2i(960, 360)
# Обыватели и ремесленники (этап 38): портреты 96×96 и спрайты для хаба 64×96
# для 6 профессий в двух редкостях (N/R) — оригинальная процедурная графика.
const CITIZEN_PORTRAIT_SIZE := 96
const CITIZEN_SPRITE_SIZE := Vector2i(64, 96)
const CITIZEN_PORTRAIT_DIR := "res://assets/generated/portraits/citizens"
const CITIZEN_SPRITE_DIR := "res://assets/generated/hub/citizens"
const CITIZEN_PROFESSION_IDS: Array[String] = [
	"prof_cook", "prof_carpenter", "prof_merchant", "prof_storyteller", "prof_blacksmith", "prof_herbalist"
]
const CITIZEN_RARITIES: Array[String] = ["N", "R"]
const CITIZEN_KINDS := {
	"prof_cook": "cook",
	"prof_carpenter": "carpenter",
	"prof_merchant": "merchant",
	"prof_storyteller": "storyteller",
	"prof_blacksmith": "blacksmith",
	"prof_herbalist": "herbalist"
}

const GENERATED_DIR := "res://assets/generated"
const HERO_PORTRAIT_DIR := GENERATED_DIR + "/portraits/heroes"
const ENEMY_PORTRAIT_DIR := GENERATED_DIR + "/portraits/enemies"
const BACKGROUND_DIR := GENERATED_DIR + "/backgrounds"
const ICON_DIR := GENERATED_DIR + "/icons"
const ARENA_DIR := GENERATED_DIR + "/arena"
const ARENA_HERO_DIR := ARENA_DIR + "/heroes"
const ARENA_ENEMY_DIR := ARENA_DIR + "/enemies"
const ARENA_BACKGROUND_FILE := ARENA_DIR + "/arena_background.png"
const HUB_DIR := GENERATED_DIR + "/hub"
const HUB_BACKGROUND_FILE := HUB_DIR + "/hub_background.png"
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
	{"id": "g105", "class": "Алхимик", "rarity": "N"},
	{"id": "g106", "class": "Кровавый охотник", "rarity": "R"},
	{"id": "g107", "class": "Шаман", "rarity": "SR"},
	{"id": "g108", "class": "Воевода", "rarity": "R"},
	{"id": "g109", "class": "Звездочёт", "rarity": "SR"},
	{"id": "g110", "class": "Магус", "rarity": "SSR"},
	{"id": "g111", "class": "Мистик", "rarity": "SR"},
	{"id": "g112", "class": "Егерь", "rarity": "R"},
	{"id": "g113", "class": "Хранитель рун", "rarity": "SR"},
	{"id": "g114", "class": "Савант", "rarity": "N"},
	{"id": "g115", "class": "Альтернативный Варвар", "rarity": "R"},
	{"id": "g116", "class": "Альтернативный Воин", "rarity": "N"},
	{"id": "g117", "class": "Альтернативный монах", "rarity": "R"},
	{"id": "g118", "class": "Альтернативный Плут", "rarity": "R"},
	{"id": "g119", "class": "Неупокоенная душа", "rarity": "SSR"},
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
	"controls", "hub", "hub_summon", "hub_tavern", "hub_merchant",
	"hub_missions", "hub_barracks", "hub_gate",
	"hub_kitchen", "hub_forge", "hub_workshop", "hub_infirmary",
	"prof_cook", "prof_carpenter", "prof_merchant", "prof_storyteller",
	"prof_blacksmith", "prof_herbalist", "summon_civilian",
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

## Путь боевого спрайта героя (пустая строка для небезопасного id).
static func battle_hero_path(hero_id: String) -> String:
	var slug := safe_slug(hero_id)
	if slug.is_empty():
		return ""
	return "%s/%s.png" % [ARENA_HERO_DIR, slug]

## Путь боевого спрайта известного врага (пустая строка для неизвестного).
static func battle_enemy_path(enemy_name: String) -> String:
	var key := enemy_file_key(enemy_name)
	if key.is_empty():
		return ""
	return "%s/%s.png" % [ARENA_ENEMY_DIR, key]

static func arena_background_path() -> String:
	return ARENA_BACKGROUND_FILE

static func hub_background_path() -> String:
	return HUB_BACKGROUND_FILE

## Путь портрета обывателя: `portraits/citizens/<profession>_<rarity>.png`.
## Неизвестная профессия/редкость → пустая строка.
static func citizen_portrait_path(profession_id: String, rarity: String = "N") -> String:
	var slug := safe_slug(profession_id)
	var rarity_key := rarity.strip_edges().to_upper()
	if slug.is_empty() or not CITIZEN_PROFESSION_IDS.has(slug) or not CITIZEN_RARITIES.has(rarity_key):
		return ""
	return "%s/%s_%s.png" % [CITIZEN_PORTRAIT_DIR, slug, rarity_key.to_lower()]

## Путь спрайта обывателя для хаба: `hub/citizens/<profession>_<rarity>.png`.
static func citizen_sprite_path(profession_id: String, rarity: String = "N") -> String:
	var slug := safe_slug(profession_id)
	var rarity_key := rarity.strip_edges().to_upper()
	if slug.is_empty() or not CITIZEN_PROFESSION_IDS.has(slug) or not CITIZEN_RARITIES.has(rarity_key):
		return ""
	return "%s/%s_%s.png" % [CITIZEN_SPRITE_DIR, slug, rarity_key.to_lower()]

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
	for hero in HERO_SPECS:
		var battle_hero_id := String(hero["id"])
		specs.append({
			"kind": "battle_hero",
			"path": battle_hero_path(battle_hero_id),
			"params": {
				"hero_id": battle_hero_id,
				"hero_class": String(hero["class"]),
				"rarity": String(hero["rarity"]),
			},
			"width": BATTLE_SPRITE_SIZE.x,
			"height": BATTLE_SPRITE_SIZE.y,
		})
	for enemy in ENEMY_SPECS:
		var battle_enemy_name := String(enemy["name"])
		specs.append({
			"kind": "battle_enemy",
			"path": battle_enemy_path(battle_enemy_name),
			"params": {"enemy_name": battle_enemy_name},
			"width": BATTLE_SPRITE_SIZE.x,
			"height": BATTLE_SPRITE_SIZE.y,
		})
	specs.append({
		"kind": "arena_background",
		"path": arena_background_path(),
		"params": {},
		"width": ARENA_BACKGROUND_SIZE.x,
		"height": ARENA_BACKGROUND_SIZE.y,
	})
	specs.append({
		"kind": "hub_background",
		"path": hub_background_path(),
		"params": {},
		"width": HUB_BACKGROUND_SIZE.x,
		"height": HUB_BACKGROUND_SIZE.y,
	})
	for profession_id in CITIZEN_PROFESSION_IDS:
		for rarity in CITIZEN_RARITIES:
			specs.append({
				"kind": "citizen_portrait",
				"path": citizen_portrait_path(profession_id, rarity),
				"params": {"profession_id": profession_id, "rarity": rarity},
				"width": CITIZEN_PORTRAIT_SIZE,
				"height": CITIZEN_PORTRAIT_SIZE,
			})
			specs.append({
				"kind": "citizen_sprite",
				"path": citizen_sprite_path(profession_id, rarity),
				"params": {"profession_id": profession_id, "rarity": rarity},
				"width": CITIZEN_SPRITE_SIZE.x,
				"height": CITIZEN_SPRITE_SIZE.y,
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
		"battle_hero":
			return battle_hero_sprite(
				String(params.get("hero_id", "")),
				String(params.get("hero_class", "")),
				String(params.get("rarity", ""))
			)
		"battle_enemy":
			return battle_enemy_sprite(String(params.get("enemy_name", "")))
		"arena_background":
			return arena_background()
		"hub_background":
			return hub_background()
		"citizen_portrait":
			return citizen_portrait(
				String(params.get("profession_id", "")),
				String(params.get("rarity", "N"))
			)
		"citizen_sprite":
			return citizen_sprite(
				String(params.get("profession_id", "")),
				String(params.get("rarity", "N"))
			)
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
		"Алхимик":
			return "alchemist"
		"Кровавый охотник":
			return "blood_hunter"
		"Шаман":
			return "shaman"
		"Воевода":
			return "warlord"
		"Звездочёт":
			return "stargazer"
		"Магус":
			return "magus"
		"Мистик":
			return "mystic"
		"Егерь":
			return "jaeger"
		"Хранитель рун":
			return "runekeeper"
		"Савант":
			return "savant"
		"Альтернативный Варвар":
			return "alt_barbarian"
		"Альтернативный Воин":
			return "alt_fighter"
		"Альтернативный монах":
			return "alt_monk"
		"Альтернативный Плут":
			return "alt_rogue"
		"Неупокоенная душа":
			return "lingering_soul"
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
		"alchemist":
			primary = Color("3f8f73")
			primary_dark = Color("1e4a3b")
			accent = Color("b6f06a")
			skin = Color("e3b58a")
			skin_dark = Color("b98863")
			metal = Color("cfd6c2")
			metal_dark = Color("6f7a68")
			hair = Color("5b4636")
			emblem = "flask"
		"blood_hunter":
			primary = Color("7a2330")
			primary_dark = Color("3a1018")
			accent = Color("ff7b6b")
			skin = Color("dcb596")
			skin_dark = Color("b08a6e")
			metal = Color("b9b3c2")
			metal_dark = Color("5a5263")
			hair = Color("1c1a22")
			emblem = "fang"
		"shaman":
			primary = Color("4a7a5d")
			primary_dark = Color("264530")
			accent = Color("f2c46d")
			skin = Color("d9a878")
			skin_dark = Color("aa7b55")
			metal = Color("c9b28a")
			metal_dark = Color("7b6748")
			hair = Color("2c2620")
			emblem = "totem"
		"warlord":
			primary = Color("2f5f97")
			primary_dark = Color("173254")
			accent = COLOR_GOLD
			skin = Color("e3b58a")
			skin_dark = Color("b98863")
			metal = Color("ccd6e4")
			metal_dark = Color("6f7d93")
			hair = Color("4a3424")
			emblem = "banner"
		"stargazer":
			primary = Color("3d3a86")
			primary_dark = Color("1d1b4a")
			accent = Color("9fd8ff")
			skin = Color("e7c6a8")
			skin_dark = Color("b99374")
			metal = Color("d8d6ee")
			metal_dark = Color("6d6aa0")
			hair = Color("cfd2f0")
			emblem = "constellation"
		"magus":
			primary = Color("5a4b78")
			primary_dark = Color("2c2340")
			accent = Color("ffcf7a")
			skin = Color("e3b58a")
			skin_dark = Color("b98863")
			metal = Color("d6d0dc")
			metal_dark = Color("777083")
			hair = Color("2e2730")
			emblem = "rune"
		"mystic":
			primary = Color("4b3f9e")
			primary_dark = Color("241c54")
			accent = Color("a9f0ff")
			skin = Color("e6c8ae")
			skin_dark = Color("b99478")
			metal = Color("cfd3ea")
			metal_dark = Color("6a6e93")
			hair = Color("d8d4f5")
			emblem = "psi"
		"jaeger":
			primary = Color("5a4632")
			primary_dark = Color("2c2118")
			accent = Color("c8e07a")
			skin = Color("d9b08a")
			skin_dark = Color("a97f5e")
			metal = Color("a8a08a")
			metal_dark = Color("5e5a4a")
			hair = Color("2a241c")
			emblem = "paw"
		"runekeeper":
			primary = Color("3d5f78")
			primary_dark = Color("1d3040")
			accent = Color("7fe0ff")
			skin = Color("e3b58a")
			skin_dark = Color("b98863")
			metal = Color("c9d4e2")
			metal_dark = Color("697b8f")
			hair = Color("6b5a44")
			emblem = "runehammer"
		"savant":
			primary = Color("3f6f6a")
			primary_dark = Color("1d3a38")
			accent = Color("ffe08a")
			skin = Color("e7c6a8")
			skin_dark = Color("b99374")
			metal = Color("d8d0b8")
			metal_dark = Color("7a7460")
			hair = Color("4a3b2a")
			emblem = "scroll"
		"alt_barbarian":
			primary = Color("9a3b2f")
			primary_dark = Color("4d1c18")
			accent = Color("ffb35c")
			skin = Color("d7a37b")
			skin_dark = Color("a67752")
			metal = Color("b8b0a4")
			metal_dark = Color("61594f")
			hair = Color("3a2418")
			emblem = "fury"
		"alt_fighter":
			primary = Color("4f6a8a")
			primary_dark = Color("25364a")
			accent = Color("e8d27a")
			skin = Color("e3b58a")
			skin_dark = Color("b98863")
			metal = Color("ccd6e2")
			metal_dark = Color("6d7c8c")
			hair = Color("3f3126")
			emblem = "stance"
		"alt_monk":
			primary = Color("a86a2c")
			primary_dark = Color("573516")
			accent = Color("ffe7a8")
			skin = Color("d9b082")
			skin_dark = Color("a88057")
			metal = Color("d9c9a8")
			metal_dark = Color("7d6c50")
			hair = Color("2a1f18")
			emblem = "fist"
		"alt_rogue":
			primary = Color("4a3558")
			primary_dark = Color("241a2c")
			accent = Color("d7a6ff")
			skin = Color("e0bda0")
			skin_dark = Color("b08c70")
			metal = Color("bfc6d4")
			metal_dark = Color("5e6472")
			hair = Color("1e1a24")
			emblem = "dagger"
		"lingering_soul":
			primary = Color("3f7d84")
			primary_dark = Color("1b3c42")
			accent = Color("b6f7ff")
			skin = Color("cfe6e4")
			skin_dark = Color("9fbdbc")
			metal = Color("d5ecee")
			metal_dark = Color("5f8287")
			hair = Color("bfe9ee")
			emblem = "soul"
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
		"alchemist":
			_draw_hero_alchemist(c, style, h)
		"blood_hunter":
			_draw_hero_blood_hunter(c, style, h)
		"shaman":
			_draw_hero_shaman(c, style, h)
		"warlord":
			_draw_hero_warlord(c, style, h)
		"stargazer":
			_draw_hero_stargazer(c, style, h)
		"magus":
			_draw_hero_magus(c, style, h)
		"mystic":
			_draw_hero_mystic(c, style, h)
		"jaeger":
			_draw_hero_jaeger(c, style, h)
		"runekeeper":
			_draw_hero_runekeeper(c, style, h)
		"savant":
			_draw_hero_savant(c, style, h)
		"alt_barbarian":
			_draw_hero_alt_barbarian(c, style, h)
		"alt_fighter":
			_draw_hero_alt_fighter(c, style, h)
		"alt_monk":
			_draw_hero_alt_monk(c, style, h)
		"alt_rogue":
			_draw_hero_alt_rogue(c, style, h)
		"lingering_soul":
			_draw_hero_lingering_soul(c, style, h)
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
		"flask":
			c.ellipse(48, 86, 4.6, 5.4, color)
			c.rect(46, 78, 4, 5, color)
			c.rect(45, 77, 6, 2, style["primary_dark"] as Color)
			c.ellipse(48, 87, 2.2, 2.6, style["primary_dark"] as Color)
		"fang":
			c.polygon([Vector2(43, 78), Vector2(48, 92), Vector2(53, 78)], color)
			c.polygon([Vector2(45.5, 80), Vector2(48, 86), Vector2(50.5, 80)], style["primary_dark"] as Color)
		"totem":
			c.rect(45, 78, 6, 14, color)
			c.circle(48, 80, 4, color)
			c.circle(48, 88, 3.2, style["primary_dark"] as Color)
		"banner":
			c.line(Vector2(43, 78), Vector2(43, 93), 2.2, color)
			c.polygon([Vector2(43, 79), Vector2(57, 82), Vector2(43, 87)], color)
			c.circle(43, 78, 1.8, style["primary_dark"] as Color)
		"constellation":
			_draw_star(c, 48, 82, 4.2, 1.7, 4, 0.0, color)
			c.circle(40, 88, 1.8, color)
			c.circle(56, 88, 1.8, color)
			c.line(Vector2(43, 85), Vector2(40, 88), 1.0, color)
			c.line(Vector2(53, 85), Vector2(56, 88), 1.0, color)
		"rune":
			c.line(Vector2(48, 78), Vector2(48, 92), 2.4, color)
			c.line(Vector2(42, 82), Vector2(54, 82), 2.0, color)
			c.line(Vector2(43, 88), Vector2(53, 88), 1.8, color)
			c.circle(48, 82, 1.6, style["primary_dark"] as Color)
		"psi":
			c.ring(48, 85, 6.6, 6.6, 1.6, color)
			c.ring(48, 85, 3.8, 3.8, 1.4, color)
			c.circle(48, 85, 1.5, color)
		"paw":
			c.ellipse(48, 88, 4.6, 3.8, color)
			for i in range(3):
				c.circle(42.5 + i * 5.5, 81.5 - absf(i - 1) * 1.2, 1.8, color)
		"runehammer":
			c.line(Vector2(48, 78), Vector2(48, 93), 2.4, color)
			c.polygon([Vector2(40, 77), Vector2(56, 77), Vector2(54, 85), Vector2(42, 85)], color)
			c.circle(48, 81, 1.4, style["primary_dark"] as Color)
		"scroll":
			c.rect(40, 79, 16, 12, color)
			c.rect(38, 78, 4, 14, style["primary_dark"] as Color)
			c.rect(54, 78, 4, 14, style["primary_dark"] as Color)
			c.line(Vector2(43, 83), Vector2(53, 83), 1.4, style["primary_dark"] as Color)
			c.line(Vector2(43, 87), Vector2(50, 87), 1.4, style["primary_dark"] as Color)
		"fury":
			c.polygon([Vector2(43, 79), Vector2(48, 92), Vector2(53, 79), Vector2(48, 84)], color)
			c.line(Vector2(40, 86), Vector2(43, 80), 1.6, color)
			c.line(Vector2(56, 86), Vector2(53, 80), 1.6, color)
		"stance":
			c.polygon([Vector2(41, 79), Vector2(55, 79), Vector2(55, 87), Vector2(48, 93), Vector2(41, 87)], color)
			c.line(Vector2(48, 79), Vector2(48, 92), 1.6, style["primary_dark"] as Color)
		"fist":
			c.ellipse(48, 86, 6.2, 5.4, color)
			c.rect(41.5, 77, 13, 4.4, color)
			c.line(Vector2(45, 83), Vector2(45, 90), 1.2, style["primary_dark"] as Color)
			c.line(Vector2(51, 83), Vector2(51, 90), 1.2, style["primary_dark"] as Color)
		"dagger":
			c.polygon([Vector2(48, 77), Vector2(52, 85), Vector2(48, 93), Vector2(44, 85)], color)
			c.line(Vector2(42, 85), Vector2(54, 85), 2.0, color)
		"soul":
			c.ellipse(48, 85, 5.6, 7.2, color)
			c.ellipse(48, 91, 3.0, 4.2, _with_alpha(color, 0.6))
			c.circle(46, 83, 1.2, style["primary_dark"] as Color)
			c.circle(50, 83, 1.2, style["primary_dark"] as Color)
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

# --- Homebrew-классы (этап 39): портреты ------------------------------------
# Оригинальные силуэты по мотивам архетипов: алхимик с колбами и очками,
# кровавый охотник с багровыми клинками/воротником, шаман с тотемом и перьями,
# воевода со знаменем и гребенчатым шлемом, звездочёт со звёздным посохом и
# созвездиями, магус с рунным клинком и зачарованной бронёй.

static func _draw_hero_alchemist(c: Canvas, style: Dictionary, h: int) -> void:
	var primary: Color = style["primary"]
	var primary_dark: Color = style["primary_dark"]
	var accent: Color = style["accent"]
	var metal: Color = style["metal"]
	var metal_dark: Color = style["metal_dark"]
	var skin_dark: Color = style["skin_dark"]
	c.ellipse(48, 98, 42, 25, primary_dark)
	c.polygon([Vector2(26, 92), Vector2(48, 72), Vector2(70, 92)], primary)
	# Фартук и ремень с пробирками.
	c.rect(33, 80, 30, 16, _with_alpha(metal, 0.85))
	c.rect(33, 80, 30, 3.4, primary_dark)
	for i in range(3):
		c.rect(37 + i * 8, 86, 4, 8, _with_alpha(accent, 0.9))
		c.rect(37 + i * 8, 86, 4, 2, primary_dark)
	# Голова, волосы и защитные очки на лбу.
	c.rect(41, 60, 14, 15, skin_dark)
	_draw_head(c, style, 46.0)
	c.ellipse(48, 34, 19, 11, style["hair"] as Color)
	c.ring(40, 37, 5.2, 4.2, 1.8, metal_dark)
	c.ring(56, 37, 5.2, 4.2, 1.8, metal_dark)
	c.circle(40, 37, 2.8, accent)
	c.circle(56, 37, 2.8, accent)
	c.line(Vector2(45, 37), Vector2(51, 37), 1.6, metal_dark)
	# Капюшон-воротник.
	c.polygon([Vector2(27, 54), Vector2(20, 74), Vector2(34, 72)], primary)
	c.polygon([Vector2(69, 54), Vector2(76, 74), Vector2(62, 72)], primary)
	_draw_eyes(c, accent, 47.0, 6.5)
	_draw_chest_emblem(c, style, accent)
	# Колба с кислотой в руке.
	c.radial_glow(78, 70, 13, _with_alpha(accent, 0.45))
	c.ellipse(78, 74, 6.2, 7.2, _with_alpha(accent, 0.9))
	c.rect(75.4, 62, 5.2, 8, metal)
	c.rect(74.4, 60.4, 7.2, 2.4, metal_dark)
	c.ellipse(78, 75, 2.8, 3.4, _with_alpha(Color.WHITE, 0.35))
	if _unit(h, 5) > 0.5:
		c.circle(30, 30, 2.0, _with_alpha(accent, 0.8))
		c.line(Vector2(30, 24), Vector2(30, 30), 1.2, _with_alpha(accent, 0.6))

static func _draw_hero_blood_hunter(c: Canvas, style: Dictionary, h: int) -> void:
	var primary: Color = style["primary"]
	var primary_dark: Color = style["primary_dark"]
	var accent: Color = style["accent"]
	var metal: Color = style["metal"]
	var skin: Color = style["skin"]
	var skin_dark: Color = style["skin_dark"]
	# Тёмный плащ и высокий воротник.
	c.ellipse(48, 98, 44, 26, primary_dark)
	c.polygon([Vector2(24, 70), Vector2(34, 50), Vector2(42, 68)], primary_dark)
	c.polygon([Vector2(72, 70), Vector2(62, 50), Vector2(54, 68)], primary_dark)
	c.polygon([Vector2(28, 92), Vector2(48, 72), Vector2(68, 92)], primary)
	# Голова, волосы, шрам и багровые глаза.
	c.rect(41, 60, 14, 15, skin_dark)
	_draw_head(c, style, 46.0)
	c.ellipse(48, 32, 19, 12, style["hair"] as Color)
	c.polygon([Vector2(30, 38), Vector2(38, 24), Vector2(46, 36)], style["hair"] as Color)
	c.polygon([Vector2(50, 36), Vector2(58, 24), Vector2(66, 38)], style["hair"] as Color)
	c.line(Vector2(57, 42), Vector2(60, 52), 1.4, _with_alpha(accent, 0.85))
	_draw_eyes(c, accent, 47.0, 6.5)
	# Багровый рунной ожог на щеке/груди.
	c.line(Vector2(40, 84), Vector2(48, 90), 2.0, accent)
	c.line(Vector2(48, 90), Vector2(56, 84), 2.0, accent)
	_draw_chest_emblem(c, style, accent)
	# Пара клинков за спиной.
	c.line(Vector2(20, 66), Vector2(34, 88), 3.4, metal)
	c.line(Vector2(76, 66), Vector2(62, 88), 3.4, metal)
	c.line(Vector2(22, 68), Vector2(35, 88), 1.2, _with_alpha(Color.WHITE, 0.35))
	c.line(Vector2(74, 68), Vector2(61, 88), 1.2, _with_alpha(Color.WHITE, 0.35))
	c.circle(21, 65, 2.4, accent)
	c.circle(75, 65, 2.4, accent)
	if _unit(h, 5) > 0.5:
		c.radial_glow(48, 86, 10, _with_alpha(accent, 0.28))

static func _draw_hero_shaman(c: Canvas, style: Dictionary, h: int) -> void:
	var primary: Color = style["primary"]
	var primary_dark: Color = style["primary_dark"]
	var accent: Color = style["accent"]
	var metal: Color = style["metal"]
	var metal_dark: Color = style["metal_dark"]
	var skin: Color = style["skin"]
	var skin_dark: Color = style["skin_dark"]
	# Меховая накидка и перья.
	c.ellipse(48, 98, 43, 26, primary_dark)
	c.ellipse(48, 86, 27, 20, primary)
	c.polygon([Vector2(30, 78), Vector2(48, 92), Vector2(66, 78), Vector2(64, 94), Vector2(32, 94)], _with_alpha(metal, 0.75))
	# Голова и раскраска.
	c.rect(41, 60, 14, 15, skin_dark)
	_draw_head(c, style, 46.0)
	c.ellipse(48, 34, 18, 12, style["hair"] as Color)
	c.line(Vector2(38, 50), Vector2(44, 53), 1.4, accent)
	c.line(Vector2(58, 50), Vector2(52, 53), 1.4, accent)
	_draw_eyes(c, accent, 47.0, 6.5)
	# Головной убор из перьев/рогов.
	for i in range(3):
		var fx := 38.0 + i * 10.0
		c.line(Vector2(fx, 30), Vector2(fx - 4.0 + i * 3.0, 8), 2.0, metal)
		c.ellipse(fx - 5.0 + i * 3.0, 7.0, 3.0, 5.0, accent if i == 1 else primary)
	c.ellipse(48, 33, 19, 4.4, primary_dark)
	_draw_chest_emblem(c, style, accent)
	# Тотем-посох.
	c.line(Vector2(78, 92), Vector2(72, 40), 3.2, metal_dark)
	c.circle(72, 36, 6.2, metal)
	c.circle(72, 36, 3.6, primary_dark)
	c.circle(70.4, 34.4, 1.3, accent)
	c.circle(73.6, 34.4, 1.3, accent)
	c.ellipse(72, 45, 5.0, 2.4, accent)
	if _unit(h, 5) > 0.5:
		c.line(Vector2(78, 80), Vector2(84, 66), 2.0, accent)
		c.ellipse(84.5, 63, 2.6, 4.6, accent)

static func _draw_hero_warlord(c: Canvas, style: Dictionary, h: int) -> void:
	var primary: Color = style["primary"]
	var primary_dark: Color = style["primary_dark"]
	var accent: Color = style["accent"]
	var metal: Color = style["metal"]
	var metal_dark: Color = style["metal_dark"]
	var skin: Color = style["skin"]
	var skin_dark: Color = style["skin_dark"]
	# Плащ командира и наплечники.
	c.ellipse(48, 98, 44, 26, primary_dark)
	c.ellipse(20, 80, 12, 11, metal_dark)
	c.ellipse(76, 80, 12, 11, metal_dark)
	c.ellipse(20, 79, 10, 9, metal)
	c.ellipse(76, 79, 10, 9, metal)
	# Кираса.
	c.polygon([Vector2(30, 92), Vector2(48, 72), Vector2(66, 92)], primary)
	c.rect(34, 84, 28, 3.6, _with_alpha(metal, 0.85))
	c.rect(41, 60, 14, 15, skin_dark)
	_draw_head(c, style, 46.0)
	# Гребенчатый шлем.
	c.ellipse(48, 36, 18.5, 15.5, metal)
	c.rect(29.5, 36, 37, 10, metal)
	c.rect(29.5, 42, 6, 16, metal_dark)
	c.rect(60.5, 42,6, 16, metal_dark)
	c.polygon([Vector2(44, 30), Vector2(48, 4), Vector2(52, 30)], accent)
	c.polygon([Vector2(46, 28), Vector2(48, 10), Vector2(50, 28)], _with_alpha(Color.WHITE, 0.25))
	_draw_eyes(c, accent, 46.0, 7.2)
	_draw_chest_emblem(c, style, accent)
	# Знамя на древке.
	c.line(Vector2(80, 94), Vector2(80, 26), 2.8, metal_dark)
	c.polygon([Vector2(80, 28), Vector2(62, 34), Vector2(80, 44)], primary)
	c.polygon([Vector2(80, 32), Vector2(68, 35), Vector2(80, 40)], accent)
	c.circle(80, 24, 3.0, accent)
	if _unit(h, 5) > 0.5:
		c.line(Vector2(62, 34), Vector2(58, 42), 1.6, accent)

static func _draw_hero_stargazer(c: Canvas, style: Dictionary, h: int) -> void:
	var primary: Color = style["primary"]
	var primary_dark: Color = style["primary_dark"]
	var accent: Color = style["accent"]
	var skin_dark: Color = style["skin_dark"]
	# Звёздная мантия.
	c.ellipse(48, 98, 44, 26, primary_dark)
	c.polygon([Vector2(28, 92), Vector2(48, 74), Vector2(68, 92)], primary)
	for i in range(6):
		var sx := 32.0 + _unit(stable_hash(str(h)), 40 + i) * 34.0
		var sy := 76.0 + _unit(stable_hash(str(h)), 50 + i) * 16.0
		c.circle(sx, sy, 1.1, _with_alpha(accent, 0.85))
	# Голова и капюшон-звездочёт.
	c.rect(41, 60, 14, 14, skin_dark)
	c.ellipse(48, 48, 21, 21, primary)
	_draw_head(c, style, 47.0)
	c.ellipse(48, 34, 20, 11, style["hair"] as Color)
	c.polygon([Vector2(48, 4), Vector2(30, 34), Vector2(66, 34)], primary)
	c.ellipse(48, 35, 27, 6.5, primary_dark)
	c.ellipse(48, 35, 27, 2.8, _with_alpha(accent, 0.7))
	_draw_star(c, 48, 12, 4.6, 1.9, 4, 0.0, accent)
	_draw_eyes(c, accent, 47.0, 6.5)
	_draw_chest_emblem(c, style, accent)
	# Звёздный посох с полумесяцем.
	c.line(Vector2(80, 92), Vector2(76, 48), 2.8, primary_dark)
	c.crescent(76, 42, 11, 79, 39, 9, accent)
	c.circle(76, 42, 2.0, Color.WHITE)
	if _unit(h, 5) > 0.5:
		c.circle(20, 30, 1.8, accent)
		c.circle(26, 22, 1.2, accent)
		c.line(Vector2(20, 30), Vector2(26, 22), 0.9, _with_alpha(accent, 0.7))
	else:
		c.circle(22, 36, 1.6, accent)
		c.circle(14, 46, 1.2, accent)

static func _draw_hero_magus(c: Canvas, style: Dictionary, h: int) -> void:
	var primary: Color = style["primary"]
	var primary_dark: Color = style["primary_dark"]
	var accent: Color = style["accent"]
	var metal: Color = style["metal"]
	var metal_dark: Color = style["metal_dark"]
	var skin_dark: Color = style["skin_dark"]
	# Зачарованный cloak и броня.
	c.ellipse(48, 98, 43, 26, primary_dark)
	c.ellipse(21, 80, 11, 10, metal_dark)
	c.ellipse(75, 80, 11, 10, metal_dark)
	c.ellipse(21, 79, 9, 8, metal)
	c.ellipse(75, 79, 9, 8, metal)
	c.polygon([Vector2(30, 92), Vector2(48, 72), Vector2(66, 92)], primary)
	c.rect(34, 84, 28, 3.4, _with_alpha(accent, 0.75))
	c.rect(41, 60, 14, 15, skin_dark)
	_draw_head(c, style, 46.0)
	c.ellipse(48, 34, 19, 12, style["hair"] as Color)
	c.ellipse(31, 52, 5.0, 13, style["hair"] as Color)
	c.ellipse(65, 52, 5.0, 13, style["hair"] as Color)
	c.ring(48, 28, 13, 4.4, 1.8, accent)
	c.circle(48, 24, 2.6, accent)
	_draw_eyes(c, accent, 47.0, 6.5)
	_draw_chest_emblem(c, style, accent)
	# Рунный клинок со свечением.
	c.radial_glow(78, 62, 15, _with_alpha(accent, 0.4))
	c.line(Vector2(66, 88), Vector2(86, 42), 4.0, metal)
	c.line(Vector2(67, 86), Vector2(85, 44), 1.4, _with_alpha(accent, 0.9))
	c.line(Vector2(63, 84), Vector2(76, 88), 3.0, accent)
	c.line(Vector2(66, 88), Vector2(63, 95), 3.0, metal_dark)
	if _unit(h, 5) > 0.5:
		c.circle(86, 42, 2.4, accent)
		c.ring(86, 42, 5.0, 5.0, 1.0, _with_alpha(accent, 0.6))

# --- Homebrew-классы (этап 40): портреты 9 оставшихся классов ---------------
# Оригинальные силуэты: мистик (пси-аура/посох), егерь (капюшон/арбалет/зверь),
# хранитель рун (рунный молот/плащ), савант (свиток/книга), альт. варвар
# (секира/ярость), альт. воин (меч-и-щит/стойка), альт. монах (посох/бинты),
# альт. плут (кинжалы/плащ), неупокоенная душа (призрачная дымка).

static func _draw_hero_mystic(c: Canvas, style: Dictionary, h: int) -> void:
	var primary: Color = style["primary"]
	var primary_dark: Color = style["primary_dark"]
	var accent: Color = style["accent"]
	var metal_dark: Color = style["metal_dark"]
	var skin_dark: Color = style["skin_dark"]
	# Пси-аура за спиной.
	c.radial_glow(48, 52, 44, _with_alpha(accent, 0.22))
	c.ring(48, 54, 38 + _unit(h, 3) * 4.0, 38 + _unit(h, 3) * 4.0, 1.4, _with_alpha(accent, 0.45))
	c.ellipse(48, 98, 43, 26, primary_dark)
	c.polygon([Vector2(27, 92), Vector2(48, 70), Vector2(69, 92)], primary)
	c.ellipse(48, 48, 22, 22, primary)
	c.rect(41, 60, 14, 15, skin_dark)
	_draw_head(c, style, 46.0)
	c.ellipse(48, 35, 19, 11, style["hair"] as Color)
	c.polygon([Vector2(48, 6), Vector2(29, 38), Vector2(67, 38)], primary_dark)
	c.ring(48, 28, 12, 4.2, 1.6, accent)
	c.circle(48, 25, 2.6, accent)
	_draw_eyes(c, accent, 47.0, 6.5)
	_draw_chest_emblem(c, style, accent)
	# Посох с кристаллом и пси-кольцами.
	c.line(Vector2(79, 93), Vector2(74, 42), 3.0, metal_dark)
	c.radial_glow(74, 36, 15, _with_alpha(accent, 0.45))
	c.ring(74, 36, 8.4, 8.4, 1.4, _with_alpha(accent, 0.8))
	c.polygon([Vector2(74, 28), Vector2(80, 36), Vector2(74, 44), Vector2(68, 36)], accent)
	c.circle(74, 36, 1.8, Color.WHITE)
	if _unit(h, 5) > 0.5:
		c.ring(18, 26, 6.0, 6.0, 1.2, _with_alpha(accent, 0.7))
	else:
		c.circle(18, 32, 2.0, accent)

static func _draw_hero_jaeger(c: Canvas, style: Dictionary, h: int) -> void:
	var primary: Color = style["primary"]
	var primary_dark: Color = style["primary_dark"]
	var accent: Color = style["accent"]
	var metal: Color = style["metal"]
	var metal_dark: Color = style["metal_dark"]
	var skin_dark: Color = style["skin_dark"]
	c.ellipse(48, 98, 43, 26, primary_dark)
	c.polygon([Vector2(28, 92), Vector2(48, 70), Vector2(68, 92)], primary)
	# Большой капюшон охотника.
	c.ellipse(48, 48, 25, 26, primary_dark)
	c.ellipse(48, 48, 20, 21, primary)
	c.rect(41, 60, 14, 15, skin_dark)
	_draw_head(c, style, 46.0)
	c.ellipse(48, 34, 19, 12, style["hair"] as Color)
	c.polygon([Vector2(48, 8), Vector2(30, 40), Vector2(66, 40)], primary_dark)
	c.ellipse(48, 38, 25, 5.5, _with_alpha(primary, 0.9))
	c.line(Vector2(60, 12), Vector2(76, 4), 2.0, accent)
	_draw_eyes(c, accent, 47.0, 6.5)
	_draw_chest_emblem(c, style, accent)
	# Арбалет в руках.
	c.rect(66, 68, 5, 24, metal_dark)
	c.crescent(72, 70, 14, 62, 70, 13, metal)
	c.line(Vector2(68, 66), Vector2(82, 66), 2.0, metal)
	c.line(Vector2(69, 64), Vector2(80, 64), 2.0, accent)
	# Маленький зверь-спутник у ног.
	c.ellipse(22, 90, 7.4, 5.6, metal_dark)
	c.ellipse(18.5, 85.5, 4.2, 3.8, metal_dark)
	c.polygon([Vector2(15, 83), Vector2(14, 77), Vector2(19, 82)], primary_dark)
	c.polygon([Vector2(21, 83), Vector2(23, 77), Vector2(24, 83)], primary_dark)
	c.circle(17.2, 86, 0.9, accent)
	if _unit(h, 5) > 0.5:
		c.circle(22, 88, 1.4, accent)

static func _draw_hero_runekeeper(c: Canvas, style: Dictionary, h: int) -> void:
	var primary: Color = style["primary"]
	var primary_dark: Color = style["primary_dark"]
	var accent: Color = style["accent"]
	var metal: Color = style["metal"]
	var metal_dark: Color = style["metal_dark"]
	var skin_dark: Color = style["skin_dark"]
	c.ellipse(48, 98, 44, 26, primary_dark)
	# Плащ с рунной каймой.
	c.polygon([Vector2(26, 92), Vector2(48, 70), Vector2(70, 92)], primary)
	c.polygon([Vector2(30, 84), Vector2(26, 96), Vector2(40, 96)], primary_dark)
	c.polygon([Vector2(66, 84), Vector2(70, 96), Vector2(56, 96)], primary_dark)
	for i in range(4):
		c.line(Vector2(34 + i * 9, 79), Vector2(34 + i * 9, 86), 1.4, _with_alpha(accent, 0.8))
		c.line(Vector2(34 + i * 9, 82.5), Vector2(37 + i * 9, 82.5), 1.2, _with_alpha(accent, 0.7))
	c.rect(41, 60, 14, 15, skin_dark)
	_draw_head(c, style, 46.0)
	c.ellipse(48, 34, 19, 11, style["hair"] as Color)
	c.ring(48, 28, 14, 4.4, 1.8, metal)
	c.polygon([Vector2(48, 22), Vector2(51, 28), Vector2(48, 34), Vector2(45, 28)], accent)
	_draw_eyes(c, accent, 47.0, 6.5)
	_draw_chest_emblem(c, style, accent)
	# Рунный молот.
	c.line(Vector2(79, 94), Vector2(74, 48), 3.2, metal_dark)
	c.radial_glow(73, 40, 14, _with_alpha(accent, 0.38))
	c.polygon([Vector2(62, 32), Vector2(84, 36), Vector2(82, 48), Vector2(60, 44)], metal)
	c.polygon([Vector2(65, 35), Vector2(81, 38), Vector2(80, 44), Vector2(64, 41)], _with_alpha(accent, 0.55))
	c.line(Vector2(69, 37), Vector2(73, 42), 1.4, accent)
	c.line(Vector2(73, 37), Vector2(69, 42), 1.4, accent)
	if _unit(h, 5) > 0.5:
		c.circle(78, 58, 1.8, accent)

static func _draw_hero_savant(c: Canvas, style: Dictionary, h: int) -> void:
	var primary: Color = style["primary"]
	var primary_dark: Color = style["primary_dark"]
	var accent: Color = style["accent"]
	var metal: Color = style["metal"]
	var metal_dark: Color = style["metal_dark"]
	var skin_dark: Color = style["skin_dark"]
	c.ellipse(48, 98, 42, 26, primary_dark)
	c.polygon([Vector2(28, 92), Vector2(48, 72), Vector2(68, 92)], primary)
	c.rect(36, 78, 24, 4, _with_alpha(accent, 0.8))
	c.rect(41, 60, 14, 15, skin_dark)
	_draw_head(c, style, 46.0)
	c.ellipse(48, 34, 19, 11, style["hair"] as Color)
	# Круглые очки и академическая шапочка.
	c.ring(39, 48, 5.6, 4.4, 1.6, metal_dark)
	c.ring(57, 48, 5.6, 4.4, 1.6, metal_dark)
	c.line(Vector2(44, 48), Vector2(52, 48), 1.4, metal_dark)
	c.polygon([Vector2(30, 30), Vector2(48, 20), Vector2(66, 30), Vector2(48, 36)], primary_dark)
	c.line(Vector2(48, 20), Vector2(70, 14), 1.6, accent)
	c.circle(70, 14, 2.2, accent)
	_draw_eyes(c, accent, 48.0, 6.5)
	_draw_chest_emblem(c, style, accent)
	# Раскрытая книга/свиток со свечением.
	c.radial_glow(78, 74, 15, _with_alpha(accent, 0.32))
	c.polygon([Vector2(64, 68), Vector2(77, 72), Vector2(77, 92), Vector2(64, 88)], metal)
	c.polygon([Vector2(78, 72), Vector2(92, 68), Vector2(92, 88), Vector2(78, 92)], metal)
	c.line(Vector2(78, 73), Vector2(78, 91), 1.8, metal_dark)
	for i in range(3):
		c.line(Vector2(67, 74 + i * 5), Vector2(75, 76 + i * 5), 1.2, metal_dark)
		c.line(Vector2(81, 76 + i * 5), Vector2(89, 74 + i * 5), 1.2, metal_dark)
	if _unit(h, 5) > 0.5:
		c.circle(78, 62, 1.8, accent)

static func _draw_hero_alt_barbarian(c: Canvas, style: Dictionary, h: int) -> void:
	var primary: Color = style["primary"]
	var primary_dark: Color = style["primary_dark"]
	var accent: Color = style["accent"]
	var metal: Color = style["metal"]
	var metal_dark: Color = style["metal_dark"]
	var skin: Color = style["skin"]
	var skin_dark: Color = style["skin_dark"]
	c.ellipse(48, 98, 44, 26, primary_dark)
	# Крепкие плечи и ремни.
	c.ellipse(48, 84, 24, 22, skin)
	c.ellipse(48, 86, 18, 16, _with_alpha(skin_dark, 0.35))
	c.line(Vector2(32, 74), Vector2(62, 92), 3.0, primary_dark)
	c.line(Vector2(64, 74), Vector2(34, 92), 3.0, primary_dark)
	c.ellipse(21, 80, 11, 10, skin_dark)
	c.ellipse(75, 80, 11, 10, skin_dark)
	c.rect(41, 60, 14, 14, skin_dark)
	_draw_head(c, style, 46.0)
	c.ellipse(48, 32, 19, 11, style["hair"] as Color)
	c.polygon([Vector2(42, 26), Vector2(48, 6), Vector2(54, 26)], style["hair"] as Color)
	c.line(Vector2(36, 48), Vector2(44, 50), 1.6, accent)
	c.line(Vector2(60, 48), Vector2(52, 50), 1.6, accent)
	_draw_eyes(c, accent, 47.0, 6.5)
	_draw_chest_emblem(c, style, accent)
	# Двуручная секира с яростью-пламенем.
	c.radial_glow(76, 58, 16, _with_alpha(accent, 0.32))
	c.line(Vector2(72, 95), Vector2(80, 28), 3.6, metal_dark)
	c.polygon([Vector2(80, 30), Vector2(94, 44), Vector2(84, 56), Vector2(78, 48), Vector2(84, 42)], metal)
	c.polygon([Vector2(80, 30), Vector2(64, 38), Vector2(72, 50), Vector2(78, 44), Vector2(72, 40)], metal)
	c.circle(80, 28, 2.4, accent)
	if _unit(h, 5) > 0.5:
		c.ellipse(30, 56, 2.4, 4.6, accent)

static func _draw_hero_alt_fighter(c: Canvas, style: Dictionary, h: int) -> void:
	var primary: Color = style["primary"]
	var primary_dark: Color = style["primary_dark"]
	var accent: Color = style["accent"]
	var metal: Color = style["metal"]
	var metal_dark: Color = style["metal_dark"]
	var skin_dark: Color = style["skin_dark"]
	c.ellipse(48, 98, 43, 26, primary_dark)
	# Наплечники и кираса.
	c.ellipse(20, 79, 12, 11, metal_dark)
	c.ellipse(76, 79, 12, 11, metal_dark)
	c.ellipse(20, 78, 10, 9, metal)
	c.ellipse(76, 78, 10, 9, metal)
	c.polygon([Vector2(30, 92), Vector2(48, 72), Vector2(66, 92)], primary)
	c.rect(34, 84, 28, 3.6, _with_alpha(metal, 0.85))
	c.rect(41, 60, 14, 15, skin_dark)
	_draw_head(c, style, 46.0)
	# Открытый шлем со стойкой-гребнем.
	c.ellipse(48, 36, 19, 15, metal)
	c.ellipse(48, 41, 14, 9, skin_dark)
	c.rect(29, 34, 38, 5, metal_dark)
	c.polygon([Vector2(44, 28), Vector2(48, 8), Vector2(52, 28)], accent)
	_draw_eyes(c, accent, 47.0, 6.5)
	_draw_chest_emblem(c, style, accent)
	# Меч и щит.
	c.radial_glow(78, 62, 14, _with_alpha(accent, 0.25))
	c.line(Vector2(70, 90), Vector2(86, 38), 4.2, metal)
	c.line(Vector2(69, 88), Vector2(85, 40), 1.4, _with_alpha(Color.WHITE, 0.6))
	c.line(Vector2(64, 86), Vector2(78, 92), 3.2, accent)
	c.line(Vector2(70, 90), Vector2(66, 98), 3.0, metal_dark)
	c.polygon([Vector2(18, 74), Vector2(34, 72), Vector2(36, 88), Vector2(26, 98), Vector2(16, 88)], metal_dark)
	c.polygon([Vector2(20, 76), Vector2(32, 75), Vector2(33, 87), Vector2(26, 94), Vector2(18, 87)], metal)
	c.polygon([Vector2(26, 79), Vector2(31, 86), Vector2(26, 92), Vector2(21, 86)], accent)
	if _unit(h, 5) > 0.5:
		c.circle(48, 34, 1.8, accent)

static func _draw_hero_alt_monk(c: Canvas, style: Dictionary, h: int) -> void:
	var primary: Color = style["primary"]
	var primary_dark: Color = style["primary_dark"]
	var accent: Color = style["accent"]
	var metal: Color = style["metal"]
	var metal_dark: Color = style["metal_dark"]
	var skin: Color = style["skin"]
	var skin_dark: Color = style["skin_dark"]
	c.ellipse(48, 98, 42, 26, primary_dark)
	# Свободная туника и пояс-кушак.
	c.polygon([Vector2(28, 92), Vector2(42, 70), Vector2(54, 70), Vector2(68, 92)], primary)
	c.polygon([Vector2(40, 80), Vector2(56, 80), Vector2(58, 94), Vector2(38, 94)], skin)
	c.rect(32, 84, 32, 4.4, primary_dark)
	c.line(Vector2(32, 86), Vector2(24, 98), 2.2, accent)
	c.ellipse(22, 80, 9, 10, skin_dark)
	c.ellipse(74, 80, 9, 10, skin_dark)
	c.rect(41, 58, 14, 15, skin_dark)
	_draw_head(c, style, 45.0)
	# Бритая голова и повязка на лбу.
	c.ellipse(48, 33, 18, 11, skin_dark)
	c.rect(30, 33, 36, 4.4, primary)
	c.line(Vector2(30, 39), Vector2(22, 52), 2.0, primary)
	_draw_eyes(c, accent, 47.0, 6.5)
	_draw_chest_emblem(c, style, accent)
	# Посох и обмотанные бинтами кулаки.
	c.line(Vector2(78, 94), Vector2(72, 26), 3.2, metal_dark)
	c.ring(72, 22, 7.0, 7.0, 1.6, metal)
	c.circle(72, 22, 2.4, accent)
	c.rect(58, 84, 12, 5, _with_alpha(metal, 0.9))
	c.rect(56, 90, 13, 5, _with_alpha(metal, 0.75))
	c.rect(18, 84, 12, 5, _with_alpha(metal, 0.9))
	if _unit(h, 5) > 0.5:
		c.circle(24, 68, 1.8, accent)

static func _draw_hero_alt_rogue(c: Canvas, style: Dictionary, h: int) -> void:
	var primary: Color = style["primary"]
	var primary_dark: Color = style["primary_dark"]
	var accent: Color = style["accent"]
	var metal: Color = style["metal"]
	var metal_dark: Color = style["metal_dark"]
	var skin_dark: Color = style["skin_dark"]
	# Развевающийся плащ.
	c.ellipse(48, 98, 45, 26, primary_dark)
	c.polygon([Vector2(24, 96), Vector2(30, 62), Vector2(48, 74), Vector2(66, 62), Vector2(72, 96)], primary_dark)
	c.polygon([Vector2(30, 92), Vector2(48, 72), Vector2(66, 92)], primary)
	c.polygon([Vector2(26, 96), Vector2(14, 78), Vector2(32, 82)], primary)
	c.rect(41, 60, 14, 15, skin_dark)
	_draw_head(c, style, 46.0)
	# Капюшон и маска.
	c.ellipse(48, 42, 24, 24, primary_dark)
	c.ellipse(48, 46, 19, 19, primary)
	c.ellipse(48, 50, 16, 12, _with_alpha(primary_dark, 0.85))
	_draw_eyes(c, accent, 46.0, 6.5)
	c.polygon([Vector2(48, 8), Vector2(32, 34), Vector2(64, 34)], primary_dark)
	_draw_chest_emblem(c, style, accent)
	# Два кинжала.
	c.radial_glow(76, 74, 12, _with_alpha(accent, 0.3))
	c.line(Vector2(78, 94), Vector2(86, 56), 3.2, metal)
	c.line(Vector2(78, 92), Vector2(85, 58), 1.2, _with_alpha(accent, 0.8))
	c.line(Vector2(72, 88), Vector2(84, 92), 2.6, accent)
	c.line(Vector2(78, 94), Vector2(74, 100), 2.6, metal_dark)
	c.line(Vector2(22, 94), Vector2(12, 60), 2.8, metal)
	c.line(Vector2(21, 92), Vector2(13, 62), 1.1, _with_alpha(accent, 0.7))
	c.line(Vector2(18, 89), Vector2(8, 93), 2.2, accent)
	if _unit(h, 5) > 0.5:
		c.circle(78, 98, 1.6, accent)

static func _draw_hero_lingering_soul(c: Canvas, style: Dictionary, h: int) -> void:
	var primary: Color = style["primary"]
	var primary_dark: Color = style["primary_dark"]
	var accent: Color = style["accent"]
	var metal: Color = style["metal"]
	var skin: Color = style["skin"]
	var skin_dark: Color = style["skin_dark"]
	# Призрачная дымка вместо ног.
	c.radial_glow(48, 60, 44, _with_alpha(accent, 0.24))
	for i in range(3):
		var wy := 94.0 + i * 5.0
		var wx := 34.0 + i * 6.0
		c.ellipse(wx, wy, 12 - i * 2.0, 5.4, _with_alpha(primary_dark, 0.7 - i * 0.16))
		c.ellipse(96 - wx, wy, 12 - i * 2.0, 5.4, _with_alpha(primary_dark, 0.7 - i * 0.16))
	c.polygon([Vector2(30, 92), Vector2(36, 68), Vector2(60, 68), Vector2(66, 92), Vector2(58, 84), Vector2(52, 96), Vector2(44, 84), Vector2(38, 96)], _with_alpha(primary, 0.85))
	# Полупрозрачный торс и капюшон.
	c.ellipse(48, 72, 18, 20, _with_alpha(primary, 0.85))
	c.polygon([Vector2(26, 62), Vector2(38, 46), Vector2(58, 46), Vector2(70, 62), Vector2(62, 72), Vector2(34, 72)], _with_alpha(primary_dark, 0.88))
	c.ellipse(48, 44, 20, 21, _with_alpha(skin, 0.9))
	c.ellipse(48, 48, 16, 16, _with_alpha(skin_dark, 0.45))
	c.ellipse(48, 34, 22, 14, _with_alpha(primary_dark, 0.85))
	c.ellipse(48, 34, 24, 5.0, _with_alpha(accent, 0.6))
	# Светящиеся глаза и призрачный шлейф.
	c.circle(42, 46, 2.6, accent)
	c.circle(54, 46, 2.6, accent)
	c.circle(42, 46, 1.1, Color.WHITE)
	c.circle(54, 46, 1.1, Color.WHITE)
	_draw_chest_emblem(c, style, accent)
	c.ellipse(76, 86, 5.0, 9.0, _with_alpha(accent, 0.55))
	c.ellipse(20, 84, 4.0, 8.0, _with_alpha(accent, 0.45))
	if _unit(h, 5) > 0.5:
		c.ring(78, 40, 7.0, 7.0, 1.2, _with_alpha(accent, 0.65))
		c.ellipse(78, 40, 4.0, 5.6, _with_alpha(accent, 0.7))
	else:
		c.circle(20, 38, 1.8, accent)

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
		"hub":
			# Домик-шатёр лагеря: крыша, стены, дверь и тёплое окно.
			c.polygon([Vector2(3.5, 16), Vector2(16, 4.5), Vector2(28.5, 16)], accent)
			c.rect(7.5, 16, 17, 11, Color("cbd6ea"))
			c.rect(13.5, 19.5, 5, 7.5, Color("1b2740"))
			c.rect(10, 18.5, 2.6, 2.6, gold)
			c.rect(19.4, 18.5, 2.6, 2.6, gold)
			c.line(Vector2(5, 27.5), Vector2(27, 27.5), 2.0, gold)
		"hub_summon":
			# Круг призыва: рунное кольцо на земле и звезда Зова.
			c.ring(16, 21, 11.5, 4.6, 2.2, accent)
			c.ring(16, 21, 7.4, 2.8, 1.4, gold)
			_draw_star(c, 16, 11, 6.0, 2.6, 5, -90.0, gold)
			c.circle(16, 11, 1.5, Color("fff1c4"))
		"hub_tavern":
			# Кружка эля с пеной и ручкой.
			c.rect(8.5, 12, 12.5, 14, Color("d9954a"))
			c.rect(8.5, 12, 12.5, 2.4, gold)
			c.ring(22, 18.5, 4.4, 5.2, 2.2, light)
			c.circle(12, 10.5, 3.2, Color("fff1d6"))
			c.circle(17, 9.6, 3.8, Color("fff1d6"))
			c.circle(21, 11, 2.6, Color("fff1d6"))
			c.line(Vector2(8, 27.5), Vector2(22, 27.5), 2.0, muted)
		"hub_merchant":
			# Кошель с монетой и завязкой.
			c.polygon([Vector2(10, 14), Vector2(22, 14), Vector2(25.5, 27), Vector2(6.5, 27)], Color("7a5a3a"))
			c.rect(10.5, 11.5, 11, 3.2, accent)
			c.circle(16, 20.5, 4.6, gold)
			c.ring(16, 20.5, 3.0, 3.0, 1.1, Color("a87b2f"))
			c.circle(16, 20.5, 1.2, Color("fff1c4"))
		"hub_missions":
			# Доска заказов с записками и гвоздиками.
			c.rect(6.2, 12, 2.4, 16, Color("8a6a4a"))
			c.rect(23.4, 12, 2.4, 16, Color("8a6a4a"))
			c.rect(4.5, 7.5, 23, 14, Color("6b4f33"))
			c.rect(7.5, 10, 7, 8, Color("e8dcc0"))
			c.rect(16.5, 9.5, 8.5, 7, Color("d8e6f5"))
			c.circle(11, 11.5, 1.3, gold)
			c.circle(20.5, 11, 1.3, gold)
			c.line(Vector2(4.5, 27.5), Vector2(27.5, 27.5), 1.8, muted)
		"hub_barracks":
			# Походный шатёр с флажком отряда.
			c.polygon([Vector2(16, 6), Vector2(28.5, 27), Vector2(3.5, 27)], Color("4c6fa8"))
			c.line(Vector2(16, 6), Vector2(10.5, 27), 1.6, Color("7ed8e8"))
			c.line(Vector2(16, 6), Vector2(21.5, 27), 1.6, Color("7ed8e8"))
			c.polygon([Vector2(16, 15), Vector2(20.5, 27), Vector2(11.5, 27)], Color("0d1422"))
			c.line(Vector2(16, 6), Vector2(16, 2.5), 1.8, light)
			c.polygon([Vector2(16, 2.6), Vector2(23, 4.2), Vector2(16, 5.8)], gold)
		"hub_gate":
			# Врата Башни: две башни, арка и светящийся портал.
			c.rect(4.5, 10, 6, 18, Color("9fb0c9"))
			c.rect(21.5, 10, 6, 18, Color("9fb0c9"))
			c.rect(3.5, 8, 8, 3, accent)
			c.rect(20.5, 8, 8, 3, accent)
			c.rect(10.5, 12, 11, 4, Color("9fb0c9"))
			c.rect(11, 16, 10, 12, Color("3aa8c4"))
			c.circle(16, 21.5, 3.0, Color("d6fbff"))
			c.line(Vector2(4, 28), Vector2(28, 28), 2.0, gold)
		"hub_kitchen":
			# Котёл на очаге с крышкой и паром.
			c.ellipse(16, 21, 10.0, 6.0, Color("5b667a"))
			c.rect(6, 17, 20, 5, Color("7d8aa0"))
			c.ellipse(16, 17, 10.0, 2.6, Color("a9b6cc"))
			c.rect(13.4, 13.6, 5.2, 2.4, gold)
			c.line(Vector2(4.5, 17.5), Vector2(8, 17.5), 1.8, light)
			c.line(Vector2(24, 17.5), Vector2(27.5, 17.5), 1.8, light)
			c.ellipse(12, 9.5, 1.6, 2.6, Color("d9e6f7"))
			c.ellipse(17, 7.5, 1.6, 2.8, Color("d9e6f7"))
			c.ellipse(21.5, 10, 1.4, 2.2, Color("d9e6f7"))
		"hub_forge":
			# Наковальня и молот с искрами.
			c.polygon([Vector2(4.5, 19), Vector2(27.5, 19), Vector2(23.5, 24), Vector2(18, 24), Vector2(18, 26), Vector2(22, 28.5), Vector2(10, 28.5), Vector2(14, 26), Vector2(14, 24), Vector2(8.5, 24)], Color("9fb0c9"))
			c.rect(10, 16.5, 12, 2.4, accent)
			c.line(Vector2(18, 4), Vector2(24, 12), 2.6, Color("8a6a4a"))
			c.rect(14.6, 3.2, 7.2, 4.2, light)
			c.circle(9, 12, 1.5, gold)
			c.circle(23.5, 7, 1.2, gold)
			c.circle(12.5, 7.5, 1.0, Color("ff9d9d"))
		"hub_workshop":
			# Верстак с доской, пилой и гвоздями.
			c.rect(4, 22, 24, 3.4, Color("8a6a4a"))
			c.rect(6, 25.4, 2.6, 4.6, Color("6b4f33"))
			c.rect(23.4, 25.4, 2.6, 4.6, Color("6b4f33"))
			c.rect(7, 16, 14, 4.4, Color("d9b98a"))
			c.polygon([Vector2(16, 6), Vector2(27, 10), Vector2(26, 16.5), Vector2(15, 13)], Color("cbd6ea"))
			for i in range(4):
				var ty := 8.6 + float(i) * 1.7
				c.polygon([Vector2(16.5 + float(i) * 2.2, ty), Vector2(19.5 + float(i) * 2.2, ty + 0.8), Vector2(16.5 + float(i) * 2.2, ty + 1.8)], Color("7d8aa0"))
			c.circle(9.5, 18.2, 1.1, gold)
			c.circle(13, 18.2, 1.1, gold)
		"hub_infirmary":
			# Ступка с пестиком и лист травы.
			c.ellipse(15, 21.5, 9.5, 6.2, Color("cbd6ea"))
			c.rect(5.5, 16.5, 19, 4.4, Color("e6eefc"))
			c.ellipse(15, 17.5, 9.0, 2.0, Color("8fa3bf"))
			c.line(Vector2(21, 18), Vector2(27, 7), 2.6, Color("8a6a4a"))
			c.ellipse(25.5, 7.5, 2.4, 1.6, Color("8a6a4a"))
			c.ellipse(9.5, 8.5, 2.6, 4.0, Color("6fd69a"))
			c.ellipse(12.5, 10, 2.6, 3.6, Color("58b07e"))
			c.line(Vector2(11, 5), Vector2(12, 13), 1.0, Color("2f6b4a"))
		"prof_cook":
			# Поварской колпак.
			c.circle(10.5, 13, 4.2, Color("f3f7ff"))
			c.circle(16, 10.5, 5.0, Color("f3f7ff"))
			c.circle(21.5, 13, 4.2, Color("f3f7ff"))
			c.rect(8.5, 15.5, 15, 5.0, Color("e6eefc"))
			c.rect(8.5, 15.5, 15, 1.6, gold)
			c.circle(16, 18.2, 1.2, accent)
			c.line(Vector2(8, 25), Vector2(24, 25), 2.0, muted)
		"prof_carpenter":
			# Рубанок/доска с гвоздём и стружкой.
			c.rect(5, 15, 22, 5.0, Color("d9b98a"))
			c.polygon([Vector2(7, 15), Vector2(16, 8), Vector2(25, 15)], Color("b98d5a"))
			c.line(Vector2(16, 8), Vector2(21, 15), 1.6, Color("8a6a4a"))
			c.rect(12, 10.5, 3.0, 4.5, light)
			c.circle(8, 22.5, 1.4, gold)
			c.circle(12, 22.5, 1.4, gold)
			c.circle(16, 22.5, 1.4, gold)
			c.circle(20, 22.5, 1.4, gold)
			c.line(Vector2(5, 27), Vector2(27, 27), 1.8, muted)
		"prof_merchant":
			# Монеты и торговая бирка.
			c.polygon([Vector2(9, 11), Vector2(23, 11), Vector2(26.5, 27), Vector2(5.5, 27)], Color("5f7a4a"))
			c.rect(9.5, 9.4, 13, 2.8, accent)
			c.circle(16, 13.5, 3.4, Color("e6b85c"))
			c.ring(16, 13.5, 2.2, 2.2, 0.9, Color("8a6a2a"))
			c.circle(11.5, 21.5, 3.2, gold)
			c.ring(11.5, 21.5, 1.9, 1.9, 0.8, Color("a87b2f"))
			c.circle(20, 22.5, 3.2, Color("fff1c4"))
			c.ring(20, 22.5, 1.9, 1.9, 0.8, Color("a87b2f"))
		"prof_storyteller":
			# Раскрытая книга с закладкою.
			c.polygon([Vector2(4, 9), Vector2(16, 12), Vector2(16, 26), Vector2(4, 23)], Color("e8dcc0"))
			c.polygon([Vector2(28, 9), Vector2(16, 12), Vector2(16, 26), Vector2(28, 23)], Color("d8cbb0"))
			c.line(Vector2(16, 12), Vector2(16, 26), 1.4, Color("8a6a4a"))
			c.line(Vector2(7, 13.5), Vector2(13, 15.2), 1.4, Color("6b5a3a"))
			c.line(Vector2(7, 17.5), Vector2(13, 19.2), 1.4, Color("6b5a3a"))
			c.line(Vector2(19, 15.2), Vector2(25, 13.5), 1.4, Color("6b5a3a"))
			c.line(Vector2(19, 19.2), Vector2(25, 17.5), 1.4, Color("6b5a3a"))
			c.rect(22.5, 5.5, 2.2, 6.0, Color("d96a5a"))
			_draw_star(c, 15.5, 7, 3.2, 1.3, 4, 0.0, gold)
		"prof_blacksmith":
			# Молот и клещи.
			c.line(Vector2(10, 26), Vector2(21, 7), 3.0, Color("8a6a4a"))
			c.polygon([Vector2(17, 4), Vector2(27, 8), Vector2(25, 13), Vector2(15, 9)], Color("cbd6ea"))
			c.line(Vector2(26, 24), Vector2(9, 8), 2.2, accent)
			c.circle(8.5, 7.5, 1.8, accent)
			c.line(Vector2(27, 25), Vector2(12, 12), 2.0, muted)
			c.circle(11.5, 11.5, 1.4, gold)
		"prof_herbalist":
			# Лист и капля настоя.
			c.ellipse(14, 13, 6.5, 9.0, Color("6fd69a"))
			c.line(Vector2(14, 4), Vector2(14, 22), 1.4, Color("2f6b4a"))
			c.line(Vector2(14, 10), Vector2(9.5, 13), 1.2, Color("2f6b4a"))
			c.line(Vector2(14, 14), Vector2(18.5, 17), 1.2, Color("2f6b4a"))
			c.polygon([Vector2(24, 15), Vector2(27.5, 22), Vector2(24, 26), Vector2(20.5, 22)], Color("7ed8e8"))
			c.circle(23, 21.5, 1.2, Color("d6fbff"))
			c.ellipse(8, 24.5, 4.5, 2.2, Color("b98d5a"))
		"summon_civilian":
			# Силуэт жителя с искрой призыва.
			c.circle(16, 10.5, 4.4, light)
			c.polygon([Vector2(8.5, 28), Vector2(10.5, 18), Vector2(16, 15.5), Vector2(21.5, 18), Vector2(23.5, 28)], accent)
			c.rect(12.6, 19.5, 6.8, 2.2, gold)
			_draw_star(c, 25.5, 7.5, 3.6, 1.4, 4, 0.0, gold)
			c.circle(7, 12, 1.4, gold)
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

# --- Боевая арена: полноростовые спрайты (этап 33) ---------------------------
# Оригинальные чиби-силуэты в духе 2D anime RPG: большая голова, крупные
# выразительные глаза, причёска/головной убор и оружие по классу. Прозрачный
# фон (RGBA), детерминированная вариативность от id/класса/редкости/имени.
# Стиль общий с портретами (палитра «ночная башня»), без сторонних ассетов.

static func _draw_battle_shadow(c: Canvas, rarity_color: Color) -> void:
	c.ellipse(48, 121, 25, 6.0, Color(0.02, 0.03, 0.06, 0.45))
	c.ring(48, 121, 26, 6.2, 1.4, _with_alpha(rarity_color, 0.55))

static func _draw_battle_cape(c: Canvas, style: Dictionary, kind: String, h: int) -> void:
	var primary_dark: Color = style["primary_dark"]
	var accent: Color = style["accent"]
	var cape_len := 114.0
	if kind in ["mage", "support", "alchemist", "shaman", "stargazer", "magus", "mystic", "runekeeper", "savant", "lingering_soul", "alt_rogue", "jaeger"]:
		cape_len = 118.0
	var spread := 18.0 if _unit(h, 5) > 0.5 else 14.0
	c.polygon([
		Vector2(34, 70), Vector2(64, 70),
		Vector2(66 + spread * 0.4, cape_len), Vector2(30 - spread * 0.4, cape_len)
	], _with_alpha(primary_dark, 0.92))
	c.line(Vector2(34, 74), Vector2(30 - spread * 0.3, cape_len - 3), 1.2, _with_alpha(accent, 0.45))

static func _draw_battle_legs(c: Canvas, style: Dictionary, kind: String) -> void:
	var primary: Color = style["primary"]
	var primary_dark: Color = style["primary_dark"]
	var metal_dark: Color = style["metal_dark"]
	if kind == "lingering_soul":
		# Призрачный шлейф вместо ног.
		var ghost := _with_alpha(primary, 0.72)
		var accent_ghost: Color = style["accent"]
		c.polygon([Vector2(34, 90), Vector2(62, 90), Vector2(64, 112), Vector2(56, 122), Vector2(50, 114), Vector2(42, 123), Vector2(34, 114), Vector2(28, 120)], ghost)
		c.ellipse(34, 118, 8, 3.4, _with_alpha(accent_ghost, 0.35))
		c.ellipse(48, 114, 10, 4.0, _with_alpha(primary_dark, 0.45))
		c.ellipse(62, 118, 8, 3.4, _with_alpha(accent_ghost, 0.35))
		return
	if kind in ["mage", "support", "alchemist", "shaman", "stargazer", "magus", "mystic", "runekeeper", "savant", "alt_monk"]:
		var robe: Color = primary if kind in ["support", "shaman", "alchemist", "mystic", "savant", "alt_monk"] else primary_dark
		c.polygon([Vector2(34, 90), Vector2(62, 90), Vector2(70, 116), Vector2(26, 116)], robe)
		if kind == "support" or kind == "shaman":
			c.polygon([Vector2(42, 90), Vector2(54, 90), Vector2(58, 114), Vector2(38, 114)], style["metal"] as Color)
		elif kind == "alchemist":
			c.rect(39, 92, 18, 22, _with_alpha(style["metal"] as Color, 0.85))
		elif kind == "runekeeper":
			c.rect(39, 92, 18, 22, _with_alpha(style["metal"] as Color, 0.8))
			for i in range(3):
				c.line(Vector2(42 + i * 6, 96), Vector2(42 + i * 6, 106), 1.4, style["accent"] as Color)
		elif kind == "savant":
			c.rect(40, 94, 16, 20, _with_alpha(style["accent"] as Color, 0.28))
			c.line(Vector2(43, 99), Vector2(53, 99), 1.4, style["metal"] as Color)
		elif kind == "alt_monk":
			c.rect(40, 96, 16, 18, _with_alpha(style["metal"] as Color, 0.85))
			c.line(Vector2(40, 104), Vector2(56, 104), 1.4, style["primary_dark"] as Color)
		c.rect(27, 111, 42, 3.4, _with_alpha(style["accent"] as Color, 0.8))
		c.ellipse(38, 118, 7, 4.2, metal_dark)
		c.ellipse(58, 118, 7, 4.2, metal_dark)
		return
	var boot: Color = metal_dark if kind == "warrior" or kind == "guardian" else primary_dark
	c.rect(37, 95, 9, 17, primary_dark)
	c.rect(50, 95, 9, 17, primary_dark)
	if kind == "guardian":
		c.rect(35, 102, 13, 12, metal_dark)
		c.rect(48, 102, 13, 12, metal_dark)
	c.ellipse(41, 116, 8, 5, boot)
	c.ellipse(55, 116, 8, 5, boot)
	c.line(Vector2(34, 118), Vector2(47, 118), 1.4, _with_alpha(style["accent"] as Color, 0.55))
	c.line(Vector2(49, 118), Vector2(62, 118), 1.4, _with_alpha(style["accent"] as Color, 0.55))

static func _draw_battle_torso(c: Canvas, style: Dictionary, kind: String, h: int) -> void:
	var primary: Color = style["primary"]
	var primary_dark: Color = style["primary_dark"]
	var accent: Color = style["accent"]
	var metal: Color = style["metal"]
	var metal_dark: Color = style["metal_dark"]
	var torso_color: Color = primary
	var torso_dark: Color = primary_dark
	if kind == "guardian":
		torso_color = metal
		torso_dark = metal_dark
	if kind == "support":
		torso_color = primary
		c.ellipse(48, 84, 18, 18, torso_color)
		c.ellipse(48, 86, 12, 13, metal)
	elif kind == "mage" or kind == "stargazer" or kind == "shaman":
		c.ellipse(48, 84, 17, 18, torso_color)
		c.polygon([Vector2(40, 68), Vector2(56, 68), Vector2(60, 98), Vector2(36, 98)], primary_dark)
		c.rect(46, 72, 4, 20, accent)
	elif kind == "alchemist":
		c.ellipse(48, 84, 17, 18, primary)
		c.rect(36, 80, 24, 17, _with_alpha(metal, 0.82))
		for i in range(2):
			c.rect(40 + i * 10, 84, 5, 9, _with_alpha(accent, 0.9))
	elif kind == "magus":
		c.ellipse(48, 84, 17.5, 17.5, primary)
		c.rect(33, 78, 30, 12, _with_alpha(metal, 0.85))
		c.rect(46, 70, 4, 24, _with_alpha(accent, 0.85))
	elif kind == "mystic":
		c.ellipse(48, 84, 17, 18, primary)
		c.ellipse(48, 82, 12, 13, _with_alpha(primary_dark, 0.65))
		c.ring(48, 84, 7.0, 7.0, 1.4, _with_alpha(accent, 0.85))
		c.rect(46, 68, 4, 24, _with_alpha(accent, 0.6))
	elif kind == "runekeeper":
		c.ellipse(48, 84, 17.5, 17.5, primary)
		c.rect(33, 77, 30, 13, _with_alpha(metal, 0.85))
		c.rect(46, 70, 4, 24, _with_alpha(accent, 0.85))
		for i in range(3):
			c.line(Vector2(37 + i * 11, 79), Vector2(37 + i * 11, 88), 1.4, accent)
	elif kind == "savant":
		c.ellipse(48, 84, 17, 18, primary)
		c.rect(36, 80, 24, 12, _with_alpha(metal, 0.85))
		c.line(Vector2(48, 80), Vector2(48, 92), 1.6, primary_dark)
		for i in range(2):
			c.line(Vector2(39, 83 + i * 4), Vector2(45, 83 + i * 4), 1.2, primary_dark)
			c.line(Vector2(51, 83 + i * 4), Vector2(57, 83 + i * 4), 1.2, primary_dark)
	elif kind == "alt_barbarian":
		c.ellipse(48, 84, 18.5, 18, style["skin"] as Color)
		c.ellipse(48, 87, 12, 12, _with_alpha(style["skin_dark"] as Color, 0.4))
		c.line(Vector2(34, 73), Vector2(62, 92), 3.0, primary_dark)
		c.line(Vector2(62, 73), Vector2(34, 92), 3.0, primary_dark)
		c.rect(31, 71, 5, 9, _with_alpha(primary, 0.85))
		c.rect(60, 71, 5, 9, _with_alpha(primary, 0.85))
	elif kind == "alt_fighter":
		c.ellipse(48, 84, 18, 18, metal)
		c.rect(34, 74, 28, 5, primary_dark)
		c.rect(46, 70, 4, 26, _with_alpha(accent, 0.6))
	elif kind == "alt_monk":
		c.ellipse(48, 84, 16, 18, primary)
		c.polygon([Vector2(42, 68), Vector2(54, 68), Vector2(52, 88), Vector2(44, 88)], style["skin"] as Color)
		c.rect(32, 88, 32, 5, primary_dark)
		c.rect(36, 80, 24, 2.4, accent)
	elif kind == "alt_rogue":
		c.ellipse(48, 84, 16.5, 18, primary_dark)
		c.polygon([Vector2(40, 70), Vector2(56, 70), Vector2(54, 94), Vector2(42, 94)], primary)
		c.line(Vector2(35, 78), Vector2(61, 90), 1.8, metal_dark)
		c.line(Vector2(42, 76), Vector2(54, 76), 1.4, accent)
	elif kind == "lingering_soul":
		c.ellipse(48, 84, 17, 18, _with_alpha(primary, 0.82))
		c.ellipse(48, 88, 12, 13, _with_alpha(primary_dark, 0.5))
		c.ellipse(48, 78, 9, 5, _with_alpha(accent, 0.28))
	elif kind == "warlord":
		c.ellipse(48, 84, 17.5, 17.5, primary)
		c.rect(33, 76, 30, 5, _with_alpha(metal, 0.9))
		c.line(Vector2(35, 88), Vector2(61, 88), 2.2, accent)
	else:
		c.ellipse(48, 84, 17.5, 17.5, torso_color)
	c.ellipse(54, 87, 10, 12, _with_alpha(torso_dark, 0.5))
	# Пояс с пряжкой и отделка ворота.
	c.rect(32, 93, 32, 5.2, torso_dark)
	c.circle(48, 95.6, 2.7, accent)
	c.line(Vector2(39, 70), Vector2(48, 75), 1.6, _with_alpha(accent, 0.85))
	c.line(Vector2(57, 70), Vector2(48, 75), 1.6, _with_alpha(accent, 0.85))
	# Небольшая нагрудная эмблема.
	if kind == "warrior":
		c.polygon([Vector2(48, 78), Vector2(52, 84), Vector2(48, 90), Vector2(44, 84)], accent)
	elif kind == "archer":
		c.ellipse(48, 84, 2.4, 4.4, accent)
		c.line(Vector2(45, 88), Vector2(51, 80), 1.2, torso_dark)
	elif kind == "mage":
		_draw_star(c, 48, 84, 4.2, 1.7, 5, -90.0, accent)
	elif kind == "support":
		c.ellipse(45.4, 84, 2.2, 3.8, accent)
		c.ellipse(50.6, 84, 2.2, 3.8, accent)
	elif kind == "guardian":
		c.polygon([Vector2(48, 79), Vector2(53, 85), Vector2(48, 91), Vector2(43, 85)], accent)
		c.circle(48, 85, 1.6, torso_dark)
	elif kind == "alchemist":
		c.ellipse(48, 86, 3.6, 4.4, accent)
		c.rect(46.4, 79, 3.2, 4, accent)
	elif kind == "blood_hunter":
		c.line(Vector2(44, 80), Vector2(48, 90), 2.0, accent)
		c.line(Vector2(52, 80), Vector2(48, 90), 2.0, accent)
	elif kind == "shaman":
		c.rect(46, 79, 4, 11, accent)
		c.circle(48, 81, 2.8, accent)
		c.circle(48, 87, 2.0, torso_dark)
	elif kind == "warlord":
		c.line(Vector2(46, 79), Vector2(46, 91), 2.0, accent)
		c.polygon([Vector2(46, 80), Vector2(56, 82), Vector2(46, 86)], accent)
	elif kind == "stargazer":
		_draw_star(c, 48, 84, 4.6, 1.8, 4, 0.0, accent)
		c.circle(41, 89, 1.4, accent)
		c.circle(55, 89, 1.4, accent)
	elif kind == "magus":
		c.line(Vector2(48, 79), Vector2(48, 91), 2.2, accent)
		c.line(Vector2(44, 83), Vector2(52, 83), 1.8, accent)
		c.line(Vector2(44, 88), Vector2(52, 88), 1.6, accent)
	elif kind == "mystic":
		c.ring(48, 85, 5.4, 5.4, 1.4, accent)
		c.ring(48, 85, 2.8, 2.8, 1.2, accent)
		c.circle(48, 85, 1.2, accent)
	elif kind == "jaeger":
		c.ellipse(48, 87, 4.2, 3.4, accent)
		c.circle(43.6, 82.4, 1.5, accent)
		c.circle(48, 81.2, 1.5, accent)
		c.circle(52.4, 82.4, 1.5, accent)
	elif kind == "runekeeper":
		c.rect(42, 79, 12, 12, accent)
		c.circle(48, 85, 2.4, torso_dark)
		c.line(Vector2(48, 79), Vector2(48, 91), 1.2, torso_dark)
	elif kind == "savant":
		c.rect(41, 79, 14, 11, accent)
		c.line(Vector2(48, 79), Vector2(48, 90), 1.4, torso_dark)
		c.line(Vector2(43, 83), Vector2(46, 83), 1.2, torso_dark)
		c.line(Vector2(50, 83), Vector2(53, 83), 1.2, torso_dark)
	elif kind == "alt_barbarian":
		c.line(Vector2(43, 79), Vector2(48, 91), 2.4, accent)
		c.line(Vector2(53, 79), Vector2(48, 91), 2.4, accent)
		c.line(Vector2(40, 86), Vector2(43, 80), 1.6, accent)
	elif kind == "alt_fighter":
		c.polygon([Vector2(48, 79), Vector2(54, 85), Vector2(48, 91), Vector2(42, 85)], accent)
		c.line(Vector2(48, 80), Vector2(48, 90), 1.4, torso_dark)
	elif kind == "alt_monk":
		c.ellipse(48, 86, 5.2, 4.4, accent)
		c.rect(43, 80, 10, 3.2, accent)
	elif kind == "alt_rogue":
		c.polygon([Vector2(48, 78), Vector2(52, 85), Vector2(48, 92), Vector2(44, 85)], accent)
		c.line(Vector2(43, 85), Vector2(53, 85), 1.8, accent)
	elif kind == "lingering_soul":
		c.ellipse(48, 85, 4.4, 6.0, accent)
		c.ellipse(48, 90, 2.4, 3.2, _with_alpha(accent, 0.55))
	else:
		c.polygon([Vector2(48, 80), Vector2(52, 85), Vector2(48, 90), Vector2(44, 85)], accent)
	if _unit(h, 7) > 0.5:
		c.line(Vector2(35, 86), Vector2(35, 92), 1.2, _with_alpha(accent, 0.6))
		c.line(Vector2(61, 86), Vector2(61, 92), 1.2, _with_alpha(accent, 0.6))

static func _draw_battle_arms(c: Canvas, style: Dictionary, kind: String) -> void:
	var primary: Color = style["primary"]
	var primary_dark: Color = style["primary_dark"]
	var metal: Color = style["metal"]
	var metal_dark: Color = style["metal_dark"]
	var skin: Color = style["skin"]
	var sleeve: Color = primary
	var hand: Color = skin
	if kind == "guardian":
		sleeve = metal_dark
	elif kind in ["mage", "support", "alchemist", "shaman", "stargazer", "magus", "mystic", "runekeeper", "savant", "lingering_soul"]:
		sleeve = primary_dark
	elif kind == "alt_barbarian":
		sleeve = skin
	elif kind == "alt_fighter":
		sleeve = metal_dark
	# Левая рука (дальняя от противника).
	c.line(Vector2(33, 75), Vector2(25, 92), 6.8, sleeve)
	c.circle(25, 93, 3.4, hand)
	# Правая рука (с оружием).
	c.line(Vector2(63, 75), Vector2(71, 91), 6.8, sleeve)
	c.circle(71, 92, 3.4, hand)
	if kind == "alt_monk":
		# Бинты на предплечьях.
		for i in range(3):
			c.rect(21 + i * 1.2, 84 + i * 4, 9, 2.2, _with_alpha(metal, 0.85))
			c.rect(67 - i * 1.2, 84 + i * 4, 9, 2.2, _with_alpha(metal, 0.85))
	if kind == "warrior" or kind == "guardian" or kind == "alt_fighter" or kind == "runekeeper":
		c.ellipse(30, 73, 7.5, 5.6, metal_dark)
		c.ellipse(30, 72, 6.2, 4.4, metal)
		c.ellipse(66, 73, 7.5, 5.6, metal_dark)
		c.ellipse(66, 72, 6.2, 4.4, metal)
		c.ellipse(67, 70, 3.0, 2.0, _with_alpha(Color.WHITE, 0.18))

static func _draw_battle_eyes(c: Canvas, eye_color: Color, y: float = 44.0) -> void:
	for side in [-1.0, 1.0]:
		var ex: float = 48.0 + float(side) * 8.6
		c.ellipse(ex, y, 4.9, 6.0, Color("172033"))
		c.ellipse(ex, y + 0.2, 3.9, 4.9, Color("f9fdff"))
		c.ellipse(ex, y + 0.5, 2.7, 3.7, eye_color)
		c.ellipse(ex, y + 0.7, 1.25, 2.3, Color("0d1320"))
		c.circle(ex - 1.1, y - 1.6, 1.15, Color.WHITE)
		c.circle(ex + 1.1, y + 2.2, 0.55, _with_alpha(Color.WHITE, 0.75))

static func _draw_battle_head(c: Canvas, style: Dictionary, kind: String, h: int) -> void:
	var primary: Color = style["primary"]
	var primary_dark: Color = style["primary_dark"]
	var accent: Color = style["accent"]
	var skin: Color = style["skin"]
	var skin_dark: Color = style["skin_dark"]
	var hair: Color = style["hair"]
	var metal: Color = style["metal"]
	var metal_dark: Color = style["metal_dark"]
	var hair_variant := _unit(h, 5) > 0.5
	var eye_color: Color = accent.lightened(0.08)
	if kind == "warrior" or kind == "alchemist" or kind == "shaman" or kind == "warlord" or kind == "magus" or kind == "mystic" or kind == "runekeeper" or kind == "savant" or kind == "alt_fighter" or kind == "alt_monk" or kind == "alt_rogue" or kind == "lingering_soul":
		eye_color = accent
	elif kind == "alt_barbarian":
		eye_color = Color("ffb35c")
	elif kind == "jaeger":
		eye_color = Color("c8e07a")
	elif kind == "archer":
		eye_color = Color("6fd69a").lerp(accent, 0.2)
	elif kind == "blood_hunter":
		eye_color = Color("ff7b6b")
	elif kind == "support":
		eye_color = Color("f2c46d")
	elif kind == "guardian":
		eye_color = Color("f2c46d")
	c.rect(43.5, 58, 9, 9, skin_dark)
	# Задние волосы/капюшон.
	match kind:
		"mage":
			c.ellipse(48, 45, 25, 26, hair)
			c.ellipse(29, 60, 6, 15, hair)
			c.ellipse(67, 60, 6, 15, hair)
		"support":
			c.ellipse(48, 42, 23, 23, hair)
			c.ellipse(29, 57, 5.5, 13, hair)
			c.ellipse(67, 57, 5.5, 13, hair)
		"archer":
			c.polygon([Vector2(48, 12), Vector2(22, 46), Vector2(74, 46)], primary)
			c.ellipse(48, 42, 24, 23, primary)
		"warden":
			c.polygon([Vector2(48, 12), Vector2(22, 46), Vector2(74, 46)], primary_dark)
			c.ellipse(48, 42, 24, 23, primary_dark)
		"guardian":
			c.ellipse(48, 36, 23, 20, metal_dark)
		"alchemist":
			c.ellipse(48, 44, 25, 25, primary_dark)
			c.polygon([Vector2(24, 50), Vector2(30, 66), Vector2(40, 54)], primary)
			c.polygon([Vector2(72, 50), Vector2(66, 66), Vector2(56, 54)], primary)
		"blood_hunter":
			c.ellipse(48, 42, 24, 24, primary_dark)
			c.polygon([Vector2(24, 56), Vector2(34, 46), Vector2(40, 68)], primary_dark)
			c.polygon([Vector2(72, 56), Vector2(62, 46), Vector2(56, 68)], primary_dark)
		"shaman":
			c.ellipse(48, 42, 25, 24, primary_dark)
			c.polygon([Vector2(48, 8), Vector2(24, 46), Vector2(72, 46)], primary)
		"warlord":
			c.ellipse(48, 36, 23, 20, metal_dark)
		"stargazer":
			c.ellipse(48, 42, 25, 25, primary)
			c.polygon([Vector2(48, 6), Vector2(24, 46), Vector2(72, 46)], primary_dark)
		"magus":
			c.ellipse(48, 44, 23, 23, hair)
			c.ellipse(29, 58, 6, 14, hair)
			c.ellipse(67, 58, 6, 14, hair)
		"mystic":
			c.ellipse(48, 42, 26, 26, primary_dark)
			c.ellipse(48, 40, 22, 21, primary)
		"jaeger":
			c.polygon([Vector2(48, 10), Vector2(22, 48), Vector2(74, 48)], primary_dark)
			c.ellipse(48, 40, 23, 21, primary)
			c.line(Vector2(66, 18), Vector2(82, 8), 2.2, accent)
		"runekeeper":
			c.ellipse(48, 42, 23, 22, primary_dark)
			c.polygon([Vector2(48, 12), Vector2(26, 42), Vector2(70, 42)], primary)
		"savant":
			c.ellipse(48, 40, 23, 22, hair)
			c.ellipse(29, 58, 5.5, 13, hair)
			c.ellipse(67, 58, 5.5, 13, hair)
			c.polygon([Vector2(28, 30), Vector2(48, 16), Vector2(68, 30), Vector2(48, 36)], primary_dark)
		"alt_barbarian":
			c.ellipse(48, 38, 22, 18, hair)
			c.polygon([Vector2(43, 26), Vector2(48, 4), Vector2(53, 26)], hair)
		"alt_fighter":
			c.ellipse(48, 32, 22, 16, metal)
			c.rect(26, 32, 44, 4.5, metal_dark)
		"alt_monk":
			c.ellipse(48, 36, 21, 19, skin)
			c.ellipse(48, 33, 20, 11, _with_alpha(skin_dark, 0.35))
			c.rect(26, 34, 44, 4.4, primary)
		"alt_rogue":
			c.ellipse(48, 40, 25, 24, primary_dark)
			c.ellipse(48, 42, 21, 21, primary)
			c.polygon([Vector2(30, 56), Vector2(48, 62), Vector2(66, 56), Vector2(66, 66), Vector2(30, 66)], _with_alpha(primary_dark, 0.9))
		"lingering_soul":
			c.ellipse(48, 42, 26, 26, _with_alpha(primary_dark, 0.88))
			c.ellipse(48, 40, 22, 22, _with_alpha(primary, 0.85))
		_:
			if hair_variant:
				c.ellipse(69, 48, 8, 15, hair)
			else:
				c.ellipse(27, 48, 7, 13, hair)
	# Уши и лицо.
	c.ellipse(28.5, 45, 3.2, 4.6, skin)
	c.ellipse(67.5, 45, 3.2, 4.6, skin)
	c.ellipse(48, 42, 19.5, 20.5, skin)
	c.ellipse(53, 46, 11, 14, _with_alpha(skin_dark, 0.35))
	c.ellipse(48, 46, 15.5, 16, skin)
	# Румянец.
	c.ellipse(34.5, 52.5, 3.4, 1.8, Color(0.86, 0.45, 0.45, 0.28))
	c.ellipse(61.5, 52.5, 3.4, 1.8, Color(0.86, 0.45, 0.45, 0.28))
	_draw_battle_eyes(c, eye_color, 44.0)
	# Брови и рот.
	c.line(Vector2(34.5, 36.6), Vector2(43.5, 37.8), 1.5, _with_alpha(hair.darkened(0.25), 0.8))
	c.line(Vector2(61.5, 36.6), Vector2(52.5, 37.8), 1.5, _with_alpha(hair.darkened(0.25), 0.8))
	c.ellipse(48, 55.4, 2.2, 0.9, Color("7a3f45"))
	c.ellipse(48, 56.0, 1.2, 0.5, Color("e8a0a0"))
	# Передние волосы/челка и головной убор по классу.
	match kind:
		"warrior":
			c.ellipse(48, 30, 20, 12, hair)
			c.polygon([Vector2(30, 34), Vector2(38, 22), Vector2(44, 34)], hair)
			c.polygon([Vector2(44, 34), Vector2(52, 20), Vector2(58, 34)], hair)
			c.polygon([Vector2(56, 34), Vector2(64, 24), Vector2(67, 36)], hair)
			c.rect(28, 30.5, 40, 3.8, metal_dark)
			c.rect(29, 31.2, 38, 2.2, metal)
			c.circle(48, 32.6, 3.0, accent)
			c.polygon([Vector2(28, 31), Vector2(18, 24), Vector2(30, 27)], metal)
			c.polygon([Vector2(68, 31), Vector2(78, 24), Vector2(66, 27)], metal)
		"archer":
			c.ellipse(48, 30, 20, 12, hair)
			c.polygon([Vector2(31, 33), Vector2(39, 23), Vector2(45, 33)], hair)
			c.polygon([Vector2(52, 33), Vector2(60, 22), Vector2(65, 34)], hair)
			c.ellipse(48, 38, 22, 8, primary_dark)
			c.line(Vector2(66, 26), Vector2(80, 12), 2.2, accent)
			c.ellipse(81, 11, 3.2, 5.0, accent)
			c.line(Vector2(30, 50), Vector2(66, 50), 2.0, primary_dark)
		"mage":
			c.ellipse(48, 31, 20, 11, hair)
			c.polygon([Vector2(30, 33), Vector2(40, 24), Vector2(47, 33)], hair)
			c.polygon([Vector2(50, 33), Vector2(59, 24), Vector2(65, 34)], hair)
			c.polygon([Vector2(48, 1), Vector2(28, 29), Vector2(68, 29)], primary)
			c.ellipse(48, 30, 28, 6.5, primary_dark)
			c.ellipse(48, 28, 20, 3.6, primary)
			c.ellipse(48, 30, 26, 2.2, _with_alpha(accent, 0.65))
			_draw_star(c, 48, 12, 4.4, 1.9, 4, 0.0, accent)
			if hair_variant:
				c.circle(60, 22, 1.8, accent)
		"support":
			c.ellipse(48, 30, 20, 11, hair)
			c.polygon([Vector2(30, 34), Vector2(38, 23), Vector2(45, 34)], hair)
			c.polygon([Vector2(51, 34), Vector2(58, 23), Vector2(66, 35)], hair)
			c.ellipse(27, 48, 4.0, 14, _with_alpha(Color("fff1c4"), 0.8))
			c.ellipse(69, 48, 4.0, 14, _with_alpha(Color("fff1c4"), 0.8))
			c.ring(48, 12.5, 11.5, 11.5, 2.2, accent)
			c.circle(48, 12.5, 3.0, accent)
			c.circle(48, 12.5, 1.4, Color.WHITE)
			c.circle(36, 56, 1.8, accent)
			c.circle(60, 56, 1.8, accent)
		"guardian":
			c.ellipse(48, 28, 21, 12, metal)
			c.rect(26, 28.5, 44, 4.2, metal_dark)
			c.rect(26, 32, 5, 16, metal_dark)
			c.rect(65, 32, 5, 16, metal_dark)
			c.rect(45.5, 26, 5, 16, metal_dark)
			c.polygon([Vector2(44, 22), Vector2(48, 5), Vector2(52, 22)], accent)
			c.rect(31, 36.5, 34, 2.6, _with_alpha(metal_dark, 0.75))
			if hair_variant:
				c.circle(48, 27, 2.6, accent)
		"alchemist":
			c.ellipse(48, 31, 20, 11, hair)
			c.polygon([Vector2(30, 34), Vector2(40, 22), Vector2(46, 34)], hair)
			c.ring(39, 32, 6.2, 5.0, 1.8, metal_dark)
			c.ring(57, 32, 6.2, 5.0, 1.8, metal_dark)
			c.circle(39, 32, 3.4, accent)
			c.circle(57, 32, 3.4, accent)
			c.line(Vector2(45, 32), Vector2(51, 32), 1.6, metal_dark)
			c.ellipse(48, 35, 26, 7, _with_alpha(primary_dark, 0.85))
		"blood_hunter":
			c.ellipse(48, 30, 20, 12, hair)
			c.polygon([Vector2(30, 34), Vector2(40, 22), Vector2(46, 34)], hair)
			c.polygon([Vector2(50, 34), Vector2(58, 22), Vector2(66, 34)], hair)
			c.polygon([Vector2(24, 58), Vector2(30, 32), Vector2(38, 44)], primary_dark)
			c.polygon([Vector2(72, 58), Vector2(66, 32), Vector2(58, 44)], primary_dark)
			c.line(Vector2(60, 42), Vector2(63, 52), 1.6, _with_alpha(accent, 0.85))
		"shaman":
			c.ellipse(48, 30, 20, 12, hair)
			c.polygon([Vector2(30, 34), Vector2(40, 22), Vector2(46, 34)], hair)
			c.polygon([Vector2(50, 34), Vector2(58, 22), Vector2(66, 34)], hair)
			for i in range(3):
				var fx := 38.0 + i * 10.0
				c.line(Vector2(fx, 24), Vector2(fx - 4.0 + i * 3.0, 4), 2.2, metal)
				c.ellipse(fx - 5.0 + i * 3.0, 3.6, 3.0, 5.0, accent if i == 1 else primary)
			c.rect(31, 30, 34, 3.0, _with_alpha(primary_dark, 0.85))
			c.line(Vector2(38, 51), Vector2(44, 53), 1.4, accent)
			c.line(Vector2(58, 51), Vector2(52, 53), 1.4, accent)
		"warlord":
			c.ellipse(48, 28, 21, 12, metal)
			c.rect(26, 28.5, 44, 4.2, metal_dark)
			c.rect(26, 32, 5, 16, metal_dark)
			c.rect(65, 32, 5, 16, metal_dark)
			c.rect(45.5, 26, 5, 16, metal_dark)
			c.polygon([Vector2(44, 22), Vector2(48, 4), Vector2(52, 22)], accent)
			c.polygon([Vector2(46, 20), Vector2(48, 8), Vector2(50, 20)], _with_alpha(Color.WHITE, 0.3))
			if hair_variant:
				c.circle(48, 27, 2.6, accent)
		"stargazer":
			c.ellipse(48, 31, 20, 11, hair)
			c.polygon([Vector2(30, 34), Vector2(40, 22), Vector2(46, 34)], hair)
			c.polygon([Vector2(48, 1), Vector2(28, 29), Vector2(68, 29)], primary)
			c.ellipse(48, 30, 28, 6.5, primary_dark)
			c.ellipse(48, 28, 20, 3.6, primary)
			c.ellipse(48, 30, 26, 2.2, _with_alpha(accent, 0.65))
			_draw_star(c, 48, 12, 4.4, 1.9, 4, 0.0, accent)
			if hair_variant:
				c.circle(60, 22, 1.8, accent)
		"magus":
			c.ellipse(48, 31, 20, 11, hair)
			c.polygon([Vector2(30, 34), Vector2(40, 22), Vector2(46, 34)], hair)
			c.polygon([Vector2(50, 34), Vector2(58, 22), Vector2(66, 34)], hair)
			c.ellipse(29, 54, 4.4, 12, hair)
			c.ellipse(67, 54, 4.4, 12, hair)
			c.ring(48, 27, 14, 4.6, 1.8, accent)
			c.circle(48, 23, 2.6, accent)
			c.polygon([Vector2(48, 21), Vector2(51, 27), Vector2(48, 31), Vector2(45, 27)], primary_dark)
		"mystic":
			c.ellipse(48, 30, 20, 11, hair)
			c.polygon([Vector2(48, 4), Vector2(26, 34), Vector2(70, 34)], primary_dark)
			c.ring(48, 24, 11, 3.8, 1.6, accent)
			c.circle(48, 20, 2.4, accent)
			c.ring(18, 20, 5.0, 5.0, 1.2, _with_alpha(accent, 0.7))
		"jaeger":
			c.ellipse(48, 30, 20, 11, hair)
			c.polygon([Vector2(48, 6), Vector2(22, 36), Vector2(74, 36)], primary_dark)
			c.ellipse(48, 30, 24, 5.0, primary)
			c.line(Vector2(64, 18), Vector2(80, 8), 2.0, accent)
		"runekeeper":
			c.ellipse(48, 30, 20, 11, hair)
			c.polygon([Vector2(30, 34), Vector2(40, 22), Vector2(46, 34)], hair)
			c.polygon([Vector2(50, 34), Vector2(58, 22), Vector2(66, 34)], hair)
			c.ring(48, 26, 14, 4.0, 1.8, metal)
			c.polygon([Vector2(48, 20), Vector2(51, 26), Vector2(48, 32), Vector2(45, 26)], accent)
		"savant":
			c.ellipse(48, 31, 20, 11, hair)
			c.polygon([Vector2(30, 34), Vector2(40, 22), Vector2(46, 34)], hair)
			c.ring(39, 44, 5.8, 4.6, 1.6, metal_dark)
			c.ring(57, 44, 5.8, 4.6, 1.6, metal_dark)
			c.line(Vector2(44, 44), Vector2(52, 44), 1.4, metal_dark)
		"alt_barbarian":
			c.ellipse(48, 30, 20, 11, hair)
			c.polygon([Vector2(43, 24), Vector2(48, 4), Vector2(53, 24)], hair)
			c.line(Vector2(36, 46), Vector2(43, 48), 1.6, accent)
			c.line(Vector2(60, 46), Vector2(53, 48), 1.6, accent)
		"alt_fighter":
			c.ellipse(48, 27, 21, 13, metal)
			c.ellipse(48, 33, 15, 9, skin_dark)
			c.rect(25, 30, 46, 5, metal_dark)
			c.polygon([Vector2(44, 24), Vector2(48, 5), Vector2(52, 24)], accent)
		"alt_monk":
			c.ellipse(48, 30, 20, 12, skin_dark)
			c.rect(26, 30, 44, 4.6, primary)
			c.line(Vector2(66, 34), Vector2(78, 46), 2.2, primary)
		"alt_rogue":
			c.ellipse(48, 30, 20, 11, hair)
			c.polygon([Vector2(48, 6), Vector2(22, 36), Vector2(74, 36)], primary_dark)
			c.ellipse(48, 34, 24, 5.0, primary)
			c.polygon([Vector2(31, 46), Vector2(48, 52), Vector2(65, 46), Vector2(65, 58), Vector2(31, 58)], _with_alpha(primary_dark, 0.9))
		"lingering_soul":
			c.ellipse(48, 30, 20, 11, hair)
			c.polygon([Vector2(48, 4), Vector2(24, 34), Vector2(72, 34)], _with_alpha(primary_dark, 0.9))
			c.ellipse(48, 30, 24, 5.0, _with_alpha(accent, 0.35))
			c.ring(48, 42, 15, 15, 1.2, _with_alpha(accent, 0.45))
		_:
			c.ellipse(48, 30, 20, 12, hair)
			c.polygon([Vector2(30, 34), Vector2(40, 22), Vector2(46, 34)], hair)
			c.polygon([Vector2(50, 34), Vector2(58, 22), Vector2(66, 34)], hair)
			c.line(Vector2(30, 36), Vector2(66, 36), 2.0, primary_dark)
			if hair_variant:
				c.line(Vector2(64, 24), Vector2(78, 12), 2.0, accent)
	if _unit(h, 6) > 0.5:
		c.circle(34, 29, 1.8, accent)

static func _draw_battle_weapon_warrior(c: Canvas, style: Dictionary, _h: int) -> void:
	var metal: Color = style["metal"]
	var metal_dark: Color = style["metal_dark"]
	var accent: Color = style["accent"]
	c.ellipse(24, 88, 9.5, 11.5, metal_dark)
	c.ellipse(24, 88, 7.0, 9.0, metal)
	c.polygon([Vector2(24, 82), Vector2(28, 88), Vector2(24, 94), Vector2(20, 88)], accent)
	c.line(Vector2(70, 88), Vector2(86, 42), 4.6, metal)
	c.line(Vector2(69, 87), Vector2(84, 44), 1.4, _with_alpha(Color.WHITE, 0.7))
	c.line(Vector2(65, 84), Vector2(79, 90), 3.2, accent)
	c.line(Vector2(69, 89), Vector2(63, 97), 3.2, metal_dark)

static func _draw_battle_weapon_archer(c: Canvas, style: Dictionary, _h: int) -> void:
	var metal: Color = style["metal"]
	var accent: Color = style["accent"]
	c.crescent(64, 82, 26, 52, 82, 22, metal)
	c.line(Vector2(74, 58), Vector2(74, 106), 1.2, _with_alpha(accent, 0.9))
	c.line(Vector2(52, 82), Vector2(84, 82), 2.2, accent)
	c.polygon([Vector2(91, 82), Vector2(83, 78), Vector2(83, 86)], accent)
	c.line(Vector2(52, 82), Vector2(46, 82), 2.0, style["metal_dark"] as Color)

static func _draw_battle_weapon_mage(c: Canvas, style: Dictionary, _h: int) -> void:
	var accent: Color = style["accent"]
	var metal_dark: Color = style["metal_dark"]
	c.line(Vector2(72, 113), Vector2(77, 47), 3.2, metal_dark)
	c.radial_glow(77, 42, 13, _with_alpha(accent, 0.38))
	c.ring(77, 42, 8.0, 8.0, 1.3, _with_alpha(accent, 0.75))
	c.circle(77, 42, 5.2, accent)
	c.circle(75.4, 40.4, 1.9, _with_alpha(Color.WHITE, 0.85))

static func _draw_battle_weapon_support(c: Canvas, style: Dictionary, _h: int) -> void:
	var accent: Color = style["accent"]
	var metal: Color = style["metal"]
	c.line(Vector2(70, 113), Vector2(75, 51), 3.0, metal.darkened(0.2))
	c.radial_glow(75, 42, 12, _with_alpha(accent, 0.35))
	c.ring(75, 42, 7.5, 7.5, 2.2, accent)
	_draw_star(c, 75, 42, 4.4, 1.9, 4, 0.0, Color.WHITE)
	c.circle(75, 42, 1.6, accent)

static func _draw_battle_weapon_guardian(c: Canvas, style: Dictionary, _h: int) -> void:
	var metal: Color = style["metal"]
	var metal_dark: Color = style["metal_dark"]
	var accent: Color = style["accent"]
	# Крупный щит впереди (справа, к противнику).
	c.ellipse(72, 88, 13.5, 18, metal_dark)
	c.ellipse(72, 88, 10.5, 14.5, metal)
	c.ellipse(72, 88, 7.5, 11, metal_dark)
	c.polygon([Vector2(72, 80), Vector2(78, 88), Vector2(72, 96), Vector2(66, 88)], accent)
	c.line(Vector2(72, 72), Vector2(72, 104), 1.6, _with_alpha(metal_dark, 0.8))

static func _draw_battle_weapon_warden(c: Canvas, style: Dictionary, _h: int) -> void:
	var metal: Color = style["metal"]
	var accent: Color = style["accent"]
	c.line(Vector2(69, 88), Vector2(86, 70), 3.4, metal)
	c.polygon([Vector2(88, 68), Vector2(82, 68), Vector2(86, 74)], accent)
	c.line(Vector2(27, 88), Vector2(12, 72), 3.0, metal)
	c.polygon([Vector2(10, 70), Vector2(16, 70), Vector2(12, 76)], accent)

static func _draw_battle_weapon_alchemist(c: Canvas, style: Dictionary, _h: int) -> void:
	# Колба с кислотой в правой руке и запасной флакон на поясе.
	var accent: Color = style["accent"]
	var metal: Color = style["metal"]
	var metal_dark: Color = style["metal_dark"]
	c.radial_glow(73, 80, 17, _with_alpha(accent, 0.35))
	c.ellipse(73, 82, 8.5, 9.5, _with_alpha(accent, 0.92))
	c.rect(69.5, 67, 7, 9, metal)
	c.rect(68.2, 65, 9.6, 3, metal_dark)
	c.ellipse(73, 83, 3.8, 4.6, _with_alpha(Color.WHITE, 0.32))
	c.ellipse(30, 94, 4.4, 5.2, _with_alpha(accent, 0.85))
	c.rect(28.4, 85, 3.2, 5, metal)
	c.line(Vector2(23, 92), Vector2(37, 96), 1.6, metal_dark)

static func _draw_battle_weapon_blood_hunter(c: Canvas, style: Dictionary, _h: int) -> void:
	# Два багровых клинка веером.
	var metal: Color = style["metal"]
	var metal_dark: Color = style["metal_dark"]
	var accent: Color = style["accent"]
	c.radial_glow(74, 74, 15, _with_alpha(accent, 0.28))
	c.line(Vector2(63, 90), Vector2(86, 44), 4.2, metal)
	c.line(Vector2(64, 88), Vector2(85, 46), 1.4, _with_alpha(accent, 0.9))
	c.line(Vector2(58, 86), Vector2(72, 90), 3.0, accent)
	c.line(Vector2(63, 90), Vector2(60, 97), 3.0, metal_dark)
	c.line(Vector2(30, 90), Vector2(13, 52), 3.8, metal)
	c.line(Vector2(29, 88), Vector2(14, 54), 1.3, _with_alpha(accent, 0.8))
	c.line(Vector2(26, 90), Vector2(18, 84), 2.6, accent)

static func _draw_battle_weapon_shaman(c: Canvas, style: Dictionary, _h: int) -> void:
	# Тотем-посох с перьями и подвесками.
	var accent: Color = style["accent"]
	var metal: Color = style["metal"]
	var metal_dark: Color = style["metal_dark"]
	c.line(Vector2(70, 114), Vector2(76, 44), 3.4, metal_dark)
	c.circle(76, 38, 8.2, metal)
	c.circle(76, 38, 5.0, style["primary_dark"] as Color)
	c.circle(73, 36, 1.8, accent)
	c.circle(79, 36, 1.8, accent)
	c.rect(74, 44, 4, 9, accent)
	c.line(Vector2(72, 54), Vector2(62, 62), 2.2, metal)
	c.ellipse(60, 64, 3.2, 5.2, accent)
	c.line(Vector2(74, 56), Vector2(84, 64), 2.2, metal)
	c.ellipse(86, 66, 3.2, 5.2, accent)

static func _draw_battle_weapon_warlord(c: Canvas, style: Dictionary, _h: int) -> void:
	# Знамя-штандарт и клинок командира.
	var primary: Color = style["primary"]
	var metal: Color = style["metal"]
	var metal_dark: Color = style["metal_dark"]
	var accent: Color = style["accent"]
	c.line(Vector2(76, 116), Vector2(82, 26), 3.0, metal_dark)
	c.polygon([Vector2(82, 28), Vector2(58, 36), Vector2(82, 50)], primary)
	c.polygon([Vector2(82, 33), Vector2(67, 37), Vector2(82, 44)], accent)
	c.circle(82, 24, 3.4, accent)
	c.line(Vector2(31, 90), Vector2(18, 62), 3.8, metal)
	c.line(Vector2(31, 90), Vector2(37, 96), 3.0, metal_dark)
	c.line(Vector2(42, 82), Vector2(54, 92), 2.6, accent)

static func _draw_battle_weapon_stargazer(c: Canvas, style: Dictionary, _h: int) -> void:
	# Звёздный посох с полумесяцем и созвездием.
	var accent: Color = style["accent"]
	var metal_dark: Color = style["metal_dark"]
	c.line(Vector2(70, 114), Vector2(77, 48), 3.0, metal_dark)
	c.radial_glow(78, 40, 15, _with_alpha(accent, 0.4))
	c.crescent(78, 40, 11, 82, 36, 9, accent)
	c.circle(78, 40, 2.2, Color.WHITE)
	c.circle(62, 52, 1.6, accent)
	c.circle(90, 62, 1.4, accent)
	c.circle(58, 72, 1.2, accent)
	c.line(Vector2(62, 52), Vector2(58, 72), 1.0, _with_alpha(accent, 0.75))
	c.line(Vector2(62, 52), Vector2(78, 40), 1.0, _with_alpha(accent, 0.75))

static func _draw_battle_weapon_magus(c: Canvas, style: Dictionary, _h: int) -> void:
	# Рунный клинок с магическим свечением и щитком-чарами.
	var metal: Color = style["metal"]
	var metal_dark: Color = style["metal_dark"]
	var accent: Color = style["accent"]
	c.radial_glow(79, 62, 16, _with_alpha(accent, 0.32))
	c.line(Vector2(66, 92), Vector2(88, 42), 4.4, metal)
	c.line(Vector2(67, 90), Vector2(87, 44), 1.5, _with_alpha(accent, 0.95))
	c.line(Vector2(60, 88), Vector2(74, 92), 3.2, accent)
	c.line(Vector2(66, 92), Vector2(62, 100), 3.2, metal_dark)
	c.ring(28, 86, 11, 11, 2.0, _with_alpha(accent, 0.7))
	c.line(Vector2(28, 79), Vector2(28, 93), 1.8, accent)
	c.line(Vector2(23, 84), Vector2(33, 84), 1.6, accent)

static func _draw_battle_weapon_mystic(c: Canvas, style: Dictionary, _h: int) -> void:
	# Посох с кристаллом и пси-кольцами.
	var accent: Color = style["accent"]
	var metal_dark: Color = style["metal_dark"]
	c.radial_glow(76, 42, 19, _with_alpha(accent, 0.4))
	c.line(Vector2(70, 114), Vector2(76, 48), 3.2, metal_dark)
	c.ring(76, 40, 9.6, 9.6, 1.6, _with_alpha(accent, 0.85))
	c.ring(76, 40, 13.6, 13.6, 1.2, _with_alpha(accent, 0.45))
	c.polygon([Vector2(76, 31), Vector2(83, 40), Vector2(76, 49), Vector2(69, 40)], accent)
	c.circle(76, 40, 2.0, Color.WHITE)
	c.ring(32, 82, 8.0, 8.0, 1.4, _with_alpha(accent, 0.6))

static func _draw_battle_weapon_jaeger(c: Canvas, style: Dictionary, _h: int) -> void:
	# Арбалет и болт.
	var metal: Color = style["metal"]
	var metal_dark: Color = style["metal_dark"]
	var accent: Color = style["accent"]
	c.rect(64, 68, 5.5, 28, metal_dark)
	c.crescent(72, 70, 15, 62, 70, 13, metal)
	c.line(Vector2(66, 66), Vector2(84, 66), 2.2, metal)
	c.line(Vector2(63, 64), Vector2(70, 62), 2.0, accent)
	c.polygon([Vector2(90, 66), Vector2(82, 62), Vector2(82, 70)], accent)
	# Маленький зверь-спутник у ног.
	c.ellipse(24, 106, 9, 6.5, metal_dark)
	c.ellipse(18, 100, 5, 4.6, metal_dark)
	c.polygon([Vector2(14, 97), Vector2(12, 89), Vector2(18, 95)], style["primary_dark"] as Color)
	c.polygon([Vector2(21, 97), Vector2(23, 89), Vector2(24, 97)], style["primary_dark"] as Color)
	c.circle(16, 101, 1.2, accent)

static func _draw_battle_weapon_runekeeper(c: Canvas, style: Dictionary, _h: int) -> void:
	# Рунный молот со свечением и рунные знаки.
	var metal: Color = style["metal"]
	var metal_dark: Color = style["metal_dark"]
	var accent: Color = style["accent"]
	c.radial_glow(79, 56, 18, _with_alpha(accent, 0.36))
	c.line(Vector2(70, 116), Vector2(79, 56), 3.4, metal_dark)
	c.polygon([Vector2(62, 42), Vector2(92, 46), Vector2(89, 64), Vector2(59, 60)], metal)
	c.polygon([Vector2(66, 46), Vector2(88, 49), Vector2(86, 58), Vector2(64, 55)], _with_alpha(accent, 0.55))
	c.line(Vector2(72, 47), Vector2(78, 56), 1.6, accent)
	c.line(Vector2(80, 48), Vector2(72, 55), 1.6, accent)
	c.circle(60, 88, 2.0, accent)
	c.circle(48, 100, 1.6, accent)

static func _draw_battle_weapon_savant(c: Canvas, style: Dictionary, _h: int) -> void:
	# Парящая раскрытая книга/свиток со свечением.
	var metal: Color = style["metal"]
	var metal_dark: Color = style["metal_dark"]
	var accent: Color = style["accent"]
	c.radial_glow(76, 62, 20, _with_alpha(accent, 0.32))
	c.polygon([Vector2(58, 62), Vector2(75, 68), Vector2(75, 96), Vector2(58, 90)], metal)
	c.polygon([Vector2(77, 68), Vector2(94, 62), Vector2(94, 90), Vector2(77, 96)], metal)
	c.line(Vector2(76, 69), Vector2(76, 95), 2.0, metal_dark)
	for i in range(3):
		c.line(Vector2(61, 70 + i * 6), Vector2(72, 73 + i * 6), 1.3, metal_dark)
		c.line(Vector2(80, 73 + i * 6), Vector2(91, 70 + i * 6), 1.3, metal_dark)
	c.line(Vector2(36, 100), Vector2(34, 74), 2.8, metal_dark)
	c.polygon([Vector2(34, 74), Vector2(30, 66), Vector2(38, 68)], accent)

static func _draw_battle_weapon_alt_barbarian(c: Canvas, style: Dictionary, _h: int) -> void:
	# Двуручная секира с яростью-пламенем.
	var metal: Color = style["metal"]
	var metal_dark: Color = style["metal_dark"]
	var accent: Color = style["accent"]
	c.radial_glow(76, 54, 20, _with_alpha(accent, 0.3))
	c.line(Vector2(70, 118), Vector2(79, 34), 3.8, metal_dark)
	c.polygon([Vector2(79, 36), Vector2(95, 52), Vector2(85, 68), Vector2(78, 58), Vector2(85, 50)], metal)
	c.polygon([Vector2(79, 36), Vector2(61, 46), Vector2(71, 62), Vector2(78, 54), Vector2(70, 48)], metal)
	c.circle(79, 34, 2.8, accent)
	c.ellipse(64, 80, 3.4, 6.4, _with_alpha(accent, 0.7))

static func _draw_battle_weapon_alt_fighter(c: Canvas, style: Dictionary, _h: int) -> void:
	# Клинок и щит-кайт.
	var metal: Color = style["metal"]
	var metal_dark: Color = style["metal_dark"]
	var accent: Color = style["accent"]
	c.line(Vector2(68, 94), Vector2(90, 34), 4.6, metal)
	c.line(Vector2(67, 92), Vector2(88, 36), 1.5, _with_alpha(Color.WHITE, 0.65))
	c.line(Vector2(62, 88), Vector2(78, 96), 3.4, accent)
	c.line(Vector2(68, 94), Vector2(63, 104), 3.2, metal_dark)
	c.polygon([Vector2(26, 74), Vector2(46, 72), Vector2(48, 92), Vector2(36, 104), Vector2(24, 92)], metal_dark)
	c.polygon([Vector2(28, 77), Vector2(44, 75), Vector2(45, 90), Vector2(36, 99), Vector2(27, 90)], metal)
	c.polygon([Vector2(36, 81), Vector2(42, 88), Vector2(36, 95), Vector2(30, 88)], accent)

static func _draw_battle_weapon_alt_monk(c: Canvas, style: Dictionary, _h: int) -> void:
	# Посох и обмотанные бинтами кулаки.
	var metal: Color = style["metal"]
	var metal_dark: Color = style["metal_dark"]
	var accent: Color = style["accent"]
	c.line(Vector2(80, 116), Vector2(72, 32), 3.4, metal_dark)
	c.ring(72, 28, 8.4, 8.4, 1.8, metal)
	c.circle(72, 28, 2.8, accent)
	for i in range(3):
		c.rect(18, 84 + i * 5, 15, 3.2, _with_alpha(metal, 0.9))
		c.rect(66, 86 + i * 5, 14, 3.2, _with_alpha(metal, 0.9))

static func _draw_battle_weapon_alt_rogue(c: Canvas, style: Dictionary, _h: int) -> void:
	# Два кинжала веером.
	var metal: Color = style["metal"]
	var metal_dark: Color = style["metal_dark"]
	var accent: Color = style["accent"]
	c.radial_glow(74, 74, 15, _with_alpha(accent, 0.25))
	c.line(Vector2(68, 96), Vector2(88, 48), 3.6, metal)
	c.line(Vector2(68, 94), Vector2(87, 50), 1.2, _with_alpha(accent, 0.85))
	c.line(Vector2(60, 90), Vector2(76, 98), 3.0, accent)
	c.line(Vector2(68, 96), Vector2(64, 104), 2.8, metal_dark)
	c.line(Vector2(30, 96), Vector2(12, 56), 3.2, metal)
	c.line(Vector2(29, 94), Vector2(13, 58), 1.1, _with_alpha(accent, 0.75))
	c.line(Vector2(24, 90), Vector2(12, 96), 2.6, accent)

static func _draw_battle_weapon_lingering_soul(c: Canvas, style: Dictionary, _h: int) -> void:
	# Призрачный шлейф-фантом и светящееся пламя души.
	var accent: Color = style["accent"]
	var primary: Color = style["primary"]
	c.radial_glow(76, 68, 20, _with_alpha(accent, 0.38))
	c.ellipse(76, 72, 7.0, 11.0, _with_alpha(accent, 0.75))
	c.ellipse(72, 66, 4.2, 6.8, _with_alpha(primary, 0.75))
	c.ellipse(80, 66, 4.2, 6.8, _with_alpha(primary, 0.75))
	c.ellipse(76, 84, 4.0, 6.0, _with_alpha(accent, 0.45))
	c.ring(34, 80, 11.0, 11.0, 1.6, _with_alpha(accent, 0.55))
	c.ellipse(34, 80, 4.4, 6.0, _with_alpha(accent, 0.65))
	c.circle(24, 66, 1.8, accent)
	c.circle(48, 58, 1.4, accent)

## Полноростовой боевой спрайт героя 96×128 (прозрачный фон).
static func battle_hero_sprite(hero_id: String, hero_class: String = "", rarity: String = "") -> Image:
	var style := _hero_style(hero_id, hero_class, rarity)
	var h := int(style["hero_hash"])
	var kind := String(style["kind"])
	var rarity_color: Color = style["rarity_color"]
	var c := Canvas.new(BATTLE_SPRITE_SIZE.x, BATTLE_SPRITE_SIZE.y, float(SUPERSAMPLE))
	_draw_battle_shadow(c, rarity_color)
	_draw_battle_cape(c, style, kind, h)
	_draw_battle_legs(c, style, kind)
	_draw_battle_torso(c, style, kind, h)
	_draw_battle_arms(c, style, kind)
	_draw_battle_head(c, style, kind, h)
	match kind:
		"warrior":
			_draw_battle_weapon_warrior(c, style, h)
		"archer":
			_draw_battle_weapon_archer(c, style, h)
		"mage":
			_draw_battle_weapon_mage(c, style, h)
		"support":
			_draw_battle_weapon_support(c, style, h)
		"guardian":
			_draw_battle_weapon_guardian(c, style, h)
		"alchemist":
			_draw_battle_weapon_alchemist(c, style, h)
		"blood_hunter":
			_draw_battle_weapon_blood_hunter(c, style, h)
		"shaman":
			_draw_battle_weapon_shaman(c, style, h)
		"warlord":
			_draw_battle_weapon_warlord(c, style, h)
		"stargazer":
			_draw_battle_weapon_stargazer(c, style, h)
		"magus":
			_draw_battle_weapon_magus(c, style, h)
		"mystic":
			_draw_battle_weapon_mystic(c, style, h)
		"jaeger":
			_draw_battle_weapon_jaeger(c, style, h)
		"runekeeper":
			_draw_battle_weapon_runekeeper(c, style, h)
		"savant":
			_draw_battle_weapon_savant(c, style, h)
		"alt_barbarian":
			_draw_battle_weapon_alt_barbarian(c, style, h)
		"alt_fighter":
			_draw_battle_weapon_alt_fighter(c, style, h)
		"alt_monk":
			_draw_battle_weapon_alt_monk(c, style, h)
		"alt_rogue":
			_draw_battle_weapon_alt_rogue(c, style, h)
		"lingering_soul":
			_draw_battle_weapon_lingering_soul(c, style, h)
		_:
			_draw_battle_weapon_warden(c, style, h)
	# Искры редкости SR/SSR вокруг силуэта (вариативно от id, детерминированно).
	var rarity_key := rarity.strip_edges().to_upper()
	if rarity_key == "SR" or rarity_key == "SSR":
		var sparkle_alpha := 0.75 if rarity_key == "SR" else 0.95
		for i in range(3):
			var sx := 10.0 + _unit(h, 70 + i) * 76.0
			var sy := 12.0 + _unit(h, 80 + i) * 86.0
			_draw_star(c, sx, sy, 3.4, 1.2, 4, 0.0, _with_alpha(rarity_color, sparkle_alpha))
	return c.finish(BATTLE_SPRITE_SIZE.x, BATTLE_SPRITE_SIZE.y)

static func _draw_battle_beast(c: Canvas) -> void:
	var fur_dark := Color("3b3324")
	var fur_mid := Color("6b5a3a")
	var fur_light := Color("9a8352")
	var accent := Color("ffb454")
	var claw := Color("f2ead4")
	var h := stable_hash("beast-arena")
	# Лапы.
	for i in range(4):
		var lx := 30.0 + i * 13.0
		c.rect(lx, 102, 8, 15, fur_dark)
		c.ellipse(lx + 4, 117, 6, 4, fur_mid)
	# Хвост.
	c.line(Vector2(74, 96), Vector2(86, 86), 5.0, fur_dark)
	c.line(Vector2(86, 86), Vector2(91, 70), 4.0, fur_mid)
	c.ellipse(91, 67, 5, 7, fur_light)
	# Тело и шипы на спине.
	c.ellipse(50, 92, 30, 20, fur_dark)
	c.ellipse(48, 99, 23, 11, fur_mid)
	for i in range(5):
		var sx := 34.0 + i * 9.5
		var sh := 9.0 + _unit(h, 40 + i) * 7.0
		c.polygon([Vector2(sx - 5, 78), Vector2(sx, 78 - sh), Vector2(sx + 5, 78)], fur_dark)
		c.polygon([Vector2(sx - 2, 78), Vector2(sx, 78 - sh * 0.65), Vector2(sx + 2, 78)], fur_light)
	# Голова (морда обращена влево, к отряду).
	c.ellipse(30, 78, 21, 18, fur_mid)
	c.ellipse(16, 86, 13, 10, fur_light)
	c.ellipse(9, 86, 7, 6, fur_mid)
	c.circle(4, 83, 3.2, Color("1c1410"))
	# Уши-рога.
	c.polygon([Vector2(28, 62), Vector2(16, 38), Vector2(40, 60)], fur_dark)
	c.polygon([Vector2(24, 60), Vector2(18, 46), Vector2(34, 59)], fur_light)
	c.polygon([Vector2(44, 62), Vector2(58, 40), Vector2(52, 68)], fur_dark)
	# Глаз с свечением и надбровье.
	c.radial_glow(27, 74, 9, _with_alpha(accent, 0.45))
	c.ellipse(27, 74, 5.0, 4.0, Color("20140a"))
	c.ellipse(27, 74, 3.6, 3.0, accent)
	c.ellipse(27, 74, 1.0, 2.8, Color("1a0f06"))
	c.circle(25.8, 72.8, 1.0, Color.WHITE)
	c.polygon([Vector2(18, 68), Vector2(36, 70), Vector2(30, 64)], fur_dark)
	# Пасть и клыки.
	c.ellipse(17, 94, 12, 5, Color("1c1410"))
	c.polygon([Vector2(8, 92), Vector2(14, 93), Vector2(11, 102)], claw)
	c.polygon([Vector2(18, 94), Vector2(24, 95), Vector2(21, 104)], claw)
	c.polygon([Vector2(28, 94), Vector2(34, 94), Vector2(31, 101)], claw)
	# Шрам/полоса от id.
	c.line(Vector2(40, 82), Vector2(48, 88), 1.6, _with_alpha(fur_light, 0.7))

static func _draw_battle_shadow_hunter(c: Canvas) -> void:
	var cloak := Color("2c2247")
	var cloak_dark := Color("171028")
	var rim := Color("6b57b8")
	var glow := Color("9ef0ff")
	# Клубящаяся тень вместо ног.
	c.ellipse(50, 116, 28, 8, _with_alpha(rim, 0.3))
	c.polygon([
		Vector2(46, 26), Vector2(20, 78), Vector2(14, 112), Vector2(30, 104),
		Vector2(42, 120), Vector2(54, 106), Vector2(66, 120), Vector2(80, 104),
		Vector2(82, 74), Vector2(60, 34)
	], cloak_dark)
	c.polygon([Vector2(46, 32), Vector2(28, 82), Vector2(36, 110), Vector2(50, 96), Vector2(64, 112), Vector2(76, 84), Vector2(60, 36)], cloak)
	# Капюшон и пустота внутри.
	c.ellipse(45, 44, 21, 23, cloak)
	c.ellipse(45, 47, 17, 19, rim)
	c.ellipse(45, 48, 13.5, 16, Color("060810"))
	c.ellipse(45, 51, 11.0, 13.0, Color("0b0e1c"))
	# Горящие глаза (смотрит влево).
	c.radial_glow(39, 48, 8, _with_alpha(glow, 0.45))
	c.radial_glow(51, 48, 8, _with_alpha(glow, 0.45))
	c.ellipse(39, 48, 3.4, 2.0, glow)
	c.ellipse(51, 48, 3.4, 2.0, glow)
	c.circle(38.4, 47.4, 1.2, Color.WHITE)
	c.circle(50.4, 47.4, 1.2, Color.WHITE)
	# Руна на груди.
	c.polygon([Vector2(48, 74), Vector2(53, 82), Vector2(48, 90), Vector2(43, 82)], _with_alpha(glow, 0.85))
	# Парные изогнутые клинки (слева, в сторону отряда).
	c.crescent(18, 76, 19, 24, 76, 14, _with_alpha(glow, 0.95))
	c.crescent(18, 76, 15, 24, 76, 12, _with_alpha(rim, 0.85))
	c.line(Vector2(24, 78), Vector2(34, 84), 2.4, rim)
	c.crescent(78, 70, 15, 71, 70, 10, _with_alpha(glow, 0.85))
	c.line(Vector2(72, 70), Vector2(66, 76), 2.2, rim)
	# Когтистые пальцы у края плаща.
	c.polygon([Vector2(24, 96), Vector2(26, 82), Vector2(30, 98)], cloak)
	c.polygon([Vector2(68, 96), Vector2(70, 82), Vector2(74, 98)], cloak)

static func _draw_battle_ruin_guardian(c: Canvas) -> void:
	var stone := Color("7f8a76")
	var stone_dark := Color("4a5346")
	var stone_light := Color("a5ae93")
	var moss := Color("5f8a58")
	var accent := Color("ffc46b")
	# Ноги-глыбы.
	c.rect(31, 100, 15, 18, stone_dark)
	c.rect(52, 100, 15, 18, stone_dark)
	c.rect(33, 100, 11, 14, stone)
	c.rect(54, 100, 11, 14, stone)
	c.ellipse(39, 118, 10, 5, stone_dark)
	c.ellipse(59, 118, 10, 5, stone_dark)
	# Массивное туловище.
	c.ellipse(48, 82, 26, 23, stone_dark)
	c.rect(24, 62, 48, 36, stone_dark)
	c.rect(28, 65, 40, 30, stone)
	c.rect(24, 90, 48, 4, stone_dark)
	# Плечи и кулаки.
	c.ellipse(18, 66, 12, 11, stone_dark)
	c.ellipse(78, 66, 12, 11, stone_dark)
	c.ellipse(18, 64, 9, 8, stone)
	c.ellipse(78, 64, 9, 8, stone)
	c.ellipse(12, 94, 10, 10, stone_dark)
	c.ellipse(12, 93, 7.5, 7.5, stone)
	c.line(Vector2(8, 93), Vector2(8, 98), 1.4, stone_dark)
	c.line(Vector2(13, 93), Vector2(13, 99), 1.4, stone_dark)
	c.ellipse(85, 92, 9, 9, stone_dark)
	c.ellipse(85, 91, 6.5, 6.5, stone)
	# Голова-глыба, рога и светящиеся глаза.
	c.rect(32, 28, 32, 26, stone_dark)
	c.ellipse(48, 28, 17, 9, stone_dark)
	c.rect(35, 31, 26, 21, stone)
	c.polygon([Vector2(34, 30), Vector2(21, 14), Vector2(39, 26)], stone_dark)
	c.polygon([Vector2(62, 30), Vector2(75, 14), Vector2(57, 26)], stone_dark)
	c.polygon([Vector2(34, 28), Vector2(25, 18), Vector2(37, 25)], stone_light)
	c.polygon([Vector2(62, 28), Vector2(71, 18), Vector2(59, 25)], stone_light)
	c.rect(33, 34, 28, 5, stone_dark)
	c.rect(37, 42, 22, 5, Color("0b110d"))
	c.radial_glow(42, 44.5, 7, _with_alpha(accent, 0.45))
	c.radial_glow(54, 44.5, 7, _with_alpha(accent, 0.45))
	c.circle(42, 44.5, 2.8, accent)
	c.circle(54, 44.5, 2.8, accent)
	c.circle(41.2, 43.6, 1.0, Color.WHITE)
	c.circle(53.2, 43.6, 1.0, Color.WHITE)
	c.rect(40, 54, 16, 2.6, Color("0b110d"))
	# Руны на груди и трещины.
	c.radial_glow(48, 80, 13, _with_alpha(accent, 0.28))
	c.polygon([Vector2(48, 73), Vector2(54, 80), Vector2(48, 88), Vector2(42, 80)], accent)
	c.line(Vector2(31, 70), Vector2(36, 76), 1.3, stone_dark)
	c.line(Vector2(64, 72), Vector2(59, 79), 1.3, stone_dark)
	# Мох.
	c.ellipse(38, 25, 8, 3.6, moss)
	c.ellipse(60, 27, 6, 3.0, moss)
	c.ellipse(16, 58, 6, 3.0, moss)
	c.ellipse(80, 60, 5, 2.8, moss)

static func _draw_battle_enemy_fallback(c: Canvas, enemy_name: String) -> void:
	var h := stable_hash(enemy_name)
	var hue := _unit(h, 1) * 0.16 + 0.94
	var accent := _shift_hue(Color("ffb454"), hue - 0.96)
	var body := _shift_hue(Color("4a3a52"), hue - 0.96)
	var body_dark := _shift_hue(Color("241a2c"), hue - 0.96)
	c.ellipse(48, 117, 25, 6, Color(0.02, 0.03, 0.06, 0.45))
	# Лапы.
	c.ellipse(36, 116, 8, 5, body_dark)
	c.ellipse(60, 116, 8, 5, body_dark)
	# Тело-слизень и рожки.
	c.ellipse(48, 92, 27, 30, body_dark)
	c.ellipse(48, 96, 22, 25, body)
	c.polygon([Vector2(30, 68), Vector2(21, 42), Vector2(43, 63)], body_dark)
	c.polygon([Vector2(66, 68), Vector2(75, 42), Vector2(53, 63)], body_dark)
	c.polygon([Vector2(30, 65), Vector2(24, 48), Vector2(38, 62)], accent)
	c.polygon([Vector2(66, 65), Vector2(72, 48), Vector2(58, 62)], accent)
	# Глаза и пасть.
	c.radial_glow(38, 84, 9, _with_alpha(accent, 0.35))
	c.radial_glow(58, 84, 9, _with_alpha(accent, 0.35))
	c.ellipse(38, 84, 6.0, 5.0, Color("120c14"))
	c.ellipse(58, 84, 6.0, 5.0, Color("120c14"))
	c.ellipse(38, 84, 4.2, 3.4, accent)
	c.ellipse(58, 84, 4.2, 3.4, accent)
	c.ellipse(38, 84, 1.2, 2.8, Color("120c14"))
	c.ellipse(58, 84, 1.2, 2.8, Color("120c14"))
	c.circle(36.8, 82.8, 1.0, Color.WHITE)
	c.circle(56.8, 82.8, 1.0, Color.WHITE)
	c.ellipse(48, 102, 12, 5.5, Color("120c14"))
	for i in range(4):
		var tx := 39.0 + i * 5.4
		var direction := 1.0 if i % 2 == 0 else -1.0
		c.polygon([Vector2(tx, 100), Vector2(tx + 3.2, 100), Vector2(tx + 1.6, 100 + 6.5 * direction)], Color("f2ead4"))
	if _unit(h, 3) > 0.5:
		c.polygon([Vector2(48, 62), Vector2(54, 72), Vector2(48, 82), Vector2(42, 72)], _with_alpha(accent, 0.8))
	else:
		c.line(Vector2(27, 96), Vector2(35, 102), 2.0, accent)
		c.line(Vector2(69, 96), Vector2(61, 102), 2.0, accent)

## Полноростовой боевой спрайт врага 96×128 (прозрачный фон).
static func battle_enemy_sprite(enemy_name: String) -> Image:
	var key := enemy_file_key(enemy_name)
	var c := Canvas.new(BATTLE_SPRITE_SIZE.x, BATTLE_SPRITE_SIZE.y, float(SUPERSAMPLE))
	if key != "enemy_cave_beast" and key != "enemy_shadow_hunter" and key != "enemy_ruin_guardian":
		c.ellipse(48, 117, 25, 6, Color(0.02, 0.03, 0.06, 0.45))
	match key:
		"enemy_cave_beast":
			_draw_battle_beast(c)
		"enemy_shadow_hunter":
			_draw_battle_shadow_hunter(c)
		"enemy_ruin_guardian":
			_draw_battle_ruin_guardian(c)
		_:
			_draw_battle_enemy_fallback(c, enemy_name)
	return c.finish(BATTLE_SPRITE_SIZE.x, BATTLE_SPRITE_SIZE.y)

# --- Боевая арена: фон -------------------------------------------------------

static func _draw_arena_tower(c: Canvas, cx: float, base_y: float, width: float, height: float, body: Color, edge: Color, h: int, salt: int) -> void:
	var top_y := base_y - height
	c.rect(cx - width * 0.5, top_y, width, height, body)
	c.polygon([Vector2(cx - width * 0.62, top_y), Vector2(cx, top_y - width * 0.9), Vector2(cx + width * 0.62, top_y)], body)
	c.rect(cx - width * 0.5, top_y, width, height, _with_alpha(body, 0.95))
	c.line(Vector2(cx - width * 0.5, top_y), Vector2(cx - width * 0.5, base_y), 1.2, edge)
	c.line(Vector2(cx + width * 0.5, top_y), Vector2(cx + width * 0.5, base_y), 1.2, edge)
	var rows := int(height / 16.0)
	for row in range(rows):
		if row % 2 == 1:
			continue
		for col in range(2):
			var wx := cx - width * 0.28 + col * width * 0.36
			var wy := top_y + 8.0 + row * 16.0
			if wy > base_y - 10.0:
				continue
			var lit := _unit(h, salt * 97 + row * 7 + col) > 0.35
			var window_color := Color("f2c46d") if lit else Color("1a2538")
			c.rect(wx, wy, maxf(1.6, width * 0.14), 4.4, _with_alpha(window_color, 0.85 if lit else 0.7))

static func _draw_arena_brazier(c: Canvas, x: float, y: float, phase: int) -> void:
	c.radial_glow(x, y - 18, 44, Color(1.0, 0.66, 0.32, 0.16))
	c.rect(x - 5, y - 8, 10, 12, Color("1b2536"))
	c.ellipse(x, y - 8, 9, 3.5, Color("2a3a52"))
	c.ellipse(x, y - 14, 5.5, 8, Color("ffb454"))
	c.ellipse(x + (0.8 if phase % 2 == 0 else -0.8), y - 18, 3.6, 6, Color("ffd77a"))
	c.ellipse(x, y - 20, 1.8, 3.2, Color("fff3c4"))

## Фон боевой арены 720×240 (полностью непрозрачный): ночной двор Башни —
## небо, луна, дальние шпили, руины с арками, чаши с огнём и каменный пол
## с перспективной сеткой и рунным кругом. Оригинальная процедурная графика.
##
## Композиция собрана в центральной вертикальной полосе (горизонт/пол на
## y=128 из 240, луна y≈74, шпили с y≈64, руины с y≈73): при `cover`-кадрах
## широкой арены (600×160 ≈ 3.75:1, видимая полоса источника ≈ y 24..216) и
## компактной (≈744×132 ≈ 5.6:1, видимая полоса ≈ y 56..184) одновременно
## видны луна, шпили, руины, огонь и каменный пол.
static func arena_background() -> Image:
	var w := ARENA_BACKGROUND_SIZE.x
	var h := ARENA_BACKGROUND_SIZE.y
	var c := Canvas.new(w, h, 1.0)
	var hh := stable_hash("infinite-tower-arena")
	# Небо и тёплое свечение у горизонта.
	c.gradient_rect(0, 0, w, 96, Color("060a13"), Color("17294a"))
	c.gradient_rect(0, 96, w, 32, Color("17294a"), Color("31456f"))
	c.radial_glow(360, 128, 190, Color(0.55, 0.72, 0.95, 0.10))
	# Звёзды.
	for i in range(72):
		var sx := _unit(hh, 100 + i) * float(w)
		var sy := 18.0 + _unit(hh, 200 + i) * 96.0
		var sr := 0.6 + _unit(hh, 300 + i) * 1.3
		c.circle(sx, sy, sr, _with_alpha(Color("dfe9f5"), 0.35 + _unit(hh, 400 + i) * 0.55))
	# Луна в центральной видимой полосе.
	c.radial_glow(588, 74, 46, Color(0.75, 0.89, 1.0, 0.16))
	c.circle(588, 74, 17, Color("dfe9f5"))
	c.circle(582, 68, 5, Color("f9fdff"))
	c.circle(595, 81, 3.2, Color(0.72, 0.8, 0.9, 0.6))
	# Дальние горы (горизонт на y=128).
	c.polygon([Vector2(0, 128), Vector2(0, 108), Vector2(70, 92), Vector2(150, 112), Vector2(230, 96), Vector2(310, 114), Vector2(410, 90), Vector2(500, 112), Vector2(590, 98), Vector2(670, 114), Vector2(720, 104), Vector2(720, 128)], Color("101b31"))
	c.polygon([Vector2(0, 128), Vector2(0, 118), Vector2(110, 104), Vector2(210, 120), Vector2(330, 108), Vector2(450, 122), Vector2(570, 110), Vector2(660, 122), Vector2(720, 114), Vector2(720, 128)], Color("15233c"))
	# Дальние шпили Башни (верхушки в видимой полосе).
	_draw_arena_tower(c, 360, 128, 34, 64, Color("0d1729"), Color("263c60"), hh, 1)
	_draw_arena_tower(c, 300, 128, 18, 44, Color("0f1b2f"), Color("223554"), hh, 2)
	_draw_arena_tower(c, 424, 128, 20, 50, Color("0f1b2f"), Color("223554"), hh, 3)
	_draw_arena_tower(c, 240, 128, 14, 34, Color("111f35"), Color("1e304c"), hh, 4)
	_draw_arena_tower(c, 486, 128, 15, 36, Color("111f35"), Color("1e304c"), hh, 5)
	c.radial_glow(360, 84, 26, Color(0.49, 0.85, 0.91, 0.16))
	c.ring(360, 82, 12, 12, 2.0, Color(0.49, 0.85, 0.91, 0.5))
	# Руины по краям: колонны и арки.
	for side in [0, 1]:
		var base_x := 18.0 if side == 0 else 702.0
		var col_x := base_x if side == 0 else base_x - 26.0
		c.rect(col_x, 78, 26, 50, Color("131f34"))
		c.rect(col_x - 4, 73, 34, 7, Color("1b2b45"))
		c.rect(col_x + 4, 86, 18, 36, Color("0c1626"))
		c.line(Vector2(col_x + 4, 86), Vector2(col_x + 4, 120), 1.2, Color("2c4266"))
		# Арка к центру.
		var arch_x := 86.0 if side == 0 else 634.0
		c.rect(arch_x, 98, 18, 30, Color("101c30"))
		c.rect(arch_x - 3, 94, 24, 6, Color("1a2a43"))
		c.polygon([Vector2(arch_x - 4 if side == 0 else arch_x + 22, 98), Vector2(arch_x + 9, 82), Vector2(arch_x + 22 if side == 0 else arch_x - 4, 98)], Color("101c30"))
	# Чаши с огнём на заднем плане (на линии пола).
	for i in range(4):
		var bx := 56.0 + i * 202.6667
		_draw_arena_brazier(c, bx, 128.0, i)
	# Каменный пол: градиент, перспективные плиты и рунный круг.
	c.gradient_rect(0, 128, w, 112, Color("202f4c"), Color("0a101c"))
	c.rect(0, 127, w, 2, Color(0.49, 0.85, 0.91, 0.28))
	for row in range(5):
		var ly := 140.0 + row * 19.0
		c.line(Vector2(0, ly), Vector2(w, ly), 1.0, Color(0.62, 0.74, 0.92, 0.15 - row * 0.018))
	var bottom_xs := [-160.0, -40.0, 80.0, 190.0, 290.0, 360.0, 430.0, 530.0, 640.0, 760.0, 880.0]
	for bx in bottom_xs:
		c.line(Vector2(360, 128), Vector2(bx, 240), 1.1, Color(0.62, 0.74, 0.92, 0.10))
	# Рунический круг в центре пола (виден в обоих режимах).
	c.ring(360, 178, 150, 20, 2.0, Color(0.49, 0.85, 0.91, 0.20))
	c.ring(360, 178, 112, 15, 1.4, Color(0.49, 0.85, 0.91, 0.16))
	c.ring(360, 178, 54, 8, 1.2, Color(0.95, 0.77, 0.43, 0.18))
	for i in range(8):
		var angle := float(i) * PI / 4.0
		var rx := 360.0 + cos(angle) * 132.0
		var ry := 178.0 + sin(angle) * 18.0
		c.circle(rx, ry, 2.0, Color(0.49, 0.85, 0.91, 0.34))
	# Тёмные передние углы (рамка сцены).
	c.polygon([Vector2(0, 214), Vector2(0, 240), Vector2(120, 240), Vector2(70, 222)], Color(0.02, 0.03, 0.06, 0.55))
	c.polygon([Vector2(w, 214), Vector2(w, 240), Vector2(w - 120, 240), Vector2(w - 70, 222)], Color(0.02, 0.03, 0.06, 0.55))
	return c.finish(w, h)

# --- Хаб-лобби: фон лагеря у подножия Башни (этап 36) -----------------------

## Фон хаба-лобби 960×360 (полностью непрозрачный): ночной лагерь гильдии у
## подножия Бесконечной Башни — небо, луна, дальние шпили, площадь с Кругом
## Призыва, таверна с тёплыми окнами, лавка под полосатым навесом, шатёр
## отряда, доска заказов и каменные Врата Башни на тропе. Якоря интерактивных
## точек из `data/hub_locations.json` согласованы с композицией. Оригинальная
## процедурная графика: никакие сторонние ассеты и образы не используются.
static func hub_background() -> Image:
	var w := HUB_BACKGROUND_SIZE.x
	var h := HUB_BACKGROUND_SIZE.y
	var c := Canvas.new(w, h, 1.0)
	var hh := stable_hash("infinite-tower-hub-lobby")
	# Небо: глубокая ночь сверху, холодный сумеречный горизонт у земли.
	c.gradient_rect(0, 0, w, 172, Color("070b16"), Color("24335a"))
	c.gradient_rect(0, 172, w, 34, Color("24335a"), Color("3b4a72"))
	for i in range(110):
		var sx := _unit(hh, 100 + i) * float(w)
		var sy := 6.0 + _unit(hh, 300 + i) * 140.0
		var sr := 0.6 + _unit(hh, 500 + i) * 1.3
		c.circle(sx, sy, sr, _with_alpha(Color("dfe9f5"), 0.30 + _unit(hh, 700 + i) * 0.55))
	# Луна справа вверху.
	c.radial_glow(812, 62, 62, Color(0.75, 0.89, 1.0, 0.16))
	c.circle(812, 62, 20, Color("dfe9f5"))
	c.circle(805, 55, 5.5, Color("f6fbff"))
	c.circle(820, 70, 3.4, Color(0.70, 0.80, 0.92, 0.7))
	# Дальние горы (горизонт y=206).
	c.polygon([Vector2(0, 206), Vector2(0, 170), Vector2(90, 148), Vector2(190, 176), Vector2(300, 152), Vector2(410, 180), Vector2(520, 158), Vector2(640, 178), Vector2(760, 150), Vector2(870, 174), Vector2(960, 160), Vector2(960, 206)], Color("101b31"))
	c.polygon([Vector2(0, 206), Vector2(0, 186), Vector2(130, 170), Vector2(250, 190), Vector2(380, 174), Vector2(500, 192), Vector2(640, 176), Vector2(780, 190), Vector2(900, 178), Vector2(960, 186), Vector2(960, 206)], Color("16253f"))
	# Бесконечная Башня в дымке (дальний план, по центру).
	_draw_arena_tower(c, 480, 206, 42, 176, Color("0b1424"), Color("2b446b"), hh, 1)
	_draw_arena_tower(c, 480, 190, 66, 30, Color("0d1729"), Color("263c60"), hh, 2)
	_draw_arena_tower(c, 424, 206, 17, 54, Color("0e1a2d"), Color("243a5c"), hh, 3)
	_draw_arena_tower(c, 538, 206, 17, 48, Color("0e1a2d"), Color("243a5c"), hh, 4)
	_draw_arena_tower(c, 392, 206, 10, 32, Color("101d32"), Color("20344f"), hh, 5)
	_draw_arena_tower(c, 570, 206, 10, 30, Color("101d32"), Color("20344f"), hh, 6)
	c.radial_glow(480, 82, 46, Color(0.49, 0.85, 0.91, 0.16))
	c.ring(480, 80, 20, 8, 2.0, Color(0.49, 0.85, 0.91, 0.45))
	# Земля лагеря.
	c.gradient_rect(0, 206, w, 154, Color("1c2b45"), Color("090e19"))
	c.rect(0, 204, w, 2, Color(0.49, 0.85, 0.91, 0.22))
	# Тропа от площади к Вратам Башни.
	c.polygon([Vector2(432, h), Vector2(556, h), Vector2(502, 250), Vector2(464, 250)], Color("223252"))
	c.polygon([Vector2(468, h), Vector2(520, h), Vector2(496, 250), Vector2(478, 250)], Color("293b5e"))
	for row in range(4):
		var py := 274.0 + row * 21.0
		var half_w := 34.0 + row * 7.0
		c.line(Vector2(480 - half_w, py), Vector2(480 + half_w, py), 1.0, Color(0.62, 0.74, 0.92, 0.12))
	# Врата Башни: две каменные опоры, перекладина и светящийся портал.
	c.rect(436, 132, 24, 118, Color("1a2842"))
	c.rect(436, 132, 4, 118, Color("2c4266"))
	c.rect(456, 132, 4, 118, Color("101c30"))
	c.rect(500, 132, 24, 118, Color("1a2842"))
	c.rect(500, 132, 4, 118, Color("2c4266"))
	c.rect(520, 132, 4, 118, Color("101c30"))
	c.rect(430, 124, 36, 9, Color("233553"))
	c.rect(494, 124, 36, 9, Color("233553"))
	c.rect(452, 130, 56, 14, Color("22324f"))
	c.rect(452, 130, 56, 3, Color(0.49, 0.85, 0.91, 0.45))
	c.gradient_rect(460, 144, 40, 104, Color("1d4a5c"), Color("0d2030"))
	c.line(Vector2(460, 144), Vector2(460, 248), 2.0, Color(0.49, 0.85, 0.91, 0.55))
	c.line(Vector2(500, 144), Vector2(500, 248), 2.0, Color(0.49, 0.85, 0.91, 0.55))
	c.radial_glow(480, 186, 46, Color(0.49, 0.85, 0.91, 0.20))
	c.ring(480, 186, 16, 6, 1.6, Color(0.49, 0.85, 0.91, 0.45))
	# Круг Призыва слева на площади: руны, кольца и два камня-обелиска.
	c.radial_glow(134, 264, 74, Color(0.49, 0.85, 0.91, 0.15))
	c.ring(134, 270, 58, 15, 2.4, Color(0.49, 0.85, 0.91, 0.55))
	c.ring(134, 270, 40, 10, 1.6, Color(0.49, 0.85, 0.91, 0.38))
	c.ring(134, 270, 20, 5, 1.2, Color(0.95, 0.77, 0.43, 0.5))
	for i in range(8):
		var angle := float(i) * PI / 4.0
		c.circle(134.0 + cos(angle) * 49.0, 270.0 + sin(angle) * 12.5, 2.4, Color(0.49, 0.85, 0.91, 0.75))
	c.rect(68, 238, 12, 30, Color("1b2944"))
	c.rect(66, 234, 16, 6, Color("27395a"))
	c.circle(74, 234, 4.2, Color(0.49, 0.85, 0.91, 0.85))
	c.rect(190, 240, 12, 28, Color("1b2944"))
	c.rect(188, 236, 16, 6, Color("27395a"))
	c.circle(196, 236, 4.2, Color(0.49, 0.85, 0.91, 0.85))
	# Таверна «Тёплый Уголёк»: дом с двускатной крышей и тёплыми окнами.
	c.polygon([Vector2(243, 182), Vector2(307, 140), Vector2(371, 182)], Color("3a2a3e"))
	c.line(Vector2(307, 140), Vector2(371, 182), 2.0, Color("5a4258"))
	c.rect(338, 146, 10, 24, Color("3d3148"))
	c.rect(255, 178, 104, 72, Color("2b2233"))
	c.rect(255, 178, 104, 4, Color("4a3550"))
	for beam_x in [255.0, 307.0, 359.0]:
		c.rect(beam_x - 2.0, 182, 4, 68, Color("3a2c42"))
	c.rect(255, 212, 104, 3, Color("3a2c42"))
	c.radial_glow(307, 210, 66, Color(1.0, 0.76, 0.42, 0.16))
	for wx in [264.0, 294.0, 326.0]:
		c.rect(wx, 190, 18, 18, Color("1a1420"))
		c.rect(wx + 2.0, 192, 14, 14, Color("f2c46d"))
		c.line(Vector2(wx + 9.0, 192), Vector2(wx + 9.0, 206), 1.2, Color("6b4f2a"))
		c.line(Vector2(wx + 2.0, 199), Vector2(wx + 16.0, 199), 1.2, Color("6b4f2a"))
	c.rect(293, 220, 28, 30, Color("1a1420"))
	c.rect(296, 223, 22, 27, Color("5a3c2a"))
	c.circle(312, 236, 1.8, Color("f2c46d"))
	c.line(Vector2(360, 186), Vector2(376, 186), 2.0, Color("6b5a3a"))
	c.circle(378, 194, 8, Color("f2c46d"))
	c.circle(378, 194, 5.4, Color("8a5a2a"))
	# Лавка «Медный Гвоздь»: полосатый навес, прилавок, ящики и фонарь.
	c.line(Vector2(530, 182), Vector2(530, 252), 3.0, Color("6b4f33"))
	c.line(Vector2(622, 182), Vector2(622, 252), 3.0, Color("6b4f33"))
	c.radial_glow(576, 214, 66, Color(1.0, 0.80, 0.48, 0.14))
	for stripe in range(8):
		var stripe_color := Color("d9a441") if stripe % 2 == 0 else Color("b54a45")
		c.rect(518.0 + stripe * 14.5, 182, 14.5, 20, stripe_color)
	c.rect(518, 202, 116, 4, Color("2a2030"))
	c.rect(526, 230, 100, 22, Color("2c3b58"))
	c.rect(526, 230, 100, 3, Color("46608c"))
	for bx in [540.0, 556.0, 572.0, 598.0]:
		c.circle(bx, 226, 4.2, Color("7ed8e8") if int(bx) % 4 == 0 else Color("b07cf0"))
		c.rect(bx - 1.4, 218, 2.8, 6, Color("e6eefc"))
	c.rect(630, 236, 22, 16, Color("5a4630"))
	c.rect(630, 236, 22, 3, Color("7a5f42"))
	c.circle(518, 206, 4.0, Color("ffd77a"))
	# Шатёр отряда: полотняный шатёр с флажками и тёмным входом.
	c.radial_glow(758, 226, 62, Color(1.0, 0.78, 0.46, 0.12))
	c.polygon([Vector2(758, 150), Vector2(822, 244), Vector2(694, 244)], Color("46598a"))
	c.line(Vector2(758, 150), Vector2(694, 244), 2.0, Color("6f86ba"))
	c.line(Vector2(758, 150), Vector2(822, 244), 2.0, Color("6f86ba"))
	c.line(Vector2(758, 150), Vector2(727, 244), 1.6, Color("7ed8e8"))
	c.line(Vector2(758, 150), Vector2(789, 244), 1.6, Color("7ed8e8"))
	c.polygon([Vector2(758, 192), Vector2(778, 244), Vector2(738, 244)], Color("0d1422"))
	c.line(Vector2(758, 150), Vector2(758, 126), 2.0, Color("cbd6ea"))
	c.polygon([Vector2(758, 127), Vector2(778, 132), Vector2(758, 138)], Color("f2c46d"))
	c.line(Vector2(704, 150), Vector2(704, 244), 2.0, Color("6b5a3a"))
	c.polygon([Vector2(704, 152), Vector2(720, 158), Vector2(704, 164)], Color("7ed8e8"))
	c.line(Vector2(812, 150), Vector2(812, 244), 2.0, Color("6b5a3a"))
	c.polygon([Vector2(812, 152), Vector2(796, 158), Vector2(812, 164)], Color("b07cf0"))
	# Доска заказов справа: столбы, доска и приколотые записки.
	c.rect(833, 262, 5, 44, Color("5a4430"))
	c.rect(862, 262, 5, 44, Color("5a4430"))
	c.rect(824, 244, 52, 36, Color("7a5a3a"))
	c.rect(824, 244, 52, 3, Color("9a764c"))
	c.rect(830, 250, 14, 18, Color("e8dcc0"))
	c.rect(848, 248, 14, 16, Color("d8e6f5"))
	c.rect(864, 254, 8, 14, Color("e8dcc0"))
	c.circle(837, 252, 1.4, Color("f2c46d"))
	c.circle(855, 250, 1.4, Color("f2c46d"))
	c.circle(868, 256, 1.4, Color("f2c46d"))
	# Фонарные столбы у площади и лавки.
	for lamp in [Vector2(216, 252), Vector2(662, 244)]:
		c.rect(lamp.x - 1.5, lamp.y - 34, 3, 34, Color("3a2c42"))
		c.radial_glow(lamp.x, lamp.y - 38, 26, Color(1.0, 0.78, 0.42, 0.30))
		c.circle(lamp.x, lamp.y - 38, 4.4, Color("ffe1a0"))
	# Передний план: тёмные кусты по углам и нижняя кромка.
	c.polygon([Vector2(0, 294), Vector2(54, 280), Vector2(96, 302), Vector2(120, 336), Vector2(60, h), Vector2(0, h)], Color("0a101b"))
	c.polygon([Vector2(w, 292), Vector2(906, 280), Vector2(866, 304), Vector2(842, 338), Vector2(902, h), Vector2(w, h)], Color("0a101b"))
	c.rect(0, 350, w, 10, Color(0.03, 0.05, 0.09, 0.55))
	c.polygon([Vector2(0, 326), Vector2(0, h), Vector2(150, h), Vector2(70, 336)], Color(0.02, 0.03, 0.06, 0.30))
	c.polygon([Vector2(w, 326), Vector2(w, h), Vector2(w - 150, h), Vector2(w - 70, 336)], Color(0.02, 0.03, 0.06, 0.30))
	return c.finish(w, h)

# --- Обыватели и ремесленники: портреты и спрайты (этап 38) -------------------
# Оригинальная процедурная чиби-графика: 6 профессий × 2 редкости. Палитра и
# детали (головной убор, фартук, инструмент) зависят от профессии, рамка и
# отделка — от редкости (N — стальной синий, R — тёплый синий/золото).

static func _citizen_kind(profession_id: String) -> String:
	return String(CITIZEN_KINDS.get(profession_id.strip_edges().to_lower(), "cook"))

static func _normalize_citizen_rarity(rarity: String) -> String:
	var key := rarity.strip_edges().to_upper()
	return key if CITIZEN_RARITIES.has(key) else "N"

static func _citizen_palette(kind: String) -> Dictionary:
	match kind:
		"cook":
			return {"primary": Color("b06a3a"), "dark": Color("7a4524"), "accent": Color("f2c46d"), "trim": Color("f3f7ff"), "hair": Color("6b4a33")}
		"carpenter":
			return {"primary": Color("a8763f"), "dark": Color("6d4a22"), "accent": Color("e8dcc0"), "trim": Color("c9b48a"), "hair": Color("4a3524")}
		"merchant":
			return {"primary": Color("4f7a52"), "dark": Color("2f5237"), "accent": Color("f2c46d"), "trim": Color("e6d08a"), "hair": Color("2f2a24")}
		"storyteller":
			return {"primary": Color("6f55a8"), "dark": Color("463270"), "accent": Color("b07cf0"), "trim": Color("e8dcc0"), "hair": Color("8a5a3a")}
		"blacksmith":
			return {"primary": Color("4a566b"), "dark": Color("2c3545"), "accent": Color("e07b4a"), "trim": Color("cbd6ea"), "hair": Color("3a2f28")}
		"herbalist":
			return {"primary": Color("3f7f72"), "dark": Color("295a50"), "accent": Color("6fd69a"), "trim": Color("d6fbff"), "hair": Color("7a6142")}
	return {"primary": Color("b06a3a"), "dark": Color("7a4524"), "accent": Color("f2c46d"), "trim": Color("f3f7ff"), "hair": Color("6b4a33")}

static func _citizen_rarity_color(rarity: String) -> Color:
	return RARITY_COLORS.get(rarity, COLOR_MUTED) as Color

static func _draw_citizen_head(c: Canvas, cx: float, cy: float, size: float, palette: Dictionary, skin: Color, skin_dark: Color) -> void:
	var hair: Color = palette["hair"]
	# Волосы сзади и лицо.
	c.ellipse(cx, cy - size * 0.22, size * 0.98, size * 0.86, hair)
	c.ellipse(cx, cy, size * 0.86, size * 0.92, skin)
	c.ellipse(cx + size * 0.22, cy + size * 0.12, size * 0.58, size * 0.78, _with_alpha(skin_dark, 0.45))
	c.ellipse(cx, cy + size * 0.02, size * 0.76, size * 0.84, skin)
	# Чёлка.
	c.ellipse(cx, cy - size * 0.62, size * 0.80, size * 0.34, hair)
	c.ellipse(cx - size * 0.48, cy - size * 0.30, size * 0.24, size * 0.42, hair)
	c.ellipse(cx + size * 0.48, cy - size * 0.30, size * 0.24, size * 0.42, hair)
	# Глаза и рот.
	c.ellipse(cx - size * 0.34, cy + size * 0.06, size * 0.13, size * 0.18, Color("101724"))
	c.ellipse(cx + size * 0.34, cy + size * 0.06, size * 0.13, size * 0.18, Color("101724"))
	c.circle(cx - size * 0.34, cy, size * 0.06, Color("d6fbff"))
	c.circle(cx + size * 0.34, cy, size * 0.06, Color("d6fbff"))
	c.line(Vector2(cx - size * 0.14, cy + size * 0.46), Vector2(cx + size * 0.14, cy + size * 0.46), size * 0.07, Color("7a4a3a"))

static func _draw_citizen_role_headgear(c: Canvas, kind: String, cx: float, head_y: float, size: float, palette: Dictionary) -> void:
	var trim: Color = palette["trim"]
	var accent: Color = palette["accent"]
	var primary: Color = palette["primary"]
	match kind:
		"cook":
			# Поварской колпак.
			c.circle(cx - size * 0.62, head_y - size * 1.12, size * 0.42, trim)
			c.circle(cx, head_y - size * 1.34, size * 0.50, trim)
			c.circle(cx + size * 0.62, head_y - size * 1.12, size * 0.42, trim)
			c.rect(cx - size * 0.72, head_y - size * 1.08, size * 1.44, size * 0.40, Color("e6eefc"))
			c.rect(cx - size * 0.72, head_y - size * 1.08, size * 1.44, size * 0.12, accent)
		"carpenter":
			# Кепка плотника с карандашом за ухом.
			c.ellipse(cx, head_y - size * 0.86, size * 0.92, size * 0.42, primary)
			c.rect(cx - size * 0.96, head_y - size * 0.72, size * 1.92, size * 0.20, palette["dark"])
			c.rect(cx + size * 0.60, head_y - size * 0.72, size * 0.16, size * 0.56, accent)
		"merchant":
			# Широкополая шляпа торговца с лентой.
			c.ellipse(cx, head_y - size * 0.84, size * 1.18, size * 0.24, palette["dark"])
			c.ellipse(cx, head_y - size * 1.06, size * 0.74, size * 0.40, primary)
			c.rect(cx - size * 0.72, head_y - size * 0.98, size * 1.44, size * 0.16, accent)
			c.circle(cx, head_y - size * 1.18, size * 0.14, Color("fff1c4"))
		"storyteller":
			# Мягкая шляпа сказителя с пером.
			c.ellipse(cx, head_y - size * 0.88, size * 1.02, size * 0.30, palette["dark"])
			c.polygon([Vector2(cx - size * 0.62, head_y - size * 0.92), Vector2(cx, head_y - size * 1.48), Vector2(cx + size * 0.62, head_y - size * 0.92)], primary)
			c.line(Vector2(cx + size * 0.58, head_y - size * 1.08), Vector2(cx + size * 1.16, head_y - size * 1.54), size * 0.12, accent)
			c.ellipse(cx + size * 1.12, head_y - size * 1.54, size * 0.24, size * 0.14, accent)
		"blacksmith":
			# Кожаный налобник и сажевая полоса.
			c.rect(cx - size * 0.84, head_y - size * 0.94, size * 1.68, size * 0.28, palette["dark"])
			c.rect(cx - size * 0.84, head_y - size * 0.94, size * 1.68, size * 0.08, accent)
			c.circle(cx - size * 0.78, head_y - size * 0.80, size * 0.12, Color("fff1c4"))
			c.circle(cx + size * 0.78, head_y - size * 0.80, size * 0.12, Color("fff1c4"))
		"herbalist":
			# Платок травника с листком.
			c.polygon([Vector2(cx - size * 0.90, head_y - size * 0.86), Vector2(cx, head_y - size * 1.36), Vector2(cx + size * 0.90, head_y - size * 0.86)], trim)
			c.ellipse(cx, head_y - size * 0.92, size * 0.86, size * 0.22, _with_alpha(palette["dark"], 0.55))
			c.ellipse(cx, head_y - size * 1.14, size * 0.22, size * 0.34, accent)
			c.line(Vector2(cx, head_y - size * 1.40), Vector2(cx, head_y - size * 0.92), size * 0.06, Color("2f6b4a"))
		_:
			pass

static func _draw_citizen_emblem(c: Canvas, kind: String, cx: float, cy: float, size: float, palette: Dictionary) -> void:
	var accent: Color = palette["accent"]
	var trim: Color = palette["trim"]
	var dark: Color = palette["dark"]
	match kind:
		"cook":
			# Половник.
			c.line(Vector2(cx, cy - size * 0.5), Vector2(cx, cy + size * 0.45), size * 0.16, trim)
			c.ellipse(cx, cy + size * 0.42, size * 0.36, size * 0.24, trim)
			c.ellipse(cx, cy + size * 0.42, size * 0.24, size * 0.14, accent)
		"carpenter":
			# Пила.
			c.polygon([Vector2(cx - size * 0.62, cy - size * 0.30), Vector2(cx + size * 0.62, cy - size * 0.10), Vector2(cx + size * 0.62, cy + size * 0.18), Vector2(cx - size * 0.62, cy + size * 0.06)], trim)
			for i in range(4):
				var tx := cx - size * 0.48 + float(i) * size * 0.30
				c.polygon([Vector2(tx, cy + size * 0.10), Vector2(tx + size * 0.18, cy + size * 0.10), Vector2(tx + size * 0.09, cy + size * 0.34)], trim)
			c.rect(cx + size * 0.50, cy - size * 0.30, size * 0.24, size * 0.52, dark)
		"merchant":
			# Монета с перевязью.
			c.circle(cx, cy, size * 0.44, accent)
			c.ring(cx, cy, size * 0.30, size * 0.30, size * 0.10, Color("a87b2f"))
			c.circle(cx, cy, size * 0.10, Color("fff1c4"))
		"storyteller":
			# Книга.
			c.polygon([Vector2(cx - size * 0.58, cy - size * 0.34), Vector2(cx, cy - size * 0.18), Vector2(cx, cy + size * 0.42), Vector2(cx - size * 0.58, cy + size * 0.26)], trim)
			c.polygon([Vector2(cx + size * 0.58, cy - size * 0.34), Vector2(cx, cy - size * 0.18), Vector2(cx, cy + size * 0.42), Vector2(cx + size * 0.58, cy + size * 0.26)], _with_alpha(trim, 0.85))
			c.line(Vector2(cx, cy - size * 0.18), Vector2(cx, cy + size * 0.42), size * 0.08, dark)
		"blacksmith":
			# Молот.
			c.line(Vector2(cx - size * 0.30, cy + size * 0.48), Vector2(cx + size * 0.26, cy - size * 0.34), size * 0.18, dark)
			c.polygon([Vector2(cx + size * 0.02, cy - size * 0.52), Vector2(cx + size * 0.56, cy - size * 0.26), Vector2(cx + size * 0.40, cy + size * 0.04), Vector2(cx - size * 0.14, cy - size * 0.22)], trim)
			c.circle(cx + size * 0.34, cy - size * 0.26, size * 0.10, accent)
		"herbalist":
			# Листок.
			c.ellipse(cx, cy, size * 0.34, size * 0.60, accent)
			c.line(Vector2(cx, cy - size * 0.54), Vector2(cx, cy + size * 0.56), size * 0.08, Color("2f6b4a"))
			c.line(Vector2(cx, cy), Vector2(cx - size * 0.26, cy - size * 0.24), size * 0.06, Color("2f6b4a"))
			c.line(Vector2(cx, cy + size * 0.18), Vector2(cx + size * 0.26, cy - size * 0.04), size * 0.06, Color("2f6b4a"))
		_:
			c.circle(cx, cy, size * 0.30, accent)

## Портрет обывателя 96×96 (профессия + редкость). Неизвестная профессия
## рисуется как повар, неизвестная редкость — цвет N.
static func citizen_portrait(profession_id: String, rarity: String = "N") -> Image:
	var normalized_rarity := _normalize_citizen_rarity(rarity)
	var normalized_profession := profession_id.strip_edges().to_lower()
	var kind := _citizen_kind(normalized_profession)
	var palette := _citizen_palette(kind)
	var rarity_color := _citizen_rarity_color(normalized_rarity)
	var h := stable_hash("%s|%s|citizen_portrait" % [normalized_profession, normalized_rarity])
	var c := Canvas.new(CITIZEN_PORTRAIT_SIZE, CITIZEN_PORTRAIT_SIZE, float(SUPERSAMPLE))
	var dark: Color = palette["dark"]
	var primary: Color = palette["primary"]
	var accent: Color = palette["accent"]
	var skin := Color("f0c9a4")
	var skin_dark := Color("c99b74")
	# Фон: ночной лагерь с тёплым отсветом ремесла.
	c.gradient_rect(0, 0, 96, 96, Color("0d1526"), _with_alpha(dark, 0.85))
	c.radial_glow(48, 44, 48, _with_alpha(accent, 0.16))
	c.rect(4, 68, 10, 28, _with_alpha(COLOR_DARK, 0.45))
	c.rect(82, 72, 9, 24, _with_alpha(COLOR_DARK, 0.40))
	for i in range(4):
		var sx := 8.0 + _unit(h, 10 + i) * 80.0
		var sy := 8.0 + _unit(h, 20 + i) * 24.0
		c.rect(sx, sy, 1.2, 1.2, _with_alpha(accent, 0.5 + _unit(h, 30 + i) * 0.3))
	# Плечи и фартук.
	c.ellipse(48, 104, 44, 30, dark)
	c.ellipse(48, 100, 33, 25, primary)
	c.rect(30, 82, 36, 3.4, _with_alpha(accent, 0.75))
	c.rect(41, 60, 14, 15, skin_dark)
	_draw_citizen_head(c, 48, 46, 18.0, palette, skin, skin_dark)
	_draw_citizen_role_headgear(c, kind, 48, 46, 18.0, palette)
	_draw_citizen_emblem(c, kind, 48, 86, 17.0, palette)
	_draw_portrait_frame(c, rarity_color, h)
	return c.finish(CITIZEN_PORTRAIT_SIZE, CITIZEN_PORTRAIT_SIZE)

## Спрайт обывателя для хаба 64×96 (чиби в полный рост; профессия + редкость).
static func citizen_sprite(profession_id: String, rarity: String = "N") -> Image:
	var normalized_rarity := _normalize_citizen_rarity(rarity)
	var normalized_profession := profession_id.strip_edges().to_lower()
	var kind := _citizen_kind(normalized_profession)
	var palette := _citizen_palette(kind)
	var rarity_color := _citizen_rarity_color(normalized_rarity)
	var h := stable_hash("%s|%s|citizen_sprite" % [normalized_profession, normalized_rarity])
	var c := Canvas.new(CITIZEN_SPRITE_SIZE.x, CITIZEN_SPRITE_SIZE.y, float(SUPERSAMPLE))
	var dark: Color = palette["dark"]
	var primary: Color = palette["primary"]
	var accent: Color = palette["accent"]
	var trim: Color = palette["trim"]
	var skin := Color("f0c9a4")
	var skin_dark := Color("c99b74")
	# Тень на земле.
	c.ellipse(32, 90, 17, 4.4, Color(0.02, 0.03, 0.06, 0.45))
	# Ноги и обувь.
	c.rect(23, 70, 7, 16, Color("2c3545"))
	c.rect(34, 70, 7, 16, Color("2c3545"))
	c.ellipse(26.5, 88, 6, 3.4, Color("1b2230"))
	c.ellipse(37.5, 88, 6, 3.4, Color("1b2230"))
	# Торс и фартук.
	c.polygon([Vector2(20, 44), Vector2(44, 44), Vector2(46, 74), Vector2(18, 74)], primary)
	c.rect(24, 44, 16, 30, _with_alpha(trim, 0.85))
	c.rect(24, 56, 16, 3.2, _with_alpha(accent, 0.85))
	c.rect(20, 50, 24, 2.6, _with_alpha(dark, 0.8))
	# Руки.
	c.ellipse(17.5, 55, 5.0, 11.0, primary)
	c.ellipse(46.5, 55, 5.0, 11.0, primary)
	c.ellipse(17.5, 65, 4.2, 4.0, skin)
	c.ellipse(46.5, 65, 4.2, 4.0, skin)
	# Голова (чиби) и головной убор.
	c.rect(28, 40, 8, 7, skin_dark)
	_draw_citizen_head(c, 32, 28, 14.5, palette, skin, skin_dark)
	_draw_citizen_role_headgear(c, kind, 32, 28, 14.5, palette)
	# Инструмент в руке (по профессии).
	_draw_citizen_sprite_tool(c, kind, palette)
	# Отделка редкости: полоса на фартуке и звёздочка R.
	c.rect(25, 68, 14, 2.6, rarity_color)
	if normalized_rarity == "R":
		_draw_star(c, 52, 14, 3.6, 1.5, 4, 0.0, COLOR_GOLD)
	c.ellipse(32, 74, 15, 2.4, Color(0.02, 0.03, 0.06, 0.25))
	# Хэш-вариация: лёгкий сдвиг пояса/блика (детерминированно).
	if _unit(h, 3) > 0.5:
		c.rect(40, 52, 3.2, 3.2, accent)
	else:
		c.circle(44, 47, 1.8, accent)
	return c.finish(CITIZEN_SPRITE_SIZE.x, CITIZEN_SPRITE_SIZE.y)

static func _draw_citizen_sprite_tool(c: Canvas, kind: String, palette: Dictionary) -> void:
	var accent: Color = palette["accent"]
	var trim: Color = palette["trim"]
	var dark: Color = palette["dark"]
	match kind:
		"cook":
			# Половник в поднятой руке.
			c.line(Vector2(49, 66), Vector2(57, 40), 2.4, trim)
			c.ellipse(58, 37, 4.2, 3.2, trim)
			c.ellipse(58, 37, 2.4, 1.8, accent)
		"carpenter":
			# Пила у плеча.
			c.polygon([Vector2(50, 52), Vector2(61, 46), Vector2(62, 54), Vector2(51, 60)], trim)
			c.rect(50, 58, 4, 8, dark)
		"merchant":
			# Кошель с монетой.
			c.polygon([Vector2(50, 56), Vector2(60, 56), Vector2(62, 68), Vector2(48, 68)], Color("7a5a3a"))
			c.circle(55, 62, 3.4, accent)
		"storyteller":
			# Лютня/книга у бедра.
			c.ellipse(55, 60, 6.0, 4.6, Color("b98d5a"))
			c.line(Vector2(58, 57), Vector2(63, 44), 2.2, dark)
			c.circle(55, 60, 1.6, accent)
		"blacksmith":
			# Молот.
			c.line(Vector2(50, 68), Vector2(58, 48), 2.6, dark)
			c.polygon([Vector2(53, 46), Vector2(63, 50), Vector2(61, 56), Vector2(51, 52)], trim)
			c.circle(57, 39, 1.6, accent)
		"herbalist":
			# Пучок трав.
			c.line(Vector2(52, 68), Vector2(55, 46), 2.0, Color("2f6b4a"))
			c.ellipse(54, 44, 3.2, 5.4, accent)
			c.ellipse(59, 49, 2.6, 4.4, accent)
			c.ellipse(50, 50, 2.4, 4.0, Color("58b07e"))
		_:
			c.circle(55, 58, 3.6, accent)
