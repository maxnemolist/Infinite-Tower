extends "res://scripts/core/save_manager.gd"
## Тестовый менеджер сохранений (аудит этапа 52, L-1): имитирует обрыв
## копирования pre-V2 архива — оставляет недописанный файл в целевом пути и
## возвращает false. Проверяет, что SaveManager.archive_legacy_copy удаляет
## частичный файл и что GameSession не выполняет апгрейд без целого архива.

func _copy_file(from_path: String, to_path: String) -> bool:
	if to_path.contains(".pre_v2_archive-"):
		var file := FileAccess.open(to_path, FileAccess.WRITE)
		if file != null:
			file.store_string("{partial-archive")
			file.close()
		return false
	return super._copy_file(from_path, to_path)
