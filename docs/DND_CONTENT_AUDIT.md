# DND_CONTENT_AUDIT — аудит DND_Master_AI и подготовка интеграции

**Дата:** 2026-12-31  
**Проект-приёмник:** INFINITE TOWER: Summoner's Path (`maxnemolist/Infinite-Tower`, ветка `feature/character-autonomy-foundation`, HEAD `6a4cc91`).  
**Источник:** `maxnemolist/DND_Master_AI`, публичный репозиторий, ветка `main`, HEAD `1e53c8145c3c1e5c41677facbf25a8d0b0feada3` (12.12.2026).  
**Локальная копия для runtime-БД:** `D:\project\DND_Master_AI_github2` (без `.git`; использована только для чтения SQLite; изменения не вносились).  
**Статус:** аудит завершён; игровой код INFINITE TOWER, сохранения, боевая система и DND_Master_AI не изменялись. Массовая реализация не начиналась.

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
| `bot/` | 66 | Discord/VK-бот, команды, представления, пайплайн действий |
| `ai/` | 33 | Промпты и клиенты LLM, генерация NPC/мира/сюжета, интерпретатор действий |
| `db/` | 16 | SQLAlchemy-модели, миграции, репозитории SQLite |
| `memory/` | 11 | Память кампании: окно, суммаризация, семантика, guard-правила |
| `world/` | 9 | Локации, NPC, взаимодействия, сюжетные арки, мутации мира |
| `tests/` | 66 | Автотесты Python (в рамках аудита не запускались) |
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
- В БД есть пользовательские тексты, имена, ID VK/Discord, портреты/сгенерированные материалы. **Переносить их в INFINITE TOWER нельзя** без отдельного разрешения владельца; в аудите не выгружались и не копировались.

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

Происхождение и права на ассеты не подтверждены; для INFINITE TOWER они не используются.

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

- `engine/character/progression.py`: 20 XP-порогов (уровень 2 — 300, …, 20 — 355 000), 20 значений proficiency bonus (2…6), формула HP по hit die и CON, ASI-уровни `{4,8,12,16,19}` (+ Fighter 6/14, Rogue 10).
- `engine/spells.py`: 3 таблицы ячеек заклинаний на 20 уровней (полный кастер, полукастер, Warlock).
- `app/character_builder.py`: 9 мировоззрений (alignments), 4 метода генерации характеристик, маппинг 13 языков, 8 собственных предысторий, 13 PHB-предысторий.
- `engine/npc_archetypes.py`: 20 нарративных архетипов; `engine/atmospheres.py`, `engine/arc_recipes.py`, `engine/objective_matchers.py` — сюжетные/нарративные таблицы.

---

## 3. Подтверждённое происхождение и лицензии

### 3.1. Что подтверждено

1. **`REALMAI_LICENSE`** — MIT License, `Copyright (c) 2026 CocoLng`. Это лицензия upstream-проекта **RealmAI Engine** (`REALMAI_UPSTREAM_README.md` ведёт на `CocoLng/RealmAI-Engine`). GitHub API определяет лицензию репозитория как MIT по этому файлу.
2. **Собственные файлы DND_Master_AI** (VK-адаптер, `app/character_builder.py`, `docs/*`, часть `engine/character/classes.py`, `races.py`, `npc_library.py`, тесты) не имеют отдельного файла лицензии и уведомления об авторстве; MIT-заголовок от CocoLng относится к upstream. Для переноса кода нужна юридическая проверка и сохранение MIT-уведомления; для INFINITE TOWER мы всё равно пишем независимый GDScript-код.
3. **`campaign.db`, `data/realmai.db`, `backups/`, ассеты, `.env`** — локальные пользовательские/runtime-данные, в Git отсутствуют; права на них не подтверждены, перенос запрещён без отдельного разрешения. `.env` не читался.
4. **Каталоги рас/классов/заклинаний/предметов** находятся в Python-коде, а не в отдельном датасете; в репозитории **нет** файлов OGL, SRD, CC-BY или иных лицензий на D&D-контент.

### 3.2. Классификация данных по происхождению

| Категория | Где | Происхождение (подтверждено кодом/комментариями) | Лицензионный статус | Можно ли переносить в INFINITE TOWER |
|---|---|---|---|---|
| Код upstream RealmAI | `engine/`, `ai/`, `memory/`, часть `bot/` | CocoLng/RealmAI, MIT | MIT (нужно сохранять copyright/notice) | Идеи и алгоритмы — да (своя реализация); код — только с MIT-атрибуцией и проверкой |
| Собственные модификации DND_Master_AI | `app/character_builder.py`, VK-адаптер, `main.py` | maxnemolist / производные | Отдельной лицензии нет; GitHub показывает MIT по `REALMAI_LICENSE` | Требует подтверждения владельца; безопаснее — самостоятельная реализация |
| SRD-подобные формулы/таблицы | `abilities.py`, `dice.py`, `progression.py`, `conditions.py`, `skill_check.py`, часть `spells.py` | Комментарии: «SRD 5e formula/table»; часть данных может быть SRD 5.1/5.2 | В репо нет текста OGL/CC; нельзя подтвердить, что набор ограничен SRD | **Только после проверки лицензии**; безопасно переписать формулы самостоятельно и не копировать тексты |
| PHB-помеченные данные | 9 рас PHB, 12 классов PHB, 13 предысторий, 35 оружий, подклассы | `SOURCE_GROUPS`/комментарии: PHB; часть SRD, часть — только книги | Книги WotC; не всё свободно; нужна проверка применимой SRD-лицензии | Не копировать названия/описания/особенности без подтверждения; создать оригинальные аналоги |
| Данные из сторонних книг | 22 MPMM, 7 Theros, 6 Spelljammer, 4 Ravnica, 4 Eberron, 2 Critical Role, Tasha-классы | Явные метки источников в `SOURCE_GROUPS` | Product Identity/торговые марки, не SRD | **Не переносить** |
| dnd.su каталог | 73 расы, 14 классов и др. | Комментарии: «Extended catalog from dnd.su», «Anything not listed falls back to dnd.su (UA, Midgard, Planeshift)»; Homebrew | Неизвестная лицензия, переводы, Homebrew | **Не переносить** без письменного подтверждения |
| Пользовательские БД | `campaign.db`, `data/realmai.db`, `backups/` | Пользовательские кампании, персонажи, NPC, сообщения | Личные/пользовательские данные; в Git отсутствуют | **Не переносить** (и не публиковать) |
| Ассеты | `data/illustrations`, `character_portraits`, `adventures` | Сгенерированные/загруженные/пользовательские | Не подтверждено | **Не переносить** |
| AI-промпты/тексты | `ai/prompts/*` | Авторские/upstream | В составе MIT-кода, но зависят от LLM | Не обязательны; LLM не используется в INFINITE TOWER |

### 3.3. Практический вывод по лицензиям

- **Нельзя** автоматически импортировать `Race`/`CharacterClass`/`SUBCLASS_FEATURES`/`SPELL_CATALOG`/`ITEM_CATALOG`/`npc_library` в INFINITE TOWER: даже если часть данных происходит из SRD, в источнике нет лицензионного манифеста, а значительная часть (dnd.su, PHB, MPMM и др.) заведомо не является SRD.
- **Можно** использовать DND_Master_AI как **референс архитектурных идей** (детерминированные правила, d20-проверки, модель условий, отношения, квестовые цели, downtime) и писать собственную реализацию.
- Для любых будущих SRD-заимствований нужно: определить точную редакцию SRD, приложить текст лицензии/атрибуцию (например, CC-BY-4.0, если применимо), вести `data/rpg/LICENSE_MANIFEST.md` с источником каждой записи и проверять это тестом/ревью. Это не юридическая консультация; спорные случаи согласуются с владельцем.

---

## 4. Карта соответствия с INFINITE TOWER

### 4.1. Текущие модели INFINITE TOWER

| Компонент | Фактическое состояние |
|---|---|
| `HeroContentLoader` | Загружает `data/heroes.json` (`schema_version=1`): `id, name, class, rarity, hp, attack, defense` + обязательный блок `life`; нормализует `level=1, max_hp=hp, alive=true, xp=0`; fallback-отряд в коде при ошибке |
| `CharacterLifeModel` | `life`: `personality` (9 traits, 7 values, bio, strengths, weaknesses, preferences), `state` (7 шкал 0..100), `goals` (до 5), `memories` (до 20), `relationships` (до 8, 6 измерений); строгая валидация |
| `CharacterLifeService` | Детерминированные события (`battle_victory/defeat`, `commander_praise/unfair`, `rest`, `shared_training`), память, отношения, `adjust_trait` |
| `CharacterDecisionService` | Детерминированный выбор цели в бою по чертам, состоянию, раненым союзникам, приказу, негативной памяти и связи; возвращает причину/оценки |
| `BattleManager` | Полуавтоматический бой по тикам (`turn_interval`), копия отряда, `hp/attack/defense`, разброс урона, события, правила из `data/battle_rules.json`; без AC, d20, навыков, заклинаний, классов |
| `GameSession` | Загрузка/создание профиля, сохранение, применение результата боя, события личности, уведомления |
| `SaveManager` | `version=1`, `schema_version=1`, метаданные (`profile_id, revision, base_revision, client_id, operation_id, updated_at`), строгая валидация героев и `life`, backup/rollback, legacy v1 |
| `data/heroes.json` | 5 героев: id/name/class/rarity/hp/attack/defense + `life` (индивидуальные профили) |
| `data/battle_rules.json` | Тик, лимиты, разбросы, параметры и имена врагов, награда |
| `scripts/core/game.gd`, `scripts/input/input_adapter.gd` | UI-контроллер, команды кнопок, журнал с причинами решений |

### 4.2. Карта соответствия

| DND_Master_AI | INFINITE TOWER | Решение |
|---|---|---|
| `Race` (118) + `RACIAL_FEATURES` | Нет RPG-профиля; `class` — просто строка «Воин/Лучник/…» | **Разработать заново:** 3–5 оригинальных народов, собственные названия/особенности; не переносить 118 рас |
| `CharacterClass` (31) + `CLASS_FEATURES` | 5 текущих архетипов: Воин, Лучник, Маг, Поддержка, Страж | **Сопоставить 5 архетипов** с собственными классами; PHB/dnd.su каталог не использовать |
| `SUBCLASS_FEATURES` (14) | Нет | **Разработать позже:** по 1 специализации на класс, оригинальные названия/способности |
| `BACKGROUNDS`/`PHB_BACKGROUNDS` | Нет | **Разработать 2–3 оригинала** для вертикального среза |
| 6 характеристик + модификатор + standard array/point buy | Нет; бой использует `hp/attack/defense` | **Взять концепцию** (своя реализация в GDScript); хранить в `rpg.ability_scores`; боевые поля пока сохранить для совместимости |
| 18 навыков + `SKILL_ABILITY` + DC-тиры | Нет | **Взять концепцию**; для среза — 6 ключевых навыков; добавить проверки для исследования/социалки позже |
| Владения/языки/инструменты | Нет | **Спроектировать проще:** владение оружием/бронёй/навыками как теги; языки — строки/теги |
| Feats (нет каталога) | Нет | **Не копировать:** черты появятся как часть прогрессии/целей позже |
| 68 заклинаний | Нет | **Разработать 4–6 оригинальных** для среза; не копировать тексты/названия |
| 28 предметов / 35 оружий / 15 броней | Нет | **Разработать 5–8 оригинальных предметов**; структуру полей можно взять как ориентир |
| 29 NPC-архетипов + стат-блоки | Враги процедурные из `battle_rules.json` (3 имени) | **Ориентир по структуре:** 3 монстра для среза на основе уже существующих «Пещерный зверь», «Теневой охотник», «Страж руин» |
| 33 состояния | Нет | **Разработать 3–5 простых состояний** под полуавтоматический бой |
| `engine/combat.py` (d20, ходы, AC, save, concentration) | Тиковый полуавтоматический бой | **Не переносить движок:** адаптировать отдельные концепции (AC, d20-проверки, состояния) как надстройку; сохранить текущий бой |
| `progression.py` (XP, proficiency, HP) | Есть только `level/xp` в профиле, без прогрессии | **Спроектировать собственную прогрессию** с data-driven таблицами; не копировать таблицы без проверки SRD |
| `app/relationships.py` (score −100..100, disposition, reputation) | Мощная `CharacterLifeModel.relationships` (6 измерений, направленные) | **Не дублировать:** модель INFINITE TOWER богаче; идею band-лейблов/репутации можно добавить в UI |
| `app/quest_progress.py` (4 типа целей) | `life.goals` (только хранение/валидация) | **Использовать идею измеримых целей** (defeat/collect/arrive/talk) для TD-31, реализовать на GDScript/событиях |
| `app/downtime.py` (база, тренировки) | Нет | **Использовать идею** для TD-32: занятия, тренировки, отдых, журнал событий |
| `memory/*`, `ai/*`, `npc_ai/*` | Детерминированные правила, без LLM | **Не переносить** LLM-зависимый слой; идеи памяти/целей брать только как концепцию |
| `db/*` и SQLite-схемы | JSON + `SaveManager` | **Не переносить БД**; own JSON-каталоги и версионируемые сохранения |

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

### Можно использовать практически без изменений (как концепцию/структуру, не копируя контент)

- Идея **детерминированного ядра** и разделения «правила считает код, текст — отдельно».
- **Модель способностей/навыков**: 6 характеристик, модификатор, proficiency bonus, связь 18 навыков с характеристиками.
- **Структура DC-проверок** и 6-уровневый результат (критический провал … критический успех) для исследования/социалки.
- **Классы как наборы тегов**: hit die, спасброски, владения, доступ к навыкам/заклинаниям.
- **Структура предметов**: тип, вес, цена, редкость, свойства оружия/брони, mastery-подобные теги.
- **Структура стат-блока NPC**: tier, attacks, behavior profile, signature abilities, phases/legendary — как ориентир для будущих монстров.
- **Идеи `relationships.py` (band-лейблы, репутация), `quest_progress.py` (измеримые цели), `downtime.py` (база/тренировки)** — для TD-31/TD-32 без копирования кода.

### Требует преобразования

- Python-каталоги → собственные JSON-каталоги с оригинальными названиями/описаниями и строгой схемой (см. раздел 7).
- Классовые/расовые особенности → `Feature`/`Effect`-структуры с ограниченным whitelist эффектов; только те, что реально поддержит полуавтоматический бой.
- Заклинания/состояния → действия и эффекты `BattleManager`/`CharacterDecisionService`, без полного d20-движка.
- Прогрессия → собственные таблицы и правила в `data/rpg/progression.json` + тесты; не копировать точные таблицы без проверки лицензии.
- Боевые проверки → отдельный доменный сервис проверок (d20/преимущество) для исследования и способностей, но не замена текущего боя.

### Нужно разработать самостоятельно

- Оригинальные народы, культуры, классы, специализации, предыстории, способности, заклинания, предметы, монстры, состояния, мир, фракции и локации.
- RPG-профиль героя, его сериализацию, миграции и отображение в UI.
- Связь RPG-профиля с `CharacterDecisionService` и `BattleManager` без поломки текущего боя.
- Прогрессию (XP/уровни/способности) и баланс.
- Контентный манифест лицензий/источников.

### Что придётся расширить в существующих моделях

- `data/heroes.json` и `HeroContentLoader` — блок `rpg` + ссылки на каталоги.
- `SaveManager` — валидация `rpg`, версия схемы/миграция (рекомендуется `schema_version=2` с явной миграцией legacy v1).
- `CharacterDecisionService` — учёт класса/способностей/ресурсов через `DecisionContext`.
- `BattleManager` — опциональные AC/способности/состояния, но с сохранением текущих полей и поведения по умолчанию.
- `GameSession` — начисление XP/прогресс, события RPG-профиля.
- `game.gd` — отображение класса/расы/способностей и отдельного блока личности; не смешивать.

### Механики D&D, которые не подходят текущему игровому процессу

- Полный пошаговый d20-бой с сеткой, 6-секундными раундами, opportunity attacks и полным reaction-движком — заменять полуавтоматический бой нельзя без решения владельца.
- Мультиклассирование, полные таблицы ячеек 1–20, все 118 рас и 31 класс — избыточно и лицензионно рискованно.
- Постоянная смерть/death saves как необратимая потеря — запрещено текущими правилами.
- Обязательный LLM-нарратор/облако — противоречит offline-first.
- Точные описания/имена заклинаний, классов, богов, миров D&D — не использовать.

---

## 6. Архитектурные риски

| Риск | Влияние | Митигация |
|---|---|---|
| Лицензионное загрязнение из dnd.su/PHB/MPMM | Высокое: нельзя публиковать/распространять игру | Не импортировать; собственные данные; `LICENSE_MANIFEST.md`; ревью каждой записи |
| Нет подтверждения происхождения SRD-части | Среднее/высокое | Считать «требует проверки»; при использовании SRD — точная лицензия и атрибуция |
| Смешение RPG-профиля и `life` | Среднее: характер начнёт зависеть от класса | Отдельные вложенные объекты `life` и `rpg`, отдельные валидаторы; связь только через `DecisionContext` |
| Поломка сохранений | Высокое | Аддитивные поля, `schema_version`, миграции, legacy-тесты |
| Поломка текущего боя | Высокое | Не заменять `BattleManager` целиком; опциональные поля и отдельные этапы; регрессионные тесты |
| Дублирование правил (JSON + код + UI) | Среднее | Один источник — каталоги; формулы — в доменных сервисах; UI только отображает |
| Раздувание каталогов | Среднее | Минимальный вертикальный срез; расширение по мере механик |
| Несоответствие D&D-правил и полуавтоматического темпа | Среднее | Адаптировать только нужные концепции; не тащить весь движок |
| Python → GDScript | Среднее | Не портировать код 1:1; писать идиоматичный GDScript с тестами |
| Runtime-зависимость от DND_Master_AI | Высокое | Запрещена: только автономные JSON-каталоги INFINITE TOWER; конвертеры — офлайн-инструменты, не runtime |
| Персональные данные в БД/ассетах | Высокое | Не копировать `campaign.db`, `data/realmai.db`, портреты, иллюстрации, приключения |
| Производительность загрузки больших каталогов | Низкое/среднее | Ленивая загрузка по требованию, кэш, валидация при импорте/тестах |

---

## 7. Предлагаемая структура контента

### 7.1. Каталоги

Не копировать структуру `data/dnd/` из DND_Master_AI; вести собственные каталоги в `data/rpg/` (название подчёркивает оригинальность мира; при желании можно использовать `data/rpg/` как замену предварительной `data/dnd/` из интеграционного дизайна):

```text
data/
  heroes.json                 # существующий: 5 героев + life + новый rpg
  battle_rules.json           # существующий
  rpg/
    manifest.json             # версии каталогов, источники/лицензии, список файлов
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
- **Общие поля:** `id`, `name`, `description` (оригинальный текст), `tags`, опционально `source`/`license` (в манифесте); никаких скопированных описаний.
- **Ссылки:** только по ID (`class_id`, `race_id`, `spell_ids`, `skill_ids`, `condition_ids`), без вложенных дубликатов.
- **Эффекты:** ограниченный whitelist типов (`skill_bonus`, `damage_bonus`, `heal`, `condition_apply`, `action_grant`, `resource_grant`, `choice` и т.п.), валидируемые загрузчиком; механика в доменных сервисах, не в JSON-строках.
- **Версионирование:** `schema_version` у каждого каталога + `manifest.json` с `content_version`, перечнем файлов и лицензий; при несовместимом изменении — новая версия + миграция/конвертер, старые ID не удалять без плана.
- **Локализация:** `name`/`description` можно вынести в `name_key`/`description_key` при появлении языков; на старте — русский текст в данных, UI не хардкодит списки.

### 7.3. Загрузчики и валидаторы

- `scripts/infrastructure/rpg/rpg_catalog_loader.gd` — читает `data/rpg/manifest.json` и каталоги, проверяет `schema_version`, типы, диапазоны, уникальность ID, допустимые теги эффектов, кросс-ссылки (класс → навыки/заклинания/предметы; подкласс → класс; герой → существующие ID), лимиты размеров; возвращает типизированные словари/ошибки с путём и ID записи.
- `scripts/domain/rpg/...` — доменные модели/валидаторы (например, `RpgProfileModel`), без файловой системы/UI.
- `HeroContentLoader` расширяется загрузкой `rpg`-блока героя и проверкой ссылок через каталог.
- `SaveManager` валидирует `rpg` как отдельный блок, не смешивая с `life`; `rpg` может отсутствовать у legacy-героев (тогда `null`/дефолт и явная миграция при первом назначении).
- **Конвертеры** (если понадобятся) — только офлайн-скрипты в `tools/` (Python/Godot), которые создают черновик JSON, но не входят в runtime и не запускаются игрой. Каждый конвертер обязан писать `manifest` с источником/лицензией; данные без подтверждённой лицензии не попадают в `data/rpg/`.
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
| Прогрессия (`progression.json`) | 1–5 уровни | XP-пороги, proficiency bonus, ASI-уровень, слоты для 2 кастеров — собственные значения |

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
| Каталоги + загрузчик/валидатор | 8–10 JSON + 2–3 GDScript-модуля + 1–2 тестовых набора | M | утверждение владельцем минимального среза и лицензионной политики | раздувание каталога, лицензии |
| RPG-профиль и сохранения | 2–3 доменных/инфраструктурных модуля, миграция SaveManager, тесты | M | этап 1, решение по schema v2 | поломка legacy-сейвов |
| Прогрессия | 1 JSON + доменный сервис + тесты | M | этап 2 | баланс, совместимость с `level/xp` |
| Боевая адаптация | изменения `BattleManager`/`CharacterDecisionService`, 2–3 итерации | L | этапы 2–3 | регрессии боя, переусложнение правил |
| Предметы/экипировка | 1 JSON + инвентарь + UI/сохранения | M/L | этапы 2, 4 | дублирование `attack/defense` и предметных бонусов |
| Мир/гильдия | контент + сервисы TD-31/32 | L | этапы 1–5 | расползание объёма, задержка основного backlog |

**Блокеры и решения владельца:**

- Утвердить минимальный вертикальный срез и **не использовать** данные DND_Master_AI без подтверждённой лицензии; при желании использовать SRD — подтвердить редакцию и лицензию.
- Установить/разрешить export templates и Android SDK/JDK для платформенных этапов (сейчас заблокировано).
- Слияние PR #1 и PR #2 и порядок дальнейших веток.

---

## 11. Итоговые выводы

1. **Готового переносимого датасета в DND_Master_AI нет:** каталоги захардкожены в Python; JSON-каталогов и SQLite-справочников нет; SQLite-базы — пользовательские runtime-данные.
2. **Основная ценность DND_Master_AI — архитектурные идеи и структура правил**, а не контент для копирования.
3. **Лицензионный статус D&D-каталогов не подтверждён:** MIT относится к upstream RealmAI; OGL/SRD/CC-файлов нет; значительная часть данных — PHB/MPMM/Theros/Spelljammer/Ravnica/Eberron/Critical Role/Tasha и dnd.su/Homebrew. Массовый перенос запрещён до проверки.
4. **Для INFINITE TOWER рекомендуется:** собственные `data/rpg/*` каталоги, оригинальный мир и контент, минимальный вертикальный срез (3 народа, 5 классов, 6 навыков, 4 заклинания, 6 предметов, 3 монстра), отдельный `rpg`-блок героя рядом с `life`, версионируемые сохранения и поэтапная интеграция без замены полуавтоматического боя.
