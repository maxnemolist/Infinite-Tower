extends SceneTree
## Офлайн-генератор оригинальных процедурных плейсхолдер-ассетов UI:
## портреты героев и врагов, фон Башни, иконки.
##
## Запуск (из корня проекта):
##   Godot_v4.8-stable_win64.exe --headless --path . --script res://tools/build_placeholder_assets.gd
## Проверка актуальности без записи (exit 1 при расхождении/отсутствии файла):
##   Godot_v4.8-stable_win64.exe --headless --path . --script res://tools/build_placeholder_assets.gd -- --check
##
## Генерация детерминирована: повторный запуск даёт побайтно те же PNG и
## манифест (SHA-256 файла и пикселей). Runtime на `tools/` не ссылается:
## `scripts/presentation/ui/asset_library.gd` при отсутствии файла строит
## изображение теми же функциями `ProceduralArt` (исключение `tools/*` из
## export зафиксировано в TD-21).

const ProceduralArt = preload("res://scripts/presentation/ui/procedural_art.gd")

func _init() -> void:
	var check_only := false
	for arg in OS.get_cmdline_user_args():
		if String(arg) == "--check":
			check_only = true
	var specs: Array[Dictionary] = ProceduralArt.asset_specs()
	if specs.is_empty():
		printerr("Placeholder assets build failed: asset spec list is empty")
		quit(1)
		return
	if check_only:
		quit(_run_check(specs))
		return
	quit(_run_build(specs))

func _run_build(specs: Array[Dictionary]) -> int:
	var entries: Array = []
	for spec in specs:
		var path := String(spec.get("path", ""))
		if path.is_empty():
			printerr("Placeholder assets build failed: empty path in spec %s" % str(spec))
			return 1
		var image: Image = ProceduralArt.render_spec(spec)
		if image == null or image.is_empty():
			printerr("Placeholder assets build failed: empty image for %s" % path)
			return 1
		var expected_w := int(spec.get("width", 0))
		var expected_h := int(spec.get("height", 0))
		if expected_w > 0 and expected_h > 0 and (image.get_width() != expected_w or image.get_height() != expected_h):
			printerr("Placeholder assets build failed: %s size %dx%d != %dx%d" % [path, image.get_width(), image.get_height(), expected_w, expected_h])
			return 1
		var dir_error := DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(path.get_base_dir()))
		if dir_error != OK and DirAccess.open(path.get_base_dir()) == null:
			printerr("Placeholder assets build failed: unable to create directory for %s (error %d)" % [path, dir_error])
			return 1
		var buffer := image.save_png_to_buffer()
		if buffer.is_empty():
			printerr("Placeholder assets build failed: PNG encode failed for %s" % path)
			return 1
		var file := FileAccess.open(path, FileAccess.WRITE)
		if file == null:
			printerr("Placeholder assets build failed: unable to write %s (error %d)" % [path, FileAccess.get_open_error()])
			return 1
		file.store_buffer(buffer)
		file.close()
		# Самопроверка: записанный файл побайтно совпадает с буфером.
		var written := FileAccess.get_file_as_bytes(path)
		if written != buffer:
			printerr("Placeholder assets build failed: written bytes differ for %s" % path)
			return 1
		entries.append({
			"path": path,
			"kind": String(spec.get("kind", "")),
			"width": image.get_width(),
			"height": image.get_height(),
			"sha256": _sha256_bytes(buffer),
			"pixel_sha256": _sha256_bytes(image.get_data()),
		})
	entries.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return String(a["path"]) < String(b["path"]))
	var manifest := {
		"schema_version": 1,
		"generator": "tools/build_placeholder_assets.gd",
		"note": "Original procedural placeholder art. Regenerate with tools/build_placeholder_assets.gd; runtime falls back to ProceduralArt if a file is missing.",
		"asset_count": entries.size(),
		"assets": entries,
	}
	var manifest_path := ProceduralArt.manifest_path()
	var manifest_dir_error := DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(manifest_path.get_base_dir()))
	if manifest_dir_error != OK and DirAccess.open(manifest_path.get_base_dir()) == null:
		printerr("Placeholder assets build failed: unable to create manifest directory (error %d)" % manifest_dir_error)
		return 1
	var manifest_text := JSON.stringify(manifest, "  ", false) + "\n"
	var manifest_file := FileAccess.open(manifest_path, FileAccess.WRITE)
	if manifest_file == null:
		printerr("Placeholder assets build failed: unable to write manifest (error %d)" % FileAccess.get_open_error())
		return 1
	manifest_file.store_string(manifest_text)
	manifest_file.close()
	print("Placeholder assets saved: %d files + manifest (%s)" % [entries.size(), manifest_path])
	return _run_check(specs)

func _run_check(specs: Array[Dictionary]) -> int:
	var failures := 0
	var manifest_path := ProceduralArt.manifest_path()
	if not FileAccess.file_exists(manifest_path):
		printerr("Placeholder assets check failed: manifest missing (%s)" % manifest_path)
		return 1
	var manifest_text := FileAccess.get_file_as_string(manifest_path)
	var parsed: Variant = JSON.parse_string(manifest_text)
	if typeof(parsed) != TYPE_DICTIONARY:
		printerr("Placeholder assets check failed: manifest is not valid JSON object")
		return 1
	var manifest: Dictionary = parsed
	if int(manifest.get("schema_version", 0)) != 1:
		printerr("Placeholder assets check failed: manifest schema_version %s != 1" % str(manifest.get("schema_version", "?")))
		failures += 1
	if String(manifest.get("generator", "")) != "tools/build_placeholder_assets.gd":
		printerr("Placeholder assets check failed: manifest generator '%s' != tools/build_placeholder_assets.gd" % String(manifest.get("generator", "")))
		failures += 1
	if typeof(manifest.get("note", null)) != TYPE_STRING or String(manifest.get("note", "")).strip_edges().is_empty():
		printerr("Placeholder assets check failed: manifest note is missing/empty")
		failures += 1
	var manifest_assets: Array = []
	if typeof(manifest.get("assets", null)) == TYPE_ARRAY:
		manifest_assets = manifest["assets"]
	else:
		printerr("Placeholder assets check failed: manifest assets is not an array")
		failures += 1
	var by_path: Dictionary = {}
	for entry_variant in manifest_assets:
		if typeof(entry_variant) != TYPE_DICTIONARY:
			printerr("Placeholder assets check failed: manifest asset entry is not an object")
			failures += 1
			continue
		var entry: Dictionary = entry_variant
		var entry_path := String(entry.get("path", ""))
		if entry_path.is_empty() or by_path.has(entry_path):
			printerr("Placeholder assets check failed: manifest has empty/duplicate path '%s'" % entry_path)
			failures += 1
			continue
		by_path[entry_path] = entry
	if int(manifest.get("asset_count", -1)) != specs.size():
		printerr("Placeholder assets check failed: manifest asset_count %s != %d" % [str(manifest.get("asset_count", "?")), specs.size()])
		failures += 1
	if manifest_assets.size() != specs.size():
		printerr("Placeholder assets check failed: manifest assets length %d != %d" % [manifest_assets.size(), specs.size()])
		failures += 1
	# Лишние PNG в assets/generated (устаревшие ассеты) — тоже расхождение.
	var expected_paths: Dictionary = {}
	for spec in specs:
		expected_paths[String(spec.get("path", ""))] = true
	for manifest_path_key in by_path.keys():
		if not expected_paths.has(manifest_path_key):
			printerr("Placeholder assets check failed: manifest has unexpected asset %s" % String(manifest_path_key))
			failures += 1
	var actual_pngs: Array = []
	_collect_png_files(ProceduralArt.GENERATED_DIR, actual_pngs)
	for actual_path in actual_pngs:
		if not expected_paths.has(String(actual_path)):
			printerr("Placeholder assets check failed: unexpected stale PNG %s (regenerate or remove)" % String(actual_path))
			failures += 1
	for spec in specs:
		var path := String(spec.get("path", ""))
		var image: Image = ProceduralArt.render_spec(spec)
		if image == null or image.is_empty():
			printerr("Placeholder assets check failed: empty generated image for %s" % path)
			failures += 1
			continue
		var buffer := image.save_png_to_buffer()
		var file_sha := _sha256_bytes(buffer)
		var pixel_sha := _sha256_bytes(image.get_data())
		if not FileAccess.file_exists(path):
			printerr("Placeholder assets check failed: missing file %s" % path)
			failures += 1
			continue
		var file_bytes := FileAccess.get_file_as_bytes(path)
		if file_bytes != buffer:
			printerr("Placeholder assets check failed: file bytes differ from generator for %s" % path)
			failures += 1
		if not by_path.has(path):
			printerr("Placeholder assets check failed: manifest entry missing for %s" % path)
			failures += 1
			continue
		var entry: Dictionary = by_path[path]
		if String(entry.get("sha256", "")) != file_sha:
			printerr("Placeholder assets check failed: manifest sha256 differs for %s" % path)
			failures += 1
		if String(entry.get("pixel_sha256", "")) != pixel_sha:
			printerr("Placeholder assets check failed: manifest pixel_sha256 differs for %s" % path)
			failures += 1
		if int(entry.get("width", 0)) != image.get_width() or int(entry.get("height", 0)) != image.get_height():
			printerr("Placeholder assets check failed: manifest size differs for %s" % path)
			failures += 1
		if String(entry.get("kind", "")) != String(spec.get("kind", "")):
			printerr("Placeholder assets check failed: manifest kind differs for %s" % path)
			failures += 1
	if failures > 0:
		printerr("Placeholder assets check: %d problem(s)" % failures)
		return 1
	print("Placeholder assets up to date (%d files)" % specs.size())
	return 0

func _collect_png_files(dir_path: String, result: Array) -> void:
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return
	dir.list_dir_begin()
	var entry := dir.get_next()
	while not entry.is_empty():
		if entry != "." and entry != "..":
			var full_path := dir_path + "/" + entry
			if dir.current_is_dir():
				_collect_png_files(full_path, result)
			elif entry.to_lower().ends_with(".png"):
				result.append(full_path)
		entry = dir.get_next()
	dir.list_dir_end()

func _sha256_bytes(bytes: PackedByteArray) -> String:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(bytes)
	return ctx.finish().hex_encode()
