extends SceneTree
## Офлайн-генератор визуальной темы UI: строит тему правилами
## `scripts/presentation/ui/ui_theme.gd` и сохраняет её в
## `assets/ui/infinite_tower_theme.tres`.
##
## Запуск (из корня проекта):
##   Godot_v4.8-stable_win64.exe --headless --path . --script res://tools/build_ui_theme.gd
## Runtime на tools/ не ссылается (исключается из export вместе с tests/ — TD-21).

const UiTheme = preload("res://scripts/presentation/ui/ui_theme.gd")

func _init() -> void:
	var theme: Theme = UiTheme.build_theme()
	if not UiTheme._is_usable_theme(theme):
		printerr("UI theme build failed: required styleboxes are missing")
		quit(1)
		return
	var absolute_dir := ProjectSettings.globalize_path("res://assets/ui")
	var dir_error := DirAccess.make_dir_recursive_absolute(absolute_dir)
	if dir_error != OK and DirAccess.open("res://assets/ui") == null:
		printerr("Unable to create theme directory %s (error %d)" % [absolute_dir, dir_error])
		quit(1)
		return
	var save_error := ResourceSaver.save(theme, UiTheme.THEME_RESOURCE_PATH)
	if save_error != OK:
		printerr("Unable to save UI theme to %s (error %d)" % [UiTheme.THEME_RESOURCE_PATH, save_error])
		quit(1)
		return
	print("UI theme saved: %s" % UiTheme.THEME_RESOURCE_PATH)
	quit(0)
