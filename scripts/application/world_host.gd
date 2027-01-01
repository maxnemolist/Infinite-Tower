extends RefCounted
## WorldHost — лёгкий хост мирового слоя application-уровня (этап 1; каркас к этапу 2:
## Node2D/TileMapLayer/переходы/встречи). Не создаёт сцены: Presentation передаёт
## готовый узел мира и (опционально) контейнер-хост. main.tscn остаётся точкой входа;
## текущий рантайм-поток этапа 1 класс не использует.

signal world_changed(world_id: String, previous_id: String)
signal world_hidden(previous_id: String)

var _world_id := ""
var _world_node: Object = null
var _host: Object = null
var _mounted_host: Object = null
var _mounted_node: Object = null
var _active := false

## Привязывает контейнер Presentation (например Node/Control), в который монтируются
## мировые узлы. Допускается null (отвязать).
func attach_host(host: Object) -> void:
	_host = host

## Отвязывает контейнер: активный мир снимается со старого хоста (если был смонтирован)
## и скрывается; состояние мира сохраняется для повторного показа/переноса.
func detach_host() -> void:
	if _mounted_node != null and _mounted_host != null:
		if is_instance_valid(_mounted_node) and is_instance_valid(_mounted_host):
			_set_node_visible(_mounted_node, false)
			if _mounted_node.has_method("get_parent") and _mounted_node.get_parent() == _mounted_host:
				if _mounted_host.has_method("remove_child"):
					_mounted_host.remove_child(_mounted_node)
	_mounted_host = null
	_mounted_node = null
	_host = null

func host() -> Object:
	return _host

## Показывает мир `world_id` (и, если передан, монтирует узел в host). Предыдущий мир
## скрывается и отвязывается от хоста, если он был смонтирован в этот хост.
func show_world(world_id: String, world_node: Object = null) -> bool:
	var id := world_id.strip_edges()
	if id.is_empty():
		return false
	var previous_id := _world_id
	if _world_node != null and not is_same(_world_node, world_node):
		_detach_previous_node()
	_world_id = id
	_world_node = world_node
	_active = true
	if _world_node != null and not is_instance_valid(_world_node):
		_world_node = null
	if _world_node != null:
		_mount_node(_world_node)
		_set_node_visible(_world_node, true)
	if id != previous_id:
		world_changed.emit(id, previous_id)
	return true

## Скрывает текущий мир (узел остаётся у владельца Presentation).
func hide_world() -> bool:
	if not _active and _world_id.is_empty() and _world_node == null:
		return false
	var previous_id := _world_id
	if _world_node != null and is_instance_valid(_world_node):
		_set_node_visible(_world_node, false)
	_world_id = ""
	_world_node = null
	_active = false
	world_hidden.emit(previous_id)
	return true

func is_world_active() -> bool:
	return _active

func current_world_id() -> String:
	return _world_id

func world_node() -> Object:
	return _world_node

func current() -> Dictionary:
	return {"world_id": _world_id, "node": _world_node, "active": _active, "host": _host}

func _mount_node(node: Object) -> void:
	if _host == null or node == null:
		return
	if not _host.has_method("add_child") or not node.has_method("get_parent"):
		return
	var parent: Object = node.get_parent()
	if parent != null and not is_same(parent, _host):
		if parent.has_method("remove_child"):
			parent.remove_child(node)
		else:
			return
	if node.get_parent() != _host:
		_host.add_child(node)
	_mounted_host = _host
	_mounted_node = node

func _detach_previous_node() -> void:
	if _world_node == null:
		if _mounted_node != null and _mounted_host != null and is_instance_valid(_mounted_node) and is_instance_valid(_mounted_host):
			if _mounted_node.has_method("get_parent") and _mounted_node.get_parent() == _mounted_host and _mounted_host.has_method("remove_child"):
				_mounted_host.remove_child(_mounted_node)
		_mounted_host = null
		_mounted_node = null
		return
	if is_instance_valid(_world_node):
		_set_node_visible(_world_node, false)
	if _host != null and is_instance_valid(_world_node):
		if _world_node.has_method("get_parent") and _host.has_method("remove_child"):
			if _world_node.get_parent() == _host:
				_host.remove_child(_world_node)
	_world_node = null
	if _mounted_node != null:
		_mounted_host = null
		_mounted_node = null

func _set_node_visible(node: Object, visible_value: bool) -> void:
	if node == null:
		return
	if not is_instance_valid(node):
		return
	if node.get("visible") == null:
		return
	node.set("visible", visible_value)
