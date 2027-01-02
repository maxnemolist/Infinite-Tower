# Обыватели и ремесленники (этап 38): профессии, призыв по категориям, живое лобби, обучение

> **Этап N2 (2027-01-02):** лимит активного отряда 4 и резерв 21 (oster_full: отряд 4 и резерв 21); старые 5-геройные сейвы → 4+резерв.

**Статус:** реализован полный data-driven вертикальный срез (данные → домен → сессия → сохранение → UI → ассеты → тесты), ветка `feature/civilians-professions`.
**Связанные документы:** `docs/HUB_LOBBY.md`, `docs/GACHA_SUMMON.md`, `docs/MISSION_SYSTEM.md`, `docs/PLACEHOLDER_ASSETS.md`, `docs/UI_VISUAL_LAYER.md`, `docs/BALANCE_PASS.md` (§14), `docs/ECONOMY_SIM.md` (§12), `docs/TECHNICAL_DEBT.md` (TD-51), `docs/DEVELOPMENT_LOG.md`.

> **Редакция V2.1 (2027-01-01, этап 54) — граница документа:** описанные здесь отдельный баннер обывателей, призыв за золото и лимит `max_residents = 30` — **текущая legacy-реализация до N3**; сами обыватели/не-бойцы — **основа этапа N5 и редакции V2.1**. По решениям V2.1 (`docs/CONCEPT_V2.md` §0, `docs/DECISIONS.md`) не-бойцы — полноценные живые личности (характер, память, отношения, цели), работающие в хабе и участвующие в событиях; в общем призыве за **«Печати Зова»** выпадают бойцы / рабочие профессии / персонажи без профессии (авторские личности; «без профессии» обучаемы; дубликат → ресурс развития), в подземелья ходят бойцы (или обученные до боевого класса); реализация — N3/N5 (`TD-74`, `docs/ROADMAP_V2.md`). До N3 прежнее поведение сохраняется.

## 1. Идея

Кроме боевых героев («Зов Башни»), гильдия призывает **обычных людей и ремесленников**. Они живут и работают в хабе у своих точек, каждый «День в гильдии» приносят небольшую пользу (золото, лечение, настроение, скидка на обучение), растят мастерство профессии, а со временем могут:

- **обучиться в бойца** 1 уровня по своей предрасположенности (боевой класс) — становятся полноценным героем с RPG-профилем, сохраняя имя, внешность, характер, память и отношения;
- **стать мастером профессии** (подмастерье → мастер) — усиливают дневную выработку и скидку обучения.

Это не заменяет боевой призыв и не ломает существующий баланс: боевые правила и награды этажей не менялись.

## 2. Данные: `data/professions.json`

Схема `schema_version: 1`, валидируется `scripts/infrastructure/professions_loader.gd` (`ProfessionsLoader.load_professions`).

Корневые поля:

- `max_residents` = 30 — лимит жителей гильдии;
- `progression`:
  - `mastery_max` = 100, `mastery_day_gain` = 10 (за отработанный день), `master_threshold` = 40 (порог повышения до мастера);
  - `mastery_duplicate_gain`: `{N: 10, R: 20}` — прогресс мастерства за дубликат при призыве;
  - `duplicate_gold`: `{N: 5, R: 10}` — малая компенсация, когда дубликат приходится на мастера с максимальным мастерством;
  - `combat_train_cost_gold` = 120 — базовая цена обучения в бойца; `promote_cost_gold` = 60 — базовая цена повышения до мастера;
  - `training_discount_cap_percent` = 50 — предел суммарной скидки от работающих жителей;
  - `rarity_output_bonus`: `{N: 0, R: 1}` — добавка к дневной выработке за редкость R;
- `talent`: `class_chance_percent` = 60 (доля жителей с боевой предрасположенностью), `class_ids` — 5 боевых классов;
- `professions` — 6 профессий:

| id | Название | Редкость | Точка хаба | Выработка/день (подмастерье/мастер) | Скидка обучения |
|---|---|---|---|---|---|
| `prof_cook` | Повар | N | `hub_kitchen` (Кухня, 2 места) | `heal_hp` 6 / 12 | 0% / 0% |
| `prof_carpenter` | Плотник | N | `hub_workshop` (Мастерская, 2 места) | `gold` 2 / 4 | 5% / 10% |
| `prof_merchant` | Торговец | N | `hub_merchant` (Лавка, 1 место) | `gold` 4 / 8 | 0% / 0% |
| `prof_storyteller` | Сказитель | N | `hub_tavern` (Таверна, 1 место) | `morale` 4 / 8 | 0% / 0% |
| `prof_blacksmith` | Кузнец | R | `hub_forge` (Кузница, 2 места) | `gold` 3 / 6 | 10% / 20% |
| `prof_herbalist` | Травник | R | `hub_infirmary` (Лазарет, 2 места) | `heal_hp` 10 / 20 | 0% / 0% |

Значения таблицы — базовые (`output.apprentice/master`); редкость R дополнительно даёт `rarity_output_bonus.R = +1` к дневной выработке (например, Кузнец R — 4/7 золота, Травник R — 11/21 HP). Каждая профессия также содержит `description`, `output.label`, `quotes` (2–8 коротких оригинальных реплик для дня гильдии) и `bios` (заготовки биографий для генератора личности). Иконка профессии совпадает с id (`prof_*`), портреты/спрайты — `ProceduralArt.citizen_portrait/citizen_sprite(profession_id, rarity)` (нормализуют регистр профессии и редкости). Одна рабочая точка хаба может принадлежать только одной профессии (дубль `hub_location` отклоняется загрузчиком); `max_residents` ограничен 1..30 (`ProfessionsLoader.MAX_RESIDENTS_LIMIT == SaveManager.MAX_RESIDENTS`).

### 2.1. Точки хаба

В `data/hub_locations.json` добавлены 4 рабочие точки (`action: "craft"`, `work_slots: 2`, `requires_solo_clear: true` — открываются вместе с гильдией): `hub_kitchen` (Кухня), `hub_forge` (Кузница), `hub_workshop` (Мастерская), `hub_infirmary` (Лазарет). Существующие `hub_tavern` и `hub_merchant` получили `work_slots: 1` (Сказитель и Торговец). Итого 10 точек (6 базовых + 4 рабочие), `HubLoader` допускает `work_slots` 0..4 (по умолчанию 0 — старые файлы валидны) и действие `craft`, набор иконок расширен (`hub_kitchen`, `hub_forge`, `hub_workshop`, `hub_infirmary`). Новые точки имеют собственные иконки и якоря, не пересекающие hit-зоны маркеров на 800×450 и 1280×720.

## 3. Генератор обывателя (`CitizenGenerator`)

`scripts/domain/civilians/citizen_generator.gd`, слой Domain, без UI/файлов/RNG движка; PRNG xorshift32 + FNV-1a, вход не мутируется.

`generate(seed, profession, config, options)` → `{ok, error, seed, resident}`:

- `id`: `civ_<8 hex>` (FNV-1a от salt+seed);
- `name`: из существующих пулов имён `data/hero_generator.json` через `HeroGenerator.generate_person_name(seed, config)` (тот же алгоритм и запрещённые имена, состояние RNG генератора героев не меняется);
- `profession_id`, `rarity` (N/R из профессии);
- `talent` (предрасположенность): с шансом `class_chance_percent` — `{type: "class", class_id, label}` (класс из `class_ids`, имя из RPG-каталога), иначе `{type: "craft", craft_id: profession_id, label: "Ремесло: <профессия>"}`;
- `mastery` = 0, `mastery_level` = `"apprentice"`;
- `appearance` — `{hair, eyes, build, height_cm, feature}` из пулов `hero_generator.json` (валидна для портрета/спрайта и SaveManager);
- `life` — валидный профиль `CharacterLifeModel` (черты/ценности 0..100, биография из `profession.bios` с `{name}`, сильные/слабые стороны и предпочтения из пулов; пустые цели/память/отношения);
- `generation_seed`.

`options` для тестов/инструментов: `talent` (из professions.json), `class_names`, `force_talent_type`, `force_class_id`. Одинаковый seed/профессия дают одинакового жителя.

## 4. Призыв по категориям (`data/gacha_banners.json`)

| Баннер | Категория | Цена 1 / ×10 | Редкости | Pity | Пул |
|---|---|---|---|---|---|
| «Зов Башни» (`banner_tower_call`) | `hero` | 100 / 900 | N 50, R 35, SR 12, SSR 3 | SR+ на 10, SSR на 80 | 9 героев `h001`–`h005` + `g101`–`g104` (без изменений) |
| «Клич у Подножия» (`banner_foothold_call`) | `civilian` | 50 / 450 | N 70, R 30 | R+ на 10 (`pity_rarity: "R"`, `sr_plus_pulls: 10`, `ssr_pulls: 0`) | 6 профессий: 4 N + 2 R |

- `GachaContentLoader`: необязательные поля баннера `category` (`hero` по умолчанию | `civilian`) и `pity_rarity` (по умолчанию `SR`; `"N"` при включённом `sr_plus_pulls` отклоняется — все призывы и так N+); пул категории `hero` — `{hero_id, rarity}` (проверка по шаблонам героев, как раньше), пул категории `civilian` — `{profession_id, rarity}` (проверка по `data/professions.json`: профессия существует, редкость совпадает). Профессии загружаются опционально: при отсутствии/ошибке `data/professions.json` hero-баннеры продолжают грузиться (обратная совместимость), а баннер категории `civilian` отклоняется с ошибкой о профессиях. Возвращаемый контент дополнен `professions` / `professions_content`.
- `GachaService.roll_batch`: записи пула могут быть `profession_id`; результаты для обывателей — `{slot, profession_id, rarity, pity}` (для героев — `{slot, hero_id, rarity, pity}` как раньше); счётчик `pulls_since_sr_plus` считает призывы до гарантии `pity_rarity` (для обывателей — до редкости R). Счётчики pity независимы: ключ — id баннера в `gacha_state.banners`, призыв на одном баннере не меняет счётчики другого.
- `GameSession.summon_civilians(banner_id = "", multi = false, seed = 0)`:
  - закрыт до открытия гильдии (`guild_locked`, без изменений состояния);
  - цена 50 / 450; при нехватке золота — `not_enough_gold` без изменений;
  - каждый слот детерминированно (`seed != 0`) генерирует жителя (`CitizenGenerator`); seed слота = FNV-1a(`citizen|seed|slot|profession_id`); при коллизии id выполняется до 8 попыток;
  - **дубликат** — житель с той же профессией и предрасположенностью уже есть: новый не добавляется, существующий получает прогресс мастерства `mastery_duplicate_gain[rarity]` (N +10 / R +20, до `mastery_max`); если мастер достиг максимума мастерства (в т.ч. этим дубликатом), начисляется компенсация `duplicate_gold[rarity]` (N 5 / R 10);
  - лимит жителей 30: если для нового жителя нет места — весь пакет откатывается (`residents_full`), золото и состояние не меняются;
  - `summon_heroes` принимает только баннеры категории `hero`, `summon_civilians` — только `civilian`; при несоответствии — `banner_category_mismatch`;
  - результат: `{ok, reason, banner_id, banner_name, category: "civilian", multi, count, total_cost, gold_before, gold_after, seed, results[], new_residents[], new_resident_count, duplicate_count, duplicate_gold_total, pity, missions}`. Задания гильдии события обывателей пока не засчитывают (`missions` — no-op; см. TD-51).

## 5. Живое лобби и производство

### 5.1. Представление хаба

`GameSession.get_hub_view()` дополняет каждую точку полями:

- `work_slots` — число рабочих мест; `profession_id` — профессия точки (или `""`); `assigned_count`;
- `workers` — назначенные на точку жители (не более `work_slots`); `citizens` — жители, находящиеся у точки: назначенные здесь и (если не назначены) жители профессии этой точки; каждый: `{id, name, profession_id, profession_name, rarity, mastery, mastery_level, talent_type, talent_target, talent_label, assigned, assigned_location}`. Закрытые до открытия гильдии точки жителей не показывают.

Назначения сверх `work_slots` (например, из отредактированного сейва) не дают выработки, скидки и не показываются как назначенные: `CivilianService.enforce_slot_limits` детерминированно (в порядке жителей) оставляет не более `work_slots` назначений на точку; это применяется в `get_hub_view`, `get_training_discount_percent`, `simulate_guild_cycle` и при следующем сохранении лишние назначения отфильтровываются.

`HubLobby` рисует обывателей у рабочих точек: спрайт `citizen_sprite(profession_id, rarity)` (64×96), имя, маленькая иконка профессии; назначенные — с золотой меткой и полной непрозрачностью, ожидающие — приглушённые. На точке, где живут и герои, и обыватели (таверна), слоты разделены: герои занимают первые слоты, обыватели — следующие (`layout_citizen_slots_with_heroes`), без наложения спрайтов и подписей. Добавлено лёгкое idle-покачивание (детерминированная фаза от FNV-1a хеша id жителя; `advance_idle(delta)`, `set_idle_animation_enabled(bool)`, `idle_time()`); `_process` включается только при наличии обывателей и не работает, пока оверлей хаба скрыт (`is_visible_in_tree()`).

### 5.2. Назначение и снятие

- `GameSession.assign_resident(citizen_id, location_id = "")`: `location_id` пуст → рабочая точка профессии (`profession.hub_location`). Причины отказа: `guild_locked`, `resident_not_found`, `professions_unavailable`, `hub_unavailable`, `already_assigned`, `location_not_found`, `not_profession_workplace`, `not_workplace`, `no_free_slot`.
- `unassign_resident(citizen_id)`: `resident_not_found`, `not_assigned`.
- Быстрые действия точки: `assign_first_unassigned_at(location_id)` (первый в порядке жителей неназначенный житель профессии точки; отказы добавляют `no_resident_available`), `unassign_last_at(location_id)` (последний назначенный; `no_worker_at_location`).
- Слоты: число одновременно назначенных на точку ≤ `work_slots` (точка профессии — единственное допустимое место жителя).
- В UI: команды `InputAdapter.CMD_HUB_CITIZEN_ASSIGN` («Назначить на точку») и `CMD_HUB_CITIZEN_UNASSIGN` («Снять с точки») в панели craft-точек; у каждого жителя в панели точки — персональные кнопки «Назначить: Имя» / «Снять: Имя».

### 5.3. «День в гильдии» (`simulate_guild_cycle`)

После обычной симуляции дня в отчёт добавляется `report["workshops"] = {ok, reason, workers[], worked, gold_gained, heal_total, healed[], mood_total, mood_changed, mood_heroes, mastery_gained{}, lines[]}`:

- работают только назначенные на свою точку жители (в порядке жителей);
- размер выработки: `output.apprentice` / `output.master` + `rarity_output_bonus[rarity]`;
- `gold` — начисляется в `session.gold` (ограничение int32);
- `heal_hp` — пул лечения распределяется по раненым героям отряда в порядке убывания недостающего HP (при равенстве — в порядке отряда); излишек не переносится, полный отряд не лечится;
- `morale` — повышает `life.state.mood` всех героев отряда (0..100) на величину выработки; `mood_changed` — суммарный фактический прирост, `mood_heroes` — число затронутых героев;
- мастерство работающего жителя растёт на `mastery_day_gain` (до `mastery_max`);
- `lines` — короткие реплики работавших жителей (`«Имя (Профессия): реплика.»`), детерминированно по FNV-1a(`id жителя|день`); `CivilianFormatter.format_workshops` собирает сводку и реплики для журнала.

Пустой отчёт (никто не работает) — `worked = 0`, строк в журнал нет.

### 5.4. Вклад в обучение

`GameSession.get_training_discount_percent()` = сумма `training_discount_percent[apprentice|master]` работающих жителей, ограниченная `training_discount_cap_percent` (50%). Стоимость обучения/повышения: `CivilianService.discounted_cost(base, percent)` = `base − base·percent/100` (не меньше 1 при положительной базе). База: обучение в бойца 120 (Кузнец-подмастерье → 108, мастер → 96), повышение до мастера 60 (с 10% → 54).

## 6. Обучение

### 6.1. В бойца (`train_resident_class(citizen_id)`)

Условия и проверки (при отказе состояние не меняется): `guild_locked`, `resident_not_found`, `no_combat_talent` (предрасположенность к ремеслу), `class_unavailable` (класса нет в RPG-каталоге или в `class_ids` конфигурации генератора героев), `roster_full` (отряд 5 и резерв 20), `professions_unavailable`, `generator_unavailable`, `catalogs_unavailable`, `not_enough_gold`, `generation_failed` (в т.ч. если сгенерированный `rpg.class_id` не совпал с выбранным классом — защита от рассинхрона контента).

При успехе: списывается стоимость (`get_combat_train_cost()`), вызывается `HeroGenerator.generate(seed, catalogs, config, {class_id, rarity})` (до 8 попыток на уникальный `hero_<hex>`), затем герою переносятся:

- `name`, `rarity`, `appearance` жителя;
- `life` жителя (валидный `CharacterLifeModel`): личность, состояние, отношения сохраняются; в память добавляется запись `{type: "achievement", participants: [civ_id], game_time, valence: 35, importance: 40, context: "Обучен(а) в гильдии: <Класс>"}` (список памяти ограничен 20);
- RPG-профиль остаётся сгенерированным для класса (level 1, xp 0, валиден `RpgProfileModel` и `SaveManager`).

Герой встаёт в отряд (если есть место) или в резерв, житель удаляется из `residents` и назначений. Результат: `{ok, reason, citizen_id, citizen_name, hero_id, hero_name, class_id, class_name, rarity, cost, gold_before, gold_after, storage, memory_added, missions}` (в отряд — событие `roster_update` для заданий).

### 6.2. Мастер профессии (`promote_resident_master(citizen_id)`)

Условия: `guild_locked`, `resident_not_found`, `professions_unavailable`, `already_master`, `not_enough_mastery` (мастерство < `master_threshold` = 40), `not_enough_gold`. При успехе списывается `get_master_promote_cost()`, `mastery_level` становится `"master"`, мастерство сохраняется. Мастер: выработка `output.master` (и скидка `training_discount_percent.master`).

### 6.3. Панель жителя (`get_resident_view`)

`{ok, resident, profession, location, assigned_location, can_assign, assign_reason, can_unassign, unassign_reason, can_train_class, train_reason, train_class_id, train_class_name, train_cost, can_promote_master, promote_reason, promote_cost, mastery_max, master_threshold, quotes}`. UI строит кнопки «Назначить/Снять», «Обучить: Имя → Класс (цена)» (только для боевой предрасположенности) и «Мастер: Имя (цена)» (для подмастерья); недоступные — disabled с tooltip-причиной (`CivilianFormatter.failure_label`).

## 7. Сохранение и совместимость

Схема остаётся **v2 (аддитивно)**: новые необязательные корневые поля (старые сейвы без них получают `[]` / `{"assignments": {}}`):

- `residents`: массив записей жителей (до `SaveManager.MAX_RESIDENTS` = 30; `ProfessionsLoader` не допускает `max_residents` выше 30, `_resident_limit()` дополнительно ограничен схемой; при сохранении жители не обрезаются по контентному лимиту — только по жёсткому лимиту схемы). `SaveManager` строго проверяет через `CivilianService.validate_resident_record`: известные поля, обязательные `id` (`civ_` + slug ≤ 64), `name`, `profession_id`, `rarity` N/R, `talent` (`type` class/craft, соответствующий id, непустой `label`, без лишних полей), `mastery` 0..1000000, `mastery_level` apprentice/master, `appearance` (если есть), `life` (`CharacterLifeModel`, если есть; явный `null` отклоняется), `generation_seed` ≥ 0 (если есть); уникальность id и несовпадение с id героев отряда/резерва;
- `civilian`: `{assignments: {citizen_id: location_id}}` (≤ 256): ключи и значения — slug ≤ 64, уникальные после trim, назначение неизвестного жителя отклоняется всегда (в т.ч. при пустом или отсутствующем `residents`). Неизвестные контенту профессии/точки отфильтровываются `GameSession` при загрузке и сохранении (`_load_residents_and_civilian`, `_residents_for_save`, `_civilian_state_for_save`); назначения сверх `work_slots` не работают (см. §5.1) и отбрасываются при следующем сохранении.

Счётчики pity обывателей хранятся в существующем `gacha.banners["banner_foothold_call"]` (отдельный ключ, независим от героев). Старые сейвы (5/9 героев, сольный старт этапа 37) загружаются и работают: жителей нет, призыв обывателей доступен после открытия гильдии.

## 8. UI и ассеты

- `GameView`: в колонке управления блок «Призыв» с переключателем категорий (кнопки-вкладки «Герои» / «Обыватели», 48 px, без фокуса, с иконками `party` / `summon_civilian`); подписи кнопок призыва меняются по категории («Призвать героя (100)» / «Призыв ×10 (900)» ↔ «Клич у Подножия (50)» / «Клич ×10 (450)»; при закрытой гильдии добавляется «(после этажа 5)»); клавиши R/M работают с выбранной категорией. В оверлее хаба добавлена строка кнопок действий жителей (`HFlowContainer`, `hub_citizen_action_requested(citizen_id, action)`), подписи рабочих мест выводятся в строке жителей выбранной точки.
- `game.gd`: `gacha_category`, `_on_gacha_category_changed`, `_on_summon_civilians`, `_on_hub_citizen_action` (`train_class`/`promote_master`/`assign`/`unassign`), быстрые команды `hub_citizen_assign`/`hub_citizen_unassign`; журнал получает строки `CivilianFormatter` (заголовок «Клич «<баннер>» ×N: потрачено …», результаты слотов, сводка и реплики работы за день, итоги обучения/повышения/назначения). При отказе — понятная причина без изменения состояния. Имена/названия из сохранённых данных в строках форматтера экранируются для BBCode (`[` → `[lb]`), чтобы имя жителя из сейва не рендерилось как разметка журнала.
- `ProceduralArt`: иконки `hub_kitchen`, `hub_forge`, `hub_workshop`, `hub_infirmary`, `prof_cook`, `prof_carpenter`, `prof_merchant`, `prof_storyteller`, `prof_blacksmith`, `prof_herbalist`, `summon_civilian` (всего 41 иконка); `citizen_portrait(profession_id, rarity)` 96×96 и `citizen_sprite(profession_id, rarity)` 64×96 — 6 профессий × N/R (12 + 12). `AssetLibrary.citizen_portrait_texture/citizen_sprite_texture` — загрузка PNG с диска, fallback в памяти, кеш. `build_placeholder_assets.gd -- --check` — 92 файла.

## 9. Баланс (кратко; подробнее — `docs/BALANCE_PASS.md` §14)

- Призыв обывателей дешевле героя (50 против 100), но не даёт бойца сразу; 10 призывов — 450.
- Дневная выработка мала относительно наград этажей (этаж даёт 30 + 5·этаж золота): Торговец 4–8, Плотник 2–4, Кузнец 3–7 золота; повар 6–12 HP и травник 10–21 HP в день (при HP героев 86–172); сказатель даёт +4/+8 настроения (редкость R добавляет +1 к выработке).
- Обучение в бойца 120 золота (1–2 этажа) + скидка до 50% от работающих мастеров; повышение до мастера 60 золота и 4 отработанных дня (мастерство 40). Дубликаты обывателей ускоряют мастерство (+10/+20), а не дают новых жителей, поэтому рост числа жителей ограничен 30 и разнообразием профессий/талантов.
- Боевые правила и награды этажей не менялись; `balance_sim`/`campaign_sim` пересняты (см. `docs/BALANCE_PASS.md` §14, `docs/ECONOMY_SIM.md` §12) — боевые цифры совпадают с этапом 37.

## 10. Тесты и проверки

- `tests/test_civilians_professions.gd` — **779 проверок**: загрузчик профессий (реальный контент и ~40 негативных кейсов, включая `max_residents` > 30 и дубль `hub_location`), `HubLoader` (work_slots, action craft, старые файлы, лимиты), генератор обывателей (детерминизм, имя/профессия/талант/жизнь/внешность, обе предрасположенности, ошибки, нормализация профессии/редкости в процедурной графике), контент-загрузчик призыва для обывателей (категория/pity_rarity/пул профессий и негативные кейсы, включая `pity_rarity: N` и работу hero-баннеров при отсутствии `professions.json`), `GachaService` (пул профессий, гарантия R, независимые счётчики), `summon_civilians` (гейтинг, цены, детерминизм, дубликаты/мастерство/компенсация, ×10, нехватка золота, лимит жителей с откатом, несоответствие категорий, pity через сессию), назначения/слоты/снятие/быстрые команды, производство за день (золото/лечение/настроение/мастерство/реплики/границы), скидка и стоимости, обучение в бойца (перенос имени/внешности/личности/памяти/отношений, RPG-профиль, отказы, класс вне конфигурации генератора, ограничение памяти 20 записей, сохранение героя), повышение мастера (порог, цена, отказы, усиление выработки), сохранение/загрузка/фильтрация неизвестных id, старые сейвы (5 героев и сольный), строгая валидация `SaveManager` (≈35 негативных кейсов residents/civilian, включая назначения при пустом/отсутствующем `residents`, `life: null`, лимит назначений), переполнение слотов в отредактированном сейве (переполнение не даёт выработки/скидки, лишние назначения отбрасываются при сохранении, жители не теряются), форматтеры (включая BBCode-экранирование имён), хаб-представление/`HubLobby`/idle (включая раздельные слоты героев и обывателей и пропуск кадров скрытым оверлеем), UI wide (переключатель, призыв, хаб, обучение/мастер/назначение, день гильдии) и compact 800×450.
- Обновлены существующие наборы (осознанно, проверки сохранены): `test_gacha_content_loader.gd` (153), `test_gacha_persistence.gd` (206), `test_hub_lobby.gd` (776), `test_solo_start.gd` (432), `test_procedural_assets.gd` (2047), `test_adaptive_ui.gd` (248).
- Полный прогон: **49 наборов — 15484 passed, 0 failed**, все exit 0.
- `--check-only` изменённых скриптов, `--import`, headless-сцена (обычная, 800×450, 1920×1080) — exit 0 без WARNING/ERROR; `build_placeholder_assets.gd -- --check` — 92 файла; `balance_sim.gd` / `-- --solo`, `campaign_sim.gd -- --seeds=20` / `-- --seeds=20 --solo-start` — exit 0.

## 11. Ограничения и остатки (TD-51)

- Сложные события/расписания жителей, уровни и улучшения зданий, выбор конкретного жителя для слота жестом (сейчас — по кнопке у жителя или быстрые «первый/последний») — backlog.
- Задания гильдии пока не засчитывают призыв/обучение обывателей (нужны новые типы целей) — backlog.
- Жители не участвуют в бою и не имеют личных целей/инициатив (только характер, память об обучении и отношения, перенесённые в героя).
- У жителя один «дом»-профессия и одна рабочая точка; перераспределение между профессиями не предусмотрено.
- Ручная проверка GUI Windows/Android не выполнялась; merge PR в `main` — только с подтверждения владельца.

## Ограничение этапа 40

- `data/professions.json` → `talent.class_ids` по-прежнему содержит только 5 базовых классов (`class_warrior`, `class_archer`, `class_mage`, `class_support`, `class_guardian`). После этапа 40 в игре 20 играбельных классов (5 базовых + 15 хоумбрю), но обучение обывателей хоумбрю-классам не входит в срез: предрасположенность жителя к новым классам не генерируется. Расширение `talent.class_ids`/тестов обучения — задача следующих этапов (TD-51/TD-52).

## Обновление этапа 41 (живое лобби — TD-53, `docs/HUB_LOBBY.md`)

- **Расписания:** обыватели и герои получили детерминированное расписание (`HubService.citizen_schedule`/`hero_schedule`, фаза `day_phase(guild_time)`): днём обыватель работает на своей точке профессии (`works`), вечером (нечётные дни гильдии) — таверна (`rest`), площадь (`walk`) или задержка на рабочем месте (`stay`); герой днём у своего жилья, вечером в таверне/на площади. `get_hub_view()` отдаёт аддитивное `schedule` (`phase`, `guild_time`, `actors` с `location_id`/`activity`/`quote`/`mood`); прежние `residents`/`citizens` точек не менялись.
- **Реплики:** `HubLobby` показывает короткие пузыри над жителями (имя, профессия/класс, настроение из `life.state.mood`; текст — реплика из `profession.quotes`) по выбору точки, клику по жителю и событиям дня; не более 3 пузырей, время жизни 6 с.
- **События «Дня гильдии»:** новый контент `data/hub_events.json` (18 событий — по 3 на профессию, 5 событий героев, 6 реплик героев) и `HubEventsLoader`; `simulate_guild_cycle` добавляет в `report["workshops"]` поля `day`, `events` (по одному событию на работавшего жителя) и `hero_events` (одно на день), а также ведёт сессионную историю `hub_events_history` (24 записи). События описывают уже начисленную выработку и **не меняют баланс** (`gold_gained`, `heal_total`, `mood_total`, `mood_changed`, `mastery_gained`, `lines` — без изменений; `docs/BALANCE_PASS.md` §17, `docs/ECONOMY_SIM.md` §15).
- **Журнал:** `CivilianFormatter.format_day_events` выводит строки событий в журнал и `hub_log` (строки героев зарезервированы, события дня идут в конце блока дня); в открытом хабе события дня показываются пузырями.
- **Расписание и занятость:** неназначенный житель днём остаётся у своей точки с занятием `wait` («ждёт назначения», выработки нет) — `assigned=false`; назначенный — `works`. История событий дня — хронологическая (по дням: жители, затем герой) и только для успешных дней.
- **Сохранения:** схема v2 не менялась (новых полей нет), старые сейвы совместимы.
- **Тесты:** новый `tests/test_hub_life.gd` (712 проверки); `tests/test_civilians_professions.gd` (779) не менялся.
