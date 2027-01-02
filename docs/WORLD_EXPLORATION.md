# Мир и исследование — этап 2A: фундамент мира, пиксельный каркас, лагерь «Приют Подножия»

**Дата:** 2027-01-01. **Этап:** 2A директивы V2 (P0) — «Мир и исследование — фундамент, пиксельный каркас и лагерь Приют Подножия».
**Ветка игры:** `feature/v2-stage2a-world-foundation` (от `feature/magnus-owner-asset-pack`) → **PR #58** открыт, в `main` не слит.
**Ветка ITDS:** `feature/itds-62-stage2a-world-foundation` (от `feature/itds-61-magnus-owner-asset-pack`) → **ITDS PR #16** открыт.
**Следующий подэтап (2B):** `content/floors/floor_001/` — «Башня Завоевателей. Этаж 1 — Забытые руины» по концепту владельца (6 зон: Входной зал, Разрушенные коридоры, Учебный зал, Механический мост с головоломкой, Архив Башни, Зал Хранителя с элитным стражем; сундуки, механизм, ловушки, точка сохранения, закрытая дверь, секретный проход; 2–3 существа). Фундамент 2A (схема, загрузчик, домен, сцены, ввод, пиксельный каркас) к 2B готов.

---

## 1. Цели этапа 2A

1. **Content System для пространства** (без дублирования): `FloorContentLoader` + адаптер `FloorContentAdapter` + регистрация видов `floors` и `environments` в `ContentRegistry`; строгая валидация схемы, ссылок, границ, спавнов в проходимой зоне, переходов, объектов, NPC, встреч, наград, наличия файлов тайлов/спрайтов.
2. **Пиксельный технический каркас:** внутреннее разрешение мира **640×360**, тайлы **16 px**, nearest-фильтрация, pixel snapping, **целочисленное масштабирование** мира с letterbox; UI остаётся в логическом разрешении 1280×720 (wide/compact), не ломается.
3. **Доменный слой Exploration** (`scripts/domain/exploration/`): чистая детерминированная модель без UI/Node/файлов; контракты `MoveIntent`/`InteractionResult`/`TransitionResult`; 1000 шагов → эталонная позиция.
4. **Сцены мира и интеграция:** `scenes/world/camp_foothold.tscn` (Node2D, TileMapLayer, Camera2D с limits, CharacterBody2D ведущего с authored-анимациями Магнуса, Y-sort, StaticBody2D, Area2D-зоны); реальное подключение `WorldHost` и `ScreenStack` к рантайму; кнопка «В лагерь» в шапке; вход/выход из мира.
5. **Полностью играбельный лагерь «Приют Подножия»** (2 комнаты): костёр, шатёр, доска объявлений, указатель, Врата Башни, смотритель у Врат (Бранн), тропа; свободное перемещение, камера, коллизии, взаимодействия (E/Enter/кнопка действия) с репликами-заглушками.
6. **Ввод Windows + Android touch:** `InputAdapter` — world-команды (движение, действие, назад), виртуальный джойстик + кнопка действия (multi-touch, адаптивно wide/compact, скрыт без touch); domain не зависит от ввода/платформы.
7. **Сохранение состояния исследования** — этап 3 (сейчас in-memory; домен уже отдаёт `snapshot_state()` нужной формы).

---

## 2. Контент: окружения и локации/этажи

### 2.1 Структура (факт)

```text
content/
├── manifest.json                  # 0.4.0; kinds: heroes, floors, environments; packs: legacy_data, authored_heroes, world_locations
├── environments/
│   ├── index.json                 # entries: env_camp_foothold -> environments/env_camp_foothold.json
│   ├── env_camp_foothold.json     # окружение: tile_size 16, tileset (PNG + tiles), sprites, palette, collision_hints
│   └── env_camp_foothold/
│       ├── tileset.png            # 128×32 (8×2 тайла 16 px), оригинальная процедурная графика
│       └── sprites/*.png          # tree, rock, fence, campfire, tent, gate, notice_board, signpost, chest, npc_gatekeeper
└── floors/
    ├── index.json                 # entries: camp_foothold -> floors/camp_foothold/floor.json
    └── camp_foothold/
        ├── floor.json             # kind: location, type: camp; difficulty, links, config (environment_ref, tile_size, scene), rooms, entry_point, content_notes
        ├── map/map.json           # каркас карты локации: tile_size, tileset_ref, rooms, entry
        ├── rooms/room_camp_center.json, room_gate_path.json
        ├── objects/object_{campfire,tent,notice_board,signpost,gate}.json
        └── npcs/npc_gatekeeper.json
```

Семантика разделов соответствует `docs/CONTENT_ARCHITECTURE.md` §5: `map/` — пространственные данные/переходы (в 2A пространственная геометрия комнат хранится в `rooms/<id>.json`, `map/map.json` — каркас карты и список комнат); `rooms/` — комнаты/зоны; `objects/` — интерактивные объекты; `npcs/` — NPC; `encounters/`, `rewards/` — поддерживаются загрузчиком и валидатором (схемы этапа 4), но у лагеря пусты (разделы отсутствуют; это допустимо и документируется в `floor.json → content_notes`).

### 2.2 `floor.json` (схема 1)

Ключевые поля: `id`, `kind` (`location`|`tower_floor`), `type` (`camp`|`town`|`wild`|`tower_floor`|`ruins`|`dungeon`), `name`, `description`, `difficulty{tier, party_size_min, party_size_max, level_hint}`, `links{parent_ref, next_ref, exits[]}`, `config{environment_ref, theme, tile_size: 16, scene: "res://scenes/world/<...>.tscn", music_ref, ambient_ref, battle_rules_ref}`, `rooms[]` (ссылки `floors/<floor_id>/rooms/<room_id>`), `objects[]`, `npcs[]`, `encounters[]`, `rewards[]`, `entry_point{room_ref, spawn_id}`, `content_notes`.

### 2.3 `rooms/<room_id>.json` (схема 1)

- `id`, `floor_id`, `title`, `kind` (`open`/`room`/`dungeon`/`treasure`/`puzzle`/`story`/`arena`/`secret`), `size{w,h}` в тайлах (1..128).
- `layers.ground{fill, patches[{tile, rect{x,y,w,h}}]}` — базовый тайл + патчи прямоугольниками в тайлах; `layers.decor{tiles[{tile, rect}]}` — второй слой (TileMapLayer).
- `collisions[{x,y,w,h}]` — непроходимые прямоугольники в тайлах (стены, вода, деревья, мебель).
- `spawns[{id, x, y}]` — точки входа/спавна в пикселях (anchor ног); валидатор требует непустой список, уникальные id, нахождение в границах с учётом коллайдера игрока и **отсутствие пересечения с коллизиями** (`spawn_blocked`).
- `exits[{id, title, kind (zone|door|stairs|portal), rect{x,y,w,h} px, to_room_ref, to_spawn_id, to_floor_ref, requires{flags[]}, blocked_message}]` — переходы между комнатами/локациями (целевая комната/спавн/локация проверяются).
- `objects[{ref: "floors/<floor_id>/objects/<id>", position{x,y}}]`, `npcs[{ref, position{x,y}}]` — размещение в комнате.
- `props[{sprite, x, y}]` — визуальные декорации без взаимодействия (деревья, камни, заборы).
- `triggers[{id, kind (encounter|story|secret), rect, ref, once}]` — зоны событий (ссылка на `encounters/<id>` проверяется).
- `layers/object/NPC` позиции обязаны быть в границах комнаты (`out_of_bounds`).

### 2.4 `objects/<id>.json` и `npcs/<id>.json` (схема 1)

Объект: `id`, `type` (`door`/`chest`/`lever`/`trap`/`mechanism`/`breakable`/`interactable`/`note`/`campfire`/`gate`), `name`, `description`, `sprite_key`, `persistence_id` = `floors/<floor_id>/objects/<id>` (канонический ключ состояния для Save v3, `ARCHITECTURE.md` §3.7), `interaction{prompt, action, requires{flags}, consumes, grants{flags}, lines[], repeat_lines[], starts_dialogue_ref, opens_room_ref, starts_encounter_ref}`, `state{initial}`.
NPC: `id`, `name`, `title`, `kind` (`npc`/`hero`/`ally`/`creature_talk`), `description`, `sprite_key`, `persistence_id` = `floors/<floor_id>/npcs/<id>`, `interaction{…}`, `schedule[{phase, room_ref, activity}]`, `behavior{mode, wander}`.
`lines`/`repeat_lines` — реплики-заглушки Narrative этапа 8 (первая встреча / повторное обращение). `requires.flags` — блокировка взаимодействия до установки флага; `grants.flags` — флаги исследования.

### 2.5 `encounters/` и `rewards/` (схемы этапа 4, валидируются уже в 2A)

`encounters/<id>.json`: `id`, `title`, `trigger`, `once`, `waves[{entries[{creature_ref, variant, level, count}]}]`, `battle{...}`, `on_victory`, `on_defeat`, `seed_salt`. `rewards/<id>.json`: `id`, `title`, `kind` (`floor_clear`/`chest`/`encounter`/`puzzle`/`secret`), `entries[]`, `once`, `conditions[]`, `on_grant`. В 2A лагерей не используются; в фикстурах тестов покрыты позитивно/негативно.

### 2.6 `environments/<env_id>.json` (схема 1)

`id`, `kind` (`camp`/`tower_floor`/...), `name`, `description`, `tile_size: 16`, `tileset{sheet, columns, rows, tiles{<tile_id>: {col, row}}}`, `sprites{<sprite_key>: путь}`, `palette["#rrggbb"]`, `collision_hints[]`, `ambient_light`, `weather[]`, `music_ref`, `ambient_ref`. Пути `sheet`/`sprites` — относительно `content/`. Валидатор проверяет существование PNG, размер тайлсета `columns*16 × rows*16`, попадание координат тайлов в сетку, размеры спрайтов (8..256 px, кратны 8), hex-цвета палитры.

### 2.7 Лагерь «Приют Подножия» (`camp_foothold`)

| Комната | Размер | Spawns | Переходы | Содержимое |
|---|---|---|---|---|
| `room_camp_center` «Приют Подножия» | 46×28 тайлов (736×448 px) | `spawn_entry` (368,400), `spawn_from_gate` (368,64) | `exit_north` (336,0,64,28) → `room_gate_path`/`spawn_from_camp` | костёр (rest), шатёр (inspect), доска объявлений (read), указатель (read); пруд (вода, коллизия), 7 деревьев, 2 камня, 5 секций забора |
| `room_gate_path` «Тропа к Вратам» | 44×26 тайлов (704×416 px) | `spawn_from_camp` (372,164) | `exit_south` (320,392,64,24) → `room_camp_center`/`spawn_from_gate` | Врата Башни (`action: enter`, `travel_to: floors/floor_001` — переход на этаж 1, см. §8; в 2A было `inspect`-заглушкой), NPC смотритель Бранн (talk; 2 реплики + повтор; флаг `met_gatekeeper`); каменная площадка, 5 деревьев, 2 камня, 6 секций забора |

Флаги исследования: `rested_at_campfire`, `inspected_tent`, `read_notice_board`, `read_signpost`, `examined_gate`, `met_gatekeeper`.
NPC: `npc_gatekeeper` — Бранн, «Смотритель у Врат», расписание `any / room_gate_path / guard`, поведение `idle`.

### 2.8 Ошибки загрузчика (структурированные)

Формат: `{code, kind, id, file, field, message, hint}` (как в `ContentRegistry`). Коды: `file_not_found`, `invalid_json`, `bad_type`, `bad_value`, `missing_field`, `bad_id`, `duplicate_id`, `schema_version_unsupported`, `unknown_ref`, `unknown_spawn`, `unknown_tile`, `unknown_sprite`, `out_of_bounds`, `spawn_blocked`, `bad_persistence_id`, `bad_ref`, `unsupported_field`, `bad_asset`, `limit_exceeded` (JSON ≤ 8 МиБ).
Проверяется: определения из `floor.objects`/`floor.npcs` валидируются всегда (даже если не размещены в комнатах); `map/map.json` сверяется с `floor.rooms` и `floor.entry_point` (`rooms`, `entry`); `interaction.opens_room_ref` — существование комнаты в `floor.rooms`; `interaction.starts_dialogue_ref` — безопасный путь и существование файла; `schedule[].room_ref` — существование комнаты; `requires`/`grants` — строго объекты, `flags`/`lines`/`repeat_lines` — массивы непустых строк (`bad_type`/`bad_value`); `config`/`links`/`entry_point`/`layers`/`state`/`behavior` — типы; PNG тайлсета и спрайтов **полностью декодируются** (`Image.load_png_from_buffer`: CRC/IHDR/IDAT, `bad_asset`); спавн проверяется доменным коллайдером `Rect2(x-6, y-10, 12, 10)` (`spawn_blocked`/`out_of_bounds`).
`FloorContentLoader.load_floor()` возвращает `{ok, errors, model}`; `content_registry.validate_all()` вызывает валидаторы видов `floors`/`environments` (через `FloorContentAdapter`), `tools/validate_content.gd -- --check` проверяет manifest, индексы, authored-героев, стартовый пул, локации/окружения (exit 0 — чисто).

### 2.9 Инструмент пиксельных ассетов

`tools/build_world_assets.gd` — детерминированный генератор оригинальной процедурной графики (без сторонних ассетов): `content/environments/env_camp_foothold/tileset.png` (8×2 тайлов 16 px: grass, grass_flower, path, dirt, stone, stone_dark, water, water_deep, dark_grass, sand, wood, brick, moss_stone, leaves, path_dark, flowers) и 10 спрайтов (`tree` 32×48, `rock` 24×16, `fence` 16×16, `campfire` 16×16, `tent` 48×40, `gate` 64×64, `notice_board` 24×24, `signpost` 16×24, `chest` 16×16, `npc_gatekeeper` 24×32). Режимы: запись по умолчанию и `-- --check` (exit 0/1, 11 файлов). Спрайты рисуются якорём «низ-центр».

---

## 3. Доменный слой Exploration (`scripts/domain/exploration/`)

### 3.1 Состав

- `exploration_contracts.gd` — чистые построители контрактов `docs/ARCHITECTURE.md` §3.8: `move_intent(dx, dy, dt)` → `{dx, dy, dt}`; `interaction_result(ok, reason, fields)` → `{ok, reason, action, grants, opens_room_ref, starts_dialogue_ref, starts_encounter_ref, events, target_id, target_ref, target_kind, persistence_id, prompt, lines, first_time}`; `transition_result(ok, fields)` → `{ok, to_ref, spawn_id, requires_load, reason}`; `location_state(...)`; нормализация facing (`down/up/left/right`).
- `exploration_service.gd` (`ExplorationService`, RefCounted) — модель без Node/UI/файлов/ввода/времени/случайности. Константы: `SPEED_PX_PER_SEC=96.0`, коллайдер игрока `12×10 px` (anchor ног — низ-центр), `INTERACT_RANGE_PX=40.0`, `MOVEMENT_EPSILON=0.0001`.

### 3.2 API

`configure(model) -> bool` (нормализованная модель `FloorContentLoader.load_floor().model`), `enter_room(room_id, spawn_id)`, `use_exit(exit_id)`, `step(intent) -> Dictionary`, `interact() -> InteractionResult`, `interactable_in_range() -> Dictionary`, `camera_rect(viewport_size) -> Rect2`, `restore_position(room_id, pos, facing) -> bool`, `set_flag(flag)`, `has_flag`, `flags()`, `visited_rooms()`, `object_states()`, `interaction_counts()`, `snapshot_state()`, геттеры `current_room_id/current_room_ref/current_room_model/position/facing/is_moving/last_move/location_ref`.

### 3.3 Модель шага и коллизий

- Вход: `MoveIntent {dx, dy, dt}`; вектор длиннее 1 нормализуется (диагональ не быстрее); `dt < 0`/нечисловые значения обнуляются.
- Движение: `delta = input * 96 px/s * dt`; оси разрешаются раздельно (X, затем Y) методом **точного упора в ближайшее препятствие/границу** (sweep по прямоугольникам `solid` и границам комнаты) — без туннелирования, без случайности; результат — скольжение вдоль стен (заблокированная ось останавливается, свободная продолжает движение) и остановка ровно на краю коллайдера.
- Коллайдер игрока: `Rect2(x-6, y-10, 12, 10)`; границы комнаты: `x ∈ [6, W-6]`, `y ∈ [10, H]`.
- Поворот (`facing`) по доминирующей оси ввода.
- Переходы: после движения проверяется пересечение коллайдера с `exit.rect` (в порядке объявления); при невыполненных `requires_flags` возвращается `blocked_exit = exit.id`; иначе применяется переход: смена комнаты и позиция на целевом спавне, `TransitionResult {ok, to_ref, spawn_id, requires_load:false, exit_id}`; переход на другую локацию (`to_floor_ref`) возвращает `requires_load:true` (загрузка — задача application/WorldHost, этап 2B/4), `use_exit` — явный вызов перехода.
- `step()` возвращает `{ok, moved, distance, position, facing, room_ref, collided_x, collided_y, transition, blocked_exit}`.
- `interact()`: ближайший объект/NPC в радиусе 40 px от позиции ног (детерминированный tie-break по id); при невыполненных `requires_flags` → `ok:false, reason:"requires_not_met"`; при отсутствии цели → `ok:false, reason:"nothing_in_range"`. При успехе: применяет `grants.flags`, увеличивает счётчик взаимодействий, пишет `object_states[persistence_id] = {state, interactions}`, выбирает `lines` при первом обращении и `repeat_lines` при повторе (если заданы), возвращает `InteractionResult` с `events:[{type:"object_interacted"|"npc_talked", ...}]`.
- `camera_rect(viewport)`: камера в границах комнаты; если комната меньше viewport — центрируется (letterbox-позиция).
- `restore_position` обновляет `visited_rooms`/`room_states`/`discovered` (снимок состояния согласован).
- `snapshot_state()`: `{location_ref, room_ref, position{x,y}, facing, visited_rooms, visited_locations, rooms{id:{visited,cleared}}, objects{persistence_id:{state,interactions}}, flags, discovered}` — форма для секции `exploration` Save v3 (этап 3).
- Детерминизм: одинаковые входы дают побитно одинаковое состояние; 1000 шагов эталонного сценария → позиция **(182.0, 348.2756)** (`tests/test_exploration_control.gd`), контрольные точки 300/600/800 шагов: (618, 400) / (618, 122) / (404.5408, 348.2756).

---

## 4. Сцены мира и интеграция в игру

### 4.1 `scripts/presentation/world/world_scene.gd` + `scenes/world/camp_foothold.tscn`

Дерево сцены: `CampFoothold (Node2D)` → `GroundLayer`/`DecorLayer` (TileMapLayer, nearest), `Entities (Node2D, y_sort_enabled)` → `Props`, `Interactables` (y-sort), `Player (CharacterBody2D, motion_mode=1)` → `CollisionShape2D` (12×10, offset (0,-5)), `AnimatedSprite2D`; `Walls (StaticBody2D)`, `Zones (Node2D)`, `Camera2D` (limits = границы комнаты, zoom 1, position smoothing off).
`WorldScene.configure({model, assets, hero_view, hero_id, hero_name})` (сбрасывает и пересобирает `TileSet`/`SpriteFrames` при повторной конфигурации); `_ready()` строит комнату входа; `apply_room(room_model, player_position)` пересобирает:
- `TileSet` из PNG окружения (atlas 16×16, source 0) и оба `TileMapLayer` (fill + patches / decor);
- `Props`: `Sprite2D` по `sprite_key` (anchor низ-центр, nearest);
- `Interactables`: узел-держатель (мета `interactable_id`/`target_ref`/`persistence_id`/`kind`) + `Sprite2D` + `Area2D` с круглой `CollisionShape2D` (радиус 20, monitoring/monitorable off — зона-маркер);
- `Walls`: `StaticBody2D` с `CollisionShape2D` прямоугольниками по `solids` (визуально/физически соответствует домену);
- `Zones`: `Area2D` с прямоугольными зонами `zone_<exit_id>` / `trigger_<id>` (мета);
- `Camera2D`: `limit_left/top/right/bottom` = `bounds_px`, `make_current()`;
- `Player`: `AnimatedSprite2D` с `SpriteFrames` из authored-манифеста Магнуса (`content/heroes/magnus/animations/animations.json`: idle 4 кадра, walk 6, attack 5, skill 6, hurt 2, death 5; кадр 48×48, anchor (24,46) → `offset (0,-22)`; nearest). Для legacy/не-authored героя (старые сейвы, `h001…`, fallback) строится видимый процедурный fallback-спрайт 24×32 (idle/walk по 2 кадра, anchor нижний центр, `offset (0,-16)`), чтобы ведущий герой не был невидимым (`uses_fallback_sprite()`); `has_authored_sprite()` истинно только для authored-комплекта. Позиция игрока — из домена; `set_player_state(pos, moving, facing)` синхронизирует `CharacterBody2D.position`, переключает `idle`/`walk`, `flip_h` для `left`, и двигает камеру с клампом по границам (`clamped_camera_position`).
Сцена не читает файлы и не знает о сессии (`AssetLibrary`, модель, view-героя получает через `configure`).

### 4.2 `PlayerController` (`scripts/presentation/world/player_controller.gd`)

Тонкий адаптер Presentation: `setup(service, player_body, input_adapter, world_scene)`; `update(delta)` читает `input_adapter.world_axis()` → `MoveIntent` `{dx, dy, dt}` → `service.step()` → синхронизирует сцену; при переходе испускает `room_changed(room_model, spawn_id)` и синхронизирует новую позицию; `request_action()` → `service.interact()` → `interaction_completed(result)`. Источник истины позиции — домен; `CharacterBody2D` — представление (физика не управляет движением).

### 4.3 `WorldScreen` (`scripts/presentation/ui/world_screen.gd`)

Экран мира поверх основного UI (Control, full-rect, добавляется в `GameView` последним):
- `SubViewport` `WorldViewport` **640×360**, `canvas_item_default_texture_filter = NEAREST`, `render_target_update_mode = ALWAYS` при открытом мире / `DISABLED` при закрытом; выводится `TextureRect` (`nearest`, `EXPAND_IGNORE_SIZE`) в `view_clip` с целочисленным масштабом и letterbox.
- HUD: название локации (`title_label`), комната (`room_label`), подсказка управления (`hint_label`), подсказка действия (`prompt_label`, например «E — Отдохнуть у костра» / «Кнопка — …»), панель реплики (`dialogue_panel`, фиксированная высота 140 логических px, ширина до 620), кнопка «Назад» (48 px).
- `open_world(context)` / `close_world()`: инстанцирует сцену по `config.scene`, проверяет корень (`Node2D` + `configure`/`apply_room`), при несоответствии освобождает узел и возвращает `last_error="world_scene_invalid"`, не монтируя его в дерево/поток; создаёт `ExplorationService`, монтирует сцену через `WorldHost` в `WorldViewport`, поднимает `PlayerController`, сбрасывает состояние ввода/touch и включает world-режим `InputAdapter`, публикует события `world_opened`, `world_room_entered` (с фактическим `spawn_id`), `world_object_interacted`, `npc_talked`, `world_closed` в `EventBus` сессии (`session.event_bus`); при закрытии сбрасывает touch-касания/ось (`WorldTouchControls.reset_state()`) — «залипшая» ось исключена; обратная связь: заблокированный проход (`blocked_exit` → `blocked_message`/«Проход закрыт.») и отказ `requires_not_met` показываются в панели реплики.
- `_process(delta)`: `controller.update(delta)` + обновление подсказки действия.
- `handle_input_event(event)`: клавиши → `InputAdapter.handle_world_key_event`; касания → `WorldTouchControls.handle_touch_event`.
- `request_action()` — действие (E/Enter/Space/кнопка touch/команда `CMD_WORLD_ACTION`).
- Ввод: клавиатура `WASD`/стрелки, `E`/`Enter`/`Space` — действие, `Esc` — назад; кнопка «Назад» → `close_requested` → `game._close_world()`.

### 4.4 Подключение `WorldHost`, `ScreenStack`, `EventBus` (факт этапа 2A)

- `game.gd` (main.tscn): владеет `screen_stack := ScreenStack.new()` и `world_host := WorldHost.new()`. При старте: `screen_stack.push("main", {}, view.main_screen_node())`.
- Вход в мир: кнопка «В лагерь» в шапке (`view.world_toggle_button`, клавиша `W` в меню, команда `CMD_ENTER_WORLD`); `_open_world()`: `session.load_world_model("camp_foothold")` → `ContentRegistry`/`FloorContentAdapter`/`FloorContentLoader`; ведущий герой — первый герой отряда (Магнус), его authored view — `session.get_authored_hero_view(hero_id)`; `view.world_screen.open_world({...})`; `screen_stack.push("world", {"world_id": "camp_foothold"}, world_screen)` — основной экран меню (`margin`) скрывается стеком.
- Выход: кнопка «Назад» / `Esc` → `world_screen.close_world()` (событие `world_hidden` у `WorldHost`, `detach_host`, освобождение сцены) → `screen_stack.pop()` до `"main"` → `_refresh_ui()`.
- В мире `_unhandled_input` целиком направляется в `world_screen` (меню-клавиши, включая `E`/`S`, не срабатывают); вне мира поведение прежнее.
- Кнопка мира недоступна во время боя (как и хаб).
- **Повторный вход** (этап 3): состояние исследования синхронизируется в сессию (`game.gd._sync_world_state` при взаимодействиях/закрытии/сохранении) и восстанавливается из неё (`ExplorationService.restore_persisted_state` + `GameSession.restore_exploration_into_service`); «В лагерь/Исследовать» открывает сохранённую локацию/комнату/позицию, новая игра — лагерь по умолчанию (`docs/SAVE_SYSTEM_V3.md`).

### 4.5 Ввод: `InputAdapter` + `WorldTouchControls`

- `InputAdapter`: новые константы `CMD_ENTER_WORLD`, `CMD_WORLD_ACTION`, `CMD_WORLD_BACK`; `DEFAULT_KEY_BINDINGS[KEY_W] = CMD_ENTER_WORLD`. World-режим: `set_world_active(bool)`, `world_axis()`, `set_touch_axis(vec)` (клампится к 1, приоритетнее клавиш), `handle_world_key_event(event)`: `W/↑, S/↓, A/←, D/→` — удержание (echo игнорируется, `physical_keycode` приоритетен для нелатинских раскладок), `E/Enter/KeypadEnter/Space` → `CMD_WORLD_ACTION`, `Esc/Backspace` → `CMD_WORLD_BACK`. Старые команды меню (`handle_key_event`) не изменены.
- `WorldTouchControls` (`scripts/presentation/ui/world_touch_controls.gd`, Control): джойстик слева (радиус 56, мёртвая зона 0.15, кноб), кнопка действия справа (радиус 36, подпись «Действие»); `_draw()` круглые зоны; `handle_touch_event(InputEventScreenTouch/ScreenDrag)`: независимые индексы касаний (multi-touch: джойстик + кнопка одновременно), захват с допуском 24 px, `set_touch_axis` в `InputAdapter`, нажатие кнопки → `CMD_WORLD_ACTION`. Раскладка: `layout(available_size)` — углы с отступом 20 px (wide: джойстик (76,644), кнопка (1224,664); compact 800×450: (76,374) и (744,394)). Видимость: `set_touch_enabled(bool)`; по умолчанию включено только на Android/iOS или при `DisplayServer.is_touchscreen_available()`; на десктопе/headless скрыто и неактивно.

---

## 5. Пиксельный технический каркас

### 5.1 Настройки проекта (`project.godot`)

- `rendering/textures/canvas_textures/default_texture_filter=0` (Nearest — значение по умолчанию для CanvasItem),
- `rendering/2d/snap/snap_2d_transforms_to_pixel=true`, `rendering/2d/snap/snap_2d_vertices_to_pixel=true`,
- окно/логический canvas остаётся **1280×720**, `stretch/mode="canvas_items"`, `stretch/aspect="expand"` — существующий адаптивный UI (wide/compact, плотные панели 1280×720) не менялся.
Осознанная правка `tests/test_project_settings.gd`: сохранены прежние проверки (landscape, stretch, main scene) и добавлены проверки nearest/pixel snapping/разрешения UI (**10 проверок вместо 5**, +5). Глобальный nearest — осознанное решение этапа перехода на pixel art (см. `docs/DECISIONS.md`): существующий UI/текст/плейсхолдеры остаются работоспособными (адаптивные тесты зелёные), финальный UI-арт — этап 9; при необходимости отдельным элементам можно задать иной фильтр.

### 5.2 Архитектурное решение: SubViewport 640×360 + целочисленный масштаб

Мир рендерится в отдельный `SubViewport` **640×360** (nearest) и выводится в UI-оверлей `TextureRect` с масштабом, вычисляемым `PixelScale.compute_layout(physical_size)`:
- `scale = floor(min(W/640, H/360))` — **целое** (2 при 1280×720, 1 при 800×450, 3 при 1920×1080, 4 при 2560×1440); при окне меньше 640×360 — дробное уменьшение (fallback, чтобы мир остался виден целиком);
- `draw_size = 640×scale × 360×scale`, `offset = floor((available - draw_size)/2)` — центрированный letterbox (на 800×450: мир 640×360 в позиции (80,45));
- в реальном окне с `stretch canvas_items` логический размер canvas может отличаться от физического (например, 1280×720 логических при окне 800×450): масштаб считается по **физическим пикселям окна** (`Window.size`), затем прямоугольник вывода переводится в логические координаты точным делением на `factor = physical / logical` (`PixelScale.compute_window_layout`, без независимого округления) — на 800×450 мир выводится ровно 640×360 физических пикселей (1:1, без «мыла») с letterbox (80,45); в логических единицах это `(128,72,1024,576)`. В `SubViewport`-тестах (без реального окна) физический размер равен логическому. Ветка реального окна и произвольных `factor` покрыта `tests/test_pixel_pipeline.gd` (`compute_window_layout`), `tests/test_world_ui_flow.gd` (`set_layout_override(800×450/1920×1080)`).
- Почему не менять `viewport_width/height` проекта на 640×360: UI-тесты и плотные панели 1280×720 рассчитаны на текущую логическую сетку, а `canvas_items`+`expand` уже масштабирует UI; мир изолирован в SubViewport — UI и пиксельный мир не конфликтуют (единый выбор — `docs/WORLD_EXPLORATION.md`, `docs/DECISIONS.md` ITDS).
- Сцена мира живёт в координатах 640×360: `Camera2D.zoom = 1`, limits = границы комнаты; HUD/кнопки/диалог — в UI-пространстве поверх `TextureRect` (не масштабируются пиксельным множителем мира).

### 5.3 Ассеты (оригинальные, процедурные)

Тайлсет 128×32 (16 тайлов 16×16), 10 спрайтов окружения; Магнус в мире — authored-комплект H1/H2 (`content/heroes/magnus/sprites/{idle,walk,...}`, 48×48, anchor (24,46)), не процедурный плейсхолдер `ProceduralArt`.

---

## 6. Тесты этапа 2A (факт)

| Набор | Проверок | Покрытие |
|---|---:|---|
| `tests/test_floor_content.gd` (новый) | 133 | реальный контент (env/camp), `validate_all`/`validate_world`, фикстура и 20+ негативных схем (spawn_blocked/out_of_bounds/unknown_tile/unknown_ref/unknown_spawn/bad_ref/file_not_found/bad_persistence_id/bad_type/schema_version/bad_value/duplicate_id), домен на модели, границы загрузчика |
| `tests/test_exploration_control.gd` (новый) | 203 | контракты, 1000 шагов → эталонная позиция, детерминизм, коллизии/скольжение/упор, границы, камера, переходы/blocked_exit/requires_flags, взаимодействия (костёр/доска/указатель/шатёр/смотритель/Врата/повторы/приоритет/requires_not_met), `use_exit`, `snapshot_state`, `restore_position`, границы домена |
| `tests/test_world_scene.gd` (новый) | 144 | структура сцены (TileMapLayer/TileSet 16 px, Y-sort, Props/Interactables/Area2D, StaticBody2D, зоны, Camera2D limits, CharacterBody2D, authored idle/walk 48×48 anchor (24,46)), синхронизация домена, idle/walk через клавиатуру, коллизии, переход комнаты со пересборкой |
| `tests/test_world_input.gd` (новый) | 128 | InputAdapter world-клавиши/команды/меню-совместимость/touch-ось, WorldTouchControls (видимость, раскладка wide/compact, джойстик, мёртвая зона, кламп, multi-touch, slop, адаптер) |
| `tests/test_pixel_pipeline.gd` (новый) | 204 | настройки проекта, константы 640×360/16 px, целочисленный масштаб (1280×720→×2, 800×450→×1 letterbox (80,45), 1920×1080→×3, 2560×1440→×4, fallback), целостность PNG тайлсета/спрайтов/палитры, `AssetLibrary`, стандарт Магнуса 48×48/(24,46)/idle 4/walk 6 |
| `tests/test_world_ui_flow.gd` (новый) | 134 | реальная `main.tscn`: кнопка «В лагерь», ScreenStack main→world→main, WorldHost/SubViewport 640×360, масштаб wide ×2 / compact ×1+letterbox, ввод WASD/E/Esc и блокировка меню-клавиш, взаимодействие и событие EventBus, реальный переход в `room_gate_path` и диалог смотрителя, возврат кнопкой/`Esc`, повторный вход, кнопка недоступна в бою, touch-джойстик/кнопка действия в 800×450 |
| `tests/test_project_settings.gd` (осознанно обновлён) | 10 (5→10, +5) | прежние проверки + nearest/pixel snapping/разрешение UI |
| `tests/test_authored_heroes.gd` (осознанно обновлён) | 285 | фикстура копирует актуальный пак `floors/`+`environments/` (manifest 0.4.0), проверки героев не менялись |

Итоговая базовая линия после этапа 2A — в `docs/DEVELOPMENT_LOG.md` (этап 47) и `README.md` (**65 наборов**). Прочие 59 наборов зелёные без изменений.
**Уточнения после аудита 2A:** в наборы добавлены проверки: коллайдер спавна = доменный `Rect2(x-6,y-10,12,10)` (нижняя граница/над стеной), повреждённый PNG (`bad_asset`), неразмещённые определения `floor.objects`/`floor.npcs`, `map/map.json` vs `floor.json`, `opens_room_ref`/`starts_dialogue_ref`/`schedule.room_ref`, строгие типы `requires`/`grants`/`lines`, fallback-спрайт legacy-героя и повторная конфигурация `WorldScene`, сброс touch при закрытии/повторном открытии мира, `blocked_exit`/`requires_not_met` в панели реплики, фактический `spawn_id` в `world_room_entered`, `PixelScale.compute_window_layout` и переопределение физического размера окна (`set_layout_override`), синхронизация палитры генератора и `env_camp_foothold.json`, отклонение некорректной сцены мира (`world_scene_invalid`), legacy-сейв с миром (fallback-спрайт). Дополнительные проверки `test_floor_content` (+19), `test_exploration_control` (+7), `test_world_scene` (+16), `test_world_input` (+9), `test_pixel_pipeline` (+48), `test_world_ui_flow` (+30).

---

## 7. Факты, ограничения и остаток для 2B

**Факты:**
- `tools/validate_content.gd -- --check` → exit 0: `content_version=0.4.0, kinds=[... heroes, floors, environments ...], heroes=1, floors=1, environments=1, errors=0`.
- `tools/build_world_assets.gd -- --check` → exit 0 (11 файлов); `build_placeholder_assets.gd -- --check` (122 PNG) и `build_hero_assets.gd -- --check` (40 файлов) — exit 0.
- `--import` — exit 0 (PNG/сцены импортированы, `.import`/`.uid` добавлены).
- Headless-сцена `--quit-after 20` на разрешениях по умолчанию, 800×450, 1280×720, 1920×1080 — exit 0 без ERROR/WARNING.
- GUI (реальный запуск в окне, `preview_screenshots/capture_s2a.gd`): `s2a_camp_wide.png`, `s2a_camp_moving.png`, `s2a_camp_interact.png` (реплика смотрителя), `s2a_camp_compact.png` (800×450, scale 1, letterbox (80,45)); сейв владельца не изменён (SHA-256 до/после совпадает; использовался `user://s2a_preview.json`).

**Ограничения (осознанные, этапы 2B+/3+):**
- Состояние исследования (позиция/комнаты/флаги/объекты/встречи/награды/предметы/NPC) сохраняется с этапа 3 (Save v3, `docs/SAVE_SYSTEM_V3.md`); в 2A-разделе выше ограничение историческое; остаются бой из мира (этап 4) и Narrative (этап 8).
- Нет запуска встреч (EncounterRequest/бой) из мира — этап 4; `encounters/`/`rewards/` в схеме и валидаторе поддержаны, у лагеря пусты.
- Нет полноценного Narrative: реплики — `lines`/`repeat_lines` из контента (заглушки, этап 8).
- `floor_001` («Башня Завоевателей — Забытые руины») и 2–3 существа — этап 2B (по концепту владельца; схема уже вмещает 6 зон, механизмы, ловушки, сундуки, двери с условиями, секретные проходы, точку сохранения, элитного стража).
- Смена ведущего героя в мире не реализована в UI (архитектурно заложено: `hero_id`/`hero_view` передаются в `WorldScene`, `snapshot_state` — расширяемо; этап 7/10).
- Touch-управление проверено инъекцией событий в headless (реальное Android-устройство не проверялось — TD-47/TD-19).
- Спрайты Магнуса в мире без направленных вариаций (один набор кадров; `flip_h` для движения влево).
- Legacy/не-authored герой в мире отображается процедурным fallback-спрайтом 24×32 (idle/walk), а не authored-анимациями (у него их нет); `floor_001`/существа — 2B.
- Глобальный `default_texture_filter=0` (Nearest) влияет на все CanvasItem, включая старые плейсхолдеры UI; это осознанный шаг перехода к pixel art (финальный UI-арт — этап 9).
- `Camera2D` в `SubViewport` работает без сглаживания (слежение мгновенное, детерминированное); «плавающие» тайлы на дробном скролле исключены целочисленным разрешением 640×360 и целочисленным масштабом (камера клампится по границам комнаты).

---

## 8. Этап 2B (этап 48, 2027-01-01) — этаж 1 «Башня Завоевателей. Этаж 1 — Забытые руины»

**Статус:** этап 2B директивы V2 выполнен (ветка игры `feature/v2-stage2b-floor-001` от `feature/v2-stage2a-world-foundation`, PR открыт, не слит; ITDS `feature/itds-63-stage2b-floor-001` от `feature/itds-62-stage2a-world-foundation`). Концепт владельца скопирован в `docs/art/floor_001/` (`floor1_concept_1.jpg` — схема с подписями, `floor1_concept_2.jpg` — тайлмап; `README.md` — источник/статус; `docs/art/.gdignore`, в экспорт не входит).

### 8.1 Контент этажа `content/floors/floor_001/`

- `floor.json`: `kind`/`type` = `tower_floor`, название «Башня Завоевателей. Этаж 1 — Забытые руины», описание по концепту, `difficulty {tier: 2, party_size_min: 1, party_size_max: 5, level_hint: [1, 5]}`, `links {parent_ref/previous_ref: floors/camp_foothold, next_ref: null, exits: exit_to_camp}`, `config {environment_ref: environments/env_tower_floor_001, theme: tower_floor_001, tile_size: 16, scene: res://scenes/world/floor_001.tscn}`, 7 комнат, 19 объектов, 3 встречи, 7 наград, `entry_point` = `room_entrance_hall`/`spawn_from_camp`.
- **6 основных локаций + скрытый тайник** (`rooms/`, 16 px тайлы; размеры от 16×12 до 34×26 тайлов):
  | Локация | room_id | Размер | Содержимое |
  |---|---|---|---|
  | Входной зал | `room_entrance_hall` | 30×22 | разрушенная арка (низ), следы древнего лагеря (`object_camp_remains`), золотой круг, факелы/знамёна; выход в коридоры (верх) и в лагерь (низ, `to_floor_ref: floors/camp_foothold`) |
  | Разрушенные коридоры | `room_ruined_corridors` | 34×26 | хаб: Кристалл памяти (`object_save_crystal`), сундук (`object_chest_corridors`), ловушка-шипы (`object_trap_corridor` + зона `trigger_trap_corridor`), патруль (`trigger_patrol_corridors`), выходы в Учебный зал (запад) и к мосту (восток), выход в Входной зал (юг) |
  | Учебный зал | `room_training_hall` | 26×22 | манекены, малый механизм (`object_gear_alpha`), надпись (`object_training_inscription`), сундук (`object_chest_training`), учебная ловушка (`object_trap_training` + `trigger_trap_training`), серьёзная встреча (`trigger_training_encounter`) |
  | Механический мост | `room_mechanical_bridge` | 28×24 | канал с водопадом, мост, рычаг (`object_gear_beta`, требует `gear_alpha_on`, даёт `bridge_extended`), табличка-подсказка (`object_bridge_hint`), закрытая дверь Архива (`object_closed_door`, требует `bridge_extended`), выход в Архив требует `bridge_extended` (иначе `blocked_message`) |
  | Архив Башни | `room_archive` | 30×24 | 4 записи о первых покорителях/учебном комплексе/стражах/Хранителе (`object_archive_note_1..4`), сюжетный триггер `trigger_archive_discovery` (флаг `archive_discovered`), ящик (`object_chest_archive`), потайная стена (`object_secret_wall` → `secret_passage_open`), выход в тайник требует `secret_passage_open`, выход в Зал Хранителя |
  | Зал Хранителя | `room_guardian_hall` | 30×26 | арена с золотым кругом/печатью, статуя Хранителя, триггер элитной встречи (`trigger_ruin_keeper`), Печать Хранителя (`object_guardian_seal`, требует `guardian_defeated`, даёт `floor_001_completed` + награду `reward_floor_clear`) |
  | Тайник Архива (секрет) | `room_secret_vault` | 16×12 | скрытая комната за потайной стеной: сундук с элитной добычей (`object_chest_secret_vault`, экипировка-заглушка + золото) |
- **Головоломка «Механический мост» (детерминированная, решаемая):** `object_gear_alpha` (Учебный зал) → флаг `gear_alpha_on`; `object_gear_beta` (Механический мост) требует `gear_alpha_on` → флаги `gear_beta_on`, `bridge_extended` + награда `reward_bridge_puzzle`; выход `exit_to_archive` и дверь Архива требуют `bridge_extended`. До решения Архив/Зал Хранителя/тайник недостижимы (проверено тестом достижимости и доменным тестом `requires_not_met`/`blocked_exit`). Подсказки — в текстах `object_gear_alpha`, `object_training_inscription`, `object_bridge_hint`.
- **Сундуки (4, одноразовые, разные награды):** `reward_corridors_chest` (35 золота), `reward_training_chest` (Синий кристалл + 15 золота), `reward_archive_chest` (Книга первых покорителей), `reward_secret_chest` (Клинок руин — заглушка экипировки + 50 золота); плюс `reward_bridge_puzzle` (20 золота + флаг), `reward_guardian` (80 золота + Печать Хранителя + флаг), `reward_floor_clear` (25 золота + `floor_001_cleared`). Схема `rewards/<id>.json`: `entries[]` из `{gold}`, `{flag}`, `{item {id, name, quantity, category}}` — расширение валидатора обратно-совместимо (`category`: loot/crystal/book/equipment).
- **Ловушки:** объекты `object_trap_corridor`/`object_trap_training` (action `toggle`, флаги `trap_corridor_disarmed`/`trap_training_disarmed`) + зоны `kind: trap` с `skip_if_flags`, `grants.flags`, `message`, `once`. Срабатывание/обезвреживание — сообщение в панели и события `world_trap_triggered`; без боевой смерти/HP (полный эффект — этап 4/6).
- **Точка сохранения:** `object_save_crystal` (`interaction.save_point: true`) → событие `world_save_point` + `GameSession.save_progress()` (полная персистентность исследования — этап 3).
- **Секрет:** `object_secret_wall` (action `open`, `secret_passage_open`) → выход `exit_to_secret` в `room_secret_vault` (иначе `blocked_message`).
- **Встречи (EncounterRequest-совместимые данные):** `encounter_patrol_corridors` (Патруль стражей, 2× `creatures/ruin_sentinel` вариант `patrol`, уровень 2), `encounter_training_hall` (Учебный полигон, `training_automaton` вариант `stone_guard` + `ruin_sentinel`, уровень 3), `encounter_ruin_keeper` (Хранитель руин, `ruin_keeper` вариант `keeper`, уровень 5; `on_victory {flags: [guardian_defeated], reward_ref: reward_guardian, floor_cleared: true}`). Валидатор проверяет `creature_ref` (файл существа), `variant` (существует в `variants[]` существа), `count` 1..12, `level` 1..99, `on_victory.flags/reward_ref/floor_cleared`.
- **Следы лагеря/лор:** `object_camp_remains` (Входной зал, флаг `found_camp_remains`), 4 записи Архива (оригинальные короткие тексты, флаги `read_archive_note_1..4`), надписи Учебного зала и моста.
- **Лагерь:** `object_gate` теперь `action: enter`, `travel_to: floors/floor_001` (вместо заглушки 2B); `camp_foothold/floor.json` `links.exits[exit_to_tower].to_floor_ref = floors/floor_001`; `exit_to_camp` из Входного зала возвращает в лагерь. Фактическая семантика прибытия: при первом переходе (новый сервис лагеря) применяется `to_spawn_id = spawn_from_gate` (спавн входной комнаты лагеря); при возврате в лагерь в рамках того же визита `ExplorationService` лагеря переиспользуется, поэтому сохраняются его комната и позиция (см. §8.4, `game.gd._open_world_floor`).

### 8.2 Существа `content/creatures/` (2B)

- `CreatureContentLoader` (`scripts/infrastructure/content/creature_content_loader.gd`) + тонкий адаптер `CreatureContentAdapter` (kind `creatures` в `ContentRegistry`, зарегистрирован в `GameSession` и `tools/validate_content.gd`); `GameSession.load_creature_model(id)`, `get_creature_ids()`.
- Схема `creature.json` (schema 1): `id`, `name`, `description`, `type` (`construct/guardian/spirit/beast/undead/elemental/boss`), `origin`, `level` 1..99, `stats {hp, attack, defense, speed}`, `traits[]`, `abilities[] {id, name, description, type}`, `tactical_preferences {targeting, engagement, aggression}`, `behavior {patrol, aggro_radius_px, idle_behavior}`, `variants[] {id, name, level, stat_multiplier, is_elite, is_boss, flags}`, `visuals {sprite, frame_size {width:48, height:48}, anchor {x:24, y:46}}`, `sounds`, `rpg_ref` (опционально). Варианты/элита/босс — данными, без копий кода; общий движок ИИ существ — этап 6.
- Существа: `ruin_sentinel` «Страж-автоматон» (construct, уровень 2; варианты `patrol`, `veteran` (элита)), `training_automaton` «Учебный автоматон» (guardian, уровень 3; варианты `stone_guard` «Каменный страж», `instructor` (элита)), `ruin_keeper` «Хранитель руин» (boss, уровень 5; варианты `keeper`, `true_keeper` (босс/элита)).
- Спрайты существ: по одному idle-кадру 48×48 PNG на вид (`content/creatures/<id>/sprites/idle.png`, anchor (24,46), прозрачный фон) — обоснование: в 2B существа используются в данных встреч/каталоге и для будущего боя; покадровые анимации и боевое применение — этап 4/5 (стандарт кадров 48×48 совпадает с authored-героями).

### 8.3 Окружение `env_tower_floor_001`

- `content/environments/env_tower_floor_001.json`: тайлсет 16 px 8×4 (32 тайла: пол/трещины/мох/тёмный пол/кирпич/руны/золото, вода/глубокая вода/водопад/пена/пропасть/мост/канаты/ступени, стены/мох/трещины/верх стены/колонна/знамя/рунная стена, ковры/мох-пол/листва/лианы/край пропасти/золотая плитка/тьма), 21 спрайт (arch, banner, torch, star_circle, waterfall, gear_mechanism, lever, closed_door, chest, save_crystal, blue_crystal, spike_trap, secret_wall, guardian_seal, statue_keeper, archive_shelf, training_dummy, camp_remains, note_scroll, rubble, pillar), палитра 47 цветов; всё сгенерировано детерминированно `tools/build_world_assets.gd` (`-- --check`: 36 файлов = 11 лагеря + 25 новых: тайлсет + 21 спрайт окружения + 3 спрайта существ).
- Палитра синхронизирована с генератором: блок `# TOWER_ASSETS_BEGIN … # TOWER_ASSETS_END`; `test_pixel_pipeline` проверяет палитры лагеря и Башни раздельно (осознанное обновление теста).

### 8.4 Расширения загрузчика/домена/UI (обратно-совместимые)

- `FloorContentLoader`: `interaction.grants.reward_ref` (ссылка на `floors/<floor>/rewards/<id>`), `interaction.travel_to` (`floors/<id>`, переход при взаимодействии), `interaction.save_point` (bool); триггеры `kind: trap` (+`message`, `grants.flags`, `skip_if_flags`, `ref` на объект с `type: trap`), `story`/`secret` (story-подобное событие; `skip_if_flags`/`message`/`grants.flags`), строгие типы `once` (bool), уникальность `id` триггеров/выходов/`links.exits`; `difficulty`/`links` (опционально, с валидацией); расширенная валидация `encounters` и `rewards`; перекрёстные проверки членства: `reward_ref`/`on_victory.reward_ref` — в `floor.rewards`, `travel_to`/`to_floor_ref` — в индексе `floors`, `creature_ref` — в индексе `creatures` (файл+индекс), `variant` — в `variants[]` существа, межэтажный `to_spawn_id` — в спавнах входной комнаты целевой локации. Модель этажа дополнена `difficulty`, `links`.
- `ExplorationService`: результаты шага/взаимодействия дополнены `encounter_requested`, `trap_triggered`, `story_triggered`, `travel_to`, `save_point`, `grants.reward_ref`; `skip_if_flags` применяется ко всем видам триггеров; однократные триггеры/встречи в `_triggered_triggers`/`_encounter_states` (в `snapshot_state` добавлены `triggers`, `encounters`), `mark_encounter_cleared()`, `mark_encounter_triggered()`, `encounter_states()`, `trigger_states()`, `encounter_model()`, `reward_model()`. Существующее поведение и детерминизм 1000 шагов сохранены.
- `WorldScreen`: сигналы `travel_requested`, `save_requested`, `encounter_requested`, `reward_requested`; обработка `encounter_requested` (заглушка-панель «…бой станет доступен на этапе 4» + событие `encounter_requested` в `EventBus`), `world_trap_triggered`, `world_story_event`, `world_save_point`; переиспользование `ExplorationService` (`context.service`) для сохранения состояния этажа в рамках визита; `open_world` валидирует и готовит новый мир до закрытия старого (ошибки перехода не рушат текущий мир; `travel_requested` при ошибке показывает уведомление); `append_notice`, `apply_flags`, `current_service`; `world_room_entered` несёт фактический `spawn_id` (или пусто при возврате в сохранённую комнату); HUD: название этажа (title_label), название комнаты (room_label), подсказка действия, панель текста/записей, уведомления о наградах/ловушках/встречах; wide 1280×720 и compact 800×450 + touch.
- `game.gd`: `_open_world_floor(floor_id, spawn_id, service_override, from_travel)`, `_on_world_travel_requested`, `_on_world_save_requested`, `_on_world_reward_requested`, `_on_world_encounter_requested`, `complete_world_encounter(encounter_ref)` (тестовый API 2B: завершение встречи без боя; синхронизирует домен `mark_encounter_cleared`, при `already_cleared` идемпотентно применяет `on_victory`-флаги к домену текущего мира), in-memory `_world_services` (состояние этажей переживает переходы лагерь↔этаж↔комнаты в рамках одного визита; закрытие мира в меню сбрасывает исследование; полное сохранение — этап 3).
- `GameSession`: in-memory журнал мира (`world_items`, `_world_reward_claims`, `_world_encounter_clears`; сбрасывается при `load_or_create`/новой игре), кэш нормализованных моделей этажей на сессию (`_world_model_cache`; ошибки не кэшируются; сбрасывается в `load_or_create`), `apply_world_reward(reward_ref)` (золото/флаги/предметы однократно на сессию, int32-guard `gold_limit` без пометки claimed, событие `world_reward_granted`), `complete_world_encounter(encounter_ref)` (флаги `on_victory`, награда, `floor_cleared`, событие `world_encounter_completed`; при невыданной награде кроме `already_claimed` встреча не помечается пройденной — `reward_failed`; `already_cleared` возвращает `flags`/`floor_cleared`), `get_world_items()`, `world_reward_claimed()`, `world_encounter_cleared()`. Награды применяются application-слоем (без domain→UI).
- `game.gd` тестовый API завершения этажа: `complete_world_encounter("floors/floor_001/encounters/encounter_ruin_keeper")` → `guardian_defeated`, `reward_guardian`, `floor_cleared`; затем `object_guardian_seal` → `floor_001_completed` + `reward_floor_clear`, сообщение о завершении этажа. В 2B без реального боя — честная заглушка (бой — этап 4).
- `scenes/world/floor_001.tscn` — сцена на том же `world_scene.gd` (без копипасты логики; базовый тип сцены мира переиспользуется для любого этажа из `ContentRegistry`).

### 8.5 Тесты и проверки 2B (факт)

- Новые наборы: `tests/test_creature_content.gd` (**178**), `tests/test_floor_001_content.gd` (**351**), `tests/test_floor_001_flow.gd` (**226**). Осознанные обновления существующих: `test_floor_content` (134: индексы включают `floor_001`/`env_tower_floor_001`, Врата `enter` + `travel_to`, фикстура существ для `creature_ref`), `test_exploration_control` (204: Врата `enter`/`travel_to`), `test_pixel_pipeline` (204: палитры лагеря/Башни раздельно по маркерам генератора, без двойного счёта проверок), `test_authored_heroes` (285: фикстура копирует `creatures/`, сохраняет/восстанавливает `creatures/index.json`).
- Полный прогон всех `tests/test_*.gd`: **68 наборов — 23347 passed, 0 failed, все exit 0** (было 65 / 22590 на 2A; см. фактическую базовую линию в `docs/DEVELOPMENT_LOG.md`, этап 48).
- `tools/validate_content.gd -- --check` → exit 0 (`content_version=0.5.0, heroes=1, floors=2, environments=2, creatures=3, errors=0`); `tools/build_world_assets.gd -- --check` → exit 0 (36 файлов); `build_placeholder_assets -- --check` (122), `build_hero_assets -- --check` (40) → exit 0; `--import` → exit 0; headless-сцена 1280×720 / 800×450 / 1920×1080 (`--quit-after 3`) — exit 0 без ERROR/WARNING; `git diff --check` — чисто.
- GUI Windows (реальный запуск, `preview_screenshots/` не коммитятся): `s2b_entrance.png`, `s2b_corridors.png`, `s2b_training.png`, `s2b_bridge_puzzle.png`, `s2b_archive.png`, `s2b_guardian_hall.png`, `s2b_compact.png` (800×450, world 640×360 1:1 + letterbox); сейв владельца `save_v1.json`/`.bak` временно откладывался и восстановлен (SHA-256 до/после совпадает).
- Независимый read-only аудит diff — см. `docs/DEVELOPMENT_LOG.md` (этап 48).

### 8.6 Ограничения и следующий шаг

- Бой из мира не подключён (этап 4): встречи дают событие `encounter_requested`, панель-заглушку и тестовый API `complete_world_encounter`; награды/флаги встреч применяются application-слоем.
- Ловушки не наносят урон (этап 4/6): срабатывание/обезвреживание — флаги, сообщение, событие.
- **Персистентность (этап 3, выполнено):** состояние исследования/наград/встреч/предметов/NPC сохраняется в секции `exploration`/`npcs` схемы v3 (`docs/SAVE_SYSTEM_V3.md`): позиция/комната/локация, флаги, объекты, встречи, триггеры, награды/сундуки (`reward_claims`), предметы (`world_items`), NPC (`npcs`), поверх прежних 12 полей v2. При перезапуске «В лагерь/Исследовать» открывает сохранённую локацию/комнату/позицию; повторный сундук не даёт награду. Историческое ограничение 2B (v2-сейв сохранял только золото, журнал наград/встреч и `world_items` терялись) снято; миграция `2→3` сохраняет прежние данные без потерь.
- ИИ существ/покадровые анимации существ в бою — этап 4/6; `rpg_ref` существ не заполнен (боевая связка — этап 4/5).
- Следующий этап — **этап 4 «Связка исследования и боя»** (EncounterRequest → бой → EncounterResult → последствия → возврат в комнату/позицию; секция `exploration`/`encounters` уже готова).

### 8.7 Аудит 2B (независимый read-only `auditor`) и исправления

- **Critical/High:** нет.
- **M-1 (золото мира в v2-сейве без журнала наград):** задокументировано как известное ограничение 2B до Save v3 (§8.6) и зафиксировано тестом `test_floor_001_flow.gd` (v2-сейв сохраняет золото, журнал наград/встреч in-memory сбрасывается при загрузке; закрывается этапом 3).
- **M-2 (синхронизация домена при завершении встречи):** `game.gd.complete_world_encounter` синхронизирует домен (`ExplorationService.mark_encounter_cleared`), а при `already_cleared` идемпотентно применяет `on_victory`-флаги к домену текущего мира; `GameSession.complete_world_encounter` возвращает `flags`/`floor_cleared` и при `already_cleared`; тесты wide/application.
- **M-3 (членство ссылок):** `FloorContentLoader` проверяет `reward_ref`/`on_victory.reward_ref` в `floor.rewards`, `travel_to`/`to_floor_ref` в индексе `floors`, `creature_ref` в индексе `creatures`, `variant` в `variants[]`; негативные фикстуры добавлены.
- **M-4 (межэтажный `to_spawn_id`):** валидируется существование спавна в входной комнате целевой локации (`unknown_spawn`); документация уточнена: при переиспользовании сервиса visited-этажа позиция/комната сохраняются, при первом входе применяется `to_spawn_id`/`entry_point`; при неизвестном спавне в рантайме — уведомление.
- **L-1 (строгость `CreatureContentLoader`):** типы `tactical_preferences.*`, `behavior.aggro_radius_px`/`idle_behavior`, `variants[].level` валидируются (`bad_type`/`bad_value`, целочисленность); негативные тесты.
- **L-2 (триггеры):** `skip_if_flags` применяется ко всем видам; `kind: secret` обрабатывается как story-подобное событие; `once` — строго bool; уникальность `id` триггеров/выходов/`links.exits`; `trap.ref` обязан ссылаться на объект `type: trap`.
- **L-3 (ошибки перехода):** `WorldScreen.open_world` валидирует модель/сцену/инстанс до закрытия старого мира; ошибка перехода показывает уведомление в мире.
- **L-4 (отказ награды):** `gold_limit` не помечает награду полученной; `complete_world_encounter` при невыданной награде (кроме `already_claimed`) возвращает `reward_failed` и не помечает встречу пройденной; тесты.
- **L-5 (`WorldScreen`):** сообщение о блокировке дополняет сообщение триггера (не перетирает); `world_room_entered` несёт фактический `spawn_id` (пусто при возврате в сохранённую комнату).
- **L-6 (производительность):** кэш нормализованных моделей этажей на сессию (`GameSession._world_model_cache`; ошибки не кэшируются; сброс в `load_or_create`).
- **L-7/L-8 (документация/валидация):** обновлены §2.7/§8.1/§8.4/§8.6; `CreatureContentLoader` берёт только новые ошибки реестра; добавлены проверки `once`, дублей id, `trap.ref` и межэтажного спавна.
- **Итог после исправлений:** новые наборы `test_creature_content` 178, `test_floor_001_content` 351, `test_floor_001_flow` 226; полный прогон — **68 наборов — 23347 passed, 0 failed, все exit 0**.

### 8.8 Этап 3 — персистентность исследования (Save v3, выполнено)

- **Схема:** `docs/SAVE_SYSTEM_V3.md`; `SaveMigrations.LATEST_SCHEMA_VERSION = 3`, миграция `2→3` без потерь. Секция `exploration` хранит `location_ref/room_ref/position/facing/leader_hero_id/visited_locations/rooms/objects/encounters_done/flags/discovered/triggers/encounters/reward_claims/world_items`; `npcs` — `met/talk_count` по `persistence_id`; `world_seed`, `content_version`, `narrative`, `presentation`. Неизвестные id контента не удаляются (структурная валидация); неизвестная текущая локация → безопасный fallback в лагерь с сохранением остальных записей и записью уведомления в журнал; неизвестная комната текущей локации → комната входа/спавн по умолчанию.
- **Домен/application:** `ExplorationService.restore_persisted_state(state, npc_states)` применяет флаги (мировые)/комнаты/объекты/встречи/триггеры/discovered только своей локации (`floors/<floor_id>/...`), NPC-счётчики и `encounters_done` (очищенные встречи восстанавливаются в домен даже без записи в `encounters`); `GameSession.capture_exploration`/`restore_exploration_into_service`/`get_world_resume_floor_id`/`_refresh_exploration_ledger_state` — мост между живым сервисом и канонической секцией (журналы `_world_reward_claims`/`_world_encounter_clears`/`world_items` синхронизируются в `reward_claims`/`encounters_done`/`world_items`). `game.gd`: `_sync_world_state` (событие `world_object_interacted`, включая NPC; переходы, сохранение, закрытие), `_autosave_world` (переходы между локациями, награды, завершение встречи; ошибка записи сообщается в журнал/панель мира), точка сохранения `object_save_crystal`, продолжение с сохранённой локации/комнаты/позиции; `ContentRegistry.content_version()` ограничен 32 символами (согласовано с полем сейва).
- **Проверки:** новые `tests/test_save_v3_migration.gd` (332) и `tests/test_world_persistence.gd` (168: headless E2E с перезапуском, v2-сейв, неизвестные id/локация/комната, `encounters_done`, NPC Бранн, ошибка автосохранения); обновлены `test_floor_001_flow` (234), `test_world_ui_flow` (137), `test_save_*`, `test_*_persistence`, `test_content_registry` (239); полный прогон — **70 наборов, 23948 passed, 0 failed**; GUI Windows `preview_screenshots/s3_save_crystal.png`, `s3_after_reload_floor.png`, `s3_loaded_camp.png` (не коммитятся; сейв владельца восстановлен, SHA-256 совпал); независимый read-only аудит diff — findings исправлены (см. `docs/DEVELOPMENT_LOG.md`).

---

## 9. Этап 4 (этап 50, 2027-01-01) — связка исследования и боя

- **Триггер → бой:** зона/объект встречи (`ExplorationService`) формирует `encounter_requested`; `WorldScreen` публикует событие и сигнал; `game.gd.start_world_encounter(payload)` строит `EncounterRequest` (контент встречи + `content/creatures`, `EncounterBuilder`, `attempt = attempts+1`, seed `SeedPolicy.encounter_seed_for`), приостанавливает/скрывает мир (`WorldScreen.set_world_paused(true)`), кладёт боевой экран `ScreenStack.push("battle", main_screen_node)` поверх мира (сцена/сервис/позиция мира не освобождаются), запускает `BattleManager.setup(..., request.enemies)` (явный roster существ контента; legacy-путь меню не изменён), публикует `EventBus.encounter_started`.
- **Бой:** существующий тиковый `BattleManager` (без позиций — этап 5), арена `BattleArena` показывает существ контента (PNG `content/creatures/<id>/sprites/idle.png` через `AssetLibrary.texture_from_path`, fallback по имени), события несут `creature_id`/`variant`/`enemy_id`; ввод мира отключён, меню-команды заблокированы (кроме управления боем/сохранения/подтверждения возврата).
- **Завершение:** `game._finish_world_battle(victory)` собирает `EncounterResult` (раунды, seed, attempt, party/enemies с идентичностью, события, расходники) → `GameSession.apply_encounter_result` (`BattleOutcomeApplier`): победа — награды/flags/`encounters_done`/`cleared`, `floor_cleared`, XP/уровни, миссии `battle_victory`, Character Life `encounter_victory` (`event_id = encounter:<ref>:battle:win[:attempt]`), `attempts`; поражение — без наград/потери героев, Character Life `encounter_defeat`, встреча остаётся для повтора (`mark_encounter_failed`, `cleared=false/triggered=false`, `attempts+1`), для зонового триггера домен откатывает позицию к точке входа комнаты (`enter_room` → первый спавн). Синхронизация `_sync_world_state` + автосохранение (`_autosave_world`), баннер результата на арене, кнопка «Вернуться в мир».
- **Возврат:** Enter/кнопка/`game.continue_world_after_battle()` → `ScreenStack.pop()` → `WorldScreen.resume_after_battle(message)`: мир возобновляется на той же комнате/позиции (при поражении — точка входа), сообщение об итоге/наградах показывается в панели мира и журнале. Побеждённая встреча больше не триггерится (в т.ч. после загрузки v3); поражение можно повторить (attempt+1 → новый детерминированный seed).
- **Хранитель руин:** победа даёт `guardian_defeated`, `floor_cleared`, награду `reward_guardian` (+80 золота, «Печать Хранителя»), далее объект `object_guardian_seal` — `floor_001_completed` + `reward_floor_clear` (+25 золота), как в 2B.
- **Сохранение v3:** новых версий схемы нет; `exploration.encounters[ref]` дополнено аддитивным `attempts` (int ≥ 0, валидируется `SaveManager`), `encounters_done`/`flags`/`reward_claims`/`world_items` — как в этапе 3.
- **Тесты:** `test_encounter_contracts` (129), `test_battle_outcome` (138), `test_encounter_trigger` (122), `test_vertical_slice_flow` (76); осознанные обновления `test_floor_001_flow` (248: реальный бой вместо заглушки «этап 4»), `test_world_persistence` (175: бой Учебного зала + attempts), `test_save_v3_migration` (344: invalid/valid `attempts`). Полный прогон — **74 набора / 24 446 passed / 0 failed**.
- **Ограничения:** позиционность/ИИ существ и приказы — этап 5/6; глубина памяти/целей — этап 6; ловушки без урона; retreat/aborted обрабатываются как поражение без потерь. Следующий приоритет по запросу владельца — пространственное лобби/гильдия «Приют Подножия» (этап 7a), затем этап 5. Подробности — `docs/ENCOUNTER_COMBAT_LINK.md`.

---

## 10. Этап 7a (этап 51, 2027-01-01) — пространственный хаб «Приют Подножия» (вид сверху)

- **Локация:** `camp_foothold` расширен до 4 комнат: `room_camp_center` «Площадь Приюта»
  (Костёр, Указатель, Шатёр отряда `hub_barracks`, Доска заказов `hub_mission_board`,
  Круг Призыва `hub_summon_circle`; выходы `exit_north`/`exit_west`/`exit_east`),
  `room_gate_path` (Врата `hub_tower_gate` → `floors/floor_001`, Бранн), новая
  `room_tavern_market` «Таверна и лавка» (таверна `hub_tavern`, лавка `hub_merchant`),
  новая `room_craft_row` «Ремесленный ряд» (кухня/кузница/мастерская/лазарет —
  `hub_kitchen`/`hub_forge`/`hub_workshop`/`hub_infirmary`). 12 объектов (7 новых),
  9 новых спрайтов окружения (всего 19), палитра лагеря без изменений;
  `tools/build_world_assets.gd -- --check` — 45 файлов.
- **Схема/валидатор:** у объектов необязательное поле `hub_location_id`
  (`ALLOWED_OBJECT_TYPES` + `building`); `ExplorationService.interact()` возвращает
  `hub_location_id` в результате; `config.hub_coverage: true` включает в
  `FloorContentLoader` проверку покрытия всех 10 точек `data/hub_locations.json`
  ровно по одному разу и достижимости (BFS по тайлам с коллайдером игрока 12×10:
  точки в радиусе 40 px, переходы/комнаты) — коды `duplicate_hub_location`,
  `hub_location_missing`, `unknown_ref`, `hub_location_unreachable`,
  `exit_unreachable`, `hub_unavailable`, `bad_type`/`bad_id`.
- **Взаимодействие:** `WorldScreen` публикует `world_hub_location_used`/сигнал
  `hub_location_requested`; `game.gd._on_world_hub_location_requested` отмечает
  посещение (`visit_hub_location`, `hub_state`, первый визит в журнал, тихое
  сохранение) и открывает панель точки (legacy-диорама) поверх приостановленного
  мира; кнопки панели — существующие команды. Врата не открывают панель — объект
  выполняет `travel_to: floors/floor_001` (посещение фиксируется). Закрытие панели
  возобновляет мир на той же позиции. «Хаб»/H/«В лагерь» открывают пространственный
  хаб; legacy-диорама — `CMD_HUB_PANEL` (P).
- **Актёры:** `WorldScene` размещает героев (кроме ведущего) и обывателей по
  `schedule` у объектов своего `location_id` (детерминированные слоты, 24×32
  спрайты nearest, idle/walk 2 кадра, патруль ±8 px, `advance_actors`), пузыри
  `ActorBubbleLayer` (реплики/события дня, лимит 3, TTL 4.5 с), разговор с актёром
  по «Действию» (`world_actor_talked`). После «Дня гильдии» расписание/актёры
  обновляются; без граждан/работников актёров нет (fallback).
- **Сохранение:** схема v3 без изменений — позиция/комната в `exploration`,
  посещения/`last_location` в `hub`.
- **Тесты:** новые `test_spatial_hub_content` (194), `test_spatial_hub_flow` (235),
  `test_spatial_hub_actors` (73); осознанные правки `test_floor_content`,
  `test_pixel_pipeline`, `test_world_scene`, `test_world_ui_flow`, `test_hub_lobby`.
  Подробности — `docs/SPATIAL_HUB.md`, `docs/DEVELOPMENT_LOG.md` (этап 51).
