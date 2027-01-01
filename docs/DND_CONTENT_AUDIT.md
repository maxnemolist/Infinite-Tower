# DND_CONTENT_AUDIT — аудит DND_Master_AI и подготовка интеграции

**Дата:** 2026-12-31  
**Проект-приёмник:** INFINITE TOWER: Summoner's Path (`maxnemolist/Infinite-Tower`, ветка `feature/character-autonomy-foundation`, HEAD `6a4cc91`).  
**Источник:** `maxnemolist/DND_Master_AI`, публичный репозиторий, ветка `main`, HEAD `1e53c8145c3c1e5c41677facbf25a8d0b0feada3` (12.12.2026).  
**Локальная копия для runtime-БД:** `D:\project\DND_Master_AI_github2` (без `.git`; использована только для чтения SQLite; изменения не вносились).  
**Статус:** аудит завершён; на 2026-12-31 выполнены этапы 1 (контентный срез `data/rpg/*`, `manifest.json`, офлайн-конвертер `tools/dnd_convert.py`, загрузчик `scripts/infrastructure/rpg/rpg_catalog_loader.gd`, тесты — `docs/RPG_CONTENT_SLICE.md`), 2 (RPG-профиль героя `hero.rpg`, `RpgProfileModel`, загрузчик/сохранения `schema_version=2` + миграция — `docs/RPG_PROFILE_INTEGRATION.md`) и 3 (прогрессия: XP за победы, уровни/способности/ячейки по `progression.json`, `RpgProgressionService` в `GameSession` — `docs/HERO_PROGRESSION.md`) плана §9; этап 4 (боевая адаптация) выполнен частично срезами активных (Воин: `ability_second_wind`, `ability_action_surge`; Поддержка: `ability_mending_prayer`; Страж: `ability_lay_on_hands`) и пассивных (`ability_colossus_slayer`, `ability_hearth_ward`, `ability_extra_attack`) способностей в `RpgCombatService`/`CharacterDecisionService`/`BattleManager`, откат через `rpg_abilities_enabled` — `docs/RPG_COMBAT_ADAPTATION.md`); этап 5 (экипировка) выполнен частично: боевые бонусы `hero.rpg.equipment` (оружие → урон, броня/щит → защита в `BattleManager`, откат через `rpg_equipment_enabled` — `docs/RPG_EQUIPMENT.md`) и инвентарь/расходники в бою (`hero.rpg.inventory`, `item_restoration_draught`, откат через `rpg_consumables_enabled` — `docs/RPG_INVENTORY_CONSUMABLES.md`); UI-блок «RPG-профиль» в панели героя (TD-41) выполнен — `docs/RPG_UI_PROFILE.md`. DND_Master_AI не является runtime-зависимостью.  
**Решение владельца (2026-12-31):** владелец подтвердил, что `DND_Master_AI` — его репозиторий и его контент. Контент `DND_Master_AI` разрешён к использованию, импорту и адаптации в INFINITE TOWER без лицензионных ограничений и без отдельного согласования. Разделы 2–11 обновлены с учётом этого решения; фактические сведения о структуре и источниках сохранены для прозрачности.

---

## 1. Фактическая структура DND_Master_AI

### 1.1. Репозиторий и окружение

- GitHub: `https://github.com/maxnemolist/DND_Master_AI`, публичный, default branch `main`, последний push `2026-12-12T07:52:52Z`.
- В Git отслеживается **300 файлов**. Каталог `data/`, `*.db`, `backups/`, `logs/`, `.env`, `.venv` исключены `.gitignore` и в GitHub отсутствуют.
- Локальная копия `DND_Master_AI_github2` содержит также runtime-данные (`campaign.db`, `data/realmai.db`, `data/illustrations/`, `data/character_portraits/`, `data/adventures/`, `backups/`). После нормализации переводов строк 22 файла отличаются от GitHub, но все проверенные каталоги (`engine/character/*`, `engine/spells.py`, `engine/conditions.py`, `engine/inventory.py`, `engine/npc_*`, `app/character_builder.py`) совпадают. Каноническим источником кода считается GitHub `main`; локальная копия использована для аудита SQLite и ассетов.
- Язык и стек: Python 3.12, Pydantic v2, SQLite; AI-часть — локальный Ollama и опциональные провайдеры; VK-бот + веб-панель администратора.

### 1.2. Каталоги (GitHub)

| Каталог | Файлов | Назначение |
|---|---:|---|
| `engine/` | 36 | Детерминированное ядро: персонажи, кубики, бой, заклинания, состояния, инвентарь, NPC, проверки навыков |
| `app/` | 28 | Прикладные сервисы: билдер персонажей, отношения, экономика, downtime, квесты, кампании, VK-интеграция |
| `bot/` | 70 | Discord/VK-бот, команды, представления, пайплайн действий |
| `ai/` | 33 | Промпты и клиенты LLM, генерация NPC/мира/сюжета, интерпретатор действий |
| `db/` | 16 | SQLAlchemy-модели, миграции, репозитории SQLite |
| `memory/` | 11 | Память кампании: окно, суммаризация, семантика, guard-правила |
| `world/` | 9 | Локации, NPC, взаимодействия, сюжетные арки, мутации мира |
| `tests/` | 70 | Автотесты Python (в рамках аудита не запускались) |
| `docs/` | 7 | Внутренние отчёты и контракты состояния |
| `scripts/`, `.github/`, `party_adventure/` | 11 | Утилиты, CI, отдельный party-adventure модуль |

Ключевые корневые файлы: `REALMAI_LICENSE` (MIT, CocoLng), `REALMAI_UPSTREAM_README.md`, `README.md`, `ARCHITECTURE.md`, `REALMAI_ARCHITECTURE.md`, `AUDIT_REPORT.md`, `PROJECT_STATE.md`, `TODO.md`, `admin_server.py`, `main.py`.

**Вывод по структуре:** DND_Master_AI — это не набор JSON-справочников, а Python-приложение с захардкоженными каталогами в коде и пользовательскими SQLite-базами. Отдельного «пакета контента» для переноса нет.

---

## 2. Инвентаризация баз и данных

### 2.1. SQLite-базы (только локальная копия, в Git отсутствуют)

| Файл | Размер | Назначение | Фактическое содержимое |
|---|---:|---|---|
| `campaign.db` | 10 051 584 байт | Основная БД VK-бота и персонажей | 46 таблиц; `characters` — 9 записей, `campaign_messages` — 1480, `campaign_memory_fts` — 1545, `messages` — 213, `campaign_world_facts` — 61, `npc_relationships` — 10, `trade_offers` — 27, `processed_vk_events` — 1342, `campaign_quests` — 16, `turn_snapshots` — 15, `level_up_choices` — 2 |
| `data/realmai.db` | 1 114 112 байт | БД кампаний RealmAI | 9 таблиц; `campaigns` — 7, `locations` — 69, `npcs` — 109, `player_characters` — 10, `exchanges` — 82, `summaries` — 47, `story_arcs` — 2 |
| `backups/20261210_202153_campaign.db.db` | 327 680 байт | Резервная копия | В основном пустая схема; `campaign_members` — 3, `first_contact_greetings` — 2, `processed_vk_events` — 8 |

Содержимое этих БД — **пользовательские данные и история кампаний**, а не справочник правил:

- `characters.data` — JSON-листы персонажей (9 записей): Магнус (Гифф/Воин/Мастер боя, 2024), Безымянный персонаж (Табакси/Монах/Воин тени, 2014), Гном Гномыч, Лириэль (Фея/Варвар/Путь великана), Мефисто (Тифлинг/Артефактор), Ева Шабо-Лда (Эльф/Плут/Вор), Покусац, Фенрир (Волколак/Варвар) и др.
- `campaigns` / `locations` / `npcs` — 7 пользовательских кампаний, 69 локаций, 109 NPC (включая авторские «Фестиваль Последней Тыквы», «Пепел и Корона», «Воронец», «Заброшенный рудник Глор»), сообщения, саммари, квесты, отношения.
- В БД есть пользовательские тексты, имена, ID VK/Discord, портреты/сгенерированные материалы. Владелец подтвердил права на контент `DND_Master_AI`, поэтому эти материалы могут использоваться как источник для INFINITE TOWER по его решению; в рамках аудита они не выгружались и не копировались.

### 2.2. JSON-файлы

- В GitHub-репозитории **JSON-каталогов нет**.
- Локально есть только `data/ai_provider.json` (97 байт) — конфигурация выбранного AI-провайдера, не игровой контент.
- `data/` в GitHub не отслеживается (`.gitignore`: `data/`, `*.db`, `backups/`, `.env`).

### 2.3. Ассеты (локально, не в Git)

| Каталог | Файлов | Объём | Содержимое |
|---|---:|---:|---|
| `data/illustrations/` | 3 | 7 054 986 байт | Сгенерированные иллюстрации (имена файлов содержат длинные хеши) |
| `data/character_portraits/` | 6 | 956 160 байт | Пользовательские/загруженные портреты WebP |
| `data/adventures/pumpkin_festival/` | 10 | 31 521 682 байт | Изображения, PDF и карты пользовательского приключения |

Происхождение и права на ассеты подтверждены владельцем в составе его контента `DND_Master_AI`; они могут использоваться в INFINITE TOWER по решению владельца (в рамках аудита не копировались).

### 2.4. Каталоги в Python-коде

#### Расы / народы

- **Где:** `engine/character/enums.py` (`Race`), `engine/character/races.py`, `app/character_builder.py` (`_RACE_SOURCES`, `list_races()`).
- **Формат:** Python `StrEnum` + словари признаков; в API отдаются словарями.
- **Количество:** **118** записей в `Race`.
- **Распределение по источникам (по `SOURCE_GROUPS`):**

| Группа источника | Записей | Примеры |
|---|---:|---|
| `phb` (PHB) | 9 | Human, Elf, Dwarf, Halfling, Half-Orc, Gnome, Tiefling, Dragonborn, Half-Elf |
| `mpmm` (Mordenkainen Presents) | 22 | Aarakocra, Aasimar, Bugbear, Githyanki, Goblin, Goliath, Tabaxi, Triton, Fairy… |
| `theros` | 7 | Aasimar, Goliath, Centaur, Leonin, Minotaur, Satyr, Hobgoblin |
| `spelljammer` | 6 | Giff, Autognome, Astral Elf, Plasmoid, Thri-Kreen, Hadozee |
| `ravnica` | 4 | Vedalken, Simic Hybrid, Loxodon, Minotaur |
| `eberron` | 4 | Kalashtar, Warforged, Changeling, Shifter |
| `criticalrole` | 2 | Verdan, Locathah |
| `dndsu` (прочее с dnd.su) | 73 | Gith, Grung, Kender, Orc, Owlin, Tortle, Yuan-Ti, Hexblood, Dhampir, Kender, Custom Lineage и др. |

(Сумма больше 118, потому что часть рас отнесена к нескольким источникам.)

- **Структура:** `id`, `value`, `name` (RU), `name_en`, `size`, `speed`, `ability_bonuses_table`, `features`, `languages`, поле источников вычисляется функцией.
- **Полнота:** низкая как игровые правила: детальные `RACIAL_FEATURES` есть только у **9 рас / 24 особенностей** (Elf, Dwarf, Halfling, Half-Orc, Gnome, Tiefling, Werewolf, Fairy, Aarakocra); явные бонусы характеристик — только у 7 непустых рас (плюс пустая запись Giff), остальные получают пустые бонусы/базовые Medium/30 ft. Остальные 109+ рас — только имена/размер/скорость/язык и заглушки.
- **Качество:** неоднородное; смесь PHB, сторонних книг, UA/Homebrew, переводов dnd.su; для большинства нет механики; есть дубли концептов (Gith/Githyanki/Githzerai, Hobgoblin/Hobgoblin of the Feywild).
- **Происхождение и лицензия:** PHB/MPMM/Theros/Spelljammer/Ravnica/Eberron/Critical Role — книги WotC/третьих издателей; `dndsu` — по комментариям в коде, каталог с dnd.su (включая Homebrew/UA/Midgard/Planeshift). Подтверждённой лицензии на эти данные в репозитории нет.

#### Классы

- **Где:** `engine/character/enums.py` (`CharacterClass`), `engine/character/classes.py`, `app/character_builder.py` (`_CLASS_SOURCES`, `PHB_CLASSES`, `list_classes()`).
- **Количество:** **31**.
- **Распределение:** 12 PHB (Barbarian, Bard, Cleric, Druid, Fighter, Monk, Paladin, Ranger, Rogue, Sorcerer, Warlock, Wizard); 4 Tasha (Artificer + Warrior/Spellcaster/Expert Sidekick); 1 Critical Role (Blood Hunter); 14 dnd.su (Alchemist, Alternate Barbarian/Fighter/Monk/Rogue, Warlord, Jaeger, Stargazer, Magus, Mystic, The Lingering Soul, Savant, Runekeeper, Shaman).
- **Структура:** `hit_die`, `saving_throws` (2), `skill_choice {choose, options}`, `spellcasting_ability`, `subclasses`, `features[]`, брони/оружие/щиты (флаги), `martial_weapons`.
- **Полнота:** для всех 31 есть hit die, спасброски и выбор навыков; классовые фичи — только у **18 классов (43 фичи)**, у 13 классов (включая большинство Homebrew/Sidekick) — 0. Список навыков у Homebrew/Sidekick — все 18 навыков (заглушка); у PHB-классов корректные короткие списки.
- **Качество:** PHB-классы описаны лучше, Homebrew/сторонние — базовые заглушки; мультиклассирование не поддерживается.

#### Подклассы / специализации

- **Где:** `engine/character/classes.py` (`SUBCLASS_FEATURES`, `_SUBCLASS_ALIASES`, `resolve_subclass_key`).
- **Количество:** **14 записей** у **13 классов**: Champion, Life, Hunter, Draconic, Fiend, Berserker, Giant, Lore, Land, Open Hand, Devotion, Thief, Evoker, Alchemist.
- **Полнота:** механики/фичи описаны только частично (всего несколько фич на подкласс; часть — `subclass_flavor` без эффекта); у остальных классов/подклассов записей нет. Giant (Bigby) и Alchemist (Tasha) — не SRD-контент.

#### Предыстории (backgrounds)

- **Где:** `app/character_builder.py`: `BACKGROUNDS` (8 «own brief definitions») и `PHB_BACKGROUNDS` (13 PHB-вариантов).
- **Формат:** `id`, `name`, `skills`, `feat`, `gold`, для PHB — `tool`.
- **Полнота:** только названия, 2 навыка, название фичи, золото/инструмент; механики фич нет. 13 PHB-предысторий названы по PHB; 8 собственных — краткие определения, но тоже не структурированные правила.
- **Качество:** достаточно для билдера/листа, недостаточно для полноценной RPG-механики.

#### Характеристики

- **Где:** `engine/character/enums.py` (`Ability`), `abilities.py`, `app/character_builder.py` (`ABILITIES`, `POINT_BUY_COST`).
- **Состав:** 6 характеристик: STR, DEX, CON, INT, WIS, CHA; модификатор `(score - 10) // 2`; стандартный массив `15/14/13/12/10/8`; point buy 27 очков (8→0 … 15→9); бросок `4d6` с отбрасыванием меньшего; расовые бонусы.
- **Полнота:** высокая для базовой математики; конкретные расовые бонусы — только у части рас (см. выше).

#### Навыки

- **Где:** `engine/character/enums.py` (`Skill`, `SKILL_ABILITY`), `app/character_builder.py` (`SKILL_NAME_RU`, `SKILL_BY_RU`), `engine/skill_check.py`.
- **Количество:** 18 навыков, каждый привязан к характеристике; русские названия; 17 групп ключевых слов + 1 квалифицированная группа + 2 составных паттерна для вывода навыка из текста; DC-тиры `(5, 8, 10, 12, 15, 18)`.
- **Полнота:** высокая для перечня и проверок; proficiency/expertise рассчитываются формулами; социальные/исследовательские DC — ориентировочные.

#### Владения (proficiencies), языки, инструменты

- **Где:** `classes.py` (спасброски, выборы навыков, флаги брони/оружия/щита), `app/character_builder.py` (`_RACE_LANGUAGES`, `_HEAVY_CLASSES`, `_MEDIUM_CLASSES`, `_MARTIAL_CLASSES`, `_SHIELD_CLASSES`, `tool` в предысториях, `PHB_WEAPONS`, `ARMORS`).
- **Состав:** 31 пара спасбросков; 13 языков; флаги владения бронёй/оружием/щитом; названия инструментов строками; отдельного структурированного справочника инструментов/наборов нет.
- **Полнота:** средняя/частичная; владения не связаны с полным списком предметов и не все проверяются в бою.

#### Черты (feats)

- **Факт:** отдельного каталога черт **нет**. Поиск по `app/character_builder.py`, `engine/character/*` не выявил `FEATS`/таблицы черт.
- Есть только строковые названия фоновых фич в `feats` листа, ASI-уровни (`{4, 8, 12, 16, 19}`, у Fighter/Rogue дополнительные) и ограниченные классовые/расовые особенности.
- **Вывод:** для полноценной D&D-inspired системы черты нужно проектировать самостоятельно.

#### Заклинания

- **Где:** `engine/spells.py` (`SPELL_CATALOG`), `app/character_builder.py` (`builder_catalog()["spells"]`).
- **Количество:** **68** заклинаний; по уровням: 0 — 15, 1 — 24, 2 — 14, 3 — 10, 4 — 2, 5 — 1, 6 — 2; 7–9 уровней нет. Школы: 8 (Evocation 29, Necromancy 9, Abjuration 7, Conjuration 7, Enchantment 7, Divination 5, Transmutation 3, Illusion 1).
- **Структура:** `name`, `level`, `school`, `casting_time`, `spell_range`, `components`, `duration_rounds`, `concentration`, `description`, `damage_dice`, `damage_type`, `healing_dice`, `saving_throw`, `requires_attack_roll`, `condition_applied`, `higher_level_dice`, `area_radius_ft`, `ritual`, `material_component`, `material_consumed`.
- **Качество/полнота:** компактные описания (часто 1 строка на английском), механика покрыта полями; **нет списков заклинаний по классам** — билдер разрешает любому кастеру выбирать из общего каталога (ограничение); часть эффектов не автоматизирована; 68 из сотен — малая выборка.
- **Происхождение:** комментарий в коде: «Spell catalog (~20 SRD 5e spells)» (фактически 68); названия и часть описаний совпадают с SRD/5e-терминами. Тексты краткие, часть сформулирована как пересказ; лицензия не приложена.

#### Предметы, оружие, броня

- **Где:** `engine/inventory.py` (`ITEM_CATALOG`, `WEAPON_MASTERY`), `app/character_builder.py` (`PHB_WEAPONS`, `ARMORS`), `engine/starter_gear.py` (`STARTER_KITS`).
- **Количество:**
  - `ITEM_CATALOG` — **28**: 13 оружия, 6 брони, 1 щит, 5 снаряжения, 1 зелье, 2 боеприпаса;
  - `WEAPON_MASTERY` — 13 свойств оружия;
  - `STARTER_KITS` — 6 классов × 2–3 набора;
  - `PHB_WEAPONS` — 35 позиций (таблица билдера);
  - `ARMORS` — 15 позиций (включая «без доспеха» и 2 unarmored-варианта).
- **Структура:** `name`, `item_type`, `weight`, `value_gp`, `rarity`, `description`, `requires_attunement`, `magical`, `stackable`, `quantity`, `heal_dice`, для оружия — `damage_dice`, `damage_type`, `weapon_category`, `properties`, `range_ft`, `mastery`; для брони — `armor_category`, `base_ac`, `dex_cap`, `strength_required`, `stealth_disadvantage`.
- **Полнота:** базовые предметы и оружие/броня — да; магических предметов, артефактов, расходников сверх одного зелья и полного снаряжения приключений нет; описания многих предметов пустые (`description: ''`).

#### Монстры и NPC

- **Где:** `engine/npc_library.py` (`ARCHETYPE_BUILDERS`), `engine/npc_archetypes.py` (`ARCHETYPES`), `engine/npc_stat_block.py`; в runtime-БД — `npcs`.
- **Количество:**
  - **29** процедурных архетипов бойцов: `assassin, bandit, bear, brute, bugbear, captain, commoner, cultist, dragon_wyrmling, generic_boss, ghoul, giant_rat, giant_spider, goblin, guard, harpy, hobgoblin, kobold, mage, ogre, orc, owlbear, shaman, skeleton, soldier, troll, wolf, young_red_dragon, zombie`;
  - **20** нарративных архетипов (`ARCHETYPES`, французские id вроде `juge_qui_negocie`, `pretresse_en_greve`), не боевые стат-блоки;
  - в локальной `data/realmai.db` — 109 NPC из пользовательских кампаний (не каталог).
- **Структура стат-блока:** `tier`, `archetype`, `multiattack_count`, `attacks[]` (`name`, `damage_dice`, `damage_type`, `to_hit_bonus`, range), `hp`/`ac`, `behavior_profile`, `aggression_threshold`, `signature_abilities`, `legendary_actions`, `phase_transitions`; валидаторы ограничивают кубики/бонусы.
- **Полнота:** узкая библиотека под текущий VK-бой; бестиария как отдельного каталога с CR/опытом/лутом нет; монстры в основном SRD-имена (goblin, owlbear, troll и т.п.) с авторскими/упрощёнными характеристиками.

#### Состояния (conditions)

- **Где:** `engine/conditions.py` (`ConditionType`, функции применения/тиков), `engine/combat.py`.
- **Количество:** **33** значения `ConditionType`.
- **Состав:** 17 базовых (Blinded, Charmed, Deafened, Frightened, Grappled, Incapacitated, Invisible, Paralyzed, Petrified, Poisoned, Prone, Restrained, Stunned, Unconscious, Exhaustion, Surprised, Concentrating) + 16 расширений/кастомных (Dodging, Helped, Shield Reaction, Counterspell Ready, Bardic Inspiration, Cutting Words Ready, Sacred Weapon, Frostbitten, Enfeebled, Sapped, Blessed, Baned, Mocked, Shielded, Slowed, Speed Boosted).
- **Полнота:** механики advantage/disadvantage, скорости, incapacitation, концентрации, exhaustion, специальных эффектов; часть завязана на конкретные классы/заклинания.

#### Боевые правила и проверки

- **Где:** `engine/combat.py` (3590 строк), `combat_phases.py`, `combat_trigger.py`, `engine/npc_ai/*`, `engine/skill_check.py`, `engine/dice.py`, `engine/validators.py`.
- **Реализовано (по коду и `docs/GAMEPLAY_MECHANICS_AUDIT.md`):** инициатива и порядок ходов, surprise, экономика действий, атаки/урон/криты, преимущество/помеха, спасброски, концентрация, death saves, AC/HP, часть заклинаний, часть классовых ресурсов, weapon mastery, NPC AI (minion/elite/boss/legendary/phases), проверки навыков с DC-тирами и 6-уровневым исходом, d20-кубики.
- **Ограничения (подтверждены документацией проекта):** краткий/длинный отдых не завершён, hit dice/часть ресурсов/истощение не персистятся полностью, реакции и opportunity attacks не полный движок, покрытие заклинаний и классовых фич частичное, мультиклассирование не поддерживается, часть заклинаний/эффектов — заглушки.
- **Качество:** сильная тестовая база (66 тестовых файлов; в сообщении последнего коммита заявлено 967 тестов, 0 ошибок — **самостоятельно в аудите не перепроверялось**), но это Python-движок под пошаговый VK-бой, а не под полуавтоматический бой INFINITE TOWER.

#### Таблицы развития и прочие справочники

- `engine/character/progression.py`: 20 XP-порогов (уровень 2 — 300, …, 20 — 355 000), 20 значений proficiency bonus (2…6), формула HP по hit die и CON; ASI-уровни `{4,8,12,16,19}` (+ Fighter 6/14, Rogue 10) упоминаются в источнике, но таблицы ASI в `progression.py` нет — в конвертере это правило среза, закреплённое ассертом.
- `engine/spells.py`: 3 таблицы ячеек заклинаний на 20 уровней (полный кастер, полукастер, Warlock).
- `app/character_builder.py`: 9 мировоззрений (alignments), 4 метода генерации характеристик, маппинг 13 языков, 8 собственных предысторий, 13 PHB-предысторий.
- `engine/npc_archetypes.py`: 20 нарративных архетипов; `engine/atmospheres.py`, `engine/arc_recipes.py`, `engine/objective_matchers.py` — сюжетные/нарративные таблицы.

---

## 3. Происхождение данных и решение владельца

### 3.1. Факты и решение владельца

1. **`REALMAI_LICENSE`** — MIT License, `Copyright (c) 2026 CocoLng`. Это лицензия upstream-проекта **RealmAI Engine** (`REALMAI_UPSTREAM_README.md` ведёт на `CocoLng/RealmAI-Engine`). GitHub API определяет лицензию репозитория как MIT по этому файлу.
2. **Решение владельца (2026-12-31):** владелец подтвердил, что `DND_Master_AI` — его репозиторий и его контент. Весь контент `DND_Master_AI` (каталоги, код, данные, БД и ассеты) разрешён к использованию, импорту, преобразованию и адаптации в INFINITE TOWER **без лицензионных ограничений и без дополнительного согласования**.
3. **Upstream RealmAI:** при копировании исходного кода upstream-части сохраняется MIT-уведомление (`REALMAI_LICENSE`); это техническая гигиена и не блокирует использование контента.
4. **`campaign.db`, `data/realmai.db`, `backups/`, ассеты, `.env`** — локальные данные, в Git отсутствуют; владелец подтвердил права на контент, они доступны как источник по его решению. `.env` в аудите не читался.
5. **Каталоги рас/классов/заклинаний/предметов** находятся в Python-коде, а не в отдельном датасете. В репозитории нет файлов OGL/SRD/CC; исторические метки источников (PHB, MPMM, Tasha, dnd.su и т.п.) сохранены ниже для прозрачности и **не являются запретом** на использование по решению владельца.

### 3.2. Происхождение и статус использования

| Категория | Где | Происхождение (подтверждено кодом/комментариями) | Статус использования в INFINITE TOWER |
|---|---|---|---|
| Код upstream RealmAI | `engine/`, `ai/`, `memory/`, часть `bot/` | CocoLng/RealmAI, MIT | Разрешён владельцем; при копировании кода сохранять MIT-уведомление |
| Собственные файлы и модификации DND_Master_AI | `app/character_builder.py`, VK-адаптер, `main.py`, `engine/character/*`, `docs/*`, тесты | maxnemolist / производные | Разрешены владельцем без ограничений |
| Формулы и таблицы правил | `abilities.py`, `dice.py`, `progression.py`, `conditions.py`, `skill_check.py`, `spells.py` | Комментарии: «SRD 5e formula/table» | Разрешены владельцем; использовать и адаптировать |
| PHB-помеченные данные | 9 рас PHB, 12 классов PHB, 13 предысторий, 35 оружий, подклассы | Метки `SOURCE_GROUPS`/комментарии: PHB | Разрешены владельцем; использовать и адаптировать |
| Данные из сторонних книг | 22 MPMM, 7 Theros, 6 Spelljammer, 4 Ravnica, 4 Eberron, 2 Critical Role, Tasha-классы | Метки источников в `SOURCE_GROUPS` | Разрешены владельцем; использовать и адаптировать |
| dnd.su каталог | 73 расы, 14 классов и др. | Комментарии: «Extended catalog from dnd.su» (UA, Midgard, Planeshift, Homebrew) | Разрешён владельцем; использовать и адаптировать |
| Пользовательские БД | `campaign.db`, `data/realmai.db`, `backups/` | Кампании, персонажи, NPC, сообщения | Разрешены владельцем; использовать по его решению |
| Ассеты | `data/illustrations`, `character_portraits`, `adventures` | Сгенерированные/загруженные/пользовательские | Разрешены владельцем; использовать по его решению |
| AI-промпты/тексты | `ai/prompts/*` | Авторские/upstream | Разрешены владельцем; LLM не обязателен для работы игры |

### 3.3. Практический вывод

- **Можно** использовать `Race`/`CharacterClass`/`SUBCLASS_FEATURES`/`SPELL_CATALOG`/`ITEM_CATALOG`/`npc_library`, базы, ассеты и другие наработки `DND_Master_AI` в INFINITE TOWER по решению владельца — лицензионные запреты и ожидание согласования сняты.
- `DND_Master_AI` не становится runtime-зависимостью: данные переносятся/конвертируются в собственные каталоги `data/rpg/*` и GDScript-модули; конвертеры выполняются офлайн.
- Для прозрачности рекомендуется (не как запрет) вести `data/rpg/manifest.json` с перечнем источников и версий контента; при копировании upstream-кода RealmAI сохранять MIT-уведомление.

---

## 4. Карта соответствия с INFINITE TOWER

### 4.1. Текущие модели INFINITE TOWER

| Компонент | Фактическое состояние |
|---|---|
| `HeroContentLoader` | Загружает `data/heroes.json` (`schema_version=1`): `id, name, class, rarity, hp, attack, defense` + обязательный блок `life` + опциональный блок `rpg` (валидируется `RpgProfileModel` по `data/rpg/*`); нормализует `level=1, max_hp=hp, alive=true, xp=0`; fallback-отряд в коде при ошибке |
| `CharacterLifeModel` | `life`: `personality` (9 traits, 7 values, bio, strengths, weaknesses, preferences), `state` (7 шкал 0..100), `goals` (до 5), `memories` (до 20), `relationships` (до 8, 6 измерений); строгая валидация |
| `CharacterLifeService` | Детерминированные события (`battle_victory/defeat`, `commander_praise/unfair`, `rest`, `shared_training`), память, отношения, `adjust_trait` |
| `CharacterDecisionService` | Детерминированный выбор цели в бою по чертам, состоянию, раненым союзникам, приказу, негативной памяти и связи; возвращает причину/оценки |
| `BattleManager` | Полуавтоматический бой по тикам (`turn_interval`), копия отряда, `hp/attack/defense`, разброс урона, события, правила из `data/battle_rules.json`; без AC, d20, навыков, заклинаний, классов (исторический снимок на момент аудита; актуальное состояние — §12: способности, крит d20, заклинания, проверка попадания d20, экипировка и расходники подключены) |
| `GameSession` | Загрузка/создание профиля, сохранение, применение результата боя, события личности, уведомления |
| `SaveManager` | `version=1`, `schema_version=2`, метаданные (`profile_id, revision, base_revision, client_id, operation_id, updated_at`), строгая валидация героев, `life` и опционального `rpg`, backup/rollback, миграции `0→1→2` (legacy v1 без `rpg` валиден) |
| `data/heroes.json` | 5 героев: id/name/class/rarity/hp/attack/defense + `life` (индивидуальные профили) + `rpg` (народ/класс/специализация/предыстория/характеристики/навыки/владения/заклинания/способности/экипировка) |
| `data/battle_rules.json` | Тик, лимиты, разбросы, параметры и имена врагов, награда |
| `scripts/core/game.gd`, `scripts/input/input_adapter.gd` | UI-контроллер, команды кнопок, журнал с причинами решений |

### 4.2. Карта соответствия

| DND_Master_AI | INFINITE TOWER | Решение |
|---|---|---|
| `Race` (118) + `RACIAL_FEATURES` | Нет RPG-профиля; `class` — просто строка «Воин/Лучник/…» | **Использовать данные DND_Master_AI:** можно взять 118 рас и особенности, адаптировав под мир; для среза достаточно 3–5 народов |
| `CharacterClass` (31) + `CLASS_FEATURES` | 5 текущих архетипов: Воин, Лучник, Маг, Поддержка, Страж | **Использовать 31 класс/5 архетипов** из DND_Master_AI и адаптировать под текущий отряд |
| `SUBCLASS_FEATURES` (14) | Нет | **Использовать 14 записей DND_Master_AI** и развивать по 1+ специализации на класс |
| `BACKGROUNDS`/`PHB_BACKGROUNDS` | Нет | **Использовать 8+13 предысторий DND_Master_AI** и адаптировать под мир |
| 6 характеристик + модификатор + standard array/point buy | Нет; бой использует `hp/attack/defense` | **Взять концепцию** (своя реализация в GDScript); хранить в `rpg.ability_scores`; боевые поля пока сохранить для совместимости |
| 18 навыков + `SKILL_ABILITY` + DC-тиры | Нет | **Взять концепцию**; для среза — 6 ключевых навыков; добавить проверки для исследования/социалки позже |
| Владения/языки/инструменты | Нет | **Спроектировать проще:** владение оружием/бронёй/навыками как теги; языки — строки/теги |
| Feats (нет каталога) | Нет | **Спроектировать черты** как часть прогрессии/целей; при появлении каталога в DND_Master_AI использовать его |
| 68 заклинаний | Нет | **Использовать 68 заклинаний DND_Master_AI** и адаптировать под движок; для среза можно взять 4–6 |
| 28 предметов / 35 оружий / 15 броней | Нет | **Использовать каталоги DND_Master_AI** (28 предметов, 35 оружий, 15 броней) и расширять |
| 29 NPC-архетипов + стат-блоки | Враги процедурные из `battle_rules.json` (3 имени) | **Использовать 29 архетипов DND_Master_AI**; для среза — 3 монстра на основе «Пещерный зверь», «Теневой охотник», «Страж руин» |
| 33 состояния | Нет | **Использовать 33 состояния DND_Master_AI** и адаптировать под полуавтоматический бой |
| `engine/combat.py` (d20, ходы, AC, save, concentration) | Тиковый полуавтоматический бой | **Использовать правила и код DND_Master_AI как основу:** адаптировать концепции (AC, d20-проверки, состояния) как надстройку, сохранив текущий бой |
| `progression.py` (XP, proficiency, HP) | Есть только `level/xp` в профиле, без прогрессии | **Использовать таблицы прогрессии DND_Master_AI** и адаптировать под data-driven `data/rpg/progression.json` |
| `app/relationships.py` (score −100..100, disposition, reputation) | Мощная `CharacterLifeModel.relationships` (6 измерений, направленные) | **Не дублировать:** модель INFINITE TOWER богаче; идею band-лейблов/репутации можно добавить в UI |
| `app/quest_progress.py` (4 типа целей) | `life.goals` (только хранение/валидация) | **Использовать идею измеримых целей** (defeat/collect/arrive/talk) для TD-31, реализовать на GDScript/событиях |
| `app/downtime.py` (база, тренировки) | Нет | **Использовать идею** для TD-32: занятия, тренировки, отдых, журнал событий |
| `memory/*`, `ai/*`, `npc_ai/*` | Детерминированные правила, без LLM | **Использовать идеи и код DND_Master_AI**; LLM-слой не обязателен для offline-работы |
| `db/*` и SQLite-схемы | JSON + `SaveManager` | **Использовать схемы/данные DND_Master_AI как источник**; в runtime INFINITE TOWER — собственные JSON-каталоги и версионируемые сохранения |

### 4.3. Разделение RPG Identity и Character Life

```
hero = {
  id, name, class (legacy display), rarity, hp, max_hp, attack, defense, level, alive, xp,
  life: { personality, state, goals, memories, relationships },   # уже есть
  rpg: {                                                         # предлагается
    race_id, class_id, subclass_id, background_id,
    ability_scores: { STR, DEX, CON, INT, WIS, CHA },
    skills: [skill_id], proficiencies: [tag_id], known_spells: [spell_id],
    abilities: [ability_id], equipment: { ... }, resources: { ... }
  }
}
```

- **RPG Identity** отвечает на вопросы «кто герой по происхождению/обучению и что он умеет»; **Character Life** — «каков он как личность, что чувствует, чего хочет, что помнит и с кем связан».
- Раса/класс **не задают** характер и ценности: `life` остаётся независимым и загружается из `heroes.json`/сохраняется отдельно.
- Взаимодействие идёт через `DecisionContext`: `CharacterDecisionService` в будущем получает класс, доступные способности/заклинания, AC/HP и ресурсы, но оценивает их через черты/состояние/цели/отношения/память.
- Бой не мутирует ни `life`, ни `rpg` постоянного профиля: бой работает с копией, а результат применяет `GameSession`.

---

## 5. Возможности повторного использования

### Можно использовать практически без изменений (структуры, данные и код по решению владельца)

- Идея **детерминированного ядра** и разделения «правила считает код, текст — отдельно».
- **Модель способностей/навыков**: 6 характеристик, модификатор, proficiency bonus, связь 18 навыков с характеристиками.
- **Структура DC-проверок** и 6-уровневый результат (критический провал … критический успех) для исследования/социалки.
- **Классы как наборы тегов**: hit die, спасброски, владения, доступ к навыкам/заклинаниям.
- **Структура предметов**: тип, вес, цена, редкость, свойства оружия/брони, mastery-подобные теги.
- **Структура стат-блока NPC**: tier, attacks, behavior profile, signature abilities, phases/legendary — как ориентир для будущих монстров.
- **Идеи и код `relationships.py` (band-лейблы, репутация), `quest_progress.py` (измеримые цели), `downtime.py` (база/тренировки)** — для TD-31/TD-32; можно использовать и адаптировать.
- **Каталоги, ассеты, БД и промпты DND_Master_AI** — разрешены владельцем к прямому использованию и преобразованию.

### Требует преобразования

- Python-каталоги → JSON-каталоги `data/rpg/*` со строгой схемой (см. раздел 7); названия/описания можно брать из DND_Master_AI и при необходимости адаптировать.
- Классовые/расовые особенности → `Feature`/`Effect`-структуры с ограниченным whitelist эффектов; только те, что реально поддержит полуавтоматический бой.
- Заклинания/состояния → действия и эффекты `BattleManager`/`CharacterDecisionService`, без полного d20-движка.
- Прогрессия → таблицы и правила DND_Master_AI в `data/rpg/progression.json` + тесты.
- Боевые проверки → отдельный доменный сервис проверок (d20/преимущество) для исследования и способностей, но не замена текущего боя.

### Что нужно спроектировать и адаптировать в INFINITE TOWER

- Народы, культуры, классы, специализации, предыстории, способности, заклинания, предметы, монстры, состояния, мир, фракции и локации — на основе контента DND_Master_AI и решений владельца.
- RPG-профиль героя, его сериализацию, миграции и отображение в UI.
- Связь RPG-профиля с `CharacterDecisionService` и `BattleManager` без поломки текущего боя.
- Прогрессию (XP/уровни/способности) и баланс.
- Реестр источников/версий контента (`manifest.json`) для прозрачности.

### Что придётся расширить в существующих моделях

- `data/heroes.json` и `HeroContentLoader` — блок `rpg` + ссылки на каталоги.
- `SaveManager` — валидация `rpg`, версия схемы/миграция (рекомендуется `schema_version=2` с явной миграцией legacy v1).
- `CharacterDecisionService` — учёт класса/способностей/ресурсов через `DecisionContext`.
- `BattleManager` — опциональные AC/способности/состояния, но с сохранением текущих полей и поведения по умолчанию.
- `GameSession` — начисление XP/прогресс, события RPG-профиля.
- `game.gd` — отображение класса/расы/способностей и отдельного блока личности; не смешивать.

### Механики D&D, которые не подходят текущему игровому процессу

- Полный пошаговый d20-бой с сеткой, 6-секундными раундами, opportunity attacks и полным reaction-движком — заменять полуавтоматический бой без отдельного решения владельца не нужно.
- Мультиклассирование, полные таблицы ячеек 1–20, все 118 рас и 31 класс — избыточно для первого вертикального среза.
- Постоянная смерть/death saves как необратимая потеря — не вводится без отдельного решения владельца.
- Обязательный LLM-нарратор/облако — противоречит offline-first.
- Контент DND_Master_AI (включая заклинания, классы, расы и описания) разрешён владельцем к использованию и адаптации.

---

## 6. Архитектурные риски

| Риск | Влияние | Митигация |
|---|---|---|
| Лицензионные претензии третьих лиц | Низкое: владелец подтвердил права на контент DND_Master_AI | Использовать контент по решению владельца; сохранять MIT-уведомление upstream RealmAI; вести `manifest.json` источников для прозрачности |
| Происхождение SRD-части | Низкое: владелец подтвердил права | Использовать данные DND_Master_AI; при желании — фиксировать источник в манифесте |
| Смешение RPG-профиля и `life` | Среднее: характер начнёт зависеть от класса | Отдельные вложенные объекты `life` и `rpg`, отдельные валидаторы; связь только через `DecisionContext` |
| Поломка сохранений | Высокое | Аддитивные поля, `schema_version`, миграции, legacy-тесты |
| Поломка текущего боя | Высокое | Не заменять `BattleManager` целиком; опциональные поля и отдельные этапы; регрессионные тесты |
| Дублирование правил (JSON + код + UI) | Среднее | Один источник — каталоги; формулы — в доменных сервисах; UI только отображает |
| Раздувание каталогов | Среднее | Минимальный вертикальный срез; расширение по мере механик |
| Несоответствие D&D-правил и полуавтоматического темпа | Среднее | Адаптировать только нужные концепции; не тащить весь движок |
| Python → GDScript | Среднее | Не портировать код 1:1; писать идиоматичный GDScript с тестами |
| Runtime-зависимость от DND_Master_AI | Среднее | Данные переносятся в автономные JSON-каталоги INFINITE TOWER; конвертеры — офлайн-инструменты, не runtime |
| Персональные данные в БД/ассетах | Низкое/среднее | Контент разрешён владельцем к использованию; не публиковать личные данные в открытом репозитории без необходимости |
| Производительность загрузки больших каталогов | Низкое/среднее | Ленивая загрузка по требованию, кэш, валидация при импорте/тестах |

---

## 7. Предлагаемая структура контента

### 7.1. Каталоги

Вести каталоги в `data/rpg/` (можно использовать `data/rpg/` как замену предварительной `data/dnd/` из интеграционного дизайна; структура и данные DND_Master_AI могут быть источником для конвертации):

```text
data/
  heroes.json                 # существующий: 5 героев + life + новый rpg
  battle_rules.json           # существующий
  rpg/
    manifest.json             # версии каталогов, источники/происхождение, список файлов
    abilities.json            # 6 характеристик: id, name_ru, short, description (own)
    skills.json               # навыки: id, name_ru, ability_id, description
    races.json                # народы: 3–5 на старте
    classes.json              # классы: 5 архетипов под текущий отряд
    subclasses.json           # 1–2 специализации на класс
    backgrounds.json          # 2–3 предыстории
    feats.json                # позже; срез может обойтись без него
    spells.json               # 4–6 оригинальных заклинаний
    items.json                # оружие/броня/расходники/снаряжение
    monsters.json             # 3 монстра для среза
    conditions.json           # 3–5 состояний
    progression.json          # уровни, proficiency, ASI, слоты (own)
  world/                      # позже: regions/factions/cultures/locations/lore
```

### 7.2. Общая схема JSON

```json
{
  "schema_version": 1,
  "catalog": "races",
  "entries": [
    {
      "id": "race_human",
      "name": "Люди",
      "description": "Оригинальное описание народа...",
      "size": "medium",
      "speed": 30,
      "traits": [
        {"id": "trait_adaptability", "name": "Приспособляемость", "description": "...", "effects": [{"type": "skill_choice", "value": 1}]}
      ],
      "ability_bonuses": {"STR": 1, "DEX": 1},
      "languages": ["common"],
      "tags": ["civilized"]
    }
  ]
}
```

Правила:

- **ID:** стабильные `snake_case` с префиксом типа (`race_`, `class_`, `subclass_`, `background_`, `skill_`, `spell_`, `item_`, `monster_`, `condition_`, `ability_`, `goal_`, `memory_`); никогда не переиспользовать ID для другого смысла; отображаемые имена — отдельно и могут локализоваться.
- **Общие поля:** `id`, `name`, `description` (текст можно брать из DND_Master_AI и адаптировать), `tags`, опционально `source` (в манифесте).
- **Ссылки:** только по ID (`class_id`, `race_id`, `spell_ids`, `skill_ids`, `condition_ids`), без вложенных дубликатов.
- **Эффекты:** ограниченный whitelist типов (`skill_bonus`, `damage_bonus`, `heal`, `condition_apply`, `action_grant`, `resource_grant`, `choice` и т.п.), валидируемые загрузчиком; механика в доменных сервисах, не в JSON-строках.
- **Версионирование:** `schema_version` у каждого каталога + `manifest.json` с `content_version`, перечнем файлов и лицензий; при несовместимом изменении — новая версия + миграция/конвертер, старые ID не удалять без плана.
- **Локализация:** `name`/`description` можно вынести в `name_key`/`description_key` при появлении языков; на старте — русский текст в данных, UI не хардкодит списки.

### 7.3. Загрузчики и валидаторы

- `scripts/infrastructure/rpg/rpg_catalog_loader.gd` — читает `data/rpg/manifest.json` и каталоги, проверяет `schema_version`, типы, диапазоны, уникальность ID, допустимые теги эффектов, кросс-ссылки (класс → навыки/заклинания/предметы; подкласс → класс; герой → существующие ID), лимиты размеров; возвращает типизированные словари/ошибки с путём и ID записи.
- `scripts/domain/rpg/...` — доменные модели/валидаторы (например, `RpgProfileModel`), без файловой системы/UI.
- `HeroContentLoader` расширяется загрузкой `rpg`-блока героя и проверкой ссылок через каталог.
- `SaveManager` валидирует `rpg` как отдельный блок, не смешивая с `life`; `rpg` может отсутствовать у legacy-героев (тогда `null`/дефолт и явная миграция при первом назначении).
- **Конвертеры** — офлайн-скрипты в `tools/` (Python/Godot), которые переносят данные DND_Master_AI в JSON `data/rpg/` и не входят в runtime. Конвертер записывает `manifest` с источником и версией; лицензионных ограничений на контент DND_Master_AI по решению владельца нет.
- **Тесты:** валидные/невалидные фикстуры каталогов; уникальность ID; битые ссылки; лимиты; сериализация/загрузка; проверка, что `--headless` не обращается к внешним репозиториям/БД DND_Master_AI; smoke-тест героя с `rpg + life`.

### 7.4. Изменения сохранений

- Рекомендуется ввести `rpg` как отдельный вложенный объект героя и поднять `schema_version` до 2 с явной миграцией:
  - v1 без `rpg` → загружается, `rpg` отсутствует/`null` (герой остаётся играбельным в текущем бою);
  - v2 с `rpg` → валидируется по каталогу/доменной схеме; при отсутствии каталога — ошибка загрузки с архивом, без молчаливой потери;
  - `life` не меняет формат (совместим).
- `SaveManager` уже поддерживает метаданные и legacy v1; для v2 понадобится функция миграции и тесты roundtrip/повреждённых файлов.

---

## 8. Минимальный вертикальный срез

Цель — проверить связку «RPG Identity + Character Life + сохранение + бой», не создавая большой каталог.

### 8.1. Состав среза

| Каталог | Минимум | Примеры (рабочие названия, оригинальные) |
|---|---|---|
| Народы (`races.json`) | 3 | Люди, Эльфы, Дворфы — по 1–2 оригинальных особенности, без привязки к характеру |
| Классы (`classes.json`) | 5 (под текущих героев) | Воин, Лучник, Маг, Поддержка, Страж — hit die, 2 владения, 1–2 способности |
| Специализации (`subclasses.json`) | 2–3 | например, «Авангард» (Воин), «Хранитель очага» (Поддержка), «Мастер тени» (Лучник) — по 1 способности |
| Предыстории (`backgrounds.json`) | 2 | «Ветеран стражи», «Ученик библиотеки» — 2 навыка + 1 черта-описание |
| Характеристики (`abilities.json`) | 6 | STR/DEX/CON/INT/WIS/CHA + русские названия |
| Навыки (`skills.json`) | 6 из 18 | Атлетика, Внимательность, Магия, Убеждение, Скрытность, Выживание |
| Способности классов | 8–10 | по 1–2 на класс, с ограниченным эффектом (урон/защита/лечение/поддержка) |
| Заклинания (`spells.json`) | 4 | атакующее, защитное, лечебное, контроль/область — оригинальные названия и эффекты |
| Предметы (`items.json`) | 6 | клинок, лук, кожаный доспех, настой восстановления, фонарь, щит |
| Монстры (`monsters.json`) | 3 | «Пещерный зверь», «Теневой охотник», «Страж руин» — собственные стат-блоки |
| Состояния (`conditions.json`) | 3 | «Замедление», «Под защитой», «Испуг» — простые эффекты |
| Прогрессия (`progression.json`) | 1–20 уровни (этап 25; в исходном срезе было 1–5) | XP-пороги, proficiency bonus, ASI-уровни 4/8/12/16/19, слоты для 2 кастеров (уровни ячеек 1–9) — собственные значения |

### 8.2. Законченный пример героя (Рейн, h001)

**RPG Identity (предложение):**

```json
"rpg": {
  "race_id": "race_human",
  "class_id": "class_warrior",
  "subclass_id": "subclass_vanguard",
  "background_id": "background_veteran_guard",
  "size": "medium",
  "speed": 30,
  "ability_scores": {"STR": 15, "DEX": 12, "CON": 14, "INT": 10, "WIS": 11, "CHA": 8},
  "level": 1,
  "xp": 0,
  "proficiency_bonus": 2,
  "skills": ["skill_athletics", "skill_perception"],
  "proficiencies": ["armor_light", "armor_medium", "weapons_martial", "shield"],
  "known_spells": [],
  "abilities": ["ability_rally", "ability_guardian_strike"],
  "equipment": {"weapon": "item_guard_blade", "armor": "item_leather_armor", "trinket": "item_scout_lantern"}
}
```

- Класс «Воин» даёт владение оружием/бронёй и способности «Собранность» (короткий отдых/лимит) и «Натиск» (доп. атака/бонус к урону — конкретика на этапе боевой интеграции).
- Народ «Люди» даёт, например, +1 к STR и +1 к DEX или выбор навыка — **не задаёт** характер.
- Предыстория «Ветеран стражи» даёт навыки «Атлетика»/«Внимательность» и тег социального происхождения.

**Character Life (уже существует в `data/heroes.json` для h001):**

```json
"life": {
  "personality": {
    "traits": {"courage": 82, "caution": 35, "pride": 58, "patience": 45, "curiosity": 40, "empathy": 55, "discipline": 68, "ambition": 60, "independence": 50},
    "values": {"loyalty": 78, "justice": 65, "duty": 72, "freedom": 40, "glory": 60, "security": 45, "mutual_aid": 60},
    "bio": "Потомственный мечник, выросший на окраине королевства...",
    "strengths": ["Стойкость в бою", "Верность товарищам"],
    "weaknesses": ["Недооценивает осторожность", "Тяжело переживает поражения"],
    "preferences": ["Фронтовой бой", "Честная дуэль"]
  },
  "state": {"mood": 62, "stress": 18, "fatigue": 15, "confidence": 68, "satisfaction": 58, "trust_in_commander": 60, "motivation": 70}
}
```

**Как слои взаимодействуют:**

- Высокая `courage` и низкая `caution` склоняют Рейна к рискованным целям, но высокая `discipline` и `duty` удерживают от безрассудства; `CharacterDecisionService` использует черты/состояние/раненых союзников и приказ командира.
- Класс даёт **набор доступных действий**, но выбор между «добить слабого» и «защитить раненого союзника» зависит от `life` (эмпатия, связь с союзником, память о поражении).
- Гибель/поражение не меняет класс или расу, но меняет `state` и `memories`; победа добавляет опыт в `rpg.xp` (этап 3) и воспоминание о победе.
- Раса «Люди» и класс «Воин» совместимы с любым характером: другой Воин-человек может иметь низкую courage и высокую caution.

---

## 9. План поэтапной реализации

| Этап | Содержание | Сложность | Зависимости | Критерии приёмки |
|---|---|---|---|---|
| 0. Аудит | `docs/DND_CONTENT_AUDIT.md`, обновление ROADMAP/DEVELOPMENT_LOG, без изменений кода | S | — | Документ согласован; код и сохранения не тронуты; тесты не требуются |
| 1. Контентный фундамент | `data/rpg/*` минимальные каталоги, `manifest.json`, JSON-схемы, загрузчик, валидатор, тесты | M | 0 | Все каталоги валидны; негативные тесты; нет внешних зависимостей; лицензии зафиксированы |
| 2. RPG-профиль героя | блок `rpg` в `heroes.json`, `RpgProfileModel`, интеграция в `HeroContentLoader`, `SaveManager` (schema v2 + миграция v1), тесты roundtrip/legacy | M | 1 | Старые сейвы грузятся; новый профиль сохраняется/валидируется; нет смешения с `life` |
| 3. Прогрессия | `progression.json`, XP/уровни/proficiency, начисление XP в `GameSession`, тесты | M | 2 | Уровни и награды воспроизводимы; legacy не ломается |
| 4. Боевая адаптация | способности/заклинания/состояния/AC в `BattleManager` и `CharacterDecisionService`, сначала 1 класс + 2 способности | L | 2, 3 | Все старые тесты боя зелёные; новые детерминированные тесты; откат через правила |
| 5. Предметы и экипировка | `items.json`, impact на AC/урон, инвентарь, сохранение экипировки | M/L | 2, 4 | Roundtrip сохранений; тесты AC/урона |
| 6. Мир и гильдия | народы/культуры/фракции/локации, интеграция с TD-31/32/33 | L | 1–5 | Контент валидируется; журнал решений; нет блокировки основного backlog |
| 7. Сборка/платформа | Windows/Android export | M | инструменты | Остаётся заблокированным отсутствием export templates/Android SDK |

**Параллельные приоритеты:** TD-31 (личные цели и инициативы), TD-32 (жизнь гильдии), TD-33 (UI личности и журнала) не откладываются до завершения D&D-интеграции; этапы 1–2 дают для них структуру (`goals` уже есть, `rpg` — дополнительный контекст).

---

## 10. Оценка сложности и зависимостей

| Направление | Объём | Сложность | Ключевые зависимости | Риски |
|---|---|---|---|---|
| Аудит (выполнен) | 1 документ | S | доступ к репозиторию и локальной копии | нет |
| Каталоги + загрузчик/валидатор | 8–10 JSON + 2–3 GDScript-модуля + 1–2 тестовых набора | M | этап 0; контент DND_Master_AI разрешён владельцем | раздувание каталога |
| RPG-профиль и сохранения | 2–3 доменных/инфраструктурных модуля, миграция SaveManager, тесты | M | этап 1, решение по schema v2 | поломка legacy-сейвов |
| Прогрессия | 1 JSON + доменный сервис + тесты | M | этап 2 | баланс, совместимость с `level/xp` |
| Боевая адаптация | изменения `BattleManager`/`CharacterDecisionService`, 2–3 итерации | L | этапы 2–3 | регрессии боя, переусложнение правил |
| Предметы/экипировка | 1 JSON + инвентарь + UI/сохранения | M/L | этапы 2, 4 | дублирование `attack/defense` и предметных бонусов |
| Мир/гильдия | контент + сервисы TD-31/32 | L | этапы 1–5 | расползание объёма, задержка основного backlog |

**Блокеры и решения владельца:**

- Лицензионные ограничения на контент DND_Master_AI сняты владельцем: согласование и лицензия не требуются, можно переходить к этапу 1 (каталоги `data/rpg/*`) и конвертеру.
- Установить/разрешить export templates и Android SDK/JDK для платформенных этапов (сейчас заблокировано).
- Слияние PR #1–#4 и порядок дальнейших веток.

---

## 11. Итоговые выводы

1. **Готового JSON-датасета в DND_Master_AI нет:** каталоги захардкожены в Python; SQLite-базы — пользовательские runtime-данные; перенос требует конвертера в `data/rpg/*`.
2. **Ценность DND_Master_AI — архитектурные идеи, структура правил и контент**, который разрешён владельцем к использованию и адаптации.
3. **Решение владельца:** лицензионные ограничения на контент DND_Master_AI сняты; для upstream-кода RealmAI сохраняется MIT-уведомление. OGL/SRD/CC-файлов в репозитории нет, но это не является запретом на использование по решению владельца.
4. **Для INFINITE TOWER рекомендуется:** использовать контент и наработки DND_Master_AI через `data/rpg/*` каталоги и офлайн-конвертер, минимальный вертикальный срез (3 народа, 5 классов, 6 навыков, 4 заклинания — на этапе 27 уже 6 заклинаний, 4 состояния и спасброски заклинаний, 6 предметов, 3 монстра), отдельный `rpg`-блок героя рядом с `life`, версионируемые сохранения и поэтапная интеграция без замены полуавтоматического боя.

## 12. Статус реализации (2026-12-31)

- **Этап 1 «Контентный фундамент» выполнен:** созданы `data/rpg/manifest.json` и 12 каталогов (abilities, skills, races, classes, subclasses, backgrounds, class_abilities, spells, items, monsters, conditions, progression), офлайн-конвертер `tools/dnd_convert.py` (детерминированный, `--check`, ассерты механик источника, `file_sha256` исходных модулей), загрузчик `scripts/infrastructure/rpg/rpg_catalog_loader.gd` с проверкой manifest/sha256/схем/двухпроходных ссылок/эффектов/`min_level`/ASI, тесты `tests/test_rpg_catalog_loader.gd` (613 проверок; полный прогон 21 набора — 2278 passed, 0 failed). Подробности, состав среза и таблица явных адаптаций: `docs/RPG_CONTENT_SLICE.md`.
- **Уточнения к §8.1 по факту реализации:** владения классов — теги (`proficiencies`, 1–6 тегов на класс), а не «2 владения»; способности — 10 записей (7 классовых на 8 назначений между 5 классами + 3 подклассовых) с `min_level`; значения прогрессии (XP, бонус мастерства, ячейки) извлечены из таблиц источника и сверены конвертером; осознанные упрощения помечены полем `adaptation` в JSON и перечислены в `docs/RPG_CONTENT_SLICE.md` §4.
- **Runtime-зависимости от DND_Master_AI нет:** игра читает только `res://data/rpg/*`; конвертер и исходный репозиторий в runtime/export не входят.
- **Этап 2 «RPG-профиль героя» выполнен:** `rpg`-блок у всех 5 героев `data/heroes.json` (народ/класс/специализация/предыстория/базовые характеристики/навыки/владения/заклинания/способности/экипировка), доменная `scripts/domain/rpg/rpg_profile_model.gd` (строгая валидация по каталогам, `min_level` способностей, эффективные характеристики, модификатор, бонус мастерства), интеграция в `HeroContentLoader` (legacy без `rpg` допустим) и `SaveManager` (`schema_version=2`, миграция `0→1→2`, `rpg` валидируется только при наличии, `null` нормализуется в отсутствие), восстановление `rpg` из контента для legacy-героев в `GameSession` без перезаписи существующего. `life` и `rpg` разделены; `level`/`xp` остаются полями верхнего уровня. Тесты: `test_rpg_profile_model.gd` (319), `test_rpg_persistence.gd` (84), `test_hero_content_loader.gd` (135), обновлены `test_save_migrations.gd` (46) и `test_save_metadata.gd` (107); полный прогон 23 наборов — **2767 passed, 0 failed**. Подробности: `docs/RPG_PROFILE_INTEGRATION.md`.
- **Этап 3 «Прогрессия» выполнен:** `scripts/domain/rpg/rpg_progression_service.gd` (таблицы `progression.json`: XP-пороги/PB/ячейки, `apply_xp` с мультиуровневым прыжком и максимумом 5 (история этапа 3: таблица 1–5; с этапа 25 — 1–20), автоматическое открытие способностей класса/подкласса по `min_level`, сводка прогрессии); `data/battle_rules.json` + `BattleRulesLoader` + `BattleResultService`: `reward_base_xp=60`, `reward_xp_per_floor=15`, `xp_reward` в результате боя (0 при поражении); `GameSession.apply_battle_result` начисляет XP всем героям, отдаёт `xp_events/xp_applied/level_ups`, при недоступных каталогах `xp_skipped` (бой/золото продолжаются; сохранение героев с `rpg` требует доступных каталогов `SaveManager`, герои без `rpg` сохраняются); `get_progression_summary(hero_id)`; карточка героя показывает уровень/опыт, журнал победы — опыт/повышения по каждому уровню/способности/ASI-уведомление, UI обновляется после боя. Схема сейва не менялась (v2). Тесты: `test_rpg_progression_service.gd` (345), `test_progression_persistence.gd` (118), `test_progression_ui.gd` (24), обновлены `test_battle_rules_loader.gd` (52), `test_battle_result_service.gd` (26), `test_game_flow.gd` (119); полный прогон 26 наборов — **3273 passed, 0 failed**. Подробности: `docs/HERO_PROGRESSION.md`.
- **Этап 4 «Боевая адаптация» выполнен частично (срезы активных и пассивных способностей, критических ударов и заклинаний):** `scripts/domain/rpg/rpg_combat_service.gd` (состояние поддерживаемых способностей из `hero.rpg` после валидации `RpgProfileModel`, броски кубиков/лечения), `CharacterDecisionService.choose_rpg_ability` (детерминированный объяснимый выбор: Второе дыхание при HP ≤ 50% → лечение Поддержки/Стража при HP ≤ 50% (`heal_threshold`) → Рывок действия; объяснение с фактическими процентами), `BattleManager.setup(..., catalogs)` и `_process_rpg_ability` (лечение по эффекту `heal` каталога для любой лечащей способности с отменой обычной атаки при `activation: "action"` / дополнительная атака для `ability_action_surge`, списание применений, события `ability_used`, работа с копией отряда), правило `rpg_abilities_enabled` в `battle_rules.json`/`BattleRulesLoader` (откат), форматтер `ability_used`, передача каталогов из `GameSession.get_rpg_catalogs()` в `game.gd`. Подключённые активные способности: Воин (`ability_second_wind` 1d10/2 применения, `ability_action_surge` 1 доп. атака), Поддержка (`ability_mending_prayer` 1d4/2 применения), Страж (`ability_lay_on_hands` 1d8/1 применение). Пассивные способности в бою: `ability_colossus_slayer` (+1d8 по уже раненой цели раз за ход), `ability_hearth_ward` (+2 к лечению своих способностей), `ability_extra_attack` (+1 обычная атака за ход) через `RpgCombatService.passive_state`/`passive_amount`/`passive_dice` и поля `rpg_passives`/`rpg_passive_round` копии героя (очистка подставленного состояния в `setup`/`_init_rpg_ability_state`; `rpg_passive_round` создаётся только при включённом правиле и наличии пассивок; в событии `hero_attack` при бонусе добавляются `passive_bonus`/`passive_id`); не подключены `ability_favored_enemy` (навыковые проверки), `ability_arcane_recovery` (отдых); `ability_improved_critical` подключён в срезе 5 (см. ниже). Схема сейвов не менялась. Тесты: `test_rpg_combat.gd` (297), `test_battle_rules_loader.gd` (64); полный прогон 29 наборов — **3753 passed, 0 failed** (на момент среза 3). Подробности: `docs/RPG_COMBAT_ADAPTATION.md`.
- **Этап 5 «Экипировка» выполнен частично (первый срез):** `scripts/domain/rpg/rpg_equipment_service.gd` (`equipment_modifiers` после валидации `hero.rpg` через `RpgProfileModel`; оружие → `attack_bonus = floor(N*(M+1)/2)+K` по `damage_dice`, броня → `max(0, base_ac-10)`, щит → `defense_bonus`, `trinket` без боевого эффекта; `dice_average`), `BattleManager._init_rpg_equipment_state` (очистка подставленного `rpg_equipment`, бонусы к `attack`/`defense` копии героя, служебное поле `rpg_equipment`, профиль не мутируется), правило `rpg_equipment_enabled` в `battle_rules.json`/`BattleRulesLoader` (откат), h005 в `data/heroes.json` носит щит в слоте `armor`. Тесты: `test_rpg_equipment.gd` (70), обновлены `test_battle_rules_loader.gd` (64), `test_game_flow.gd` (121); полный прогон 28 наборов — **3483 passed, 0 failed**. Подробности: `docs/RPG_EQUIPMENT.md`.
- **UI-блок «RPG-профиль» (TD-41) выполнен:** `scripts/presentation/rpg_profile_formatter.gd` (отдельный блок в панели героя после блока личности: народ/класс/специализация/предыстория, уровень/опыт/бонус мастерства, эффективные характеристики с модификаторами, навыки, владения, заклинания, способности, экипировка с бонусами; fallback для legacy/невалидных/неизвестных данных/пустых каталогов; `life` и `rpg` не смешиваются), интеграция в `game.gd._refresh_hero_detail` и обновление при выборе героя/действиях. Тесты: `test_rpg_profile_formatter.gd` (89), `test_game_flow.gd` (129), `test_progression_ui.gd` (26); полный прогон 29 наборов — **3582 passed, 0 failed**. Подробности: `docs/RPG_UI_PROFILE.md`.
- **Инвентарь и расходники в бою (TD-44, первый срез — история; с этапа 18 расходник — бонусное действие, см. ниже):** `hero.rpg.inventory` (опциональный валидируемый список `{item_id, quantity}`, 0..8 уникальных расходуемых предметов, количество 1..99; `RpgProfileModel`), данные `data/heroes.json` (настой восстановления у всех героев, у h004 — 2), `RpgCombatService.consumable_state`, `CharacterDecisionService.choose_rpg_consumable` (порог 0.4), `BattleManager` (поле `rpg_consumables`, приоритет лечащих способностей, `action`-расход (история; с этапа 18 — бонусное действие), событие `consumable_used`, откат `rpg_consumables_enabled` в `battle_rules.json`/`BattleRulesLoader`, `rpg_consumable_usage`/`get_rpg_consumable_usage`), форматтер `consumable_used`, строка «Инвентарь» в блоке «RPG-профиль» (`RpgProfileFormatter`). Списание израсходованного: `GameSession.apply_battle_result(victory, rules, consumable_usage)` уменьшает `hero.rpg.inventory` (удаляет запись при нуле, overspend ограничивается остатком, независимо от исхода боя), возвращает `consumables_spent`/`consumables_spent_total`; `game.gd` пишет в журнал `«<герой>: израсходовано «<предмет>» ×N.»` (`EventLogFormatter.format_consumable_spent`) и автосохраняет уменьшенный инвентарь. Схема сейвов не менялась (v2, `inventory` — часть `rpg`). Тесты на момент среза расходников: `test_rpg_profile_model.gd` (421), `test_rpg_profile_formatter.gd` (98), `test_rpg_persistence.gd` (119, включая roundtrip `inventory`, v2-сейв без `inventory` → `[]`, списание и сохранение уменьшенного инвентаря, повторный вызов/невалидные количества, нормализацию id), `test_hero_content_loader.gd` (140, стартовый инвентарь 5 героев), `test_game_flow.gd` (140, UI-поток расхода, автосохранения и завершения боя без объекта battle), `test_rpg_combat.gd` (386), `test_battle_rules_loader.gd` (70). Подробности: `docs/RPG_INVENTORY_CONSUMABLES.md`.
- **Заклинания в бою (TD-43, срез 6 — история; актуальные цифры в срезе 7):** `RpgCombatService.spell_state` (поддерживаемые `spell_ember_bolt`, `spell_cinder_fan`, `spell_mending_light` из `known_spells` кастера, ячейки из `progression.json` на бой — `slots_remaining`/`slots_max`, `casting_ability`/`casting_modifier`), `CharacterDecisionService.choose_rpg_spell` (лечение `mending_light` при HP ≤ 50%; `cinder_fan` при ≥ 2 врагах и ячейке; заговор `ember_bolt`; причина/объяснение), `BattleManager` (поле `rpg_spells`, очистка/пересчёт, приоритет: лечащая способность → лечащее заклинание → расходник → «Рывок действия»/атакующее заклинание → обычная атака; урон = база атаки + кубик, площадь — кубик один раз на каст и spread на цель, лечение = кубик + модификатор кастера, cap `max_hp`, списание ячейки (кроме заговоров), событие `spell_cast`, `action`-расход, победа при убийстве последнего врага заклинанием; откат `rpg_spells_enabled` в `battle_rules.json`/`BattleRulesLoader` — в данных `true`, в кастомных правилах без ключа `false`; независимость от `rpg_abilities_enabled`), форматтер `spell_cast`. Не подключены: `spell_warding_veil` (реакция, +5 защиты), спасбросок/`requires_attack_roll`/дистанция/концентрация, крит и пассивки на заклинания. Аудит среза: Critical/High/Medium нет; по Low/Nit исправлено — коды результата `_process_round` (цепочка приоритетов продолжается при нулевом/отрицательном лечении), защита `choose_rpg_spell` от малформленных записей, валидация `level 0..9`/`casting_time == action`/`requires_attack_roll` в `spell_state`, cap лечения и нулевые броски в тестах, согласованы списки ограничений и счётчики в документации, балансовый пункт дополнен заклинаниями. Тесты: `test_rpg_combat.gd` (534), `test_battle_rules_loader.gd` (82); полный прогон 29 наборов — **4170 passed, 0 failed**. Подробности: `docs/RPG_COMBAT_ADAPTATION.md`.
- **Критические удары d20 (TD-43, срез 5):** при `rpg_critical_enabled: true` (обязательный bool в `battle_rules.json`/`BattleRulesLoader`, в данных `true`, в кастомных правилах без ключа `false`) каждая атака героя бросает d20 (`rng.randi_range(1, 20)`): крит на 20, с пассивкой `ability_improved_critical` (Авангард 3+, `critical_range = 19` из whitelist 15..20, берётся минимальный порог) — на 19–20; урон ×2 (`(base + passive_bonus) × 2`); событие `hero_attack` получает `critical_roll`/`critical_threshold`/`critical`; форматтер добавляет `Крит!`; критуют только атаки героев (обычная, «Рывок», доп. атака), враги не критуют; при `rpg_abilities_enabled=false` пассивка не действует (порог 20); подставленные `rpg_passives` не принимаются. Тесты: `test_rpg_combat.gd` (430), `test_battle_rules_loader.gd` (76); полный прогон 29 наборов — **4060 passed, 0 failed**. Подробности: `docs/RPG_COMBAT_ADAPTATION.md`.
- **Защитная реакция `spell_warding_veil` (TD-43, срез 7):** `RpgCombatService.spell_state` поддерживает `spell_warding_veil` (`casting_time: "reaction"`, `defense_bonus` из `effects` с типом `defense_bonus`, целое 1..20 — `MAX_SPELL_DEFENSE_BONUS`, максимум; для `action`-заклинаний `defense_bonus = 0`; реакция без валидного `defense_bonus` пропускается, `casting_time` допустим только `action`/`reaction`), `CharacterDecisionService.choose_rpg_spell` реакцию не выбирает. `BattleManager`: `_rpg_warding_veil_bonus(target, enemy)` в фазе врагов — при `rpg_spells_enabled`, валидном `rpg_spells`, ячейке нужного уровня и пробивающей атаке (`enemy.attack > defense`) списывает ячейку (кроме заговоров), записывает бонус в `rpg_warding_active[индекс героя в party]` (очищается в `setup` и начале каждого раунда) и применяет его к урону (`maxi(1, enemy.attack − (defense + bonus) + spread)`); повторные атаки в том же раунде получают бонус без списания; слабая атака (`attack <= defense`) реакцию не вызывает; событие `spell_cast` с `category: "defense"`, `defense_bonus`, `slot_remaining`, `decision_reason: "reaction_defense"`, `explanation: "Атака «<враг>»."` (без дубля фразы о защите); `rng` не тратится; откат — то же `rpg_spells_enabled` (независимо от `rpg_abilities_enabled`); форматтер — `<actor> применяет «<заклинание>»: защита +N до начала следующего хода. <объяснение>` (fallback по `defense_bonus`). Аудит среза: Critical/High/Medium нет; исправлено — `defense_bonus` у action-заклинаний принудительно 0 и `casting_time` проверяется в бою (`_process_rpg_spell` — только `action`, `_rpg_warding_veil_bonus` — только `reaction`, `level` int 0..9, `defense_bonus` int 1..20), `rpg_warding_active` ключуется по индексу героя в `party` (без коллизий `id`/имени), `explanation` реакции сокращён до «Атака «<враг>»» (без дубля в журнале), добавлены тесты границ/негативов/двух кастеров/героя без `id`/повторного `setup`/летального выживания. Тесты: `test_rpg_combat.gd` (598), `test_battle_rules_loader.gd` (82, без изменений); полный прогон 29 наборов на момент среза 7 — **4234 passed, 0 failed** (после среза 8 — 4286). Подробности: `docs/RPG_COMBAT_ADAPTATION.md`.
- **Пополнение расходников (TD-44, срез 8 — сквозной; в нумерации TD-44 это срез 3):** победа на этаже, кратном 3 (`CONSUMABLE_RESTOCK_FLOOR_STEP = 3`, проверяется этаж победы до перехода), выдаёт каждому герою с валидным `rpg` без лечебных расходников 1 «Настой восстановления» (`CONSUMABLE_RESTOCK_ITEM_ID`; предмет каталога `potion` + тег `consumable` + непустой `heal_dice`). Порядок в `GameSession.apply_battle_result`: XP → события жизни → списание usage → пополнение (после списания, поэтому израсходовавший последний настой получает новый). Пропуск: герой без `rpg`, не-массив `inventory`, любой лечебный расходник (в т.ч. другой предмет каталога), полный инвентарь (8 записей), поражение, этаж не кратен 3, недоступные каталоги/невалидный предмет; отсутствующий `inventory` создаётся как `[]`. Предикат лечебного расходника — общий `RpgProfileModel.is_healing_consumable` (используется и валидацией `inventory`); пропускаются также герои с пустым `id` или пустым `rpg = {}`. Результат: `consumables_granted`/`consumables_granted_total`; журнал — `format_consumable_granted` («`<герой>: получено «<предмет>» ×N.`»), `game.gd._on_battle_finished` выводит строки (после строк о списании) и автосохраняет. Аудит среза: Critical/High/Medium нет; добавлены тесты порядка «списание → пополнение», roundtrip выданного, пропуска пустого `id`/`rpg`, проверки item_id/quantity в автосохранении. Тесты: `test_rpg_persistence.gd` (162), `test_game_flow.gd` (149); полный прогон 29 наборов на момент среза 8 — **4286 passed, 0 failed** (после среза 9 — 4330). Подробности: `docs/RPG_INVENTORY_CONSUMABLES.md`.
- **«Магическое восстановление» Мага (TD-43, срез 9):** `RpgCombatService.ability_state` — `ability_arcane_recovery` в `SUPPORTED_ABILITY_IDS` (`activation: "rest"`, `uses_per_rest = 1`, `effects: resource_grant spell_slot 1`); `CharacterDecisionService.choose_rpg_ability` rest-способность не выбирает. `BattleManager._process_rpg_arcane_recovery(hero)` в начале хода героя (до выбора решений): при `rpg_abilities_enabled` и `rpg_spells_enabled`, `rpg_abilities` с `ability_arcane_recovery` и `uses_remaining > 0`, непустом `slots_max` и отсутствии доступных ячеек (все `slots_remaining` по уровням `slots_max` ≤ 0) восстанавливает 1 ячейку минимального уровня из `slots_max` (не выше `slots_max`), списывает `uses_remaining` и эмитит `ability_used` (`ability_id: "ability_arcane_recovery"`, `ability_name: "Магическое восстановление"`, `actor`/`target`, `heal: 0`, `hp`, `uses_remaining`, `slot_restored`, `slot_level`, `slot_remaining`, `decision_reason: "arcane_recovery"`, `explanation: "Ячейки заклинаний исчерпаны."`); действие не расходует; восстановленная ячейка доступна в этом же ходу (Маг с 2 ячейками получает до 3 кастов 1-го уровня за бой); при наличии ячеек применение сохраняется; откат `rpg_abilities_enabled=false` или `rpg_spells_enabled=false`; подставленные `rpg_abilities` заменяются каталогом. `EventLogFormatter` (`ability_used`): при `heal > 0` — как раньше, иначе при `slot_restored > 0` — ` Восстановлена ячейка заклинаний: N (уровень L).` (приоритет `heal`). Адаптация rest-способности в бою (внебоевой отдых не моделируется; бой всегда начинается с полным запасом ячеек) — зафиксировано как осознанное отклонение от `activation: "rest"`, балансовый эффект (3-й каст) — в TD-22/TD-42. Аудит среза: Critical/High/Medium нет; исправлено — нормализация ключей и неотрицательных остатков в `_process_rpg_arcane_recovery` (`_rpg_slot_amount`: отрицательный/нечисловой остаток → 0, int-ключи/missing key, guard от пустого/невалидного `slots_max`), добавлены тесты многуровневых слотов (`{"1": 4, "2": 2}`), малформленного state, `effects` (`resource_grant`/`spell_slot`/`amount 1`), повторного `setup`, неизменности исходного героя, детерминизма; тесты Мага без восстановления (`aoe_rules`, `veil_rules`, `crit_spell_rules`, `area_lethal_rules`, `bolt_focus_rules`, `two_enemy_rules`, `weak_rules`, `lethal_veil_rules`) явно отключают `rpg_abilities_enabled`; шапка `RpgCombatService` и нумерация «срез 9» согласованы. Тесты: `test_rpg_combat.gd` (642); полный прогон 29 наборов на момент среза 9 — **4330 passed, 0 failed** (после балансового прохода — 4393). Подробности: `docs/RPG_COMBAT_ADAPTATION.md`.
- **Балансовый проход и рост боевых характеристик героев (TD-22/TD-42, этап 17):** `RpgProgressionService.apply_xp` — рост статов за новые уровни при валидном `rpg`/классе: `hp`/`max_hp` += среднее `hit_die` класса (`1d10`→6, `1d8`→5, `1d6`→4), `attack` +1/уровень, `defense` +1 на чётных уровнях (2, 4, …); отчёт дополнен `combat_growth`; `game.gd` пишет «HP +N, атака +A, защита +D.»; легаси/невалидный `rpg`/нечисловые поля — без роста, без бэкфилла. `data/battle_rules.json`: `enemy_attack_base` 9→8, `enemy_attack_per_floor` 2→1, `enemy_hp_per_floor` 12→10 (награды без изменений). `tools/balance_sim.gd` (офлайн, 12 этажей × 20 seed, идеальный прогресс XP): до — обрыв на 8–10 (95%→5%→0%), после — 1–11 этажи 100% побед с ростом потерь HP 0.4%→50.6%, 12 этаж — 85% (потери 77.1%, 3.0 гибели). Аудит этапа: Critical/High нет; исправлено — актуализирован `HERO_PROGRESSION.md` (строка про бой/рост, счётчики), методология `BALANCE_PASS.md` честно описывает свежий инвентарь/отсутствие restock и `life`, добавлен `--no-consumables` (консервативный прогон: 12 этаж — 95% побед, потери 70.8%) и параметры запуска (`--seeds`, `--floors`), fallback-константы `BattleManager` синхронизированы с `battle_rules.json` (10/8/1) + тест, `combat_growth: {}` в `_fail_result`, рост только к целым `max_hp >= 1`/`hp >= 0`/`attack`/`defense >= 0`, тесты невалидных `hit_die`/прыжка 1→5/отрицательных/NaN/строки роста/значений правил. Тесты: `test_rpg_progression_service.gd` (345 → 400), `test_rpg_combat.gd` (642, ожидания героев 2–5 ур. обновлены под рост), `test_battle_rules_loader.gd` (82 → 85), `test_battle_manager.gd` (119 → 120), `test_progression_ui.gd` (26 → 30); полный прогон 29 наборов — **4393 passed, 0 failed**. Подробности: `docs/BALANCE_PASS.md`, `docs/HERO_PROGRESSION.md`.
- **Расходник в бою — бонусное действие (TD-22/TD-44, этап 18):** по итогам симулятора этапа 17 (`--no-consumables`: 12 этаж 95%/70.8% против 85%/77.1% с расходниками) `BattleManager._process_rpg_consumable` возвращает код `1` вместо `2`, блок действия в `_process_round` выполняется при `result != 2` — после расходника герой в том же ходу получает действие: «Рывок действия» (возвращает 1, затем обычная и пассивные дополнительные атаки), атакующее заклинание (возвращает 2 и заменяет обычную атаку) либо обычную атаку; лечащая способность/заклинание с `action` (результат `2`) по-прежнему заменяют расходник в этом ходу; «Второе дыхание» (`bonus_action`) и расходник делят одно бонусное действие. Осознанное отклонение от «potion — action»; порог 0.4, `2d4+2`, пополнение раз в 3 этажа, откат `rpg_consumables_enabled` без изменений. Симулятор (`tools/balance_sim.gd`, 20 seed): 12 этаж — 95% побед, потери HP 65.6%, 2.1 гибели (лучше, чем без расходников 95%/70.8%/2.5); 9–11 — потери 25.7/35.5/46.8%; 1–7 — 100%. Тесты: `test_rpg_combat.gd` 642 → 645 → 654 (после аудита: Маг с настоем и «Угольком» — расходник + заклинание, обычной атаки нет; Лучник 5 ур. — расходник + 2 атаки («Дополнительная атака»); нулевой хил «Тёплого света» — слот сохраняется, затем расходник и атака); полный прогон 29 наборов — **4405 passed, 0 failed**. Документация: `docs/BALANCE_PASS.md` §7, `docs/RPG_INVENTORY_CONSUMABLES.md`, `docs/RPG_COMBAT_ADAPTATION.md`, `docs/TECHNICAL_DEBT.md` (TD-22/TD-40/TD-42/TD-43/TD-44), `docs/DEVELOPMENT_LOG.md` (этап 7.17), `docs/HERO_PROGRESSION.md`, `docs/RPG_UI_PROFILE.md`, `docs/ROADMAP.md`, `README.md`. Аудит этапа 18: независимый read-only (Critical/High нет); исправлены M-1 (формулировки «после расходника атакующее заклинание заменяет обычную атаку» + тест Мага), L-1 (+9 тестов), L-2 (условие выбора атакующих заклинаний и описание приоритета «расходник и “Рывок действия” в одном ходу»), L-3 (счётчики TD-40/TD-42; первый срез расходников помечен как история), L-4 (блок «Аудит» в `DEVELOPMENT_LOG.md`), N-1 (общее бонусное действие), N-2 (§4 `BALANCE_PASS.md` — история этапа 17). Подробности: `docs/BALANCE_PASS.md` §7 и `docs/DEVELOPMENT_LOG.md` (этап 7.17).
- **Покупка лечебных расходников за золото (TD-44, срез 9 — этап 19):** `GameSession.buy_item(hero_id, item_id = "item_restoration_draught", quantity = 1)` — цена `value_gp` каталога `items` (50), только лечебные расходники (`is_healing_consumable`), `quantity` целое 1..99, trim id; причины отказа `invalid_quantity`/`hero_not_found`/`hero_without_rpg`/`invalid_inventory` (полная валидация инвентаря как в `RpgProfileModel`: не-массив, > 8 записей, не-объект, лишние поля, пустой/нестроковый/неизвестный/нелечебный `item_id`, дубли, количество не целое 1..99)/`catalogs_unavailable`/`item_not_found`/`item_not_purchasable` (только лечебные расходники, цена — целое 1..int32)/`total_cost_limit` (`unit_price × quantity > int32`)/`not_enough_gold`/`quantity_limit` (стек > 99)/`inventory_full` (8 позиций); изменения только после всех проверок (золото, стек/новая запись, отсутствующий `inventory` создаётся); результат `{ok, reason, hero_id, hero_name, item_id, item_name, quantity, unit_price, total_cost, gold, quantity_after}`. UI: кнопка «Купить настой» и клавиша B (`InputAdapter.CMD_BUY_ITEM = "buy_item"`), в бою и без выбранного героя недоступна; `EventLogFormatter.format_item_purchased` (`<герой>: куплено «<предмет>» ×N за M золота (осталось G).`) и `purchase_failure_label`; автосохранение (схема `schema_version=2` и правила боя не меняются). Тесты: `test_rpg_persistence.gd` 229 (162 → 229), `test_game_flow.gd` 167 (149 → 167), `test_presentation_formatters.gd` 94 (85 → 94), `test_input_adapter.gd` 52 (49 → 52); полный прогон 29 наборов — **4502 passed, 0 failed**. Документация: `docs/RPG_INVENTORY_CONSUMABLES.md` (§2 «Покупка расходников за золото»), `docs/TECHNICAL_DEBT.md` (TD-44/TD-40), `docs/ROADMAP.md`, `docs/RPG_EQUIPMENT.md`, `docs/DND_RPG_INTEGRATION.md`, `docs/RPG_CONTENT_SLICE.md`, `docs/RPG_UI_PROFILE.md`, `docs/RPG_PROFILE_INTEGRATION.md`, `docs/RPG_COMBAT_ADAPTATION.md`, `docs/HERO_PROGRESSION.md`, `docs/DEVELOPMENT_WORKFLOW.md`, `docs/DEVELOPMENT_LOG.md` (этап 7.18), `README.md`. Аудит этапа: независимый read-only (Critical/High/Medium нет; 5 Low, 4 Nit); исправлены: L-1 — `buy_item` валидирует весь инвентарь (те же правила, что `RpgProfileModel.validate`) до мутации + 11 негативных вариантов и полный валидный инвентарь на кастомных каталогах; L-2 — цена ограничена int32, переполнение суммы → `total_cost_limit` («сумма покупки слишком велика») + тесты цен через кастомные каталоги; L-3 — ROADMAP/TECHNICAL_DEBT актуализированы (убрано несуществующее событие `item_purchased`, исторический хвост помечен «до среза 9»); L-4 — актуализированы счётчики `RPG_PROFILE_INTEGRATION` (229), `RPG_UI_PROFILE` (167, триггеры обновления панели), `RPG_COMBAT_ADAPTATION` (4502/167/229); L-5 — README: правило `rpg_consumables_enabled` отключает только бой, лавка/пополнение от него не зависят; N-1 — переменная `hero_action_disabled`; N-2 — отсутствие подтверждения покупки/удержание B задокументированы; N-3 — тесты: integral float `1.0`, покупка 99 шт., кнопка при неизвестном герое, игнор B в бою, метка `total_cost_limit`; N-4 — формулировки статуса/«только для лечебных расходников». Повторный прогон — **4502 passed, 0 failed**.
- **Навыковые проверки вне боя и `ability_favored_enemy` (TD-43, срез 10 — этап 20):** `scripts/domain/rpg/rpg_skill_check_service.gd` — `skill_check_modifier` (d20-модификатор: модификатор характеристики по эффективным характеристикам с расой + бонус мастерства уровня при владении навыком (`hero.rpg.skills`) + пассивные способности с эффектом `skill_bonus` из `class_abilities`; `ability_favored_enemy` +2 к `skill_survival`, имена источников в `ability_bonus_names`; каждое `amount` целое 1..20, сумма ≤ 20; опция `abilities_enabled` по умолчанию true; валидация профиля `RpgProfileModel`; причины `invalid_input`/`invalid_rpg`/`unknown_skill`/`invalid_skill`), `roll_skill_check` (детерминированный `RandomNumberGenerator` по seed, d20 1..20 без автоуспеха, `success = total >= dc`, граница `total == dc` — успех; `invalid_dc`/`invalid_seed`), `explore_check` (Выживание, `EXPLORE_DC = 12`, seed `check_seed("guild_explore", hero_id, skill, game_time)` — полиномиальное смешивание без встроенного хеша; успех → `reward_gold = 10`), `check_seed`. `GameSession.simulate_guild_cycle` → `_resolve_guild_skill_checks`: для каждого `explore`-события героя проводится проверка Выживания; в отчёт добавляются `skill_checks` и `exploration_gold`, успешные проверки увеличивают `session.gold` (clamp int32), сохраняется существующей схемой `schema_version=2`; при недоступных каталогах проверки пропускаются; события/жизнь гильдии не меняются. `EventLogFormatter.format_skill_check`: `Лира: проверка «Выживание»: d20 13 + 6 (характеристика +2, мастерство +2, способности +2 («Заклятый враг»)) = 19 против 12 — успех; найдено золота: +10.` (провал без награды, fallback `Герой`/`Навык`); `game.gd._on_guild_day` выводит строки проверок и автосохраняет золото. В бою `ability_favored_enemy` не действует (`passive_state` её не включает); новых правил боя и изменений данных нет. Тесты: `test_rpg_skill_check_service.gd` (новый 30-й набор) — 95 проверок; `test_game_session.gd` 182 (149 → 182), `test_game_flow.gd` 173 (167 → 173), `test_presentation_formatters.gd` 101 (94 → 101); полный прогон **30 наборов — 4643 passed, 0 failed**. Документация: новый `docs/RPG_SKILL_CHECKS.md`; обновлены `docs/TECHNICAL_DEBT.md` (TD-43/TD-40/TD-44), `docs/ROADMAP.md`, `docs/RPG_COMBAT_ADAPTATION.md`, `docs/DND_RPG_INTEGRATION.md`, `docs/RPG_CONTENT_SLICE.md`, `docs/RPG_UI_PROFILE.md`, `docs/RPG_INVENTORY_CONSUMABLES.md`, `docs/HERO_PROGRESSION.md`, `docs/DEVELOPMENT_WORKFLOW.md`, `docs/DEVELOPMENT_LOG.md` (этап 7.19), `README.md`. Аудит этапа: независимый read-only (Critical/High/Medium нет; 3 Low, 5 Nit); исправлены: L-1 — `_is_integral` ограничен int32 (границы/переполнения → `invalid_dc`/`invalid_seed`, тесты `1e20`, `±2147483648+1`, `-1e20`, допустимые границы int32); L-2 — `test_game_flow` сверяет итог/исход/награду с `RpgSkillCheckService` динамически (без жёстких roll 20/total 26/145); L-3 — `RPG_PROFILE_INTEGRATION` и `RPG_EQUIPMENT` актуализированы (`favored_enemy` вне боя, ссылка на `docs/RPG_SKILL_CHECKS.md`); N-1 — исправлен список навыков в `RPG_SKILL_CHECKS.md`; N-2 — `exploration_gold` — фактический прирост золота с учётом clamp int32 (тест); N-3 — комментарий о fallback `game_time` (и тест); N-4 — тесты неизменности героя/каталогов, уровня 6 (PB 0) и 21 (`invalid_rpg`), `cycles = 2`, clamp, fallback времени; N-5 — убран дубль фразы в TD-43. Повторный прогон — **4643 passed, 0 failed**.
- **ASI, достижимость 4 уровня и балансовая корректировка (TD-42/TD-22, срез 11 — этап 21):** `RpgProgressionService.apply_xp` — ASI применяется автоматически на уровнях 4/8/12/16/19: +2 к одной характеристике (потолок 20), выбор — заклинательная характеристика класса (`spellcasting_ability`: Маг INT, Поддержка WIS), если ещё не 20, иначе наибольшая из ещё не достигших 20 (при равенстве первая в порядке STR, DEX, CON, INT, WIS, CHA: Воин/Страж STR, Лучник DEX; при капе основной — следующая наибольшая); фиксируется в `hero.rpg.ability_scores`, `level_ups[].asi_applied` (`ability_id`, `amount`, `score_before`, `score_after`), отчёт — `ability_score_improvements[]` (по записи на ASI; прыжок через несколько ASI даёт несколько записей); легаси/невалидный `rpg` или все характеристики 20 — без ASI; `_fail_result` — пустой список; `game.gd` пишет «`<имя>: улучшение характеристик — <ABILITY> +N (новое).`» (если не применено — «`<имя>: улучшение характеристик (ASI) не применено.`»). `data/battle_rules.json` + fallback `BattleResultService`: `reward_base_xp` 60→80, `reward_xp_per_floor` 15→30 (110/140/170/200; 2 ур. после 3 побед — 420 XP, 3 — после 6 — 1110, 4 — после 11 — 2860 перед этажом 12; 5 ур. 6500 за 12 этажей недостижим — 3300); `data/battle_rules.json` + fallback `BattleManager`: `enemy_hp_per_floor` 10→12. Симулятор (`tools/balance_sim.gd`, 20 seed): 1–12 этажи 100% побед, потери HP 0.4%→63.6%, 12 этаж — 63.6% потерь, 2.0 гибели, 22.7 раунда (отряд 4 ур.); 100 seed: 12 этаж — 99% побед, 59.4% потерь, 1.6 гибели; без расходников 20 seed: 12 этаж — 95% побед, 67.9% потерь, 2.3 гибели (100 seed: 98%/62.8%/1.8). Тесты: `test_rpg_progression_service.gd` 400 → 438, `test_progression_persistence.gd` 118 → 130, `test_progression_ui.gd` 30 → 33, `test_battle_rules_loader.gd` 85 (80/30, hp 12), `test_battle_result_service.gd` 26 (110/230), `test_game_flow.gd` 173 (XP 110), `test_battle_manager.gd` 120 (fallback hp 67); полный прогон **30 наборов — 4696 passed, 0 failed**. Документация: `docs/BALANCE_PASS.md` §8, `docs/HERO_PROGRESSION.md`, `docs/TECHNICAL_DEBT.md` (TD-22/TD-42/TD-40/TD-43/TD-44), `docs/ROADMAP.md`, `docs/ARCHITECTURE.md`, `docs/RPG_CONTENT_SLICE.md`, `docs/RPG_COMBAT_ADAPTATION.md`, `docs/RPG_INVENTORY_CONSUMABLES.md`, `docs/RPG_SKILL_CHECKS.md`, `docs/RPG_UI_PROFILE.md`, `docs/DEVELOPMENT_WORKFLOW.md`, `docs/DEVELOPMENT_LOG.md` (этап 7.20), `README.md`. Аудит этапа: независимый read-only (Critical/High нет; 1 Medium, 3 Low, Nit); исправлены: M-1 — ASI при капе основной/заклинательной переходит к следующей наибольшей незакапленной (Воин STR 20 → CON, Маг INT 20 → DEX; `{}` только если все 20), лог при неприменённом ASI — «улучшение характеристик (ASI) не применено.»; L-1 — актуализированы/помечены историей `BALANCE_PASS` §3/§5/§6, `DEVELOPMENT_WORKFLOW`, `RPG_COMBAT_ADAPTATION`, `RPG_INVENTORY_CONSUMABLES`, `RPG_UI_PROFILE`, `RPG_EQUIPMENT`, `ROADMAP`; L-2 — тесты fallback при капе, несколько ASI за прыжок (4 и 8 уровни), все 20, fallback-строка для легаси-героя; L-3 — по итогам 20/100 seed выбран `enemy_hp_per_floor` 12 (11 недостаточен: 55.8% потерь), результаты 100 seed и без расходников внесены в `docs/BALANCE_PASS.md` §8; Nit — комментарии `BattleManager`/`test_battle_rules_loader`, фикстура правил приведена к реальным значениям. Повторный прогон — **4696 passed, 0 failed**.
- **Симулятор кампании с экономикой (TD-22/TD-40/TD-44, срез 12 — этап 22):** добавлены офлайн-инструменты `tools/campaign_sim.gd` и `tools/memory_save_repository.gd` (хранилище в памяти для новой игры на каждый seed; в runtime/export не входят). Симулятор проходит последовательную кампанию через реальную `GameSession`: покупка настоев за золото перед каждым боем (`buy_item`, политика «самому бедному по герою»), бой `BattleManager` с реальными правилами/каталогами (seed `1 + seed_offset*1000 + floor`), `apply_battle_result` (награды, XP/ASI, списание израсходованного, пополнение раз в 3 этажа), день гильдии `simulate_guild_cycle(1)` (разведка Лиры +10 золота за успех), поражение завершает прогон; флаги `--seeds=N`, `--floors=N`, `--no-buy`, `--no-guild`. Результаты (20 seed): полная экономика — 20/20, покупок 320 (16/прогон), траты 800 золота, пополнений 66, израсходовано 315 настоев, разведка 1400, итоговое золото 120, 12 этаж — 100% побед / 18.7 раунда / 57.5% потерь / 1.5 гибели; 100 seed — 100/100, покупок 1600, траты 80 000, пополнений 343, израсходовано 1651, разведка 7000, 12 этаж — 100% / 19.9 / 59.6% / 1.8 гибели (11 — 51.3%/1.0, 10 — 35.7%/0.2, 9 — 27.9%/0.0); `--no-buy` 20 seed — 19/20 (12 этаж 95% / 66.2% / 2.1), 100 seed — 99/100 (12 этаж 99% / 65.1% / 2.2); `--no-buy --no-guild` 20 seed — 19/20, итоговое золото 845.5; `--no-guild` 20 seed — 20/20, покупок 300 (15/прогон), 12 этаж — 100% / 18.4 / 57.7% / 1.6. Код игры, данные и схема сейвов не менялись; настройка экономики (цена 50, пополнение раз в 3 этажа, награда разведки 10) не потребовалась. Документация: новый `docs/ECONOMY_SIM.md`; обновлены `docs/BALANCE_PASS.md` (§9, связанные документы, ограничения §8), `docs/TECHNICAL_DEBT.md` (TD-22/TD-40/TD-44), `docs/ROADMAP.md`, `docs/RPG_INVENTORY_CONSUMABLES.md`, `docs/RPG_SKILL_CHECKS.md`, `docs/ARCHITECTURE.md`, `docs/DEVELOPMENT_WORKFLOW.md`, `docs/DEVELOPMENT_LOG.md` (этап 7.21), `README.md`. Проверки: прогоны симулятора exit 0 (20/100 seed, `--no-buy` 20/100, `--no-buy --no-guild`, `--no-guild`, `--seeds=2 --floors=3`, `--seeds=20 --floors=6`), валидация запуска (`--floors=1000` → exit 1), детерминизм повторного запуска, `--check-only` скриптов exit 0, `.uid` созданы (`--editor --quit`); полный прогон автотестов не менялся — **30 наборов, 4696 passed, 0 failed**. Аудит этапа: независимый read-only, Critical/High/Medium нет (6 Low, 6 Nit); исправлены: L-1 (день гильдии меняет `life`, что может косвенно влиять на выбор цели — формулировки исправлены), L-2 (ссылки на `balance_sim`: без расходников 20 seed — 95%/67.9%/2.3, со стартовым инвентарём — 100%/63.6%/2.0; «совпадает» → «близок»), L-3 (теги этапа приведены к TD-22/TD-40/TD-44, актуализирована строка в `RPG_INVENTORY_CONSUMABLES.md`), L-4 (риск export: runtime на `tools/` не ссылается, исключение `tools/*`/`tests/*` зафиксировано в TD-21), L-5 (проверка каталогов и валидного `rpg`/`inventory` стартовых героев при запуске независимо от `--no-buy`, fallback → exit 1), L-6 (условие «1 вызов `advance` = 1 раунд» проверяется при запуске, иначе exit 1); Nit — N-1 (выигрыш указан «по 100 seed» и отдельно 20 seed), N-2 (детерминизм разведки по `guild_time` описан в ограничениях), N-3 (ARCHITECTURE обновлён, блок аудита заполнен), N-4 (статус `ECONOMY_SIM.md` согласован с выводом), N-5 (удалён мёртвый код `campaign_sim.gd`, сброс `_spent_total`, константа `MAX_ITEM_QUANTITY`, ограничение `--floors` < 1000). Подробности: `docs/ECONOMY_SIM.md`.
- **Продажа, передача и выдача лечебных расходников (TD-44, срез 10; сквозной срез 13 — этап 23):** `GameSession.sell_item` (цена продажи — половина `value_gp` предмета, целочисленное деление, минимум 1: «Настой восстановления» — 25; `gold += unit_price × quantity`, `gold_limit` при переполнении int32; стек уменьшается или удаляется; результат `{ok, reason, hero_id, hero_name, item_id, item_name, quantity, unit_price, total_gold, gold, quantity_after}`; причины `invalid_quantity`/`hero_not_found`/`hero_without_rpg`/`invalid_inventory`/`catalogs_unavailable`/`item_not_found`/`item_not_allowed`/`not_enough_item`/`gold_limit`), `GameSession.transfer_item(from, to, item, quantity)` (оба инвентаря валидируются целиком до мутации, отсутствующий `inventory` получателя создаётся, стек ≤ 99, позиций ≤ 8; результат с `from_*`/`to_*`; причины + `target_hero_not_found`/`same_hero`/`target_hero_without_rpg`/`target_invalid_inventory`/`target_quantity_limit`/`target_inventory_full`), `GameSession.grant_item` (выдача без оплаты, золото не меняется; API для будущих наград/событий, в UI не выведена; `quantity_limit`/`inventory_full`). Общие хелперы `_items_index_from_catalogs`/`_resolve_healing_item`/`_validate_healing_inventory` (те же правила, что `RpgProfileModel.validate`); `buy_item` переведён на них без изменения поведения. UI: кнопки «Продать настой» (`InputAdapter.CMD_SELL_ITEM = "sell_item"`, клавиша V) и «Передать настой» (`CMD_TRANSFER_ITEM = "transfer_item"`, клавиша N; получатель — следующий герой отряда по кругу с непустым `id`, отличный от источника) в панели «УПРАВЛЕНИЕ», недоступны в бою/без выбранного героя (передача — при < 2 героях); успех — `EventLogFormatter.format_item_sold` (`<герой>: продано «<предмет>» ×N за M золота (осталось G).`) / `format_item_transferred` (`<откуда> → <куда>: передано «<предмет>» ×N.`) + автосохранение; отказ — `Не удалось продать предмет: …`/`Не удалось передать предмет: …` через `item_failure_label` (общий словарь с `purchase_failure_label`). Подтверждения нет, удержание клавиш не повторяет (`echo` подавляется); новых правил боя и изменений схемы сейва `schema_version=2` нет. Тесты: `test_rpg_persistence.gd` 357 (229 → 357), `test_game_flow.gd` 205 (173 → 205), `test_presentation_formatters.gd` 119 (101 → 119), `test_input_adapter.gd` 59 (52 → 59); полный прогон **30 наборов — 4881 passed, 0 failed**; headless-сцена (обычная и 800x450) — exit 0; `--check-only` изменённых скриптов — exit 0. Документация: `docs/RPG_INVENTORY_CONSUMABLES.md` (§2 «Продажа, передача и выдача», UI, проверки, ограничения), `docs/TECHNICAL_DEBT.md` (TD-44/TD-40), `docs/ROADMAP.md`, `docs/RPG_UI_PROFILE.md`, `docs/RPG_PROFILE_INTEGRATION.md`, `docs/RPG_CONTENT_SLICE.md`, `docs/RPG_EQUIPMENT.md`, `docs/RPG_COMBAT_ADAPTATION.md`, `docs/DEVELOPMENT_WORKFLOW.md`, `docs/DEVELOPMENT_LOG.md` (этап 7.22), `README.md`. Аудит этапа: независимый read-only, Critical/High/Medium нет (5 Low, 4 Nit); исправлены: L-1 (устаревшие «не моделируется» в `RPG_INVENTORY_CONSUMABLES`/`RPG_UI_PROFILE`/`RPG_PROFILE_INTEGRATION`/`RPG_CONTENT_SLICE`/`RPG_EQUIPMENT`/`RPG_COMBAT_ADAPTATION`), L-2 (нумерация «срез 10 (сквозной срез 13)»), L-3 (счётчики `test_battle_rules_loader.gd` 85, `test_progression_ui.gd` 33), L-4 (`_find_hero` нормализует id героя trim + тесты хранимого id с пробелами), L-5 (`_refresh_controls` отключает передачу без валидного получателя, `_on_transfer_item` логирует отказ, тесты замыкания/пустых id/одного героя); Nit — N-1 (индекс `items` — последняя валидная запись, как в `RpgProfileModel`, + тест), N-2 (`buy_item` использует `_resolve_healing_item`; проверка размера инвентаря перенесена в `_validate_healing_inventory`), N-3 (тесты замыкания/пустых id/одного героя, эмиссии команд V/N в `test_input_adapter`), N-4 (блок аудита заполнен). Подробности: `docs/RPG_INVENTORY_CONSUMABLES.md`.
- **Проверка попадания d20 (TD-43, срез 10; сквозной срез 14 — этап 24):** правило `rpg_attack_rolls_enabled` (обязательный bool в `data/battle_rules.json`/`BattleRulesLoader`; в данных `true`, в кастомных правилах без ключа `false` — как `rpg_critical_enabled`/`rpg_spells_enabled`); атака героя (обычная, «Рывок действия», доп. атака) и атака врага бросают d20 (`rng.randi_range(1, 20)`): натуральная 1 — промах, натуральная 20 — попадание, иначе `roll + attack >= 10 + defense` (AC = `defense + 10`; у врага учитывается `defense + warding_bonus` от `spell_warding_veil`). При промахе: урон 0, событие `hero_attack`/`enemy_attack` с `miss: true`, `attack_roll`, `target_hp` без изменений (у врага — без `hero_defeated`); «Добивающий удар» при промахе не тратится, бросок крита не делается; при попадании — прежние урон/крит и поле `attack_roll` в событии. Заклинания/способности/расходники проверку не используют; крит по-прежнему отдельным броском (`rpg_critical_enabled`). `EventLogFormatter`: промах героя — `[color=#9ed8ff]<actor>[/color] промахивается: <target>.` (+ причина решения), промах врага — `<actor> промахивается: <target>.`. `game.gd`: `battle_seed` (0 — случайный, ненулевой — детерминированный), `_test_full_flow` использует `battle_seed = 1`. Баланс (`docs/BALANCE_PASS.md` §10): 20 seed — 1–12 этажи 100% побед, потери HP 0.4%→59.7%, 12 этаж 59.7% / 1.7 гибели / 21.4 раунда; 100 seed — 12 этаж 100% / 56.5% / 1.6; без расходников 20 seed — 12 этаж 100% / 65.4% / 2.4; кампания (`docs/ECONOMY_SIM.md` §8): 20 seed — 20/20, 12 этаж 53.9% / 1.4; 100 seed — 100/100, 54.8% / 1.5; `--no-buy` 100 seed — 99/100, 60.3% / 1.9. Реакция `spell_warding_veil` при проверке попадания срабатывает только на бросок, который попал бы без завесы, и перепроверяет попадание с бонусом (промах без завесы ячейку не тратит; аудит M-1). Тюнинг не потребовался. Тесты: `test_battle_rules_loader.gd` 91 (85 → 91), `test_rpg_combat.gd` 690 (654 → 677 → 690 после аудита: `_test_attack_rolls` + `_test_attack_rolls_interactions`), `test_presentation_formatters.gd` 123 (119 → 123), `test_game_flow.gd` 205 (`battle_seed = 1`); полный прогон **30 наборов — 4927 passed, 0 failed**; headless-сцена (обычная и 800x450) — exit 0; `--check-only` изменённых скриптов — exit 0. Документация: `docs/RPG_COMBAT_ADAPTATION.md` (срез 10, ограничения), `docs/BALANCE_PASS.md` (§10, пометки §8/§9 как снимков до этапа 24), `docs/ECONOMY_SIM.md` (§8), `docs/TECHNICAL_DEBT.md` (TD-43/TD-40/TD-44/TD-22), `docs/ROADMAP.md`, `docs/RPG_EQUIPMENT.md`, `docs/RPG_SKILL_CHECKS.md`, `docs/RPG_UI_PROFILE.md`, `docs/RPG_PROFILE_INTEGRATION.md`, `docs/HERO_PROGRESSION.md`, `docs/RPG_CONTENT_SLICE.md`, `docs/RPG_INVENTORY_CONSUMABLES.md`, `docs/DND_RPG_INTEGRATION.md`, `docs/ARCHITECTURE.md`, `docs/DEVELOPMENT_WORKFLOW.md`, `docs/DEVELOPMENT_LOG.md` (этап 7.23), `README.md`. Аудит этапа: независимый read-only, Critical/High нет (1 Medium, 4 Low, 5 Nit); исправлены: M-1 (триггер `spell_warding_veil` при проверке попадания — реакция только на бросок, который попал бы без завесы; перепроверка попадания с бонусом; промах без завесы не тратит ячейку; тесты завесы + откат), L-1 (формула порога `10 + defense − attack`), L-2 (устаревшие «AC/d20 не введены» и счётчики в `RPG_COMBAT_ADAPTATION`/`RPG_EQUIPMENT`/`RPG_SKILL_CHECKS`/`RPG_UI_PROFILE`/`RPG_PROFILE_INTEGRATION`/`HERO_PROGRESSION`/`RPG_CONTENT_SLICE`/`RPG_INVENTORY_CONSUMABLES`/`DND_RPG_INTEGRATION`/`DND_CONTENT_AUDIT`/`ECONOMY_SIM`/`ROADMAP`), L-3 (тесты взаимодействий: завеса, промах без крита/slayer, «Рывок»/экипировка/`hero_defeated`, nat 1 врага), L-4 (совместимость схемы: обязательный bool без инкремента `schema_version` — зафиксировано в §3), Nit (точные дельты, §10 в связанных документах, блок аудита, формулировки). Повторный прогон — **4927 passed, 0 failed**; симуляторы пересняты. Подробности: `docs/RPG_COMBAT_ADAPTATION.md`.
- **Полная таблица прогрессии 1–20 (TD-42/TD-40, срез 15 — этап 25):** `tools/dnd_convert.py` больше не обрезает `progression.json` до 1–5 — таблица строится на уровни 1–20: XP-пороги (`XP_THRESHOLDS` до 355000 на 20 уровне), бонус мастерства (`PROFICIENCY_BONUS_BY_LEVEL` 2…6) и ячейки полных кастеров (`get_spell_slots(WIZARD/CLERIC, level)` по уровням ячеек 1–9) — из источника DND_Master_AI; ASI-уровни 4/8/12/16/19 — правило среза (таблицы ASI в `progression.py` нет); ассерты конвертера дополнены (длины исходных таблиц 21, порог 20 уровня 355000, полный PB-вектор, ровно 5 ASI-уровней 4/8/12/16/19, полные векторы ячеек 20 уровня 4/3/3/3/3/2/2/1/1 для Мага и Поддержки и равенство их таблиц); `data/rpg/progression.json` и `data/rpg/manifest.json` (entry_count 20, sha256) перегенерированы (`python tools/dnd_convert.py --source <DND_Master_AI>`, `--check` — exit 0). Код `RpgProgressionService`/`RpgProfileModel` не менялся (уже поддерживали `max_level` 1..20, ASI 4/8/12/16/19, ячейки 1..9); поведение: 6–20 уровни теперь валидны (`xp_required_for_level(6) == 14000`, `level_for_xp(355000) == 20`, PB 3/4/5/6, ячейки до 9 уровня), `at_max_level`/`next_level_xp = 0` только на 20 уровне; прыжок 1→8 применяет ASI на 4 и 8, прыжок до 20 — пять ASI; 12-этажная кампания по-прежнему достигает только 4 уровня (3300 XP; 5 уровень — 6500 XP — нужны новые источники XP/этажи). Тесты обновлены: `test_rpg_catalog_loader.gd` 613 → **750** (20 уровней, XP-пороги/PB/ASI-флаги, полная таблица ячеек 20×9 для обоих кастеров, фикстура `min_level 21` и кросс-проверка `min_level 20` при `progression.max_level 19`), `test_rpg_combat.gd` 690 → **693** (`spell_state` 20 уровня: полные ячейки 1–9 у Мага и Поддержки), `test_rpg_progression_service.gd` 438 → **464** (пороги 6/20/21, PB 3…6, ячейки 20 уровня, level 5 не максимум / next 7500, потолок 20, прыжок 1→8 на реальной таблице, прыжок до 20 — 5 ASI), `test_progression_persistence.gd` 130 → **142** (уровень 5 не максимум, потолок 20: 355000 XP → все 20 уровня, ASI 8/12/16/19, сохранение/загрузка 20 уровня, сводка Мага max 20 / PB 6 / ячейки 1..9), `test_rpg_profile_model.gd` 421 → **423** (PB 6 → 3, 20 → 6, 21 → 0), `test_rpg_profile_formatter.gd` 98 → **99** (уровень 5 показывает следующий порог 7500; 20 уровень — «максимальный уровень», PB +6), `test_rpg_skill_check_service.gd` 95 → **96** (уровень 6 PB 3, уровень 20 PB 6; 21 — `invalid_rpg`). Полный прогон **30 наборов — 5109 passed, 0 failed**; headless-сцена (обычная и 800x450) — exit 0; `dnd_convert.py --check` — exit 0. Документация: `docs/HERO_PROGRESSION.md`, `docs/RPG_CONTENT_SLICE.md`, `docs/TECHNICAL_DEBT.md` (TD-42/TD-40), `docs/ROADMAP.md`, `docs/DND_CONTENT_AUDIT.md` (§12 срез 15, таблица §8), `docs/RPG_UI_PROFILE.md`, `docs/RPG_INVENTORY_CONSUMABLES.md`, `docs/RPG_SKILL_CHECKS.md`, `docs/BALANCE_PASS.md` (§1/§10), `docs/DEVELOPMENT_WORKFLOW.md`, `docs/DEVELOPMENT_LOG.md` (этап 7.24), `docs/ECONOMY_SIM.md`. Подробности: `docs/HERO_PROGRESSION.md`.
- **Преимущество/помеха и состояния в бою (TD-43, срез 11; сквозной срез 16 — этап 26):** правило `rpg_conditions_enabled` (обязательный bool в `data/battle_rules.json`/`BattleRulesLoader`; в данных `true`, в кастомных правилах без ключа `false`); runtime-состояния юнита `rpg_conditions` (очищаются в `setup`, подставные не принимаются), длительность в раундах (тик в конце раунда, `condition_applied`/`condition_expired` с `reason: "expired" | "consumed"`), эффекты `defense_bonus` (суммарно в эффективной защите — порог попадания d20, урон, триггер завесы без проверки попадания, урон заклинаний), `attack_advantage` (преимущество атакующих по юниту), `attack_disadvantage` (помеха на собственные броски атаки), `movement` без боевого эффекта. Бросок d20 с преимуществом/помехой (`_roll_attack_d20`): 2 d20 — лучший/худший, взаимное гашение → один d20; натуральные 1/20 и порог `roll + attack >= 10 + defense` — по оставшейся кости; события атаки получают `attack_rolls` (1–2 кости) и `attack_mode: "advantage" | "disadvantage"` при преимуществе/помехе; преимущество по цели расходуется после броска атаки по ней (независимо от попадания). Данные (`tools/dnd_convert.py`, ассерты против источника): `condition_helped` «Наведённая цель» (`attack_advantage`, `duration_rounds: 0` — до расхода первым броском атаки по цели или конца боя, без ограничения по раундам; `ConditionType.HELPED` в `CONDITIONS_GRANTING_ADVANTAGE_AGAINST`), `condition_frightened` переведён на `attack_disadvantage` (`ConditionType.FRIGHTENED` в `CONDITIONS_IMPOSING_ATTACK_DISADVANTAGE`; источник испуга в игре пока не добавлен), `spell_shield_of_faith` «Щит веры» (Поддержка; в источнике — бонусное действие и цель-союзник; в срезе — действие, цель-заклинатель, `condition_ids: ["condition_shielded"]`, +2 защиты 10 раундов; `source_casting_time` в конвертере), `spell_guiding_bolt` «Путеводный луч» (Поддержка; `4d6` radiant + база атаки, `condition_ids: ["condition_helped"]`, по выжившей цели), `class_support` и h004 `known_spells` — 4 заклинания; `RpgCatalogLoader.EFFECT_FIELDS` — эффекты `attack_advantage`/`attack_disadvantage`; `manifest.json` перегенерирован (`--check` — exit 0). `RpgCombatService.spell_state(hero, catalogs, options)` — опция `conditions_enabled`, поля `condition_ids`/`conditions`/`condition_target`, пропуск заклинаний с неподдержанными/неизвестными/дублирующимися состояниями и не-массивом `condition_ids`; `CharacterDecisionService.choose_rpg_spell` — «Щит веры» при неактивном состоянии (`defense_buff`, 92.0) и «Путеводный луч» при ячейке (`guided_strike`, 90.0); `BattleManager` — `_apply_condition`/`_tick_conditions`/`_consume_attack_advantage`/`_effective_defense`/`_roll_attack_d20`, ветка `category: "buff"` в `_process_rpg_spell`, состояния урона по выжившей цели; `EventLogFormatter` — `condition_applied`/`condition_expired`, `spell_cast` `buff`, суффиксы ` (преимущество)`/` (помеха)`. Баланс (`docs/BALANCE_PASS.md` §11): `balance_sim` 20 seed — 12 этаж 100% / 58.4% / 1.9 гибели / 19.8 раунда, 100 seed — 100% / 53.7% / 1.4, без расходников 20 seed — 100% / 61.3% / 1.9; `campaign_sim` 20 seed — 20/20, 50.2% / 1.0; 100 seed — 100/100, 51.5% / 1.1; `--no-buy` 20 seed — 20/20, 52.9% / 1.4; 100 seed — 99/100, 57.0% / 1.7; относительно этапа 24 — в пределах ≈3 п.п. потерь HP, тюнинг не потребовался. Тесты: `test_rpg_combat.gd` 693 → **760** (740 до аудита: `_test_conditions`, `_test_spells` — состояния новых заклинаний/`conditions_enabled`/решения Поддержки; после аудита — тесты helped до расхода, порядка отряда, промаха, убийства целью, состояний заклинаний, щита+завесы, тика), `test_rpg_catalog_loader.gd` 750 → **785** (781 до аудита; 6 заклинаний, 4 состояния, новые эффекты только в `conditions`, негативные/позитивные фикстуры), `test_battle_rules_loader.gd` 91 → **97** (`rpg_conditions_enabled`), `test_presentation_formatters.gd` 123 → **138**; полный прогон **30 наборов — 5232 passed, 0 failed** (5208 до аудита); headless-сцена (обычная и 800x450) — exit 0; `dnd_convert.py --check` — exit 0. Документация: `docs/RPG_COMBAT_ADAPTATION.md` (срез 11), `docs/BALANCE_PASS.md` §11, `docs/ECONOMY_SIM.md` §9, `docs/TECHNICAL_DEBT.md` (TD-43/TD-40/TD-42/TD-44/TD-22), `docs/ROADMAP.md`, `docs/RPG_CONTENT_SLICE.md`, `docs/DND_RPG_INTEGRATION.md`, `docs/DEVELOPMENT_WORKFLOW.md`, `docs/DEVELOPMENT_LOG.md` (этап 7.25), `README.md`. Аудит этапа: независимый read-only, Critical/High нет (2 Medium, 6 Low, 6 Nit); исправлены: M-1 — `condition_helped` без ограничения по раундам (`duration_rounds: 0`, расходуется первым броском атаки по цели — не зависит от порядка отряда), M-2 — `condition_target` по типу состояний (`enemy` для attack_*, `self` для defense_bonus; смешанные/несовместимые с типом исполнения комбинации не подключаются; self-состояния лечения накладываются после лечения), L-1 — расходуются только состояния с `attack_advantage`, защита фиксируется до броска/расходования, L-2 — тесты (преимущество при промахе, Поддержка последняя в отряде, убийство целью без состояния, `conditions_enabled=false` + заклинания, щит + завеса, состояния заклинаний), L-3 — `score` щита 96.0, L-4 — активность состояния только по непустой записи-словарю, L-5 — защитная проверка `buff`-ветки при выключенном правиле, L-6 — актуализированы доки; N-1 — тик пропускает погибших и снимает малформленные нестроковые ключи, N-2 — эффекты `attack_advantage`/`attack_disadvantage` только в `conditions`, N-3 — ассерты конвертера на `duration_rounds` и длительность состояний, N-4 — комментарии, N-5 — старые сейвы без новых заклинаний h004 (ограничение), N-6 — строго bool `conditions_enabled`. Повторный прогон — 30 наборов, 5232 passed, 0 failed; симуляторы пересняты (без изменений). Подробности: `docs/RPG_COMBAT_ADAPTATION.md`.
- **Спасброски заклинаний (TD-43, срез 12; сквозной срез 17 — этап 27):** правило `rpg_saving_throws_enabled` (обязательный bool в `data/battle_rules.json`/`BattleRulesLoader`; в данных `true`, в кастомных правилах без ключа `false`); `RpgCombatService.spell_state` — поля `saving_throw` (STR..CHA из данных, невалидная → "") и `save_dc` (8 + `proficiency_bonus_for_level` + `casting_modifier`; 0 без спасброска; Маг 1 ур. — 12, 5 ур. — 14); `unit_save_modifier(unit, ability_id, catalogs)` — герой с валидным `rpg` → `ability_modifier` эффективной характеристики, враг → характеристика из `monsters.json` по имени (имена `enemy_names` совпадают с именами монстров: «Пещерный зверь» DEX 10 → 0, «Теневой охотник» DEX 15 → +2, «Страж руин» DEX 8 → −1), иначе 0; `BattleManager._roll_spell_save` в `_process_rpg_spell` (damage): `d20` + модификатор против `save_dc`, успех при `total >= dc` (без автоуспеха/автопровала на 1/20), успех — `maxi(1, damage / 2)`, провал — полный урон; поля события `spell_cast`: `save_ability`, `save_roll`, `save_modifier`, `save_total`, `save_dc`, `saved`; без правила/без `saving_throw` — прежний полный урон без бросков RNG и полей; `EventLogFormatter._spell_save_suffix` — ` (спасбросок ЛОВ: 12 + 2 = 14 против 13 — успех, урон вдвое меньше)` / `… — провал)` (коды СИЛ/ЛОВ/ТЕЛ/ИНТ/МДР/ХАР, пустой код → `спасбросок: …`); балансовая правка `enemy_hp_per_floor` 12→11 (fallback `BattleManager.ENEMY_HP_PER_FLOOR = 11`). Баланс (`docs/BALANCE_PASS.md` §12): без тюнинга 100 seed — 12 этаж 99% / 62.0% / 2.0, `campaign_sim` 100 seed — 100/100, 61.9% / 2.1, `--no-buy` 100 seed — 97/100; с `enemy_hp_per_floor` 11: `balance_sim` 20 seed — 12 этаж 100% / 53.5% / 1.4 / 18.3, 100 seed — 100% / 54.6% / 1.4, без расходников 20 seed — 100% / 59.2% / 2.0; `campaign_sim` 20 seed — 20/20, 52.2% / 1.1; 100 seed — 100/100, 55.7% / 1.5; `--no-buy` 20 seed — 20/20, 56.8% / 1.5; 100 seed — 99/100, 60.2% / 2.0. Тесты: `test_rpg_combat.gd` 760 → **792** (`_test_saving_throws` +22), `test_battle_rules_loader.gd` 97 → **103** (`rpg_saving_throws_enabled`, `enemy_hp_per_floor` 11), `test_presentation_formatters.gd` 138 → **142** (`_spell_save_suffix`), `test_battle_manager.gd` 120 (fallback hp 66); полный прогон **30 наборов — 5274 passed, 0 failed**; headless-сцена (обычная и 800x450) — exit 0; `dnd_convert.py --check` — exit 0. Документация: `docs/RPG_COMBAT_ADAPTATION.md` (срез 12), `docs/BALANCE_PASS.md` §12, `docs/ECONOMY_SIM.md` §10, `docs/TECHNICAL_DEBT.md` (TD-43/TD-40/TD-42/TD-22), `docs/ROADMAP.md`, `docs/RPG_CONTENT_SLICE.md`, `docs/ARCHITECTURE.md`, `docs/DND_RPG_INTEGRATION.md`, `docs/HERO_PROGRESSION.md`, `docs/DEVELOPMENT_WORKFLOW.md`, `docs/DEVELOPMENT_LOG.md` (этап 7.26), `README.md`. Аудит этапа: независимый read-only, Critical/High/Medium нет (3 Low, 2 Nit); исправлены: L-1 — при отсутствии/повреждении `progression` (бонус мастерства ≤ 0) спасбросок не подключается (`saving_throw` пуст, `save_dc` 0; заклинание работает как до среза 12) + тесты; L-2 — юнит с полем `rpg` всегда трактуется как герой: невалидный профиль даёт модификатор 0 и не подменяется монстром с тем же именем; тест-сверка «каждый `enemy_names` из `battle_rules.json` встречается в `monsters.json` ровно один раз»; L-3 — тест «Стража руин» усилен (флаги `guardian_checked`/броски 12 и 13, без вакуумного прохождения); N-1 — добавлены тесты: `spell_state` без `progression`/с нулевым PB, дубликат/не-массив `monsters`, герой как цель через `_roll_spell_save`, половина малого урона (`maxi(1, damage/2)` для 2 → 1), убийство целей заклинанием со спасброском (`enemy_defeated`), откат при отсутствии ключа `rpg_saving_throws_enabled` в кастомных правилах; N-2 — `_valid_rules()["enemy_hp_per_floor"]` = 11, актуализированы комментарии тестов. Повторный прогон — **30 наборов, 5274 passed, 0 failed**; баланс не изменился.
- **Расширение D&D-контента из локальной копии DND_Master_AI (этап 34):** `tools/dnd_convert.py` расширен и перегенерировал `data/rpg/*` (`content_version` 1.1.0, `file_sha256` 11 файлов — добавлен `app/character_builder.py`, 8 предысторий читаются AST без импорта приложения; ассерты списков навыков/выборов классов — равенство источнику, эффекты `cantrip` нормализованы в `snake_case`, расовые эффекты этапа 34 допустимы только в `races`; длительности адаптированных заклинаний записываются в каталог): навыки 6→18 (все `Skill`/`SKILL_ABILITY`), народы 3→9 (добавлены Halfling, Half-Orc, Gnome, Tiefling, Aarakocra, Fairy; бонусы/размер/скорость/эффекты сверяются с `RACIAL_FEATURES`, `save_advantage_magic` → `save_advantage: magic`, пустые бонусы Ааракокр/Фей допустимы), предыстории 2→10 (название/навыки/черта сверяются с `BACKGROUNDS`), классы — полные списки навыков источника и списки заклинаний Мага 3→20 / Поддержки 4→7, заклинания 6→26 (20 новых действия: заговоры/1–3 уровни, включая чистый контроль `hold_person`/`web`/`blindness_deafness`; три длительности явно адаптированы `duration_adapted` и помечены `adaptation` у состояний), предметы 6→28 (все `ITEM_CATALOG`), монстры 3→18 (18 из 29 архетипов `get_archetype` — все с полным стат-блоком; 11 архетипов без HP/AC не включены), состояния 4→12 (8 новых по таблицам `CONDITIONS_*` источника, только `attack_advantage`/`attack_disadvantage`); адаптированные длительности (Ray of Sickness/Blindness/Web — 10 раундов) записываются в каталог (ассерт `duration_adapted`). Загрузчик: новые эффекты `reroll_nat1`/`movement_through_larger`/`relentless_endurance`/`savage_attacks`/`flight`/`cantrip` (только `races`, `cantrip` в `snake_case`), пустой `ability_bonuses` у народов; лимиты/ссылки/диапазоны без ослаблений. Игра: `RpgCombatService.spell_state` поддерживает 26 заклинаний и поля `pure_control`/`area`/`area_radius_ft`; `BattleManager` — ветка `control` (спасбросок, состояние только при провале, ячейка тратится), состояния урона только при провале спасброска; `CharacterDecisionService.choose_rpg_spell` — прежние именные приоритеты для базовых героев + контроль раньше именных атак, расширенное атакующее заклинание при среднем уроне выше именного, обобщённый fallback (лечение/бафф/контроль/лучшее атакующее, площадь при 2+ врагах); `BattleManager` выбирает целью контроля неподконтрольного врага, постоянные состояния не расходуются первым броском (`consume_advantage` только у `condition_helped`); `EventLogFormatter` — `control` и суффикс спасброска без «урон вдвое меньше»; `data/gacha_heroes.json` — `g103`/`g104` получили новые заклинания (выбор в бою покрыт тестами). Базовые 5 героев/баланс/схема сейвов `schema_version=2` не менялись. Тесты: новый `test_rpg_content_expansion.gd` (137), обновлён `test_rpg_catalog_loader.gd` (931); полный прогон **43 набора — 8740 passed, 0 failed**; `dnd_convert.py --check`, headless-сцена (обычная и 800×450), `--import` — exit 0. Аудит read-only: findings обработаны (см. `docs/RPG_CONTENT_SLICE.md` §8 и блок аудита в `docs/DEVELOPMENT_LOG.md`, этап 7.32). Остаются: 31 класс/14 подклассов в каталоге (5/3 в срезе), остальные заклинания/состояния, мир/фракции.
- **Следующие этапы (§9):** 4 (продолжение) — источник испуга, остальные заклинания/классы/подклассы, спасброски от состояний/способностей (TD-43; проверка попадания d20 — срез 10, этап 24; преимущество/помеха и состояния — срез 11, этап 26; спасброски заклинаний — срез 12, этап 27; `ability_favored_enemy` и навыковые проверки вне боя реализованы — срез 10); 5 (продолжение) — расход вне боя, списание при сохранении посреди боя, UI экипировки/инвентаря, выбор произвольного получателя передачи в UI, свойства оружия/типы урона/сопротивления (TD-44; покупка, продажа, передача и выдача лечебных расходников реализованы — срезы 9–10); 6 — мир и гильдия. рост боевых характеристик и ASI реализованы (этапы 17/21), таблица прогрессии расширена до 1–20 (этап 25: ASI 8/12/16/19 в таблице), остаются новые источники XP/этажи/контент для 5+ уровня (5 уровень — 6500 XP против 3300 за 12 этажей) — TD-42/TD-22; экономика покупок/разведки/пополнения проверена симулятором кампании (`docs/ECONOMY_SIM.md`, этап 22), остаток TD-22 — линейные враги/типы/сопротивления; вёрстка/адаптивность UI реализованы (этап 30: TD-14/TD-09 Fixed, `docs/UI_VISUAL_LAYER.md`).


### Этап 35 — полный импорт dnd.su (2026-12-31)

- Владелец разрешил полный импорт официальных справочников `https://dnd.su` как источника (решение 2026-12-31).
- `tools/dndsu_import.py` импортировал 4387 страниц (524 заклинания, 901 предмет, 2673 монстра, 80 народов, 16 классов, 87 предысторий, 105 черт, статья состояний) в `data/rpg/*`: итог 528 заклинаний, 929 предметов, 2675 монстров, 87 народов/подрас, 21 класс, 121 подкласс, 86 предысторий, 105 черт (`feats.json`), 20 состояний, прогрессия 1–20 с ячейками новых кастеров; `manifest.json` `content_version` 2.0.0, источник `dnd.su` snapshot-2026-12-31.
- Загрузчик и игровые сервисы адаптированы (13 каталогов, 4096 записей, обобщённый `spell_state`, импортированные зелья/монстры/профили); тест `tests/test_dndsu_import.gd` 106; полный прогон 44 набора — 11374 passed, 0 failed; `dndsu_import.py --check` exit 0.
- Остатки — TD-48 (уточнение эвристик/полных текстов, исполняемые фичи/подклассы, feats/магические предметы в UI, выбор монстров бестиария).

## Этап 40 (2027-01-01): оставшиеся 9 хоумбрю-классов играбельны

- Все 15 хоумбрю-классов dnd.su (36 классов/241 подкласс в каталогах) стали играбельными: 30 хоумбрю-способностей (class_abilities.json 40), 20 классов в генераторе/призыве/бою/визуале (docs/HOMEBREW_CLASSES.md §11, docs/HERO_GENERATION.md §8, docs/GACHA_SUMMON.md этап 40). Новых типов эффектов не вводилось; исполняемые фичи 2–20 уровней/подклассов остаются справочным слоем (TD-52/TD-43).
