# Архитектура — INFINITE TOWER

**Обновлено (этап 0, 2027-01-01):** актуализировано под **FINAL V2 DEVELOPMENT DIRECTIVE** (решение владельца, §10 «Архитектурные слои») и `docs/CONCEPT_V2.md`.
**Состав документа:**
- **Часть I (§1–§9)** — целевая архитектура V2: 10 слоёв, границы, контракты и интерфейсы, поток управления, карта существующих классов, план постепенной декомпозиции `GameSession`/`game.gd`. Это **цель**: ничего из нереализованного не считается существующим (факт — `docs/CONCEPT_ALIGNMENT_AUDIT.md`).
- **Часть II** — прежняя «Архитектура v2.0» (слои прототипа и хронология этапов 0–41). Она остаётся фактическим описанием текущего кода; при расхождении с Частью I приоритет у Части I как цели развития.

Код на этапе 0 не менялся. Связанные документы: `docs/CONTENT_ARCHITECTURE.md` (Content System), `docs/ROADMAP_V2.md` (этапы 0–10 и вертикальный срез), `docs/TECHNICAL_SPEC.md` (требования), `docs/TECHNICAL_DEBT.md` (TD-54+).

---

# Часть I. Целевая архитектура V2

## 1. Принципы и границы слоёв

1. **Слои (директива §10):** RPG Identity, Character Life, Autonomous Character AI, Combat Simulation, Exploration, Guild Life, Narrative, Content System, Save System, Presentation.
2. **Существующие классы декомпозируются и переиспользуются**, а не переписываются: ядро (RPG-каталоги и модели, Character Life, детерминированные доменные сервисы, боевые механики и сохранения) сохраняется; новые слои (Exploration, Narrative) и инфраструктура (Content System, Save System v3) добавляются рядом и подключаются постепенно через адаптеры.
3. **Без масштабного рефакторинга без функциональной необходимости**: перенос класса/методов допускается, когда он требуется очередным этапом (мира, сохранений, боя, ИИ, Narrative), и сопровождается зелёной регрессией всех наборов.
4. **Правила зависимостей (цель):**
   - `Presentation` (UI, сцены мира, форматтеры, визуал/аудио) → `Application` (контроллеры, сценарии, мапперы view-данных) → `Domain` + `Content System` + `Save System`.
   - `Domain` (RPG Identity, Character Life, Autonomous AI, Combat Simulation, Exploration-правила, Guild Life, Narrative-правила) — **чистые `RefCounted`**, детерминированные, без `Node`, `FileAccess`, UI, сети, часов и скрытого RNG; вход не мутируется (или мутация — только через явный сервис/результат).
   - `Content System` — только данные и валидация; ничего не знает о доменных классах; отдаёт копии/только-чтение.
   - `Save System` — DTO/словари и миграции; не хранит ссылки на `Node`; единственная точка изменения постоянных состояний героев/мира — `SaveApplier`/application-сервисы.
   - `Chart`/`Autonomous AI` получает **снимок состояния** (контекст) и seed; не читает сцену/UI/файлы.
   - `Narrative` — данные + детерминированный сервис условий/эффектов; Presentation показывает сцены; эффекты применяются через application (`NarrativeEffectsApplier`) к Character Life/флагам/журналу.
5. **Композиция:** без автозагрузок (autoload). Корневой контроллер (сейчас `scripts/core/game.gd`) собирает зависимости и владеет `ContentRegistry`, сессией, `ScreenStack`/`WorldHost` (этап 1) и адаптерами Presentation.

## 2. Слои: назначение, границы, существующие классы

| Слой | Отвечает за | Не отвечает за | Зависит от | Существующие классы → статус |
|---|---|---|---|---|
| **RPG Identity** | народ, класс, специализация, предыстория, 6 характеристик, навыки, владения, способности, заклинания, экипировка, уровни 1–20, прогрессия, проверки вне боя, d20-механики | личность/память/отношения; визуал; выбор действия в бою | Content System (каталоги), Character Life — нет | `RpgProfileModel` (391), `RpgProgressionService` (550), `RpgCombatService` (789), `RpgEquipmentService` (100), `RpgSkillCheckService` (223), `RpgCatalogLoader` (1946) → **сохранить**; каталоги через `ContentRegistry`-адаптер (`RpgCatalogAdapter`) |
| **Character Life** | личность (9 черт/7 ценностей), состояние (7 шкал), цели, память (до 20), отношения (до 8), инициативы, события жизни | боевые числа; визуал | RPG Identity — нет (связь через данные героя) | `CharacterLifeModel` (344), `CharacterLifeService` (360), `CharacterInitiativeService` (146) → **сохранить**; добавить идемпотентность `event_id` (TD-35) и влияние на все решения (TD-55) |
| **Autonomous Character AI** | выбор цели/способности/заклинания/расходника/позиции/помощи союзнику/отступления; учёт личности, состояния, памяти, отношений, целей, приказов; объяснимый отказ | исполнение действий/урон; визуал | снимок боя/мира, Character Life, RPG Identity, приказы | `CharacterDecisionService` (921) → **обернуть/расширить** в `DecisionContext → DecisionResult` + `AiArbiter` + `AutonomyPolicy` (этап 6); `GuildSimulationService`/`CharacterInitiativeService` дают внебоевые решения |
| **Combat Simulation** | позиционная модель (ряды/слоты или сетка), дистанции, роли, угрозы, ходы/раунды, урон/лечение/состояния/спасброски, формирование состава встречи из `EncounterRequest`, события боя, вражеский ИИ существ по данным | визуализация; изменение профиля героя; выбор контента | Content System (встречи/существа/способности), AI, RPG Identity (данные героя) | `BattleManager` (1685) → **сохранить ядро**, перенести в `domain/combat`, добавить позиционный режим за флагом правил, `EncounterBuilder`, события `intent_decided`/`position_changed`; `BattleResultService` (49) → **сохранить/расширить**; `BattleArena` — Presentation |
| **Exploration** | пространственные данные (локации/комнаты/переходы/объекты), перемещение и коллизии ведущего героя (доменная модель шага), взаимодействия/проверки, триггеры встреч, визиты/флаги, смена ведущего героя (архитектурно) | визуализация карты/спрайтов; диалоговые тексты | Content System (`floors/*`, `environments/*`), Character Life/RPG (проверки), Narrative (сцены), Combat (встречи) | **создано в 2A (этап 47, частично):** `ExplorationService` + контракты (`scripts/domain/exploration/`), `FloorContentLoader`/`FloorContentAdapter` (`floors/`/`environments/` в `ContentRegistry`), `scenes/world/camp_foothold.tscn` + `WorldScene`/`PlayerController`/`PixelScale`/`WorldScreen`/`WorldTouchControls`, `WorldHost`/`ScreenStack`/`EventBus` подключены; осталось: `floor_001`/существа/встречи (2B/этап 4), `CreatureContentLoader` (2B), смена ведущего в UI (этап 7/10), сохранение состояния (этап 3) |
| **Guild Life** | лагерь как пространство, расписания/занятия/NPC/герои в пространстве, инициативы и просьбы с выбором, отношения, события дня, «Завершить день», подготовка к приключениям | рендер сцены; Narrative-тексты (ссылки) | Character Life, Content System (`floors/camp_*`, `npcs/*`), Narrative | `GuildSimulationService` (189), `HubService` (340), `CivilianService` (513), `CitizenGenerator` (388), `MissionService` (395), `GachaService` (267) → **сохранить**; оркестрация из `GameSession` → `GuildLifeCoordinator`; `HubLobby` → fallback-вид; пространственный лагерь — этап 7 |
| **Narrative** | мир/лор, диалоги, выборы, флаги, события, главы, личные истории, кодекс, слухи, загадка Башни; условия/эффекты | отображение сцены (Presentation); мутации `life` напрямую (через эффекты-события) | Content System (`dialogue/*`, `narrative/*`), Character Life (эффекты), флаги/журнал | **нет** → **создать** (этап 8): `NarrativeLoader` + `NarrativeService` (домен), `SceneView` (Presentation), `data/narrative/*`/`content/**/dialogue/*` |
| **Content System** | манифест, индексы, загрузчики, валидатор, ссылки, версии форматов, кэш, ошибки | игровая логика; UI | файловая система (только в infrastructure) | 10 загрузчиков `scripts/infrastructure/*` → **обернуть** `ContentRegistry` + адаптеры; кэши из `GameSession` → **перенести** (этап 1); см. `docs/CONTENT_ARCHITECTURE.md` |
| **Save System** | схема (v3+), сериализация, валидация, миграции `0→1→2→3…`, backup/rollback, политика downgrade, `SaveApplier` (единая точка применения к сессии) | бизнес-правила наград/боя; UI | DTO/словари; миграции — чистые функции | `SaveRepository` (26), `SaveMigrations` (60), `SaveManager` (901, сейчас `scripts/core`) → **перенести в `infrastructure`** (этап 1), расширить схемой v3 (этап 3), application-часть (`_prepare_payload`/shaping) → `SaveApplier`/маппер |
| **Presentation** | UI (адаптивный wide/compact), сцены мира и боя, форматтеры текста, визуал/анимации/звук, ввод | правила игры; доступ к файлам/сессии напрямую | Application (view-данные, команды) | `GameView` (1214), `BattleArena` (1322), `HubLobby` (1341), `ProceduralArt` (3983), `AssetLibrary` (310), `UiTheme` (135), `UiLayout` (112), 7 форматтеров (1924), `InputAdapter` (95), `game.gd` (1348) → **сохранить каркас**; `game.gd` → контроллер/фасад + `CommandRouter`, `HubController`, `BattleFlow` (этап 1–6); визуал/аудио из Content System (`CharacterVisual`, `AudioDirector` — этапы 2/9) |

**Поток данных (цель):** `content/*` → `ContentRegistry` → application-сервисы (сессия/координаторы) → доменные классы; события домена → application → Presentation (view-данные/сигналы). Обратно: `InputAdapter` → команды → `CommandRouter` → application → домен → событие/результат → view.

## 3. Контракты и интерфейсы между слоями

Ниже — **целевые** словарные контракты (GDScript `Dictionary`, как в существующем коде; имена полей могут уточняться на этапе реализации с сохранением смысла). Все контракты — данные, без ссылок на `Node`.

### 3.1 `EncounterRequest` (Exploration → Combat)

```json
{
  "request_id": "enc_floor_001_encounter_001",
  "encounter_ref": "floors/floor_001/encounters/encounter_001",
  "location_ref": "floors/floor_001",
  "room_ref": "floors/floor_001/rooms/room_003",
  "trigger_id": "trigger_ambush",
  "party": ["<hero_id>", "..."],
  "leader_id": "<hero_id>",
  "seed": 123456789,
  "world_seed": 987654321,
  "flags": { "sneaked_up": true },
  "modifiers": { "initiative_bonus": 2, "surprised": false },
  "context": { "guild_day": 3, "floor": 1 }
}
```

Кто формирует: `ExplorationService`/`EncounterTrigger` (application) при срабатывании `trigger` комнаты/объекта; читает `encounter_ref` из Content System; `seed` выводится детерминированно (`world_seed`, `encounter_ref`, число уже сыгранных встреч) — не `randomize()`.

### 3.2 `EncounterResult` (Combat → Application)

```json
{
  "request_id": "…",
  "outcome": "victory | defeat | retreat | aborted",
  "rounds": 7,
  "elapsed_seconds": 12.5,
  "party": [ { "hero_id": "…", "hp_after": 9, "alive": true } ],
  "enemies_defeated": 3,
  "events": [ { "type": "intent_decided", "actor_id": "…", "intent": "…", "reason": "…", "explanation": "…", "scores": {} } ],
  "orders": [ { "order": "focus_target", "target_ref": "enemy:1", "issued_round": 1, "refusals": [] } ],
  "consumables_used": { "item_restoration_draught": 2 },
  "seed": 123456789,
  "encounter_ref": "floors/floor_001/encounters/encounter_001"
}
```

Потребитель: `BattleOutcomeApplier` (application): `BattleResultService` (награды: золото/этаж/опыт), `CharacterLifeService.apply_event` (победа/поражение, память, цели, отношения), задания, флаги, `on_victory`/`on_defeat` из контента встречи, разблокировки; затем возврат в Exploration в исходную комнату/позицию. Идемпотентность: повторная обработка одного `request_id` не дублирует награды/память (состояние «обработано» фиксируется в сессии/сейве).

**Факт этапа 4 (ветка `feature/v2-stage4-encounter-combat`, PR открыт, не слит; `docs/ENCOUNTER_COMBAT_LINK.md`):** контракты реализованы в `scripts/domain/combat/encounter_contracts.gd` (`EncounterRequest`/`EncounterResult`: `request_id`, `encounter_ref`/`encounter_id`/`floor_id`, `room_ref`, `trigger_id`, `source`, `party`/`leader_id`, `seed`/`world_seed`/`attempt`, `flags`/`modifiers`/`context`, `enemies[]` с `enemy_id`/`creature_id`/`variant`/stats/abilities/tactics/behavior/`sprite_path`; результат — `outcome`/`rounds`/`elapsed_seconds`/`seed`/`attempt`/`party`/`enemies` (идентичность)/`enemies_defeated`/`survivors`/`enemy_survivors`/`events`/`consumables_used` + применённые `flags`/`reward`/`floor_cleared`/`xp_*`/`missions`/`life_events`/`message`). `EncounterBuilder` (`scripts/domain/combat/encounter_builder.gd`, Domain) детерминированно собирает roster из `content/floors/*/encounters` + `content/creatures` (варианты/элита/босс данными; формула статов — §2 `ENCOUNTER_COMBAT_LINK.md`); seed — `SeedPolicy.encounter_seed_for(world_seed, encounter_ref, seed_salt, attempt)`. `BattleManager.setup(..., enemy_roster: Array = [])` принимает явный roster (обратно-совместимо: пустой roster — legacy-путь по `battle_rules`); события несут `actor_creature_id`/`actor_variant`/`target_creature_id`/`target_variant`, `enemy_defeated` — `enemy_id`/`creature_id`/`variant`; добавлены `rounds_played`/`total_elapsed`/`initial_seed`. `BattleOutcomeApplier` (`scripts/application/battle_outcome_applier.gd`; `GameSession.apply_encounter_result`): победа — `complete_world_encounter` (награды/flags/`encounters_done`/`floor_cleared`), `floor_cleared`-флаг, XP (`BattleResultService.encounter_xp_reward` = `reward_base_xp + level×reward_xp_per_floor`, `RpgProgressionService`), миссии (`battle_victory`), Character Life `encounter_victory` (`event_id = encounter:<ref>:battle:win[:attempt]`), `attempts`; поражение — без наград/смерти/потери героев, Character Life `encounter_defeat`, встреча остаётся для повтора (`cleared=false/triggered=false`, `attempts+1` → новый seed); идемпотентность: `already_applied`/`already_cleared` (в т.ч. после загрузки). `attempts` — аддитивное поле `exploration.encounters[ref]` схемы v3 (валидируется `SaveManager`, без v4). UI: `BattleArena` сохраняет `creature_id/variant/sprite_path`, грузит PNG существ через `AssetLibrary.texture_from_path` (fallback — прежний `battle_enemy_texture(name)`), пропорции текстуры сохраняются; `test_battle_arena`/`test_procedural_assets` (паритет 3 legacy-врагов) не ослаблялись. Поток мира — §4 факт этапа 4 ниже.

### 3.3 Приказы (`CombatOrder`, 5 типов)

```json
{ "id": "order_1", "type": "focus_target", "target_ref": "enemy:2", "issued_by": "player", "round": 1 }
```

| Тип (`type`) | Смысл | Как влияет на решения (веса, а не приказ) | Обязательные поля |
|---|---|---|---|
| `focus_target` | атаковать приоритетную цель | +вес цели/атакующих способностей по `target_ref`; герой может выбрать другую цель, если это объяснимо (например, защита крит. союзника) | `target_ref` |
| `protect_ally` | защищать союзника | +вес помощи/защиты/контроля вокруг `ally_hero_id`; позиция — ближе к союзнику, если роль позволяет | `ally_hero_id` |
| `hold_position` | удерживать позицию | запрет добровольного перехода в другую позицию; +вес обороны/дальней атаки; разрешено смещение при угрозе/приказе отступить | `slot_ref`/текущая позиция |
| `retreat_regroup` | отступить/перегруппироваться | +вес отхода/дальней позиции/лечения; условие выхода из боя, если допускается встречей | необязательные `rally_slot` |
| `free_tactics` | свободная тактика с общими приоритетами | модификаторы `priorities` (`offense`, `defense`, `support`, `focus_lowest_hp`, …) без жёсткой цели | `priorities` (словарь) |

Общие правила: приказ действует с `round` до отмены/нового приказа или до конца боя; приказ **меняет веса** в `DecisionContext` (не переопределяет действие жёстко); `AutonomyPolicy` ограничивает: не более 1 отказа на героя за бой, отказ запрещён при критической ситуации (`hp < 20%` — приказ исполняется), отказ обязан иметь `reason`/`explanation` и пишется событием `order_refused` + память (например, `refused_order`)/журнал; **случайный саботаж запрещён** (отказ — только детерминированное правило по чертам/состоянию/отношениям/обстоятельствам). «Как герой понял приказ» (`order_interpreted`) — в журнал/UI.

### 3.4 `DecisionContext` → `DecisionResult` (Autonomous Character AI)

```json
"context": {
  "actor": { "hero_id": "…", "life": { "…": "…" }, "rpg": { "…": "…" } },
  "self_state": { "hp": 9, "max_hp": 14, "conditions": ["condition_shielded"], "resources": { "spell_slots": { "1": 1 } } },
  "allies": [ { "id": "…", "hp": 3, "max_hp": 12, "role": "support", "relationship": { "trust": 70 } } ],
  "enemies": [ { "id": "enemy:1", "hp": 18, "threat": 0.7, "role": "skirmisher", "position": "front", "distance": 1 } ],
  "battle": { "round": 2, "phase": "heroes", "grid": { "rows": 2, "cols": 3 }, "timer": 0.0 },
  "orders": [ { "type": "hold_position", "slot_ref": "back_2" } ],
  "options": [ { "kind": "attack", "target_id": "enemy:1" }, { "kind": "ability", "id": "ability_second_wind" }, { "kind": "move", "slot_ref": "front_1" } ],
  "policy": { "max_refusals_per_battle": 1, "critical_hp_percent": 20 },
  "seed": 42
}
```

```json
"result": {
  "intent": "attack | ability | spell | consumable | move | defend | help_ally | retreat | hold",
  "action": "attack",
  "target_id": "enemy:1",
  "ally_id": null,
  "slot_ref": null,
  "reason": "finish_target",
  "explanation": "Цель ранена (3 HP) и я помню прошлое поражение — добиваю.",
  "scores": { "finish_target": 88.5, "protect_wounded_ally": 61.0 },
  "order_followed": true,
  "order_refusal": null,
  "memory_used": ["life.memory:defeat@floor_1"],
  "deterministic_key": "h001|attack|enemy:1|round2"
}
```

Требования: одинаковый `context` + `seed` → одинаковый `result`; `reason`/`explanation`/`scores` обязательны для всех решений (или `reason` + пустые `scores` для тривиальных); `intent_decided` эмитится в события боя и журнал; два героя одного класса с разными личностью/состоянием/памятью/отношениями дают разные видимые решения.

**Факт N4a (этап 58, ветка `feature/v2-battle-orders`, PR открыт, не слит; `docs/BATTLE_ORDERS.md`):** 5 типов приказов реализованы как модификаторы весов решений (`BattleOrderService`, `scripts/domain/combat/battle_order_service.gd`: `focus_target`, `protect_ally`, `hold_position`, `retreat_regroup`, `free_tactics`; нормализация/названия/объяснения/правила отказов). `BattleManager`: `active_order`/`order_history`/`_order_refusals`, `issue_order(order_type, {target_id})` (эмитит `order_issued`, затем по живым героям `order_refused`/`intent_decided` с `hero_id/order/order_id/order_name/order_instance/target_id/target_name/reason/explanation/score_factors`), `issue_focus_order()` — legacy-адаптер к `focus_target` + прежнее событие `focus_order`, `get_active_order_view()`/`get_order_summary()`/`get_order_history()`/`get_order_refusals()`/`is_retreat_signal()`, сброс в `setup/_reset_state` (приказ не сохраняется между боями); `focus_order` синхронизирован с активным `focus_target`. Влияние на решения (`CharacterDecisionService`): `focus_target` — жёсткий приоритет цели (включая контроль-способности/заклинания), `protect_ally`/`hold_position`/`retreat_regroup` — аддитивный компонент `order` в скоринге цели и `reason = order_*`; пороги лечения/заклинаний/расходников по приказу (`ORDER_HEAL_THRESHOLDS`/`ORDER_CONSUMABLE_THRESHOLDS`/`ORDER_SPELL_HEAL_THRESHOLDS`; free/focus — прежние), защитный self-бафф важнее контроля, запрет `self_damage`-способностей при HP ≤ 50% под оборонительными приказами; `protect_ally` даёт прикрываемому союзнику `guard_bonus = +1` к защите в фазе врагов (не суммируется, поле события `enemy_attack`/`hero_defeated`). События действий под приказом несут `order_id`/`order_target_id`. Отказы — детерминированные правила по чертам/ценностям/состоянию/отношениям (`no_abandon_allies`, `too_reckless`, `distrusts_command`, `distrusts_ally`), ≤1 отказа на героя за бой, при HP < 20% приказ исполняется (`critical_hp`), герой без `life` использует нейтральный профиль, отказ действует только на отклонённый экземпляр приказа, повторный/другой приказ принимается. `EncounterResult` аддитивно несёт `orders` (история) и `order_summary` (активный приказ, issued/refusals/accepted/history, `retreat_signal`, `refused_hero_ids`). UI (`GameView`): панель «ПРИКАЗЫ В БОЮ» в колонке «Управление» (wide и compact-вкладка «Штаб») + компактная полоса в боевой вкладке (`compact`), 5 кнопок 48 dp без фокуса с иконками/тултипами и циклом цели/союзника, статус активного приказа/последнего отказа; `BattleArena` — баннеры «ПРИКАЗ»/«ОТКАЗ»; `EventLogFormatter` — строки событий и подписи причин; `InputAdapter.CMD_BATTLE_ORDER` (`{"order": id}`), legacy `F`/`focus_button` сохранён. Тесты: новый `tests/test_battle_orders.gd` (346), осознанные расширения `test_character_decision_service` (53), `test_battle_manager` (158), `test_rpg_combat` (801), `test_battle_arena` (547), `test_encounter_trigger` (126), `test_vertical_slice_flow` (79), `test_world_ui_flow` (142); полный прогон — `docs/DEVELOPMENT_LOG.md` (этап 58). Позиционная модель/вражеский ИИ — N4b (TD-75).

### 3.5 События (`EventBus`, этап 1)

`EventBus` — лёгкая шина application-уровня (`RefCounted`, без autoload; экземпляр передаётся сервисам/контроллерам; подписка/отписка; синхронная доставка в порядке подписки; никаких сцен внутри).

| Событие | Источник | Полезная нагрузка (минимум) | Потребители |
|---|---|---|---|
| `content_loaded` / `content_error` | Content System | `kind`, `id`, `error` | лог, UI-индикаторы |
| `world_room_entered` | Exploration | `room_ref`, `spawn_id`, `from_room_ref` | Narrative (сцены входа), Guild Life, сохранение |
| `world_object_interacted` | Exploration | `object_id`, `action`, `result` | Journal, Narrative, Reward |
| `world_transition_requested` | Exploration | `to_ref`, `exit_id` | WorldHost |
| `flag_changed` | Narrative/World | `flag`, `value`, `source` | Narrative, Quest/Journal |
| `encounter_requested` | Exploration | `EncounterRequest` | WorldHost/Combat |
| `encounter_finished` | Combat/Application | `EncounterResult` | Journal, Save, Narrative |
| `order_issued` / `order_refused` | Application/Combat | `order`, `hero_id`, `reason` | журнал/UI |
| `intent_decided` | AI/Combat | бой (`battle_event`): `hero_id`, `order`, `order_id`, `order_instance`, `target_id`/`target_name`/`target`, `reason`, `explanation`, `score_factors`; экспедиция (`EventBus`): `hero_id`, `priority`, `decision`, `summary` (разные пространства имён) | журнал/арена/память |
| `dialogue_started` / `dialogue_finished` | Narrative | `scene_id`, `choice_id`, `effects` | журнал, Character Life |
| `day_finished` | Guild Life | `guild_day`, `report` | сохранение, Narrative |
| `save_completed` / `save_failed` | Save System | `ok`, `error` | UI |
| `hero_leader_changed` | Exploration/Application | `hero_id` | Presentation (управляемый герой) |

Правило: события — уведомления; бизнес-правила не зависят от наличия подписчиков.

**Факт этапа 1 (PR #55):** `scripts/application/event_bus.gd` (`EventBus`: `subscribe`/`unsubscribe`/`publish`/`has_subscribers`/`subscriber_count`/`event_names`/`clear`; синхронная доставка в порядке подписки, снимок списка при публикации, дубликат подписки игнорируется; без сцен/autoload). Владелец — `GameSession` (`session.event_bus`), передаётся в `ContentRegistry` (`_init(bus)`/`configure(base_dir, {"event_bus": bus})`); `ContentRegistry` публикует `content_loaded`/`content_error`, `GameSession.save_progress` — `save_completed`/`save_failed` (`{ok, error}`). Прочие события таблицы (`world_*`, `encounter_*`, `intent_decided` и т.д.) будут эмитироваться на этапах 2–8. `ScreenStack` (`scripts/application/screen_stack.gd`) и `WorldHost` (`scripts/application/world_host.gd`) реализованы как лёгкие `RefCounted`-каркасы (стек экранов с payload/видимостью/сигналами; хост мирового узла с mount/detach и `world_changed`/`world_hidden`), покрыты `tests/test_screen_stack_world_host.gd`. **Факт этапа 2A:** оба каркаса подключены к рантайму — `game.gd` держит `screen_stack`/`world_host`, `main.tscn` остаётся точкой входа; вход в мир (`CMD_ENTER_WORLD`, кнопка «В лагерь»/W) кладёт `"world"` поверх `"main"` (основной экран скрывается), `WorldHost` монтирует `scenes/world/camp_foothold.tscn` в `SubViewport` 640×360; выход (`CMD_WORLD_BACK`/Esc/«Назад») снимает экран и освобождает сцену; `EventBus` публикует `world_opened`/`world_room_entered`/`world_object_interacted`/`npc_talked`/`world_closed` (`docs/WORLD_EXPLORATION.md` §4).

### 3.6 `ContentRegistry` (API — см. `docs/CONTENT_ARCHITECTURE.md` §7.2)

Кратко: `configure(base_dir, ctx)`, `load_manifest()`, `read_index(kind)`, `has(kind,id)`, `get_entity(kind,id)` / `require_entity`, `list_ids(kind)`, `get_index(kind,name)`, `resolve_ref(ref)`, `validate_all()`, `errors()`, `last_error()`, `unload(kind)`, `stats()`. Игровые системы не содержат путей `res://data/...`/`res://content/...`.

**Факт этапа 1 (PR #55):** `scripts/infrastructure/content/content_registry.gd` + `legacy_content_adapter.gd` (без `class_name`); обобщённый API реализован и покрыт `tests/test_content_registry.gd`; legacy-адаптеры оборачивают 10 существующих загрузчиков (`data/*.json`/`data/rpg/*`) с прежней семантикой кэша/ошибок/fallback; `GameSession` получает контент только через `ContentRegistry` (фасад-делегаты), файлового I/O и путей данных в `GameSession` нет (тест границ). Уточнения контракта (обязательный `schema_version`, формат индексов `entries`/`ids`, под-индекс `<kind>/<name>.json`, коды ошибок, события) — `docs/CONTENT_ARCHITECTURE.md` §7.2. Публичные `get_*` возвращают копии; исключение — `get_rpg_catalogs()`: контракт «только чтение» возвращает живой кэш каталогов (≈8.8 МиБ) без глубокой копии на каждый вызов (как и до этапа 1; TD-64). Единственное статическое обращение `GameSession` к загрузчику — чистая `HubEventsLoader.render_text` (без I/O) для форматирования журнала; вынос в отдельный helper отложен (осознанно, чтобы не менять существующие проверки `test_hub_life.gd`).

### 3.7 Save System v3 — секции

Существующая схема v2 (факт до этапа 3; с этапа 3 — v3, см. ниже): 12 корневых полей `heroes, reserve, gacha, missions, hub, residents, civilian, floor, gold, guild_time, starter_seed, solo_start`; `SaveManager` строго валидирует и применяет whitelist (`_prepare_payload`/`_validate_payload`), `SaveMigrations.LATEST_SCHEMA_VERSION = 2`, `schema_version > 2` → архивирование/отказ.

Целевая схема **v3** (этап 3; перечень секций — контракт, поля уточняются тестами):

```json
{
  "schema_version": 3,
  "content_version": "0.1.0",
  "heroes": [ … ], "reserve": [ … ], "gacha": {…}, "missions": {…}, "hub": {…}, "residents": [ … ], "civilian": {…},
  "floor": 1, "gold": 100, "guild_time": 0, "starter_seed": 0, "solo_start": false,
  "world_seed": 987654321,
  "exploration": {
    "location_ref": "floors/camp_foothold",
    "room_ref": "floors/camp_foothold/rooms/room_center",
    "position": { "x": 0.0, "y": 0.0 }, "facing": "down",
    "leader_hero_id": "h001",
    "visited_locations": ["floors/camp_foothold"],
    "rooms": { "floors/floor_001/rooms/room_001": { "visited": true, "cleared": false } },
    "objects": { "floors/floor_001/objects/object_003": { "state": "open", "consumed": true } },
    "encounters_done": ["floors/floor_001/encounters/encounter_001"],
    "flags": { "met_gatekeeper": true }
  },
  "narrative": { "flags": {…}, "seen": ["scene_id"], "codex": ["codex_entry_id"], "arc": "prologue", "hero_beats": { "h001": ["intro_done"] } },
  "npcs": { "floors/floor_001/npcs/npc_001": { "met": true, "talk_count": 2 } },
  "presentation": { "visual_costumes": { "h001": "default" }, "locale": "ru", "settings": { "audio_master": 1.0 } }
}
```

Ключи состояний — канонические ``<kind>/<id>``: локации/этажи `floors/<floor_id>`, комнаты `floors/<floor_id>/rooms/<room_id>`, объекты `floors/<floor_id>/objects/<object_id>`, NPC `floors/<floor_id>/npcs/<npc_id>`, встречи `floors/<floor_id>/encounters/<encounter_id>`; объект/NPC в контенте задаёт `persistence_id` ровно в такой форме (см. `docs/CONTENT_ARCHITECTURE.md` §5.2).

Правила: `exploration`/`world_seed`/`narrative` закладываются в v3 сразу (пустые значения по умолчанию) — чтобы не расширять схему «тихо» повторно; миграция `2→3` добавляет дефолты, не теряя данные; whitelist `SaveManager` расширяется одновременно с версией; неизвестные id контента в `exploration`/`objects` не приводят к удалению данных (см. `CONTENT_ARCHITECTURE.md` §7.4); downgrade-политика: при `schema_version > supported` файл не перезаписывается (архив + сообщение, не молчаливая потеря); backup/rollback сохраняются.

**Факт этапа 1 (PR #55):** JSON сейва v2 не изменялся. `scripts/application/save_applier.gd` (`SaveApplier`) — единственная точка формирования снапшота 12 корневых полей (`build_snapshot`: фильтрация `missions`/`hub`/`residents`/`civilian` по контенту) и применения загруженного состояния (`apply_loaded`: миграции legacy `life`/`rpg`, нормализация состояний, `build_load_notice`, `make_hero`); `GameSession.save_progress`/`load_or_create` делегируют. Идентичность JSON подтверждена эталоном `tests/fixtures/save/v2_state_reference.json` (снят с кода до рефакторинга) и `tests/test_save_applier.gd`. `world_seed` хранится неявно: детерминированно выводится из сохранённого `starter_seed` (`SeedPolicy.world_seed_from_starter`), явное поле `world_seed` появится в v3 (этап 3). `SaveManager` остаётся в `scripts/core/save_manager.gd` (34 preload-ссылки, перенос без шима рискован; отложен — см. `docs/DEVELOPMENT_LOG.md`, этап 44 / TD-61).

**Факт этапа 3 (ветка `feature/v2-stage3-saves-v3`, PR #60 открыт, не слит; `docs/SAVE_SYSTEM_V3.md`):** схема v3 реализована. `SaveMigrations.LATEST_SCHEMA_VERSION = 3`, шаг `2→3` добавляет дефолты `content_version` (`"0.0.0"`), `world_seed` (детерминированно из `starter_seed` через `SeedPolicy.world_seed_from_starter`, идентично неявному v2), `exploration`, `narrative`, `npcs`, `presentation` без изменения прежних полей; `0→1→2→3` и идемпотентность проверены. `SaveManager` (остаётся в `scripts/core/save_manager.gd`, перенос отложен — TD-61) валидирует v3 строго: whitelist корня и секций, типы/диапазоны/лимиты, неизвестные id контента в `exploration`/`npcs` сохраняются (структурная валидация); `schema_version > 3` → архив + сообщение, файл не перезаписывается, `.bak` сохраняется; backup/rollback без изменений. 12 полей v2 сохранены, добавлены `content_version`, `world_seed`, `exploration` (15 полей: `location_ref/room_ref/position/facing/leader_hero_id/visited_locations/rooms/objects/encounters_done/flags/discovered/triggers/encounters/reward_claims/world_items`), `narrative {flags,seen,codex,arc,hero_beats}`, `npcs {met,talk_count}`, `presentation {visual_costumes,locale,settings}`. Секция `roster`/`hero_sparks` не добавлена — ожидает решения владельца (`AUTHORED_HEROES.md` §9). `SaveApplier.build_snapshot/apply_loaded` расширены до 18 корневых полей; `ContentRegistry.content_version()` отдаёт версию манифеста. Интеграция с 2B: `ExplorationService.restore_persisted_state(state, npc_states)` (+ `restore_position`), `GameSession.capture_exploration`/`restore_exploration_into_service`/`get_world_resume_floor_id`, `game.gd._sync_world_state`/`_autosave_world` и продолжение с сохранённой локации/комнаты/позиции (лагерь по умолчанию для новой игры); автосохранение — точка сохранения (`object_save_crystal`), переходы между локациями, награды, завершение встречи, закрытие окна. Тесты: `test_save_v3_migration.gd` (332), `test_world_persistence.gd` (168), обновлены `test_save_*`, `test_*_persistence`, `test_floor_001_flow`, `test_world_ui_flow`; полный прогон — **70 наборов, 23948 passed, 0 failed**. GUI Windows: `preview_screenshots/s3_save_crystal.png`, `s3_after_reload_floor.png`, `s3_loaded_camp.png` (не коммитятся; сейв владельца восстановлен, SHA-256 совпал).

### 3.8 Exploration-контракты (этап 2)

```json
"LocationState": { "location_ref": "floors/floor_001", "current_room_ref": "…", "room_states": {…}, "flags": {…}, "discovered": {…} }
"MoveIntent": { "dx": 0.0, "dy": 1.0, "dt": 0.016 }
"InteractionResult": { "ok": true, "reason": "…", "action": "open", "grants": {…}, "opens_room_ref": null, "starts_dialogue_ref": null, "starts_encounter_ref": null, "events": [ … ] }
"TransitionResult": { "ok": true, "to_ref": "…", "spawn_id": "…", "requires_load": true, "reason": null }
```

Движение/коллизии: доменная модель шага/скольжения по данным коллизий (тайлы/прямоугольники) — тестируема headless (1000 шагов → эталонная позиция); `CharacterBody2D` в сцене — тонкий адаптер, применяющий намерения и синхронизирующий позицию. Смена ведущего героя: `leader_hero_id` хранится в `exploration`; Presentation меняет управляемого персонажа без влияния на `life`/RPG.

**Факт этапа 2A (PR этапа 47):** контракты реализованы в `scripts/domain/exploration/exploration_contracts.gd` (`move_intent`/`interaction_result`/`transition_result`/`location_state`), домен — `scripts/domain/exploration/exploration_service.gd` (`ExplorationService`: `configure`, `enter_room`, `use_exit`, `step` → `{ok, moved, distance, position, facing, room_ref, collided_x, collided_y, transition, blocked_exit}`, `interact` → `InteractionResult`, `interactable_in_range`, `camera_rect`, `restore_position`, `snapshot_state`; без Node/UI/файлов/времени/RNG). Шаг — точный упор в препятствие по осям X/Y (скольжение вдоль стен, без туннелирования), скорость 96 px/s, коллайдер 12×10 px, радиус взаимодействия 40 px. Модель локации готовит `FloorContentLoader` (`floors/`/`environments/`, `docs/WORLD_EXPLORATION.md` §2). `PlayerController` (`scripts/presentation/world/player_controller.gd`) — тонкий адаптер ввод→намерение→домен→синхронизация `CharacterBody2D`/камеры; Presentation — `WorldScene` (`scenes/world/camp_foothold.tscn`) и `WorldScreen` (`scripts/presentation/ui/world_screen.gd`). 1000 шагов → эталонная позиция `(182.0, 348.2756)` (`tests/test_exploration_control.gd`, 203 проверки); сцена/UI — `tests/test_world_scene.gd` (144), `tests/test_world_input.gd` (128), `tests/test_world_ui_flow.gd` (134).

## 4. Поток управления игровым циклом (цель)

```text
Старт
  game.gd (контроллер-композиция)
    ├─ ContentRegistry: load_manifest → (лениво) индексы
    ├─ SaveRepository.load_game() → SaveMigrations.migrate → SaveApplier.apply → сессия
    ├─ ScreenStack/WorldHost: WorldScene (лагерь) + UI-оверлеи
    └─ InputAdapter: команды (меню) + world-команды (движение/действие)

Исследование (кадр)
  InputAdapter (δx, δy, action) → ExplorationService (домен: шаг/коллизии/переходы/триггеры)
    ├─ переход → TransitionRequest → WorldHost загружает комнату/локацию из ContentRegistry
    ├─ взаимодействие → InteractionResult → Reward/Narrative/Flag → SaveApplier (отложенная запись)
    ├─ триггер встречи → EncounterRequest → WorldHost переключает на бой
    └─ приближение к NPC/герою → Dialogue/реплика (Narrative) → эффекты → Character Life

Бой
  EncounterRequest → EncounterBuilder (Content: creatures/variants) → BattleManager (позиции/раунды)
    ├─ каждый ход: DecisionContext → AiArbiter → DecisionResult → событие intent_decided → исполнение
    ├─ приказ игрока: order_issued → модификаторы весов → (редко) order_refused с причиной
    └─ конец: EncounterResult → BattleOutcomeApplier (награды/память/отношения/цели/флаги/задания)
         → возврат в Exploration (та же комната/позиция) → автосохранение

Гильдия (пространство)
  Расписания/NPC: HubService + GuildSimulationService (домен) → WorldScene actors
    ├─ диалоги/просьбы/инициативы (Narrative + Character Life) → выбор → последствия
    └─ «Завершить день» (объект/зона в лагере) → simulate_guild_cycle → day_finished → новый день/расписания

Сохранение
  SaveApplier.snapshot() → SaveManager.prepare/validate (whitelist v3) → SaveRepository.save_game()
  Загрузка: SaveRepository.load_game() → migrate → validate → SaveApplier.apply → восстановление view
```

Детерминизм: `new_game_seed` создаётся при новой игре один раз (ввод/`Time`/RNG — только здесь, по явному действию); `world_seed` сохраняется; все последующие выборы RNG выводятся из `world_seed` + стабильные ключи (ref встречи/сцены/героя) — **никакого `randomize()` в бою/мире/диалогах по умолчанию** (сейчас `battle_seed=0` → `randomize()`, `game.gd:33`, `battle_manager.gd:59–63` — исправляется на этапе 1).

**Факт этапа 2A (этап 47):** поток «меню → мир» реализован в объёме 2A: `game.gd` (`_open_world`/`_close_world`/`_on_world_action`) → `GameSession.load_world_model("camp_foothold")` (`ContentRegistry` → `FloorContentAdapter`/`FloorContentLoader`) → `WorldScreen.open_world` → `WorldHost.show_world` в `SubViewport` 640×360 → `ExplorationService` + `PlayerController` + `WorldScene`; ввод: `InputAdapter` (мир: `WASD`/стрелки/`E`/`Enter`/`Space`/`Esc`, ось `world_axis()`) и `WorldTouchControls` (джойстик/кнопка, multi-touch); переходы между комнатами — внутри домена (`TransitionResult`), переход на другую локацию (`to_floor_ref`) возвращает `requires_load:true` (загрузка — 2B/этап 4); взаимодействия → `InteractionResult` → реплика-HUD + события `EventBus` (`world_object_interacted`/`npc_talked`), флаги — in-memory (сохранение — этап 3, `snapshot_state()` готов); встреча/бой из мира — этап 4. Пиксельный каркас: `project.godot` nearest + snap 2D, мир в `SubViewport` 640×360 с целочисленным масштабом и letterbox (глобальный UI 1280×720 не изменён) — `docs/WORLD_EXPLORATION.md` §5.

**Факт этапа 1 (PR #55):** `scripts/infrastructure/seed_policy.gd` (`SeedPolicy`: FNV-1a `mix_int`/`derive_seed`, `world_seed_from_starter`, `battle_seed_for(world_seed, floor, guild_time)`, `gacha_seed_for(world_seed, banner, total_pulls, guild_time)`, `normalize_seed`, `new_game_entropy_seed`; `DEFAULT_WORLD_SEED=20260101`, `DEFAULT_BATTLE_SEED=424243`). `game.gd`: `battle_seed=0` больше не означает `randomize()` — seed боя выводится через `session.derive_battle_seed()` (world_seed + этаж + день гильдии), ненулевой `battle_seed` остаётся явным override. `BattleManager._init(0)` использует `SeedPolicy.DEFAULT_BATTLE_SEED` (без `randomize()`). `GameSession`: `world_seed` выводится из `starter_seed` (новый `new_game_seed` потребляется один раз при новой игре; энтропия — только там); seed призыва при `seed == 0` — детерминированный (`_generate_gacha_seed(banner_id)` через `world_seed` + число призывов + день). `randomize()` в игровом рантайме отсутствует; тесты — `tests/test_seed_policy.gd` (детерминизм боя/сессии, сохранение/восстановление seed, 0/отсутствие не включает `randomize()`).

**Факт этапа 4 (этап 50):** поток «встреча → бой → возврат с последствиями» подключён: `ExplorationService` триггер → `WorldScreen.encounter_requested`/`EventBus.encounter_requested` → `game.gd.start_world_encounter` (EncounterRequest из контента, `WorldScreen.set_world_paused(true)`, `ScreenStack.push("battle", main_screen_node)` поверх скрытого мира, `BattleManager.setup(..., request.enemies)`, `EventBus.encounter_started`) → бой существующим тиковым `BattleManager` → `_finish_world_battle` (`EncounterResult` → `GameSession.apply_encounter_result`/`BattleOutcomeApplier` → синхронизация домена `mark_encounter_cleared`/`mark_encounter_failed` + откат к точке входа комнаты при поражении зонового триггера → `_sync_world_state`/`_autosave_world` → баннер результата на арене, кнопка «Вернуться в мир») → `continue_world_after_battle`/Enter → `ScreenStack.pop()` → `WorldScreen.resume_after_battle(message)` (та же комната/позиция, сообщение об итоге/наградах в панели мира). Legacy-меню «Начать бой» (`session.apply_battle_result`, враги по `battle_rules`) работает без изменений. Детали, поля, идемпотентность, seed/retry, тесты и GUI-проверка — `docs/ENCOUNTER_COMBAT_LINK.md`.

## 5. Карта «существующий класс → целевой слой и действие»

| Файл (строк) | Слой | Действие | Этап |
|---|---|---:|---|
| `domain/rpg/*` (5 файлов) + `infrastructure/rpg/rpg_catalog_loader.gd` | RPG Identity / Content | Сохранить; доступ через `ContentRegistry` (`RpgCatalogAdapter`) | 1 |
| `domain/character/character_life_model.gd` (344), `character_life_service.gd` (360), `character_initiative_service.gd` (146) | Character Life | Сохранить; идемпотентность событий; влияние на все решения/диалоги | 1/6/8 |
| `domain/character/character_decision_service.gd` (921) | Autonomous AI | Обернуть в `DecisionContext → DecisionResult` + `AiArbiter`/`AutonomyPolicy`; `choose_*` сохранить как адаптеры | 6 |
| `combat/battle_manager.gd` (1685) | Combat Simulation | Ядро сохранить; перенести в `domain/combat`; позиционный режим за флагом; `EncounterBuilder`; `intent_decided` | 1/4/5 |
| `application/battle_result_service.gd` (49) | Combat/Application | Сохранить; расширить последствиями (память/цели/флаги) | 4/6 |
| `domain/guild/guild_simulation_service.gd` (189), `domain/hub/hub_service.gd` (340), `domain/civilians/*` (901), `domain/missions/mission_service.gd` (395), `domain/gacha/gacha_service.gd` (267) | Guild Life | Сохранить; оркестрация из `GameSession` → `GuildLifeCoordinator`/`CitizensService`/`MissionsApplication` | 1/7 |
| `domain/heroes/hero_generator.gd` (936) + `infrastructure/hero_generator_config_loader.gd` | RPG Identity/Content | Сохранить; конфиг через реестр; герои-контент в `content/heroes` | 1/2 |
| `infrastructure/*` загрузчики (11 файлов) | Content System | Обернуть адаптерами `ContentRegistry`; новые `Hero/Creature/FloorContentLoader` | 1/2 |
| `core/save_manager.gd` (901), `infrastructure/save_migrations.gd`, `save_repository.gd` | Save System | Перенести в `infrastructure/save/`; схема v3 + миграция 2→3; `SaveApplier` — в application | 1/3 |
| `application/game_session.gd` (3968) | Application | Декомпозировать (§6): контент → реестр, сейв-мапперы, экономика, гильдия, жители, отряд, задания | 1–7 |
| `core/game.gd` (1348) | Presentation/Application | Контроллер-композиция + `CommandRouter`, `HubController`, `BattleFlow`; убрать неиспользуемый `battle_rules_loader` | 1–6 |
| `presentation/ui/game_view.gd` (1214), `hub_lobby.gd` (1341), `battle_arena.gd` (1322) | Presentation | Сохранить; `HubLobby` → fallback; **этап 2A:** `GameView.world_toggle_button` («В лагерь») + `world_screen` (`WorldScreen`, `WorldTouchControls`), `WorldScene` (`scripts/presentation/world/`, `scenes/world/camp_foothold.tscn`), `PlayerController`, `PixelScale`; `HubLobby`-fallback сохранён | 2/7/8 |
| `presentation/ui/procedural_art.gd` (3983), `asset_library.gd` (310) | Presentation/Content | Плейсхолдеры/fallback сохранить; контентный резолвер `CharacterVisual`/`AudioDirector` поверх | 2/9 |
| 7 форматтеров `presentation/*.gd` (1924), `ui_theme.gd`, `ui_layout.gd`, `input/input_adapter.gd` | Presentation | Сохранить; `InputAdapter` + world-команды (этап 2); форматтеры — для журнала/сцен | 2/8 |
| **новое** `domain/exploration/`, `scenes/world/`, `application/world_host.gd`, `presentation/ui/dialogue_view` | Exploration/Narrative/Presentation | **2A:** `domain/exploration/{exploration_contracts,exploration_service}.gd`, `scenes/world/camp_foothold.tscn`, `presentation/world/{world_scene,player_controller,pixel_scale}.gd`, `presentation/ui/{world_screen,world_touch_controls}.gd`, `infrastructure/content/{floor_content_loader,floor_content_adapter}.gd`; `WorldHost` подключён (факт 2A выше). Осталось: `presentation/ui/dialogue_view` (этап 8), `floor_001`-сцена (2B), бой из мира (этап 4) | 2/4/8 |
| **новое** `domain/character_ai/`, `domain/combat/placement`, `domain/narrative/` | AI/Combat/Narrative | Создать | 5/6/8 |
| `tools/*` | вне runtime | Оставить; новые `tools/validate_content.gd` (этап 2) | 2 |

## 6. План постепенной декомпозиции `GameSession` (~3968 строк) и `game.gd` (~1348)

Факт: `game_session.gd` — 132 функции (56 публичных, 76 приватных), без сигналов; `game.gd` — 69 функций (2 публичных), 19 вызовов `_on_save()`, 28 геттеров-делегатов к `view`. План — по функциональной необходимости **следующего** этапа; каждый шаг — отдельный PR, без изменения поведения, с зелёными 51 наборами.

| Шаг | Когда (этап) | Что выносится | Почему необходимо | Критерии приёмки |
|---:|---:|---|---|---|
| 1 | 1 | **ContentRegistry** (27 методов загрузки/кэша контента: `_get_battle_rules`, `_get_hub_content`, `_get_hub_events_content`, `_get_professions_content`, `_get_gacha_content`, `_get_missions`, `_get_rpg_catalogs`, `_ensure_content_heroes`, `_ensure_guild_activities`, `_get_hero_generator_config`, индексы) | Мир/Narrative/Content System требуют единого доступа без god object | Все 51 набор exit 0; `get_*` возвращают те же ключи/копии/ошибки; `GameSession` не содержит файлового I/O и `DEFAULT_PATH`-знаний; тест границ слоя |
| 2 | 1 или 3 | **SaveApplier/SessionSaveMapper**: shaping сейва (`save_progress`, `_prepare_payload`-часть сессии), миграции `life`/`rpg` при загрузке, `_build_load_notice`, `_make_hero`, нормализация состояний | v3 и `navigation`/`exploration` требуют единой точки снапшота/применения; закрывает TD-61/TD-60 | JSON сейва v2 идентичен эталону; `test_game_session`, `test_*_persistence`, `test_save_*` без изменения ожиданий |
| 3 | 4 (или раньше по нужде) | **InventoryEconomyService**: `buy_item`/`sell_item`/`transfer_item`/`grant_item`, общие хелперы, списание/пополнение расходников, проверки int32 | Последствия боя/награды/лавка в мире | Те же `reason`/поля результата; атомарность и порядок списания сохранены; тесты зелёные |
| 4 | 2–4 | **World/Exploration/Encounter координаторы**: `EncounterCoordinator` (`BattleOutcomeApplier`), `GuildLifeCoordinator` (`simulate_guild_cycle`: 2910–2971, активности, проверки, задания, выработка жителей, события хаба) | Мир должен вызывать день/встречу/последствия без сессии-монолита | `test_game_session`, `test_guild_simulation_service`, `test_hub_life`, `test_rpg_skill_check_service` зелёные |
| 5 | 7 | **CitizensService** (26 методов), **RosterService** (13), **MissionsApplication** (6), view-мапперы `get_collection_view`/`get_missions_view`/`get_hub_view` → presentation-мапперы | Пространственная гильдия и NPC | Тесты коллекции/заданий/обывателей зелёные; view-контракты сохранены |
| 6 | 1–2 | **`game.gd` → контроллер-композиция + `CommandRouter`** (`match` из 21 ветки `CMD_*`), **`HubController`** (484–764), **`BattleFlow`** (766–932 + 419–483); удалить неиспользуемый `battle_rules_loader` | Ввод мира/сцены требуют разделения «команды меню» и «world-команды» | `test_adaptive_ui`, `test_battle_arena`, `test_hub_lobby`, `test_game_flow`, `test_progression_ui` зелёные; headless smoke exit 0 |
| 7 | 5–6 | `BattleManager` → `domain/combat/`; `CharacterDecisionService` → `domain/character_ai/` (`AiArbiter`), старые методы — адаптеры | Позиционный бой и ИИ | Старые `test_battle_manager`/`test_rpg_combat`/`test_character_decision_service` зелёные; новые тесты позиций/ИИ |

**Факт этапа 1 (PR #55):** шаг 1 выполнен (`ContentRegistry` + `LegacyContentAdapter`; `GameSession` без файлового I/O и путей данных, фасад-делегаты + прокси-совместимость приватных полей/загрузчиков для существующих тестов); шаг 2 выполнен (`SaveApplier`: `build_snapshot`/`apply_loaded`/`build_load_notice`/`make_hero` + миграции `life`/`rpg` и фильтрация residents/civilian); из `game.gd` удалён неиспользуемый `battle_rules_loader`; добавлены каркасы `EventBus`/`ScreenStack`/`WorldHost` и `SeedPolicy` (детерминизм). `GameSession` сохранил публичные поля состояния и `_get_*`-методы (теперь делегаты). **Не выполнено в этапе 1:** шаг 3 (`InventoryEconomyService`), шаги 4–5 (координаторы гильдии/жителей/заданий), шаг 6 (`CommandRouter`/`HubController`/`BattleFlow` — `game.gd` тронут только удалением `battle_rules_loader` и выводом seed боя), шаг 7 (`BattleManager`/`CharacterDecisionService` перенос), перенос `SaveManager` в `infrastructure` (отложен: 34 preload-ссылки, безопаснее вместе с v3/этапом 3 или отдельным PR) — TD-61 остаётся Partial.

**Порядок и безопасность:**
- Шаги 1–2 наиболее безопасны (делегирование без изменения поведения) — делаются первыми (этап 1).
- Шаг 6 трогает тесты, проверяющие **исходный текст** файлов: `test_adaptive_ui.gd` (`game.gd` содержит `GameView`, не содержит конструкторов узлов; `game_view.gd` не содержит `GameSession`/`save_manager`/`scripts/application/`), `test_battle_arena.gd` (`game.gd` содержит `sync_arena_roster`/`play_arena_event`/`show_arena_result`/`sync_arena_state`), `test_hub_lobby.gd` (`game.gd` содержит `HubFormatter`/`_refresh_hub`/`_hub_action_disabled`), `test_hub_life.gd` (`game_session.gd` содержит `HubEventsLoader` и `func _build_hub_schedule`, не содержит `HubLobby`). При переносе — обновлять эти проверки в том же PR осознанно, сохраняя смысл (границы слоёв), и фиксировать в описании PR.
- Точки мутации (`heroes`, `reserve`, `residents`, `gacha_state`, `missions_state`, `hub_state`, `civilian_state`, `floor_number`, `gold`) публичны и читаются UI/тестами: при выносе — сохранять доступ через сессию (ссылки/геттеры на те же объекты), не копировать.
- Пути `scripts/core/save_manager.gd` (34 файла, из них 20 в `tests`, включая `tests/faulty_save_manager.gd`, а также `game.gd:15` и `game_session.gd:27`) и `scripts/infrastructure/hero_content_loader.gd` (44 файла, из них 30 в `tests`) подключаются через `preload(...)`: перенос/переименование файла требует шима по старому пути или механического обновления всех путей в том же PR.
- 13 тестовых файлов упоминают `main.tscn`: 12 монтируют сцену и зависят от порядка `_ready` (`input_adapter → load → battle_rules → view`), 1 (`test_project_settings`) проверяет настройки проекта — сохранять порядок и настройки.
- Обработчики `game.gd` повторяют шаблон «проверка состояния → `session.*` → лог ошибки → `_refresh_ui`/`_on_save`» (19 вызовов `_on_save`): при выносе в `CommandRouter` — единый декоратор команды (проверка/выполнение/лог/refresh/save), поведение и строки журнала не менять.

## 7. Риски архитектуры (сводно)

| Риск | Митигация |
|---|---|
| «Большой взрыв» при вводе `Node2D`-мира в чисто UI-проект | `WorldHost`/`ScreenStack` рядом с `main.tscn`; `main.tscn` остаётся точкой входа; поэтапность; регрессия после каждого шага |
| Рефакторинг `BattleManager`/`CharacterDecisionService` задевает десятки тестов | флаги правил, тонкие адаптеры, старые публичные методы и события сохраняются |
| `GameSession` как центр притяжения | шаги 1–2 до добавления мира (иначе монолит) |
| Скрытая случайность (физика/кадры/`randomize()`) | доменная модель шагов/позиций; seed в состоянии; запрет `randomize()` по умолчанию; тесты эквивалентности |
| Несовместимость сейвов | v3 + миграция 2→3 + downgrade-политика + backup/rollback + тесты |
| Производительность Android | ленивый контент, атласы, бюджеты и бенчмарки (этапы 2/9) |
| Хрупкие тесты по исходному тексту | список известных мест и правило «менять осознанно в том же PR» |

## 8. Открытые архитектурные решения (уточняются на этапах)

- Точные имена/файлы: `WorldHost`/`ScreenStack`/`EventBus` (этап 1), `domain/character_ai` (этап 6), `domain/combat/encounter_builder.gd` (этап 4).
- Модель позиций: ряды × слоты или сетка (рекомендация — ряды/слоты 2–3 ряда на сторону как первый шаг, гибкая структура для развития; этап 5).
- Формат `animations/animations.json` и размеры кадров — уточняется на этапе 2/9 (`CONTENT_ARCHITECTURE.md` §7.5).
- Где живёт лагерь в контентной модели (`content/floors/camp_foothold/` или отдельный `locations/`-вид) — этап 2; в этом документе — через `floors`-модель пространства.

---

# Часть II. Архитектура прототипа (v2.0, историческая справка; фактическое описание текущего кода)

## Принцип
Единая кодовая база Godot для Windows и Android. Игровое ядро не зависит от платформы, типа ввода, backend и UI.

## Слои
1. **Presentation** — сцены, UI, анимации, звук, адаптивная раскладка.
2. **Input** — преобразование мыши/клавиатуры и touch в игровые команды.
3. **Application** — сценарии: начать бой, сформировать отряд, призвать героя, завершить этаж, синхронизировать профиль.
4. **Domain** — модели героев, навыков, предметов, профиль, правила боя и прогрессии.
5. **Infrastructure** — локальные файлы, сериализация, RNG, настройки, сеть, авторизация и облачные репозитории.

## Целевая структура
```text
InfiniteTower/
├── project.godot
├── AGENTS.md
├── README.md
├── assets/
│   ├── ui/                   # infinite_tower_theme.tres (генератор tools/build_ui_theme.gd; docs/UI_VISUAL_LAYER.md)
│   └── generated/            # процедурные плейсхолдер-ассеты: портреты героев/врагов, фон Башни, иконки (30), боевые спрайты, фон арены, фон хаба 960×360 (57 PNG) + manifest.json (tools/build_placeholder_assets.gd; docs/PLACEHOLDER_ASSETS.md, docs/BATTLE_ARENA.md, docs/HUB_LOBBY.md)
├── data/                     # heroes.json, gacha_*, missions.json, hub_locations.json, battle_rules.json, guild_activities.json
│   └── rpg/                  # D&D-inspired каталоги + manifest.json (docs/RPG_CONTENT_SLICE.md)
├── scenes/
├── scripts/
│   ├── domain/               # character (life), guild, rpg (RpgProfileModel), gacha, missions, hub (HubService)
│   ├── application/
│   ├── presentation/         # форматтеры текста (в т.ч. HubFormatter) + ui/ (GameView, BattleArena, HubLobby, UiTheme, UiLayout, ProceduralArt, AssetLibrary)
│   ├── input/
│   └── infrastructure/       # загрузчики, SaveRepository, rpg/rpg_catalog_loader.gd
├── tools/                    # офлайн-конвертеры и симуляторы (runtime не использует; исключить из export — TD-21)
├── tests/
├── docs/
└── export_presets.cfg
```

Существующий прототип мигрируется постепенно, без массового переписывания.

## Платформенные адаптеры
- Общие экраны и view-models; адаптивные Containers/anchors.
- Все интерактивные элементы доступны через touch; hover не обязателен.
- InputAdapter преобразует физический ввод в команды: SelectHero, StartBattle, PauseBattle, SetBattleSpeed, FocusTarget, UseSkill.
- PlatformService изолирует сведения о платформе. Domain не обращается к нему напрямую.

## Сохранение и облако
Интерфейсы:
- SaveRepository — локальный snapshot.
- CloudProfileRepository — чтение и запись облачной ревизии.
- AuthProvider — управление сессией.
- CloudSyncService — очередь изменений, сравнение ревизий, повторные попытки и конфликты.

Конкретный backend пока не выбран. До выбора использовать mock/local adapter.

### Offline-first
1. Профиль загружается локально.
2. Изменения сначала фиксируются локально.
3. При наличии сети и авторизации они попадают в очередь синхронизации.
4. Sync service сравнивает base_revision с серверной ревизией.
5. При совпадении отправляет обновление.
6. При конфликте не перезаписывает данные автоматически.

Метаданные профиля: profile_id, schema_version, revision, base_revision, client_id, operation_id, updated_at. Время устройства не является единственным критерием разрешения конфликтов. operation_id обеспечивает идемпотентность.

## Безопасность
- Никаких service/admin keys в клиентской сборке.
- Токены не писать в логи и обычные JSON-сохранения.
- Доступ к профилю проверяется backend-политиками.
- TLS для сетевого транспорта.
- Облачные вызовы не размещать в игровых модулях.

## Правила зависимостей
- Domain не зависит от UI, сети и файловой системы.
- Combat принимает модели/данные и выдаёт события; не создаёт UI-ноды.
- UI вызывает application use cases, но не рассчитывает урон.
- SaveRepository сохраняет DTO/словари, а не ссылки на Node.
- Контент загружается из JSON/Resources и валидируется.
- D&D-inspired RPG-контент читается только из собственных `data/rpg/*` через `rpg_catalog_loader.gd` (manifest + sha256 + схема + ссылки); DND_Master_AI и `tools/` не входят в runtime (исключение `tools/*` и `tests/*` из export — при создании пресета, TD-21).
- RPG-профиль героя (`hero.rpg`) отделён от `hero.life` и валидируется доменной `RpgProfileModel` (без UI/файлов); сохранения — `schema_version=2` с миграцией `0→1→2` и опциональным `rpg` для legacy-героев (`docs/RPG_PROFILE_INTEGRATION.md`).
- Прогрессия героев — доменный `RpgProgressionService` (`scripts/domain/rpg/rpg_progression_service.gd`): таблицы `data/rpg/progression.json`, начисление XP, открытие способностей по `min_level`, рост боевых характеристик (`combat_growth`) и ASI (+2 к заклинательной/наибольшей характеристике на 4/8/12/16/19, потолок 20; `asi_applied`/`ability_score_improvements`); `GameSession.apply_battle_result` применяет награду XP из `data/battle_rules.json` (80 + 30×этаж) (`docs/HERO_PROGRESSION.md`, `docs/BALANCE_PASS.md` §8).
- Боевая адаптация (активные и пассивные способности, критические удары d20, заклинания) — `RpgCombatService` (`scripts/domain/rpg/rpg_combat_service.gd`) + `CharacterDecisionService.choose_rpg_ability`/`choose_rpg_spell`: активные (Воин: `ability_second_wind`, `ability_action_surge`; Поддержка: `ability_mending_prayer`; Страж: `ability_lay_on_hands`; Маг: `ability_arcane_recovery` — адаптация rest-способности в бою), пассивные (`ability_colossus_slayer`, `ability_hearth_ward`, `ability_extra_attack`, `ability_improved_critical`) заклинания (`spell_ember_bolt`, `spell_cinder_fan`, `spell_mending_light`, реакция `spell_warding_veil` — +`defense_bonus` к защите в фазе врагов, «Щит веры» `spell_shield_of_faith` → `condition_shielded`, «Путеводный луч» `spell_guiding_bolt` → `condition_helped`) и состояния с преимуществом/помехой (`rpg_conditions`, 2d20 — `_roll_attack_d20`, `condition_applied`/`condition_expired`, `attack_rolls`/`attack_mode`) в `BattleManager` (копия отряда, события `ability_used`/`hero_attack`/`spell_cast`, поля `rpg_abilities`/`rpg_passives`/`rpg_passive_round`/`rpg_spells`/`rpg_conditions`/`rpg_warding_active`, крит d20 с `critical_roll`/`critical_threshold`/`critical`), каталоги передаются из `GameSession.get_rpg_catalogs()`, откат через правила `rpg_abilities_enabled`/`rpg_critical_enabled`/`rpg_spells_enabled`/`rpg_attack_rolls_enabled`/`rpg_conditions_enabled`/`rpg_saving_throws_enabled` (проверка попадания d20: `roll + attack >= 10 + defense`, натуральные 1/20, промах — 0 урона; спасброски заклинаний: `d20 + модификатор` против `save_dc` = 8 + PB + модификатор кастера, успех — половина урона, модификатор врага — из `monsters.json` по имени (`rpg_saving_throws_enabled`); `docs/RPG_COMBAT_ADAPTATION.md`).
- Навыковые проверки вне боя — `RpgSkillCheckService` (`scripts/domain/rpg/rpg_skill_check_service.gd`): d20 + модификатор характеристики (эффективные характеристики с расой) + бонус мастерства (владение навыком) + пассивные `skill_bonus` способности (например, `ability_favored_enemy` +2 к Выживанию; кап 20, опция `abilities_enabled`); детерминированный `RandomNumberGenerator` по `check_seed`; `GameSession.simulate_guild_cycle` проводит проверку Выживания для `explore`-событий (DC 12, успех +10 золота, `skill_checks`/`exploration_gold`), журнал — `EventLogFormatter.format_skill_check` (`docs/RPG_SKILL_CHECKS.md`).
- Экипировка и предметы (частично) — `RpgEquipmentService` (`scripts/domain/rpg/rpg_equipment_service.gd`): бонусы `hero.rpg.equipment` (оружие → урон, броня/щит → защита) применяются к копии героя в `BattleManager`, откат через `rpg_equipment_enabled` (`docs/RPG_EQUIPMENT.md`); инвентарь `hero.rpg.inventory` (валидируемые расходуемые предметы в `RpgProfileModel`), расходники в бою (`consumable_state`, `choose_rpg_consumable`, событие `consumable_used`, откат `rpg_consumables_enabled`), учёт расхода (`BattleManager.get_rpg_consumable_usage`), списание из инвентаря по завершении боя и пополнение расходников (победа на этаже, кратном 3 — герою без лечебных расходников 1 «Настой восстановления», `consumables_granted`, `format_consumable_granted`) в `GameSession.apply_battle_result` (`docs/RPG_INVENTORY_CONSUMABLES.md`).
- Офлайн-инструменты разработки (`tools/`): `dnd_convert.py` (конвертер), `balance_sim.gd` (баланс боёв, `docs/BALANCE_PASS.md`), `campaign_sim.gd` + `memory_save_repository.gd` (кампания с экономикой через `GameSession` с хранилищем в памяти, `docs/ECONOMY_SIM.md`); runtime на `tools/` не ссылается; при создании `export_presets.cfg` (TD-21) исключить `tools/*` и `tests/*` (`exclude_filter`).
- UI RPG-профиля — `RpgProfileFormatter` (`scripts/presentation/rpg_profile_formatter.gd`): отдельный блок в панели героя после `life`-блока (идентичность, прогрессия, характеристики, навыки, владения, заклинания, способности, экипировка с бонусами), fallback-и для legacy/невалидных данных (`docs/RPG_UI_PROFILE.md`).
- Оригинальные процедурные плейсхолдер-ассеты (этап 31) — `ProceduralArt` (`scripts/presentation/ui/procedural_art.gd`: чистые детерминированные функции над `Image` — портреты героев/врагов, фон Башни, иконки; без файлов/сцены/игровой логики) и `AssetLibrary` (`scripts/presentation/ui/asset_library.gd`: единственная точка загрузки PNG из `assets/generated/` + fallback в памяти + кеш; Presentation-слой). Офлайн-генератор `tools/build_placeholder_assets.gd` пишет 49 PNG (включая иконки `promote`/`demote`, боевые спрайты 96×128 и фон арены 720×240) и `manifest.json` (`sha256`/`pixel_sha256`, `-- --check`) и исключается из runtime/export (TD-21); `GameView` использует только `AssetLibrary` (без `FileAccess`/`Image.load_from_file`), `game.gd` остаётся контроллером и передаёт id/класс/редкость выбранного героя в `set_hero_detail`; список героев/врагов синхронизируется тестом с `data/heroes.json`, `data/gacha_heroes.json`, `data/battle_rules.json` (`docs/PLACEHOLDER_ASSETS.md`).
- Визуальный слой и адаптивный UI (TD-09/TD-14, этап 30) — `scripts/presentation/ui/`: `game_view.gd` (`GameView` — сборка узлов, отрисовка карточек/врагов/журнала, сигнал `hero_selected`, адаптивная раскладка и safe area; не обращается к сессии/бою/сохранениям), `ui_theme.gd` (палитра, `StyleBoxFlat`, строгая проверка и `load_or_build(path)` с fallback), `ui_layout.gd` (чистые правила: режим wide/compact, ширины колонок, safe-area отступы, мобильный масштабный коэффициент DPI/160); выбор режима в реальном окне учитывает `min(логический размер, физический размер Window)`, на Android/iOS `Window.content_scale_factor` приводит логическую единицу к ~1 dp; тема-ассет `assets/ui/infinite_tower_theme.tres` генерируется офлайн `tools/build_ui_theme.gd` и подключён через `gui/theme/custom`; `game.gd` — контроллер (сессия, бой, команды, форматирование) с делегирующими свойствами узлов для совместимости (`docs/UI_VISUAL_LAYER.md`, `tests/test_adaptive_ui.gd`).
- Графическая боевая арена (этап 33, первый срез визуального переворота боя) — `BattleArena` (`scripts/presentation/ui/battle_arena.gd`, Presentation, без сессии/боя/файлов): рисует оригинальный фон 720×240 (композиция в центральной полосе — луна/шпили/пол видны и в wide, и в compact) и чиби-спрайты 96×128 (процедурные `battle_hero_sprite`/`battle_enemy_sprite`/`arena_background` в `ProceduralArt`, загрузка через `AssetLibrary`), раскладывает отряд слева и врагов справа (2 ряда, `layout_slots`; высота спрайта `min(0.55·H, 0.1467·W)`, полосы HP и подписи подгоняются под шаг слотов — без наездов), показывает полосы HP с плавным `display_hp`, имена, чип этажа; детерминированно (`advance(delta)`, без ГПСЧ/часов; `paused`/`time_scale`, кэш раскладки) проигрывает события `BattleManager` — `battle_started` (баннер этажа), `hero_attack`/`enemy_attack` (выпад, дуга, вспышка/дрожь, «-N»/«КРИТ -N»/«Промах»), `enemy_defeated`/`hero_defeated` (наклон/приглушение/кольцо), `ability_used`/`spell_cast`/`consumable_used` (ауры, снаряды по цвету заклинания, лечение «+N», защита/бафф), `condition_applied`, `focus_order` (прицелы + баннер); бойцы ищутся по `id` (`target_id`/`actor_id`, добавлены в события врагов `BattleManager`), затем по имени — одинаковые имена врагов с этажа 3 не путаются; постоянный баннер «ПОБЕДА»/«ПОРАЖЕНИЕ» через `show_result(victory, completed_floor)` (подзаголовок по пройденному этажу); `GameView` держит арену в центральной панели (160/132 px), список врагов — в собственном `ScrollContainer` (136/120 px; 6 врагов без общей прокрутки на 1280×720), делегирует `sync_arena_roster`/`sync_arena_state`/`play_arena_event`/`show_arena_result`/`set_arena_paused`/`set_arena_time_scale`; `game.gd` передаёт простые словари состава/состояния и события боя, удерживает финальный кадр боя под баннером результата до следующего действия игрока, не создавая UI-узлов (`docs/BATTLE_ARENA.md`, `tests/test_battle_arena.gd`); покадровые анимации/звук/ручная визуальная проверка — TD-47.
- Призыв героев (Gacha / Summon, первый вертикальный срез) — контент `data/gacha_banners.json` (цены одиночного/пакетного призыва, веса редкостей, pity, компенсация за дубликаты, пул) и `data/gacha_heroes.json` (оригинальные шаблоны N/R/SR/SSR), валидируемые `GachaContentLoader` (`scripts/infrastructure/gacha_content_loader.gd`; шаблоны проходят `HeroContentLoader.load_hero_templates`, id не пересекаются со стартовым отрядом); детерминированный доменный `GachaService` (`scripts/domain/gacha/gacha_service.gd`: RNG с явным seed, веса, выбор из пула редкости, счётчики pity SR+/SSR); применение — `GameSession.summon_heroes` (списание золота, новый герой в отряд при < 4 (N2) или в `reserve` до 21 (N2), дубликат → золото по редкости и счётчик `gacha.duplicates`, атомарный откат при нехватке золота/мест); сохранение — аддитивные опциональные поля корня `reserve` и `gacha` в схеме v2 (`SaveManager` строго валидирует, старые сейвы получают значения по умолчанию); UI — кнопки «Призвать героя» (R) / «Призыв ×10» (M), строки журнала `EventLogFormatter.format_gacha_summon`/`format_gacha_result` (`docs/GACHA_SUMMON.md`). Коллекция героев и состав отряда (этап 32) — операции сессии `promote_reserve_hero`/`demote_party_hero`/`swap_reserve_and_party` (перенос героя между `heroes` и `reserve` без изменения данных, инварианты отряд 1..4 (N2) / резерв 0..21 (N2) / уникальные id, при отказе без мутаций) и `get_collection_view()` (копии значений); форматтер `HeroCollectionFormatter` (`scripts/presentation/hero_collection_formatter.gd`); `GameView.render_collection` — карточки коллекции, выбор героя резерва, `InputAdapter.CMD_PROMOTE_RESERVE`/`CMD_DEMOTE_PARTY` (клавиши E/Q), журнал и автосохранение (`docs/HERO_COLLECTION.md`); дополнительные баннеры, отдельный экран коллекции и интеграция резерва в гильдию/бой — TD-45.
- Задания гильдии (система миссий, первый вертикальный срез) — контент `data/missions.json` (schema 1: id/название/описание, цель `objective` типов `win_battles`/`reach_floor`/`guild_days`/`explore_successes` с `required`, награда `rewards.gold`), валидируемый `MissionsLoader` (`scripts/infrastructure/missions_loader.gd`); доменный `MissionService` (`scripts/domain/missions/mission_service.gd`: состояние `progress`/`claimed`, детерминированные события `battle_victory`/`guild_day`, клэмпы, идемпотентность, `claim_mission`/`claim_completed`, вход не мутируется); применение — `GameSession` (`apply_battle_result` при победе, `simulate_guild_cycle` с днями и успешными разведками, `claim_mission`/`claim_completed_missions` с проверкой переполнения золота, `get_missions`/`get_missions_view`, `missions_unavailable` при недоступном контенте); сохранение — аддитивное опциональное поле корня `missions` в схеме v2 (`SaveManager` строго валидирует `progress`/`claimed`, старые сейвы получают пустое состояние, `schema_version` остаётся 2); UI — панель «ЗАДАНИЯ ГИЛЬДИИ», кнопка «Забрать награды» (`InputAdapter.CMD_CLAIM_MISSIONS`, клавиша C), строки журнала `MissionFormatter` (`docs/MISSION_SYSTEM.md`). Остатки (принятие/ротация/сроки, другие цели и награды, баланс) — TD-46.

## План внедрения
1. Стабилизировать локальную модель профиля и версионированные сохранения.
2. Перевести UI на адаптивные контейнеры и общий слой команд ввода.
3. Настроить Android export preset и проверить landscape.
4. Ввести репозитории и mock-реализации.
5. Выбрать backend, реализовать авторизацию и синхронизацию.
6. Протестировать offline/online, конфликты и перенос между Windows и Android.


## Обновление этапа 35 (полный импорт dnd.su)

- `data/rpg/*` — 13 каталогов + `manifest.json` (добавлен `feats.json`): полный импорт официальных справочников dnd.su (528 заклинаний, 929 предметов, 2675 монстров, 87 народов, 21 класс, 121 подкласс, 86 предысторий, 105 черт, 20 состояний, прогрессия 1–20). Импортированные записи помечены тегом `dndsu`, базовые адаптированные записи сохранены.
- `tools/dndsu_import.py` — офлайн-импортер с HTML-кэшем вне репозитория (`--cache-dir`, `--no-network`, `--check`); runtime на `tools/` не ссылается.
- `RpgCatalogLoader` — 13 каталогов, лимит 4096 записей, новые размеры/типы/редкости, `utility`-заклинания, `rule_note`, пустой `ability_ids` классов/подклассов; `RpgCombatService.spell_state` обобщён на все заклинания каталога с валидной механикой.

## Обновление этапа 36 (хаб-лобби, 2026-12-31)

- **Данные/инфраструктура:** `data/hub_locations.json` (schema 1: метаданные хаба + 6 интерактивных точек с иконкой, действием, описанием, якорем 0..1 и признаком `heroes_reside`), валидируемый `HubLoader` (`scripts/infrastructure/hub_loader.gd`, лимиты/слаги/действия/якоря, `last_error`, ошибка не кэшируется в сессии).
- **Domain:** `HubService` (`scripts/domain/hub/hub_service.gd`) — чистый детерминированный сервис: нормализация состояния `{visited, last_location}`, `mark_visited` (лимит 64, причины `location_not_found`/`visited_limit`), FNV-1a `stable_hash`, `hero_home_location`/`residents_by_location` (жильё героев в жилых точках), `summary`.
- **Application/сохранения:** `GameSession` — `hub_state`, `get_hub_content`/`get_hub_error`/`get_hub_view` (глубокая копия; точки с `visited` и `residents` отряда и резерва), `visit_hub_location`, `_hub_state_for_save` (фильтрация неизвестных id при доступном контенте), `save_progress` пишет `hub`. `SaveManager` — аддитивное необязательное поле `hub` в схеме v2 (`visited` ≤ 64 ключей-слагов → `true`, `last_location` строка ≤ 64; строгая валидация, старые сейвы получают пустое состояние).
- **Presentation:** `HubFormatter` (тексты точки/жителей/сводки/первого посещения, таблица действий `action → [{command, label, icon}]`, причины отказа); `HubLobby` (`scripts/presentation/ui/hub_lobby.gd`, Control: фон `cover` 960×360, маркеры точек с иконками и подписями, жители-спрайты у жилых точек, выбранная/посещённые точки, чистые `layout_markers`/`marker_at`/`layout_hero_slots` с hit-зоной ≥ 56 px, ввод мышь/touch → `location_selected`); `GameView` — кнопка «Хаб» в шапке (вне колонки из 17 кнопок), оверлей `hub_overlay` (шапка, сцена, панель точки с кнопками-командами и `hub_log`, `ScrollContainer` на низких окнах), размеры wide/compact, кнопка «Хаб» 48 dp в обоих режимах, `hub_log` — кольцевой буфер 24 строки только при открытом хабе (очищается при открытии и старте боя), кнопки действий получают `disabled` из `_hub_action_disabled`; `InputAdapter` — `CMD_TOGGLE_HUB` (H) и `CMD_CLOSE_HUB` (Esc).
- **Контроллер:** `game.gd` — `_toggle_hub`/`_open_hub`/`_close_hub`/`_select_hub_location`/`_refresh_hub`; открытие выбирает `last_location` или первую точку и отмечает её посещённой (тихое сохранение, строка первого посещения в журнал); выбор точки кликом/тапом обновляет панель; `_refresh_ui` обновляет хаб при каждом автосохранении действий; «Войти в Башню» (`CMD_START_BATTLE`) закрывает хаб и запускает бой; в бою кнопка «Хаб» заблокирована, открыть хаб нельзя. Границы TD-09 сохранены (`game.gd` не создаёт узлы UI, `GameView`/`HubLobby` не трогают сессию/сохранения/файлы).
- **Графика:** `ProceduralArt.hub_background()` 960×360 (ночной лагерь у подножия Башни: небо/луна/горы/Башня, Врата с порталом, Круг Призыва, таверна, лавка, шатёр, доска заказов, фонари, кусты) и 7 иконок `hub`, `hub_summon`, `hub_tavern`, `hub_merchant`, `hub_missions`, `hub_barracks`, `hub_gate`; `AssetLibrary.hub_background()`; 57 ассетов, `manifest.json`, `-- --check`. Оригинальность: никаких сторонних ассетов/имён/образов (проверяется тестом). Подробности — `docs/HUB_LOBBY.md`.

## Обновление этапа 7a (этап 51): пространственный хаб (Presentation/Application)

- **Контент/инфраструктура:** `camp_foothold` расширен до 4 комнат (площадь, тропа к Вратам, таверна/лавка, ремесленный ряд); 10 объектов с `hub_location_id` (`data/hub_locations.json`); `FloorContentLoader` — `hub_location_id` у объектов (тип `building`), `config.hub_coverage` (полнота покрытия всех точек хаба + достижимость BFS-валидацией: `duplicate_hub_location`/`hub_location_missing`/`hub_location_unreachable`/`exit_unreachable`/`hub_unavailable`), карта `hub_locations` в модели; `ExplorationService.interact()` возвращает `hub_location_id`.
- **Application/контроллер:** `game.gd._on_world_hub_location_requested` (посещение + панель точки поверх паузы мира; Врата → `travel_to floor_001`), `_open_spatial_hub` («Хаб»/H/«В лагерь» → мир), `_open_hub_panel`/`_close_hub` (legacy-диорама как панель точки, возобновление мира на той же позиции), `_world_hub_actors`/`_refresh_world_hub_actors` (расписание → актёры мира), день гильдии обновляет актёров/пузыри; `InputAdapter.CMD_HUB_PANEL` (P) — доступ к legacy-панели; `InputAdapter.CMD_TOGGLE_HUB` (H) — пространственный хаб.
- **Presentation:** `WorldScreen` — сигнал `hub_location_requested` (после `world_object_interacted`, до `travel_to`), `set_hub_actors`, разговор с актёром по «Действию» (`world_actor_talked`), подсказка «Поговорить: Имя»; `WorldScene` — слой актёров (24×32 nearest, idle/walk, патруль, `advance_actors`/`actor_entries`/`nearest_actor`), `ActorBubbleLayer` (пузыри над актёрами, TTL/лимит 3); `GameView` — оверлей хаба (`hub_root`+`hub_root_margin` в `host` над `world_screen`, отступы зеркалят `margin`) может открываться поверх мира. Границы слоёв сохранены (WorldScene без сессии/файлов, GameView без логики).
- **Сохранение:** схема v3 без изменений (`exploration` + `hub`). Подробности — `docs/SPATIAL_HUB.md`.

## Обновление этапа 52 (hotfix V2): старт в лобби, апгрейд pre-V2, визуал Магнуса, ввод

- **Точка входа (`game.gd._ready`):** после `session.load_or_create(upgrade_legacy_save_on_start)`
  и `_build_ui`/`screen_stack.push("main")` вызывается `_open_startup_lobby()` → `_open_world()`
  (сохранённая локация/позиция либо лагерь «Приют Подножия»); ошибка контента → fallback на
  меню с сообщением в журнале. `ScreenStack` по-прежнему `main→world`, `_close_world` (Esc/
  «Назад») возвращает вторичное меню, «Хаб»/H из меню — обратно в лобби. Инъекции для тестов:
  `start_in_lobby`, `upgrade_legacy_save_on_start` (по умолчанию true).
- **Сохранения (`GameSession`/`SaveRepository`/`SaveManager`):** политика старта
  `GameSession.load_or_create(upgrade_legacy_pre_v2)` + `needs_pre_v2_upgrade` (нет authored-героев
  в отряде/резерве) + `SaveRepository.archive_legacy_copy(tag)`/`SaveManager.archive_legacy_copy`
  (байт-в-байт архив рядом с сейвом, проверка копии, переиспользование идентичного архива,
  `last_archive_error`). Ошибка архивации → оригинал не трогается. Схема v3/миграции не менялись;
  прямые вызовы `load_or_create()` без политики читают v2 как раньше (`docs/SAVE_SYSTEM_V3.md` §14).
- **Визуал authored-героя:** `GameSession.get_authored_hero_sprite_path`; `game._arena_heroes`
  передаёт `sprite_path`; `BattleArena._hero_texture` (authored idle-кадр 48×48 → fallback
  `battle_hero_texture`), `HubLobby.set_authored_sprites`/`authored_sprite_for` (из
  `GameView._authored_sprite_map`). Legacy-герои — прежний fallback (`docs/AUTHORED_HEROES.md` §13).
- **Ввод (Presentation):** `scenes/main.tscn`/`Game._ready` и `WorldScreen` —
  `MOUSE_FILTER_IGNORE` (тач/клик по свободной области мира доходит до `_unhandled_input` →
  `WorldScreen.handle_input_event` → `WorldTouchControls`; кнопки/панели-дети получают GUI-ввод
  сами; `hub_root`/`hub_root_margin` IGNORE, `hub_overlay` STOP только когда открыт и лежит в
  `host` над `world_screen`). `WorldScreen.set_world_paused(true)` отключает «Назад» и прячет/
  сбрасывает touch-контролы (возврат при `false`/открытии мира). Компактная панель точки:
  `hub_actions_row`/`hub_citizen_actions_row` под описанием, до списка жителей. Подробности —
  `docs/SPATIAL_HUB.md` §10.

---

## Autonomous Exploration / Expedition (этап N1, редакция V2.1)

**Статус:** архитектура этапа N1 «Автономная экспедиция: ИИ героев в мире и режим наблюдателя» (ветка `feature/v2-autonomous-expedition`, 2027-01-01, этап 54). Основание — решения владельца V2.1 (`docs/CONCEPT_V2.md` §0, `docs/DECISIONS.md`): игрок не управляет героями напрямую; роль игрока — глава гильдии/командир, наблюдающий экспедицию и отдающий приоритеты, приказы, паузу/скорость/отзыв. Подробная модель, формула скоринга, примеры и тест-план — `docs/AUTONOMOUS_EXPEDITION.md`; контракты — `docs/TECHNICAL_SPEC.md` §17. Прежние положения о ручном управлении ведущим героем в исследовании (V2.0) заменены настоящим разделом и сохраняются как исторические.

### Слои и файлы

| Слой | Файл / класс | Ответственность |
|---|---|---|
| Domain: навигация | `scripts/domain/exploration/expedition_navigation.gd` (`ExpeditionNavigation`) | Чистый домен без Node/UI/файлов/RNG. Сетка **8 px** над `bounds_px` комнаты; непроходимость по коллайдеру **12×10** в точке ног (`[x-6, x+6] × [y-10, y]`, как у спавна/игрока); детерминированный **BFS (4 направления)** — кратчайший путь по **4 направлениям** (`up/right/down/left`, без диагоналей, фиксированный порядок соседей, tie-break по индексу клетки; A* в N1 не реализован); радиус цели пути взаимодействия `INTERACT_GOAL_RADIUS = 20 px` (при `service.interact` 40 px); результат — массив waypoint-точек по клеткам (старт → цель), `[]` при отсутствии пути; перестроение при смене цели/комнаты/состояния препятствий |
| Domain: ИИ экспедиции | `scripts/domain/exploration/expedition_director.gd` (`ExpeditionDirector` / ExplorationAI) | Приоритеты `explore_all` (по умолчанию), `seek_treasure`, `reach_goal`, `retreat`, `avoid_combat`; личность/ценности/состояние из Character Life (`personality_from_life`); оценка кандидатов с `score`/`scores` (карта кандидатов `{key: score}`)/`score_factors` (вклады компонентов)/`reason`/`explanation`; детерминизм без RNG, tie-break по `key`/id; фиксированный шаг **1/60** (`tick()` без dt); статусы `active`/`completed`/`blocked`/`withdrawn`; приказы `disarm_traps`/`engage_encounter` с редким объяснимым отказом; события `intent_decided`, `order_refused`, `order_accepted`, `expedition_status_changed`, `expedition_priority_changed`; лимит тактов, защита от петель и повторного взаимодействия с использованными объектами |
| Presentation: HUD наблюдателя | `scripts/presentation/ui/expedition_hud.gd` (`ExpeditionHud`) | Показ строки статуса/решения/объяснения ИИ и кнопок «Пауза»/«Продолжить», «Скорость ×N», «Приоритет: …», «Отозвать отряд»; кнопки **48 px** (touch-friendly), без фокуса; сигналы `pause_pressed`/`speed_pressed`/`priority_pressed`/`withdraw_pressed`; клавиши `Space`/`P` — пауза, `F` — скорость, `G` — приоритет, `R` — отозвать, `Esc` — назад/выйти из мира (через `InputAdapter`); не управляет доменом напрямую — отправляет сигналы |
| Интеграция: мир | `scripts/presentation/ui/world_screen.gd` (`WorldScreen`), `scripts/presentation/world/player_controller.gd` (`PlayerController`), `game.gd` | Режимы `observer` (по умолчанию для этажей) и `manual` (debug/legacy; флаг `force_manual_world` / `set_control_mode` / `enable_manual_control`); `game.gd` передаёт `control_mode` (`manual` для `camp_foothold` или при `force_manual_world`, иначе `observer`); камера следует за лидером; диалог останавливает тики экспедиции (автозакрытие ~0.9 с в `observer` / `close_dialogue()`, HUD скрыт), бой/панель — через `set_world_paused(true)` (HUD скрыт, после продолжения виден); продолжение (`notify_world_changed`, `resume_after_battle`, `notify_battle_outcome`); ручной `PlayerController`/джойстик — только debug/legacy |

### Поток данных

1. `ExplorationService`/модель мира и комнат (`FloorContentLoader`) дают геометрию (`bounds_px`, `solids`), объекты, NPC, встречи, переходы и текущее состояние исследования; `location_model()` — только чтение для навигации/ИИ.
2. `WorldScreen` в режиме `observer` накапливает `delta × observer_speed` и вызывает `ExpeditionDirector.tick()` целыми фиксированными шагами **1/60** (при паузе шаги не выполняются; при ×2/×4 — 2/4 шага на такт, не более `OBSERVER_MAX_STEPS_PER_FRAME = 12` за кадр). `tick()` читает состояние лидера и Character Life, строит кандидатов (`interact`/`trigger`/`exit`), оценивает их (`score`/`scores`/`score_factors`/`reason`/`explanation`) и выбирает действие; `ExpeditionNavigation` даёт waypoint-путь (`find_path_to_point`/`find_path_to_rect`).
3. Действие применяется к домену исследования/миру (движение по waypoint через `ExplorationService.step`, взаимодействие, переход, запуск встречи). Встреча идёт через существующую связку `EncounterRequest` → бой → `EncounterResult` → возврат в мир; на время боя/диалога/панели экспедиция ставится на паузу и продолжается после закрытия; итог боя передаётся `notify_battle_outcome(encounter_id, victory)`.
4. События (`intent_decided`, `order_refused`, `order_accepted`, `expedition_status_changed`, `expedition_priority_changed`) вычитываются `drain_events()` и публикуются в `EventBus`/журнал и HUD наблюдателя; `reason`/`explanation`/`scores`/`score_factors` объясняют каждое решение. Отзыв (`withdraw_expedition`) переводит директор в `withdrawn` и через `withdraw_requested` возвращает отряд в хаб с автосохранением.

### Границы и детерминизм

- Domain-слой (`expedition_navigation.gd`, `expedition_director.gd`) — чистый GDScript без `Node`, сцен, файлового I/O, UI и генераторов случайных чисел; никакого RNG, tie-break по стабильному id; одинаковые входные данные и шаг дают одинаковую последовательность решений и путей.
- Presentation (`expedition_hud.gd`, `WorldScreen`) не читает и не пишет сохранения и не мутирует домен в обход команд; `game.gd` — контроллер, передающий `control_mode` и команды наблюдателя.
- Offline-first: без обязательных LLM/облака/сети; ассеты только оригинальные.

### Временные ограничения N1 (переносы)

- **Пространственный хаб `camp_foothold`** в N1 остаётся в **ручном режиме навигации** (WASD/джойстик) до UX-каркаса N2 — явное временное ограничение; `observer` включается для этажей/экспедиций, а не для хаба.
- **Спутники** участвуют в бою через существующий ростер (`BattleManager`/`party`), но в мире визуально не отображаются и не следуют строем — только лидер; визуальное следование/строй — перенос (N2/N5, `TD-71`).
- Автоотчёт для пройденных этажей и забеги — N3 (`TD-73`); призыв/«Печати Зова»/обучение — N3 (`TD-74`); боевая глубина (позиции + 5 приказов) — N4 (`TD-75`); расширенное влияние Character Life в экспедиции — N5 (`TD-76`); хаб в автономном режиме — N2 (`TD-72`).
- Ручной режим (`manual`) сохраняется как debug/legacy для тестов и старых сценариев и не является основным игровым управлением V2.1.

## Этап N2 (V2.1): UX-каркас, автономный хаб, Party Settings 4, карта приключений

- **Автономный хаб:** `camp_foothold` в обычной игре открывается observer-режимом (`WorldScreen.hub_scene() == true`): джойстик/действие/HUD экспедиции скрыты, ИИ-экспедиция в хабе не запускается (ведущий остаётся в лагере, герои/обыватели живут по расписанию). Точки открываются кликом/тапом по маркерам зданий (`WorldScene.room_hub_markers()` → `WorldScreen.hub_marker_buttons`, touch ≥48 px) и существующей панелью точки; Врата → `floor_001` (observer). `force_manual_world` — debug/legacy-флаг ручного режима.
- **UX-каркас (`hub_shell.gd`):** верхняя панель (золото, этаж/день, место под «Печати Зова» N3), нижняя навигация «Герой / Приключение / Гильдия / Призыв / Меню» (≥48 px, без focus), экраны «Герой» (коллекция + карточка + витрина `HeroShowcase`), «Отряд» (Party Settings), «Приключение» (карта этажей), «Гильдия» (день гильдии + существующая панель хаба), «Призыв» (каркас → прежний призыв, пометка N3). «Назад»/Esc закрывает экран в хаб; «Меню» = старая main-UI, «Назад»/Esc из неё возвращает в хаб (`CMD_CLOSE_HUB` → `_open_spatial_hub`); новые команды `InputAdapter.CMD_SHELL_*`.
- **Party Settings (4 героя):** `SaveManager.MAX_PARTY_SIZE = 4`, `MAX_RESERVE_SIZE = 21`; старые 5-геройные сейвы сохраняют всех: «лишний» герой переносится в конец резерва при валидации (`SaveManager._validate_payload`) и `GameSession._normalize_party_limit()`; 6+ героев в отряде — невалидно; схема v3 не менялась. UI использует `GameSession` (`promote/demote/swap/get_collection_view`), отказы видны в UI и журнале.
- **Карта:** `floor_001` (название/сложность/0★-заглушка/«Первое прохождение»/«Продолжить на этаже» при сохранении) → запуск observer-экспедиции; `floor_002+` — заглушки «Скоро». Звёзды/забеги/автоотчёт — N3.
- **Бой:** `BattleManager.FULL_PARTY_SIZE = 4` — база масштабирования врагов для неполного отряда после сольного рубежа.
- **Тесты:** новые `test_hub_ui_shell.gd`, `test_party_settings.gd`, `test_adventure_map.gd`, `test_hero_screen.gd`; осознанно обновлены существующие наборы (лимит 5→4, автономный хаб/`force_manual_world`) — список и числа в `docs/DEVELOPMENT_LOG.md` (этап 55); GUI-скриншоты `preview_screenshots/n2_*.png`. Детали — `docs/UX_HUB_MENUS.md`.

## §3.x Этап N3a: экономика призыва, не-бойцы, туториал

- Домен: `scripts/domain/summon/unified_summon_service.gd` (единый призыв, RNG explicit seed, odds_view), `scripts/domain/summon/spark_service.gd` (искры), `civilian_service.gd` (`authored_citizen`, пустой `profession_id`).
- Инфраструктура: legacy-вид `zov_economy` (`data/zov_economy.json`), вид `citizens` (`CitizenContentAdapter` + `CitizenContentLoader`), награды `seals` в `FloorContentLoader`, `SaveManager._validate_zov`, миграции `SaveMigrations` (zov/tutorial_done), `SaveApplier`.
- Приложение: `GameSession` — `zov_seals`, `character_sparks`, `zov_summon_state`, `tutorial_done`; `exchange_gold_for_seals`, `summon_unified`, `get_unified_summon_view`, `complete_tutorial`, `get_tutorial_view`, `get_floor_access`, `invest_character_sparks`, `train_resident_profession`, расширенный `train_resident_class`; `game.gd` — `start_tutorial_on_new_game`, отложенное завершение обучения по `expedition_status_changed`, гейт запуска этажей, новые обработчики UI.
- Презентация: `HubShell` (реальные Печати в верхней панели, экран «Призыв», жители/обучение в «Гильдии», искры/вложение в «Герое», узел «Обучение» и гейт на карте), `GameView` (сигналы `hub_shell_summons_action_requested`, `hub_shell_hero_spark_requested`), `event_log_formatter` (подписи новых отказов).
- Подробности и ограничения — `docs/SUMMON_TUTORIAL.md`.

## §3.y Этап N3b: забеги этажей, звёзды и автоотчёт

- **Домен:** `scripts/domain/exploration/floor_run_rules.gd` (`FloorRunRules`) — чистые правила: флаги этажа для сброса (`floor_run_flags`), сундуки/тайник/флаги завершения, `stars_breakdown(floor_id, model, flags, visited_rooms)` (0..3★, 0★ без завершения), `stars_text`, `is_tower_floor`, `normalize_floor_entry`; `SeedPolicy.floor_run_seed_for(world_seed, floor_id, run_id)`.
- **Данные:** `data/zov_economy.json` → `floor_runs` (`repeat_gold`, `unique_item_repeat_gold`, `unique_item_categories`, `auto_report_max_ticks`); legacy-вид `zov_economy` расширен (`ZovEconomyLoader`, дефолты при отсутствии секции).
- **Приложение:** `GameSession` — мета `floor_progress_state` (`floor_progress`: `first_clear/clears/best_stars/runs/unique_items/last_run/last_finalized_run_id`, `run_counter`, `last_report`), маркер активного забега в `exploration` (`run_floor_id`/`run_id`/`run_baseline`); жизненный цикл `begin_or_resume_floor_run` → `_start_new_floor_run` (сброс состояния этажа: флаги/комнаты/объекты/встречи/триггеры/награды/позиция входа) / `resumed`; `abort_floor_run` (отзыв/замена/провал — без наград); `_finalize_floor_run` (звёзды, `best_stars=max`, `clears+=1`, `first_clear`, идемпотентность по `run_id`); `apply_world_reward` — repeat-награды `floor_clear` и конвертация уникальных предметов; миграция legacy-прогресса по флагам. `FloorRunAutoReport` (`scripts/application/floor_run_auto_report.gd`) — headless-повторный забег: `ExplorationService` + `ExpeditionDirector` + `BattleManager`/`EncounterBuilder`/`EncounterContracts` + `BattleOutcomeApplier` (`apply_encounter_result`) + `apply_world_reward` → отчёт `last_report` (детерминизм от `world_seed`/состояния).
- **Сохранение:** схема v3 без изменений версии; аддитивные `floor_progress` и поля `exploration`; строгая валидация `SaveManager`; `SaveApplier`; миграция `2→3` добавляет `floor_progress`; детали — `docs/SAVE_SYSTEM_V3.md` §18.
- **Презентация/интеграция:** `game.gd` — забег на Вратах/карте, отзыв→прерывание, синхронизация до награды, панель итога/«В хаб», «Быстрый отчёт» без разрушения активного забега и контекста локации, карта со звёздами/бейджами/кнопками, unlocked-подпись `floor_002`; `WorldScreen.RunReportPanel` (прокрутка, «В хаб»); `HubShell` — кнопки состояния/«Быстрый отчёт»/оверлей отчёта; `GameView` — новые сигналы.
- **Тесты:** `test_floor_runs.gd`, `test_auto_report.gd`; осознанные правки `test_adventure_map.gd`, `test_floor_001_flow.gd`, `test_save_v3_migration.gd`; подробности — `docs/FLOOR_RUNS.md`.
