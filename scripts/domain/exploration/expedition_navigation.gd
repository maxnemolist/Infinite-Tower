extends RefCounted
## ExpeditionNavigation — чистая детерминированная навигация по комнате (этап N1,
## docs/AUTONOMOUS_EXPEDITION.md). Слой: domain (без Node/UI/файлов/времени/RNG).
##
## Геометрия — та же, что у ExplorationService: прямоугольники в пикселях,
## коллайдер героя 12×10 (anchored at feet: [x-6, x+6] × [y-10, y]), тайлы 16 px
## уже преобразованы загрузчиком в solids. Сетка 8 px поверх bounds_px комнаты;
## проходимость клетки проверяется по коллайдеру (полное размещение без
## пересечения solids/bounds). Поиск пути — детерминированный BFS по 4
## направлениям (в порядке up/right/down/left), без весов и случайности;
## ничьи разрешаются по индексу клетки (iy, ix) и расстоянию до цели.

const CELL_SIZE := 8.0
const PLAYER_HALF_WIDTH := 6.0
const PLAYER_COLLIDER_HEIGHT := 10.0
const EDGE_EPS := 0.05
const INTERACT_RANGE_PX := 40.0
const INTERACT_MARGIN_PX := 4.0
const ARRIVE_EPS := 1.7
const FIXED_DT := 1.0 / 60.0
const MOVE_SPEED_PX := 96.0

static func _as_rect2(value: Variant) -> Rect2:
	if typeof(value) == TYPE_RECT2:
		return value as Rect2
	return Rect2()

static func _blocked_rects(blocked_rects: Array) -> Array:
	var result: Array = []
	for raw in blocked_rects:
		if typeof(raw) == TYPE_RECT2:
			result.append(raw as Rect2)
	return result

## Проходима ли позиция ног героя (без пересечения solids/границ/запретных зон).
static func is_position_walkable(bounds: Rect2, solids: Array, pos: Vector2, blocked_rects: Array = []) -> bool:
	if bounds.size.x <= 0.0 or bounds.size.y <= 0.0:
		return false
	if not is_finite(pos.x) or not is_finite(pos.y):
		return false
	var left := pos.x - PLAYER_HALF_WIDTH
	var right := pos.x + PLAYER_HALF_WIDTH
	var top := pos.y - PLAYER_COLLIDER_HEIGHT
	var bottom := pos.y
	if left < bounds.position.x - EDGE_EPS or right > bounds.end.x + EDGE_EPS:
		return false
	if top < bounds.position.y - EDGE_EPS or bottom > bounds.end.y + EDGE_EPS:
		return false
	for raw_solid in solids:
		if typeof(raw_solid) != TYPE_RECT2:
			continue
		var solid: Rect2 = raw_solid
		if left < solid.end.x - EDGE_EPS and right > solid.position.x + EDGE_EPS and top < solid.end.y - EDGE_EPS and bottom > solid.position.y + EDGE_EPS:
			return false
	for raw_blocked in blocked_rects:
		if typeof(raw_blocked) != TYPE_RECT2:
			continue
		var blocked: Rect2 = raw_blocked
		if left < blocked.end.x - EDGE_EPS and right > blocked.position.x + EDGE_EPS and top < blocked.end.y - EDGE_EPS and bottom > blocked.position.y + EDGE_EPS:
			return false
	return true

## Строит сетку проходимости комнаты. blocked_rects — дополнительные запретные
## прямоугольники (например, зоны неочищенных встреч для приоритета avoid_combat).
static func build_grid(room: Dictionary, blocked_rects: Array = []) -> Dictionary:
	var bounds := _as_rect2(room.get("bounds_px", null))
	var raw_solids: Variant = room.get("solids", [])
	var solids: Array = raw_solids if typeof(raw_solids) == TYPE_ARRAY else []
	var blocked := _blocked_rects(blocked_rects)
	if bounds.size.x <= 0.0 or bounds.size.y <= 0.0:
		return {"origin": Vector2.ZERO, "cols": 0, "rows": 0, "cells": PackedByteArray()}
	var cols := int(floor(bounds.size.x / CELL_SIZE)) + 1
	var rows := int(floor(bounds.size.y / CELL_SIZE)) + 1
	var cells := PackedByteArray()
	cells.resize(cols * rows)
	cells.fill(0)
	for iy in range(rows):
		for ix in range(cols):
			var pos := bounds.position + Vector2(float(ix) * CELL_SIZE, float(iy) * CELL_SIZE)
			if is_position_walkable(bounds, solids, pos, blocked):
				cells[iy * cols + ix] = 1
	return {"origin": bounds.position, "cols": cols, "rows": rows, "cells": cells}

static func grid_ready(grid: Dictionary) -> bool:
	return int(grid.get("cols", 0)) > 0 and int(grid.get("rows", 0)) > 0

static func cell_pos(grid: Dictionary, cell: Vector2i) -> Vector2:
	var origin: Vector2 = grid.get("origin", Vector2.ZERO)
	return origin + Vector2(float(cell.x) * CELL_SIZE, float(cell.y) * CELL_SIZE)

static func is_cell_walkable(grid: Dictionary, cell: Vector2i) -> bool:
	var cols := int(grid.get("cols", 0))
	var rows := int(grid.get("rows", 0))
	if cell.x < 0 or cell.y < 0 or cell.x >= cols or cell.y >= rows:
		return false
	var cells: PackedByteArray = grid.get("cells", PackedByteArray())
	var index := cell.y * cols + cell.x
	return index >= 0 and index < cells.size() and cells[index] == 1

## Ближайшая проходимая клетка к позиции (детерминированно: меньше расстояние,
## затем меньший индекс y, затем x). Vector2i(-1, -1) — проходимых клеток нет.
static func nearest_walkable_cell(grid: Dictionary, pos: Vector2) -> Vector2i:
	if not grid_ready(grid):
		return Vector2i(-1, -1)
	var cols := int(grid.get("cols", 0))
	var rows := int(grid.get("rows", 0))
	var cells: PackedByteArray = grid.get("cells", PackedByteArray())
	var best := Vector2i(-1, -1)
	var best_dist := INF
	for iy in range(rows):
		for ix in range(cols):
			if cells[iy * cols + ix] != 1:
				continue
			var candidate := cell_pos(grid, Vector2i(ix, iy))
			var dist := candidate.distance_squared_to(pos)
			if dist < best_dist - 1e-9:
				best_dist = dist
				best = Vector2i(ix, iy)
	return best

## BFS по сетке от стартовой клетки. Возвращает {ok, dist, parent, cols, rows}.
static func _bfs(grid: Dictionary, start: Vector2i) -> Dictionary:
	var cols := int(grid.get("cols", 0))
	var rows := int(grid.get("rows", 0))
	var total := cols * rows
	var dist := PackedInt32Array()
	dist.resize(total)
	dist.fill(-1)
	var parent := PackedInt32Array()
	parent.resize(total)
	parent.fill(-1)
	if not is_cell_walkable(grid, start):
		return {"ok": false, "dist": dist, "parent": parent, "cols": cols, "rows": rows}
	var cells: PackedByteArray = grid.get("cells", PackedByteArray())
	var queue := PackedInt32Array()
	queue.resize(total)
	var head := 0
	var tail := 0
	var start_index := start.y * cols + start.x
	dist[start_index] = 0
	queue[tail] = start_index
	tail += 1
	var offsets := [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]
	while head < tail:
		var current_index := queue[head]
		head += 1
		var cx := current_index % cols
		var cy := current_index / cols
		var current_dist := dist[current_index]
		for offset in offsets:
			var nx: int = cx + offset.x
			var ny: int = cy + offset.y
			if nx < 0 or ny < 0 or nx >= cols or ny >= rows:
				continue
			var nindex := ny * cols + nx
			if cells[nindex] != 1 or dist[nindex] != -1:
				continue
			dist[nindex] = current_dist + 1
			parent[nindex] = current_index
			queue[tail] = nindex
			tail += 1
	return {"ok": true, "dist": dist, "parent": parent, "cols": cols, "rows": rows}

static func _reconstruct(bfs: Dictionary, grid: Dictionary, goal_index: int) -> Array:
	var cols := int(bfs.get("cols", 0))
	var parent: PackedInt32Array = bfs.get("parent", PackedInt32Array())
	var indices: Array = []
	var cursor := goal_index
	var guard := 0
	while cursor >= 0 and guard < cols * int(bfs.get("rows", 0)) + 1:
		indices.append(cursor)
		cursor = parent[cursor]
		guard += 1
	indices.reverse()
	var path: Array = []
	for raw_index in indices:
		var index := int(raw_index)
		var cell := Vector2i(index % cols, index / cols)
		path.append(cell_pos(grid, cell))
	return path

## Путь к точке: цель достигается, когда позиция ног в пределах reach_radius от
## target_pos (например, радиус взаимодействия объекта). Возвращает массив
## waypoint-позиций (от стартовой клетки до целевой); [] — путь не найден.
static func find_path_to_point(room: Dictionary, from_pos: Vector2, target_pos: Vector2, reach_radius: float = INTERACT_RANGE_PX - INTERACT_MARGIN_PX, blocked_rects: Array = []) -> Array:
	var grid := build_grid(room, blocked_rects)
	if not grid_ready(grid):
		return []
	var start_cell := nearest_walkable_cell(grid, from_pos)
	if start_cell.x < 0:
		return []
	var bfs := _bfs(grid, start_cell)
	if not bool(bfs.get("ok", false)):
		return []
	var cols := int(bfs.get("cols", 0))
	var rows := int(bfs.get("rows", 0))
	var dist: PackedInt32Array = bfs.get("dist", PackedInt32Array())
	var cells: PackedByteArray = grid.get("cells", PackedByteArray())
	var best_index := -1
	var best_steps := -1
	var best_distance := INF
	for iy in range(rows):
		for ix in range(cols):
			var index := iy * cols + ix
			if cells[index] != 1 or dist[index] < 0:
				continue
			var pos := cell_pos(grid, Vector2i(ix, iy))
			var distance := pos.distance_to(target_pos)
			if distance > reach_radius + 1e-6:
				continue
			var steps := dist[index]
			if best_index < 0 or steps < best_steps or (steps == best_steps and distance < best_distance - 1e-9):
				best_index = index
				best_steps = steps
				best_distance = distance
	if best_index < 0:
		return []
	return _reconstruct(bfs, grid, best_index)

## Путь к прямоугольной зоне (например, зона выхода/триггера): цель достигается,
## когда коллайдер ног пересекает rect. [] — путь не найден.
static func find_path_to_rect(room: Dictionary, from_pos: Vector2, rect: Rect2, blocked_rects: Array = []) -> Array:
	if rect.size.x <= 0.0 or rect.size.y <= 0.0:
		return []
	var grid := build_grid(room, blocked_rects)
	if not grid_ready(grid):
		return []
	var start_cell := nearest_walkable_cell(grid, from_pos)
	if start_cell.x < 0:
		return []
	var bfs := _bfs(grid, start_cell)
	if not bool(bfs.get("ok", false)):
		return []
	var cols := int(bfs.get("cols", 0))
	var rows := int(bfs.get("rows", 0))
	var dist: PackedInt32Array = bfs.get("dist", PackedInt32Array())
	var cells: PackedByteArray = grid.get("cells", PackedByteArray())
	var best_index := -1
	var best_steps := -1
	var best_distance := INF
	for iy in range(rows):
		for ix in range(cols):
			var index := iy * cols + ix
			if cells[index] != 1 or dist[index] < 0:
				continue
			var pos := cell_pos(grid, Vector2i(ix, iy))
			if not _feet_rect_intersects(pos, rect):
				continue
			var distance := pos.distance_to(rect.get_center())
			var steps := dist[index]
			if best_index < 0 or steps < best_steps or (steps == best_steps and distance < best_distance - 1e-9):
				best_index = index
				best_steps = steps
				best_distance = distance
	if best_index < 0:
		return []
	return _reconstruct(bfs, grid, best_index)

static func _feet_rect_intersects(pos: Vector2, rect: Rect2) -> bool:
	var left := pos.x - PLAYER_HALF_WIDTH
	var right := pos.x + PLAYER_HALF_WIDTH
	var top := pos.y - PLAYER_COLLIDER_HEIGHT
	var bottom := pos.y
	return left < rect.end.x - EDGE_EPS and right > rect.position.x + EDGE_EPS and top < rect.end.y - EDGE_EPS and bottom > rect.position.y + EDGE_EPS

## Детерминированный шаг движения к waypoint: возвращает MoveIntent для
## ExplorationService.step (фиксированный dt). При достижении waypoint
## (<= ARRIVE_EPS) переключает индекс на следующий.
static func move_intent_toward(from_pos: Vector2, waypoint: Vector2, dt: float = FIXED_DT) -> Vector2:
	var delta := waypoint - from_pos
	var distance := delta.length()
	if distance <= 1e-6:
		return Vector2.ZERO
	return delta / distance
