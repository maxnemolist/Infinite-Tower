# RPG Content Slice — D&D-inspired каталоги `data/rpg/*`

**Статус:** этап 1 плана `docs/DND_CONTENT_AUDIT.md` §9 (контентный фундамент) реализован.
**Дата:** 2026-12-31.
**Связанные документы:** `docs/DND_CONTENT_AUDIT.md`, `docs/DND_RPG_INTEGRATION.md`, `docs/RPG_PROFILE_INTEGRATION.md` (этап 2), `docs/ROADMAP.md`, `docs/ARCHITECTURE.md`, `docs/DEVELOPMENT_LOG.md`.

## 1. Назначение

Минимальный вертикальный срез D&D-inspired RPG-слоя: собственные каталоги `data/rpg/*.json` с проверяемой схемой, `manifest.json` с источниками, sha256 каталогов и sha256 исходных модулей, офлайн-конвертер `tools/dnd_convert.py` и валидируемый загрузчик `scripts/infrastructure/rpg/rpg_catalog_loader.gd`.

Границы:
- **Нет runtime-зависимости от DND_Master_AI.** Игра читает только `res://data/rpg/*`; конвертер запускается офлайн разработчиком и в runtime/export не входит.
- **RPG-слой отделён от Character Life.** `life` (`data/heroes.json`) не меняется; каталоги описывают народ, класс, специализацию, предысторию, характеристики, навыки, способности, заклинания, предметы, монстров, состояния и прогрессию.
- **Полуавтоматический бой не заменяется.** Каталоги подключены к сохранениям и прогрессии (этапы 2–3), к срезам боевых способностей (активные: Воин, Поддержка, Страж; пассивные: Лучник/Мастер тени, Поддержка/Хранитель очага, Лучник/Страж, Воин/Авангард; критические удары d20, проверка попадания d20, преимущество/помеха и состояния (срез 11: «Щит веры» → «Под защитой», «Путеводный луч» → «Наведённая цель», помеха испуга), заклинания Мага/Поддержки, включая реакцию `spell_warding_veil`, и «Магическое восстановление» Мага — `docs/RPG_COMBAT_ADAPTATION.md`) к бонусам экипировки (`docs/RPG_EQUIPMENT.md`) и расходникам из `hero.rpg.inventory` (`docs/RPG_INVENTORY_CONSUMABLES.md`); `favored_enemy` подключён вне боя (навыковые проверки разведки, `docs/RPG_SKILL_CHECKS.md`); источник испуга, спасброски от состояний/способностей и остальные классы/подклассы не подключены (TD-43).
- **Происхождение и оригинальность.** ID, описания и состав среза — оригинальные для INFINITE TOWER; часть названий способностей/состояний — адаптированные русские термины из разрешённого владельцем источника (D&D-inspired); длинные защищённые тексты источника не копируются.
- **Механики и адаптации.** Механики, которые читаются из источника напрямую (хит-дайс, спасброски, карта навыков, параметры заклинаний/предметов/монстров, таблицы прогрессии, бонусы народов, эффекты и уровни способностей), извлекаются конвертером и сверяются `_assert`-ами. Осознанные упрощения среза помечены полем `adaptation` в данных и перечислены в §4.

## 2. Состав среза (`data/rpg/`)

| Файл | Кол-во | Содержимое |
|---|---:|---|
| `manifest.json` | — | `schema_version`, `content_version`, `generated_by`, `sources` (DND_Master_AI: коммит, права владельца, `file_sha256` исходных модулей; RealmAI: MIT-атрибуция), `catalogs` (файл, schema_version, entry_count, sha256) |
| `abilities.json` | 6 | `STR/DEX/CON/INT/WIS/CHA`, русские названия/сокращения |
| `skills.json` | 6 | Атлетика (STR), Внимательность (WIS), Магия (INT), Убеждение (CHA), Скрытность (DEX), Выживание (WIS) |
| `races.json` | 3 | Люди, Эльфы, Дворфы: бонусы характеристик, размер, скорость, особенности с эффектами, языки |
| `classes.json` | 5 | Воин, Лучник, Маг, Поддержка, Страж: hit die, 2 спасброска, выбор навыков, владения, способности, заклинания, способность колдовства |
| `subclasses.json` | 3 | Авангард (Воин), Хранитель очага (Поддержка), Мастер тени (Лучник) |
| `backgrounds.json` | 2 | Ветеран стражи, Ученик библиотеки: 2 навыка + черта-описание |
| `class_abilities.json` | 10 | 7 классовых (8 назначений между 5 классами; `ability_extra_attack` общая для Лучника и Стража) + 3 подклассовых; у каждой записи `min_level`, у адаптированных — `adaptation` |
| `spells.json` | 6 | Уголёк (атака), Мерцающая завеса (защита), Тёплый свет (лечение), Веер искр (область/спасбросок), Щит веры (состояние «Под защитой», этап 26), Путеводный луч (урон + «Наведённая цель», этап 26) |
| `items.json` | 6 | Клинок стража, Лук разведчика, Кожаный доспех, Настой восстановления, Походный фонарь, Щит стража |
| `monsters.json` | 3 | Пещерный зверь, Теневой охотник, Страж руин: HP/AC, характеристики, атаки, сопротивления |
| `conditions.json` | 4 | Замедление (`movement`), Под защитой (`defense_bonus` +2), Испуг (`attack_disadvantage` — помеха на броски атаки), Наведённая цель (`attack_advantage` — преимущество атакующих по цели, этап 26): простые эффекты; `adaptation` у упрощённых |
| `progression.json` | 1–20 ур. | XP-пороги 0/300/…/355000 (20 уровней), бонус мастерства 2…6, ASI на 4/8/12/16/19, ячейки заклинаний Мага и Поддержки по уровням 1–9; этап 25 — таблица расширена с 1–5 до полной 1–20 (XP-пороги, PB и ячейки — из источника DND_Master_AI; ASI-уровни 4/8/12/16/19 — правило среза) |

Общие правила данных:
- `schema_version: 1`, `catalog`, `entries` у каталогов; у `progression` — `max_level` и `levels`.
- ID стабильные, `snake_case`, с префиксом типа и непустым суффиксом: `race_`, `class_`, `subclass_`, `background_`, `skill_`, `spell_`, `item_`, `monster_`, `condition_`, `ability_` (классовые способности), `trait_` (особенности внутри народа). Характеристики — коды `STR..CHA`.
- Ссылки только по ID; вложенных дубликатов нет.
- Эффекты — ограниченный whitelist типов (`heal`, `damage_bonus`, `defense_bonus`, `attack_bonus`, `attack_advantage`, `attack_disadvantage`, `extra_attack`, `movement`, `critical_range`, `heal_bonus`, `action_grant`, `resource_grant`, `skill_bonus`, `skill_proficiency`, `skill_choice`, `save_advantage`, `damage_resistance`, `sense`, `expertise_conditional`, `condition_apply`, `spell_grant`, `spellcasting`) с валидацией полей, диапазонов, допустимых ключевых слов и ссылок:
  - `damage_resistance` → тип урона из `DAMAGE_TYPES`; `save_advantage` → `charmed/frightened/poison/spell/magic`; `sense` → `darkvision/blindsight/tremorsense/truesight`; `expertise_conditional` → `stonework`;
  - `action_grant` → `extra_action/extra_bonus_action/extra_reaction`; `resource_grant` → `spell_slot`; `skill_choice` → `any` или существующий `skill_*`; `critical_range` → 15..20;
  - кубики: 1..20 кубиков, грани 4/6/8/10/12/20, модификатор ±1..99;
  - `skill_bonus`/`skill_proficiency` → существующий навык; `condition_apply` → существующее состояние; `spell_grant` → существующее заклинание; `spellcasting` → характеристика.

## 3. Валидируемый загрузчик

`scripts/infrastructure/rpg/rpg_catalog_loader.gd` (`extends RefCounted`):

```gdscript
const RpgCatalogLoader = preload("res://scripts/infrastructure/rpg/rpg_catalog_loader.gd")
var loader := RpgCatalogLoader.new()
var catalogs: Dictionary = loader.load_all()  # по умолчанию res://data/rpg
if catalogs.is_empty():
    push_error(loader.last_error)
else:
    var races: Array = catalogs["races"]
    var progression: Dictionary = catalogs["progression"]
```

`load_all(base_dir)`:
1. Читает и валидирует `manifest.json`: schema_version, content_version, generated_by, источники (`name/repository/rights`, опционально `commit`, `license`, `file_sha256`), обязательное наличие источника `DND_Master_AI` и MIT-атрибуции (RealmAI), полный набор из 12 каталогов без дублей, имена файлов, schema_version, entry_count (1..128), sha256.
2. Читает каждый файл, проверяет sha256, `schema_version`/`catalog`, лимит записей (≤128), отсутствие неизвестных полей.
3. Двухпроходная проверка ссылок: сначала собираются ID всех каталогов и классы-заклинатели, затем валидируются записи. Это позволяет `condition_apply` внутри состояний и `spell_grant` внутри заклинаний ссылаться на другие записи; неизвестная ссылка всегда ошибка.
4. Валидирует записи каждого каталога: типы, диапазоны, enum-значения, форматы кубиков, уникальность и префиксы ID, непустые строки, `adaptation` (если задано), `min_level` способностей (1..20 и не больше `progression.max_level`).
5. Согласованность: `spell_ids` ↔ `spellcasting_ability` (оба задаются вместе); `progression` — уровни подряд 1..`max_level`, XP строго возрастает с 0 на 1 уровне, бонус мастерства не убывает, ASI только на уровнях 4/8/12/16/19, ячейки только для классов-заклинателей (пустой объект ячеек допустим, например для будущих полукастеров).
6. Диапазоны типов атак включают `melee/ranged/reach`. Нормализует целые числа в `int` и возвращает словарь: `manifest` + 12 каталогов (`progression` — `{"max_level": int, "levels": Array}`). При любой ошибке возвращает `{}` и пишет диагностику в `last_error` (с путём/ID/полем).

## 4. Адаптации среза (явные упрощения)

Механики, извлечённые и проверенные по источнику: бонусы/размер/скорость и эффекты особенностей Эльфов/Дворфов, хит-дайс и спасброски классов, допустимость выбранных навыков и характеристика колдовства, эффекты и `min_level` способностей, поля заклинаний (уровень, школа, время, радиус, компоненты, концентрация, урон/лечение, спасбросок, область), параметры предметов, стат-блоки монстров, таблицы прогрессии и ячейки.

| Место | В источнике | В срезе | Пометка в данных |
|---|---|---|---|
| Люди: «Разносторонность» | только +1 ко всем характеристикам | +1 навык на выбор | `races.json` → `adaptation` |
| Второе дыхание | число применений = бонус мастерства, лечение 1d10 + уровень воина | 2 применения, лечение 1d10 | `class_abilities.json` → `adaptation` |
| Колдовство Лучника/Стража | Рейнджер/Паладин получают колдовство на 2 уровне | в срезе не подключено (`spell_ids` пуст, ячеек нет) | `classes.json` → `adaptation` |
| Заклятый враг | преимущество на Выживание/Интеллект по врагу | +2 к навыку Выживание | `adaptation` |
| Молитва восстановления | Divine Domain — выбор домена | лечение 1d4 (2 применения) | `adaptation` |
| Возложение рук | запас лечения 5 × уровень | 1d8 за применение | `adaptation` |
| Тепло очага | +2 + уровень заклинания к лечению | фиксированный +2 | `adaptation` |
| Добивающий удар | 1d8 раз за ход по раненой цели | уточнение «раз за раунд» | `adaptation` |
| Испуг | помеха на броски атаки (ConditionType.FRIGHTENED в CONDITIONS_IMPOSING_ATTACK_DISADVANTAGE) | помеха на броски атаки (2d20, худший результат); запрет приближаться к источнику страха и штрафы к проверкам не моделируются (до этапа 26 было −2 к броскам — история) | `conditions.json` → `adaptation` |
| Наведённая цель | преимущество на следующую атаку по цели (ConditionType.HELPED в CONDITIONS_GRANTING_ADVANTAGE_AGAINST) | преимущество (2d20, лучший результат); расходуется после первого броска атаки по цели; без ограничения по раундам (`duration_rounds: 0` — до расхода или конца боя) | `conditions.json` → `adaptation` |
| Щит веры | бонусное действие, цель-союзник в пределах 60 футов, концентрация, 10 раундов, +2 к защите | действие, цель — сам заклинатель (действие); концентрация не моделируется; +2 к защите 10 раундов (`condition_shielded`); в конвертере — `source_casting_time: bonus_action` и ассерт | `models`/`docs/RPG_COMBAT_ADAPTATION.md` (в `spells.json` поля `adaptation` нет — ограничение схемы каталога) |
| Путеводный луч | атака заклинанием 4d6 radiant, следующая атака по цели с преимуществом | проверка попадания заклинаний не моделируется (как у «Уголька»); урон = база атаки + 4d6; по выжившей цели — `condition_helped` | `docs/RPG_COMBAT_ADAPTATION.md` |
| Веер искр (спасбросок) | DEX-спасбросок, при успехе — половина урона | `saving_throw: DEX` уже был в данных источника (поле не использовалось до этапа 27); спасбросок DEX против `save_dc` = 8 + PB + модификатор кастера; успех — `maxi(1, damage/2)`, без автоуспеха на 1/20; модификатор врага — характеристика из `monsters.json` по имени | `docs/RPG_COMBAT_ADAPTATION.md` |
| Выбор навыков классов | полные списки источника | только 6 навыков среза, число выборов уменьшено | `classes.json` → `adaptation` |

## 5. Офлайн-конвертер

`tools/dnd_convert.py` (Python 3.12, запускается вручную с окружением, где установлен pydantic; в runtime/export не входит):

```powershell
# <python> — интерпретатор с зависимостями DND_Master_AI, <DND_Master_AI> — путь к его копии
python tools/dnd_convert.py --source <DND_Master_AI>

# проверка, что data/rpg/*.json соответствуют конвертеру (детерминированность и отсутствие лишних файлов)
python tools/dnd_convert.py --source <DND_Master_AI> --check
```

Конвертер:
- импортирует Python-модули DND_Master_AI (`engine.character.*`, `engine.spells`, `engine.inventory`, `engine.npc_library`, `engine.conditions`) без записи `__pycache__` в источник и проверяет (`_assert`), что извлечённые механики совпадают с ожидаемыми;
- применяет оригинальную адаптацию INFINITE TOWER (ID, русские названия/описания, состав среза, пометки `adaptation`);
- пишет детерминированный UTF-8 JSON (без временных меток) и `manifest.json` с sha256 каждого файла, закреплённым коммитом источника (`1e53c8145c3c1e5c41677facbf25a8d0b0feada3`), sha256 использованных исходных файлов и атрибуцией RealmAI (MIT, Copyright (c) 2026 CocoLng);
- `--check` ничего не пишет и возвращает код 1, если файлы устарели или в каталоге есть лишние `*.json`.

## 6. Что осталось (следующие этапы)

1. ~~**RPG-профиль героя (этап 2):**~~ выполнено — `hero.rpg` в `data/heroes.json`, `RpgProfileModel`, `schema_version=2` + миграция v1→v2, legacy-восстановление, roundtrip-тесты (`docs/RPG_PROFILE_INTEGRATION.md`). `life` не смешивается с `rpg`.
2. ~~**Прогрессия (этап 3):**~~ выполнено — `RpgProgressionService`, XP за победы, уровни/способности по `min_level`, ячейки, сохранение и UI (`docs/HERO_PROGRESSION.md`).
3. **Боевая адаптация (этап 4):** частично — срезы активных способностей (Воин: `ability_second_wind`/`ability_action_surge`; Поддержка: `ability_mending_prayer`; Страж: `ability_lay_on_hands`; Маг: `ability_arcane_recovery` — адаптация rest-способности в бою), пассивных (`ability_colossus_slayer`, `ability_hearth_ward`, `ability_extra_attack`), критических ударов d20 (`ability_improved_critical`, порог 19–20, урон ×2, откат `rpg_critical_enabled`) заклинаний (`ember_bolt`, `cinder_fan`, `mending_light`, реакция `warding_veil`; ячейки из `progression.json`, откат `rpg_spells_enabled`) проверки попадания d20 (этап 24: откат `rpg_attack_rolls_enabled`, AC = `defense + 10`, натуральные 1/20), преимущества/помехи (2 d20, взаимное гашение) и состояний (этап 26, срез 11: откат `rpg_conditions_enabled`, «Щит веры»/«Под защитой», «Путеводный луч»/«Наведённая цель», помеха испуга; состояния допустимы только в каталоге `conditions`) и спасбросков заклинаний (этап 27, срез 12: откат `rpg_saving_throws_enabled`, спасбросок DEX у «Веера искр», успех — половина урона; характеристики монстров из `monsters.json` используются по имени врага); откат `rpg_abilities_enabled`, `docs/RPG_COMBAT_ADAPTATION.md`; `favored_enemy` подключён вне боя (навыковые проверки разведки, `docs/RPG_SKILL_CHECKS.md`); источник испуга, спасброски от состояний/способностей и остальные заклинания/классы остаются (TD-43).
4. **Предметы и экипировка (этап 5):** частично — боевые бонусы `hero.rpg.equipment` (оружие → урон, броня/щит → защита) в `BattleManager`, откат `rpg_equipment_enabled` (`docs/RPG_EQUIPMENT.md`); инвентарь `hero.rpg.inventory`, расходники в бою (`item_restoration_draught` 2d4+2, бонусное действие с этапа 18 — не расходует действие героя, откат `rpg_consumables_enabled`) списание израсходованного из инвентаря по завершении боя и пополнение расходников (победа на этаже, кратном 3, герою без лечебных расходников — 1 настой) (`docs/RPG_INVENTORY_CONSUMABLES.md`), покупка лечебных расходников за золото (`GameSession.buy_item`, кнопка «Купить настой»/клавиша B, цена `value_gp`), продажа (`sell_item`, половина цены, кнопка «Продать настой»/клавиша V), передача между героями (`transfer_item`, кнопка «Передать настой»/клавиша N — следующему герою по кругу) и выдача без оплаты (`grant_item`, API без UI); расход вне боя, списание при сохранении посреди боя, UI выбора экипировки/инвентаря, выбор произвольного получателя передачи и свойства оружия — TD-44.
5. **Мир и гильдия (этап 6).** Расширение каталогов (18 навыков, 31 класс, 68 заклинаний, 29 архетипов и т.д.) — по мере появления механик, без раздувания среза.

## 7. Проверки

- `tests/test_rpg_catalog_loader.gd` — загрузка реальных каталогов, состав/значения/типы (включая `min_level` и `adaptation`), manifest/атрибуция/`file_sha256`, перекрёстные ссылки, отсутствие локальных путей/runtime-зависимости, негативные manifest- и catalog-кейсы, позитивные фикстуры (`condition_apply` в состояниях, `spell_grant` в заклинаниях, пустые ячейки кастера, `reach`); изолированный `user://rpg_catalog_tests`, очистка после прогона.
- Полный прогон на момент этапа 5 (2026-12-31): 28 наборов — **3483 passed, 0 failed**, все exit 0 (`test_rpg_catalog_loader.gd` — 613; этап 2 добавил `test_rpg_profile_model.gd` 319 и `test_rpg_persistence.gd` 84, `test_hero_content_loader.gd` 135; этап 3 — `test_rpg_progression_service.gd` 345, `test_progression_persistence.gd` 118, `test_progression_ui.gd` 24; этап 4 — `test_rpg_combat.gd` 126, `test_battle_rules_loader.gd` 64; этап 5 — `test_rpg_equipment.gd` 70, `test_game_flow.gd` 121; после TD-41, боевых срезов, инвентаря/расходников, persistent-расхода, критических ударов и заклинаний (включая реакцию `spell_warding_veil`) — `test_rpg_combat.gd` 654, `test_rpg_progression_service.gd` 438, `test_progression_persistence.gd` 130, `test_rpg_profile_model.gd` 421, `test_rpg_profile_formatter.gd` 98, `test_battle_rules_loader.gd` 85, `test_rpg_persistence.gd` 229, `test_hero_content_loader.gd` 140, `test_game_flow.gd` 173, `test_progression_ui.gd` 33, `test_rpg_skill_check_service.gd` 95, `test_game_session.gd` 182, `test_presentation_formatters.gd` 101). Актуальные счётчики (30 наборов, **5274 passed**, после этапа 27 с аудитом: `test_rpg_catalog_loader.gd` 785, `test_rpg_progression_service.gd` 464, `test_rpg_combat.gd` 792, `test_battle_rules_loader.gd` 103, `test_presentation_formatters.gd` 142, `test_progression_persistence.gd` 142, `test_rpg_profile_model.gd` 423, `test_rpg_profile_formatter.gd` 99, `test_rpg_skill_check_service.gd` 96, `test_game_flow.gd` 205) — в `docs/DEVELOPMENT_WORKFLOW.md`.
- `--headless --path . --quit-after 10` и `--resolution 800x450` — exit 0.
- `tools/dnd_convert.py --check` — «catalogs up to date (13 files)», exit 0.
