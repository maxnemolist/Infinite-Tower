extends Node2D
## ActorBubbleLayer — слой всплывающих реплик над актёрами мира (этап 7a).
## Слой Presentation: рисует пузырьки в координатах мира (640×360, nearest),
## узлы не создаёт; данные приходят готовыми от WorldScene
## (`{key, header, text, rect, remaining, ttl}`).

const BUBBLE_MAX_TEXT_LENGTH := 120
const COLOR_BG := Color(0.04, 0.07, 0.12, 0.92)
const COLOR_BORDER := Color(0.62, 0.78, 0.95, 0.85)
const COLOR_HEADER := Color(0.95, 0.80, 0.50)
const COLOR_TEXT := Color(0.90, 0.94, 1.0)
const FADE_TIME := 0.7

var bubbles: Array = []
var font: Font = null

func _init() -> void:
	z_index = 30
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	font = ThemeDB.fallback_font

func set_bubbles(list: Array) -> void:
	bubbles = list
	queue_redraw()

func bubble_count() -> int:
	return bubbles.size()

func _draw() -> void:
	if bubbles.is_empty() or font == null:
		return
	for raw in bubbles:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var bubble: Dictionary = raw
		var box: Rect2 = bubble.get("rect", Rect2()) as Rect2
		if box.size.x <= 0.0 or box.size.y <= 0.0:
			continue
		var alpha := 1.0
		var remaining := float(bubble.get("remaining", 0.0))
		if remaining < FADE_TIME:
			alpha = clampf(remaining / FADE_TIME, 0.0, 1.0)
		if alpha <= 0.01:
			continue
		draw_rect(Rect2(box.position + Vector2(1.0, 1.0), box.size), Color(0.0, 0.0, 0.0, 0.4 * alpha), true)
		draw_rect(box, Color(COLOR_BG.r, COLOR_BG.g, COLOR_BG.b, COLOR_BG.a * alpha), true)
		draw_rect(box, Color(COLOR_BORDER.r, COLOR_BORDER.g, COLOR_BORDER.b, COLOR_BORDER.a * alpha), false, 1.0)
		# Заголовок в две строки: имя; профессия/класс · настроение (не обрезается).
		var header := String(bubble.get("header", ""))
		var header_parts := header.split(" · ", true)
		var header_line1 := String(header_parts[0]) if header_parts.size() > 0 else header
		var header_line2 := ""
		if header_parts.size() > 1:
			header_line2 = " · ".join(header_parts.slice(1))
		draw_string(font, box.position + Vector2(3.0, 9.0), header_line1.substr(0, 28), HORIZONTAL_ALIGNMENT_LEFT, box.size.x - 6.0, 7, Color(COLOR_HEADER.r, COLOR_HEADER.g, COLOR_HEADER.b, alpha))
		if not header_line2.is_empty():
			draw_string(font, box.position + Vector2(3.0, 17.0), header_line2.substr(0, 34), HORIZONTAL_ALIGNMENT_LEFT, box.size.x - 6.0, 6, Color(COLOR_HEADER.r, COLOR_HEADER.g, COLOR_HEADER.b, 0.82 * alpha))
		var text := String(bubble.get("text", "")).substr(0, BUBBLE_MAX_TEXT_LENGTH)
		draw_multiline_string(font, box.position + Vector2(3.0, 27.0), text, HORIZONTAL_ALIGNMENT_LEFT, box.size.x - 6.0, 7, 3, Color(COLOR_TEXT.r, COLOR_TEXT.g, COLOR_TEXT.b, alpha))
