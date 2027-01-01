extends SceneTree

var _passed := 0
var _failed := 0

func _init() -> void:
	_test_android_landscape()
	_test_adaptive_stretch()
	_test_pixel_pipeline_defaults()
	_test_main_scene_is_configured()
	print("\nProjectSettings tests: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)

func _check(condition: bool, message: String) -> void:
	if condition:
		_passed += 1
	else:
		_failed += 1
		printerr("FAIL: " + message)

func _test_android_landscape() -> void:
	var orientation := int(ProjectSettings.get_setting("display/window/handheld/orientation", -1))
	# Godot 4: 0 = Landscape, 4 = Sensor Landscape.
	_check(orientation == 0 or orientation == 4, "orientation is landscape or sensor landscape, got %d" % orientation)

func _test_adaptive_stretch() -> void:
	var stretch_mode := String(ProjectSettings.get_setting("display/window/stretch/mode", ""))
	var stretch_aspect := String(ProjectSettings.get_setting("display/window/stretch/aspect", ""))
	_check(stretch_mode == "canvas_items", "stretch mode is canvas_items, got %s" % stretch_mode)
	_check(stretch_aspect == "expand", "stretch aspect is expand, got %s" % stretch_aspect)

func _test_pixel_pipeline_defaults() -> void:
	# Этап 2A: пиксельный каркас мира (nearest-фильтрация и pixel snapping)
	# включён для проекта; UI остаётся в логическом разрешении 1280×720.
	var texture_filter := int(ProjectSettings.get_setting("rendering/textures/canvas_textures/default_texture_filter", -1))
	_check(texture_filter == 0, "default_texture_filter is Nearest (0), got %d" % texture_filter)
	_check(bool(ProjectSettings.get_setting("rendering/2d/snap/snap_2d_transforms_to_pixel", false)), "snap_2d_transforms_to_pixel enabled")
	_check(bool(ProjectSettings.get_setting("rendering/2d/snap/snap_2d_vertices_to_pixel", false)), "snap_2d_vertices_to_pixel enabled")
	_check(int(ProjectSettings.get_setting("display/window/size/viewport_width", 0)) == 1280, "UI logical viewport width stays 1280")
	_check(int(ProjectSettings.get_setting("display/window/size/viewport_height", 0)) == 720, "UI logical viewport height stays 720")

func _test_main_scene_is_configured() -> void:
	var main_scene := String(ProjectSettings.get_setting("application/run/main_scene", ""))
	_check(main_scene == "res://scenes/main.tscn", "main scene is configured, got %s" % main_scene)
	_check(ResourceLoader.exists(main_scene), "main scene resource exists")
