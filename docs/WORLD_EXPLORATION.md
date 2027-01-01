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
| `room_gate_path` «Тропа к Вратам» | 44×26 тайлов (704×416 px) | `spawn_from_camp` (372,164) | `exit_south` (320,392,64,24) → `room_camp_center`/`spawn_from_gate` | Врата Башни (inspect — заглушка «этаж 1 … этап 2B»), NPC смотритель Бранн (talk; 2 реплики + повтор; флаг `met_gatekeeper`); каменная площадка, 5 деревьев, 2 камня, 6 секций забора |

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
- **Повторный вход** создаёт свежее состояние исследования (in-memory; сохранение — этап 3).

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
- Состояние исследования (позиция/комнаты/флаги/объекты) не сохраняется — этап 3 (схема v3; `snapshot_state()` уже готов по форме); повторный вход в лагерь сбрасывает состояние.
- Нет запуска встреч (EncounterRequest/бой) из мира — этап 4; `encounters/`/`rewards/` в схеме и валидаторе поддержаны, у лагеря пусты.
- Нет полноценного Narrative: реплики — `lines`/`repeat_lines` из контента (заглушки, этап 8).
- `floor_001` («Башня Завоевателей — Забытые руины») и 2–3 существа — этап 2B (по концепту владельца; схема уже вмещает 6 зон, механизмы, ловушки, сундуки, двери с условиями, секретные проходы, точку сохранения, элитного стража).
- Смена ведущего героя в мире не реализована в UI (архитектурно заложено: `hero_id`/`hero_view` передаются в `WorldScene`, `snapshot_state` — расширяемо; этап 7/10).
- Touch-управление проверено инъекцией событий в headless (реальное Android-устройство не проверялось — TD-47/TD-19).
- Спрайты Магнуса в мире без направленных вариаций (один набор кадров; `flip_h` для движения влево).
- Legacy/не-authored герой в мире отображается процедурным fallback-спрайтом 24×32 (idle/walk), а не authored-анимациями (у него их нет); `floor_001`/существа — 2B.
- Глобальный `default_texture_filter=0` (Nearest) влияет на все CanvasItem, включая старые плейсхолдеры UI; это осознанный шаг перехода к pixel art (финальный UI-арт — этап 9).
- `Camera2D` в `SubViewport` работает без сглаживания (слежение мгновенное, детерминированное); «плавающие» тайлы на дробном скролле исключены целочисленным разрешением 640×360 и целочисленным масштабом (камера клампится по границам комнаты).
