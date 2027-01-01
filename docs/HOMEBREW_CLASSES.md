# ХОУМБРЮ-КЛАССЫ dnd.su (этап 39)

**Статус:** реализован полный проверяемый срез (ветка `feature/homebrew-classes`, PR #49; база `main` @ `849ef67`). **Актуально на этапе 40:** все 15 хоумбрю-классов играбельны (ветка `feature/homebrew-classes-2`, PR #50; см. §11).
**Дата:** 2027-01-01.
**Связанные документы:** `docs/RPG_CONTENT_SLICE.md` (§10), `docs/HERO_GENERATION.md`, `docs/GACHA_SUMMON.md`, `docs/RPG_COMBAT_ADAPTATION.md`, `docs/PLACEHOLDER_ASSETS.md`, `docs/BALANCE_PASS.md` (§15), `docs/ECONOMY_SIM.md` (§13), `docs/DEVELOPMENT_LOG.md`, `docs/TECHNICAL_DEBT.md` (TD-52).

## 1. Задача и источник

Владелец разрешил брать информацию с `https://dnd.su` и потребовал добавить хоумбрю-классы персонажей из раздела «Классы Homebrew» (`/homebrew/class/...`) в каталоги и сделать часть из них полноценными играбельными классами INFINITE TOWER.

- **Источник:** 15 страниц `/homebrew/class/...` (список `/homebrew/class/`, robots.txt разрешает обход; sitemap содержит 12 из 15 адресов, поэтому основной источник обнаружения — страница-список, sitemap — резерв). HTML-кэш хранится **вне репозитория**.
- **Вежливый обход:** последовательная загрузка хоумбрю-страниц (`get_many_polite`) с паузой не менее **1.0 с** между сетевыми запросами и прежним понятным `User-Agent` (`ITDS-Content-Import/1.0`); одиночные запросы (`Cache.get`) также выдерживают паузу; картинки/шрифты/вложения не скачиваются; `--no-network` работает только по кэшу, `--check` ничего не пишет.
- **Права:** в `manifest.json` добавлен отдельный источник `dnd.su homebrew` (`repository: https://dnd.su/homebrew/class/`, `commit: snapshot-2026-12-31`) с фиксацией решения владельца, границ использования и того, что права хоумбрю-авторов остаются за ними; описания — краткие справочные выдержки, не runtime-зависимость.

## 2. Импорт (`tools/dndsu_import.py`)

Расширены существующие `--cache-dir`, `--no-network`, `--check`, `--snapshot-date`; формат вывода — те же `data/rpg/*.json` + `manifest.json`, `content_version` 2.1.0, `schema_version` 1.

- **Обнаружение:** `discover_homebrew_class_paths` читает `/homebrew/class/` (ссылки `/homebrew/class/<n>-<slug>/`), при отсутствии списка — нормализует адреса из `sitemap.xml` (`_` → `-`).
- **Класс (`parse_homebrew_classes`):** `id` = `class_<slug>` (например `class_alchemist`, `class_blood_hunter`, `class_the_lingering_soul`), `name` (из `card-title` / `h1`), `description` (первый содержательный абзац без дисклеймеров издательств, иначе краткая справка), `hit_die` (из «Кость Хитов/хитов», fallback-таблица), `saving_throws` (1–2 из «Спасброски»), `skill_choices` (`choose` + `options` по 18 навыкам и алиасам dnd.su), `proficiencies` (`armor_light/medium/heavy`, `shield`, `weapons_simple/martial`), **`starting_equipment`** (выдержка из «СНАРЯЖЕНИЕ»), **`feature_table`** (20 уровней: `{level, features[]}` из классовой таблицы; подзаголовочные строки таблицы уровней ячеек магуса и прочие таблицы без «Уровень»/«Умения» отбрасываются), **`source_url`** (`https://dnd.su/homebrew/class/...`), теги **`dndsu` + `homebrew`**.
- **Подклассы (`parse_homebrew_subclasses`):** из меню `li[data-parent]` страниц классов; исключаются групповые заголовки, «Список заклинаний/Бомб/…», «Варианты …», «Использование …», «Чудовищные …», «Псионические …», «ОПЬЯНЕНИЕ», «Руны/О Рунах/Чертежи/Пайки»; id `subclass_<класс>_<anchor>`; `ability_ids: []`, `tags: ["dndsu","homebrew"]`, `source_url` с якорем; дубли меню дедуплицируются, коллизии id получают суффикс.
- **Играбельные классы (`HOMEBREW_PLAYABLE`):** для 6 классов импортер проставляет `ability_ids` (сигнатурные способности из `class_abilities.json`) и, для кастеров, `spellcasting_ability` + адаптированный `spell_ids` (только существующие заклинания уровня 0–1 из `spells.json`, проверяется при сборке). Остальные 9 хоумбрю-классов импортируются справочно (`ability_ids: []`, без кастера).
- **Прогрессия:** для 3 играбельных кастеров в `progression.json` добавлены ячейки по уровням 1–20 (см. §4); `class_mage`/`class_support` и официальные кастеры не менялись.
- **Идемпотентность:** записи с тегом `dndsu` пересобираются из кэша; базовые записи без `dndsu` (включая 5 классов, 3 подкласса и 10 базовых способностей) сохраняются байт-в-байт; повторный запуск даёт те же байты (`--check` exit 0).

### Загрузчик и схема (`scripts/infrastructure/rpg/rpg_catalog_loader.gd`)

- `classes`: добавлены необязательные поля `starting_equipment` (строка), `feature_table` (1–20 уровней, уровни уникальны и возрастают, `features` — до 12 непустых строк), `source_url`.
- `subclasses`: добавлено необязательное `source_url`.
- Для классов с тегом **`homebrew`** допускаются 1–2 спасброска (у «Неупокоенной души» в источнике только Телосложение) и пустые `proficiencies` (в источнике «Доспехи: Нет», «Оружие: Нет»); базовые/официальные классы остаются строгими (ровно 2 спасброска, ≥1 владение).
- Новый эффект **`self_damage`** (`amount` 1..50) допустим **только** в `class_abilities` (`CLASS_ABILITY_ONLY_EFFECTS`); вне каталога способностей отклоняется.
- `tags` не ограничены списком; теги `homebrew`/`dndsu` валидируются как уникальные непустые строки.

## 3. Состав каталогов после этапа 39

| Каталог | Было (этап 35) | Стало | Примечание |
|---|---:|---:|---|
| `classes.json` | 21 | **36** | 5 базовых + 16 официальных dnd.su + **15 хоумбрю** (все с тегами `dndsu`+`homebrew`, `source_url`, `feature_table` 20 уровней) |
| `subclasses.json` | 121 | **241** | 3 базовых + 118 официальных + **120 хоумбрю** подклассов/архетипов/орденов/традиций |
| `class_abilities.json` | 10 | **22** | 10 базовых + **12 сигнатурных способностей** 6 играбельных хоумбрю-классов |
| `progression.json` | 20 уровней | 20 уровней | добавлены ячейки `class_shaman`, `class_stargazer`, `class_magus` (все 20 уровней) |
| `manifest.json` | 3 источника, `content_version` 2.0.0 | **4 источника**, `content_version` **2.1.0** | добавлен `dnd.su homebrew` |
| остальные каталоги | — | без изменений | `spells` 528, `items` 929, `monsters` 2675, `races` 87, `backgrounds` 86, `conditions` 20, `feats` 105 |

### Импортированные 15 хоумбрю-классов (снимок этапа 39; колонка «Играбельный» актуализирована в §11 — играбельны все 15)

| id | Название | Подклассов | Играбельный |
|---|---|---:|---|
| `class_alchemist` | Алхимик | 11 | **да** |
| `class_blood_hunter` | Кровавый охотник | 4 | **да** |
| `class_shaman` | Шаман | 4 | **да** |
| `class_warlord` | Воевода | 12 | **да** |
| `class_stargazer` | Звездочёт | 4 | **да** |
| `class_magus` | Магус | 7 | **да** |
| `class_mystic` | Мистик | 6 | справочно (backlog TD-52) |
| `class_jaeger` | Егерь | 5 | справочно (backlog TD-52) |
| `class_runekeeper` | Хранитель рун | 6 | справочно (backlog TD-52) |
| `class_savant` | Савант | 9 | справочно (backlog TD-52) |
| `class_alternate_barbarian` | Альтернативный Варвар | 17 | справочно (backlog TD-52) |
| `class_alternate_fighter` | Альтернативный Воин | 7 | справочно (backlog TD-52) |
| `class_alternate_monk` | Альтернативный монах | 7 | справочно (backlog TD-52) |
| `class_alternate_rogue` | Альтернативный Плут | 18 | справочно (backlog TD-52) |
| `class_the_lingering_soul` | Неупокоенная душа | 3 | справочно (backlog TD-52) |

> Для «Альтернативного Воина» меню источника перечисляет 7 архетипов (Витязь, Капитан, Мастер боя, Мистический рыцарь, Ронин, Странствующий рыцарь, Стрелок); прочие заголовки на странице не входят в меню архетипов и не импортируются. Для «Альтернативного Плута» из 19 пунктов меню исключён «Список Бомб» (не подкласс).

## 4. Шесть играбельных хоумбрю-классов (исторический срез этапа 39; актуальный состав — все 15 в §11)

Для каждого класса в `data/rpg/class_abilities.json` добавлены 2 сигнатурные способности (`min_level: 1`), в `data/hero_generator.json` — шаблон (статы, приоритет характеристик, пулы оружия/брони/безделушек, заклинания/способности), в `data/rpg/classes.json` (через импортер) — `ability_ids` и (для кастеров) список заклинаний.

| Класс | Кость хитов | Спасброски | Шаблон генератора (HP/атака/защита) | Приоритет характеристик | Колдовство |
|---|---|---|---|---|---:|
| Алхимик (`class_alchemist`) | 1d6 | DEX, INT | 92 / 21 / 4 | INT, DEX, CON, WIS, CHA, STR | нет |
| Кровавый охотник (`class_blood_hunter`) | 1d10 | DEX, INT | 122 / 23 / 6 | DEX, INT, CON, STR, WIS, CHA | нет |
| Шаман (`class_shaman`) | 1d8 | WIS, CHA | 96 / 18 / 5 | WIS, CHA, CON, DEX, INT, STR | WIS |
| Воевода (`class_warlord`) | 1d8 | WIS, CHA | 112 / 21 / 6 | CHA, STR, CON, WIS, DEX, INT | нет |
| Звездочёт (`class_stargazer`) | 1d8 | WIS, CHA | 90 / 20 / 4 | WIS, CHA, INT, DEX, CON, STR | WIS |
| Магус (`class_magus`) | 1d10 | CON, INT | 110 / 24 / 6 | INT, DEX, CON, STR, WIS, CHA | INT |

### Сигнатурные способности (адаптации к боевой модели среза)

| Способность | Класс | Активация / применений | Эффекты (allowlist каталога) | Боевой смысл |
|---|---|---|---|---|
| `ability_alchemist_acid_bomb` «Кислотная бомба» | Алхимик | action / 2 | `damage_bonus 2d6` | база обычной атаки + 2d6 по выбранной цели (кислота/взрыв), расходует действие |
| `ability_alchemist_healing_salve` «Целебная мазь» | Алхимик | action / 2 | `heal 1d8` | лечит себя на 1d8 при HP ≤ 50% |
| `ability_blood_hunter_crimson_rite` «Алый обряд» | Кровавый охотник | action / 2 | `self_damage 4`, `damage_bonus 2d6` | платит 4 HP (не ниже 1 HP — цена не убивает), наносит базу атаки + 2d6 |
| `ability_blood_hunter_blood_curse` «Проклятие крови» | Кровавый охотник | bonus_action / 1 | `condition_apply: condition_frightened` | враг получает «Испуг» (помеха атак, 10 раундов); бонусное действие |
| `ability_shaman_healing_totem` «Целебный тотем» | Шаман | action / 2 | `heal 1d6` | лечение себя 1d6 при HP ≤ 50% |
| `ability_shaman_spirit_ward` «Дух-хранитель» | Шаман | bonus_action / 2 | `condition_apply: condition_shielded` | «Под защитой» (+2 к защите, 10 раундов) на себя |
| `ability_warlord_command_strike` «Приказ: удар» | Воевода | bonus_action / 1 | `action_grant: extra_action` (1) | дополнительная атака в этот же ход (как «Рывок действия»), затем обычная атака |
| `ability_warlord_tactical_stance` «Тактическая стойка» | Воевода | passive | `defense_bonus 2` | +2 к эффективной защите героя |
| `ability_stargazer_fate_seal` «Печать судьбы» | Звездочёт | action / 2 | `condition_apply: condition_frightened` | контроль: враг получает «Испуг» (помеха атак, 10 раундов) |
| `ability_stargazer_astral_ward` «Звёздный оберег» | Звездочёт | bonus_action / 2 | `condition_apply: condition_shielded` | «Под защитой» (+2 к защите, 10 раундов) на себя |
| `ability_magus_arcane_strike` «Тайный выпад» | Магус | action / 2 | `damage_bonus 2d6` | база обычной атаки + 2d6 по выбранной цели |
| `ability_magus_runic_ward` «Рунная защита» | Магус | passive | `defense_bonus 1` | +1 к эффективной защите героя |

**Обобщение боевого runtime (этап 39):**

- `BattleManager._process_round`: бонусная/свободная способность (результат `1`) больше не блокирует action-заклинание в тот же ход — после неё герой может применить атакующее/бафф/контроль-заклинание (действие расходуется им); при `rpg_conditions_enabled=false` способности с `condition_apply` пропускаются решением (`conditions_enabled` в контексте), герой выбирает атакующую/доп.-атаку, а не «застревает».

- `RpgCombatService.ability_state` дополнительно нормализует `condition_apply` (состояние из каталога `conditions` + цель: `self` — только `defense_bonus`, `enemy` — `attack_advantage/attack_disadvantage`; смешанные/невалидные не подключаются) и включает список `SUPPORTED_ABILITY_IDS`/`PASSIVE_ABILITY_IDS` новыми id.
- `CharacterDecisionService.choose_rpg_ability`: именные ветки базовых классов сохранены без изменений; после них обобщённый выбор: лечение (любая способность с `heal` при HP ≤ 50%) → контроль врага (`condition_apply` на enemy) → бафф защиты (`condition_apply` на self) → доп. действие (`action_grant extra_action`) → атакующая способность (`damage_bonus`; при `self_damage` требуется HP > цены и > 25%). Детерминированный порядок id.
- `BattleManager._process_rpg_ability`: вместо жёсткого списка id обрабатывает эффекты каталога — `action_grant` (доп. атака; событие `ability_used`, затем `hero_attack`), `heal` (лечение), `damage_bonus` (база атаки + кубик по цели, событие `ability_used` с `damage`/`target_hp`; при `self_damage` — `self_damage` в событии и списание HP с полом 1), `condition_apply` (наложение состояния через `_apply_condition`; повторно на активную цель/себя не тратится); `_effective_defense` учитывает пассивный `defense_bonus` (`rpg_passives`).
- `EventLogFormatter`: для `ability_used` добавлены ветки урона (`<цель> получает N урона.`), цены (`Цена: N HP.`) и состояния (`Состояние: «…».`); прежние ветки лечения/восстановления ячейки и строки для базовых способностей не изменились.
- `self_damage` — новый простой эффект allowlist (только `class_abilities`, `amount` 1..50); поведение «не убивает героя» зафиксировано в `adaptation` способности.

### Заклинания кастеров (уровни 0–1, `data/rpg/spells.json`)

| Класс | `spellcasting_ability` | Список заклинаний (6) |
|---|---|---|
| Шаман | WIS | `spell_sacred_flame`, `spell_frostbite`, `spell_cure_wounds`, `spell_entangle`, `spell_thunderwave`, `spell_ray_of_frost` |
| Звездочёт | WIS | `spell_ray_of_frost`, `spell_shield`, `spell_frostbite`, `spell_magic_missile`, `spell_guiding_bolt`, `spell_sacred_flame` |
| Магус | INT | `spell_ray_of_frost`, `spell_shocking_grasp`, `spell_frostbite`, `spell_magic_missile`, `spell_shield`, `spell_thunderwave` |

- Генератор выдаёт каждому кастеру 4 известных заклинания (2 гарантированных + 2 из пула; все уровня 0–1 и принадлежат классу): Шаман — `spell_sacred_flame`, `spell_frostbite` + пул; Звездочёт — `spell_ray_of_frost`, `spell_shield` + пул; Магус — `spell_ray_of_frost`, `spell_shocking_grasp` + пул.
- **Прогрессия ячеек (адаптация):** таблицы dnd.su для этих классов используют pact-like ячейки с ростом уровня ячейки (у шамана — со 2 уровня, у звездочёта — с 1 уровня). Поскольку списки среза ограничены заклинаниями 0–1 уровня и механика upcast не моделируется, ячейки выше 1 уровня были бы недоступны: **Шаман — полукастер (`half`, ячейки 1 уровня со 2 уровня, как в источнике), Звездочёт — полный кастер (`full`; в источнике 1 ячейка на 1 уровне — в срезе 2), Магус — полукастер (`half`, совпадает с таблицей источника)**. Зафиксировано в `tools/dndsu_import.py` и `adaptation`-комментариях.

## 5. Генератор героя (`data/hero_generator.json`, `HeroGenerator`)

- `class_ids`: 5 базовых + 6 хоумбрю = **11** играбельных классов; у каждого свой шаблон.
- Пулы оружия/брони проверены по владениям класса (`armor_light/medium`, `shield`, `weapons_simple/martial`), например: Алхимик — простое оружие и лёгкая броня; Кровавый охотник — воинское оружие и лёгкая/средняя броня; Воевода — воинское оружие, лёгкая/средняя броня и щит; Шаман — простое оружие, лёгкая броня и щит; Звездочёт — простое оружие и лёгкая броня; Магус — воинское оружие и лёгкая/средняя броня. Щит не сочетается в пулах с двуручным/дальнобойным (`ammunition`) оружием (проверяется тестом на 240 seed).
- `ability_pick: 2` — сгенерированный герой получает обе сигнатурные способности класса (у базовых классов по-прежнему 1).
- Все 11 классов валидны на 250 seed (`tests/test_hero_generator.gd`); дополнительно 240 seed (6 хоумбрю × 40) проверяются в `tests/test_homebrew_classes.gd` (валидность `HeroGenerator.validate_hero`, `RpgProfileModel`, `CharacterLifeModel`, детерминизм, разнообразие имён/народов/предысторий/оружия).

## 6. Призыв «Зов Башни» и коллекция

Добавлены 6 оригинальных героев призыва (по одному на играбельный хоумбрю-класс), прежние 9 героев и их id сохранены:

| id | Имя | Класс | Редкость | HP / атака / защита | Способности |
|---|---|---|---:|---|---|
| `g105` | Сольвей | Алхимик | N | 84 / 20 / 3 | `ability_alchemist_acid_bomb`, `ability_alchemist_healing_salve` |
| `g106` | Роган | Кровавый охотник | R | 135 / 25 / 7 | `ability_blood_hunter_crimson_rite`, `ability_blood_hunter_blood_curse` |
| `g107` | Тайра | Шаман | SR | 104 / 20 / 5 | `ability_shaman_healing_totem`, `ability_shaman_spirit_ward` (+ 6 заклинаний) |
| `g108` | Годвин | Воевода | R | 128 / 23 / 7 | `ability_warlord_command_strike`, `ability_warlord_tactical_stance` |
| `g109` | Астерия | Звездочёт | SR | 96 / 22 / 4 | `ability_stargazer_fate_seal`, `ability_stargazer_astral_ward` (+ 6 заклинаний) |
| `g110` | Ксандр | Магус | SSR | 128 / 30 / 6 | `ability_magus_arcane_strike`, `ability_magus_runic_ward` (+ 6 заклинаний) |

- Пул `banner_tower_call` расширен с 9 до **15 героев**: N — `g101`, `g105`; R — `h001`, `h002`, `h005`, `g102`, `g106`, `g108`; SR — `h003`, `h004`, `g103`, `g107`, `g109`; SSR — `g104`, `g110`. Веса редкостей (N 50 / R 35 / SR 12 / SSR 3), pity (SR+ 10 / SSR 80), цены (100/900) и компенсация дублей не менялись.
- `GachaContentLoader` (лимит шаблонов 40, пул 100) валидирует новых героев; тест `tests/test_homebrew_classes.gd` подтверждает детерминированную достижимость всех 15 героев пула за 1200 призывов (12 пакетов ×100) и сохранение/загрузку шаблонов `g105`–`g110` через `SaveManager`; старые сейвы и 9 прежних героев не затронуты (схема сейва v2 без изменений).

## 7. Визуал (`ProceduralArt`, `assets/generated/`)

- `_hero_kind` / `_hero_style` / `hero_portrait` / `battle_hero_sprite` расширены 6 архетипами по русским названиям классов:
  - **Алхимик** (`alchemist`) — капюшон, защитные очки, фартук с пробирками, колба с кислотой (портрет и боевой спрайт);
  - **Кровавый охотник** (`blood_hunter`) — высокий воротник, багровые глаза/шрам, парные клинки с алым свечением;
  - **Шаман** (`shaman`) — меховая накидка, головной убор из перьев/рогов, тотем-посох;
  - **Воевода** (`warlord`) — гребенчатый шлем, наплечники, знамя-штандарт и клинок;
  - **Звездочёт** (`stargazer`) — звёздная мантия, капюшон с созвездиями, посох с полумесяцем;
  - **Магус** (`magus`) — броня с рунной отделкой, обруч-венец, светящийся рунный клинок и магический щиток.
- Добавлены 12 PNG (портреты 96×96 и боевые спрайты 96×128 для `g105`–`g110`); всего в `assets/generated/` — **104 PNG** + `manifest.json` (`asset_count` 104), `build_placeholder_assets.gd -- --check` exit 0, `--import` выполнен (sidecar `*.png.import`). Иконки не добавлялись (в UI нет отдельных иконок способностей/классов; 41 иконка сохранена).
- `ProceduralArt.HERO_SPECS` синхронизирован с `data/gacha_heroes.json`; тесты `test_procedural_assets.gd` и `test_battle_arena.gd` проверяют 15 героев, 12 силуэтов классов (5 базовых + 6 хоумбрю + fallback), паритет файлов/манифеста и загрузку с диска без fallback.

## 8. Совместимость и сохранения

- Схема сохранений — **v2 без изменений**; новые герои/классы используют существующие поля (`class` строка, `rpg.class_id`, `life`), старые сейвы (5/9 героев, solo-старт, обыватели) загружаются без миграций.
- `RpgProfileModel` принимает новые `class_id`, навыки/владения/заклинания/способности/экипировку по каталогам; для homebrew-классов допустимы 1–2 спасброска и пустые `proficiencies` (например, «Неупокоенная душа»). Играбельными в генераторе/бою остаются **6** классов (генератор `class_ids` = 11); остальные 9 проходят валидацию профиля только как справочные. `HeroContentLoader` и `SaveManager` валидируют сгенерированных героев и шаблоны `g105`–`g110`.
- `legacy nine-hero save` в `test_solo_start.gd` по-прежнему моделирует старый сейв с 4 шаблонами `g101`–`g104` (совместимость подтверждена).

## 9. Тесты и проверки (этап 39)

- **Python:** новый `tests/python/test_dndsu_import_homebrew.py` (13 unittest-тестов): фикстуры `tests/fixtures/homebrew/` (2 класса + битый класс + список), обнаружение списка/кэш-мисс, разбор классов (hit die, спасброски, навыки, владения, снаряжение, таблица 20 уровней, теги, `source_url`, играбельные способности/заклинания), разбор подклассов (фильтрация списков/вариантов, дедупликация меню, идемпотентность), негативы (битая страница, отсутствующая страница, неполная/неупорядоченная таблица, подзаголовочные строки), полнота/сохранение базовых id/источники manifest/прогрессия кастеров в реальных `data/rpg/*`. Запуск: `python -X utf8 -B -m unittest discover -s tests/python -p "test_*.py"` — OK.
- **Godot:** новый `tests/test_homebrew_classes.gd` — **1573 проверки** (состав каталогов и сохранение 21 прежнего класса/3 базовых подклассов, целостность 15/120 хоумбрю-записей и источника, 6 играбельных классов: конфиг, 240 seed, валидность, детерминизм, визуал, бой со срабатыванием всех сигнатурных способностей/пассивной защиты/заклинаний/состояний/`self_damage`, пул призыва и достижимость, сохранение/загрузка сгенерированных героев и шаблонов).
- Обновлены существующие наборы (счётчики/пул/фикстуры, проверки сохранены): `test_rpg_catalog_loader.gd` — 4246 (+ новые фикстуры homebrew/self_damage), `test_hero_generator.gd` — 176, `test_dndsu_import.gd` — 132, `test_procedural_assets.gd` — 2281, `test_battle_arena.gd` — 513, `test_gacha_content_loader.gd` — 182, `test_gacha_ui.gd` — 58, `test_solo_start.gd` — 432; остальные наборы без регрессий.
- Инструменты: `python tools/dndsu_import.py --cache-dir <кэш> --no-network --check` — exit 0 (14 файлов); `build_placeholder_assets.gd -- --check` — exit 0 (104 файла); `--import` — exit 0; headless-сцена (обычная, `--resolution 800x450`, `--resolution 1920x1080`) — exit 0 без WARNING/ERROR; `balance_sim.gd -- --solo` (включая новые классы) — exit 0; `campaign_sim.gd` — exit 0.
- Полный прогон всех наборов Godot headless — см. актуальные цифры в `docs/DEVELOPMENT_LOG.md` (этап 7.37) и `docs/DEVELOPMENT_WORKFLOW.md`.

## 9a. Аудит этапа 39 и исправления

Независимый read-only аудит diff (Critical/High нет) выявил Medium/Low/Nit; все содержательные findings исправлены:
- M-1 — `parse_homebrew_equipment` теперь берёт HTML-список `<ul>` сразу после «СНАРЯЖЕНИЕ» и обрывается на `</ul>`/`additionalInfo`/следующем заголовке (описания инструментов и чужие разделы не попадают в `starting_equipment`, обрывков `…` нет); фикстура и регрессионные тесты обновлены, `data/rpg` перегенерированы, `--check` exit 0.
- M-2 — обновлены `docs/BALANCE_PASS.md` §15, `docs/ECONOMY_SIM.md` §13, `docs/DEVELOPMENT_LOG.md` (этап 7.37), `docs/DEVELOPMENT_WORKFLOW.md`, `docs/RPG_COMBAT_ADAPTATION.md` (новые способности/`self_damage`/`condition_apply`/`defense_bonus`).
- M-3 — маппинг конкретных воинских оружий в `weapons_martial` задокументирован (`adaptation` у `class_stargazer`/`class_warlord`), ожидаемые владения 6 играбельных классов проверяются тестом.
- M-4 — бонусная способность больше не блокирует action-заклинание в тот же ход (`BattleManager._process_round`), добавлен тест «Звёздный оберег + заклинание в одном раунде».
- L-1 — резервный sitemap-поиск работает: ошибка отсутствия страницы-списка снимается при успешном fallback (Python-тест с sitemap-only кэшем).
- L-2 — смешанное состояние (`defense_bonus` + `attack_*`) отклоняется `condition_target_kind` (юнит-тест).
- L-3 — при `rpg_conditions_enabled=false` decision-сервис пропускает `condition_apply`-способности (тесты для Кровавого охотника/Звездочёта).
- L-4 — импортер валит сборку при неполном парсинге (parse_failed/empty_title/feature_table_incomplete/skills_fallback/пустое снаряжение/нет опций навыков), а не пишет битые данные.
- L-5 — пулы генератора очищены от сочетания «щит + двуручное/дальнобойное оружие» (проверка на 240 seed).
- L-6 — новые имена героев призыва (`Сольвей`, `Роган`, `Тайра`, `Годвин`, `Астерия`, `Ксандр`) добавлены в `forbidden_names`, `FIXED_ROSTER_IDS/NAMES` теста и документацию.
- L-7 — добавлены тесты форматтера `ability_used` (урон/цена/состояние/лечение), лимитов `uses_per_rest`, пола 1 HP у `self_damage`, отсутствия повторного наложения активных состояний, `conditions_enabled=false`, пустых `proficiencies` homebrew-профиля, а также Python-тесты fallback/коллизии id подклассов/обрезки снаряжения. Полный прогон также выявил устаревшую проверку в `tests/test_gacha_ui.gd` (`reserve.size() <= 4` для прежнего пула из 9 героев): заменена на `<= 11` и уникальность новых героев из пула 15 (58 проверок, 6 повторных прогонов стабильны); `tests/test_gacha_ui.gd` добавлен в список обновлённых наборов.
- L-8 — `tests/test_homebrew_classes.gd.uid` создан через `--import`.
- L-9 — `RpgProfileModel` допускает пустые `proficiencies` для homebrew-классов (тест профиля «Неупокоенной души»); документация уточнена.
- Nit — исправлено смешение языков и устаревшее сообщение теста.

## 10. Ограничения и остатки (TD-52; исторический срез этапа 39 — актуальные остатки см. §11.8)

- *(Этап 39.)* Импортированы **все 15** хоумбрю-классов и 120 подклассов, но играбельными сделаны **6** классов (минимально достаточный срез 5–6 по требованию); остальные 9 (Мистик, Егерь, Хранитель рун, Савант, Альтернативные Варвар/Воин/Монах/Плут, Неупокоенная душа) — справочные до следующего этапа (нужны отдельные механики: псионика/дисциплины, концентрация/импульс, руны/диалекты, исследования/дисциплины, приёмы/архетипы, техники, реликвии, призрачная форма и т.п.).
- Адаптации владений: конкретные воинские оружия в источнике (скимитары Звездочёта, перечень Воеводы и др.) отражены категорией `weapons_martial` (в `adaptation` классов `class_stargazer`/`class_warlord` и в `HOMEBREW_CLASSES` §4); у «Неупокоенной души» 1 спасбросок и пустые владения — помечено `adaptation`.
- `feature_table` хранит названия умений по уровням (20 уровней) как справочные данные; исполняемые классовые фичи 2–20 уровней и подклассов не реализованы (как и у официальных классов dnd.su, TD-48/TD-43).
- Адаптации: сигнатурные способности сведены к allowlist эффектов боя (база атаки + кубик, лечение, состояния, `self_damage`, пассивная защита, доп. атака); выбор союзника-цели, концентрация, upcast ячеек, расходование компонентов и внебоевые применения не моделируются; ячейки кастеров адаптированы под списки 0–1 уровня.
- Визуал — оригинальные процедурные плейсхолдеры (без анимаций/финального арта, TD-47); новых иконок классов/способностей нет.
- Прочие классы/подклассы dnd.su и магические предметы остаются справочным слоем; ручная проверка GUI Windows/Android не выполнялась; merge PR #49 в `main` — только с подтверждением владельца.

## 11. Этап 40 — оставшиеся 9 хоумбрю-классов стали играбельными

**Статус:** завершённый проверяемый срез (ветка `feature/homebrew-classes-2`, база `main` @ `9875c52`, PR #50; merge в `main` — только с подтверждением владельца).
**Дата:** 2027-01-01.

### 11.1. Что изменилось

- Играбельными стали **все 15** хоумбрю-классов dnd.su; в генераторе, призыве, бою и визуале — **20 играбельных классов** (5 базовых + 15 хоумбрю). Каталоги `classes.json` (36) и `subclasses.json` (241) не изменились по составу; `class_abilities.json` расширен с 22 до **40** записей (10 базовых + 30 хоумбрю: 12 этапа 39 + **18 новых**).
- **Новые 9 играбельных классов:** `class_mystic` (Мистик), `class_jaeger` (Егерь), `class_runekeeper` (Хранитель рун), `class_savant` (Савант), `class_alternate_barbarian` (Альтернативный Варвар), `class_alternate_fighter` (Альтернативный Воин), `class_alternate_monk` (Альтернативный монах), `class_alternate_rogue` (Альтернативный Плут), `class_the_lingering_soul` (Неупокоенная душа).
- **Кастеров среди новых 9 нет:** в источнике псионика мистика, руны хранителя, исследования саванта, концентрация/охотничьи приёмы егеря и призрачные силы не являются заклинаниями и не имеют списка заклинаний. Импортер проставляет им только `ability_ids`, `spell_ids: []`, `spellcasting_ability` отсутствует; `progression.json` не менялся (новых кастеров и ячеек нет). Явные пометки адаптации добавлены в `classes.json` (`adaptation`) через `HOMEBREW_CLASS_ADAPTATIONS`.
- **Импортер (`tools/dndsu_import.py`):** `HOMEBREW_PLAYABLE` расширен с 6 до 15 классов; `--cache-dir ... --no-network --check` — exit 0 («catalogs up to date (14 files)»), состав 15 классов / 120 подклассов сохранён, прежние id не менялись.

### 11.2. Сигнатурные способности новых 9 классов

Все 18 способностей — `min_level: 1`, используют **только существующий allowlist эффектов** (новых типов эффектов не добавлялось): `damage_bonus`, `heal`, `self_damage`, `condition_apply` (`condition_shielded`/`condition_frightened`), `action_grant` (`extra_action`), `defense_bonus` (пассивный). Все активные способности (включая `action_grant` у Альтернативного Варвара/Монаха) имеют 2 применения до отдыха, пассивные — `uses_per_rest: 0`.

| Способность | Класс | Активация / применений | Эффекты | Боевой смысл |
|---|---|---|---|---|
| `ability_mystic_psychic_blade` «Психический клинок» | Мистик | action / 2 | `damage_bonus 2d6` | база обычной атаки + 2d6 по выбранной цели |
| `ability_mystic_mind_barrier` «Барьер разума» | Мистик | bonus_action / 2 | `condition_apply: condition_shielded` | «Под защитой» (+2 защиты, 10 раундов) на себя |
| `ability_jaeger_aimed_shot` «Прицельный выстрел» | Егерь | action / 2 | `damage_bonus 2d6` | база обычной атаки + 2d6 по выбранной цели |
| `ability_jaeger_beast_companion` «Верный зверь» | Егерь | passive | `defense_bonus 1` | спутник-зверь отвлекает врагов: +1 к эффективной защите |
| `ability_runekeeper_rune_of_flame` «Руна пламени» | Хранитель рун | action / 2 | `damage_bonus 2d6` | база обычной атаки + 2d6 по выбранной цели |
| `ability_runekeeper_rune_of_warding` «Руна защиты» | Хранитель рун | passive | `defense_bonus 2` | защитная руна на плаще: +2 к эффективной защите |
| `ability_savant_analytic_strike` «Проницательный удар» | Савант | action / 2 | `damage_bonus 2d6` | база обычной атаки + 2d6 по выбранной цели |
| `ability_savant_predictive_ward` «Предсказательная защита» | Савант | passive | `defense_bonus 1` | расчёт удара врага: +1 к эффективной защите |
| `ability_alt_barbarian_rage` «Ярость» | Альт. Варвар | bonus_action / 2 | `action_grant: extra_action` (1) | дополнительная атака в этот же ход, затем обычная |
| `ability_alt_barbarian_frenzied_blow` «Яростный замах» | Альт. Варвар | action / 2 | `damage_bonus 2d8` | база обычной атаки + 2d8 (усиленный кубик, кость хитов d12) |
| `ability_alt_fighter_second_wind` «Второе дыхание» | Альт. Воин | bonus_action / 2 | `heal 1d10` | лечение себя 1d10 при HP ≤ 50% |
| `ability_alt_fighter_power_strike` «Силовой удар» | Альт. Воин | action / 2 | `damage_bonus 2d6` | база обычной атаки + 2d6 по выбранной цели |
| `ability_alt_monk_flurry` «Серия ударов» | Альт. монах | bonus_action / 2 | `action_grant: extra_action` (1) | дополнительная атака в этот же ход, затем обычная |
| `ability_alt_monk_breath_ward` «Дыхание защиты» | Альт. монах | passive | `defense_bonus 2` | стойка без доспехов: +2 к эффективной защите |
| `ability_alt_rogue_sneak_strike` «Коварный удар» | Альт. Плут | action / 2 | `damage_bonus 2d6` | база обычной атаки + 2d6 по выбранной цели |
| `ability_alt_rogue_evasion` «Ускользание» | Альт. Плут | bonus_action / 2 | `condition_apply: condition_shielded` | «Под защитой» (+2 защиты, 10 раундов) на себя |
| `ability_lingering_soul_phantom_call` «Зов фантома» | Неупокоенная душа | action / 2 | `self_damage 3`, `damage_bonus 2d6` | платит 3 HP (не ниже 1 HP), наносит базу атаки + 2d6 |
| `ability_lingering_soul_spectral_form` «Призрачная форма» | Неупокоенная душа | bonus_action / 2 | `condition_apply: condition_shielded` | «Под защитой» (+2 защиты, 10 раундов) на себя |

**Runtime:** `RpgCombatService.SUPPORTED_ABILITY_IDS` дополнен 14 активными id, `PASSIVE_ABILITY_IDS` — 4 пассивными; существующие обобщённые `CharacterDecisionService._choose_generic_ability` (лечение → контроль → бафф защиты → доп. действие → атака), `BattleManager._process_rpg_ability` (7 веток эффектов), `_effective_defense` (пассивный `defense_bonus`), форматтер `ability_used` и откат `rpg_*` уже исполняют эти способности без нового кода. Доп. атака `action_grant` расходует применение и возвращает код 1 (действие остаётся на обычную атаку); при `rpg_conditions_enabled=false` способности с `condition_apply` пропускаются решением, а атакующие/доп.-атака работают.

### 11.3. Шаблоны генератора (20 классов, 15 хоумбрю)

| Класс | Кость хитов | Спасброски | Шаблон (HP/атака/защита) | Приоритет характеристик | Оружие / броня |
|---|---|---|---|---|---|
| Мистик | 1d8 | INT, WIS | 92 / 20 / 4 | INT, WIS, DEX, CON, CHA, STR | простое; лёгкая |
| Егерь | 1d8 | DEX, INT | 100 / 23 / 5 | DEX, INT, CON, WIS, STR, CHA | простое+воинское (вкл. луки); лёгкая/средняя |
| Хранитель рун | 1d8 | INT, WIS | 100 / 21 / 6 | INT, WIS, CON, STR, DEX, CHA | простое+воинское; лёгкая/средняя + щит |
| Савант | 1d8 | INT, WIS | 96 / 22 / 4 | INT, WIS, DEX, CON, CHA, STR | простое+воинское; лёгкая |
| Альт. Варвар | 1d12 | STR, CON | 150 / 22 / 6 | STR, CON, DEX, WIS, CHA, INT | простое+воинское (секира/двуручье); лёгкая/средняя |
| Альт. Воин | 1d10 | STR, CON | 136 / 23 / 8 | STR, CON, DEX, WIS, CHA, INT | простое+воинское; лёгкая/средняя/тяжёлая |
| Альт. монах | 1d10 | STR, DEX | 120 / 24 / 5 | DEX, STR, WIS, CON, INT, CHA | простое+воинское; **без брони** |
| Альт. Плут | 1d8 | DEX, INT | 104 / 25 / 5 | DEX, INT, CON, CHA, WIS, STR | простое+воинское; лёгкая |
| Неупокоенная душа | 1d6 | CON | 84 / 21 / 4 | CHA, CON, DEX, WIS, INT, STR | **без оружия и брони** (пустые `proficiencies` источника), только безделушка |

- У всех 9 шаблонов `ability_pool` = 2 сигнатурные способности, `ability_pick: 2`, пустые `spell_pool`/`guaranteed_spells`, `spell_pick: 0`.
- **Ограничения экипировки:** пулы оружия/брони проверены по владениям класса; «Альтернативный монах» и «Неупокоенная душа» получают `weapon: null`/`armor: null` (у монаха — без брони по владениям, у души — пустые владения источника), безделушка обязательна; щит не сочетается в пулах с двуручным/дальнобойным оружием (тест на 600 seed). Для класса без оружия/брони `RpgProfileModel` и `SaveManager` принимают пустые `equipment`.
- `class_ids` = 20; в `forbidden_names` добавлены 9 новых имён призыва (`Нирея`, `Таврин`, `Бромир`, `Селла`, `Громар`, `Дагрин`, `Риан`, `Летта`, `Морвейн`).
- Валидность: 600 seed (15 хоумбрю × 40) в `test_homebrew_classes.gd`, 250 seed по всем 20 классам в `test_hero_generator.gd`, 100 доп. seed (20 × 5) + сохранение/загрузка каждого из 20 классов в `test_homebrew_classes.gd`, сольные этажи 1–5 для всех 20 классов в `test_solo_start.gd`.

### 11.4. Призыв «Зов Башни»: новые герои `g111`–`g119`

| id | Имя | Класс | Редкость | HP / атака / защита | Способности |
|---|---|---|---:|---|---|
| `g111` | Нирея | Мистик | SR | 98 / 24 / 5 | `ability_mystic_psychic_blade`, `ability_mystic_mind_barrier` |
| `g112` | Таврин | Егерь | R | 118 / 25 / 6 | `ability_jaeger_aimed_shot`, `ability_jaeger_beast_companion` |
| `g113` | Бромир | Хранитель рун | SR | 108 / 23 / 7 | `ability_runekeeper_rune_of_flame`, `ability_runekeeper_rune_of_warding` |
| `g114` | Селла | Савант | N | 88 / 21 / 4 | `ability_savant_analytic_strike`, `ability_savant_predictive_ward` |
| `g115` | Громар | Альтернативный Варвар | R | 142 / 25 / 6 | `ability_alt_barbarian_rage`, `ability_alt_barbarian_frenzied_blow` |
| `g116` | Дагрин | Альтернативный Воин | N | 130 / 23 / 8 | `ability_alt_fighter_second_wind`, `ability_alt_fighter_power_strike` |
| `g117` | Риан | Альтернативный монах | R | 116 / 25 / 5 | `ability_alt_monk_flurry`, `ability_alt_monk_breath_ward` |
| `g118` | Летта | Альтернативный Плут | R | 108 / 27 / 5 | `ability_alt_rogue_sneak_strike`, `ability_alt_rogue_evasion` |
| `g119` | Морвейн | Неупокоенная душа | SSR | 96 / 29 / 5 | `ability_lingering_soul_phantom_call`, `ability_lingering_soul_spectral_form` |

- Пул `banner_tower_call` расширен с 15 до **24 героев**: N — `g101`, `g105`, `g114`, `g116`; R — `h001`, `h002`, `h005`, `g102`, `g106`, `g108`, `g112`, `g115`, `g117`, `g118`; SR — `h003`, `h004`, `g103`, `g107`, `g109`, `g111`, `g113`; SSR — `g104`, `g110`, `g119`. Веса редкостей (N 50 / R 35 / SR 12 / SSR 3), pity (SR+ 10 / SSR 80), цены (100/900) и компенсация дублей не менялись.
- Шаблонов героев в `gacha_heroes.json` — **19** (`g101`–`g119`), плюс 5 базовых `h001`–`h005`; лимит `MAX_TEMPLATE_COUNT = 40` и `HeroContentLoader` не менялись. `test_homebrew_classes.gd` подтверждает достижимость всех 24 героев пула за 2400 детерминированных призывов (24 пакета ×100) и сохранение/загрузку шаблонов `g105`–`g119`; старые сейвы и 9 прежних героев не затронуты.

### 11.5. Визуал (`ProceduralArt`, `assets/generated/`)

- `_hero_kind` / `_hero_style` / `hero_portrait` / `battle_hero_sprite` расширены 9 архетипами: **Мистик** (`mystic` — пси-аура/кольца, посох с кристаллом), **Егерь** (`jaeger` — капюшон, арбалет, зверь-спутник), **Хранитель рун** (`runekeeper` — рунный молот, плащ с рунной каймой), **Савант** (`savant` — очки, академическая шапочка, раскрытая книга/свиток), **Альт. Варвар** (`alt_barbarian` — ярость, двуручная секира, боевая раскраска), **Альт. Воин** (`alt_fighter` — меч и кайт-щит, открытый шлем), **Альт. монах** (`alt_monk` — посох, бинты, повязка), **Альт. Плут** (`alt_rogue` — два кинжала, капюшон и маска), **Неупокоенная душа** (`lingering_soul` — призрачный шлейф, дымка, светящиеся глаза). Добавлены 9 новых эмблем (`psi`, `paw`, `runehammer`, `scroll`, `fury`, `stance`, `fist`, `dagger`, `soul`).
- Добавлены **18 PNG** (`portraits/heroes/g111..g119.png` и `arena/heroes/g111..g119.png`); всего в `assets/generated/` — **122 PNG** + `manifest.json` (`asset_count` 122), `build_placeholder_assets.gd -- --check` exit 0, `--import` выполнен (sidecar `*.png.import`).

### 11.6. Совместимость, тесты и проверки (фактически)

- Схема сохранений — **v2 без изменений**; новые герои/классы используют существующие поля; старые сейвы (5/9 героев, solo-старт, обыватели) загружаются без миграций. `test_homebrew_classes.gd` — **2274 проверок** (все 15 хоумбрю-классов: 600 seed, бой/способности/пассивы/состояния/`self_damage`, все 20 классов: генерация/детерминизм/бой/сейв-раундтрип, пул призыва/достижимость, сохранение шаблонов). Python-тесты импортера (`tests/python/test_dndsu_import_homebrew.py`, 13 тестов) расширены проверкой 15 играбельных классов.
- Обновлены существующие наборы (счётчики/проверки сохранены): `test_hero_generator.gd` 194, `test_solo_start.gd` 912 (все 20 классов на сольных этажах 1–5), `test_procedural_assets.gd` 2632, `test_battle_arena.gd` 540, `test_gacha_content_loader.gd` 218, `test_gacha_ui.gd` 58, `test_rpg_catalog_loader.gd` 4318, `test_dndsu_import.gd` 132, `test_game_flow.gd` 230.
- **Полный прогон:** 50 наборов Godot headless — **19856 passed, 0 failed**, все exit 0; `dndsu_import.py --cache-dir ... --no-network --check` — exit 0; `build_placeholder_assets.gd -- --check` — exit 0 (122 файла); headless-сцена (обычная, `--resolution 800x450`, `--resolution 1920x1080`, `--quit-after 10`) — exit 0 без WARNING/ERROR; Python unittest — 13 тестов OK.
- **Симуляторы:** `balance_sim.gd -- --solo` (20 seed, 20 классов × этажи 1–5) — все 20 классов **100% побед на всех этажах, 0 гибелей**, `solo_all_classes_win_ge_70=true`; `campaign_sim.gd -- --seeds=20 --solo-start` — `completed=20 (100.0%)`, `avg_floor_reached=12.00`, `gold_at_unlock_avg=885.5`, `final_level_avg=4.00`; exit 0.

### 11.7. Аудит этапа 40

Независимый read-only аудит diff (Critical/High нет) выявил 1 Medium, 6 Low и 4 Nit; все содержательные findings исправлены до коммита:

- **M-1 (Medium):** `RpgProfileModel` разрешал пустые `proficiencies` любому homebrew-классу. Исправлено: минимум теперь зависит от фактического списка владений класса (`min_proficiencies = 0`, только если у класса-источника владений нет — «Неупокоенная душа»); добавлен негативный тест «homebrew-класс с владениями + пустые proficiencies отклоняется» (`test_homebrew_classes.gd`).
- **L-1:** заполнен раздел аудита §11.7 (этот блок) и синхронизированы ссылки в `ROADMAP.md`.
- **L-2:** исправлен повреждённый управляющий символ в `docs/RPG_CONTENT_SLICE.md` (`ability_ids`).
- **L-3:** добавлены `adaptation` для 4 альтернативных классов (`class_alternate_barbarian`/`fighter`/`monk`/`rogue`) в `tools/dndsu_import.py`, `data/rpg/classes.json` перегенерирован (`--no-network --check` exit 0); отмечены отклонения (защита без доспехов, число применений «Второго дыхания», отсутствие Ци/приёмов/скрытной атаки).
- **L-4:** актуализированы счётчики в таблице `docs/DEVELOPMENT_WORKFLOW.md` (procedural_assets 2632, battle_arena 540, gacha_content_loader 218, gacha_persistence 206, gacha_ui 58, rpg_catalog_loader 4318, homebrew_classes 2274, hero_generator 194, solo_start 912, dndsu_import 132, game_flow 230; добавлены строки отсутствовавших наборов), помечены исторические срезы (`GACHA_SUMMON`, `RPG_COMBAT_ADAPTATION`, `HOMEBREW_CLASSES` §3/§4/§10, `HERO_GENERATION` §7), исправлены формулировки про применения (этап 40) и ветки `BattleManager._process_rpg_ability` (4 ветки/5 типов эффектов), обновлён комментарий `tools/balance_sim.gd`.
- **L-5:** расширен `_test_audit_hardening`: при `rpg_conditions_enabled=false` проверены новые `condition_apply`-классы (Мистик, Альт. Плут, Неупокоенная душа) — способность пропускается, состояние не накладывается, атакующая способность срабатывает; добавлен тест «Зов фантома» с HP 3 (цена 3 HP клампится до 2, пол HP 1, применение расходуется один раз, событие сообщает фактическую цену).
- **L-6:** ограничение обучения обывателей 5 базовыми классами зафиксировано в `docs/CIVILIANS_PROFESSIONS.md` и §11.8 (в срез этапа 40 не входит).
- **N-1..N-4:** исправлены устаревшие комментарии/сообщения тестов (24 героя, 41 иконка, 20 классов, имя `_test_generator_config_and_many_seeds`), убрана лишняя пустая строка в `HERO_SPECS`, обновлён комментарий `HOMEBREW_PLAYABLE` в `tools/dndsu_import.py`.

### 11.8. Ограничения и остатки (TD-52 / TD-53)

- Исполняемые классовые/подклассовые фичи 2–20 уровней и подклассов по-прежнему не реализованы (как и у официальных классов dnd.su); сохранены только сигнатурные способности 1 уровня.
- Способности адаптированы к allowlist эффектов боя: выбор союзника-цели, концентрация, очки psi/Ци, рунные диалекты, питомец как отдельный юнит, призрачная форма как смена состояния, upcast ячеек и внебоевые применения не моделируются; «Егерь»/«Мистик» и др. не кастеры (в источнике нет списка заклинаний).
- Обучение обывателей (`data/professions.json` `talent.class_ids`) по-прежнему ограничено 5 базовыми классами; 15 хоумбрю-классов недостижимы через обучение жителей (сознательное ограничение среза этапа 40, см. `docs/CIVILIANS_PROFESSIONS.md`).
- **Лобби (вторая часть задачи, TD-53):** расписания/перемещения жителей по точкам (день/вечер по `guild_time`), всплывающие реплики/иконки профессий, события «Дня гильдии» у жителей — вынесены в backlog с конкретным списком (см. `docs/HUB_LOBBY.md`, `docs/TECHNICAL_DEBT.md` TD-53, `docs/ROADMAP.md`); idle-покачивание обывателей реализовано ранее (этап 38).
