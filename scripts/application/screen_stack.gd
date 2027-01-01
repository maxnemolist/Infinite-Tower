extends RefCounted
## ScreenStack — лёгкий стек UI-экранов application-уровня (этап 1, каркас к этапу 2).
## Хранит идентификаторы экранов, payload и необязательные объекты-экраны; не создаёт
## сцены и не зависит от дерева сцены (видимость объектов-экранов со свойством `visible`
## синхронизируется по вершине стека). main.tscn остаётся точкой входа, текущий
## рантайм-поток этапа 1 его не использует.

signal screen_changed(screen_id: String, previous_id: String)
signal stack_changed(depth: int)

var _entries: Array[Dictionary] = []

## Кладёт экран на вершину стека. Пустой id отклоняется.
func push(screen_id: String, payload: Dictionary = {}, screen: Object = null) -> bool:
	var id := screen_id.strip_edges()
	if id.is_empty():
		return false
	var previous_id := current_id()
	_entries.append({"id": id, "payload": payload.duplicate(true), "screen": screen})
	_sync_visibility()
	stack_changed.emit(_entries.size())
	screen_changed.emit(id, previous_id)
	return true

## Снимает верхний экран; возвращает его запись (id/payload/screen) или {} для пустого стека.
func pop() -> Dictionary:
	if _entries.is_empty():
		return {}
	var previous_id := current_id()
	var removed: Dictionary = _entries.pop_back()
	var now_id := current_id()
	var removed_screen: Variant = removed.get("screen", null)
	if removed_screen != null and not is_same(removed_screen, _current_screen()):
		_set_screen_visible(removed_screen, false)
	_sync_visibility()
	stack_changed.emit(_entries.size())
	if now_id != previous_id:
		screen_changed.emit(now_id, previous_id)
	return removed

## Заменяет верхний экран (или кладёт новый, если стек пуст).
func replace(screen_id: String, payload: Dictionary = {}, screen: Object = null) -> bool:
	var id := screen_id.strip_edges()
	if id.is_empty():
		return false
	if _entries.is_empty():
		return push(id, payload, screen)
	var previous_id := current_id()
	var old_screen: Variant = (_entries[_entries.size() - 1] as Dictionary).get("screen", null)
	_entries[_entries.size() - 1] = {"id": id, "payload": payload.duplicate(true), "screen": screen}
	if old_screen != null and not is_same(old_screen, screen):
		_set_screen_visible(old_screen, false)
	_sync_visibility()
	if id != previous_id:
		screen_changed.emit(id, previous_id)
	return true

## Текущая (верхняя) запись: `{id, payload, screen}`; пустой словарь для пустого стека.
## Payload возвращается копией.
func current() -> Dictionary:
	if _entries.is_empty():
		return {}
	var entry: Dictionary = _entries[_entries.size() - 1]
	return {
		"id": String(entry.get("id", "")),
		"payload": (entry.get("payload", {}) as Dictionary).duplicate(true),
		"screen": entry.get("screen", null)
	}

func current_id() -> String:
	if _entries.is_empty():
		return ""
	return String((_entries[_entries.size() - 1] as Dictionary).get("id", ""))

func has(screen_id: String) -> bool:
	var id := screen_id.strip_edges()
	if id.is_empty():
		return false
	for entry in _entries:
		if String(entry.get("id", "")) == id:
			return true
	return false

func size() -> int:
	return _entries.size()

func is_empty() -> bool:
	return _entries.is_empty()

## Идентификаторы экранов снизу вверх (копия).
func ids() -> PackedStringArray:
	var result := PackedStringArray()
	for entry in _entries:
		result.append(String(entry.get("id", "")))
	return result

func clear() -> void:
	if _entries.is_empty():
		return
	var previous_id := current_id()
	for entry in _entries:
		_set_screen_visible(entry.get("screen", null), false)
	_entries.clear()
	stack_changed.emit(0)
	screen_changed.emit("", previous_id)

func _current_screen() -> Variant:
	if _entries.is_empty():
		return null
	return (_entries[_entries.size() - 1] as Dictionary).get("screen", null)

func _sync_visibility() -> void:
	var top_index := _entries.size() - 1
	for index in range(_entries.size()):
		var screen: Variant = (_entries[index] as Dictionary).get("screen", null)
		_set_screen_visible(screen, index == top_index)

func _set_screen_visible(screen: Variant, visible_value: bool) -> void:
	if screen == null or typeof(screen) != TYPE_OBJECT:
		return
	if not is_instance_valid(screen):
		return
	var object: Object = screen
	if object.get("visible") == null:
		return
	object.set("visible", visible_value)
