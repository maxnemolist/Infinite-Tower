# Связка исследования и боя (этап 4 директивы V2)

**Статус:** этап 4 выполнен в ветке игры `feature/v2-stage4-encounter-combat` (от `feature/v2-stage3-saves-v3`, PR #60; новый PR открыт, не слит) и ветке ITDS `feature/itds-65-stage4-encounter-combat` (от `feature/itds-64-stage3-saves-v3`; новый PR открыт, не слит). Предыдущие PR #53–#60 и ITDS #11–#18 не трогались, в `main` ничего не сливалось.

Связанные документы: `docs/ARCHITECTURE.md` §3.1–3.2, §4; `docs/WORLD_EXPLORATION.md` §8; `docs/SAVE_SYSTEM_V3.md`; `docs/CONTENT_ARCHITECTURE.md` §4; `docs/ROADMAP_V2.md` (этап 4).

## 1. Контракты (Domain: `scripts/domain/combat/encounter_contracts.gd`)

Чистые данные (`RefCounted`, без Node/UI/файлов/времени/RNG). Все новые поля аддитивны к `ARCHITECTURE.md` §3.1–3.2.

### 1.1 `EncounterRequest` (Exploration → Combat)

Строится `EncounterBuilder` / `GameSession.build_encounter_request(encounter_ref, options)`:

```json
{
  "request_id": "enc_floor_001_encounter_patrol_corridors_a1",
  "encounter_ref": "floors/floor_001/encounters/encounter_patrol_corridors",
  "encounter_id": "encounter_patrol_corridors",
  "floor_id": "floor_001",
  "title": "Патруль стражей",
  "level": 2,
  "location_ref": "floors/floor_001",
  "room_ref": "floors/floor_001/rooms/room_ruined_corridors",
  "trigger_id": "trigger_patrol_corridors",
  "source": "trigger | object",
  "party": ["h001"],
  "leader_id": "h001",
  "seed": 123456789,
  "world_seed": 987654321,
  "seed_salt": "floor_001_patrol",
  "attempt": 1,
  "flags": {},
  "modifiers": {},
  "context": { "floor": "floor_001", "guild_day": 0, "room_ref": "floors/floor_001/rooms/room_ruined_corridors" },
  "enemies": [
    {
      "id": "e0", "enemy_id": "e0",
      "creature_id": "ruin_sentinel", "creature_ref": "creatures/ruin_sentinel",
      "creature_name": "Страж-автоматон",
      "variant": "patrol", "name": "Патрульный страж",
      "level": 2, "hp": 38, "max_hp": 38, "attack": 8, "defense": 2, "speed": 2,
      "is_elite": false, "is_boss": false,
      "flags": ["patrol"],
      "type": "construct",
      "abilities": [ { "id": "clay_fist", "name": "…", "type": "attack" } ],
      "tactical_preferences": { "targeting": "nearest", "engagement": "melee", "aggression": "normal" },
      "behavior": { "patrol": true, "aggro_radius_px": 112, "idle_behavior": "…" },
      "sprite_path": "res://content/creatures/ruin_sentinel/sprites/idle.png",
      "frame_size": { "width": 48, "height": 48 },
      "anchor": { "x": 24, "y": 46 },
      "wave_index": 0
    }
  ]
}
```

`request_id` детерминирован: `enc_<floor_id>_<encounter_id>_a<attempt>`.

### 1.2 `EncounterResult` (Combat → Application)

Строится `EncounterContracts.make_result(...)` в `game.gd._finish_world_battle`:

```json
{
  "request_id": "enc_floor_001_encounter_patrol_corridors_a1",
  "encounter_ref": "floors/floor_001/encounters/encounter_patrol_corridors",
  "encounter_id": "encounter_patrol_corridors",
  "floor_id": "floor_001",
  "title": "Патруль стражей",
  "level": 2,
  "outcome": "victory | defeat | retreat | aborted",
  "victory": true,
  "rounds": 4,
  "elapsed_seconds": 3.25,
  "seed": 123456789,
  "attempt": 1,
  "party": [ { "hero_id": "h001", "name": "Магнус", "hp_after": 158, "max_hp": 165, "alive": true } ],
  "enemies": [
    { "enemy_id": "e0", "id": "e0", "creature_id": "ruin_sentinel", "variant": "patrol",
      "name": "Патрульный страж", "level": 2, "hp_after": 0, "max_hp": 38,
      "defeated": true, "is_elite": false, "is_boss": false }
  ],
  "enemies_defeated": 2,
  "survivors": ["h001"],
  "enemy_survivors": [],
  "events": [ { "type": "enemy_defeated", "enemy_id": "e0", "creature_id": "ruin_sentinel", "variant": "patrol", "…": "…" } ],
  "consumables_used": {},
  "orders": [],
  "flags": ["cleared_patrol_corridors"],
  "reward": {},
  "floor_cleared": false,
  "xp_reward": 190,
  "xp_events": [],
  "level_ups": 0,
  "xp_skipped": false,
  "missions": {},
  "life_events": {},
  "message": "Победа: Патруль стражей. …"
}
```

Поля `flags/reward/floor_cleared/xp_*/missions/life_events/message` добавляет `BattleOutcomeApplier` в возвращаемую сводку и в `EncounterResult` (событие `encounter_finished`). `outcome = retreat|aborted` в текущем срезе обрабатывается как поражение без потерь (встреча остаётся для повтора).

Идентичность врагов: `enemy_id` (`id`), `creature_id`, `variant` — в `EncounterRequest.enemies`, в событиях боя (`BattleManager`) и в `EncounterResult.enemies`; отображаемое имя (`name`) — только fallback для UI/логов.

## 2. EncounterBuilder (`scripts/domain/combat/encounter_builder.gd`)

Детерминированная сборка ростера врагов из `waves[].entries[]` встречи (`floor_content_loader`) и моделей существ (`content/creatures/<id>/creature.json`, варианты/элита/боссы — данными). Слой Domain: вход — уже загруженные модели, без файлов/RNG.

Формула характеристик (одинаковый вход → одинаковый результат):

```text
mult   = variant.stat_multiplier (по умолчанию 1.0; < 0.1 → 0.1)
level  = entry.level → variant.level → creature.level
delta  = max(0, level - creature.level)
hp     = max(1, round(stats.hp * mult) + delta * 6)
attack = max(1, round(stats.attack * mult) + delta * 1)
defense= max(0, round(stats.defense * mult) + delta * 0)
speed  = max(0, round(stats.speed * mult))
```

`enemy_id` — `e0, e1, …` в порядке волн/записей/`count`. Константы: `MAX_ENEMIES_PER_ENCOUNTER = 12`, `LEVEL_HP_BONUS = 6`, `LEVEL_ATTACK_BONUS = 1`.

Ошибки — структурированные `errors: [{code, message}]`, без исключений: `missing_encounter`, `empty_waves`, `bad_wave`, `bad_entry`, `missing_creature_ref`, `unknown_creature`, `empty_roster`, `bad_count`, `unknown_variant`, `too_many_enemies`.

Seed встречи (`SeedPolicy.encounter_seed_for(world_seed, encounter_ref, seed_salt, attempt)`; в runtime `GameSession.build_encounter_request` считает seed через `SeedPolicy` и передаёт его в `EncounterBuilder`, у билдера есть чистый domain-fallback `_domain_seed` с той же FNV-1a формулой — без импорта infrastructure):

```text
seed = FNV1a_mix(world_seed, "encounter|<encounter_ref>|<seed_salt or encounter_id>", max(1, attempt))
```

Фактические встречи `floor_001`:
- `encounter_patrol_corridors` — 2 × `ruin_sentinel` / `patrol` (38 HP, 8 ATK, 2 DEF);
- `encounter_training_hall` — `training_automaton` / `stone_guard` (56/10/4) + `ruin_sentinel` / `patrol`;
- `encounter_ruin_keeper` — `ruin_keeper` / `keeper` (96/14/5, `is_elite`, `is_boss`).

`GameSession.build_encounter_request(encounter_ref, options)` парсит `floors/<floor>/encounters/<id>`, берёт `load_world_model`, грузит нужные `load_creature_model`, подставляет `party`/`leader_id` из отряда, `world_seed`, `attempt = attempts + 1` (или явный override), `seed_salt` из контента, `guild_day`; при неизвестной ссылке/существе возвращает `{ok:false, errors}`.

## 3. BattleManager: явный roster и идентичность (обратно-совместимо)

- `setup(party, floor, rules = {}, rpg_catalogs = {}, enemy_roster: Array = [])` — новый необязательный 5-й аргумент. Пустой roster — прежний тиковый путь с врагами по `battle_rules` (legacy «Начать бой» и старые тесты не изменены). Непустой roster — враги из контента: копируются `id/enemy_id, creature_id, variant, creature_ref, creature_name, name, level, hp/max_hp, attack, defense, speed, is_elite, is_boss, flags, abilities, tactical_preferences, behavior, sprite_path, wave_index`; флаг `explicit_enemy_roster = true`.
- Новые поля: `rounds_played` (инкремент в `_process_round`), `total_elapsed` (сумма клэмпнутых `delta` в `advance`), `initial_seed`.
- События несут идентичность: для врага-цели (`hero_attack`, `spell_cast` damage/control, `ability_used` c целью-врагом, `condition_applied/expired`) — `target_creature_id`/`target_variant`; для врага-актора (`enemy_attack`, `hero_defeated`) — `actor_creature_id`/`actor_variant`; `enemy_defeated` — `enemy_id`, `creature_id`, `variant` (и дублирующие `target_id/target_creature_id/target_variant`). Для legacy-врагов без `creature_id/variant` эти поля не добавляются (кроме `enemy_id`/`creature_id`/`variant` в `enemy_defeated`, где `enemy_id = id`, `creature_id = ""`, `variant = ""`).

## 4. Запуск боя из мира

Поток:

1. Триггер встречи в `ExplorationService` (`_process_triggers` / `interact`) → `encounter_requested` payload → `WorldScreen.handle_move_result` → `WorldScreen.encounter_requested(payload)` + `EventBus.encounter_requested`. Заглушка-панель «этап 4» удалена.
2. `game.gd._on_world_encounter_requested(payload)` → `start_world_encounter(payload)`:
   - `session.build_encounter_request(encounter_ref, {room_ref, trigger_id, source, title, context})`; ошибка контента → уведомление в панели мира + журнал (бой не стартует).
   - `WorldScreen.set_world_paused(true)` — мир скрывается/не обновляется, ввод мира отключён; сцена/сервис/позиция сохраняются (мир не закрывается).
   - `Battle.new(request.seed)` → `battle.setup(heroes, floor_number, battle_rules, rpg_catalogs, request.enemies)`; подключаются те же сигналы `battle_event/state_changed/battle_finished`, что у legacy-боя.
   - `ScreenStack.push("battle", …, view.main_screen_node())` — основная сцена (арена, журнал, управление боем) поверх мира; мир скрыт стеком.
   - `EventBus.encounter_started` (`{request}`); `battle.start()`.
3. Бой идёт существующим тиковым `BattleManager` (без позиций — этап 5); `Game._process` вызывает `battle.advance(delta * battle_speed)`; события форматируются в журнал и воспроизводятся на `BattleArena`. Во время боя/ожидания возврата меню-команды заблокированы (кроме паузы/скорости/приказа/сохранения/подтверждения возврата).
4. По завершении (`_on_battle_finished` → `_finish_world_battle(victory)`):
   - собирается `EncounterResult` (включая события, `rounds`, `elapsed_seconds`, `seed`, `attempt`, `party`, `enemies` с `creature_id/variant/enemy_id`, `consumables_used`);
   - `session.apply_encounter_result(result)` → `BattleOutcomeApplier`;
   - синхронизация домена мира: победа — `mark_encounter_cleared` + флаги; поражение — `mark_encounter_failed`, откат к точке входа комнаты для зонового триггера (`enter_room` → первый спавн комнаты);
   - `_sync_world_state()` + `_autosave_world()` (состояние пишется в v3);
   - `BattleArena.show_result(victory, floor, subtitle)` — баннер «ПОБЕДА / Встреча пройдена» (или «Этаж пройден» для `floor_cleared`), «ПОРАЖЕНИЕ / Отряд отступает — можно повторить»; кнопка старта становится «Вернуться в мир».
5. Подтверждение возврата (Enter / кнопка «Вернуться в мир» / `game.continue_world_after_battle()`):
   - `ScreenStack.pop()` → мир снова видим; `WorldScreen.resume_after_battle(message)` снимает паузу, синхронизирует сцену с доменом (та же комната/позиция; при поражении — точка входа) и показывает сообщение об итоге/наградах в панели мира.
   - `EventBus.encounter_finished` опубликован при применении результата (`BattleOutcomeApplier`).

Legacy-сценарий меню «Начать бой» (`_on_start_battle` → `Battle.setup` без roster → `session.apply_battle_result`) сохранён без изменений (регрессия зелёная).

## 5. Последствия (`scripts/application/battle_outcome_applier.gd`)

`BattleOutcomeApplier.apply(session, result)` (также `GameSession.apply_encounter_result`). Нормализует результат копией, проверяет `Contracts.validate_result`, ищет встречу в модели этажа (неизвестные id → `{ok:false, reason}`).

### Победа
1. Награды/флаги встречи через `GameSession.complete_world_encounter(encounter_ref)` (путь 2B): `on_victory.flags` → `exploration.flags`; `on_victory.reward_ref` → `apply_world_reward` (золото/предметы/флаги награды, однократно через `reward_claims`/`world_items`); `encounters_done` + `encounters[ref] = {triggered:true, cleared:true, trigger_ref, attempts}` (`complete_world_encounter` сохраняет прежний `attempts`, `attempts = max(prev, attempt)`); `floor_cleared` → флаг `floor_cleared`. Если награда не выдана (`reward_failed`, напр. `gold_limit`) — встреча не закрывается, побочных эффектов нет (победа не засчитывается; в мире — откат/освобождение триггера для повтора).
2. Расходники боя списываются (`apply_encounter_consumables` → `_apply_rpg_consumable_usage`): контракт `consumables_used` — вложенная карта `{hero_id: {item_id: count}}` (как `BattleManager.get_rpg_consumable_usage()`); плоская форма `{item_id: count}` принимается контрактом без падения, но инвентарь списывается по вложенной. Списание идёт и при победе, и при поражении, ровно один раз на применённый результат.
3. XP/уровни: `BattleResultService.encounter_xp_reward(encounter_level, rules)` = `reward_base_xp + max(1, level) * reward_xp_per_floor` по `data/battle_rules.json` (100 + 45·level: ур.2 → 190, ур.3 → 235, ур.5 → 325); `GameSession.apply_encounter_xp` применяет `RpgProgressionService.apply_xp` к каждому герою отряда (тот же путь, что `apply_battle_result`), возвращает `xp_events/xp_applied/level_ups`; недоступные каталоги → `xp_skipped`.
4. Миссии: `apply_encounter_mission_event(true, floor_number)` → `MissionService.apply_event({"type":"battle_victory","floor":N})` (прогресс `win_battles`/`reach_floor`).
5. Character Life: событие `encounter_victory` (`CharacterLifeService.EVENT_EFFECTS`: mood +5, stress +3, fatigue +8, confidence +4, satisfaction +3, motivation +3; память `type=victory`, `context=encounter_ref`; базовое отношение к напарнику по кругу при отряде > 1), `event_id = "encounter:<ref>:battle:win"` (+ `:<attempt>` при attempt > 1), TD-35-идемпотентность.
6. `attempts = max(prev, attempt)`, `cleared=true`; `session.mark_encounter_result_applied(result_id)`.

### Поражение
- Наград/флагов/XP/прогресса миссий нет; `floor_cleared=false`; встреча **не** закрывается (`cleared=false`, `triggered=false`, `trigger_ref` сохраняется; домен `mark_encounter_failed` снимает зону/объект с удержания — повтор возможен).
- Расходники боя списываются; Character Life: `encounter_defeat` (mood −7, stress +9, fatigue +10, confidence −5, satisfaction −4, trust_in_commander −1; память `type=defeat`, `context=encounter_ref`; отношение к напарнику +1 trust/affection), `event_id = "encounter:<ref>:battle:lose"` (+ `:<attempt>`).
- **Постоянной смерти/потери героев нет:** `BattleManager` работает с копиями отряда, `session.heroes` не изменяются (HP/состав/уровни/экипировка сохраняются), герои не удаляются; поражение в мире — откат к точке входа комнаты и возможность повтора.
- `attempts = max(prev, attempt)`; следующий заход получает `attempt+1` и новый детерминированный seed (при фиксированном состоянии/attempt воспроизводимо).

### Хранитель руин (`encounter_ruin_keeper`, `on_victory.floor_cleared=true`, `reward_ref=reward_guardian`)
- Флаги: `guardian_defeated`, `floor_cleared`, `keeper_defeated_reward` (из награды); `encounters_done` содержит встречу; награда: +80 золота, предмет `keeper_sigil` «Печать Хранителя» (категория crystal), `reward_claims["floors/floor_001/rewards/reward_guardian"]=true`; сообщение содержит «Этаж пройден!».
- Далее объект `object_guardian_seal` (требует `guardian_defeated`) выдаёт `floor_001_completed` + `reward_floor_clear` (+25 золота) — как в 2B.

## 6. Идемпотентность, seed, retry

- **Повторное применение того же `EncounterResult`** (тот же `request_id`/`result_id`) в сессии → `{ok:false, reason:"already_applied", duplicate:true}`, без наград/XP/миссий/памяти/событий. Персистентная защита: если `attempt <= exploration.encounters[ref].attempts` (попытка уже завершена и записана в v3) и встреча не `cleared`, результат отклоняется как `already_applied` и после загрузки сохранения; расходники при этом повторно не списываются.
- **Повторная победа по уже побеждённой встрече** (новый `request_id`/`attempt`, в т.ч. после загрузки сохранения, когда in-memory журнал применённых результатов сброшен) → `{ok:false, reason:"already_cleared", duplicate:true, flags:[…]}`: награды/XP/миссии/Character Life не применяются; флаги победы возвращаются для синхронизации домена.
- **Поражение по уже побеждённой встрече** отклоняется (`already_cleared`).
- **Счётчик попыток** хранится в `exploration.encounters[ref].attempts` (аддитивное поле схемы v3, только int ≥ 0; валидируется `SaveManager`). Он сохраняется/восстанавливается вместе с v3, поэтому повтор после поражения (в т.ч. после перезапуска) продолжает нумерацию и меняет seed. Он же служит персистентным признаком обработанной попытки (см. выше).
- **Seed**: `SeedPolicy.encounter_seed_for(world_seed, encounter_ref, seed_salt, attempt)`; `world_seed` — из сохранения; `seed_salt` — из `encounter.json`; при фиксированном `world_seed/encounter_ref/attempt` запрос, roster и seed побитно совпадают. Явный `seed` в `options` — override для тестов/реплеев.
- `_encounter_results_applied` — in-memory словарь сессии, сбрасывается в `load_or_create`; персистентный источник истины — `exploration` v3 (`cleared`/`encounters_done`/`attempts`). **Сохранение во время активного боя из мира откладывается** (`_on_save` не пишет live-состояние `triggered=true/cleared=false`; автосохранение выполняется после завершения боя/возврата в мир). При восстановлении незавершённая встреча (`cleared=false`) нормализуется в `triggered=false`, а её триггер (зона/объект) освобождается — старые/«подвисшие» сейвы с `triggered=true, cleared=false` позволяют повторить встречу.

## 7. Сохранение v3 (без v4)

Новых версий схемы нет. Используются существующие поля `exploration` (`encounters`, `encounters_done`, `flags`, `reward_claims`, `world_items`, позиция/комната/локация) + аддитивное `encounters[<ref>].attempts` (int 0..1 000 000; при 0/отсутствии не пишется, старые сейвы валидны). `exploration.encounters` нормализуется обратно в `{triggered, cleared, trigger_ref[, attempts]}`; `SaveMigrations.LATEST_SCHEMA_VERSION` остаётся 3; миграция `2→3` не изменилась. После load: побеждённые встречи не триггерятся (домен восстанавливает `cleared` из `encounters_done`/`encounters`), поражение можно повторить (attempts+1).

## 8. UI боя и существа контента

- `BattleArena` (`scripts/presentation/ui/battle_arena.gd`): юниты сохраняют `creature_id/variant/level/sprite_path`; сигнатура ростера и `sync_state` учитывают id/creature_id/variant; матчинг событий по `id` (имя — fallback, как раньше). Спрайт врага: `AssetLibrary.texture_from_path(sprite_path)` (оригинальный PNG `content/creatures/<id>/sprites/idle.png`, 48×48) → иначе прежний `battle_enemy_texture(name)` (PNG `assets/generated/arena/enemies/*` / процедурный fallback). Пропорции текстуры сохраняются при отрисовке (48×48 не сплющивается под 96×128).
- `GameView.render_enemies` показывает PNG существа, если есть `sprite_path`, иначе прежний портрет по имени.
- События героя (`hero_attack`, `ability_used`, `spell_cast`, `consumable_used`) несут `actor_id`; `BattleArena` матчит актёра-героя по `id` с fallback на имя (как врагов) — два героя с одинаковым именем не путаются.
- `test_battle_arena` и `test_procedural_assets` не ослаблялись: паритет `ENEMY_SPECS`/`enemy_names` (3 legacy-врага) сохранён; добавленные проверки — в `test_encounter_contracts.gd` (включая двух врагов с одинаковым `name`, разными `id/variant/creature_id`).
- Во время боя из мира основная сцена (арена/журнал/кнопки) показывается поверх скрытого мира; кнопка старта на время результата — «Вернуться в мир».

## 9. Тесты и проверки (факт)

- Новые наборы: `tests/test_encounter_contracts.gd` (**124**), `tests/test_battle_outcome.gd` (**111**), `tests/test_encounter_trigger.gd` (**103**), `tests/test_vertical_slice_flow.gd` (**76**).
- Осознанные правки существующих: `test_floor_001_flow` (248: заглушка «этап 4» заменена проверками реального боя из мира — EncounterRequest/ростер/бой/победа/возврат/флаги), `test_world_persistence` (175: встреча Учебного зала проходит через бой, добавлены проверки ростера/возврата/XP/attempts), `test_save_v3_migration` (344: добавлены invalid/valid случаи поля `attempts`). Смысл проверок сохранён/усилен; список — в `docs/DEVELOPMENT_LOG.md`.
- Полный прогон всех `tests/test_*.gd`: **74 набора — 24 446 passed, 0 failed, все exit 0** (базовая линия до этапа 4: 70 / 23 948).
- `Godot_v4.8-stable_win64.exe --headless --path . --import` → exit 0; `tools/validate_content.gd -- --check` → exit 0 (`content_version=0.5.0, heroes=1, floors=2, environments=2, creatures=3, errors=0`); `build_world_assets.gd -- --check` (36), `build_placeholder_assets.gd -- --check` (122), `build_hero_assets.gd -- --check` (40) → exit 0; headless-сцена (обычная, 800×450, 1280×720, 1920×1080, `--quit-after 3`) → exit 0 без ERROR/WARNING; `git diff --check` — чисто.
- GUI Windows (реальный запуск, `preview_screenshots/capture_s4.gd`; отдельный сейв `user://s4_preview.json`, сейв владельца `save_v1.json` не изменён — SHA-256 до/после совпал): `s4_encounter_prompt.png`, `s4_battle_content_enemies.png`, `s4_battle_victory.png`, `s4_return_world_rewards.png` (1280×720, не коммитятся). Сценарий: новая игра → лагерь → Врата → floor_001 → патруль в коридорах (вход в зону движением D) → бой 2× «Патрульный страж» (ruin_sentinel/patrol, оригинальные PNG существ) → победа (XP +190, флаг `cleared_patrol_corridors`, память victory) → «Вернуться в мир» → та же комната/позиция, сообщение о победе/опыте; автосохранение записано.

## 11. Независимый аудит diff (findings исправлены)

- **High-1 (контракт `consumables_used`):** нормализация сохраняет вложенную карту `{hero_id: {item_id: count}}` (без `int(Dictionary)`), плоская форма безопасно поддерживается контрактом; списание инвентаря при победе/поражении покрыто тестами (`test_battle_outcome`: победа/поражение/повтор не списывают дважды).
- **High-2 (сохранение/пауза во время боя и «зависший» `triggered=true`):** `_on_save` откладывает запись во время боя из мира; `ExplorationService.restore_persisted_state` нормализует незавершённые встречи (`cleared=false → triggered=false`) и освобождает их триггеры (включая старые v3-сейвы); `capture_exploration` не переносит stale `triggered` и синхронизирует снятие триггеров; тесты — `test_encounter_trigger` (`stale_trigger_restores_retryable`, `save during battle deferred`).
- **Medium-3 (ошибка контента «сжигала» триггер):** при отказе старта встречи вызывается `mark_encounter_failed` + синхронизация; тест `start_failure_frees_trigger`.
- **Medium-4 (идемпотентность поражения после загрузки):** персистентный guard `attempt <= attempts` в `BattleOutcomeApplier` (повторный результат поражения после reload → `already_applied`, без стресса/памяти/расходников); тест в `test_battle_outcome` (`save: duplicate defeat after load rejected`).
- **Low-5:** `complete_world_encounter` сохраняет прежний `attempts`, `record_encounter_attempt` берёт `max(prev, attempt)`; тест `test_direct_complete_preserves_attempts`.
- **Low-6:** `EncounterBuilder` больше не импортирует `SeedPolicy` (domain-fallback с той же FNV-1a формулой; application передаёт seed через `SeedPolicy`); тесты равенства seed сохранены.
- **Low-7:** непустой явный `enemy_roster` всегда `explicit_enemy_roster=true`; невалидные записи не подменяются legacy-врагами (тест).
- **Low-8:** повторный `battle_finished` мирового боя игнорируется (guard `not _world_battle.is_empty()` + отключение сигнала после завершения); тест duplicate battle_finished не начисляет legacy-награды.
- **Low-9:** события героя несут `actor_id`; `BattleArena` матчит героя по id (тест с двумя героями с одинаковым именем).
- **Low-10 / Nit-11 / Nit-12:** синхронизированы числа документации/тестов (74 набора / 24 446 passed); исправлено условие в тесте invalid-результата; модели существ кэшируются в `GameSession._creature_model_cache` (сброс в `load_or_create`); в `knowledge/ENCOUNTER_COMBAT.md` добавлена формула `speed`.

## 10. Ограничения и переносы

- Позиционность, дистанции, слоты и позиционные приказы — этап 5; тактические приказы 5 типов и `DecisionContext/AiArbiter` — этап 6 (сейчас доступен только существующий `issue_focus_order`).
- Поведение существ в бою пока использует общий тиковый выбор цели/атакующий цикл `BattleManager`; `tactical_preferences/behavior` существ переносятся в request/enemies, но отдельный вражеский ИИ по этим данным — этап 5/6.
- Глубина Character Life (цели/отношения/реакции от встреч) — базовая детерминированная (этап 6 расширит); воспоминания уже пишутся с `context=encounter_ref`.
- Ловушки по-прежнему не наносят урон (этап 4/6 не расширял).
- Бой из мира использует существующую основную сцену с ареной/журналом; выделенный полноэкранный battle-экран и анимации существ — этап 5/9.
- `retreat/aborted` в `EncounterResult` обрабатываются как поражение без потерь (без отдельного исхода отступления).
- Следующий приоритет по прямому запросу владельца — пространственное лобби/гильдия «Приют Подножия» (вид сверху, этап 7a), затем этап 5 (позиционный бой).

## 12. Боевые приказы в EncounterResult (N4a, этап 58)

- `EncounterResult` аддитивно получил `order_summary` (словарь; по умолчанию `{}`) и заполняемое `orders` (история событий приказов боя из `BattleManager.get_order_history()`); существующие поля/валидация не изменены (`validate_result` по-прежнему проверяет `outcome` и `encounter_ref`).
- `order_summary`: `active` (`get_active_order_view()` — `id/name/instance/target_id/resolved_target_id/target_name/auto/active/accepted_hero_ids/refused_hero_ids/explanation`), `issued`, `refusals`, `accepted`, `history`, `retreat_signal`, `refused_hero_ids`. Наполняется в `game.gd::_finish_world_battle` при сборке `EncounterResult` для боя из мира; legacy-бой (`_on_battle_finished`) приказ в сохранение не пишет.
- События боя: `order_issued`, `order_refused`, `intent_decided` (поля `hero_id/order/order_id/order_name/order_instance/target_id/target_name/reason/explanation/score_factors`); действия под приказом несут `order_id`/`order_target_id`; вражеские атаки по прикрываемому союзнику — `guard_bonus`.
- `BattleOutcomeApplier`/награды/XP/память/флаги/сейв v3 не меняются: приказы не сохраняются и на исход встречи влияют только через бой (цели/способности/защита). Детали — `docs/BATTLE_ORDERS.md`.
