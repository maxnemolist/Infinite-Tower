# RPG Profile Integration — этап 2 D&D-inspired слоя

**Статус:** этап 2 плана `docs/DND_CONTENT_AUDIT.md` §9 (RPG-профиль героя и сохранения) реализован.
**Дата:** 2026-12-31.
**Связанные документы:** `docs/RPG_CONTENT_SLICE.md` (каталоги и загрузчик), `docs/DND_CONTENT_AUDIT.md` §4.3/§7.4/§9, `docs/DND_RPG_INTEGRATION.md`, `docs/CHARACTER_LIFE_SYSTEM.md`, `docs/ROADMAP.md`, `docs/TECHNICAL_DEBT.md` (TD-40).

## 1. Назначение и границы

RPG Identity/build героя вынесена в отдельный блок `hero.rpg` рядом с `hero.life`:
- `life` — личность, ценности, состояние, цели, память, отношения (не менялась);
- `rpg` — народ, класс, специализация, предыстория, характеристики, навыки, владения, заклинания, способности, экипировка и (опционально) инвентарь расходуемых предметов, проверенные по каталогам `data/rpg/*`.

Слои не смешиваются: народ/класс не задают характер; `rpg` не содержит полей `life`, `life` не содержит полей `rpg`. В панели героя `rpg` выводится отдельным блоком «RPG-профиль» после блока личности (`RpgProfileFormatter`, `docs/RPG_UI_PROFILE.md`). Бой (`BattleManager`) и `CharacterDecisionService` используют `rpg` в срезах боевой адаптации: активные (Воин: `ability_second_wind`, `ability_action_surge`; Поддержка: `ability_mending_prayer`; Страж: `ability_lay_on_hands`), пассивные (`ability_colossus_slayer`, `ability_hearth_ward`, `ability_extra_attack`, `ability_improved_critical` — крит d20 на 19–20, откат `rpg_critical_enabled`) способности и заклинания (`spell_ember_bolt`, `spell_cinder_fan`, `spell_mending_light`, реакция `spell_warding_veil`, «Щит веры» `spell_shield_of_faith`, «Путеводный луч» `spell_guiding_bolt`; ячейки из `progression.json`), преимущество/помеха и состояния (срез 11, этап 26: «Под защитой», «Наведённая цель», помеха испуга), откат через `rpg_abilities_enabled` (способности), `rpg_critical_enabled` (критические удары), `rpg_spells_enabled` (заклинания), `rpg_attack_rolls_enabled` (проверка попадания d20 — срез 10, этап 24; AC = `defense + 10`) и `rpg_conditions_enabled` (состояния — срез 11, этап 26) (`docs/RPG_COMBAT_ADAPTATION.md`), и бонусы надетой экипировки (`docs/RPG_EQUIPMENT.md`); `favored_enemy` вне боя подключён (навыковые проверки — `docs/RPG_SKILL_CHECKS.md`, в бою не действует), источник испуга, спасброски и остальные классы/подклассы — TD-43.

**Единый источник истины по уровню/опыту:** `level` и `xp` остаются полями героя верхнего уровня (как в существующих сохранениях); блок `rpg` их не дублирует. Уровень ограничен 1..20 одинаково в `RpgProfileModel` (`MAX_LEVEL = 20`) и `SaveManager` (для всех героев, в т.ч. без `rpg`). Бонус мастерства и ячейки заклинаний берутся из `progression.json` по уровню (хелпер `RpgProfileModel.proficiency_bonus`). Итоговые характеристики = базовые `rpg.ability_scores` + `ability_bonuses` народа (хелпер `effective_ability_scores`), с ограничением 20.

## 2. Состав `rpg`-блока героя (`data/heroes.json`)

```json
"rpg": {
  "race_id": "race_human",
  "class_id": "class_warrior",
  "subclass_id": "subclass_vanguard",
  "background_id": "background_veteran_guard",
  "ability_scores": {"STR": 15, "DEX": 12, "CON": 14, "INT": 10, "WIS": 13, "CHA": 8},
  "skills": ["skill_athletics", "skill_perception", "skill_survival"],
  "proficiencies": ["armor_light", "armor_medium", "armor_heavy", "shield", "weapons_simple", "weapons_martial"],
  "known_spells": [],
  "abilities": ["ability_second_wind"],
  "equipment": {"weapon": "item_guard_blade", "armor": "item_leather_armor", "trinket": "item_scout_lantern"}
}
```

Стартовый отряд (уровень 1; способности с `min_level > 1` не выданы):

| Герой | Народ | Класс | Специализация | Предыстория | Заклинания | Оружие / броня / безделушка |
|---|---|---|---|---|---|---|
| h001 Рейн | `race_human` | `class_warrior` | `subclass_vanguard` | `background_veteran_guard` | — | `item_guard_blade` / `item_leather_armor` / `item_scout_lantern` |
| h002 Лира | `race_elf` | `class_archer` | `subclass_shadow_master` | `background_veteran_guard` | — | `item_scout_bow` / `item_leather_armor` / `item_scout_lantern` |
| h003 Элвин | `race_elf` | `class_mage` | `null` | `background_library_apprentice` | `spell_ember_bolt`, `spell_warding_veil`, `spell_cinder_fan` | — / `item_leather_armor` / `item_scout_lantern` |
| h004 Мира | `race_human` | `class_support` | `subclass_hearth_keeper` | `background_library_apprentice` | `spell_mending_light`, `spell_warding_veil` | — / `item_leather_armor` / `item_scout_lantern` |
| h005 Бран | `race_dwarf` | `class_guardian` | `null` | `background_veteran_guard` | — | `item_guard_blade` / `item_guard_shield` / `item_scout_lantern` |

## 3. Доменная модель `RpgProfileModel`

`scripts/domain/rpg/rpg_profile_model.gd` (`extends RefCounted`, без UI/файлов/сети):

- `validate(raw, catalogs, hero_level, label := "rpg") -> {ok, error, profile}` — строгая проверка блока по валидированным каталогам и возврат нормализованной копии:
  - только известные поля; обязательны `race_id, class_id, background_id, ability_scores, skills, proficiencies, known_spells, abilities, equipment`; `subclass_id` опционален (`null`/отсутствует → `null`); `inventory` опционален (отсутствует → `[]`; нормализуется в список `{item_id, quantity}`);
  - `race_id`, `class_id`, `background_id` существуют; `subclass_id` существует и принадлежит выбранному классу;
  - `ability_scores` — ровно 6 характеристик `STR..CHA`, целые 3..20 (базовые значения, например стандартный массив 15/14/13/12/10/8);
  - `skills`: 1..10 уникальных существующих навыков; все навыки предыстории обязательны; остальные — из `skill_choices.options` класса, их число ≤ `skill_choices.choose`;
  - `proficiencies`: 1..16 уникальных значений, подмножество `proficiencies` класса;
  - `known_spells`: 0..12 уникальных заклинаний из `spell_ids` класса;
  - `abilities`: 0..8 уникальных способностей класса или выбранной специализации с `min_level ≤ hero_level`;
  - `equipment`: слоты `weapon/armor/trinket`; `null` опускается; предмет существует; `weapon` — только `item_type=weapon`, `armor` — `armor` или `shield`, `trinket` — любой предмет; боевые бонусы экипировки (оружие → урон, броня/щит → защита) применяются в бою через `RpgEquipmentService` (`docs/RPG_EQUIPMENT.md`), сам профиль при этом не меняется (во время боя; по завершении боя израсходованные расходники списываются из `inventory` в `GameSession.apply_battle_result` — `docs/RPG_INVENTORY_CONSUMABLES.md`);
  - `inventory`: 0..8 уникальных расходуемых предметов (`item_type=potion`, тег `consumable`, непустой `heal_dice`), `quantity` целое 1..99; применяются в бою как расходники (`docs/RPG_INVENTORY_CONSUMABLES.md`); во время боя профиль в сессии не меняется, по завершении боя израсходованное списывается из `inventory` в `GameSession.apply_battle_result(victory, rules, consumable_usage)`;
  - `hero_level` — целое 1..20 (`MAX_LEVEL`).
- `effective_ability_scores(profile, catalogs) -> Dictionary` — базовые значения + расовые бонусы, итог ограничен 20.
- `ability_modifier(score) -> int` — `floor((score - 10) / 2)`.
- `proficiency_bonus(level, catalogs) -> int` — из `progression.levels` (0, если уровень вне каталога).

`last_error` содержит последнюю диагностику; при ошибке `profile` пуст. Предусловие: `catalogs` — результат `RpgCatalogLoader.load_all()` (дубли ID и посторонние форматы не поддерживаются). Классовые выборы навыков проверяются как «≤ `choose`» (выбор может быть неполным); расовые `skill_choice`/`skill_proficiency` автоматически в `skills` не добавляются — это ограничение среза до этапа прогрессии/создания персонажа.

## 4. Интеграция с `HeroContentLoader`

`scripts/infrastructure/hero_content_loader.gd`:
- загружает RPG-каталоги через `RpgCatalogLoader.load_all()` (лениво, один раз); при ошибке каталогов герой с `rpg` отклоняется с понятной ошибкой, герой без `rpg` (legacy-формат) продолжает загружаться;
- `rpg` необязателен: если ключ отсутствует/`null`, герой возвращается без `rpg` (обратная совместимость);
- если `rpg` присутствует — валидируется `RpgProfileModel` на уровне 1 (стартовые герои) и сохраняется нормализованным; `life` валидируется отдельно, как раньше;
- при недоступных/повреждённых RPG-каталогах герои с `rpg` отклоняются (`load_starting_party` → ошибка; `GameSession` использует встроенный fallback-отряд без `life`/`rpg`) — это осознанная строгая деградация, т.к. каталоги входят в поставку; герои без `rpg` (legacy-формат) загружаются и без каталогов; ошибка каталогов не кэшируется навсегда (повторная попытка при следующем вызове).

## 5. Сохранения: `schema_version` v2

- `SaveMigrations.LATEST_SCHEMA_VERSION = 2`; цепочка `0→1→2`:
  - v0/legacy без `schema_version` → v1 → v2;
  - v1 → v2: структурных изменений нет, `hero.rpg` не выдумывается (остаётся отсутствующим);
  - v2 — текущая; future/неизвестные версии (например 3) → `LOAD_UNSUPPORTED_VERSION` с архивированием, без автоподгрузки backup;
  - невалидные типы `schema_version` → `LOAD_INVALID_STRUCTURE`.
- `SaveManager`:
  - новые сохранения пишутся со `schema_version=2`;
  - при валидации героя `rpg` (если присутствует) проверяется `RpgProfileModel` с `hero.level`; невалидный `rpg` отклоняет сохранение/загрузку (повреждённый сейв архивируется, backup не подменяет молча);
  - `rpg: null` нормализуется в отсутствие блока; отсутствие `rpg` валидно (legacy);
  - каталоги RPG загружаются лениво; если `rpg` есть, а каталоги недоступны — ошибка загрузки (без молчаливой потери), legacy-герои без `rpg` грузятся;
  - roundtrip сохраняет `rpg` без смешения с `life`.
- `GameSession.load_or_create()`: контент героев загружается один раз на цикл загрузки (общий кэш `life`/`rpg`, ошибка не кэшируется между загрузками/при смене загрузчика); для legacy-героя без `rpg` (или с пустым `{}`) восстанавливает авторский профиль из `data/heroes.json` по `id`, валидируя его через `RpgProfileModel` на уровне героя (невалидный/недоступный контент пропускается с предупреждением, как для `life`); уже имеющийся непустой `rpg` не перезаписывается; неизвестные `id` остаются без `rpg`; ошибка контента не ломает загрузку. Встроенный fallback-отряд при отказе контента создаётся без `life`/`rpg` (аварийный режим).

## 6. Проверки

- `tests/test_rpg_profile_model.gd` — 421 проверка: валидные профили, нормализация/копирование, эффективные характеристики (включая cap 20) и хелперы, уровневые требования и способности подклассов, все группы негативных кейсов (поля, ссылки, характеристики/INF/NAN, навыки, владения, заклинания/лимит, способности, экипировка, инвентарь расходуемых предметов, уровень/bool/null/string, отсутствие каталогов).
- `tests/test_rpg_persistence.gd` — 229 проверок: roundtrip `SaveManager` с `rpg` (включая `inventory` с нормализацией количества в int), отклонение невалидного `rpg` (save/load + архивирование), legacy v0/v1 без `rpg`, v2-сейв без `inventory` (нормализуется в `[]`, без бэкфилла — см. §7), `rpg: null` на диске, future schema 3, лимит уровня 20, недоступные RPG-каталоги (герой без `rpg` грузится/сохраняется, с `rpg` — ошибка), миграция `GameSession` (восстановление из контента, сохранение существующего `rpg`, неизвестный герой, новая игра и перезагрузка, пропуск миграции при недоступных каталогах), списание расходников в `apply_battle_result` (`consumables_spent`, уменьшение/удаление записей, overspend, поражение, reload, некорректный usage и вызов без третьего аргумента) пополнение расходников (победа на этаже, кратном 3 — `consumables_granted`, идемпотентность, пропуски, недоступные каталоги, форматтер) и покупка лечебных расходников за золото (`buy_item`: стек/новый стек, trim id, полная валидация инвентаря, отказы `invalid_quantity`/`not_enough_gold`/`quantity_limit`/`inventory_full`/`item_not_purchasable`/`total_cost_limit`/`catalogs_unavailable`, roundtrip сохранения; `docs/RPG_INVENTORY_CONSUMABLES.md`).
- `tests/test_hero_content_loader.gd` — 140 проверок (добавлены `rpg`-блоки всех 5 героев, стартовый инвентарь у всех 5 героев, негативные `rpg`-кейсы, недоступные RPG-каталоги и legacy-герой без `rpg`).
- Обновлены `test_save_migrations.gd` (46) и `test_save_metadata.gd` (107) под `schema_version` v2/3.
- Полный прогон на момент этапа 2 (23 набора): **2767 passed, 0 failed**, все exit 0; актуальные счётчики — в `docs/DEVELOPMENT_WORKFLOW.md`; headless-сцена (обычная и 800x450) — exit 0.

## 7. Ограничения и следующие шаги

- UI-блок «RPG-профиль» выполнен (TD-41): народ/класс/специализация/предыстория, уровень/опыт/бонус мастерства, эффективные характеристики, навыки, владения, заклинания, способности, экипировка с бонусами выводятся в панели героя отдельным блоком после `life`-блока (`RpgProfileFormatter` — `docs/RPG_UI_PROFILE.md`); `life`-панель не менялась. Нет UI выбора/смены экипировки и создания персонажа — TD-44.
- `BattleManager`/`CharacterDecisionService` используют `rpg` в срезах активных (Воин — 2 способности; Поддержка — «Молитва восстановления»; Страж — «Возложение рук»; Маг — «Магическое восстановление» — адаптация rest-способности в бою) и пассивных («Добивающий удар», «Тепло очага», «Дополнительная атака», «Точный расчёт») способностей, критических ударов d20, проверки попадания d20, преимущества/помехи и состояний («Щит веры» → «Под защитой», «Путеводный луч» → «Наведённая цель») и заклинаний из `known_spells` (`docs/RPG_COMBAT_ADAPTATION.md`), в первом срезе экипировки (бонусы оружия/брони/щита к урону/защите — `docs/RPG_EQUIPMENT.md`) и в расходниках из `inventory` (`docs/RPG_INVENTORY_CONSUMABLES.md`; израсходованное списывается из `inventory` в `GameSession.apply_battle_result` по завершении боя, а при победе на этаже, кратном 3, герой без лечебных расходников получает 1 «Настой восстановления» — `consumables_granted`); источник испуга, остальные заклинания/классы/подклассы и спасброски от состояний/способностей — TD-43 (проверка попадания d20 — этап 24; преимущество/помеха и состояния — этап 26; спасброски заклинаний — этап 27, срез 12; `favored_enemy` вне боя подключён — `docs/RPG_SKILL_CHECKS.md`); UI экипировки, выбор произвольного получателя передачи в UI, расход вне боя и прочий инвентарь — TD-44 (покупка, продажа, передача и выдача лечебных расходников реализованы — срезы 9–10, `docs/RPG_INVENTORY_CONSUMABLES.md`); прогрессия XP/уровней реализована в этапе 3 (`docs/HERO_PROGRESSION.md`); эффекты экипировки — этап 5, мир/гильдия — этап 6 (TD-40).
- `ability_scores` хранятся как базовые значения; итоговые считаются через `effective_ability_scores` (бонусы народов из `races.json`).
- Старые v2-сейвы (до появления `hero.rpg.inventory`) не бэкфиллятся: при загрузке валидация нормализует отсутствующее `inventory` в `[]`, и после сохранения на диск профиль содержит пустой инвентарь; стартовый «Настой восстановления» из `data/heroes.json` получают только новые игры (осознанное ограничение среза, см. `docs/RPG_INVENTORY_CONSUMABLES.md`).
