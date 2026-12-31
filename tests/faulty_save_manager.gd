extends "res://scripts/core/save_manager.gd"

var fail_copy_to_suffix := ""
var fail_rename_to_suffix := ""
var rename_failures_remaining := 0
var rename_failure_removes_destination := false

func _copy_file(from_path: String, to_path: String) -> bool:
	if fail_copy_to_suffix != "" and to_path.ends_with(fail_copy_to_suffix):
		return false
	return super._copy_file(from_path, to_path)

func _rename_file(from_path: String, to_path: String) -> Error:
	if rename_failures_remaining > 0 and fail_rename_to_suffix != "" and to_path.ends_with(fail_rename_to_suffix):
		rename_failures_remaining -= 1
		if rename_failure_removes_destination and FileAccess.file_exists(to_path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(to_path))
		return FAILED
	return super._rename_file(from_path, to_path)
