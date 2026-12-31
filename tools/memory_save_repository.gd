extends "res://scripts/infrastructure/save_repository.gd"

## Офлайн-инструмент (runtime не использует; исключить из export в TD-21): хранилище сохранений в памяти
## для симулятора кампании `tools/campaign_sim.gd`. Всегда возвращает пустой
## снимок (новая игра) и принимает сохранения без записи на диск.

func load_game() -> Dictionary:
	last_load_status = LOAD_NOT_FOUND
	return {}

func save_game(_state: Dictionary) -> bool:
	return true
