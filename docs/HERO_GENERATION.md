# ГЕНЕРАЦИЯ СЛУЧАЙНОГО СТАРТОВОГО ГЕРОЯ

**Статус:** действующая подсистема (этап 37, ветка `feature/solo-random-start`).
**Связанные документы:** `HERO_CONTENT` (`data/heroes.json`), `docs/RPG_PROFILE_INTEGRATION.md`, `docs/CHARACTER_LIFE_SYSTEM.md`, `docs/SOLO_START.md`, `docs/BALANCE_PASS.md`, `docs/ECONOMY_SIM.md`, `TODO`/`docs/TECHNICAL_DEBT.md`.

## 1. Назначение

Новая игра INFINITE TOWER начинается с **одним случайно сгенерированным героем**, а не с фиксированным отрядом из 5 героев (`h001`–`h005`). Генератор создаёт полностью валидную запись героя, совместимую с существующими моделями и сохранениями:

- `RpgProfileModel` (`scripts/domain/rpg/rpg_profile_model.gd`) — блок `rpg` (раса, класс, предыстория, характеристики, навыки, владения, заклинания, способности, экипировка, инвентарь);
- `CharacterLifeModel` (`scripts/domain/character/character_life_model.gd`) — блок `life` (личность, состояние, личная цель);
- `SaveManager` (`scripts/core/save_manager.gd`) — обязательные поля героя и схема сейва v2;
- `ProceduralArt` / `AssetLibrary` — процедурные портрет и боевой спрайт по `id` + `класс` + `редкость` (fallback для произвольного `id`).

Оригинальные имена, биографии и внешность генерируются из собственных слоговых пулов и шаблонов; защищённые имена и имена фиксированного ростера (`Рейн`, `Лира`, `Элвин`, `Мира`, `Бран`, `Тим`, `Кай`, `Ная`, `Вейла`) запрещены списком `forbidden_names` и дополнительно исключены при подборе.

## 2. Файлы

| Файл | Слой | Назначение |
|---|---|---|
| `data/hero_generator.json` | data | Data-driven конфигурация: редкости и веса, бонусы редкости, 20 классов (5 базовых + 15 хоумбрю-классов dnd.su: алхимик, кровавый охотник, шаман, воевода, звездочёт, магус, мистик, егерь, хранитель рун, савант, альтернативные варвар/воин/монах/плут, неупокоенная душа), 7 народов, 10 предысторий, стандартный массив характеристик, шаблоны классов (базовые статы, приоритет характеристик, пулы оружия/брони/безделушек/заклинаний/способностей, число выборов), слоговые пулы имён, запрещённые имена, шаблоны внешности/биографий/целей, предмет и количество стартовых настоев |
| `scripts/infrastructure/hero_generator_config_loader.gd` | Infrastructure | `HeroGeneratorConfigLoader`: строгая загрузка/валидация `data/hero_generator.json` (`schema_version: 1`, неизвестные/отсутствующие поля, slug-идентификаторы, диапазоны, уникальность, ссылки на классы/шаблоны); ошибка → `{}` + `last_error` |
| `scripts/domain/heroes/hero_generator.gd` | Domain | `HeroGenerator`: детерминированная генерация героя от seed, проверка ссылок конфигурации по каталогам `data/rpg/*`, финальная валидация `RpgProfileModel`/`CharacterLifeModel`, резервный `generate_fallback(seed)` (герой без `rpg`, если каталоги/конфиг недоступны), `validate_hero(hero, catalogs)` |
| `tests/test_hero_generator.gd` | tests | 164 проверки: загрузчик конфигурации (валидный файл + 23 негативных случая, включая пустые пулы, `guaranteed_spells > spell_pick`, `ability_pick > pool`), 250 seed на валидность/детерминизм/разнообразие/отсутствие фиксированных id и имён, неизменность входа, негативные входы (включая оружие/броню вне владений класса и глубокую проверку конфигурации), `validate_hero`, fallback (включая сохранение через `SaveManager`), сохранение через `SaveManager`, процедурные портрет/спрайт |

## 3. Конфигурация (`data/hero_generator.json`)

Корневые поля (все обязательны, неизвестные запрещены):

- `schema_version` — `1`;
- `rarity_weights` — веса редкостей, только `N` и `R` (в данных 55/45), `weight` 1..100000;
- `rarity_bonuses` — бонусы `hp`/`attack`/`defense` для `N` и `R` (в данных `N` 0/0/0, `R` +10/+2/0);
- `class_ids` — **20** играбельных классов: 5 базовых (`class_warrior`, `class_archer`, `class_mage`, `class_support`, `class_guardian`) и 15 хоумбрю-классов dnd.su (`class_alchemist`, `class_blood_hunter`, `class_shaman`, `class_warlord`, `class_stargazer`, `class_magus`, `class_mystic`, `class_jaeger`, `class_runekeeper`, `class_savant`, `class_alternate_barbarian`, `class_alternate_fighter`, `class_alternate_monk`, `class_alternate_rogue`, `class_the_lingering_soul`) из `data/rpg/classes.json` (этапы 39–40; см. `docs/HOMEBREW_CLASSES.md`);
- `race_ids` — 7 оригинальных народов (`race_human`, `race_elf`, `race_dwarf`, `race_halfling`, `race_half_orc`, `race_gnome`, `race_tiefling`) с бонусами характеристик, скоростью, размером, языками и чертами из `data/rpg/races.json`;
- `background_ids` — 10 оригинальных предысторий (`background_veteran_guard` … `background_entertainer`) с навыками из `data/rpg/backgrounds.json`;
- `standard_array` — `[15, 14, 13, 12, 10, 8]` (перестановка при генерации), `primary_ability_count` — 2 (две главные характеристики класса получают старшие значения);
- `personality_score_min/max` — диапазон случайных черт/ценностей (20..90);
- `appearance` — диапазон роста (152..196 см) и пулы цвета волос, глаз, телосложения, особенностей;
- `potion_item_id`/`potion_quantity` — стартовый инвентарь: `item_restoration_draught` × 2 (лечебный расходник, проверяется `RpgProfileModel.is_healing_consumable`);
- `name_onsets`, `name_vowels`, `name_codas`, `max_name_attempts`, `forbidden_names` — слоговый генератор имён и запрещённые имена;
- `personality` — шаблоны `bios` (с подстановками `{name}`, `{class}`, `{race}`, `{background}`), пулы `strengths`, `weaknesses`, `preferences`;
- `goal_templates` — 8 шаблонов личной цели (`id_suffix`, `title`, `description`, `trigger` из `CharacterLifeModel.GOAL_TRIGGERS`, `progress_per_trigger` 1..100);
- `class_templates` — по одному шаблону на каждый `class_id`:
  - `base_hp`/`base_attack`/`base_defense` (базовые боевые характеристики до бонусов редкости и экипировки; в бою `BattleManager` добавляет бонусы экипировки через `RpgEquipmentService`);
  - `ability_priority` — порядок 6 характеристик (2 главные + 4 случайные из остатка стандартного массива);
  - `weapon_pool` (только предметы `weapon`), `armor_pool` (только `armor`/`shield`; у Мага пуст — без брони), `trinket_pool` (обязателен);
  - `spell_pool`, `guaranteed_spells`, `spell_pick` (0..12) — только заклинания класса из `spell_ids` уровня 0 или 1; у не-кастеров пулы пусты; у хоумбрю-кастеров (шаман WIS, звездочёт WIS, магус INT) — 6 заклинаний в пуле, `spell_pick` 4;
  - `ability_pool`, `ability_pick` (0..8) — только способности класса с `min_level <= 1`; у 15 хоумбрю-классов по 2 сигнатурные способности и `ability_pick: 2` (обе выдаются герою).

## 4. Алгоритм генерации

`HeroGenerator.generate(seed, catalogs, config, options)`:

1. **Seed** нормализуется в 31-битное целое (отрицательные — по модулю; 0 → 1); собственный PRNG — `xorshift32` с инициализацией FNV-1a от `"hero_generator|<seed>"` (не зависит от глобального RNG движка и версии).
2. **id**: `hero_<8 hex>` — FNV-1a 32 бита от `"hero_id|<seed>"` (детерминирован от seed; префикс `hero_` исключает пересечение с фиксированным ростером `h001`–`h005`/`g101`–`g104`; коллизия 32-битного хэша для разных seed маловероятна, в новой игре создаётся один герой).
3. **Класс** — случайный из `class_ids` (или принудительный `options.class_id`, если он в списке); **народ** — из `race_ids`; **предыстория** — из `background_ids`; **редкость** — взвешенный выбор `N`/`R` (или принудительная `options.rarity`).
4. **Имя** — 2–3 слога `onset + vowel (+ coda)` из пулов, первая буква заглавная, длина 3..12, не из `forbidden_names` (до `max_name_attempts` попыток; при исчерпании — `Путник-<hex>`).
5. **RPG-профиль**:
   - `ability_scores`: стандартный массив по убыванию; первые `primary_ability_count` значений — главным характеристикам класса (`ability_priority`), остальные 4 значения перемешиваются и раздаются остальным характеристикам; итог — перестановка стандартного массива (3..20; эффективные значения с расовыми бонусами ограничены 20 в `RpgProfileModel`);
   - `skills`: навыки предыстории (обязательны) + случайные `class.skill_choices.choose` из `class.skill_choices.options` (исключая уже взятые из предыстории);
   - `proficiencies`: владения класса из каталога;
   - `known_spells`: `guaranteed_spells` + добор из `spell_pool` до `spell_pick`; каждый id проверяется на принадлежность `class.spell_ids` и уровень 0/1;
   - `abilities`: случайные `ability_pick` из `ability_pool` (принадлежность классу и `min_level <= 1`);
   - `equipment`: случайные `weapon` из `weapon_pool`, `armor` из `armor_pool` (или `null`, если пул пуст), `trinket` из `trinket_pool`; перед генерацией конфигурация сверяется с владениями класса: `weapon_category` `simple_*`/`martial_*` требует `weapons_simple`/`weapons_martial`, `armor_category` `light`/`medium`/`heavy` — `armor_light`/`armor_medium`/`armor_heavy`, щит — `shield` (иначе конфиг отклоняется с ошибкой);
   - `inventory`: `[{item_id: potion_item_id, quantity: potion_quantity}]`.
6. **`subclass_id`** — `null` (подклассы не входят в стартовый срез).
7. **Личность (`life`)**:
   - `personality.traits` (9 черт) и `personality.values` (7 ценностей) — случайные целые 20..90;
   - `bio` — случайный шаблон с подстановками; `strengths`/`weaknesses`/`preferences` — по 2 различных значения из пулов;
   - `state` — значения по умолчанию `CharacterLifeModel.default_life()["state"]`;
   - `goals` — 1 личная цель из `goal_templates`: `id = goal_<hex>_<id_suffix>`, `progress: 0`, `status: "active"`, валидный `trigger`, `progress_per_trigger`;
   - `memories: []`, `relationships: {}`.
8. **Боевые характеристики**: `base_*` класса + бонус редкости; `level = 1`, `xp = 0`, `hp = max_hp`, `alive = true`.
9. **Внешность (`appearance`)**: `hair`, `eyes`, `build`, `feature` из пулов и `height_cm` в диапазоне.
10. **Служебные поля**: `generation_seed` (нормализованный seed) — для воспроизводимости; сохраняются `SaveManager` (аддитивные поля героя не отбрасываются).
11. **Валидация**: `RpgProfileModel.validate(profile, catalogs, 1)`, затем `CharacterLifeModel.validate(life, hero_id)`. При ошибке — `{ok: false, error}` (без исключений и без «частично валидного» героя).

`validate_hero(hero, catalogs)` проверяет строковые поля (`id`/`name`/`class`/`rarity`), `level == 1`, `xp == 0`, `hp == max_hp >= 1`, неотрицательные `attack`/`defense`, валидность `life` и (при наличии) `rpg` по каталогам.

### Резервный герой

`HeroGenerator.generate_fallback(seed)` возвращает детерминированного героя без блока `rpg` (валидная `life`, `level 1`, класс из 5 базовых, `generation_seed`, `appearance`). Используется `GameSession._create_starting_party()`, если конфигурация или RPG-каталоги недоступны; такой герой проходит `CharacterLifeModel` и `SaveManager` (поле `rpg` необязательно).

## 5. Интеграция в новую игру

`GameSession.load_or_create()` при отсутствии сохранения вызывает `_create_starting_party()`:

- seed = `new_game_seed` (ненулевой — детерминированный, для тестов и симуляторов) либо случайный 31-битный (`Time.get_ticks_usec()` + `randi()`);
- герой генерируется `HeroGenerator` с реальными каталогами `data/rpg/*` и конфигурацией `data/hero_generator.json`;
- в `heroes` добавляется ровно один герой; `reserve` пуст; `starter_seed = seed`; `solo_start = true`;
- поля `starter_seed` и `solo_start` сохраняются в корне сейва (схема v2, аддитивно; старые сейвы без них получают `0`/`false` и работают как раньше — см. `docs/SOLO_START.md`).

## 6. Тесты и гарантии

`tests/test_hero_generator.gd` (194 проверки; этап 40: 20 классов, 15 хоумбрю-классов, 2 способности у хоумбрю-героев) и `tests/test_solo_start.gd` (912 проверок; сольные этажи 1–5 для всех 20 классов), а также `tests/test_homebrew_classes.gd` (2274 проверок; 600 seed по 15 хоумбрю-классам и все 20 классов: генерация/детерминизм/бой/сейв, призыв) проверяют:

- 250 seed: 100% героев проходят `HeroGenerator.validate_hero`, `RpgProfileModel.validate`, `CharacterLifeModel.validate`;
- разнообразие: все 20 классов, ≥ 5 народов, ≥ 6 предысторий, обе редкости, ≥ 150 различных имён, ≥ 5 видов оружия, ≥ 3 триггеров целей, вариативная внешность;
- отсутствие фиксированного ростера: ни один `id`/`name` не совпадает с `h001`–`h005`/`g101`–`g104`;
- структура: `id` формата `hero_<hex>`, `level 1`, `xp 0`, `hp == max_hp`, характеристики — перестановка стандартного массива, навыки = предыстория + допустимые классовые, заклинания только класса уровня ≤ 1 (базовые кастеры — 3, хоумбрю-кастеры — 4, не-кастеры — 0), 1 способность уровня 1 у базовых классов и 2 у хоумбрю-классов, экипировка по слотам (у класса без владений — пустые proficiencies и `weapon`/`armor: null`), 2 настоя, `life` с 1 целью и валидным триггером, `appearance`;
- детерминизм: один seed → идентичный герой; разные seed → разные `id`/герои; `0` и `"0"` нормализуются одинаково; отрицательный seed;
- вход не мутируется (каталоги и конфигурация сверяются по JSON до/после);
- негативные случаи: отсутствие каталогов/конфигурации, неизвестные класс/народ/предыстория, недопустимые предметы/заклинания/способности в конфигурации, оружие/броня вне владений класса, повреждённые вложенные структуры конфигурации — `ok=false` с понятной ошибкой без runtime-исключений;
- fallback-путь: `HeroGenerator.generate_fallback` валиден для `CharacterLifeModel`/`SaveManager`, сохраняется и загружается без `rpg`; `GameSession.load_or_create` при недоступных каталогах/конфигурации создаёт одного валидного fallback-героя и сохраняет solo-состояние; при недоступных правилах боя используется `BattleRulesLoader.fallback_rules()`, совпадающий с `data/battle_rules.json`;
- сохранение: `SaveManager.save_game` принимает сгенерированного героя (id, name, class, rarity, rpg, life, generation_seed, appearance) и fallback-героя без `rpg`; повреждённые `rpg`, редкость вне N/R/SR/SSR, отрицательный/нецелый `generation_seed`, невалидная внешность отклоняются;
- визуал: `ProceduralArt.hero_portrait` (96×96) и `battle_hero_sprite` (96×128) детерминированно строятся для произвольного `hero_<hex>` по классу/редкости.


## 7. Хоумбрю-классы dnd.su (этап 39; исторический срез — актуальный состав 20 классов см. §8)

В `class_ids` и `class_templates` добавлены 6 играбельных хоумбрю-классов (алхимик, кровавый охотник, шаман, воевода, звездочёт, магус); каждый получает обе сигнатурные способности (`ability_pick: 2`), кастеры — 4 известных заклинания уровня 0–1 из адаптированного списка класса. Валидность на 250 seed всех 11 классов — `tests/test_hero_generator.gd`, 240 seed по хоумбрю-классам — `tests/test_homebrew_classes.gd`; детали, способности и адаптации — `docs/HOMEBREW_CLASSES.md`.

## 8. Этап 40 — все 20 играбельных классов (15 хоумбрю dnd.su)

- В `class_ids`/`class_templates` добавлены оставшиеся 9 хоумбрю-классов: Мистик, Егерь, Хранитель рун, Савант, Альтернативный Варвар, Альтернативный Воин, Альтернативный монах, Альтернативный Плут, Неупокоенная душа (подробности, способности и адаптации — `docs/HOMEBREW_CLASSES.md` §11).
- Все 20 классов: `ability_pick: 2` у 15 хоумбрю (обе сигнатурные способности), `ability_pick: 1` у 5 базовых; новые 9 классов — не кастеры (`spell_pick: 0`, пустые `spell_pool`/`guaranteed_spells`); кастеры прежние: Маг, Поддержка, Шаман, Звездочёт, Магус.
- Ограничения экипировки: «Альтернативный монах» — без брони (только простое/воинское оружие); «Неупокоенная душа» — без оружия и брони (пустые `proficiencies` источника, `weapon: null`, `armor: null`, безделушка обязательна). `HeroGenerator.validate_hero`, `RpgProfileModel` и `SaveManager` принимают такие профили.
- `forbidden_names` дополнены 9 новыми именами героев призыва (`g111`–`g119`); генератор не выдаёт их новым героям.
- Проверки: 250 seed (20 классов) — `tests/test_hero_generator.gd` (194); 600 seed (15 хоумбрю × 40) + 100 доп. seed + сейв-раундтрип всех 20 классов — `tests/test_homebrew_classes.gd` (2274); сольные этажи 1–5 для всех 20 классов — `tests/test_solo_start.gd` (912) и `tools/balance_sim.gd -- --solo` (все 20 классов 100% на этажах 1–5, 0 гибелей).
