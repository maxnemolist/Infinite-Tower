extends RefCounted

const LOAD_OK := 0
const LOAD_NOT_FOUND := 1
const LOAD_RECOVERED_FROM_BACKUP := 2
const LOAD_CORRUPT := 3
const LOAD_UNSUPPORTED_VERSION := 4
const LOAD_INVALID_STRUCTURE := 5
const LOAD_READ_ERROR := 6

var last_load_status: int = LOAD_NOT_FOUND
var last_save_error: String = ""
var last_archived_path: String = ""
var last_archive_error: String = ""
var last_found_version: int = -1

# Storage boundary for save snapshots. Implementations persist/restore plain dictionaries
# (never Node references), update the status/error fields above and keep validation and
# schema migration rules in SaveManager / application layer. The default local file
# implementation is scripts/core/save_manager.gd.
func load_game() -> Dictionary:
	last_load_status = LOAD_READ_ERROR
	return {}

func save_game(_state: Dictionary) -> bool:
	last_save_error = "SaveRepository.save_game() is not implemented"
	return false

## Архивная копия текущего основного сохранения (байт-в-байт) для политики
## старта (pre-V2 → новая игра V2). Возвращает путь архива или "" — если
## хранилище не поддерживает архивацию либо копия не создана; в этом случае
## вызывающий код обязан не изменять/не перезаписывать оригинал.
func archive_legacy_copy(_tag: String) -> String:
	last_archive_error = "SaveRepository.archive_legacy_copy() is not implemented"
	return ""
