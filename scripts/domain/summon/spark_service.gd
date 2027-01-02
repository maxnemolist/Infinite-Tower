extends RefCounted
## SparkService — доменные правила «искр развития» персонажей (этап N3a).
## Чистая логика без UI/файлов/RNG/времени.
##
## Искры — личный ресурс персонажа (id героя или авторского гражданина):
## повторный выпад в едином призыве не создаёт второй экземпляр, а начисляет
## искры по редкости (`sparks_by_rarity`, data/zov_economy.json). Хранение:
## словарь `{character_id: count}` (v3-секция `zov.sparks`). Лимиты: id —
## slug [a-z0-9_]+ до 64 символов, значение 0..MAX_SPARKS, не более MAX_KEYS
## ключей. Входные словари не мутируются.

const MAX_SPARKS := 1000000
const MAX_KEYS := 512
const MAX_ID_LENGTH := 64

func default_state() -> Dictionary:
	return {}

## Мягкая нормализация (загрузка/защита от неполных данных): некорректные
## записи отбрасываются, значения ограничиваются лимитом.
func normalize_state(raw: Variant) -> Dictionary:
	var result := {}
	if typeof(raw) != TYPE_DICTIONARY:
		return result
	for raw_key in (raw as Dictionary).keys():
		if typeof(raw_key) != TYPE_STRING:
			continue
		var character_id := String(raw_key).strip_edges()
		if not _is_valid_id(character_id):
			continue
		var value: Variant = (raw as Dictionary)[raw_key]
		if not _is_nonneg_int32(value):
			continue
		var count := clampi(int(value), 0, MAX_SPARKS)
		if count <= 0:
			continue
		if result.size() >= MAX_KEYS:
			break
		if not result.has(character_id):
			result[character_id] = count
	return result

## Строгая проверка структуры (для сохранений/тестов):
## {ok, error, sparks} — ошибка на первом некорректном поле.
func validate_state(raw: Variant) -> Dictionary:
	if typeof(raw) != TYPE_DICTIONARY:
		return {"ok": false, "error": "искры: ожидается объект", "sparks": {}}
	var source: Dictionary = raw
	if source.size() > MAX_KEYS:
		return {"ok": false, "error": "искры: слишком много записей (максимум %d)" % MAX_KEYS, "sparks": {}}
	var result := {}
	for raw_key in source.keys():
		if typeof(raw_key) != TYPE_STRING:
			return {"ok": false, "error": "искры: ключ должен быть строкой", "sparks": {}}
		var character_id := String(raw_key).strip_edges()
		if not _is_valid_id(character_id):
			return {"ok": false, "error": "искры: некорректный id персонажа '%s'" % String(raw_key), "sparks": {}}
		var value: Variant = source[raw_key]
		if not _is_nonneg_int32(value):
			return {"ok": false, "error": "искры.%s: ожидается неотрицательное целое" % character_id, "sparks": {}}
		var count := int(value)
		if count > MAX_SPARKS:
			return {"ok": false, "error": "искры.%s: значение больше %d" % [character_id, MAX_SPARKS], "sparks": {}}
		if result.has(character_id):
			return {"ok": false, "error": "искры: дублирующийся id после нормализации: %s" % character_id, "sparks": {}}
		if count > 0:
			result[character_id] = count
	return {"ok": true, "error": "", "sparks": result}

func get_count(sparks: Variant, character_id: String) -> int:
	var source := normalize_state(sparks)
	var id := character_id.strip_edges()
	if id.is_empty():
		return 0
	return int(source.get(id, 0))

## Начисляет искры персонажу. Возвращает {ok, error, sparks, count, added}.
func add(sparks: Variant, character_id: String, amount: Variant) -> Dictionary:
	var id := character_id.strip_edges()
	var current := normalize_state(sparks)
	if not _is_valid_id(id):
		return {"ok": false, "error": "некорректный id персонажа", "sparks": current, "count": 0, "added": 0}
	if not _is_nonneg_int32(amount) or int(amount) <= 0:
		return {"ok": false, "error": "количество искр должно быть положительным целым", "sparks": current, "count": int(current.get(id, 0)), "added": 0}
	var before := int(current.get(id, 0))
	if not current.has(id) and current.size() >= MAX_KEYS:
		return {"ok": false, "error": "слишком много персонажей с искрами", "sparks": current, "count": before, "added": 0}
	var after := before + int(amount)
	if after > MAX_SPARKS:
		return {"ok": false, "error": "лимит искр персонажа превышен", "sparks": current, "count": before, "added": 0}
	current[id] = after
	return {"ok": true, "error": "", "sparks": current, "count": after, "added": int(amount)}

## Списывает искры персонажа (вложение). Возвращает {ok, error, sparks, count}.
func spend(sparks: Variant, character_id: String, amount: Variant) -> Dictionary:
	var id := character_id.strip_edges()
	var current := normalize_state(sparks)
	if not _is_valid_id(id):
		return {"ok": false, "error": "некорректный id персонажа", "sparks": current, "count": 0}
	if not _is_nonneg_int32(amount) or int(amount) <= 0:
		return {"ok": false, "error": "количество искр должно быть положительным целым", "sparks": current, "count": int(current.get(id, 0))}
	var before := int(current.get(id, 0))
	if before < int(amount):
		return {"ok": false, "error": "недостаточно искр", "sparks": current, "count": before}
	var after := before - int(amount)
	if after <= 0:
		current.erase(id)
	else:
		current[id] = after
	return {"ok": true, "error": "", "sparks": current, "count": after}

func _is_valid_id(value: String) -> bool:
	if value.is_empty() or value.length() > MAX_ID_LENGTH:
		return false
	for index in range(value.length()):
		var code := value.unicode_at(index)
		var is_lower := code >= 97 and code <= 122
		var is_digit := code >= 48 and code <= 57
		if not (is_lower or is_digit or code == 95):
			return false
	return true

func _is_nonneg_int32(value: Variant) -> bool:
	if typeof(value) == TYPE_INT:
		return int(value) >= 0 and int(value) <= 2147483647
	if typeof(value) == TYPE_FLOAT:
		var number := float(value)
		return is_finite(number) and number == floor(number) and number >= 0.0 and number <= 2147483647.0
	return false
