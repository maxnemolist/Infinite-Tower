# Save System v3 (этап 3 директивы V2)

**Статус:** выполнен (этап 49 / ITDS-105, ветка игры `feature/v2-stage3-saves-v3` от `feature/v2-stage2b-floor-001`, PR #60 открыт, в `main` не слит).
**Контракт:** `docs/ARCHITECTURE.md` §3.7, `docs/CONTENT_ARCHITECTURE.md` §7.4, `docs/WORLD_EXPLORATION.md` §8.
**Код:** `scripts/infrastructure/save_migrations.gd` (`LATEST_SCHEMA_VERSION = 3`), `scripts/core/save_manager.gd` (валидация/запись/бэкап; остаётся в `core`, перенос в `infrastructure` отложен — TD-61), `scripts/application/save_applier.gd` (снапшот/применение), `scripts/application/game_session.gd` (состояние сессии и мира), `scripts/domain/exploration/exploration_service.gd` (`restore_persisted_state`), `scripts/core/game.gd` (синхронизация мира/автосохранения/продолжение).

## 1. Корневая схема v3

Корень — JSON-объект; `version = 1`, `schema_version = 3`. Метаданные и 12 полей v2 сохранены с прежними именами/типами/семантикой; добавлены 6 аддитивных полей. Неизвестные корневые поля отклоняются (строгий whitelist).

| Поле | Тип | Правила |
|---|---|---|
| `version` | int | `1` |
| `schema_version` | int | `3`; `> 3` → `LOAD_UNSUPPORTED_VERSION` (архив + сообщение) |
| `profile_id`, `client_id`, `operation_id`, `updated_at` | string | непустые (trim) |
| `revision`, `base_revision` | int | `>= 0` |
| `heroes` | array | 1..5 героев (прежняя валидация v2, включая `life`/`rpg`/опциональные authored-поля) |
| `reserve` | array | ≤ 20 героев (id уникальны среди отряда/резерва) |
| `gacha` | object | `total_pulls >= 0`, `banners` ≤ 64, `duplicates` ≤ 256 (как в v2) |
| `missions` | object | `progress` (`id → int>=0`, ≤ 256), `claimed` (`id → true`, ≤ 256) |
| `hub` | object | `visited` (`id → true`, ≤ 64), `last_location` (≤ 64) |
| `residents` | array | ≤ 30 (валидация `CivilianService.validate_resident_record`) |
| `civilian` | object | `assignments` ≤ 256 |
| `floor` | int | `>= 1` |
| `gold` | int | `>= 0`, int32 |
| `guild_time` | int | `>= 0`, int32 |
| `starter_seed` | int | `>= 0`, int32 |
| `solo_start` | bool | — |
| `content_version` | string | непустая после trim, ≤ 32; на диск пишется текущей версией `ContentRegistry.content_version()` (fallback `"0.0.0"` без контента); после миграции 2→3 — `"0.0.0"` до следующего сохранения |
| `world_seed` | int | `1..int32max`; при миграции 2→3 выводится детерминированно `SeedPolicy.world_seed_from_starter(starter_seed)` (как неявно работал v2) |
| `exploration` | object | см. §2; обязателен в v3 (миграция добавляет дефолт) |
| `narrative` | object | см. §3 |
| `npcs` | object | см. §4 |
| `presentation` | object | см. §5 |

Поля `exploration`/`narrative`/`npcs`/`presentation` пишутся даже при пустых значениях (чтобы не расширять схему «тихо» повторно). Секция `roster`/`hero_sparks` **не добавлена**: предложение `docs/AUTHORED_HEROES.md` §9 ожидает решения владельца; схема самовольно не расширяется.

## 2. `exploration` (состояние мира/исследования)

Все 15 ключей нормализуются и присутствуют в загруженном payload; отсутствующие ключи во входе получают дефолт, неизвестные ключи внутри `exploration` отклоняются. Неизвестные **id контента** (структурно корректные ссылки) не удаляются — см. §7.

| Поле | Дефолт | Правила |
|---|---|---|
| `location_ref` | `"floors/camp_foothold"` | `""` или `floors/<slug>` (slug `[a-z0-9_]`, ≤ 64, ссылка ≤ 160) |
| `room_ref` | `""` | `""` или `floors/<floor>/rooms/<room>`; если не пусто — должен относиться к `location_ref` (`<location_ref>/rooms/...`) |
| `position` | `{"x":0.0,"y":0.0}` | объект ровно с `x`,`y` (числа, finite, `|value| <= 1e6`), нормализуются в float |
| `facing` | `"down"` | `down`/`up`/`left`/`right` |
| `leader_hero_id` | `""` | строка ≤ 64 (id героя; на сохранении — ведущий герой отряда) |
| `visited_locations` | `[]` | ≤ 64 уникальных `floors/<id>` |
| `rooms` | `{}` | ≤ 512; ключ `floors/<floor>/rooms/<room>`; значение `{visited: bool, cleared: bool}` (дефолты false), других полей нет |
| `objects` | `{}` | ≤ 1024; ключ `floors/<floor>/objects/<persistence_id>`; значение `{state: string≤32, interactions: int>=0, consumed: bool}` (дефолты `""`, `0`, `false`; `consumed` — резерв под этап 4, геймплеем пока не выставляется) |
| `encounters_done` | `[]` | ≤ 256 уникальных `floors/<floor>/encounters/<id>` — очищенные встречи (журнал) |
| `flags` | `{}` | ≤ 512; ключ — непустая строка ≤ 64, значение строго `true` (мировые флаги, общие для локаций) |
| `discovered` | `{}` | ≤ 512; ключ `floors/<floor>/rooms/<room>` → `true` |
| `triggers` | `{}` | ≤ 512; ключ `floors/<floor>/triggers/<trigger_id>` → `true` (одноразовые триггеры) |
| `encounters` | `{}` | ≤ 256; ключ `floors/<floor>/encounters/<id>`; значение `{triggered: bool, cleared: bool, trigger_ref: string≤160[, attempts: int 0..1000000]}` (`attempts` — аддитивное поле этапа 4: счётчик попыток встречи, пишется при > 0; при отсутствии/0 не выводится, старые v3-сейвы валидны) |
| `reward_claims` | `{}` | ≤ 512; ключ `floors/<floor>/rewards/<id>` → `true` (полученные награды/сундуки) |
| `world_items` | `{}` | ≤ 256; ключ `id` (`[a-z0-9_]` ≤ 64); значение `{id, name (≤128), category (≤32), quantity (int>=1)}`, `id` совпадает с ключом |

Канонические ключи соответствуют `persistence_id` контента (`floors/<floor_id>/objects/<object_id>`, `.../npcs/<npc_id>`); объекты/комнаты/встречи/триггеры/награды разных локаций хранятся в общих картах с префиксом `floors/<floor_id>/...`. Это позволяет продолжать с любой локации и сохранять состояние посещённых этажей.

## 3. `narrative` (структурно, этап 8)

`{ "flags": {flag→true, ≤512}, "seen": [string≤128, ≤512, уникальные], "codex": [string≤128, ≤512, уникальные], "arc": string≤64 (дефолт ""), "hero_beats": {hero_id(slug)→[string≤128, ≤64, уникальные], ≤64 героев} }`. Дефолты пустые (`flags {}`, `seen []`, `codex []`, `arc ""`, `hero_beats {}`), валидатор строгий. Narrative-контент и запись в секцию — этап 8; секция уже в схеме v3.

## 4. `npcs` (состояние NPC мира)

`{ "<persistence_id>": { "met": bool, "talk_count": int>=0 } }`, ≤ 512 записей, ключ `floors/<floor>/npcs/<npc_id>`, неизвестные поля отклоняются. При взаимодействии с NPC (напр. Бранн, смотритель у Врат) `GameSession.capture_exploration` переносит `met = true` и `talk_count = max(предыдущий, число взаимодействий)`; при загрузке счётчик восстанавливается в `ExplorationService` (повторные реплики `repeat_lines` работают корректно). NPC в `exploration.objects` не дублируются — их состояние живёт в `npcs`.

## 5. `presentation` (презентация/настройки)

`{ "visual_costumes": {hero_id(slug)→costume_id(slug), ≤128}, "locale": string (1..16, `[A-Za-z_-]`, дефолт "ru"), "settings": {key(string≤64)→bool|int|float|string≤128, ≤64} }`. Дефолты пустые/`"ru"`; костюмы не меняют личность/память/отношения. Использование в UI (переключение костюмов/настроек) — последующие этапы; секция сохраняется и валидируется уже сейчас.

## 6. Пример JSON (сокращённо)

```json
{
  "version": 1,
  "schema_version": 3,
  "profile_id": "local-profile",
  "revision": 5,
  "base_revision": 4,
  "client_id": "local-client",
  "operation_id": "op-...",
  "updated_at": "2027-01-01 12:00:00",
  "heroes": [ { "id": "magnus", "name": "Магнус", "...": "..." } ],
  "reserve": [],
  "gacha": { "total_pulls": 0, "banners": {}, "duplicates": {} },
  "missions": { "progress": {}, "claimed": {} },
  "hub": { "visited": {}, "last_location": "" },
  "residents": [],
  "civilian": { "assignments": {} },
  "floor": 1,
  "gold": 170,
  "guild_time": 0,
  "starter_seed": 424242,
  "solo_start": true,
  "content_version": "0.5.0",
  "world_seed": 987654321,
  "exploration": {
    "location_ref": "floors/floor_001",
    "room_ref": "floors/floor_001/rooms/room_ruined_corridors",
    "position": { "x": 272.0, "y": 150.0 },
    "facing": "up",
    "leader_hero_id": "magnus",
    "visited_locations": ["floors/camp_foothold", "floors/floor_001"],
    "rooms": {
      "floors/floor_001/rooms/room_ruined_corridors": { "visited": true, "cleared": false },
      "floors/floor_001/rooms/room_training_hall": { "visited": true, "cleared": false }
    },
    "objects": {
      "floors/floor_001/objects/object_chest_corridors": { "state": "used", "interactions": 1, "consumed": false },
      "floors/floor_001/objects/object_gear_alpha": { "state": "used", "interactions": 1, "consumed": false }
    },
    "encounters_done": ["floors/floor_001/encounters/encounter_training_hall"],
    "flags": { "gear_alpha_on": true, "bridge_extended": true, "opened_chest_corridors": true },
    "discovered": { "floors/floor_001/rooms/room_ruined_corridors": true },
    "triggers": { "floors/floor_001/triggers/trigger_trap_training": true },
    "encounters": {
      "floors/floor_001/encounters/encounter_training_hall": { "triggered": true, "cleared": true, "trigger_ref": "trigger_training_encounter" }
    },
    "reward_claims": {
      "floors/floor_001/rewards/reward_corridors_chest": true,
      "floors/floor_001/rewards/reward_training_chest": true
    },
    "world_items": {
      "blue_crystal": { "id": "blue_crystal", "name": "Синий кристалл", "category": "crystal", "quantity": 1 }
    }
  },
  "narrative": { "flags": {}, "seen": [], "codex": [], "arc": "", "hero_beats": {} },
  "npcs": {
    "floors/camp_foothold/npcs/npc_gatekeeper": { "met": true, "talk_count": 1 }
  },
  "presentation": { "visual_costumes": {}, "locale": "ru", "settings": {} }
}
```

## 7. Миграции и совместимость

- `SaveMigrations.LATEST_SCHEMA_VERSION = 3`; `migrate(raw)` работает на глубокой копии (вход не мутируется), возвращает `{ok, error, error_code, schema_version, found_schema_version, migrated_from, steps[], root}`.
- Цепочка `0→1→2→3`: `steps = ["0->1","1->2","2->3"]`; `schema_version 1→2→3` — `["1->2","2->3"]`; `2→3` — `["2->3"]`.
- Шаг `2→3` **не изменяет существующие поля** и добавляет только отсутствующие: `content_version = "0.0.0"`, `world_seed = SeedPolicy.world_seed_from_starter(starter_seed)` (детерминированно, как неявный world_seed v2), `exploration`/`narrative`/`npcs`/`presentation` — дефолты. Если в v2-файле поле уже присутствует, оно сохраняется.
- Повторная миграция идемпотентна: v3-файл проходит без шагов (`steps []`), корень не меняется; повторная миграция одного v2 даёт тот же результат.
- v2-файл после `load (миграция) → save → load` идентичен по всем прежним данным (12 корневых полей, герои/резерв/жители/гача/миссии/хаб/гражданские/прогресс, включая `life`/`rpg`); меняется только `schema_version` (2→3) и добавляются секции v3 (проверено `tests/test_save_v3_migration.gd`, эталон `tests/fixtures/save/v2_state_reference.json`).
- `SaveManager` валидирует v3 строго: типы, диапазоны, лимиты, whitelist корня и вложенных полей; `SaveApplier.build_snapshot` формирует 18 полей (12 v2 + 6 v3), `apply_loaded` возвращает `content_version`, `world_seed`, `exploration_state`, `narrative_state`, `npcs_state`, `presentation_state` (для старых in-memory репозиториев без v3-секций — дефолты). `ContentRegistry.load_manifest` ограничивает `content_version` 32 символами (согласовано с полем сейва v3); `narrative.hero_beats`/`presentation.visual_costumes` используют slug-id героев `[a-z0-9_]` (текущие id `magnus`, `h001..h005`, `g101..`, `hero_<hex>` соответствуют). `ContentRegistry.load_manifest` ограничивает `content_version` 32 символами, чтобы манифест не блокировал сохранение v3; `content_version` в `narrative`/`presentation` использует slug-id героев `[a-z0-9_]` (текущие id `magnus`, `h001..h005`, `g101..`, `hero_<hex>` соответствуют).

## 8. Политика future/downgrade, backup/rollback

- `schema_version > 3` (или неизвестная `version != 1`): `SaveMigrations.migrate` возвращает `{ok:false, error_code:"unsupported_schema_version"}`, а `SaveManager.load_game` формирует статус `LOAD_UNSUPPORTED_VERSION` и найденную версию в `last_found_version`; основной файл **не перезаписывается** — копируется в архив `<save>.<vN|corrupt>-<timestamp>` (при сохранении поверх повреждённого основного — `<damaged>-...`) и убирается из основного пути; `.bak` не удаляется и не подменяется; загрузчик показывает сообщение (`build_load_notice`). Только явное новое сохранение создаёт новый основной файл; архив будущей версии остаётся (downgrade-политика TD-36).
- Битый JSON / невалидная структура: повреждённый основной файл архивируется (`...corrupt-<timestamp>`; при сохранении поверх повреждённого основного — `...damaged-<timestamp>`), затем загружается `.bak`, если он валиден; иначе — пустой результат + сообщение, данные не теряются молча.
- Запись атомарна: `tmp` → проверка чтением/валидацией → копия текущего основного в `.bak` (с временным `.tmp`/`.old` и восстановлением) → подмена; при любой ошибке предыдущие основной/бэкап сохраняются. Невалидное состояние не перезаписывает существующий файл (`last_save_error`).
- Политика неизвестного контента (`CONTENT_ARCHITECTURE` §7.4): валидатор v3 **структурный**, а не контентный — ссылки на неизвестные/удалённые floor/room/object/npc/reward/item сохраняются в `exploration`/`npcs`/`world_items` как есть. При открытии мира неизвестная сохранённая `location_ref` не открывается: безопасный fallback — лагерь (`camp_foothold`) с записью уведомления в журнал, при этом все неизвестные записи в картах/флагах/наградах/предметах/NPC сохраняются; `location_ref/room_ref/position` обновляются на фактическую точку игрока (лагерь) при следующей синхронизации. Неизвестная комната текущей локации — fallback в комнату входа/спавн по умолчанию.

## 9. Интеграция с игрой/миром (2B → 3)

- **`GameSession`:** `exploration_state`, `narrative_state`, `npcs_state`, `presentation_state`, `world_seed` (явное поле v3). `save_progress()` синхронизирует журналы (`_world_reward_claims`, `_world_encounter_clears`, `world_items`) в `exploration` (`reward_claims`, `encounters_done`, `world_items`), передаёт `content_version = current_content_version()` (из `ContentRegistry`) и `world_seed`. `load_or_create()` восстанавливает секции и журналы; для v2-сейва `world_seed` берётся из миграции (идентичен прежнему выводу из `starter_seed`), `content_version` — из сейва (после миграции `"0.0.0"`), новая игра — дефолты + текущая версия контента.
- **`SaveApplier.build_snapshot`/`apply_loaded`:** 18 корневых полей; секции копируются глубоко; `GameSession` остаётся владельцем мутабельного состояния.
- **`ExplorationService.restore_persisted_state(state, npc_states)`** (домен, без Node/IO): применяет к сервису текущей локации флаги (общие), комнаты/объекты/встречи/триггеры/discovered только с префиксом `floors/<floor_id>/...`, `encounters_done` (очищенные встречи → `triggered/cleared` даже без записи в `encounters`), а также `npcs` (met/talk_count → счётчик взаимодействий). Позиция/комната восстанавливаются вызывающим слоем через `restore_position`/`enter_room`.
- **`GameSession` мост:** `capture_exploration(snapshot, floor_id, leader_hero_id)` переносит живой `snapshot_state()` сервиса в канонические карты `exploration` (и NPC в `npcs`), сливает сессионные журналы; `restore_exploration_into_service(service, floor_id, spawn_id)` применяет сохранённое состояние при открытии локации и, если это сохранённая текущая локация и нет явного `spawn_id`, восстанавливает комнату/позицию (`restore_position`, при коллизии — вход в комнату). `get_world_resume_floor_id()` проверяет `location_ref` по контенту; `get_world_resume_info()` — сводка точки продолжения.
- **`game.gd`:** `_open_world()` открывает сохранённую локацию/комнату/позицию (или лагерь по умолчанию для новой игры/неизвестной локации; при недоступной сохранённой локации пишет уведомление в журнал); `_open_world_floor()` для нового сервиса применяет `restore_exploration_into_service` до открытия экрана; `_sync_world_state()` вызывается на `world_object_interacted` (включая NPC) через EventBus, перед сохранением/переходами/закрытием мира/окна; `_autosave_world()` (тихая запись v3 без спама; при ошибке один раз пишет в журнал/панель мира до следующего успеха) — после переходов между локациями (в т.ч. Врата/лагерь), выдачи награды и завершения встречи; точка сохранения `object_save_crystal` вызывает `session.save_progress()`; закрытие окна/пауза (`_notification`) сохраняют через `_on_save()`.
- **После перезапуска:** «В лагерь»/вход в мир открывает сохранённую локацию (напр. `floor_001`, комната «Разрушенные коридоры», позиция (272,150)); флаги/объекты/встречи/награды/предметы/NPC/золото/герои/отношения восстановлены; повторный сундук не даёт награду (двойная защита: доменный счётчик взаимодействий → `first_time=false`, и `already_claimed` в `apply_world_reward`).

## 10. Что НЕ сделано / ограничения

- Бой из мира (EncounterRequest → бой → EncounterResult → последствия) — этап 4; в 2B/3 встреча завершается тестовым API `complete_world_encounter`; `encounters_done`/`encounters` уже сохраняются.
- Narrative-контент, диалоги/выборы/кодекс — этап 8 (секция `narrative` только структурная).
- Поражение/смерть героев — не реализуется (этап 4+, постоянная смерть не допускается без решения владельца).
- `presentation` (костюмы/локаль/настройки) сохраняется/валидируется, но UI переключения костюмов/настроек пока нет.
- `hero_sparks`/секция `roster` не включены — ожидает решения владельца (`docs/AUTHORED_HEROES.md` §9); схема v3 не расширялась.
- Перенос `SaveManager` в `scripts/infrastructure/` не выполнен (34 preload-ссылки; файл вырос до ~1570 строк; TD-61 остаётся открытым; схема и тесты от расположения не зависят).
- `recipes`/инвентари вне `rpg.inventory` и мировые предметы `world_items` — разные слои; объединение инвентарей — этап 4/10.
- `content_version` в v3 фиксирует версию контента на момент сохранения; миграция старого сейва не знает исходную версию и ставит `"0.0.0"`.

## 11. Тесты и проверки (факт)

- Новые: `tests/test_save_v3_migration.gd` (332: v2→v3 без потерь, 0→1→2→3, идемпотентность, v3 roundtrip, ~100 негативов типов/лимитов/whitelist, границы лимитов, сырой v3 без секций/с лишним корнем, будущая версия >3 не перезаписывается, битый JSON/бэкап/rollback), `tests/test_world_persistence.gd` (168: headless E2E полного цикла с перезапуском, v2-сейв продолжается, неизвестные id/локация/комната + fallback, `encounters_done` без `encounters`, NPC Бранн, ошибка автосохранения).
- Расширены/обновлены осознанно: `test_save_manager` (251), `test_save_metadata` (113), `test_save_migrations` (61), `test_save_repository` (49), `test_save_applier` (105), `test_content_registry` (239: граница `content_version` ≤32), `test_floor_001_flow` (234), `test_world_ui_flow` (137), `test_*_persistence` (character 51, gacha 209, missions 227, rpg 376, progression 142), `test_progression_ui` (35), `test_authored_heroes` (285), `test_hub_life` (712). Смысл проверок сохранён: ожидания `schema_version` обновлены 2→3; в `test_floor_001_flow` ограничение 2B заменено проверками персистентности, ожидания «свежего визита» в `test_floor_001_flow`/`test_world_ui_flow` — проверками восстановления; в `test_save_applier` 12 полей v2 сверяются с эталоном `v2_state_reference.json`, 6 полей v3 проверяются отдельно.
- Полный прогон всех `tests/test_*.gd`: **70 наборов — 23948 passed, 0 failed, все exit 0** (было 68 / 23347 на 2B).
- `--import` exit 0; `tools/validate_content.gd -- --check` exit 0 (`content_version=0.5.0, heroes=1, floors=2, environments=2, creatures=3, errors=0`); `build_world_assets --check` (36), `build_placeholder_assets --check` (122), `build_hero_assets --check` (40) exit 0; headless-сцена (обычная, 800×450, 1280×720, 1920×1080) exit 0 без ERROR/WARNING; `git diff --check` чисто.
- GUI Windows (реальный запуск в окне, отдельный сейв `user://s3_preview.json`): `preview_screenshots/s3_save_crystal.png` (сохранение у Кристалла), `s3_after_reload_floor.png` (после перезапуска процесса: floor_001, коридоры, позиция (272,150), флаги/сундук/предметы восстановлены, повторный сундук «Сундук пуст.»), `s3_loaded_camp.png` (возврат в лагерь); сейв владельца `save_v1.json`/`.bak` восстановлен побайтно, SHA-256 до/после совпадает (`82C063EB…`, `C63D3718…`). Скриншоты не коммитятся (`preview_screenshots/` в `.gitignore`).

---

## 12. Этап 4 — поле `attempts` для встреч (без v4)

- Схема остаётся `schema_version = 3`; миграция `2→3` не изменялась. В `exploration.encounters[<ref>]` добавлено необязательное аддитивное поле `attempts` (целое 0..1 000 000; при 0/отсутствии не сериализуется). Валидатор `SaveManager._validate_exploration_encounters` принимает `attempts` только как целое (`bool`/строка/дробное/отрицательное/>1e6 отклоняются), нормализует запись обратно в `{triggered, cleared, trigger_ref[, attempts]}`.
- Назначение: детерминированный seed встречи `SeedPolicy.encounter_seed_for(world_seed, ref, seed_salt, attempt)`; первая попытка — `attempt = attempts + 1`; после победы `attempts` фиксируется, `cleared=true` + `encounters_done`; после поражения `attempts` фиксируется, `cleared=false/triggered=false`, встреча остаётся доступной для повтора с `attempt+1` и новым seed (в т.ч. после загрузки сохранения).
- Победа: `flags` (on_victory + награда + `floor_cleared`), `reward_claims`/`world_items` (однократно), `encounters_done`; Character Life-события идемпотентны по `event_id` (`encounter:<ref>:battle:win[:attempt]` / `:lose[:attempt]`), in-memory журнал применённых `EncounterResult` сбрасывается при загрузке, повторная победа после загрузки отклоняется по `cleared` (`already_cleared`) без наград/XP/памяти.
- Неизвестные id контента в `encounters`/`encounters_done` по-прежнему безопасны (структурная валидация, не удалаются).
- Тесты: `test_save_v3_migration` (344: invalid/valid `attempts`), `test_battle_outcome` (111: save/load `attempts`, cleared, повтор), `test_world_persistence` (175: `attempts=1` в автосохранении после встречи), `test_encounter_trigger` (103: retry после загрузки attempts=2).

---

## 13. Этап 7a — пространственный хаб (схема не менялась)

- Схема остаётся `schema_version = 3`, миграции и валидатор `SaveManager` не
  изменялись; новых полей нет.
- Состояние пространственного хаба «Приют Подножия» сохраняется существующими
  секциями: позиция/комната/локация/флаги/объекты/посещённые комнаты — `exploration`
  (переходы, взаимодействия с точками, награды, «День гильдии», сохранение и
  закрытие мира синхронизируют и автосохраняют состояние; закрытие панели точки
  само по себе сохранение не запускает); посещения точек и `last_location` — поле
  `hub` (тихое сохранение при изменении); `guild_time`, `residents`/`civilian_state` — как раньше.
- После перезапуска «Хаб»/H открывает пространственный хаб (сохранённую
  комнату/позицию лагеря; если сохранение в Башне — площадь Приюта), «В лагерь»/W
  продолжает сохранённую локацию (Save v3); повторное взаимодействие с уже
  посещённой точкой не дублирует строку первого визита. Проверено `tests/test_spatial_hub_flow.gd`
  (сохранение и восстановление комнаты/позиции/`hub_state` через перезапуск,
  новая игра — старт на площади).

---

## 14. Этап 52 (hotfix V2, 2027-01-01) — архивация pre-V2 сохранений и запуск в лобби

Осознанное изменение **политики приложения/старта** для сборки V2 (обратная связь владельца:
после установки debug APK поверх старой сборки Android сохранил старое v2-сохранение
`h001–h005`, этаж 6, золото 355 — игра показывала старых героев). Схема `schema_version = 3`,
`SaveMigrations`, валидатор и формат файла **не менялись**.

- **Детекция.** `GameSession.needs_pre_v2_upgrade(loaded)`: истина только для непустого
  состава героев, в котором НЕТ ни одного authored-героя (`ContentRegistry.list_ids("heroes")`:
  `magnus` и т.п.). Старые `h001–h005`, `g101+`, сгенерированные `hero_*` authored-пулом не
  считаются. Если authored-контент недоступен (пустой индекс) — политика не применяется
  (безопасно). Проверяются и отряд (`heroes`), и резерв (`reserve`).
- **Политика (`GameSession.load_or_create(upgrade_legacy_pre_v2: bool = false)`).** На старте
  игры (`game.gd._ready`) вызывается `load_or_create(true)`; прямые вызовы без аргумента
  (тесты/инструменты) читают v2-сохранения как раньше — совместимость чтения сохранена.
  Для pre-V2 сохранения:
  1. `SaveRepository.archive_legacy_copy(tag)` (реализация — `SaveManager`) создаёт
     **байт-в-байт копию** основного файла рядом с сейвом
     (`<basename>.pre_v2_archive-<YYYY-MM-DDTHH-MM-SS>.json`; при коллизии имени — суффикс),
     затем читает копию и сравнивает с оригиналом побайтно; `last_archive_error` —
     причина ошибки. Идентичный архив (то же содержимое) **переиспользуется** — повторный
     запуск не плодит архивы.
  2. Архив создан и проверен → в памяти старый состав отбрасывается, создаётся новая игра
     V2 (`_create_starting_party` — стартовый пул `content/heroes/starter_pool.json`, сейчас
     Магнус), `world_seed`/`content_version` — как у новой игры, и она сразу сохраняется v3
     (`SaveManager` при этом сохраняет старый файл ещё и в `.bak`). Уведомление (в журнал и
     в панель мира): «Старое сохранение сохранено в архив: <путь>. Начата новая игра V2:
     Магнус.»; поля сессии `legacy_upgrade_performed/legacy_upgrade_archive_path/
     legacy_upgrade_notice/load_notice`.
  3. Ошибка архивации (копия не создана/не совпала побайтно, хранилище не поддерживает
     архивацию, файл не читается) → **оригинал не перезаписывается**: апгрейд не
     выполняется, загружается прежняя игра как есть, выводится предупреждение
     «Не удалось сохранить архив старого сохранения (…) — загружена прежняя игра без
     изменений.».
  4. Сохранения v3 и v2, где уже есть authored-герой (magnus или другой id из
     `content/heroes`), загружаются как раньше — без архива и сброса прогресса.
- **Инъекция для тестов.** `Game` получил `upgrade_legacy_save_on_start` (по умолчанию true);
  тесты, монтирующие `main.tscn` с legacy-фикстурами `h001..`/`g101..` для проверки старых
  сценариев чтения/мира, выставляют его (и `start_in_lobby`) в `false` до `add_child`.
- **Тесты** (`tests/test_startup_lobby_hotfix.gd`, 217): legacy v2 (h001–h005, этаж 6, золото
  355) → архив байт-в-байт (старые герои/прогресс в архиве), новая игра = Магнус/лобби,
  сохранение v3 с Магнусом; повторный запуск и повторный апгрейд не плодят архивы
  (переиспользование идентичного архива); v3-сейв с Магнусом не сбрасывается; v2-сейв
  (schema 2, H1/H2-стиль) с Магнусом не сбрасывается; ошибка архивации (`FaultySaveManager`)
  → оригинал байт-в-байт не изменён, старая игра загружена, архива нет; прямой
  `load_or_create()` без политики читает legacy как раньше; апгрейд через `main.tscn` с
  уведомлением в журнале/панели мира.
- **Документация/политика:** `docs/DECISIONS.md`, `docs/SPATIAL_HUB.md` §10,
  `docs/DEVELOPMENT_LOG.md` (этап 52), ITDS `knowledge/SAVE_SYSTEM.md`.

---

## 15. План полей V2.1 (будущее, N3/N5; НЕ ломать v3 сейчас)

**Статус:** проектируемые поля будущей схемы под решения владельца V2.1 (`docs/CONCEPT_V2.md` §0, `docs/DECISIONS.md`). **Текущая `schema_version = 3`, валидатор, миграции `0→1→2→3` и формат файла в N1 не изменяются.** Реализация — этапы N3/N5; при внедрении потребуется новая версия схемы/миграция (v4+ либо явно версионированное расширение) с сохранением чтения v3 без потери прогресса. Имена полей ниже — черновые (финализируются в N3), привязка к секциям — целевая.

| Область V2.1 | Проектируемое поле (черновое) | Назначение | Этап |
|---|---|---|---|
| Валюта «Печати Зова» | `currencies.call_seals` (целое ≥ 0; лимит int32) | Отдельная валюта общего призыва (рабочее название «Печати Зова»); источники — первые прохождения, повторные забеги, автономные походы, задания; обмен золота на Печати (обратный обмен не нужен); за реальные деньги не продаётся | N3 |
| Счётчики/пити призыва | `summon.counters` (всего призывов, счётчики гарантий/история), `summon.pity` (текущий pity по редкости) | Перенос существующих `gacha_state`/pity на общий пул; **редкости и pity сохраняются** | N3 |
| Звёзды этажей | `floor_progress[floor_id].stars` (0..3) | Звёзды за прохождение этажа; отображение на карте «Приключение» | N3 |
| Прохождения забегов | `floor_progress[floor_id].first_clear` (bool), `clears` (целое ≥ 0), опционально `best` | Отделение первого прохождения (уникальные награды/открытие следующего этажа) от повторных забегов (ресурсы/опыт/случайный дроп); first-clear-награды идемпотентны | N3 |
| Туториал | `tutorial` (шаг/флаги обучения, пройден ли обучающий этаж) | Старт: 1 случайный герой → автономный обучающий этаж → открытие хаба и общего призыва | N3 |
| Обучение профессии/класса | `heroes[].profession_training` / `training` (профессия/класс, прогресс, статус) | Обучение «без профессии» профессии или боевому классу; обучение не-бойцов/профессий | N3/N5 |
| Дубликаты → ресурс развития | `heroes[].development_resource` / секция коллекции (модель — N3) | Повторное получение авторского персонажа даёт ресурс развития, а не второй экземпляр и не золото | N3 |
| Не-бойцы/профессии в коллекции | секция/записи коллекции для не-бойцов (совместимо с текущим хранением героев) | Авторские не-бойцы и профессии в общем призыве; жизнь в хабе | N3/N5 |
| Состояние забега vs постоянный прогресс | `exploration`/`narrative` (открытые этажи, флаги, лор, кодекс — постоянно); состояние комнат/сундуков/встреч/механизмов текущего забега — отдельно или эфемерно | На забег сбрасываются комнаты/сундуки/встречи/механизмы; сохраняются открытые этажи, звёзды, сюжетные флаги, лор, кодекс | N3 |
| Автоотчёт пройденных этажей | ledger применённых результатов (по аналогии с `reward_claims`/`encounters_done`) | Быстрый детерминированный автоотчёт с теми же последствиями; повторное применение не дублирует награды/звёзды | N3 |

**Ограничения и правила:**

- В N1 (ветка `feature/v2-autonomous-expedition`) схема v3, `SaveManager`, `SaveMigrations` и существующие поля **не меняются**; `roster`/`hero_sparks` в v3 не добавляются. Прежний TD-69 (`hero_sparks`/`roster`) остаётся открытым до реализации N3 с учётом решения V2.1 (дубликат → ресурс развития).
- При внедрении полей: строгая валидация (whitelist/типы/лимиты), миграция предыдущей версии без потерь, backup/rollback, политика downgrade (`schema_version > latest` архивируется без перезаписи файла), неизвестные id контента сохраняются.
- Сохранения v3 читаются без потерь; существующий прогресс (этаж, золото, герои, `exploration`/`hub`/`gacha_state`) переносится в новую модель; first-clear/звёзды/Печати для уже пройденных этажей определяются миграцией по явным правилам (фиксируется в N3).
- Детали решений — `docs/CONTENT_ARCHITECTURE.md` (раздел V2.1), `docs/AUTHORED_HEROES.md` (раздел V2.1), `docs/ROADMAP_V2.md` (N3/N5).

## 16. Этап N2: лимит активного отряда 4 и миграция 5-геройных сейвов

- Схема v3 не менялась (`schema_version = 3`), новые поля не добавлялись. `SaveManager.MAX_PARTY_SIZE = 4` (лидер + 3 спутника), `MAX_RESERVE_SIZE = 21` (старый максимум 5 + 20 = 25 героев помещается как 4 + 21 без потери героя).
- При загрузке/валидации (`SaveManager._validate_payload`): в `heroes` допускается до 5 героев старого формата; герои сверх 4 переносятся в конец `reserve` (порядок отряда и данные героя не меняются), затем резерв валидируется как обычно (≤ 21). 6 и более героев в `heroes` — невалидный сейв (`LOAD_INVALID_STRUCTURE`). `GameSession.load_or_create()` дополнительно вызывает `_normalize_party_limit()` для сессий, собранных в обход загрузки.
- Пересохранение после миграции пишет уже 4 героя в `heroes` и перенесённого героя в `reserve`; повторная загрузка стабильна. Миграция `SaveMigrations` 2→3 не менялась. Детали и тесты — `docs/UX_HUB_MENUS.md` §3, `tests/test_party_settings.gd`, `test_save_manager.gd`, `test_save_v3_migration.gd`, `test_save_applier.gd`.

## 17. Этап N3a: аддитивные поля v3 `zov` и `tutorial_done` (схема остаётся v3)

- Корневые поля: `zov = {seals: int 0..2^31-1, sparks: {character_id: int 0..1000000}, summon: {total_pulls, pulls_since_sr_plus, pulls_since_ssr}}`, `tutorial_done: bool`. Добавлены в `SAVE_ROOT_FIELDS`; строгая проверка (`SaveManager._validate_zov`, `tutorial_done` только bool; неизвестные поля/ключа/ид/значения за пределами — `LOAD_INVALID_STRUCTURE`), лимиты: ≤512 ключей искр, id `[a-z0-9_]{1,64}`.
- Отсутствие полей (старые v2/v3-сейвы): `zov` — дефолт (`SaveMigrations.default_zov_state()`), `tutorial_done = true` (чтобы не блокировать уже идущую игру обучением). Миграция `2→3` добавляет `zov` и `tutorial_done = true`; v3-миграция остаётся identity. Новые игры пишут `tutorial_done = false` (до завершения обучения).
- `SaveApplier.build_snapshot`/`apply_loaded` прокидывают `zov`/`tutorial_done`; `GameSession.save_progress`/`load_or_create` — `zov_state`/`tutorial_done`.
- Жители: необязательное поле `authored_citizen` (slug) в `residents[i]`; пустой `profession_id` допустим только с ним (авторский не-боец «без профессии»). Схема v3 не меняется (аддитивные поля жителя).

## 18. Этап N3b: забеги этажей — `floor_progress` и поля забега в `exploration` (схема остаётся v3)

- **Корневое поле `floor_progress`** (аддитивно, в `SAVE_ROOT_FIELDS`):
  `{run_counter: int 0..1e9, floors: {floor_id: {first_clear: bool, clears: int 0..1e9, best_stars: int 0..3, runs: int 0..1e9, unique_items: {item_id: true}, last_run: {run_id, stars, cleared, first_clear, result ∈ {"", "completed", "aborted", "failed"}}, last_finalized_run_id: int}}, last_report: {...}}`.
  `last_report` — фиксированный набор полей сводки забега/автоотчёта: `floor_id, floor_name, mode ("auto"|"live"), run_id, stars (0..3), best_stars (0..3), first_clear, cleared, repeat (bool), run_seed, rooms_visited, chests_opened, chests_total, encounters_won, encounters_lost, steps, gold_delta, seals_delta, xp_delta, sparks_delta (int ≥ 0), result ("completed"|"failed"|"aborted"), summary_text (≤ 2048)`. Пустой `{}` допустим.
- **Поля `exploration`** (аддитивно): `run_floor_id` (id этажа активного забега или `""`, slug `[a-z0-9_]`), `run_id` (int 0..1e9), `run_baseline` (`{gold, seals, xp, sparks}` — неотрицательные int; `{}` или пусто для неактивного забега). При `run_floor_id=""` `run_id`/`run_baseline` нормализуются к `0`/`{}`.
- **Дефолты и миграция:** старые v2/v3-сейвы без `floor_progress` получают `{run_counter: 0, floors: {}, last_report: {}}` (миграция `2→3` добавляет секцию; существующая `exploration` миграцией не меняется — дефолты полей забега применяет валидатор). Прогресс старых сейвов восстанавливается в `GameSession._migrate_legacy_floor_progress`: для этажей Башни без записи при наличии флагов завершения (`<floor>_completed`, флаги награды `floor_clear`, `floor_cleared`, `guardian_defeated`) — `first_clear=true`, `clears>=1`, `best_stars>=1` (пересчёт звёзд по флагам/посещённым комнатам), иначе запись не создаётся (`first_clear=false`, 0★). Туториал не участвует.
- **Валидация (строгая, `SaveManager._validate_floor_progress`/`_validate_exploration`):** неизвестные поля/ключи, неверные типы, значения вне диапазонов, некорректные id этажей/предметов, > 64 этажей, > 128 уникальных предметов, `result`/`mode` вне допустимых значений, > 2048 символов в `summary_text`, неполный/нечисловой `run_baseline` → `LOAD_INVALID_STRUCTURE` (сейв не пишется/не загружается). `SaveApplier.build_snapshot`/`apply_loaded` прокидывают `floor_progress_state` (`GameSession.save_progress`/`load_or_create`).
- **Семантика забега/сброса/наград/звёзд/автоотчёта** — `docs/FLOOR_RUNS.md`. Тесты: `tests/test_floor_runs.gd`, `tests/test_auto_report.gd`, `test_save_v3_migration.gd` (аддитивные дефолты полей забега в нормализованной `exploration`), `test_floor_001_flow.gd` (живой поток/повторный забег), `test_adventure_map.gd` (UI).
