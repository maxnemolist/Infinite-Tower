extends RefCounted
## Runtime-загрузчик оригинальных процедурных плейсхолдер-ассетов UI:
## портреты героев, портреты врагов, фон Башни и иконки.
##
## Порядок загрузки для каждого ключа:
## 1. Готовый PNG из `assets/generated/` (офлайн-генератор
##    `tools/build_placeholder_assets.gd`): импортированный ресурс
##    (`*.png.import` + кеш `.godot/imported`, либо `ResourceLoader` в
##    экспортированной сборке), иначе исходный PNG декодируется из байтов
##    (`FileAccess.get_file_as_bytes` + `Image.load_png_from_buffer` — работает
##    в свежем клоне без импорта и без предупреждений про экспорт).
## 2. Если файла нет или он повреждён — изображение строится в памяти теми же
##    детерминированными функциями `ProceduralArt` (fallback).
##
## Результат кешируется по ключу: повторные вызовы возвращают тот же
## `Texture2D`. Слой Presentation; не знает об игровых правилах, сессии,
## бою и сохранениях и не пишет на диск.
##
## Модуль намеренно изолирует файловые операции от `game_view.gd`:
## `GameView` работает только с текстурами через этот интерфейс.

const ProceduralArt = preload("res://scripts/presentation/ui/procedural_art.gd")

const BACKGROUND_KEY := "background:tower_banner"
const ARENA_BACKGROUND_KEY := "background:battle_arena"
const HUB_BACKGROUND_KEY := "background:hub_lobby"

var _cache: Dictionary = {}
var _disk_loads := 0
var _fallbacks := 0

## Портрет героя: готовый PNG по id, иначе детерминированный fallback
## (в том числе для неизвестных id и небезопасных строк). Id приводится к
## каноническому slug (`[a-z0-9_]`), поэтому "H001" и "h001" дают один и тот
## же файл, кеш и fallback-портрет.
func hero_texture(hero_id: String, hero_class: String = "", rarity: String = "") -> Texture2D:
	var normalized_id := hero_id.strip_edges()
	var slug := ProceduralArt.safe_slug(normalized_id)
	var cache_key := ""
	var fallback_id := normalized_id
	if slug.is_empty():
		cache_key = "hero_unsafe:%s|%s|%s" % [normalized_id, hero_class, rarity]
	else:
		cache_key = "hero:%s|%s|%s" % [slug, hero_class, rarity]
		fallback_id = slug
	if _cache.has(cache_key):
		return _cache[cache_key] as Texture2D
	var path := ProceduralArt.hero_asset_path(slug)
	var texture := _load_texture_from_disk(path)
	if texture == null:
		texture = _texture_from_image(ProceduralArt.hero_portrait(fallback_id, hero_class, rarity))
		_fallbacks += 1
	else:
		_disk_loads += 1
	_cache[cache_key] = texture
	return texture

## Портрет врага по отображаемому имени ("Пещерный зверь" и т.п.).
func enemy_texture(enemy_name: String) -> Texture2D:
	var normalized := enemy_name.strip_edges()
	var path := ProceduralArt.enemy_asset_path(normalized)
	var cache_key := ""
	if not path.is_empty():
		cache_key = "enemy:" + ProceduralArt.enemy_file_key(normalized)
	else:
		cache_key = "enemy_fallback:" + normalized
	if _cache.has(cache_key):
		return _cache[cache_key] as Texture2D
	var texture := _load_texture_from_disk(path)
	if texture == null:
		texture = _texture_from_image(ProceduralArt.enemy_portrait(normalized))
		_fallbacks += 1
	else:
		_disk_loads += 1
	_cache[cache_key] = texture
	return texture

## Иконка интерфейса по имени (`start`, `gold`, `floor`, ...). Имя
## нормализуется тем же `safe_slug`, что и путь: "GOLD" и "gold" делят файл,
## кеш и fallback-глиф.
func icon_texture(icon_name: String) -> Texture2D:
	var normalized := icon_name.strip_edges()
	var slug := ProceduralArt.safe_slug(normalized)
	var canonical := slug if not slug.is_empty() else normalized
	var cache_key := "icon:" + canonical
	if _cache.has(cache_key):
		return _cache[cache_key] as Texture2D
	var path := ProceduralArt.icon_asset_path(canonical)
	var texture := _load_texture_from_disk(path)
	if texture == null:
		texture = _texture_from_image(ProceduralArt.icon(canonical))
		_fallbacks += 1
	else:
		_disk_loads += 1
	_cache[cache_key] = texture
	return texture

## Фон Башни для верхнего баннера.
func tower_background() -> Texture2D:
	if _cache.has(BACKGROUND_KEY):
		return _cache[BACKGROUND_KEY] as Texture2D
	var texture := _load_texture_from_disk(ProceduralArt.tower_background_path())
	if texture == null:
		texture = _texture_from_image(ProceduralArt.tower_background())
		_fallbacks += 1
	else:
		_disk_loads += 1
	_cache[BACKGROUND_KEY] = texture
	return texture

## Полноростовой боевой спрайт героя для арены (96×128): готовый PNG
## `assets/generated/arena/heroes/<slug>.png`, иначе детерминированный
## fallback в памяти по `id`/классу/редкости. Ключ кеша нормализуется тем же
## `safe_slug`, что и путь (`H001` == `h001`).
func battle_hero_texture(hero_id: String, hero_class: String = "", rarity: String = "") -> Texture2D:
	var normalized_id := hero_id.strip_edges()
	var slug := ProceduralArt.safe_slug(normalized_id)
	var cache_key := ""
	var fallback_id := normalized_id
	if slug.is_empty():
		cache_key = "battle_hero_unsafe:%s|%s|%s" % [normalized_id, hero_class, rarity]
	else:
		cache_key = "battle_hero:%s|%s|%s" % [slug, hero_class, rarity]
		fallback_id = slug
	if _cache.has(cache_key):
		return _cache[cache_key] as Texture2D
	var path := ProceduralArt.battle_hero_path(slug)
	var texture := _load_texture_from_disk(path)
	if texture == null:
		texture = _texture_from_image(ProceduralArt.battle_hero_sprite(fallback_id, hero_class, rarity))
		_fallbacks += 1
	else:
		_disk_loads += 1
	_cache[cache_key] = texture
	return texture

## Полноростовой боевой спрайт врага для арены (96×128) по отображаемому
## имени; неизвестный враг получает детерминированный fallback.
func battle_enemy_texture(enemy_name: String) -> Texture2D:
	var normalized := enemy_name.strip_edges()
	var path := ProceduralArt.battle_enemy_path(normalized)
	var cache_key := ""
	if not path.is_empty():
		cache_key = "battle_enemy:" + ProceduralArt.enemy_file_key(normalized)
	else:
		cache_key = "battle_enemy_fallback:" + normalized
	if _cache.has(cache_key):
		return _cache[cache_key] as Texture2D
	var texture := _load_texture_from_disk(path)
	if texture == null:
		texture = _texture_from_image(ProceduralArt.battle_enemy_sprite(normalized))
		_fallbacks += 1
	else:
		_disk_loads += 1
	_cache[cache_key] = texture
	return texture

## Фон боевой арены (720×240).
func arena_background() -> Texture2D:
	if _cache.has(ARENA_BACKGROUND_KEY):
		return _cache[ARENA_BACKGROUND_KEY] as Texture2D
	var texture := _load_texture_from_disk(ProceduralArt.arena_background_path())
	if texture == null:
		texture = _texture_from_image(ProceduralArt.arena_background())
		_fallbacks += 1
	else:
		_disk_loads += 1
	_cache[ARENA_BACKGROUND_KEY] = texture
	return texture

## Фон хаба-лобби (960×360): готовый PNG `assets/generated/hub/hub_background.png`,
## иначе детерминированный fallback в памяти (`ProceduralArt.hub_background`).
func hub_background() -> Texture2D:
	if _cache.has(HUB_BACKGROUND_KEY):
		return _cache[HUB_BACKGROUND_KEY] as Texture2D
	var texture := _load_texture_from_disk(ProceduralArt.hub_background_path())
	if texture == null:
		texture = _texture_from_image(ProceduralArt.hub_background())
		_fallbacks += 1
	else:
		_disk_loads += 1
	_cache[HUB_BACKGROUND_KEY] = texture
	return texture

## Портрет обывателя/ремесленника (профессия + редкость N/R): готовый PNG
## `assets/generated/portraits/citizens/<profession>_<rarity>.png`, иначе
## детерминированный fallback в памяти (`ProceduralArt.citizen_portrait`).
func citizen_portrait_texture(profession_id: String, rarity: String = "N") -> Texture2D:
	var normalized_id := profession_id.strip_edges()
	var normalized_rarity := rarity.strip_edges()
	if normalized_rarity != "N" and normalized_rarity != "R":
		normalized_rarity = "N"
	var slug := ProceduralArt.safe_slug(normalized_id)
	var cache_key := "citizen_portrait:%s|%s" % [slug if not slug.is_empty() else normalized_id, normalized_rarity]
	if _cache.has(cache_key):
		return _cache[cache_key] as Texture2D
	var path := ProceduralArt.citizen_portrait_path(slug, normalized_rarity)
	var texture := _load_texture_from_disk(path)
	if texture == null:
		texture = _texture_from_image(ProceduralArt.citizen_portrait(slug if not slug.is_empty() else normalized_id, normalized_rarity))
		_fallbacks += 1
	else:
		_disk_loads += 1
	_cache[cache_key] = texture
	return texture

## Спрайт обывателя для хаба (64×96): готовый PNG
## `assets/generated/hub/citizens/<profession>_<rarity>.png`, иначе
## детерминированный fallback в памяти (`ProceduralArt.citizen_sprite`).
func citizen_sprite_texture(profession_id: String, rarity: String = "N") -> Texture2D:
	var normalized_id := profession_id.strip_edges()
	var normalized_rarity := rarity.strip_edges()
	if normalized_rarity != "N" and normalized_rarity != "R":
		normalized_rarity = "N"
	var slug := ProceduralArt.safe_slug(normalized_id)
	var cache_key := "citizen_sprite:%s|%s" % [slug if not slug.is_empty() else normalized_id, normalized_rarity]
	if _cache.has(cache_key):
		return _cache[cache_key] as Texture2D
	var path := ProceduralArt.citizen_sprite_path(slug, normalized_rarity)
	var texture := _load_texture_from_disk(path)
	if texture == null:
		texture = _texture_from_image(ProceduralArt.citizen_sprite(slug if not slug.is_empty() else normalized_id, normalized_rarity))
		_fallbacks += 1
	else:
		_disk_loads += 1
	_cache[cache_key] = texture
	return texture

## Текстура ресурса контента по уже разрешённому пути (этап H1: identity и
## кадры спрайтов авторских героев из content/heroes/<id>/). Путь приходит из
## view-модели (application-слой/загрузчик контента), сам AssetLibrary пути
## героев не строит. Тот же порядок загрузки, что и у остальных ассетов:
## импортированный ресурс → декодирование PNG из байтов; при отсутствии — null
## (без fallback, чтобы вызывающий код мог показать «нет авторского комплекта»).
## Принимаются только пути res:// и user:// без `..` и `\` (защита от выхода из
## корня проекта); кэш по пути.
func texture_from_path(path: String) -> Texture2D:
	if path.is_empty() or path.contains("..") or path.contains("\\"):
		return null
	if not path.begins_with("res://") and not path.begins_with("user://"):
		return null
	var cache_key := "content:" + path
	if _cache.has(cache_key):
		var cached: Variant = _cache[cache_key]
		return cached as Texture2D if cached != null else null
	var texture := _load_texture_from_disk(path)
	if texture != null:
		_disk_loads += 1
	_cache[cache_key] = texture
	return texture

## Сброс кеша (например, для тестов fallback-пути или горячей перезагрузки).
func clear_cache() -> void:
	_cache.clear()
	_disk_loads = 0
	_fallbacks = 0

func cached_entry_count() -> int:
	return _cache.size()

func disk_load_count() -> int:
	return _disk_loads

func fallback_count() -> int:
	return _fallbacks

func _load_texture_from_disk(path: String) -> Texture2D:
	if path.is_empty():
		return null
	var imported := _load_imported_texture(path)
	if imported != null:
		return imported
	# Свежий клон без импорта (или отсутствующий кеш `.godot/imported`):
	# декодируем исходный PNG из байтов, не вызывая предупреждений
	# `Image.load_from_file` про экспорт.
	if FileAccess.file_exists(path):
		var image := _decode_png(FileAccess.get_file_as_bytes(path))
		if image != null:
			return _texture_from_image(image)
	return null

const PNG_SIGNATURE: Array[int] = [137, 80, 78, 71, 13, 10, 26, 10]

## Декодирует PNG из байтов; пустые/повреждённые данные → null (вызывающий
## код уходит в fallback `ProceduralArt`). Сигнатура PNG проверяется до
## вызова декодера, чтобы мусорные/пустые файлы отклонялись без ошибок движка.
func _decode_png(bytes: PackedByteArray) -> Image:
	if bytes.size() < PNG_SIGNATURE.size():
		return null
	for i in range(PNG_SIGNATURE.size()):
		if int(bytes[i]) != int(PNG_SIGNATURE[i]):
			return null
	var image := Image.new()
	if image.load_png_from_buffer(bytes) != OK:
		return null
	if image.get_width() <= 0 or image.get_height() <= 0:
		return null
	return image

## Импортированный ресурс (`assets/generated/*.png.import` + кеш
## `.godot/imported/*.ctex`) — основной путь в редакторе/экспортированной
## сборке. Если `.import` есть, но импортированного файла ещё нет (свежий
## клон до `--import`), возвращает null без шумных ошибок — вызывающий код
## декодирует исходный PNG из байтов. В экспортированной сборке (sidecar
## недоступен или импортированный файл не найден) пробуем `ResourceLoader`
## как последний путь к готовому `.ctex`.
func _load_imported_texture(path: String) -> Texture2D:
	var import_config_path := path + ".import"
	var sidecar_present := FileAccess.file_exists(import_config_path)
	if sidecar_present:
		var remap_ready := false
		var config := ConfigFile.new()
		if config.load(import_config_path) == OK:
			var imported_path := String(config.get_value("remap", "path", ""))
			remap_ready = not imported_path.is_empty() and FileAccess.file_exists(imported_path)
		if not remap_ready and OS.has_feature("editor"):
			# Свежий клон до `--import`: не зовём `load()`, чтобы не шуметь
			# ошибками; источник будет декодирован из байтов PNG.
			return null
	return _try_resource_loader(path)

func _try_resource_loader(path: String) -> Texture2D:
	if not ResourceLoader.exists(path):
		return null
	var resource: Resource = load(path)
	if resource is Texture2D:
		return resource as Texture2D
	return null

func _texture_from_image(image: Image) -> Texture2D:
	if image == null or image.is_empty():
		return null
	return ImageTexture.create_from_image(image)
