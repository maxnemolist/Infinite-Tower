# Печати Зова, единый призыв, искры, авторские не-бойцы и обучение (этап N3a)

Документ фиксирует этап 56 / **N3a** концепции V2.1: рабочую экономику призыва,
единый общий пул трёх категорий, дубликаты → искры развития, авторских
не-бойцов (профессии и «без профессии») с обучением, туториальный этаж и
новый стартовый поток. Забеги/звёзды/первое прохождение/автоотчёт — этап N3b
(см. §10).

## 1. Валюта «Печати Зова» (`zov_seals`)

- Новая отдельная валюта `zov_seals` (поле `GameSession.zov_seals`, по умолчанию 0).
  Не продаётся за реальные деньги, к золоту не сводится.
- **data-driven конфиг:** `data/zov_economy.json` (`schema_version: 1`), загрузчик
  `scripts/infrastructure/zov_economy_loader.gd` (`ZovEconomyLoader`), legacy-вид
  `ContentRegistry` **`zov_economy`** (адаптер `LegacyContentAdapter`).
- Секция `seals`:

| Параметр | Значение | Смысл |
|---|---|---|
| `exchange_gold_cost` | 100 | золота за 1 единицу обмена |
| `exchange_seals_gain` | 10 | Печатей за 1 единицу обмена |
| `tutorial_reward` | 150 | награда за завершение обучения (хватает на 1 призыв ×1) |
| `floor_first_clear_reward` | 50 | **справочно/резерв** для сверки с контентом: фактическая награда — запись `{"seals": 50}` в `content/floors/floor_001/rewards/reward_floor_clear.json` (`once: true`); конфиг сам награду не начисляет |
| `floor_repeat_reward` | 15 | резерв для N3b (повторные забеги; в N3a не начисляется) |

- **Источники Печатей в N3a:**
  1. завершение туториального этажа — `complete_tutorial()` → +150 (однократно);
  2. первое прохождение этажа 1 — награда `floors/floor_001/rewards/reward_floor_clear`
     (запись `{"seals": 50}`, `once: true`; выдаётся Печатью Хранителя один раз);
  3. обмен золота — `GameSession.exchange_gold_for_seals(units = 1)` (см. ниже);
  4. задания — готового хука на Печати в N3a нет (награды заданий — золото/предметы), перенос в N3b.
- **Обмен золота:** `exchange_gold_for_seals(units)` — `units` единиц по
  `exchange_gold_cost → exchange_seals_gain` (100 золота → 10 Печатей за единицу,
  `units` в диапазоне 1..1000). Операция **атомарна**: при нехватке золота
  (`not_enough_gold`), неверном количестве (`invalid_units`), переполнении
  (`seals_limit`) или недоступной экономике (`economy_unavailable`) ни золото, ни
  Печати не меняются. Обратный обмен (Печати → золото) не предусмотрен.
  Обмен доступен и до обучения (это перевод валюты; сам Призыв закрыт до обучения).
- **UI:** верхняя панель хаба (`HubShell._echoes_label`) показывает реальный
  баланс «Печати Зова: N»; на экране «Призыв» — баланс, кнопка обмена
  «Обменять 100 золота → 10 Печатей» с сообщением о результате/отказе.
- **Сохранение (v3, аддитивно):** корневая секция `zov`:
  `{seals: int 0..2^31-1, sparks: {character_id: int 0..1000000}, summon: {total_pulls,
  pulls_since_sr_plus, pulls_since_ssr}}`. Отсутствующая секция у старых v2/v3-сейвов
  даёт дефолты (`SaveMigrations.default_zov_state()`, `SaveManager._validate_zov`).
  Схема остаётся `schema_version: 3`.

## 2. Единый общий призыв (`UnifiedSummonService`)

- Доменный сервис `scripts/domain/summon/unified_summon_service.gd` (чистый
  `RefCounted`: без UI, файлов, сохранений и системных часов; RNG —
  `RandomNumberGenerator` с явным seed; вход не мутируется).
- **Один общий пул/баннер** `banner_zov_call` «Зов Башни» (`data/zov_economy.json → summon`),
  без разделения «Герои/Обыватели» в новом экране.
- **Стоимость в Печатях Зова:** ×1 — 100, ×10 — 900 (10 призывов; скидка 10%
  относительно 10×100). Обоснование: 150 Печатей обучения = ровно один ×1;
  первый обмен 100 золота → 10 Печатей даёт ощутимый, но не мгновенный второй
  призыв; ×10 поощряет накопление.
- **Категории (веса `category_weights`, сумма 100):**
  - `fighter` — бойцы, вес 50;
  - `worker` — рабочие профессий (авторские граждане с `profession_id`), вес 30;
  - `unprofessed` — персонажи без профессии, вес 20.
  Сначала по весам выбирается категория, затем редкость по `rarity_rates`
  (`N 50 / R 35 / SR 12 / SSR 3`) **только среди доступных в категории редкостей**
  (у не-бойцов — N/R, поэтому внутри категории они перевзвешиваются: N≈58.8%,
  R≈41.2%), затем равновероятно запись пула.
- **Пул:**
  - бойцы: авторский герой `magnus` (`content/heroes`, `fighter_authored_heroes`)
    + временный legacy-пул из **24 фиксированных именованных шаблонов**
    (`data/heroes.json` h001–h005 + `data/gacha_heroes.json` g101–g119;
    `fighter_include_legacy_templates: true`). Это не процедурная генерация;
    пул помечен как временный до 9 полных авторских паков бойцов (docs/AUTHORED_HEROES.md);
  - рабочие: `content/citizens` (3 авторских: `cit_marfa` повар N, `cit_gundar` кузнец R, `cit_vesnyana` травник R);
  - без профессии: `content/citizens` (3 авторских: `cit_luka` class_warrior N, `cit_terna` class_archer N, `cit_yan` class_support R).
- **Pity** (`summon.pity`, на единый баннер): `sr_plus_pulls: 20` (не реже SR+ раз в
  20 призывов), `ssr_pulls: 80` (гарантированный SSR). Так как SR/SSR есть только
  у бойцов, гарантия pity выдаёт бойца из пула соответствующей редкости. Счётчики
  хранятся в `zov.summon` (сохранение), `total_pulls` растёт на число призывов.
- **Детерминированный RNG:** `seed != 0` — явный seed (тесты/реплеи); `seed == 0` —
  `UnifiedSummonService.derive_seed(world_seed, total_pulls, guild_time, banner_id)`
  (FNV-1a; фактические `seed` и `state` возвращаются в результате).
- **Шансы в UI:** `UnifiedSummonService.odds_view(config, pool)` → проценты категорий,
  редкостей по категориям и суммарно, параметры pity; экран «Призыв» показывает
  «Категории: …», «Редкости: …», строку pity и счётчик призывов. Расчёт совпадает с
  механикой `roll_batch`: в категории учитываются только доступные редкости, ставка
  редкости берётся один раз (число записей редкости в пуле не влияет на проценты).
  На реальном пуле: категории 50/30/20; внутри рабочих/без профессии N≈58.8%, R≈41.2%;
  суммарно N≈54.4%, R≈38.1%, SR=6%, SSR=1.5%.
- **Интеграция:** `GameSession.summon_unified(multi = false, seed = 0)` →
  `{ok, reason, banner_id, banner_name, multi, count, total_cost, seals_before,
  seals_after, seed, results[], new_characters[], new_character_count,
  duplicate_count, sparks_total, sparks{}, pity{}, missions{}}`; каждый результат —
  `{slot, category, character_id, name, title, class, profession_id, profession_name,
  rarity, pity, is_new, duplicate, sparks, sparks_total, storage, resident_id}`.
  `GameSession.get_unified_summon_view()` — view-модель для UI/тестов (цены, шансы,
  пул, pity, история, последний результат, обмен, гейты).
- **Гейты:** `tutorial_required` (до завершения обучения), `guild_locked`
  (сольная фаза старта — не актуальна после обучения, т.к. `complete_tutorial()`
  завершает сольную фазу).
- **Атомарность и отказы:** при любом отказе (`tutorial_required`, `guild_locked`,
  `not_enough_seals`, `economy_unavailable`, `invalid_banner`, `pool_unavailable`,
  `roll_failed`, `pool_entry_missing`, `hero_template_missing`, `citizen_content_invalid`,
  `generation_failed`, `roster_full`, `residents_full`, `spark_limit`) Печати не
  списываются, герои/жители/искры/pity не меняются. Изменения применяются только
  после успешной проверки всего пакета (рабочие копии → коммит).
- **Переполнение ростера:** новый боец требует свободного слота отряда (4) или
  резерва (21) — иначе `roster_full`; новый житель требует места жителей (лимит
  `data/professions.json: max_residents = 30`) — иначе `residents_full`. Дубликаты
  при полном ростере/жителях выдаются нормально (искры не требуют места).
  Альтернатива «искры/золото вместо отказа» не применяется — безопасный атомарный
  отказ; в N3b можно добавить авто-конвертацию.
- **История:** `GameSession.unified_summon_history` (новые впереди, лимит
  `summon.history_limit = 20`, только в памяти сессии — не сохраняется);
  последний результат — `last_unified_summon_result`.
- **Legacy-совместимость:** старый `GachaService`, `data/gacha_banners.json`,
  `summon_heroes` / `summon_civilians` за золото и legacy-UI не удалены и не изменены;
  на экране «Призыв» есть кнопка «Открыть прежний призыв за золото (меню)».

## 3. Уникальность и дубликаты → искры развития

- Все выпадающие в едином призыве — **уникальные персонажи** (шаблоны): id героя
  (`magnus`, `g101`…) или id авторского гражданина (`cit_*`). Повторный выпад
  **не создаёт второй экземпляр**: в отряд/резерв/жители ничего не добавляется,
  а начисляются **искры развития персонажа** (`character_sparks`).
- Искры: по редкости (`summon.sparks_by_rarity`): N 5 · R 10 · SR 20 · SSR 40.
  Доменный сервис `scripts/domain/summon/spark_service.gd` (`SparkService`:
  нормализация/строгая валидация/начисление/списание; id — slug `[a-z0-9_]{1,64}`,
  значение 0..1 000 000, не более 512 ключей).
- Хранение: `GameSession.character_sparks: {character_id: int}` → сейв v3
  `zov.sparks` (строгая валидация `SaveManager._validate_zov`).
- **Трата для бойцов:** `GameSession.invest_character_sparks(hero_id)` (экран
  «Герой» → кнопка «Вложить искры (5 → +60 XP)»): списывает `sparks.invest_cost = 5`
  искр и начисляет `sparks.invest_xp = 60` опыта через существующий
  `RpgProgressionService.apply_xp` (уровни/способности/характеристики — существующая
  прогрессия). Работает для героя в отряде или резерве; при нехватке искр/каталогов/
  ошибке прогрессии состояние не меняется.
- **Ключ искр персонажа** (`GameSession.get_character_spark_key`): для обычного
  героя — id героя ростера (`magnus`); для обученного авторского не-бойца
  (`hero.authored_citizen = cit_*`) — id шаблона `cit_*`, как у жителя и дубликатов
  призыва. Поэтому накопленные/будущие искры `cit_*` не теряются после обучения
  классу и вкладываются через `invest_character_sparks(hero_id)` обученного героя
  (в результате возвращается `spark_key`).
- **Не-бойцы:** искры копятся и отображаются (в карточке жителя в «Гильдии» и в
  `get_character_sparks_view()`); трата для не-бойцов — этап N5 (концепт: искры
  развития профессии/личности).
- Уже полученный персонаж определяется по: id героя в отряде/резерве, шаблону
  `authored_citizen` у жителей и у обученных героев (`content_source:
  authored_citizen`). Обученный классу авторский не-боец остаётся «владеемым»
  шаблоном: повторный выпад `cit_*` даёт искры, а не нового жителя.

## 4. Авторские не-бойцы (kind `citizens`)

- **Контент:** `content/citizens/<id>/citizen.json` + `portrait.png` (48×48 RGBA,
  оригинальные процедурные портреты, `tools/build_citizen_assets.gd`, `--check`),
  индекс `content/citizens/index.json` (`kind: "citizens"`). Вид добавлен в
  `content/manifest.json` (`content_version: 0.6.0`, pack `authored_citizens`, credits)
  и в `tools/validate_content.gd` (`citizens=6`).
- **Загрузчик/валидатор:** `scripts/infrastructure/content/citizen_content_loader.gd`
  (`CitizenContentLoader`) + `citizen_content_adapter.gd` (`CitizenContentAdapter`,
  `register(registry)` → `set_kind_validator("citizens", …)`); регистрируется в
  `GameSession._init` и `tools/validate_content.gd` (по образцу `creatures`).
- **Схема `citizen.json`:** `schema_version`, `id`, `name`, `title`, `rarity` (N|R),
  `profession_id` (профессия из `data/professions.json` или `""`), `class_id`
  (боевой класс из `professions.talent.class_ids`; обязателен при пустой профессии),
  `biography`, `quote`, `personality{traits(9), values(7), bio, strengths[],
  weaknesses[], preferences[]}` (совместимо с `CharacterLifeModel`),
  `appearance{hair, eyes, build, feature, height_cm}` (совместимо с жителями),
  `portrait` (канонически `"portrait.png"` — PNG 48×48 в папке гражданина;
  валидатор принимает только это имя, файл генерируется `tools/build_citizen_assets.gd`).
  Валидатор проверяет: поля/типы/лимиты, редкость профессии = редкости персонажа,
  профессию в каталоге, класс в поддерживаемых, портрет 48×48, запрет лишних полей.
- **Состав (6):**

| id | имя | редкость | профессия | боевой класс |
|---|---|---|---|---|
| `cit_marfa` | Марфа, «Хозяйка кухни» | N | `prof_cook` (повар) | — |
| `cit_gundar` | Гундар, «Кузнец-самоучка» | R | `prof_blacksmith` (кузнец) | — |
| `cit_vesnyana` | Весняна, «Травница» | R | `prof_herbalist` (травник) | — |
| `cit_luka` | Лука, «Бывший дружинник» | N | — (без профессии) | `class_warrior` |
| `cit_terna` | Терна, «Лесная следопытка» | N | — (без профессии) | `class_archer` |
| `cit_yan` | Ян, «Тихий послушник» | R | — (без профессии) | `class_support` |

- **Интеграция в жителей:** выпавший авторский гражданин добавляется в `residents`
  записью `id = "civ_" + citizen_id`, `authored_citizen = citizen_id`,
  `profession_id` (у «без профессии» — `""`), `rarity`, `talent` (`craft` →
  профессия; `class` → боевой талант), `mastery 0 / apprentice`, `generation_seed`
  (детерминированный от id), `appearance`, `life` (полный профиль личности,
  собранный из `personality`).
  `CivilianService.validate_resident_record` расширен: необязательное поле
  `authored_citizen`; пустой `profession_id` допустим **только** при заданном
  `authored_citizen` (строгая проверка). `validate_with_content` для такого жителя
  не требует профессии.
- **Рабочие** полностью совместимы с существующей civilian-системой: назначение на
  рабочую точку (`assign_resident`), выработка в «Дне гильдии»
  (`simulate_guild_cycle` → `workshops`), мастерство/повышение до мастера, скидка
  обучения, расписание хаба (`get_hub_view().schedule`).
- **«Без профессии»:**
  - **обучение профессии** — `GameSession.train_resident_profession(citizen_id,
    profession_id)`: профессия должна существовать и совпадать по редкости с
    редкостью персонажа (`profession_not_found` / `rarity_mismatch`); житель
    становится рабочим (талант `craft`, мастерство 0/подмастерье), личность/имя/
    портрет сохраняются. При отказе (`guild_locked`, `resident_not_found`,
    `already_has_profession`, …) состояние не меняется;
  - **обучение классу** — существующий `GameSession.train_resident_class(citizen_id)`:
    авторский не-боец собирается по своему авторскому `class_id` (существующий
    `HeroGenerator` + `RpgProgressionService`-совместимый профиль), сохраняет имя,
    внешность, личность и память (добавляется память «Обучен(а) в гильдии: класс»),
    получает `content_source: "authored_citizen"`, `authored_citizen`, `citizen_portrait`
    (портрет `content/citizens/<id>/portrait.png`), встаёт в свободный слот отряда
    или резерва, житель и его назначение удаляются. Стоимость — `combat_train_cost_gold`
    (скидки работающих мастеров действуют). H1-запрет `authored_roster_only`
    (процедурные герои в авторском ростере) на авторских не-бойцов **не
    распространяется** — это не процедурный герой; для обычных (сгенерированных)
    жителей запрет сохранён.
- **UI «Гильдия»:** секция «Жители гильдии (N/лимит)» — карточки с портретом (если
  есть), именем/профессией/редкостью/мастерством/талантом/назначением/искрами;
  кнопки: «Обучить: <профессия>» (варианты редкости жителя), «Обучить классу: <класс>»,
  «Назначить на точку», «Снять с точки», «Повысить до мастера» — по доступности.
  Результат/отказ выводятся сообщением в экране.

## 5. Туториальный этаж и новый старт

- **Контент:** `content/floors/tutorial_floor/` — 1 комната `room_training_yard`
  (24×18 тайлов, окружение `env_tower_floor_001`, сцена
  `scenes/world/tutorial_floor.tscn`), 2 объекта-цели: `object_tutorial_guide`
  («Памятка новичка», флаг `tutorial_read_guide`) и `object_tutorial_dummy`
  («Тренировочная цель», флаг `tutorial_dummy_done`), выход `exit_to_camp` в
  `floors/camp_foothold`; боёв/наград в контенте нет. Добавлен в
  `content/floors/index.json` (floors=3) и проходит `validate_content.gd -- --check`.
- **Старт новой игры** (fresh-сейв или апгрейд pre-V2 с архивом): один случайный
  герой стартового пула (`content/heroes/starter_pool.json`, сейчас `magnus`;
  механизм поддерживает несколько) → `tutorial_done = false` → туториальный этаж в
  **observer-режиме** (ИИ сам исследует двор; игрок учится паузе Пробел, скорости F,
  приоритету G, отзыву R). Подсказки — стартовое уведомление и «Памятка новичка».
- **Завершение:** когда директор экспедиции завершает этаж (`expedition_status_changed`
  со статусом `completed`), `game.gd` отложенно (`call_deferred`, вне тика
  экспедиции) вызывает `GameSession.complete_tutorial()`: `tutorial_done = true`,
  +`tutorial_reward` (150) Печатей Зова, `solo_start = false` (гильдия/Призыв
  открыты), автосохранение и возврат в хаб (`camp_foothold`, observer, UX-каркас
  `HubShell`) с уведомлением о награде.
- **Гейты до завершения обучения:**
  - «Призыв» (`summon_unified`) → `reason = "tutorial_required"`, экран «Призыв»
    показывает «Призыв откроется после обучения.» и неактивные кнопки;
  - этаж 1 и остальные этажи: `GameSession.get_floor_access(floor_id)` →
    `{allowed: false, reason: "tutorial_required"}`; карта «Приключение» показывает
    кнопку «Сначала обучение» с сообщением; `game._launch_adventure_floor` отклоняет
    запуск с сообщением; на карте есть узел «Обучение» (доступен всегда, после
    прохождения — «Повторить обучение»);
  - «Меню»/пауза/скорость/приоритет/отзыв доступны; отзыв до осмотра цели не
    покидает туториальный этаж (понятное сообщение «Обучение ещё не завершено…»),
    при этом наблюдатель **не замораживается**: `ExpeditionDirector.resume_after_refused_withdraw()`
    возвращает статус `active`, и обучение можно продолжить;
  - обход гейта закрыт: во время обязательного обучения `_open_spatial_hub`/«Хаб» (в т.ч.
    после Esc → legacy-меню) возвращает на туториальный этаж с сообщением, а прямой
    переход на другой этаж через `_on_world_travel_requested` отклоняется (кроме
    туториального этажа и лагеря). Вне активного стартового обучения
    (`start_tutorial_on_new_game = false` — тестовые/отладочные сценарии) прямой
    переход по миру не блокируется.
- **Старые сохранения:** поле `tutorial_done` в v3 аддитивно; при загрузке старого
  v2/v3-сейва без поля оно считается `true` (миграция 2→3 и `SaveManager`/
  `SaveApplier`), поэтому существующие игры не блокируются; новые игры пишут
  `tutorial_done: false`. Апгрейд pre-V2 (архив + новая игра V2) создаёт новую игру
  с туториалом.
- **Сохранение:** `tutorial_done` (bool) и `zov` (см. §1) в схеме v3; строгая
  валидация (`tutorial_done` только bool).

## 6. UI/интеграция

- `HubShell` (`scripts/presentation/ui/hub_shell.gd`):
  - верхняя панель — «Печати Зова: N» (реальный баланс, `set_status({seals})`);
  - экран «Призыв» — баланс/цены, кнопки ×1/×10/обмен, сообщение, шансы
    (категории/редкости/pity/счётчик), размер пула, карточки последнего призыва
    (имя, категория, редкость, «НОВЫЙ …» / «ДУБЛИКАТ → искры +N (всего M)»),
    история (8 последних), кнопка legacy-призыва; touch-friendly кнопки ≥48 px,
    без hover-зависимости; сигнал `summons_action_requested(action)`;
  - экран «Гильдия» — жители/обучение (см. §4), сигнал `guild_action_requested`
    (`guild_train_profession|<cit>|<prof>`, `guild_train_class|<cit>`,
    `guild_assign|<cit>`, `guild_unassign|<cit>`, `guild_promote|<cit>`);
  - экран «Герой» — строка искр выбранного героя и кнопка «Вложить искры»
    (сигнал `hero_spark_requested(hero_id)`); портрет обученного авторского
    не-бойца берётся из `citizen_portrait`;
  - экран «Приключение» — узел «Обучение» + гейт остальных этажей; звёзды остаются
    заглушкой `☆☆☆ · 0★` (N3b).
- `GameView` форвардит новые сигналы `hub_shell_summons_action_requested`,
  `hub_shell_hero_spark_requested`.
- `game.gd`: `start_tutorial_on_new_game` (по умолчанию `true`; тесты старого
  старта выставляют `false`), обработчики `summons_action`/`hero_spark`/жителей,
  отложенное завершение обучения, гейт запуска этажей, расширенные view-модели
  (`adventure`, `guild`, `hero`, `summons`).
- Ошибки/отказы имеют человекочитаемые подписи (`event_log_formatter.GUILD_FAILURE_LABELS`/
  `GACHA_FAILURE_LABELS`, `CivilianFormatter.failure_label` — новые причины
  `tutorial_required`, `not_enough_seals`, `not_enough_sparks`, `already_has_profession`,
  `no_profession`, `rarity_mismatch`, `profession_not_found`, `…`).

## 7. Ключевые файлы

| Слой | Файлы |
|---|---|
| Данные | `data/zov_economy.json`; `content/citizens/*`; `content/floors/tutorial_floor/*`; `content/floors/index.json`; `content/floors/floor_001/rewards/reward_floor_clear.json` (`seals: 50`); `content/manifest.json` 0.6.0 |
| Домен | `scripts/domain/summon/unified_summon_service.gd`; `scripts/domain/summon/spark_service.gd`; `scripts/domain/civilians/civilian_service.gd` (`authored_citizen`, пустой `profession_id`) |
| Инфраструктура | `scripts/infrastructure/zov_economy_loader.gd`; `scripts/infrastructure/content/citizen_content_loader.gd` + `citizen_content_adapter.gd`; `scripts/infrastructure/content/legacy_content_adapter.gd` (kind `zov_economy`); `scripts/infrastructure/content/floor_content_loader.gd` (награда `seals`); `scripts/infrastructure/save_migrations.gd` |
| Приложение | `scripts/application/game_session.gd` (`zov_seals`, `character_sparks`, `zov_summon_state`, `tutorial_done`, `summon_unified`, `exchange_gold_for_seals`, `complete_tutorial`, `invest_character_sparks`, `train_resident_profession`, `train_resident_class`, `get_unified_summon_view`, `get_tutorial_view`, `get_floor_access`); `scripts/core/save_manager.gd`; `scripts/application/save_applier.gd`; `scripts/core/game.gd` |
| Презентация | `scripts/presentation/ui/hub_shell.gd`; `game_view.gd`; `event_log_formatter.gd` |
| Инструменты | `tools/build_citizen_assets.gd` (`--check`, 6 PNG); `tools/validate_content.gd` (`citizens`, floors=3) |
| Тесты | `tests/test_zov_currency.gd`; `test_unified_summon.gd`; `test_hero_sparks.gd`; `test_authored_citizens.gd`; `test_tutorial_floor.gd` (+ осознанные правки существующих, см. DEVELOPMENT_LOG этап 56) |

## 8. Сохранение v3: поля и миграции

- Схема остаётся `schema_version = 3` (новые поля аддитивны):
  - корневые `zov`, `tutorial_done` (добавлены в `SAVE_ROOT_FIELDS`);
  - `zov = {seals, sparks, summon}` (см. §1).
- Валидация (`SaveManager._validate_zov`, `tutorial_done`): строгие типы/диапазоны/
  лимиты/запрет неизвестных полей; отсутствие полей → дефолты (`zov` — нули,
  `tutorial_done = true`). Миграция `2→3` добавляет `zov = default_zov_state()` и
  `tutorial_done = true`; v3-миграция остаётся identity (старые v3 без полей
  получают дефолты при загрузке, файл не перезаписывается без сохранения).
- `SaveApplier.build_snapshot`/`apply_loaded` прокидывают `zov`/`tutorial_done`;
  `GameSession.save_progress` передаёт `zov_state`/`tutorial_done`, `load_or_create`
  восстанавливает (для свежей игры — `tutorial_done = false`, нули).

## 9. Тесты и проверки

- Новые наборы: `test_zov_currency.gd` (экономика/обмен/награды/сохранение/
  валидация/миграции), `test_unified_summon.gd` (3 категории, детерминизм,
  вероятности/pity, стоимость, гейты, атомарность, ×10, дубликаты→искры без второго
  экземпляра, уникальность, `roster_full`/`residents_full`, история, сохранение,
  разные `world_seed`), `test_hero_sparks.gd` (накопление/вложение/отказы/
  сохранение/валидация/не-бойцы), `test_authored_citizens.gd` (контент/загрузчик/
  валидатор/негативные кейсы; рабочие → residents/производство/день гильдии/хаб;
  без профессии → профессия/класс; H1-запрет сохранён; сохранение), `test_tutorial_floor.gd`
  (контент/модель; гейты/завершение; E2E новая игра → туториал observer →
  завершение → хаб+150 Печатей → карта/Призыв/Гильдия/Герой; гейт этажа 1 и отзыв;
  старый сейв не блокируется; compact 800×450).
- Полный прогон, `--import`, `validate_content -- --check`, `build_world_assets -- --check`,
  `build_citizen_assets -- --check`, `build_placeholder_assets -- --check`,
  `build_hero_assets -- --check`, headless-сцена 4 разрешений и GUI Windows
  (скриншоты `preview_screenshots/n3_*.png`) — числа и результаты в
  `docs/DEVELOPMENT_LOG.md` (этап 56) и state/DEVELOPMENT_LOG ITDS.

## 10. Ограничения и перенос в N3b

- **N3b (не в этом этапе):** забеги и звёзды (сейчас `☆☆☆ · 0★` — заглушка),
  первое прохождение/автоотчёт как отдельная система, повторные награды за забеги
  (`seals.floor_repeat_reward = 15` зарезервировано в конфиге, но не начисляется),
  награды заданий в Печатях Зова.
- Legacy-пул бойцов (24 фиксированных шаблона + magnus) — временный до полных
  авторских паков (9 паков по концепту); процедурная генерация в основном пуле
  призыва не используется.
- Трата искр не-бойцов (развитие профессии/личности) — этап N5; сейчас искры
  не-бойцов копятся и отображаются.
- При полном ростере/жителях новый персонаж отклоняется (`roster_full`/
  `residents_full`) без авто-конвертации в искры/золото (безопасный атомарный отказ).
- Прямой внутренний переход по миру (тесты/отладочные сценарии) гейтом обучения не
  блокируется; гейт применяется в `summon_unified` и в UI/запуске приключения.
- Pity-гарантия SR+/SSR всегда выдаёт бойца (у не-бойцов нет SR/SSR в контенте).
- История призыва не сохраняется между сессиями (только `zov.summon` счётчики).
- Старый `summon_heroes`/`summon_civilians` за золото не переведены на искры
  (legacy-путь сохранён для совместимости и старых тестов).

## 11. Обновление этапа N3b (забеги/звёзды/автоотчёт)

- Пункты §10 «перенос в N3b» про забеги/звёзды/повторные награды/автоотчёт
  **закрыты в N3b** (`docs/FLOOR_RUNS.md`): `seals.floor_repeat_reward = 15`
  начисляется за повторное прохождение (+25 золота `floor_runs.repeat_gold`),
  первое прохождение — один раз (`reward_floor_clear`), звёзды 0..3 на карте
  реальные, «Быстрый отчёт» доступен для пройденного этажа без активного
  забега, `floor_runs` в `data/zov_economy.json` (уникальные предметы/лимит
  тиков автоотчёта).
- `tutorial_floor` не участвует в забегах/звёздах и не сбрасывается новым
  забегом; его прогресс (`tutorial_done`, флаги туториала) сохраняется.
