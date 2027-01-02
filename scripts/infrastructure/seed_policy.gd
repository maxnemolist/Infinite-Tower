extends RefCounted
## Детерминированная seed-политика (этап 1, директива V2 §4.4; docs/ARCHITECTURE.md §4, §6).
## Никакого `randomize()` по умолчанию: все производные seed считаются из `world_seed`
## и стабильных ключей (FNV-1a 32-bit mix), поэтому одинаковое состояние даёт
## одинаковый результат в бою/призыве/генерации, а разные seed — разные.
## Энтропия (время/`randi`) допускается только в одном месте — при явном создании
## новой игры (`new_game_seed`), до сохранения в `starter_seed`.

const DEFAULT_WORLD_SEED := 20260101
const DEFAULT_BATTLE_SEED := 424243

## Приводит seed к положительному int32 (1..2147483647); 0/отрицательные/переполнение
## нормализуются детерминированно (никогда не включают `randomize()`).
static func normalize_seed(value: int) -> int:
	var normalized := value & 0x7fffffff
	return normalized if normalized != 0 else 1

## FNV-1a 32-bit смешивание базового seed со строковым ключом.
static func mix_int(base: int, key: String) -> int:
	var text := "%d|%s" % [normalize_seed(base), key]
	var hash := 2166136261
	for byte in text.to_utf8_buffer():
		hash = hash ^ int(byte)
		hash = (hash * 16777619) & 0xffffffff
	var result := hash & 0x7fffffff
	return result if result != 0 else 1

## Производный seed: `base_seed` + стабильный ключ + необязательный счётчик.
static func derive_seed(base_seed: int, key: String, counter: int = 0) -> int:
	return mix_int(normalize_seed(base_seed), "%s|%d" % [key, counter])

## `world_seed` из сохранённого `starter_seed` (схема v2 хранит только starter_seed;
## пустой/legacy starter_seed = 0 даёт детерминированный DEFAULT_WORLD_SEED).
static func world_seed_from_starter(starter_seed: int) -> int:
	if starter_seed <= 0:
		return DEFAULT_WORLD_SEED
	return mix_int(starter_seed, "world")

## Этап N3b: детерминированный seed забега этажа (world_seed + этаж + номер
## забега). Идентифицирует автоотчёт/забег; seed встреч по-прежнему выводится
## encounter_seed_for(world_seed, encounter_ref, salt, attempt) — одинаковые
## world_seed/состояние/попытка дают одинаковый бой и отчёт.
static func floor_run_seed_for(world_seed_value: int, floor_id: String, run_id: int) -> int:
	return derive_seed(world_seed_value, "floor_run|%s" % floor_id.strip_edges(), maxi(1, run_id))

## Детерминированный seed боя: world_seed + этаж + день гильдии (стабильные ключи).
static func battle_seed_for(world_seed: int, floor_number: int, guild_time: int = 0) -> int:
	return derive_seed(world_seed, "battle|floor=%d|day=%d" % [maxi(1, floor_number), maxi(0, guild_time)])

## Детерминированный seed встречи из мира (этап 4): world_seed + ссылка встречи +
## соль контента (`seed_salt`) + номер попытки (1 — первая попытка). Повтор после
## поражения увеличивает attempt и меняет последовательность RNG; при фиксированных
## world_seed/состоянии/attempt результат воспроизводим.
static func encounter_seed_for(world_seed_value: int, encounter_ref: String, seed_salt: String = "", attempt: int = 1) -> int:
	var normalized_ref := encounter_ref.strip_edges()
	var normalized_salt := seed_salt.strip_edges()
	if normalized_salt.is_empty():
		normalized_salt = normalized_ref.get_file()
	return derive_seed(world_seed_value, "encounter|%s|%s" % [normalized_ref, normalized_salt], maxi(1, attempt))

## Детерминированный seed призыва (когда явный seed не задан): world_seed + баннер +
## число уже совершённых призывов + день гильдии.
static func gacha_seed_for(world_seed: int, banner_id: String, total_pulls: int, guild_time: int = 0) -> int:
	return derive_seed(world_seed, "gacha|%s|pulls=%d|day=%d" % [banner_id, maxi(0, total_pulls), maxi(0, guild_time)])

## Детерминированный индекс героя в настраиваемом стартовом пуле авторских героев
## (этап H1; docs/AUTHORED_HEROES.md). Один и тот же seed и размер пула всегда дают
## один индекс; для пула из 1 героя индекс всегда 0; для пула ≥ 2 разные seed
## могут давать разные индексы (достижимость обоих проверяется тестами, при
## большом пуле возможны коллизии mod N). Случайность — только в seed новой игры.
static func starter_pool_index(seed_value: int, pool_size: int) -> int:
	if pool_size <= 1:
		return 0
	var mixed := mix_int(normalize_seed(seed_value), "starter_pool|size=%d" % pool_size)
	return mixed % pool_size

## Явное создание seed новой игры: единственное место, где допускается энтропия
## (вызывается один раз при новой игре, результат сохраняется в `starter_seed`).
static func new_game_entropy_seed(ticks_usec: int, first_rand: int, second_rand: int) -> int:
	var mixed := ticks_usec ^ (first_rand << 1) ^ absi(second_rand)
	return normalize_seed(mixed)
