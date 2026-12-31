extends RefCounted
## Чистые правила адаптивной раскладки и safe area: только математика, без
## сцены и платформенных вызовов.
##
## Слой: Presentation. Используется `GameView` и покрывается тестами
## `tests/test_adaptive_ui.gd`; не зависит от игровой логики.

# Ширина логического viewport, начиная с которой используется широкая
# трёхколоночная раскладка; уже — компактная (одна панель + вкладки).
const WIDE_MIN_WIDTH := 1040.0

const COMPACT_MAX_MARGIN_H := 14
const WIDE_MARGIN_H := 24
const COMPACT_MARGIN_V := 10
const WIDE_MARGIN_V := 18

const WIDE_PARTY_MIN := 280
const WIDE_PARTY_MAX := 340
const WIDE_PARTY_RATIO := 0.25
const WIDE_CONTROLS_MIN := 232
const WIDE_CONTROLS_MAX := 280
const WIDE_CONTROLS_RATIO := 0.2

const COMPACT_TABS: Array[String] = ["party", "battle", "controls"]
const COMPACT_TAB_LABELS := {
	"party": "Отряд",
	"battle": "Бой",
	"controls": "Штаб",
}

## Режим раскладки для размера viewport: "wide" или "compact".
static func layout_mode_for(viewport_size: Vector2) -> String:
	if viewport_size.x <= 0.0 or viewport_size.y <= 0.0:
		return "wide"
	return "compact" if viewport_size.x < WIDE_MIN_WIDTH else "wide"

## Базовые отступы (dp) для режима раскладки.
static func base_margins_for(mode: String) -> Dictionary:
	if mode == "compact":
		return {"horizontal": COMPACT_MAX_MARGIN_H, "vertical": COMPACT_MARGIN_V}
	return {"horizontal": WIDE_MARGIN_H, "vertical": WIDE_MARGIN_V}

## Нужно ли учитывать вырезы экрана (safe area дисплея).
## Только на мобильных платформах в полноэкранном режиме: на десктопе
## безопасная область дисплея (панель задач/монитор) не относится к окну игры
## и не должна менять отступы.
static func safe_area_applicable(platform_name: String) -> bool:
	return platform_name == "Android" or platform_name == "iOS"

const MOBILE_SCALE_MAX := 4.0

## Множитель `Window.content_scale_factor` для мобильных платформ: приводит
## логическую единицу интерфейса к 1 dp (плотность экрана DPI / 160), чтобы
## touch-цель 48 px была ~48 dp, а компактная раскладка включалась по реальной
## ширине устройства в dp. `base_size` — базовый viewport из project.godot
## (stretch `canvas_items` + `expand`: масштаб = min(экран / база)).
## Возвращает 1.0 при невалидных данных или если масштабировать не нужно.
static func mobile_content_scale_factor(screen_size: Vector2i, base_size: Vector2, dpi: float) -> float:
	if screen_size.x <= 0 or screen_size.y <= 0 or base_size.x <= 0.0 or base_size.y <= 0.0:
		return 1.0
	if dpi <= 0.0:
		return 1.0
	var stretch_scale := minf(float(screen_size.x) / base_size.x, float(screen_size.y) / base_size.y)
	if stretch_scale <= 0.0:
		return 1.0
	var dp_scale := dpi / 160.0
	return clampf(dp_scale / stretch_scale, 1.0, MOBILE_SCALE_MAX)

## Ширины боковых колонок в широком режиме.
static func wide_column_widths(viewport_width: float) -> Dictionary:
	var party := int(round(clampf(viewport_width * WIDE_PARTY_RATIO, float(WIDE_PARTY_MIN), float(WIDE_PARTY_MAX))))
	var controls := int(round(clampf(viewport_width * WIDE_CONTROLS_RATIO, float(WIDE_CONTROLS_MIN), float(WIDE_CONTROLS_MAX))))
	return {"party": party, "controls": controls}

## Итоговые отступы safe area: базовые отступы, увеличенные на вырезы экрана
## (челка/скругления/системные панели), пропорционально масштабу окна.
## `safe_area` и `screen_rect` заданы в пикселях экрана; при отсутствии,
## невалидных значениях или абсурдно больших вырезах возвращаются базовые
## отступы (UI не сжимается до нуля).
static func resolve_insets(viewport_size: Vector2, margins: Dictionary, safe_area: Rect2i = Rect2i(), screen_rect: Rect2i = Rect2i()) -> Dictionary:
	var base_h := int(margins.get("horizontal", 0))
	var base_v := int(margins.get("vertical", 0))
	var fallback := {"left": base_h, "right": base_h, "top": base_v, "bottom": base_v}
	if viewport_size.x <= 0.0 or viewport_size.y <= 0.0:
		return fallback
	if safe_area.size.x <= 0 or safe_area.size.y <= 0 or screen_rect.size.x <= 0 or screen_rect.size.y <= 0:
		return fallback
	var screen_left := float(screen_rect.position.x)
	var screen_top := float(screen_rect.position.y)
	var screen_right := screen_left + float(screen_rect.size.x)
	var screen_bottom := screen_top + float(screen_rect.size.y)
	var safe_left := float(safe_area.position.x)
	var safe_top := float(safe_area.position.y)
	var safe_right := safe_left + float(safe_area.size.x)
	var safe_bottom := safe_top + float(safe_area.size.y)
	var left_px := safe_left - screen_left
	var top_px := safe_top - screen_top
	var right_px := screen_right - safe_right
	var bottom_px := screen_bottom - safe_bottom
	# Safe area вне экрана или не пересекает его — доверяем базовым отступам.
	if left_px < 0.0 or top_px < 0.0 or right_px < 0.0 or bottom_px < 0.0:
		return fallback
	var scale_x := viewport_size.x / float(screen_rect.size.x)
	var scale_y := viewport_size.y / float(screen_rect.size.y)
	var left := maxi(base_h, int(round(left_px * scale_x)))
	var right := maxi(base_h, int(round(right_px * scale_x)))
	var top := maxi(base_v, int(round(top_px * scale_y)))
	var bottom := maxi(base_v, int(round(bottom_px * scale_y)))
	# Вырезы не должны занимать больше 60% окна по любой оси.
	if float(left + right) >= viewport_size.x * 0.6 or float(top + bottom) >= viewport_size.y * 0.6:
		return fallback
	return {"left": left, "right": right, "top": top, "bottom": bottom}
