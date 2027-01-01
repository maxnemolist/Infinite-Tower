# AUTHORED_HEROES — авторские герои: стандарт, эталонный комплект Магнуса и аудит системы героев

**Статус:** этап H1 «Авторские герои: эталонный комплект Магнуса» (P0, между этапами 1 и 2 директивы V2.0), 2027-01-01.
**Ветка игры:** `feature/authored-heroes-magnus` (от `feature/v2-stage1-foundation`, стек на PR #55); ITDS: `feature/itds-60-authored-heroes-magnus` (от `feature/itds-59-stage1-foundation`). PR не сливаются в `main`.
**Основа:** решения владельца по системе героев (ниже, §1); `docs/CONCEPT_V2.md`; `docs/CHARACTER_LIFE_SYSTEM.md`; `docs/CONTENT_ARCHITECTURE.md`; `docs/ARCHITECTURE.md`; `docs/DECISIONS.md`; директива V2.0 §4, §7.2, §12, §15.
**Главный принцип:** игрок получает и развивает авторских персонажей с собственной историей и личностью, а не случайные комбинации характеристик и внешности.

---

## 1. Решения владельца по системе героев (зафиксированы в `docs/DECISIONS.md`)

1. **Хранение — основной репозиторий.** `content/heroes/<hero_id>/`: `hero.json` + `identity/` (`portrait`, `card`, `full_art`, `icon` — PNG с прозрачным фоном, где нужно) + `sprites/{idle,walk,attack,skill,hurt,death}/` (отдельные кадры PNG, сгруппированы по папкам) + `animations/` (JSON-манифест анимаций: FPS, последовательность кадров, параметры воспроизведения; спрайт-листы допустимы как доп. формат, но исходные кадры сохраняются) + `audio/{voice,effects}/` + `dialogue/{introduction.json,personal_story.json}`. Пример — `content/heroes/magnus/`. Структура согласована с существующей системой загрузки после аудита (§2, §6).
2. **Старт игры.** Первый герой — случайный из специального **настраиваемого стартового пула** готовых авторских героев (не процедурная генерация). Пул меняется без переписывания логики (`content/heroes/starter_pool.json`).
3. **Процедурная генерация.** `HeroGenerator` и связанные системы не удаляются без аудита зависимостей. Авторские герои — основной и единственный источник героев у игрока; процедурная генерация — инструменты разработчика, тесты, временные заглушки и совместимость со старыми сохранениями. Случайно сгенерированные герои не допускаются в основной игровой ростер новых игр без отдельного решения владельца.
4. **Разделение авторского и игрокского.** У героя автором фиксированы: имя/идентичность, народ, класс и специализация, характер/личность, биография/история, базовые визуальные особенности, индивидуальные особенности поведения, стартовые способности. Игрок развивает: уровень/характеристики, навыки/способности в рамках класса, экипировку, отношения, личную историю/жизненный опыт. Костюмы/визуальные варианты допускаются, не меняют личность и не ломают анимации/системы.
5. **Призыв и дубликаты.** Герои уникальны; повторное получение не создаёт второй экземпляр — игрок получает специальный ресурс развития героя. Существующие валюта, редкости и система призыва пока не удаляются и не упрощаются: сначала аудит текущей реализации, затем предложение изменений под новую концепцию (разрушительная переделка без согласования не выполняется). Аудит и предложение — §7; код призыва в этом этапе не менялся.
6. **Дополнительные требования.** Сначала полноценный эталонный комплект Магнуса; проверить импорт ресурсов, воспроизведение анимаций и отображение героя в игре; остальные девять героев — после утверждения технического и визуального стандарта (в этом этапе не делаются); не создавать дублирующие загрузчики/каталоги; feature-ветки, тесты, отдельные PR; `main` не меняется.

---

## 2. Аудит существующей системы героев (факты до этапа H1)

### 2.1. Данные и генерация

| Файл/класс | Факт |
|---|---|
| `data/heroes.json` | 11 619 байт, `schema_version: 1`, 5 стартовых героев `h001–h005` (Рейн, Лира, Элвин, Мира, Бран): `id/name/class/rarity/hp/attack/defense/rpg/life`. Читается `HeroContentLoader.load_starting_party()` (≤ `MAX_PARTY_SIZE = 5`). |
| `data/gacha_heroes.json` | 59 611 байт, `schema_version: 1`, 19 шаблонов призыва `g101–g119` (тот же формат). Читается `load_hero_templates()` (≤ `MAX_TEMPLATE_COUNT = 40`). Это фиксированные шаблоны, а не случайные комбинации. |
| `data/hero_generator.json` | ~29 КБ конфигурации генератора: `class_ids` (20 классов, включая homebrew-классы), `race_ids` (7), `background_ids` (10), `standard_array`, шаблоны имён/биографий/целей, `class_templates` (базы HP/атаки/защиты, пулы оружия/брони/заклинаний/способностей), `rarity_weights` (N 55 / R 45). |
| `scripts/domain/heroes/hero_generator.gd` | ~50,8 КБ. `generate(seed, catalogs, config, opts)` → герой `hero_<8hex>` с `rpg`, `life`, `appearance`, `generation_seed`, `rarity` N/R; `generate_fallback(seed)` — запись без RPG. Используется: `GameSession._create_starting_party` (новая игра, до H1), `GameSession.train_resident_class` (обучение обывателя, гл. 1515–1659), инструменты (`tools/balance_sim.gd`, `tools/campaign_sim.gd`), тесты (`test_hero_generator.gd`, `test_homebrew_classes.gd`, `test_solo_start.gd`, …). |
| `scripts/infrastructure/hero_content_loader.gd` | 149 строк до H1: `load_starting_party`, `load_hero_templates`, нормализация `id/name/class/rarity/hp/attack/defense`, валидация `life` через `CharacterLifeModel` и `rpg` через `RpgProfileModel`; кэш RPG-каталогов. Подключается через `preload` в ~35+ файлах (44 preload-ссылки на этапе 1, из них ~30 тестов) — **не переименовывался и не перемещался**. |
| `scripts/application/game_session.gd` (до H1) | Новая игра: `_create_starting_party` (стр. ~3661–3693) — `HeroGenerator.generate(seed, catalogs, config)`, при ошибке `generate_fallback`, последний рубеж — `SaveApplier.make_hero("hero_00000001", "Путник", "Воин", …)`; `starter_seed`, `solo_start = true`. Ростер/резерв: `promote_reserve_hero`, `demote_party_hero`, `swap_reserve_and_party` (уникальность id в отряде/резерве, лимиты `SaveManager.MAX_PARTY_SIZE = 5`, `MAX_RESERVE_SIZE = 20`); `get_collection_view` → `_collection_entry` (id, name, class, rarity, level, xp, hp, max_hp, attack, defense, alive, location, slot, in_party, duplicate_count). |

### 2.2. Призыв и дубликаты (факт до H1)

| Компонент | Факт |
|---|---|
| `data/gacha_banners.json` | 2 баннера: `banner_tower_call` (category `hero`, «Зов Башни»: 100 золота / ×10 за 900, редкости N 50 / R 35 / SR 12 / SSR 3, pity `sr_plus_pulls: 10`, `ssr_pulls: 80`, `duplicate_gold` N 10 / R 25 / SR 75 / SSR 250, пул — `h001–h005` и `g101–g119`) и `banner_foothold_call` (category `civilian`, обыватели). |
| `scripts/domain/gacha/gacha_service.gd` | ~11,5 КБ. `default_state()` (`total_pulls`, `banners`, `duplicates`), `normalize_state`, `banner_pity`, `roll_batch(banner, state, count, seed)` с детерминированным RNG от seed; редкости `N/R/SR/SSR/UR`; `duplicate_gold` в результат ролла не входит — обрабатывается сессией. |
| `scripts/infrastructure/gacha_content_loader.gd` | ~23,5 КБ. Валидирует баннеры/пул/шаблоны героев (включая cross-check `gacha_heroes.json`, `data/heroes.json`, категории, стоимости, pity). |
| `GameSession.summon_heroes` (стр. 2971–3156) | Уникальность: `owned` — множество id героев в `heroes` + `reserve` (включая полученных в этом же пакете). Новый герой добавляется в отряд (свободный слот) или резерв; при нехватке мест призыв отклоняется целиком (`roster_full`). Дубликат: **золото** по таблице `duplicate_gold[rarity]`, увеличение `gacha_state.duplicates[hero_id]`, повторный экземпляр героя не создаётся. Золото списывается только при успехе; pity-счётчики обновляются в `gacha_state.banners`; seed при `seed == 0` выводится детерминированно (`SeedPolicy.gacha_seed_for`); результат содержит `new_heroes`, `duplicate_count`, `duplicate_gold_total`, `pity`, события заданий. |
| Сохранение | `SaveManager` (`scripts/core/save_manager.gd`, схема `schema_version = 2`): `gacha` = `{total_pulls, banners, duplicates}`; валидация: ≤64 баннеров, ≤256 ключей `duplicates`, значения int32 ≥ 0; `heroes` ≤5, `reserve` ≤20, дубли id запрещены; `HERO_RARITIES = N/R/SR/SSR`. `SaveApplier` формирует 12 корневых полей схемы v2; unknown-поля героя сохраняются (герой хранится словарём, нормализуются только известные поля). |
| UI призыва | `game_view.gd`: кнопки `summon_button`/`summon_multi_button` (подписи из баннера, блокировка при `is_guild_locked`), вкладки категорий «Герои»/«Обыватели»; результаты призыва выводятся в лог. Коллекция показывает `duplicate_count` из `gacha_state.duplicates`. |

### 2.3. Личность, RPG и сохранения

- `CharacterLifeModel` (`scripts/domain/character/character_life_model.gd`): 9 черт (`courage…independence`), 7 ценностей (`loyalty…mutual_aid`), 7 состояний (`mood…motivation`), цели (≤5, триггеры `battle_victory`, `explore`, `study`, `training`, `social`, `rest`, …), память (≤20), отношения (≤8). `validate(life, id)` нормализует и отклоняет неизвестные поля.
- `CharacterLifeService` (`scripts/domain/character/character_life_service.gd`): события (бой, команда, активности), цели, память, отношения, идемпотентность `event_id` (этап 1).
- `RpgProfileModel` (`scripts/domain/rpg/rpg_profile_model.gd`): `ALLOWED_FIELDS` 11 (`race_id`, `class_id`, `subclass_id`, `background_id`, `ability_scores` 6 характеристик 3..20, `skills` (обязательны навыки предыстории + выбор класса), `proficiencies` (подмножество класса), `known_spells` (из списка класса), `abilities` (класс/специализация, `min_level`), `equipment` (weapon/armor/trinket), `inventory` (лечебные расходники 1..99)). Каталоги — `data/rpg/*` (13 каталогов; `classes.json` 36 классов, `subclasses.json` 241, `races.json` 87, `backgrounds.json` 86, `spells.json` 528, `items.json` 929 и др.).
- `SaveManager`: `REQUIRED_HERO_FIELDS` 10 (`id/name/class/level/hp/max_hp/attack/defense/alive/xp`); необязательные `rarity` (N/R/SR/SSR), `generation_seed` (int ≥ 0), `appearance` (строго `hair/eyes/build/feature/height_cm 50..250`), `rpg` (валидируется по каталогам на уровне героя), `life` (валидируется `CharacterLifeModel`); прочие поля героя переносятся как есть (аддитивная совместимость). Схема v2; миграции `SaveMigrations`.
- `SaveApplier`: `build_snapshot` (12 корневых полей), `apply_loaded`; legacy-миграции `life`/`rpg` ищут героя только в legacy `data/heroes.json` (`content_life_for_hero`/`content_rpg_for_hero` через `hero_content`), для id вне `h001–h005` — no-op.

### 2.4. Отображение героев (факт до H1)

- `AssetLibrary` (`scripts/presentation/ui/asset_library.gd`): `hero_texture(hero_id, class, rarity)` → PNG `assets/generated/portraits/heroes/<slug>.png` (122 PNG всего, `tools/build_placeholder_assets.gd`), иначе процедурный fallback `ProceduralArt.hero_portrait` (96×96); `battle_hero_texture` → `assets/generated/arena/heroes/<slug>.png` (96×128) / `ProceduralArt.battle_hero_sprite`.
- `ProceduralArt` (~186 КБ): `HERO_SPECS`/`ENEMY_SPECS`/`CITIZEN_PROFESSION_IDS`, гладкие плейсхолдеры (`SUPERSAMPLE`, bilinear); реальных пиксельных анимаций, кадров и звука в проекте не было (0 аудиофайлов, 0 кадров анимаций).
- `GameView` (`scripts/presentation/ui/game_view.gd`): карточки отряда/коллекции — `Button` с `icon = assets.hero_texture(...)` (ограничение 40 px), панель героя — `hero_detail_portrait` 72×72 + текст; `BattleArena` — спрайты `battle_hero_texture` (плейсхолдеры) с собственными процедурными эффектами; `HubLobby` — жители/герои через `AssetLibrary`.
- `tools/build_placeholder_assets.gd -- --check`: проверка 122 PNG и манифеста `assets/generated/manifest.json` (не сломан этапом H1).

### 2.5. Выводы аудита

1. Новая игра до H1 создавала **процедурно сгенерированного** героя (`hero_<8hex>`); авторские герои существовали только как 5 legacy-героев (`h001–h005`) и 19 шаблонов призыва (`g101–g119`).
2. У героев не было собственных визуальных ресурсов (портрет/карта/полный арт/иконка), кадров анимаций, манифеста анимаций, аудио и диалогов; отображение — общий процедурный плейсхолдер по классу/редкости.
3. Дубликаты призыва уже не создают второй экземпляр героя (уникальность по id в отряде/резерве), но вознаграждение — только золото + счётчик `gacha_state.duplicates`; специального ресурса развития героя нет.
4. Сохранения хранят героя словарём и переносят дополнительные поля (аддитивно), поэтому authored-запись с `life`/`rpg`/`appearance` совместима с `SaveManager`/`SaveApplier` без смены схемы v2; жёсткая валидация `rarity` (`N/R/SR/SSR`) и `appearance` учтена в маппинге (§5).
5. `GameSession` уже не содержит файлового I/O (этап 1), контент идёт через `ContentRegistry` — новый вид `heroes` встроен туда без дублирующего загрузчика (§6).

---

## 3. Стандарт authored-hero (эталон H1)

### 3.1. Структура папки героя

```
content/heroes/
├── index.json                      # индекс вида "heroes" (ContentRegistry)
├── starter_pool.json               # настраиваемый стартовый пул (§4)
└── magnus/                         # <hero_id>: [a-z0-9_], ≤ 64
    ├── hero.json                   # Character Data + Behaviour + ссылки на Visual
    ├── identity/
    │   ├── portrait.png            # 64×64
    │   ├── card.png                # 96×128
    │   ├── full_art.png            # 128×192
    │   └── icon.png                # 24×24
    ├── sprites/
    │   ├── idle/000.png … 003.png  # 4 кадра
    │   ├── walk/000.png … 005.png  # 6 кадров
    │   ├── attack/000.png … 004.png# 5 кадров
    │   ├── skill/000.png … 005.png # 6 кадров
    │   ├── hurt/000.png … 001.png  # 2 кадра
    │   └── death/000.png … 004.png # 5 кадров
    ├── animations/animations.json  # fps/loop/кадры/события
    ├── audio/
    │   ├── voice/line_intro_01.wav, line_battle_01.wav, line_story_01.wav
    │   └── effects/cast_arcane.wav, blade_strike.wav, hurt_01.wav, step_01.wav, death_01.wav
    └── dialogue/
        ├── introduction.json
        └── personal_story.json
```

- `content/heroes/index.json`: `{schema_version: 1, kind: "heroes", entries: [{id, path: "heroes/<id>/hero.json"}]}`. Путь сущности обязан быть стандартным `heroes/<id>/hero.json` (проверяет `AuthoredHeroAdapter`).
- `content/manifest.json`: `content_version` `0.1.0 → 0.2.0`, `kinds: ["heroes"]`, пак `authored_heroes`; legacy-пак сохранён. Кредиты: `content/heroes/magnus` — оригинальный ресурс проекта, генератор `tools/build_hero_assets.gd`.
- Костюмы (резерв стандарта): необязательное поле `costumes: [{id, name, dir}]` (≤4; `dir` — существующая папка внутри героя). Костюм не меняет личность/память/отношения и не ломает анимации; в H1 у Магнуса `costumes: []`, валидатор проверяет структуру.
- Спрайт-листы не используются как основной формат: исходные кадры PNG хранятся по папкам; листы допустимы как производный формат.

### 3.2. Визуальный стандарт

| Параметр | Значение |
|---|---|
| Внутреннее разрешение / сетка | 640×360, тайлы 16 px (директива §12); спрайт-кадр 48×48 = 3×3 тайла |
| Фильтрация | nearest (`TEXTURE_FILTER_NEAREST` в витрине и карточках), integer scaling (спрайт витрины ×2 = 96×96) |
| Формат PNG | 8-bit RGBA (color type 6), прозрачный фон; валидатор требует наличие и прозрачных (alpha 0), и непрозрачных пикселей |
| `identity/icon.png` | 24×24 — мини-бюст/символ героя |
| `identity/portrait.png` | 64×64 — бюст для панели героя/карточек |
| `identity/card.png` | 96×128 — карточка героя (полный рост + рунная рамка) |
| `identity/full_art.png` | 128×192 — полный авторский арт (полный рост + фон-мотив) |
| `sprites/*` | 48×48; точка привязки (ступни) `anchor = (24, 46)`; персонаж ~40 px ростом, поля для замаха/эффектов |
| Палитра | `identity.appearance.palette`: 3–8 цветов `#rrggbb`; для Магнуса 8 цветов (см. §3.3) |
| Анимации (минимум кадров) | `idle` 4 (loop, 6 fps), `walk` 6 (loop, 10 fps), `attack` 5 (one-shot, 12 fps, событие `hit` на кадре 2), `skill` 6 (one-shot, 10 fps, событие `cast` на кадре 4), `hurt` 2 (one-shot, 10 fps), `death` 5 (one-shot, 8 fps) |
| FPS | целое 1..30; `loop` зафиксирован стандартом: `idle/walk` — true, `attack/skill/hurt/death` — false |
| Аудио | `audio/voice` и `audio/effects`: минимум по 1 файлу, форматы `.wav` (RIFF/WAVE) или `.ogg` (OggS) |
| Диалоги | `dialogue/introduction.json` и `dialogue/personal_story.json` (схема §3.4) |

Обоснование набора кадров: 48×48 при 16 px тайле читается на 640×360 и в integer-масштабе ×2; 4 кадра покоя (дыхание/мигание), 6 — полный цикл шага (контакт/перенос/проход ×2), 5 — замах/разгон/удар/проводка/возврат, 6 — концентрация/рост рунного круга/вспышка/спад, 2 — толчок+восстановление, 5 — оседание/падение. WAV 16-bit PCM mono 22050 Hz — без внешних зависимостей.

### 3.3. Схема `hero.json`

Обязательные поля (неизвестные поля запрещены — `unknown_field`):

| Поле | Тип | Назначение / проверка |
|---|---|---|
| `schema_version` | int = 1 | версия формата |
| `kind` | `"hero"` | маркер authored-сущности |
| `id` | slug | = id в индексе и имени папки; `[a-z0-9_]{1,64}` |
| `name` | строка | имя героя |
| `title` | строка | авторский титул/эпитет |
| `class` | строка | отображаемое имя класса; должно совпадать с `name` класса из `data/rpg/classes.json` (`class_label_mismatch`) |
| `rarity` | `N/R/SR/SSR` | редкость (совместима с `SaveManager.HERO_RARITIES`) |
| `hp`, `attack`, `defense` | int | `hp ≥ 1`, `attack/defense ≥ 0` — стартовые боевые характеристики |
| `rpg` | объект | профиль `RpgProfileModel` (11 полей): народ/класс/специализация/предыстория/характеристики/навыки/владения/заклинания/способности/экипировка/инвентарь; валидируется по `data/rpg/*` |
| `life` | объект | `CharacterLifeModel`: `personality` (9 черт, 7 ценностей, `bio` — обязателен непустой, strengths/weaknesses/preferences), `state` (7 шкал), `goals` (≤5), опц. `memories`/`relationships` |
| `identity` | объект | авторская идентичность (ниже) |
| `behavior` | объект | авторские особенности поведения (ниже); рантайм-эффекта в H1 не имеет (личность в игре — `life`), задел для ИИ этапа 6 |
| `assets` | объект | ссылки на ресурсы (ниже) |
| `costumes` | массив | необязательно; `[{id, name, dir}]`, ≤4 (в H1 `[]`) |

`identity` (обязательны: `biography`, `history`, `personality_summary`, `appearance`, `starting_abilities`; опц. `origin`, `affiliation`):

- `biography` — строка ≥ 40 символов (авторская биография, отдельная от `life.personality.bio`);
- `history` — 2–8 значимых событий (строки);
- `personality_summary` — строка;
- `appearance`: `height_cm` (50..250), `build`, `hair`, `eyes`, `feature` (непустые строки), `palette` (3–8 `#rrggbb`); совместимо с `SaveManager._validate_hero_appearance`;
- `starting_abilities`: `spells` (id заклинаний), `abilities` (id способностей), `signature_techniques` (1–6: `{name, type: "ability"|"spell", id, description}`), `equipment` (`weapon/armor/trinket`), `inventory`. Множества `spells/abilities` и `equipment/inventory` обязаны совпадать с `rpg` (`starting_abilities_mismatch`); id приёмов существуют в каталогах и в стартовом наборе героя.

`behavior` (все поля обязательны): `role`, `temperament`, `decision_style` (строки), `combat_priorities` (непустой массив), `preferred_activities` (подмножество `rest/training/study/social/explore`), `initiative_bias` (`{активность: 0..100}`), `refusal_triggers` (непустой массив), `battle_lines` (1–12: `{situation, text}`, ситуации `battle_start/ally_hurt/low_hp/skill_use/victory/defeat`).

`assets`: `identity: {portrait: "identity/portrait.png", card: "identity/card.png", full_art: "identity/full_art.png", icon: "identity/icon.png"}`; `sprites_dir: "sprites"`; `animations: "animations/animations.json"`; `audio: {voice: "audio/voice", effects: "audio/effects"}`; `dialogue: {introduction: "dialogue/introduction.json", personal_story: "dialogue/personal_story.json"}` — значения фиксированы стандартом.

### 3.4. `animations/animations.json` и диалоги

```json
{
  "schema_version": 1,
  "hero_id": "magnus",
  "frame_size": {"width": 48, "height": 48},
  "anchor": {"x": 24, "y": 46},
  "animations": {
    "idle":   {"fps": 6,  "loop": true,  "frames": ["sprites/idle/000.png", "…"], "events": []},
    "attack": {"fps": 12, "loop": false, "frames": ["sprites/attack/000.png", "…"], "events": [{"frame": 2, "type": "hit"}]}
  }
}
```

Проверяется: `schema_version = 1`, `hero_id` = id героя, `frame_size = 48×48`, `anchor = (24, 46)`, наличие всех 6 анимаций (лишние имена запрещены — `unknown_animation`), `fps` 1..30, `loop` по стандарту (`bad_loop`), `frames` = `sprites/<анимация>/NNN.png` подряд с `000`, минимум кадров по стандарту, каждый кадр — существующий PNG 48×48 RGBA с прозрачным фоном, лишние PNG в папке анимации запрещены (`orphan_frame`), события `{frame, type[, name]}` — `frame` в диапазоне кадров.

Диалоги (простые документированные схемы под будущий Narrative этапа 8):
- `introduction.json`: `schema_version: 1`, `hero_id`, `dialogue_id`, `title`, `context` (опц.), `next` (опц.), `lines`: непустой массив `{id, speaker, emotion?, text, portrait?}`; `id` уникальны, `text` непустой; `portrait` — относительный путь без `..`/`\`/`:`.
- `personal_story.json`: `schema_version: 1`, `hero_id`, `story_id`, `title`, `chapters`: непустой массив `{id, title, trigger?, required_level? (1..20), lines: […]}`; id глав уникальны.

### 3.5. Генератор эталонных ресурсов

`tools/build_hero_assets.gd` (Godot headless, детерминированный, оригинальная процедурная пиксельная графика; внешние ассеты не используются):
- `Godot_v4.8-stable_win64.exe --headless --path . --script res://tools/build_hero_assets.gd` — собирает 40 файлов (4 identity PNG + 28 кадров + 8 WAV) в `content/heroes/magnus/`;
- `… -- --check` — пересобирает в памяти и сравнивает побайтно с файлами (exit 1 при расхождении/отсутствии). Текущий статус: 40 файлов, `--check` exit 0.
- `tools/validate_content.gd -- --check` — валидатор контента (§6.3).

### 3.6. Магнус — эталонный герой H1 (оригинальный)

- **Имя/титул:** Магнус, «Хранитель обугленных страниц». **Народ:** человек. **Класс:** Магус (`class_magus`), **специализация:** Орден Чароборцев (`subclass_magus_orden_charobortsev`), **предыстория:** Мудрец (`background_sage`). **Редкость:** SR. **Стартовые характеристики:** hp 118, attack 26, defense 6.
- **Личность:** сдержанный, наблюдательный переписчик, потерявший архив в пожаре; ценит терпение, точность и защиту товарищей (черты: caution 71, patience 76, curiosity 84, discipline 79, courage 62; ценности: duty 74, justice 70, loyalty 66). Цели: «Собрать обугленные страницы Башни» (`study`), «Не допустить нового пожара» (`battle_victory`).
- **Стартовые способности:** заклинания `spell_ray_of_frost`, `spell_shocking_grasp`, `spell_shield`, `spell_magic_missile`; способности `ability_magus_arcane_strike` («Тайный выпад»), `ability_magus_runic_ward` («Рунная защита»); экипировка `item_guard_blade` / `item_leather_armor` / `item_scout_lantern`; инвентарь `item_restoration_draught` ×2.
- **Визуал:** пепельно-серые волосы с огненно-рыжей прядью, янтарные глаза, шрам у брови, тёмно-синее пальто с оранжевой отделкой, красно-оранжевый шарф, рунный клинок; палитра `#14121c #2d3246 #c94f2c #e2853a #b8b2a8 #d9a07a #ffb347 #7ed8e8`.
- **Диалоги:** `introduction.json` (5 реплик, знакомство у гильдии), `personal_story.json` (3 главы «Запах гари», «Руна на ладони», «Тот, кто хранил огонь»). **Аудио:** 3 вокальных «подсказки» (синтезированные тоновые фразы-заглушки, не запись голоса) + 5 эффектов.

---

## 4. Настраиваемый стартовый пул

**Файл:** `content/heroes/starter_pool.json` (выбран вместо секции в индексе, чтобы индекс оставался чистым списком сущностей, а пул можно было менять/переопределять независимо и читать как под-индекс `ContentRegistry.get_index("heroes", "starter_pool")` — механизм под-индексов уже есть с этапа 1, дублирующего загрузчика не требуется).

```json
{
  "schema_version": 1,
  "kind": "starter_pool",
  "note": "…",
  "heroes": ["magnus"]
}
```

- Валидация (`HeroContentLoader.validate_starter_pool`, вызывается `AuthoredHeroAdapter.validate_starter_pool` и CLI): `schema_version = 1`, `kind = "starter_pool"`, непустой массив `heroes` из slug-ов без дублей, каждый id есть в `content/heroes/index.json` (`unknown_ref`), неизвестные поля запрещены.
- Выбор: `HeroContentLoader.select_starter_hero_id(pool_ids, seed)` → при пуле из 1 героя всегда он; при 2+ — `SeedPolicy.starter_pool_index(seed, pool_size)` = `mix_int(normalize_seed(seed), "starter_pool|size=N") % N` (FNV-1a 32-bit). Одинаковый seed и размер пула всегда дают один и тот же индекс; разные seed **могут** давать разных героев (для пула из 2 достижимость обоих проверяется тестом; при больших пулах возможны коллизии mod N). Пул из 1 героя → Магнус для любого seed. Runtime дополнительно фильтрует пул: дубликаты id пропускаются, неизвестные индексу id отбрасываются с предупреждением (чтобы повреждённый пул не приводил к fallback при наличии валидных героев).
- Новая игра (`GameSession._create_starting_party`): `used_seed = _generate_new_game_seed()` (инъекция `new_game_seed` для тестов; случайный seed только здесь) → `get_authored_starter_pool_ids()` → `select_starter_hero_id` → `get_entity("heroes", id)` → `HeroContentLoader.authored_hero_to_runtime` → герой в `heroes[0]`, `starter_seed = used_seed`, `solo_start = true`. `HeroGenerator` в новой игре **не вызывается**.
- Последний рубеж (RPG-каталоги или authored-контент недоступны): минимальная валидная запись `SaveApplier.make_hero("hero_00000001", "Путник", "Воин", 100, 12, 5)` + `rarity = "N"` + `default_life()` (без `rpg`, без `generation_seed`) — это не сгенерированный герой.
- Добавление героя в пул: положить комплект `content/heroes/<id>/`, добавить запись в индекс и id в `starter_pool.json` — код не меняется (проверено тестом с двумя героями `magnus`/`magnus_alt` на временном контенте).

---

## 5. Маппинг authored-героя в runtime-модель

`HeroContentLoader.authored_hero_to_runtime(entity, base_dir, catalogs)` (валидирует сущность, затем конвертирует; при ошибке `{ok:false, error, errors, hero:{}}`):

| Runtime-поле героя | Источник / значение |
|---|---|
| `id` | `hero.json.id` (`magnus`) |
| `name`, `class`, `rarity` | `hero.json` (строки; `class` сверен с каталогом классов) |
| `title` | `hero.json.title` (доп. поле; переживает сохранение — `SaveManager` переносит неизвестные поля героя) |
| `level`, `xp`, `alive` | `1`, `0`, `true` (старт) |
| `hp`, `max_hp`, `attack`, `defense` | `hero.json.hp/attack/defense` (`max_hp = hp`) |
| `life` | нормализованный `hero.json.life` через `CharacterLifeModel.validate` (характер, ценности, цели, состояние, память/отношения при наличии) |
| `rpg` | нормализованный `hero.json.rpg` через `RpgProfileModel.validate(level 1)` (вариант `class_magus` + Орден Чароборцев; способности `min_level ≤ 1`) |
| `appearance` | `identity.appearance` → `{hair, eyes, build, feature, height_cm}` (формат `SaveManager`) |
| `content_source` | `"authored"` (маркер происхождения; не файл и не путь; сохранён в сейве) |
| `generation_seed` | **отсутствует** (не процедурная генерация) |

Совместимость:
- `SaveManager._validate_hero` принимает запись (обязательные 10 полей, `rarity SR`, `appearance` 186 см и строки, `life`/`rpg` валидны по каталогам); неизвестные поля (`title`, `content_source`) сохраняются.
- Сейв v2 не менялся: `save_progress()` → JSON с `heroes[0].id = "magnus"` → `load_or_create()` восстанавливает героя, прогресс, seed и solo-фазу (тест `test_authored_heroes.gd`).
- Старые сейвы (5/9 legacy-героев `h001–h005`, `g101–g104`, сгенерированные `hero_<hex>`) читаются без изменений; `get_authored_hero_view` для них пуст, UI использует прежний fallback.
- `CharacterLifeService`/`CharacterLifeModel`, RPG-прогрессия/экипировка/бой работают с authored-героем как с любым героем (он проходит те же модели). Особенности authored-героя (личность, цели, стартовые способности) — стартовое состояние; дальше игрок развивает героя штатными системами (уровень, навыки в рамках класса, экипировка, отношения, память).
- `SaveApplier.migrate_legacy_life`/`migrate_legacy_rpg` для id вне `data/heroes.json` ничего не делают — authored-данные не перезаписываются.

---

## 6. Content System: интеграция без дублирования

### 6.1. `HeroContentLoader` (расширение существующего загрузчика)

Файл `scripts/infrastructure/hero_content_loader.gd` **не переименован и не перемещён**; legacy-API (`load_starting_party`, `load_hero_templates`, `last_error`) сохранён без изменения поведения. Добавлены методы authored-героев:
- `read_authored_starter_pool(base_dir)`, `validate_starter_pool(base_dir, pool, known_ids)`;
- `validate_authored_hero(base_dir, hero_id, entity, catalogs, check_assets := true)` — полная строгая валидация (схема `hero.json` включая обязательный `kind`, RPG-ссылки, `life`, `identity`, `behavior`, `assets` (PNG/размеры/альфа/прозрачность, лишние файлы/папки — `orphan_asset`), `animations.json` (fps/loop/кадры/события/лишние кадры), аудио (WAV/OGG), диалоги, костюмы). `check_assets = false` — только данные/структура/ссылки без файлового I/O (используется runtime-конвертацией: в экспортированной сборке PNG/WAV упакованы импортированными ресурсами, а не исходными файлами);
- `authored_hero_to_runtime(entity, base_dir, catalogs)`;
- `build_authored_hero_view(entity, base_dir)` — view-модель для UI (пути ресурсов, разрешённые относительно `base_dir`; для не-authored id — `{available: false}`);
- `resolve_authored_asset_path(base_dir, hero_id, relative)` — безопасное разрешение пути (префикс папки героя);
- `select_starter_hero_id(pool_ids, seed)`.

Структурированные ошибки: `{code, kind:"heroes", id, file, field, message, hint}`. Основные коды: `unknown_field`, `missing_field`, `bad_type`, `bad_value`, `bad_id`, `schema_version_unsupported`, `class_label_mismatch`, `invalid_rpg`, `rpg_catalogs_unavailable`, `invalid_life`, `missing_authored_personality`, `starting_abilities_mismatch`, `unknown_ref`, `missing_asset`, `orphan_asset`, `invalid_png`, `bad_asset_size`, `bad_asset_format`, `bad_asset_alpha`, `unknown_animation`, `bad_loop`, `orphan_frame`, `invalid_audio`, `unsupported_audio_format`, `file_not_found`, `duplicate_id`, `empty_list`, `bad_entity_path`.

**Runtime vs проверка файлов (экспорт).** `authored_hero_to_runtime` (новая игра) валидирует данные/схему/ссылки без чтения PNG/WAV с диска — в экспортированной сборке (Android/PCK) бинарные ресурсы существуют как импортированные `.ctex`/`AudioStream`, а не как исходные файлы; UI загружает текстуры через `AssetLibrary.texture_from_path` (импортированный ресурс → исходный PNG в редакторе, при отсутствии — `null` и fallback). Файловая валидация (размеры/альфа/кадры/WAV/каталоги) выполняется `tools/validate_content.gd -- --check`, `ContentRegistry.validate_all` (валидатор вида) и тестами в редакторском окружении. `ContentRegistry` `duplicate_global_id` проверяет уникальность id между видами `content/` (manifest kinds + каталоги с `index.json`); legacy/RPG-каталоги проверяются своими загрузчиками.

### 6.2. `ContentRegistry` kind `"heroes"` и `AuthoredHeroAdapter`

- `ContentRegistry` (этап 1) уже читает `content/heroes/index.json` и сущности по `entries[].path`: `get_entity("heroes","magnus")`, `list_ids("heroes")`, `has`, `read_index`, `get_index("heroes","starter_pool")`, кэш/`unload`, события. Добавлены:
  - `set_kind_validator(kind, callable)` / `clear_kind_validators()` — реестр не знает схем контента; валидаторы подключаются адаптерами и вызываются в `validate_all()` для каждой сущности вида, ошибки попадают в общий структурированный список;
  - глобальная проверка уникальности id в `validate_all()` (`duplicate_global_id`) — одна сущность не может иметь один id в разных видах.
- `scripts/infrastructure/content/authored_hero_adapter.gd` — **тонкий адаптер, не копия загрузчика**: регистрирует валидатор вида `heroes` (проверка стандартного пути `heroes/<id>/hero.json` → `bad_entity_path`, затем `HeroContentLoader.validate_authored_hero` с RPG-каталогами из `registry.legacy_data("rpg_catalogs")`) и `validate_starter_pool(registry)`. Подключается в `GameSession._init` (хранится в `session.authored_hero_adapter`, чтобы `Callable` жил вместе с реестром), в CLI и тестах.
- Игровые системы не получают жёстких путей героев: `GameSession` запрашивает у `content_registry` сущность/индекс, а view-модель строит `HeroContentLoader` (пути разрешены infrastructure-слоем); `GameView`/`HeroShowcase` работают с готовыми путями view-модели через `AssetLibrary.texture_from_path(path)`.

### 6.3. Валидатор `tools/validate_content.gd`

```
Godot_v4.8-stable_win64.exe --headless --path . --script res://tools/validate_content.gd -- --check
```

Проверяет `content/manifest.json` (kinds включает `heroes`), индексы, сущности, ссылки `*_ref`/`*_refs`, authored-героев (схема/RPG/life/ресурсы/анимации/аудио/диалоги), глобальную уникальность id и стартовый пул. Вывод: при чистоте — `Content validation passed: content_version=0.2.0, kinds=[...], heroes=1, errors=0` (exit 0); иначе структурированные строки `CONTENT_ERROR [code] kind/id file#field: message | hint: …` и exit 1. Поддерживает `--base=<путь>`. Текущий статус: exit 0.

---

## 7. Отображение и анимации в игре

- `scripts/presentation/ui/hero_showcase.gd` (`HeroShowcase`, `VBoxContainer`): показывает `icon/card/full_art` (icon 24×24, card 96×128, full_art 128×192 — native размеры, nearest) и кадры спрайта и проигрывает анимации по манифесту: `play(name)`, `advance(delta)` (детерминированный шаг, `_process` вызывает его же), сигналы `frame_changed`, `event_triggered`, `animation_finished`; статус «Покой · кадр 1/4 · 6 FPS»; кнопки 6 анимаций; пустое состояние «Нет авторского комплекта героя». Спрайт-кадр 48×48 масштабируется ×2 (96×96) nearest.
- `GameView`: кнопка «Витрина героя» в панели героя (доступна только для authored-героя, иначе disabled + tooltip), оверлей `showcase_overlay` (по образцу оверлея хаба, внутри `ScrollContainer` — адаптивен к 800×450/1280×720/1920×1080), кнопка «Закрыть»; `set_authored_views(views)`; карточки отряда/коллекции и портрет панели героя используют `identity/portrait.png` authored-героя, иначе прежний `AssetLibrary.hero_texture` (fallback). `HeroShowcase` получает view через `GameSession.get_authored_views(ids)` (кэш на сессию, сброс в `load_or_create`).
- `GameSession`: `get_authored_hero_view(hero_id)`, `get_authored_views(ids)`, `get_authored_identity_map(ids)`, `get_authored_starter_pool_ids()`.
- `AssetLibrary.texture_from_path(path)` — загрузка произвольного разрешённого пути (импортированный ресурс → PNG из байтов), путь строит не UI.
- Новая игра отображает Магнуса: в карточке отряда/коллекции (иконка 64×64 portrait), панели героя (портрет 64×64, текст с именем/классом/личностью/RPG), витрине (idle/walk/attack/skill/hurt/death, card/full_art/icon).
- **Не подключено в H1:** authored-анимации в `BattleArena` (арена продолжает использовать `battle_hero_texture` 96×128; интеграция — этап 5/9), воспроизведение аудио (`audio/voice|effects` только валидируются и лежат в контенте), проигрывание диалогов (`dialogue/*.json` — данные под Narrative этапа 8), костюмы (только схема/валидация).

---

## 8. Реализовано в H1 vs Proposal / не реализовано

**Реализовано (этот этап):**
1. `content/heroes/magnus/` — полный оригинальный эталонный комплект (hero.json, 4 identity PNG, 28 кадров спрайтов, animations.json, 8 WAV, 2 JSON диалогов); `content/heroes/index.json`, `starter_pool.json`, `manifest.json` 0.2.0 (`kinds: ["heroes"]`).
2. `tools/build_hero_assets.gd` (+`--check`, 40 файлов) и `tools/validate_content.gd -- --check`.
3. Расширение `HeroContentLoader` (валидация/конвертация/пул/view/пути) + `AuthoredHeroAdapter` + `ContentRegistry` kind validators + `duplicate_global_id`.
4. `GameSession`: новая игра из стартового пула по seed (детерминированно), runtime-конвертация (данные/ссылки без файлового I/O — пригодна для экспорта), view-API; `SeedPolicy.starter_pool_index`; runtime-фильтр пула (дубликаты/неизвестные id); fallback без генератора; `HeroGenerator` не используется для новой игры. `HeroGenerator` остаётся для инструментов/тестов/legacy; `train_resident_class` в играх с авторским ростером отклоняется (`authored_roster_only`) до отдельного решения владельца, старые сейвы без авторских героев работают как раньше.
5. UI: `HeroShowcase`, оверлей «Витрина героя», authored-портреты в карточках/панели; отображение Магнуса в реальной игре; адаптивность проверена тестами на 800×450/1280×720/1920×1080.
6. Тесты: `tests/test_authored_heroes.gd` (226), `tests/test_hero_animation.gd` (94), `tests/test_hero_showcase.gd` (72); осознанно обновлены проверки стартового героя в 9 существующих наборах (список и причины — `docs/DEVELOPMENT_LOG.md`, этап H1); итог полного прогона — 59 наборов / 21572 passed / 0 failed.
7. Документация: этот документ, `DECISIONS`, `CONCEPT_V2`, `CONTENT_ARCHITECTURE`, `CHARACTER_LIFE_SYSTEM`, `ROADMAP_V2`, `TECHNICAL_SPEC`, `TECHNICAL_DEBT`, `DEVELOPMENT_LOG`, `README`; ITDS `state/*`, `knowledge/*`.

**Proposal / не реализовано (ожидает решений/этапов):**
1. Остальные девять авторских героев — после утверждения стандарта владельцем (не создавались).
2. Призыв/дубликаты под новую концепцию (ресурс развития героя) — только аудит и предложение (§9); код `GachaService`/`summon_heroes`/баннеров/валют не менялся.
3. Перенос `data/heroes.json`/`data/gacha_heroes.json` в `content/heroes/*` — не выполнялся: legacy-герои (`h001–h005`, `g101–g119`) остаются источником для призыва/старых сейвов; по ROADMAP_V2 этап 2 больше не обязан переносить 24 legacy-героя (приоритет — авторские).
4. Интеграция authored-анимаций/спрайтов в `BattleArena` (позиционный бой/арена) и в мир исследования — этапы 2/5/9.
5. Narrative-проигрывание диалогов, озвучка, костюмы-ассеты, редактор/импорт спрайт-листов — этапы 8/9/10.
6. `ProceduralArt.HERO_SPECS`/`ENEMY_SPECS` остаются fallback-слоем (замена — этап 9); `train_resident_class` в играх с авторским ростером отклоняется (`authored_roster_only`) до решения владельца, в legacy-сейвах без авторских героев по-прежнему создаёт `hero_<hex>` (совместимость; см. §10, ITDS-101).
7. Удаление/переработка gacha-шаблонов и редкостей — не выполняется до решения владельца.

---

## 9. «Призыв и дубликаты»: аудит и предложение (ожидает решения владельца)

### 9.1. Аудит (факт)

- Герои в ростере уникальны: `summon_heroes` ведёт `owned` по `heroes` + `reserve`, повторный герой не добавляется; `promote/demote/swap` отклоняют дубли (`duplicate_hero_id`); `SaveManager` отклоняет дубли id в сейве.
- Дубликат сейчас даёт: золото `duplicate_gold[rarity]` (N 10 / R 25 / SR 75 / SSR 250 из `data/gacha_banners.json`) + `gacha_state.duplicates[hero_id] += 1` (отображается в коллекции как `duplicate_count`). Никакого ресурса развития героя нет.
- Валюта — золото (`session.gold`); редкости `N/R/SR/SSR` (в `GachaService.RARITIES` есть также `UR`, но `SaveManager.HERO_RARITIES` — `N/R/SR/SSR`); pity-состояние — `gacha_state.banners[banner_id]` (`pulls_since_sr_plus`, `pulls_since_ssr`); баннеры описаны в `data/gacha_banners.json` (2 баннера: герои и обыватели), пул героев ссылается на `h001–h005`/`g101–g119` из `data/gacha_heroes.json` + `data/heroes.json`.
- Сейв v2: `gacha:{total_pulls, banners, duplicates}`; `SaveManager._validate_gacha`: ≤64 баннеров, ≤256 ключей `duplicates` (id героя — непустая строка ≤64), значения int32 ≥ 0; корень сейва — фиксированные 12 полей (новые корневые поля без схемы v3 будут отброшены/не пройдут валидацию).

### 9.2. Предложение (не реализовано; код призыва не ломан)

1. **Ресурс:** «Искры героя» (`hero_sparks`) — персональный для героя ресурс развития (`hero_id → int`), начисляется при получении дубликата уникального героя. Таблица начисления по редкости (пример, настраивается в баннере): N 10 / R 25 / SR 50 / SSR 100. Название и таблица — на утверждение владельца.
2. **Хранение:** секция схемы сохранений **v3** `roster: {hero_sparks: {<hero_id>: int}}` (миграция `2→3` создаёт пустую секцию; аддитивное поле в v2 не подходит — `SaveManager` нормализует корень по фиксированному списку полей и отбросит неизвестное поле). Валидация: ≤256 ключей, id героя ≤64, значения int32 0..2^31-1, только известные/сохранённые id (неизвестный контент не удаляет данные — политика v3). Существующий `gacha.duplicates` сохраняется для совместимости/статистики (или помечается legacy — решение владельца). Опционально: одноразовая конвертация накопленных `duplicates` в искры по таблице при миграции (по умолчанию — без автоконвертации, чтобы не менять баланс без согласования).
3. **Призыв (`GachaService`/`summon_heroes`/баннеры):**
   - `GachaContentLoader` и схема баннера: новое необязательное поле `duplicate_sparks: {N,R,SR,SSR}` (fallback — таблица по умолчанию/`duplicate_gold`-подобная); в H1 не добавляется в `data/gacha_banners.json` до решения;
   - `summon_heroes`: ветка дубликата выдаёт `hero_sparks[hero_id] += duplicate_sparks[rarity]` и (переходно или по решению) сохраняет/убирает `duplicate_gold`; второй экземпляр героя не создаётся (инвариант уже соблюдён); результат получает `duplicate_sparks_total` и запись в `results[]`; `roster_full`/откаты/атомарность пакета сохраняются; редкости, pity, стоимости, золото и баннеры обывателей не меняются;
   - `GachaService.roll_batch` не меняется (редкости/seed/pity), меняется только обработка дубликатов в application-слое;
   - сохранение/загрузка: `roster` пишется/читается `SaveApplier`/`SaveManager` (v3, whitelist), старые v2 читаются.
4. **UI:** в результате призыва показывать «Искра героя: +N» (вместо/рядом с золотом); в коллекции/панели героя — счётчик искр и пометка «уже в ростере»; отдельный экран траты искр — позже (когда определены цели развития: уровни/способности/личная история).
5. **Тесты (при реализации):** дубликат не создаёт второго героя и начисляет искры по редкости; мультипризыв с дубликатами в одном пакете; лимиты/переполнение int32; миграция v2→v3 и чтение v2; валидация `roster`; баннер без `duplicate_sparks` (fallback); pity/редкости/стоимости неизменны; UI-текст и счётчики; золото не меняется сверх текущего правила (или меняется по решению).
6. **Открытые вопросы владельцу:** название ресурса (искры/осколки/печати героя); персональный (по герою) или общий; сохранять ли золото за дубликат; конвертировать ли старые счётчики дубликатов; на что тратится ресурс (уровень/способности/личная история/косметика); распространяется ли уникальность на legacy-героев призыва (`h001–h005`, `g101–g119`) при их переносе в authored-формат.

---

## 10. Открытые вопросы владельцу

1. Утверждение технического/визуального стандарта Магнуса (§3) и разрешение на создание остальных девяти героев по этому стандарту.
2. Призыв/дубликаты: название и модель ресурса развития героя, судьба золота за дубликат, объём схемы v3 (§9.2).
3. Судьба процедурной генерации в гильдейской механике `train_resident_class` и legacy-шаблонов призыва `g101–g119`/`h001–h005`. **В H1:** в новых играх с авторским ростером тренировка обывателя в сгенерированного героя заблокирована (`authored_roster_only`) — по решению владельца случайные герои не допускаются в основной ростер новых игр; в старых сейвах без авторских героев механика работает как раньше (совместимость). Требуется решение владельца: заменить обучение обывателя авторским героем/временным шаблоном, оставить исключение или отключить; legacy-шаблоны призыва мигрировать в авторские комплекты (этап 2/10) или оставить временным путём.
4. Нужны ли authored-анимации/спрайты в `BattleArena` уже на этапе 5 или достаточно витрины/исследования до этапа 9.
5. Аудио: синтезированные вокальные «подсказки» в `audio/voice` — приемлемая заглушка до записи голоса?

---

## 11. Независимый аудит H1 и исправления

Независимый read-only аудит diff (ветка `feature/authored-heroes-magnus`) выявил замечания; все исправлены до коммита:

- **H-1 (экспорт):** runtime-конвертация не должна читать исходные PNG/WAV (в PCK они импортированы) → `validate_authored_hero(..., check_assets := false)` для runtime (данные/схема/ссылки), файловая валидация остаётся в CLI/`validate_all`/тестах; тест «JSON-only контент без PNG/WAV → новая игра = Магнус» + UI грузит импортированные текстуры через `AssetLibrary.texture_from_path` (с защитой пути).
- **H-2 (честность отчётов):** фактические числа прогонов и результат аудита внесены в `DEVELOPMENT_LOG`, `README`, ITDS-документы; плейсхолдеры удалены.
- **M-1 (решение владельца):** `train_resident_class` в играх с авторским ростером теперь отклоняется (`authored_roster_only`; в hub-view `can_train_class=false`, `train_reason=authored_roster_only`, подпись в `CivilianFormatter.FAILURE_LABELS`); legacy-сейвы без авторских героев не затронуты (совместимость); тест на оба случая.
- **M-2 (игровая проверка):** добавлен детерминированный сольный прогон Магнуса: новая игра → бои этажей 1–5 `BattleManager` → победы/опыт/уровень/разблокировка гильдии (`test_solo_start.gd`, `_test_authored_magnus_solo_campaign`).
- **L-1:** `kind` обязателен в `hero.json` и `starter_pool.json` (код и тесты синхронизированы с документацией).
- **L-2:** все пути view-модели проходят `_is_safe_relative_path` (без `..`, `\`, `:`, ведущего `/`); `resolve_authored_asset_path` не срезает ведущий `/`; `AssetLibrary.texture_from_path` принимает только `res://`/`user://` без `..` и `\`; диалоговые портреты и костюмы проверяются тем же правилом.
- **L-3:** стартовый пул фильтруется в runtime: дубликаты и неизвестные индексу id пропускаются (предупреждение), выбор идёт по валидным героям.
- **L-4:** `HeroShowcase.advance` ограничивает число покадровых переходов (≤ 4 кругов), остаток большое delta прокручивает детерминированным прыжком по модулю; `frames: null`/не-массив отклоняются в `play`/`advance`; тесты huge delta и повреждённого view.
- **L-5:** пустой выбор героя сбрасывает `last_selected_hero_id` (кнопка витрины блокируется, витрина показывает пустое состояние); обновление UI для того же героя не перезапускает анимацию витрины (тесты).
- **L-6:** тест адаптивных размеров детерминированно вызывает `play("idle")` перед `advance` (не зависит от реального времени кадров).
- **L-7:** имя кода `duplicate_global_id` и область проверки (виды `content/`) согласованы в `CONTENT_ARCHITECTURE.md`.
- **L-8:** `validate_authored_hero` сообщает `orphan_asset` (лишние PNG в `identity/`, неизвестные папки/PNG в `sprites/`); `tools/build_hero_assets.gd -- --check` сообщает о лишних/устаревших PNG/WAV/OGG в каталогах героя; негативные проверки CLI выполняются вручную (см. `DEVELOPMENT_LOG`).
- **L-9:** `preview_screenshots/` добавлен в `.gitignore` (не только локальный exclude); скриншоты не коммитятся.
- **L-10:** шапки ITDS `state/BACKLOG.md`/`state/PLAN.md` обновлены на этап 45 / H1.
- **L-11:** формулировки «разные seed — разные герои» заменены на «могут давать разных»; одинаковый seed и размер пула детерминированы.

**Повторная проверка аудита (follow-up):** подтверждены исправления H-1, M-1, M-2, L-1…L-11; дополнительно закрыты Low-остатки: (а) аварийный старт без авторского контента помечается `content_source: "authored_fallback"` и тоже блокирует `train_resident_class` (`authored_roster_only`), проверено тестом; (б) обновление view-модели того же героя (hot-reload) отслеживается по подписи `HeroShowcase.view_signature_of` — анимация не перезапускается при неизменных данных и обновляется при изменении; (в) `show_hero` очищает спрайт, если `frames` повреждены (`play` вернул false) — не остаётся спрайт предыдущего героя; (г) `_validate_asset_tree` проверяет также лишние файлы в корне героя, `animations/`, `audio/` и `dialogue/` (неизвестные каталоги/файлы → `orphan_asset`); (д) устаревшие счётчики тестов/«6 наборов» в документации синхронизированы с фактическими. Для hub-tooltip: специфичные причины (`no_combat_talent`, `class_unavailable`) сохраняются, `authored_roster_only` показывается для боеспособных жителей.

**Не входило в исправления (открытые вопросы/следующие этапы):** authored-анимации в `BattleArena`/мире; Narrative/аудио-плееры; костюмы-ассеты; остальные 9 героев; призыв/дубликаты (proposal §9); Android/PCK-сборка не запускалась (H-1 закрыт архитектурно: runtime не зависит от raw-файлов; проверка на реальном APK — задача релизного этапа).
