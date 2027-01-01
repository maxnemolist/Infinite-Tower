extends RefCounted
## PixelScale — чистые правила пиксельного каркаса мира (этап 2A):
## внутреннее разрешение мира 640×360, целочисленное масштабирование с
## letterbox (без «мыла»), выравнивание по целым пикселям.
## Слой: Presentation (только математика; тесты — tests/test_pixel_pipeline.gd).

const WORLD_WIDTH := 640
const WORLD_HEIGHT := 360
const WORLD_SIZE := Vector2(640.0, 360.0)
const TILE_SIZE := 16
const WORLD_TILE_COLUMNS := 40
const WORLD_TILE_ROWS := 22

## Раскладка вывода мира в доступной области (логические px UI):
## scale = целое (1, 2, 3...), при области меньше 640×360 — дробное уменьшение,
## чтобы мир оставался виден целиком; draw_size/offset выровнены по целым пикселям.
static func compute_layout(available_size: Vector2, world_size: Vector2 = WORLD_SIZE) -> Dictionary:
	var usable_w := floorf(maxf(1.0, available_size.x))
	var usable_h := floorf(maxf(1.0, available_size.y))
	var world_w := world_size.x if world_size.x > 0.0 else WORLD_SIZE.x
	var world_h := world_size.y if world_size.y > 0.0 else WORLD_SIZE.y
	var integer_scale := int(floorf(minf(usable_w / world_w, usable_h / world_h)))
	var scale := float(integer_scale)
	if scale < 1.0:
		scale = minf(usable_w / world_w, usable_h / world_h)
		integer_scale = 0
	var draw_w := floorf(world_w * scale)
	var draw_h := floorf(world_h * scale)
	var offset_x := floorf((usable_w - draw_w) * 0.5)
	var offset_y := floorf((usable_h - draw_h) * 0.5)
	return {
		"world_size": Vector2(world_w, world_h),
		"scale": scale,
		"integer_scale": integer_scale,
		"draw_size": Vector2(draw_w, draw_h),
		"offset": Vector2(offset_x, offset_y),
		"integer_scaled": integer_scale >= 1,
	}

## Полная раскладка вывода мира для пары (логический размер UI, физический размер окна):
## физический rect мира (целочисленный масштаб + letterbox) переводится в логические
## единицы UI точным делением на factor = physical / logical (без независимого округления,
## чтобы физический размер оставался ровно 640×scale × 360×scale).
static func compute_window_layout(logical_size: Vector2, physical_size: Vector2) -> Dictionary:
	var logical := logical_size
	if logical.x <= 1.0 or logical.y <= 1.0:
		logical = WORLD_SIZE
	var physical := physical_size
	if physical.x <= 1.0 or physical.y <= 1.0:
		physical = logical
	var physical_layout := compute_layout(physical)
	var factor := Vector2(physical.x / logical.x, physical.y / logical.y)
	var offset: Vector2 = physical_layout.get("offset", Vector2.ZERO) as Vector2
	var draw_size: Vector2 = physical_layout.get("draw_size", physical) as Vector2
	var logical_rect := Rect2(offset.x / factor.x, offset.y / factor.y, draw_size.x / factor.x, draw_size.y / factor.y)
	return {
		"physical_layout": physical_layout,
		"logical_rect": logical_rect,
		"factor": factor,
		"scale": float(physical_layout.get("scale", 1.0)),
		"integer_scale": int(physical_layout.get("integer_scale", 0)),
		"integer_scaled": bool(physical_layout.get("integer_scaled", false)),
	}

## Мировой пиксель → целочисленный экранный (снэп для отладки/тестов).
static func snap_to_world_pixel(world_position: Vector2) -> Vector2:
	return Vector2(roundf(world_position.x), roundf(world_position.y))
