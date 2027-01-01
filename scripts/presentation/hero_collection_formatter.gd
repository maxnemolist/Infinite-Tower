extends RefCounted

## Форматтер коллекции героев и смены состава отряда (presentation, TD-45):
## сводка панели коллекции, строки журнала о переводе героя и подписи причин
## отказа. Только чтение переданных данных; защищён от неполных/некорректных
## словарей. Не содержит игровых правил и не обращается к сессии/файлам.

const LOCATION_PARTY := "party"
const LOCATION_RESERVE := "reserve"

const FAILURE_LABELS := {
	"invalid_hero_id": "не указан герой",
	"reserve_hero_not_found": "герой не найден в резерве",
	"party_hero_not_found": "герой не найден в отряде",
	"party_full": "отряд заполнен (не больше 4 героев)",
	"party_too_small": "в отряде должен остаться хотя бы один герой",
	"reserve_full": "резерв заполнен (не больше 21 героя)",
	"hero_already_in_party": "герой уже в отряде",
	"hero_already_in_reserve": "герой уже в резерве",
	"duplicate_hero_id": "обнаружены дублирующиеся id героев",
	"same_hero": "нельзя заменить героя им же",
	"guild_locked": "сначала пройдите сольные этажи"
}

# Сводка коллекции: `В отряде: P / L   •   В резерве: R / L   •   Всего героев: N`.
# Пустая коллекция — отдельное сообщение.
# Этап N2: лимиты по умолчанию — 4 активных героя и 21 резерв (5-геройный
# старый сейв переносит 5-го героя в резерв; см. SaveManager.MAX_PARTY_SIZE).
func format_panel(entries: Array, party_limit: int = 4, reserve_limit: int = 21) -> String:
	var party_count := 0
	var reserve_count := 0
	for raw_entry in entries:
		if typeof(raw_entry) != TYPE_DICTIONARY:
			continue
		var entry: Dictionary = raw_entry
		var location := _trimmed_text(entry.get("location", ""))
		var raw_in_party: Variant = entry.get("in_party", null)
		var in_party := bool(raw_in_party) if typeof(raw_in_party) == TYPE_BOOL else location == LOCATION_PARTY
		if in_party:
			party_count += 1
		elif location == LOCATION_RESERVE:
			reserve_count += 1
	var total := party_count + reserve_count
	if total == 0:
		return "Коллекция пуста: героев пока нет."
	return "В отряде: %d / %d   •   В резерве: %d / %d   •   Всего героев: %d" % [
		party_count,
		maxi(0, party_limit),
		reserve_count,
		maxi(0, reserve_limit),
		total
	]

# Строка журнала о смене состава по успешному результату GameSession
# (`promote`/`demote`/`swap`); пустая строка для отказа (`ok != true`),
# неизвестного действия или некорректных данных.
func format_roster_change(result: Dictionary) -> String:
	if not (typeof(result.get("ok", null)) == TYPE_BOOL and bool(result.get("ok", false))):
		return ""
	var action := _trimmed_text(result.get("action", ""))
	var hero_name := _display_name(result.get("hero_name", ""), result.get("hero_id", ""))
	var party_slot := maxi(1, _int_field(result, "party_index", -1) + 1)
	var reserve_slot := maxi(1, _int_field(result, "reserve_index", -1) + 1)
	match action:
		"promote":
			return "Герой «%s»: резерв → отряд (место %d)." % [hero_name, party_slot]
		"demote":
			return "Герой «%s»: отряд → резерв (в резерве %d)." % [hero_name, reserve_slot]
		"swap":
			var other_name := _display_name(result.get("party_hero_name", ""), result.get("party_hero_id", ""))
			return "Герой «%s»: резерв → отряд (место %d); «%s»: отряд → резерв (в резерве %d)." % [
				hero_name,
				party_slot,
				other_name,
				reserve_slot
			]
	return ""

func failure_label(reason: String) -> String:
	return String(FAILURE_LABELS.get(reason, reason))

func _display_name(raw_name: Variant, raw_fallback: Variant) -> String:
	var hero_name := _trimmed_text(raw_name)
	if hero_name.is_empty():
		hero_name = _trimmed_text(raw_fallback)
	if hero_name.is_empty():
		hero_name = "Герой"
	return hero_name

func _trimmed_text(value: Variant) -> String:
	if typeof(value) == TYPE_STRING:
		return String(value).strip_edges()
	return ""

func _int_field(source: Dictionary, key: String, fallback: int) -> int:
	var value: Variant = source.get(key, null)
	if typeof(value) == TYPE_INT:
		return int(value)
	if typeof(value) == TYPE_FLOAT and is_finite(float(value)):
		return int(value)
	return fallback
