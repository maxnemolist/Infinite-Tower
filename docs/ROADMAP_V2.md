# ROADMAP_V2 — план реализации INFINITE TOWER по FINAL V2 DEVELOPMENT DIRECTIVE (этапы 0–10)

**Статус:** план реализации по решению владельца — **FINAL V2 DEVELOPMENT DIRECTIVE** (2027-01-01, §13 вертикальный срез, §14 этапы 0–10, §20 приоритеты P0–P3). Перерабатывает прежнюю редакцию плана (аудит ITDS-57 / PR #53): прежние приоритеты и ID `V2-Px-n` заменены этапами 0–10 и приоритетами директивы.
**Дата:** 2027-01-01 (этап 0 — архитектурная подготовка).
**Основа:** директива владельца (FINAL V2 DEVELOPMENT DIRECTIVE); `docs/CONCEPT_V2.md`; `docs/CONCEPT_ALIGNMENT_AUDIT.md` (факт); `docs/ARCHITECTURE.md` (целевые слои и контракты); `docs/CONTENT_ARCHITECTURE.md` (Content System); `docs/TECHNICAL_SPEC.md` (требования V2); `docs/TECHNICAL_DEBT.md` (TD-54+).
**Отношение к `docs/ROADMAP.md`:** `ROADMAP.md` — хронология выполненного прототипа (этапы 0–41); `ROADMAP_V2.md` — последовательность работ по концепции V2. Прежние открытые хвосты TD сохраняются, но их приоритет пересматривается под этапы и P0–P3 этого плана.
**Базовая линия:** `main` — @ `206104e`; **51 набор `tests/test_*.gd` / 20568 passed** (на этапе 0 код и тесты не менялись). После этапа 1 — 56 наборов / 21135 passed (`feature/v2-stage1-foundation`, PR #55). После этапа H1 (авторские герои, `feature/authored-heroes-magnus`) — 59 наборов / 21572 passed. После этапа H2 (концепт-пакет владельца, `feature/magnus-owner-asset-pack`) — новая базовая линия в `docs/DEVELOPMENT_LOG.md` (этап 46). Ветка этапа 0 — `docs/concept-v2-stage0-architecture` поверх `docs/concept-alignment-audit` (PR #53 открыт и не тронут).
**Правило этапа:** каждый этап — отдельная feature-ветка и PR (стеком; PR не сливаются в `main` без разрешения владельца); зелёная регрессия существующих наборов и новых тестов; фактические прогоны; независимый read-only аудит существенного diff; обновление документации; проект остаётся в рабочем состоянии после каждого этапа. После завершённого этапа следующий безопасный этап выполняется без дополнительного подтверждения; вопросы владельцу — только не решённые директивой (§8).

> **Редакция V2.1 (2027-01-01, этап 54):** действующий план — раздел «План этапов V2.1 (N1–N7)» в конце документа. Разделы 1–9 ниже (план этапов 0–10 и директива V2.0) сохранены как историческая редакция; выполненные этапы 0–4, 7a и hotfix этапа 52 остаются фактами. В части ручного управления ведущим героем, отряда 5, призыва за золото и нереиграбельных этажей действуют решения V2.1 (`docs/CONCEPT_V2.md` §0, `docs/DECISIONS.md`).

---

## 1. Принципы плана

1. **Цельная приключенческая RPG, а не набор технических систем** (директива §20). Не жертвовать основным игровым опытом ради преждевременного расширения второстепенных систем.
2. **Развивать существующее, не переписывать с нуля** (директива §3, §10, §15): сохраняются 13 RPG-каталогов, RPG-модели, Character Life, детерминированные доменные сервисы, `HeroGenerator`, `SaveManager`/миграции, `AssetLibrary`, 51 тестовый набор. Новые слои (Exploration, Narrative, Content System) добавляются рядом через адаптеры и флаги.
3. **Сначала играбельный сквозной срез, потом глубина и масштаб**: этапы 1–8 дают вертикальный срез (§4), доказывающий ключевой принцип (герои — самостоятельные личности; приказы меняют поведение; мир исследуется).
4. **Offline-first и детерминизм**: без обязательных облака/LLM/платных сервисов; фиксированный sim-tick; seed в состоянии; объяснимые решения (`reason`/`explanation`/`scores`), событие `intent_decided`; никакой скрытой случайности (`battle_seed=0 → randomize()` устраняется на этапе 1).
5. **Сохранения — версионируемо и безопасно**: v3 с миграцией `2→3`, whitelist, тесты, политика downgrade; данные пользователей не теряются.
6. **Оригинальность**: собственные мир/имена/тексты/ассеты; не копировать Guardian Tales, Pick Me Up, D&D-сеттинги и защищённые тексты; импортированные D&D-имена (`data/rpg/*`, TD-67) не выводятся в нарратив; только лицензированные (или собственные) шрифты/звук/арт.
7. **Нет постоянной смерти героев** без отдельного решения владельца; поражение = последствия (память/состояние/отношения/флаг), а не необратимая потеря.
8. **Тесты ≠ игровой опыт**: для каждого этапа — измеримые критерии приёмки и проверки (headless/E2E/детерминизм/симуляторы); ручные проверки GUI/Android фиксируются отдельно (среда headless, устройство может быть недоступно) с явной пометкой «не проверено».
9. **Документация соответствует факту**: `CONCEPT_V2`, `TECHNICAL_SPEC`, `ARCHITECTURE`, `CONTENT_ARCHITECTURE`, `ROADMAP_V2`, `TECHNICAL_DEBT`, `DECISIONS`, `DEVELOPMENT_LOG`, `README`, `BACKLOG`, `PLAN`; без взаимно противоречащих документов; каждое решение владельца — в `DECISIONS`.
10. **Визуал — функциональный каркас на плейсхолдерах раньше финального арта** (директива §12): техническая основа pixel art (640×360, integer scale, 16 px тайлы, nearest, pixel snapping) вводится на этапе 2 (P0), финальный арт/звук — этап 9 (P3).

---

## 2. Приоритеты P0–P3 (строго по директиве §20)

| Приоритет | Содержание (директива §20) | Этапы, реализующие приоритет | Примечание |
|---|---|---|---|
| **P0 — фундамент игрового опыта** | исследование; ведущий герой; пространственный мир; позиционный автономный бой; тактические приказы; базовый сюжет; Content System; сохранения; авторские герои (эталонный комплект Магнуса) | Этап 1 (декомпозиция, `ContentRegistry`, каркас), **этап H1** (авторские герои: `content/heroes/magnus/`, стандарт authored-hero, стартовый пул, загрузчик/валидатор, runtime/витрина — выполнен), этап 2 (мир, ведущий герой, технический пиксельный каркас; 2A+2B выполнены), **этап 3 (сохранения v3 — выполнен)**, этап 4 (связка исследования и боя — следующий), этап 5 (позиционный бой), этап 6 (автономный ИИ и приказы), **этап 7a** (лагерь-минимум среза: пространство лагеря, NPC, живые герои, реплики, «Завершить день»), этап 8 — **ядро** Narrative (базовый сюжет/диалоги/флаги), Content System — этапы 1–2 (+расширение 4/10) | Всё, что входит в вертикальный срез (§4), — P0, включая минимальный пространственный лагерь (7a) и авторских героев (H1) |
| **P1 — глубина** | пространственная гильдия; личные цели; инициативы; отношения; дополнительные боевые решения; полноценные NPC; расширение контента | **Этап 7b** (полная пространственная гильдия: просьбы/инициативы с выбором, события и последствия, интеграция профессий/миссий), расширение этапа 6 (дополнительные боевые решения — после базовых), расширение этапа 8 (полноценные NPC/диалоги, личные истории), контент этажа/лагеря сверх минимума среза | Не блокирует P0-срез |
| **P2 — масштаб** | новые этажи; новые герои; новые существа; регионы; фракции; сюжетные главы; новые классы и специализации | Этап 10 (масштабирование), расширение этапа 8 (сюжетные главы) | Только после стабильного P0/P1 |
| **P3 — полировка** | финальный арт; звук; дополнительные эффекты; оптимизация; релизные улучшения | Этап 9 (визуальное развитие), часть этапа 10 (оптимизация/локализация), релизные пресеты | Финальный арт/звук — внешняя зависимость (решение владельца, §8) |

Соответствие этапов приоритетам: этап 0 — подготовка (P0, выполнено документами); этапы 1–6, **7a** и 8-core — **P0**; **7b**, расширения и углубление — **P1**; этап 10 и главы — **P2**; этап 9 и полировка — **P3**. Внутри этапа задачи также помечаются P0–P3, если имеют разный вес.

---

## 3. Этапы 0–10

> **Историческая редакция V2.0 (этапы 0–10).** Ниже — план по FINAL V2 DEVELOPMENT DIRECTIVE. Действующий план этапов — «План этапов V2.1 (N1–N7)» в конце документа; статусы выполненных этапов 0–4, 7a и hotfix этапа 52 сохранены как факты.

Обозначения: **PD** — человеко-дни (экспертная оценка ±25%, не обязательство); **Изменяет** — существующие подсистемы; **Зависит от** — предыдущие этапы.

### Этап 0. Архитектурная подготовка — P0 — **выполнено в этапе 0 (документы)**

- **Цель:** проверить аудит, уточнить архитектуру, Content System, интерфейсы, зависимости, миграцию, задачи и критерии приёмки.
- **Задачи:** сверить директиву с PR #53/#11; зафиксировать решения владельца; целевые 10 слоёв и контракты (`ARCHITECTURE.md`); Content System (`CONTENT_ARCHITECTURE.md`); этапы 0–10 и P0–P3 (`ROADMAP_V2.md`); `TECHNICAL_SPEC.md` V2; `CONCEPT_V2.md`; `DECISIONS.md`; `TECHNICAL_DEBT.md` TD-54+ (вкл. TD-68); `DEVELOPMENT_LOG.md`; `README.md`; ITDS `state/*`, `knowledge/*`.
- **Критерии приёмки:** документы созданы/обновлены; ссылки на файлы существуют; нет противоречий CONCEPT_V2/ROADMAP_V2/ARCHITECTURE/CONTENT_ARCHITECTURE/TECHNICAL_SPEC/TECHNICAL_DEBT/DECISIONS; `git diff --stat` — только `docs/*`, `README.md` (и `state/*`, `knowledge/*` в ITDS); код/данные/тесты не изменены; базовая линия 51/20568 зафиксирована; независимый аудит документов выполнен, findings исправлены; PR #56 открыт, не слит.
- **Оценка:** 1–2 PD (документы). **Факт выполнения:** см. `docs/DEVELOPMENT_LOG.md` (этап 0).

### Этап 1. Декомпозиция и фундамент — P0 — **выполнено в этапе 44 (PR #55, ITDS-59)**

- **Цель:** подготовить каркас для мира/контента/детерминизма, не меняя поведения игры.
- **Задачи:**
  1. `ContentRegistry` + адаптеры над существующими 10 загрузчиками (`data/*`, `data/rpg/*`); вынести из `GameSession` 27 методов загрузки/кэша/ошибок (см. `ARCHITECTURE.md` §6, шаг 1); `GameSession` — фасад-делегаты.
  2. `EventBus` (application-шина, без autoload), `ScreenStack`/`WorldHost` (переключение UI-экранов и будущего мира; `main.tscn` остаётся точкой входа), `SaveApplier`/маппер сейва (шаг 2 декомпозиции).
  3. Детерминизм: `battle_seed` не `0`/`randomize()` по умолчанию; явный `new_game_seed`/`world_seed`; `seed`-политика в тестах.
  4. `CharacterLifeService.apply_event` — идемпотентность по `event_id` (TD-35) — по возможности в этом этапе или в этап 4/6.
  5. Тесты нового каркаса; перенос `SaveManager` в `infrastructure` (без изменения поведения) — по готовности; **путь `scripts/core/save_manager.gd` подключается через preload в 34 файлах (включая 20 в `tests`, среди них `tests/faulty_save_manager.gd`, а также `game.gd:15` и `game_session.gd:27`)** — перенос либо с шимом по старому пути, либо с механическим обновлением путей в том же PR; удалить неиспользуемый `battle_rules_loader` в `game.gd` (4, 20).
- **Переиспользуется/изменяется:** `GameSession` (декомпозиция, поведение сохраняется), `game.gd` (по видам), загрузчики (обёртка), `SaveManager`/`SaveMigrations` (перенос).
- **Зависит от:** этап 0.
- **Критерии приёмки (измеримые):**
  - все 51 существующих набора зелёные без изменения ожиданий (кроме осознанного обновления проверок по исходному тексту — с сохранением смысла и записью в PR);
  - `GameSession` не содержит файлового I/O и `DEFAULT_PATH`-констант (проверяется тестом границ);
  - `ContentRegistry` отдаёт те же данные/ошибки, что прежние `_get_*`-методы (тест эквивалентности);
  - `EventBus`/`ScreenStack`/`WorldHost` не ломают headless-сцену (обычная, 800×450, 1920×1080) — exit 0 без WARNING/ERROR; `--import` exit 0;
  - `--check-only` изменённых скриптов exit 0; `game.gd` не содержит неиспользуемых зависимостей;
  - тесты: `test_content_registry.gd`, `test_seed_policy.gd`, `test_event_bus.gd` (или объединённые), `test_save_applier.gd`.
- **Риски:** хрупкие проверки исходного текста (`test_hub_life.gd` ищет `"HubEventsLoader"` в `game_session.gd`, `test_hub_lobby.gd` — в `game.gd`); порядок `_ready`; **40+ preload-ссылок** на пути `scripts/infrastructure/hero_content_loader.gd` (44 файла, из них 30 тестов) и `scripts/core/save_manager.gd` (34 файла, 20 в tests) — файлы не переименовывать/не перемещать без шима или синхронного обновления всех путей; `.uid`/`--import` для новых файлов. Митигация — осознанное обновление теста/путей в том же PR, сохранение семантики границ.
- **Изменяет:** TD-61; начало TD-54 (каркас).
- **Факт выполнения (этап 44, 2027-01-01; подробно — `docs/DEVELOPMENT_LOG.md`):**
  - `scripts/infrastructure/content/content_registry.gd` + `legacy_content_adapter.gd` (10 legacy-загрузчиков, обобщённый API §7.2, структурированные ошибки, события) и `content/manifest.json` (0.1.0, legacy-пак); `GameSession` без файлового I/O/путей данных, фасад-делегаты и прокси-совместимость; `tests/test_content_registry.gd` (193).
  - `scripts/application/event_bus.gd`, `screen_stack.gd`, `world_host.gd` (каркасы без подключения к рантайму; `main.tscn` не менялся); `tests/test_event_bus.gd` (49), `tests/test_screen_stack_world_host.gd` (90).
  - `scripts/application/save_applier.gd` (`build_snapshot`/`apply_loaded`/`build_load_notice`/`make_hero`, миграции legacy `life`/`rpg`, нормализация состояний) + эталон `tests/fixtures/save/v2_state_reference.json` (снят до рефакторинга); `tests/test_save_applier.gd` (79); JSON v2 идентичен прежнему.
  - `scripts/infrastructure/seed_policy.gd`; `battle_seed=0` больше не вызывает `randomize()` (`game.gd` → `session.derive_battle_seed()`; `BattleManager._init(0)` → `DEFAULT_BATTLE_SEED`); `world_seed` выводится из `starter_seed` (явное поле — в v3); gacha seed при 0 детерминирован; `tests/test_seed_policy.gd` (62).
  - TD-35: идемпотентность `CharacterLifeService.apply_event` по `event_id` (in-memory, сейв v2 не менялся; `test_character_life_service.gd` 218).
  - `game.gd`: удалён неиспользуемый `battle_rules_loader`; `SaveManager` перенос в `infrastructure` **отложен** (34 preload-ссылки; этап 3 / отдельный PR — TD-61).
  - Все 51 существующих набора зелёные без изменения ожиданий; `--import` exit 0; headless-сцена (обычная, 800×450, 1280×720, 1920×1080) exit 0 без WARNING/ERROR; `--check-only` изменённых/новых скриптов exit 0; независимый read-only аудит diff выполнен, findings исправлены/задокументированы; новая базовая линия тестов — в `docs/DEVELOPMENT_LOG.md` (этап 44).

### Этап H1. Авторские герои: эталонный комплект Магнуса — P0 — **выполнено в этапе 45 (ветка `feature/authored-heroes-magnus`, PR #56 открыт, не слит)**

- **Цель:** зафиксировать решения владельца по героям, провести аудит системы героев, создать оригинальный эталонный комплект Магнуса и стандарт authored-hero, встроить authored-героев в Content System без дублирования загрузчиков, перевести старт новой игры на настраиваемый стартовый пул и проверить отображение/анимации в игре.
- **Задачи/результат:**
  1. Аудит (`docs/AUTHORED_HEROES.md` §2): `data/heroes.json` (5), `data/gacha_heroes.json` (19), `HeroGenerator` (20 классов), `HeroContentLoader`, `GameSession` (старт/ростер/призыв/дубликаты), `GachaService`/`GachaContentLoader`/баннеры, `SaveManager`/`SaveApplier`/миграции, `CharacterLife*`, RPG-модели, `AssetLibrary`/`ProceduralArt`/`BattleArena`/`HubLobby`/`GameView`.
  2. Контент: `content/heroes/magnus/` (hero.json, identity 4 PNG, sprites 28 кадров, `animations/animations.json`, audio 8 WAV, dialogue 2 JSON), `content/heroes/index.json`, `content/heroes/starter_pool.json`, `content/manifest.json` 0.2.0 (`kinds: ["heroes"]`); генератор `tools/build_hero_assets.gd` (`--check`).
  3. Content System: расширение существующего `scripts/infrastructure/hero_content_loader.gd` (валидация/конвертация/view/пул/пути; legacy-API сохранён, файл не переименован), `ContentRegistry.set_kind_validator` + `duplicate_global_id`, тонкий `scripts/infrastructure/content/authored_hero_adapter.gd`, `tools/validate_content.gd -- --check`.
  4. Runtime: `_create_starting_party` выбирает случайного героя настраиваемого стартового пула детерминированно по seed (`SeedPolicy.starter_pool_index`; пул из 1 → Магнус; 2+ → разные seed дают разных героев); `HeroGenerator` для новых игр не используется (остаётся инструментом/тестами/legacy и `train_resident_class`); `authored_hero_to_runtime` → запись героя, совместимая с сейвами v2/CharacterLife/RPG; roundtrip с `id = magnus`; старые сейвы читаются.
  5. UI: `HeroShowcase` (fps/loop/кадры/события по манифесту, nearest, `advance(delta)`), оверлей «Витрина героя» в `GameView` (кнопка только для authored-героев), authored identity в карточках/портрете; адаптивность 800×450/1280×720/1920×1080; показ Магнуса в реальной игре проверен GUI-запуском и скриншотом.
  6. Тесты: `tests/test_authored_heroes.gd` (226), `tests/test_hero_animation.gd` (94), `tests/test_hero_showcase.gd` (72); осознанно обновлены проверки стартового героя в 9 существующих наборах (см. `docs/DEVELOPMENT_LOG.md`, этап 45); итог — 59 наборов / 21572 passed / 0 failed.
  7. Документация: `docs/AUTHORED_HEROES.md` (включая «Призыв и дубликаты» — аудит и предложение, ожидает решения владельца), `DECISIONS`, `CONCEPT_V2`, `CONTENT_ARCHITECTURE`, `CHARACTER_LIFE_SYSTEM`, `ROADMAP_V2`, `TECHNICAL_SPEC`, `TECHNICAL_DEBT`, `DEVELOPMENT_LOG`, `README`.
- **Границы этапа:** остальные 9 авторских героев не создаются (после утверждения стандарта); призыв/дубликаты не переделываются (только аудит и предложение); `data/heroes.json`/`data/gacha_heroes.json` не переносятся; `BattleArena`/Narrative-плеер/аудио-плеер не подключаются к authored-ресурсам.
- **Критерии приёмки (выполнены):** стандарт и валидатор (`validate_content.gd -- --check` exit 0, `build_hero_assets.gd -- --check` exit 0); новая игра = авторский герой из пула без `HeroGenerator`; пул настраивается без изменения кода; сейв/загрузка v2 и старые сейвы; все тесты зелёные; `--import` exit 0; headless-сцена 800×450/1280×720/1920×1080 exit 0 без ERROR/WARNING; GUI-скриншот; независимый аудит diff; PR #56 открыт, не слит.

### Этап H2. Магнус: интеграция авторского концепт-пакета владельца — P0 — **выполнено в этапе 46 (ветка `feature/magnus-owner-asset-pack` от `feature/authored-heroes-magnus`, PR #57 открыт, не слит)**

- **Цель:** полностью заменить временный H1-эталон «Магнус-человек-магус» подтверждённым концептом владельца (гифф, паладин, 5★, свет, танк/поддержка; `docs/art/magnus/`), сохранив стандарт authored-hero и совместимость H1.
- **Задачи/результат:**
  1. Контент: `content/heroes/magnus/hero.json` — канонический профиль Магнуса (гифф/паладин/Клятва преданности/Ветеран стражи, SSR + `stars: 5`, `element: light`, `roles: [tank, support]`, hp 165 / attack 21 / defense 4, `rpg` из `data/rpg/*`, личность/цели/биография владельца, `behavior` танка-поддержки, цитата владельца); обратно-совместимые опциональные поля `stars/element/roles` в схеме и валидаторе; диалоги и WAV переписаны под концепт.
  2. Визуал: `identity/{full_art 480×519, portrait 64×64, card 96×128, icon 24×24}.png` детерминированно получены `tools/build_hero_assets.gd` из исходника владельца `docs/art/magnus/identity/magnus_full_art.png`; стандарт `full_art` расширен (128..1024 px, аспект 0.5..2.0), витрина `HeroShowcase` показывает его `fit-with-aspect` в боксе 192×208 (nearest); спрайты 48×48 (28 кадров, H1-стандарт) перерисованы оригинально в образе льва-гиффа в серебряно-золотых латах с синей накидкой/табардом, белым воротником и молотом (skill — золотой щит/аура); манифест анимаций согласован; ассеты владельца сохранены в `docs/art/magnus/` (`.gdignore`, `docs/*` исключён из экспорта).
  3. UI/проверка: новая игра стартует новым Магнусом; витрина показывает новый арт/портрет/карточку/иконку/спрайты и мету «Щит новой семьи · Паладин · SSR · 5★ · Свет · Танк / Поддержка»; 6 анимаций; адаптивность 800×450/1280×720/1920×1080; GUI-скриншоты Windows (`preview_screenshots/h2_magnus_*.png`, не коммитятся), локальный сейв владельца не изменён.
  4. Тесты: обновлены `test_authored_heroes` (285), `test_hero_animation` (98), `test_hero_showcase` (75), `test_solo_start` (951; сольный прогон этажей 1–5 проходит), `test_game_flow` (231); новые проверки концепта (giff/paladin/SSR/5★, способности/ссылки, биография, отсутствие старого «магуса», гибкий full_art, мета-поля, H1-сейв, save/load); полный прогон — в `docs/DEVELOPMENT_LOG.md` (этап 46).
  5. Документация: `docs/AUTHORED_HEROES.md` §12 (таблицы «концепт → игра», маппинг способностей, пайплайн ассетов, аудит), `docs/art/magnus/README.md`, `DECISIONS`, `DEVELOPMENT_LOG`, `TECHNICAL_DEBT`, `README`.
- **Границы этапа:** остальные 9 героев концепт-листа 10 героев не создаются (после утверждения стандарта); боевая поддержка `bonus_action`-закланий (TD-43) не расширяется; призыв/дубликаты не меняются; `BattleArena`/Narrative/аудио-плеер не подключаются.
- **Критерии приёмки (выполнены):** `validate_content.gd -- --check` exit 0; `build_hero_assets.gd -- --check` exit 0 (40 файлов); все тесты зелёные (59 наборов / 21639 passed / 0 failed); `--import` exit 0; headless-сцена 4 разрешений exit 0 без ERROR/WARNING; GUI-скриншоты; независимый аудит diff (findings исправлены); PR #57 (игра) / ITDS PR #15 открыты, не слиты.

### Этап 2A. Мир и исследование: фундамент мира, пиксельный каркас и лагерь «Приют Подножия» — P0 — **ВЫПОЛНЕНО в этапе 47 (2A)** (ветка `feature/v2-stage2a-world-foundation` → **PR #58** открыт, не слит; ITDS `feature/itds-62-stage2a-world-foundation` → **ITDS PR #16**)

- **Результат (факт):** `FloorContentLoader` + `FloorContentAdapter` (виды `floors`/`environments` в `ContentRegistry`, `content/env_camp_foothold`, `content/floors/camp_foothold`: 2 комнаты, 5 объектов, 1 NPC, переходы, коллизии, спавны); `tools/build_world_assets.gd --check` (11 оригинальных PNG: тайлсет 16 px 8×2 + 10 спрайтов); `tools/validate_content.gd -- --check` (manifest 0.4.0, `heroes=1, floors=1, environments=1, errors=0`); домен `scripts/domain/exploration/` (`ExplorationService` + контракты MoveIntent/InteractionResult/TransitionResult; 1000 шагов → (182, 348.2756), детерминизм); `scenes/world/camp_foothold.tscn` (TileMapLayer, Camera2D limits, CharacterBody2D + AnimatedSprite2D Магнуса idle/walk 48×48 anchor (24,46), Y-sort, StaticBody2D, Area2D); `PlayerController`, `WorldScreen` (SubViewport 640×360, nearest, целочисленный масштаб ×2/×1+letterbox), реальное подключение `WorldHost`/`ScreenStack`/`EventBus` (кнопка «В лагерь», клавиша W, возврат «Назад»/Esc); `InputAdapter` world-команды + `WorldTouchControls` (джойстик/кнопка действия, multi-touch, wide/compact, скрыт без touch); `project.godot` nearest + pixel snapping (UI 1280×720 не изменён); `docs/WORLD_EXPLORATION.md`. Тесты: новые `test_floor_content` (133), `test_exploration_control` (203), `test_world_scene` (144), `test_world_input` (128), `test_pixel_pipeline` (204), `test_world_ui_flow` (134); осознанные правки `test_project_settings` (10) и `test_authored_heroes` (285: фикстура копирует floors/environments). GUI-скриншоты Windows: `s2a_camp_wide.png`, `s2a_camp_moving.png`, `s2a_camp_interact.png`, `s2a_camp_compact.png` (не коммитятся). Итог прогона — `docs/DEVELOPMENT_LOG.md` (этап 47 / 2A).
- **Границы 2A:** `floor_001` («Башня Завоевателей — Забытые руины») и существа не создавались; встречи/бой из мира — этап 4; сохранение исследования — этап 3 (in-memory + `snapshot_state()`); narrative-реплики — заглушки (этап 8).
- **Критерии приёмки 2A (выполнены):** `test_floor_content`/`test_exploration_control`/`test_world_scene`/`test_world_input`/`test_pixel_pipeline`/`test_world_ui_flow` зелёные; все прежние 59 наборов зелёные; `validate_content.gd -- --check`, `build_world_assets.gd -- --check`, `build_placeholder_assets.gd -- --check`, `build_hero_assets.gd -- --check`, `--import` — exit 0; headless-сцена 4 разрешений exit 0 без ERROR/WARNING; GUI-скриншоты; независимый аудит diff; PR открыты, не слиты.

### Этап 2B. Этаж 1 «Башня Завоевателей — Забытые руины», существа и интеграция по концепту владельца — P0 — **ВЫПОЛНЕНО в этапе 48 / 2B** (ветка `feature/v2-stage2b-floor-001`, PR открыт, не слит; ITDS `feature/itds-63-stage2b-floor-001`)

- **Факт 2B:** `content/floors/floor_001/` (6 основных комнат + секретный тайник, 19 объектов, 3 встречи-данных, 7 наград; головоломка «Механический мост», ловушки, точка сохранения, секретный проход, записи Архива, печать завершения), `content/environments/env_tower_floor_001` (тайлсет 16 px 8×4 + 21 спрайт, палитра 47 цветов; `tools/build_world_assets.gd -- --check` — 36 файлов), `content/creatures/` (3 вида: `ruin_sentinel`, `training_automaton`, `ruin_keeper`; варианты/элита/босс данными; спрайты 48×48), `CreatureContentLoader` + `CreatureContentAdapter` (kind `creatures`), расширения `FloorContentLoader`/`ExplorationService`/`WorldScreen`/`game.gd`/`GameSession` (переход лагерь↔этаж через `object_gate`, in-memory состояние визита, награды/встречи однократно в сессии, событие `encounter_requested` + заглушка-панель, тестовый API `complete_world_encounter`), `content/manifest.json` 0.5.0, `tools/validate_content.gd -- --check` (`heroes=1, floors=2, environments=2, creatures=3, errors=0`), 68 наборов тестов — **23347 passed / 0 failed**, GUI-скриншоты `preview_screenshots/s2b_*.png`, независимый аудит diff (см. `docs/DEVELOPMENT_LOG.md`, этап 48; `docs/WORLD_EXPLORATION.md` §8, §8.7). Осталось: бой из мира и награды в бою — этап 4; ИИ существ/анимации — этап 4/6; полная персистентность — этап 3.

- **Цель:** играбельный первый этаж Башни по концепту владельца (`D:\AI\logs\assets\floor1_concept\floor1_concept_1.jpg`, `_2.jpg`): 6 зон — Входной зал, Разрушенные коридоры, Учебный зал, Механический мост с головоломкой, Архив Башни, Зал Хранителя с элитным стражем; сундуки, механизм/рычаг, ловушки, точка сохранения, закрытая дверь с условием/ключом, секретный проход.
- **Задачи:**
  1. `content/floors/floor_001/` по схеме 2A (`floor.json`: kind `tower_floor`, type `tower_floor`; `map/map.json`; 6 комнат `rooms/room_*.json`; `objects/*` — сундуки/рычаг-механизм/мост/дверь/ловушки/точка сохранения/архивная записка/секретный проход; `encounters/*` — 2–3 встречи; `rewards/*`; `npcs/*` при необходимости; `config.scene` → `res://scenes/world/floor_001.tscn`), окружение `content/environments/env_tower_floor_001/` (тайлсет 16 px + спрайты, `tools/build_world_assets.gd` или отдельный детерминированный инструмент, `--check`), валидатор `validate_content.gd` проходит; переход из лагеря через `object_gate` (вместо заглушки) и обратно.
  2. `content/creatures/` — 2–3 существа среза (`creature.json`: id/name/type/origin/stats/level/traits/abilities/tactics/behavior/visual/sounds/variants), `CreatureContentLoader` + валидатор вида `creatures` (контракт `CONTENT_ARCHITECTURE` §4).
  3. Сцена `scenes/world/floor_001.tscn` на базе `WorldScene` (или обобщённый тип сцены мира по данным — без копипасты логики); переиспользование TileMapLayer/камеры/игрока; триггеры-зоны встреч (пока событие/заглушка перехода к бою — полная связка этап 4); точка сохранения — объект-заглушка (запись — этап 3).
  4. Головоломка «Механический мост»: рычаг/механизм с условием и флагом, открытие прохода (через `grants.flags` + `requires.flags`/`opens_room_ref` или расширение домена состоянием объекта), секретный проход с условием; ловушки — данные + обработка взаимодействия/зоны (эффект — этап 4/5).
  5. Контент-тесты: `test_floor_001.gd` (6 зон, достижимость всех комнат/секрета из входа, спавны/переходы/объекты/встречи/награды, негативные случаи), расширение `test_floor_content.gd`/`test_exploration_control.gd` (механизм/дверь/секрет/ловушка), `test_world_scene.gd` для floor_001, E2E-заглушка `лагерь → Врата → этаж 1`; GUI-скриншоты этажа.
  6. Документация: `docs/WORLD_EXPLORATION.md` §2B (таблица «концепт → контент»), `CONTENT_ARCHITECTURE` §4/§5, `ROADMAP_V2`, `DEVELOPMENT_LOG`.
- **Переиспользуется:** схема/загрузчик/домен/сцены/ввод/пиксельный каркас 2A (без переписывания). **Зависит от:** 2A, H1/H2 (Магнус), этапов 3/4 (связь с сохранением/боем — по мере готовности).
- **Критерии приёмки 2B:** все 6 зон проходимы и достижимы из входа; секрет и сундуки достижимы; механизм открывает проход; встречи/награды проходят валидацию; `validate_content --check`, инструменты ассетов `--check`, полный прогон тестов зелёный; headless+GUI проверки; аудит diff; PR открыт, не слит.
- **Риски:** объём контента 6 зон (жёсткие рамки среза, оригинальная графика — процедурная); расширение домена состоянием объектов (механизм/дверь/секрет) без поломки детерминизма 1000 шагов; производительность TileMapLayer на больших комнатах (бюджеты — этап 9/10).

### Этап 2 (исходная формулировка директивы, выполнена в объёме 2A)

### Этап 3. Сохранения — P0 — 4–6 PD — **ВЫПОЛНЕНО в этапе 49 / 3** (ветка `feature/v2-stage3-saves-v3`, PR #60 открыт, не слит; ITDS `feature/itds-64-stage3-saves-v3`)

- **Факт этапа 3:** `SaveMigrations.LATEST_SCHEMA_VERSION = 3`; схема v3 (12 полей v2 сохранены + `content_version`, `world_seed`, `exploration` из 15 полей, `narrative`, `npcs`, `presentation`); миграция `2→3` без потерь (и `0→1→2→3`, идемпотентна); строгая валидация v3 (whitelist/типы/диапазоны/лимиты; неизвестные id контента сохраняются); `schema_version > 3` → архив + сообщение, файл не перезаписывается, `.bak` сохраняется; backup/rollback; интеграция с миром 2B (`ExplorationService.restore_persisted_state`, `GameSession.capture_exploration`/`restore_exploration_into_service`, `game.gd._sync_world_state`/`_autosave_world`, продолжение с сохранённой локации/комнаты/позиции; точка сохранения + автосохранения переходов/наград/встреч); секция `roster`/`hero_sparks` **не добавлена** (ожидает решения владельца, `docs/AUTHORED_HEROES.md` §9). Новые тесты `test_save_v3_migration` (332) и `test_world_persistence` (168); обновлены `test_save_*`, `test_*_persistence`, `test_floor_001_flow`, `test_world_ui_flow`; полный прогон — **70 наборов / 23948 passed / 0 failed**; GUI Windows `preview_screenshots/s3_{save_crystal,after_reload_floor,loaded_camp}.png` (не коммитятся; сейв владельца восстановлен). Документация: `docs/SAVE_SYSTEM_V3.md`. Аудит diff — findings исправлены (`docs/DEVELOPMENT_LOG.md`). **Следующий — этап 4 «Связка исследования и боя».**
- **Цель:** сохранения нового поколения (v3), покрывающие мир/исследование/диалоги/состояние NPC.
- **Задачи:** схема v3 (все секции из `ARCHITECTURE.md` §3.7: `exploration{location_ref, room_ref, position, facing, leader_hero_id, visited_locations, rooms, objects, encounters_done, flags, discovered, triggers, encounters, reward_claims, world_items}`, `content_version`, `world_seed`, `narrative{flags, seen, codex, arc, hero_beats}`, `npcs`, `presentation{visual_costumes, locale, settings}`, а также секция `roster` — ресурс развития уникальных героев `hero_sparks` по предложению `docs/AUTHORED_HEROES.md` §9, если владелец утвердит его к этому этапу — **не утверждена, не добавлена**); миграция `2→3` (дефолты, без потерь); whitelist в `_prepare_payload`/`_validate_payload`; политика downgrade (неизвестная будущая версия — не перезаписывать, сообщить); backup/rollback; тесты.
- **Зависит от:** этап 2 (данные), этап 1 (SaveApplier).
- **Критерии приёмки:** `SaveMigrations.LATEST_SCHEMA_VERSION == 3`; v2 без потерь читается как v3 (все прежние поля сохранены); `v2→migrate→save→load` идентичен; битые/неизвестные поля отклоняются по правилам; будущая версия не уничтожает файл; backup/rollback покрыты тестами; старые тесты сохранений зелёные.
- **Тесты:** `test_save_v3_migration.gd` (новый), существующие `test_save_manager`, `test_save_metadata`, `test_save_migrations`, `test_save_repository`, `test_*_persistence`.
- **Изменяет:** TD-60, TD-36 (закрытие downgrade-риска).

### Этап 4. Связка исследования и боя — P0 — 5–8 PD — **ВЫПОЛНЕНО в этапе 50** (ветка `feature/v2-stage4-encounter-combat` от `feature/v2-stage3-saves-v3` → PR открыт, не слит; ITDS `feature/itds-65-stage4-encounter-combat` → ITDS PR открыт, не слит)

- **Факт этапа 4:** `EncounterRequest`/`EncounterResult` (`scripts/domain/combat/encounter_contracts.gd`), `EncounterBuilder` (`scripts/domain/combat/encounter_builder.gd`: roster из `content/floors/*/encounters` + `content/creatures` с `creature_id`/`variant`/`enemy_id`, статы/уровень/способности/тактика/behavior/спрайт, формула статов и seed `SeedPolicy.encounter_seed_for(world_seed, ref, salt, attempt)`), `BattleManager.setup(..., enemy_roster)` (явный roster врагов; legacy-путь не сломан; события/`EncounterResult` несут `creature_id`/`variant`/`enemy_id`, `rounds_played`/`total_elapsed`), запуск боя из мира (`WorldScreen` → `game.start_world_encounter` → `ScreenStack("battle")` поверх скрытого/приостановленного мира → бой → `EncounterResult` → `game._finish_world_battle` → `BattleOutcomeApplier`/`GameSession.apply_encounter_result` → возврат в ту же комнату/позицию (`continue_world_after_battle`/Enter/«Вернуться в мир») с сообщением о наградах; поражение — откат к точке входа комнаты, встреча остаётся для повтора), `BattleOutcomeApplier` (победа: награды встречи/этажа однократно через `reward_claims`/`world_items`, `on_victory.flags`, `floor_cleared`, XP/уровни `RpgProgressionService` (`encounter_xp_reward` = 100 + 45×level), миссии `battle_victory`, Character Life `encounter_victory` с `event_id = encounter:<ref>:battle:win[:attempt]`, `attempts`; поражение: без наград/постоянной смерти/потери героев, Character Life `encounter_defeat`, `cleared=false/triggered=false`, `attempts+1`; идемпотентность `already_applied`/`already_cleared`, в т.ч. после загрузки; Хранитель руин → `guardian_defeated` + `floor_cleared` + `reward_guardian` (80 золота, «Печать Хранителя»), далее печать этажа `floor_001_completed` + `reward_floor_clear`), сохранение v3 без v4 (аддитивное `exploration.encounters[ref].attempts`, валидация `SaveManager`; после load побеждённые встречи не триггерятся, поражение можно повторить); UI арены — PNG существ контента (`AssetLibrary.texture_from_path`, fallback по имени), `test_battle_arena`/`test_procedural_assets` не ослаблены (паритет `ENEMY_SPECS` сохранён). Тесты: новые `test_encounter_contracts` (129), `test_battle_outcome` (138), `test_encounter_trigger` (122), `test_vertical_slice_flow` (76); осознанные правки `test_floor_001_flow` (248), `test_world_persistence` (175), `test_save_v3_migration` (344). Полный прогон — **74 набора / 24 446 passed / 0 failed, все exit 0**; `--import`, `validate_content --check`, `build_world_assets --check` (36), `build_placeholder_assets --check` (122), `build_hero_assets --check` (40) — exit 0; headless-сцена (обычная, 800×450, 1280×720, 1920×1080) — exit 0 без ERROR/WARNING; `git diff --check` — чисто; GUI Windows (`preview_screenshots/capture_s4.gd`, отдельный сейв; сейв владельца не изменён) — `s4_encounter_prompt.png`, `s4_battle_content_enemies.png`, `s4_battle_victory.png`, `s4_return_world_rewards.png` (не коммитятся). Документация: `docs/ENCOUNTER_COMBAT_LINK.md`, `ARCHITECTURE.md` §3.1–3.2/§4, `WORLD_EXPLORATION.md` §9, `SAVE_SYSTEM_V3.md` §12, `TECHNICAL_SPEC.md`, `TECHNICAL_DEBT.md`, `DECISIONS.md`, `DEVELOPMENT_LOG.md`, `README.md`. Независимый read-only аудит diff — findings исправлены (`docs/DEVELOPMENT_LOG.md`, этап 50). **Следующий приоритет по прямому запросу владельца — пространственное лобби/гильдия «Приют Подножия» (этап 7a, вид сверху: Врата, Круг Призыва, таверна, лавка, доска заказов, казарма; NPC/герои по расписанию `HubService`, взаимодействие, старая диорама — fallback), затем этап 5 (позиционный бой).**

- **Цель:** встреча → бой → возврат с последствиями.
- **Задачи:** `EncounterRequest` → бой существующим `BattleManager` (пока без позиций) → `EncounterResult` → `BattleOutcomeApplier` (награды, XP, `CharacterLifeService`-события, память/цели/отношения, задания, флаги `on_victory`/`on_defeat`) → возврат в исходную комнату/позицию; идемпотентность триггера/повторного входа; встречи и награды из контента (`encounters/`, `rewards/`); `encounter_builder`. **Идентификация врагов:** события боя и `EncounterResult` несут `creature_id`/`variant` (не только отображаемое имя); арена/fallback сопоставляют по id (имя — fallback).
- **Зависит от:** этапы 2, 3.
- **Критерии приёмки:** E2E headless `лагерь → локация → встреча → победа → возврат → сохранение → загрузка` даёт идентичное состояние; повторный вход не дублирует встречу/награды/память; поражение даёт последствия без необратимой потери героев; `seed` детерминирован.
- **Тесты:** `test_encounter_trigger.gd`, фрагмент `test_vertical_slice_flow.gd`.
- **Риски:** замена 3 врагов на существ из контента ломает паритет `test_procedural_assets` (`enemy_names`/`ENEMY_SPECS`, `size() == 3`) и `test_battle_arena` (сопоставление по имени, коллизия одинаковых имён) — обновлять проверки паритета осознанно, с сохранением смысла; тест на двух существ с одинаковым `name`.
- **Изменяет:** TD-54/56 частично, `BattleResultService` (расширение).

### Этап 7a. Пространственное лобби/гильдия «Приют Подножия» — P0 — **ВЫПОЛНЕНО в этапе 51** (ветка `feature/v2-stage7a-spatial-hub` от `feature/v2-stage4-encounter-combat`, **PR #62** открыт, не слит; ITDS `feature/itds-66-stage7a-spatial-hub`, ITDS PR #20)

- **Факт 7a:** `camp_foothold` расширен до 4 комнат (площадь с Кругом Призыва/Шатром/Доской, таверна/лавка, ремесленный ряд, тропа к Вратам) — все 10 точек `data/hub_locations.json` представлены объектами с `hub_location_id` (коллизии, маркеры, подсказки, 9 новых оригинальных спрайтов; `build_world_assets --check` — 45 файлов); валидатор `FloorContentLoader` проверяет покрытие/достижимость (`config.hub_coverage`); подход + «Действие» → посещение (`visit_hub_location`/`hub_state`) + панель точки (legacy-диорама `HubLobby`) с существующими командами (`HubFormatter`), Врата → `floor_001`, мир на паузе под панелью и возврат на ту же позицию; «Хаб»/H/«В лагерь» открывают пространственный хаб, диорама — fallback (`CMD_HUB_PANEL`/P и панель точки); актёры по расписанию (`get_hub_view().schedule`, день/вечер) с детерминированной анимацией/патрулём/пузырями и разговором; «Завершить день» из таверны обновляет расписание/актёров и автосохраняет v3 (схема не менялась); новые тесты `test_spatial_hub_content` (194), `test_spatial_hub_flow` (235), `test_spatial_hub_actors` (73); `docs/SPATIAL_HUB.md`. **Следующий — этап 5 (позиционный бой), затем 7b (глубина гильдии/инициативы/Character Life), 6 (автономный ИИ).**

### Hotfix этапа 52 (2027-01-01, ветка `feature/v2-startup-lobby-hotfix` от `feature/v2-stage7a-spatial-hub`, PR #63 открыт, не слит; ITDS PR #21) — «V2: запуск сразу в пространственное лобби, апгрейд старых сейвов на Магнуса, визуал Магнуса везде, ввод/кнопки лобби»

- **Факт hotfix:** после установки debug APK владелец увидел старое меню/старых героев/нерабочие кнопки. Исправлено: (1) старт сразу в пространственном лобби (сохранённая локация/позиция или «Приют Подножия»; старое меню — вторично по Esc/«Назад», возврат в лобби — «Хаб»/H; ошибка контента → безопасный fallback на меню с сообщением); (2) политика старта для доавторских сохранений (v2 без `magnus`/авторских героев): байт-в-байт архив рядом с сейвом, новая игра V2 с Магнусом, идемпотентно, ошибка архивации не перезаписывает оригинал; v2/v3 с authored-героем не сбрасываются (`docs/SAVE_SYSTEM_V3.md` §14); (3) визуал Магнуса в арене/бою (authored idle-кадр 48×48), карточках/панели (portrait), 2D-сцене хаба и мире; legacy — прежний fallback (`docs/AUTHORED_HEROES.md` §13); (4) ввод: `main.tscn`/`WorldScreen` `MOUSE_FILTER_IGNORE` — тач/клики по миру доходят до touch-контролов/джойстика и не перехватываются GUI (Android), панель точки поверх мира получает клики/тап по маркерам/кнопкам/«Закрыть», кнопки действий в compact видны без прокрутки, touch-контролы скрыты на паузе (`docs/SPATIAL_HUB.md` §10). Новый набор `test_startup_lobby_hotfix.gd` (217); в 20 существующих UI-наборе — инъекция `start_in_lobby=false`/`upgrade_legacy_save_on_start=false` для сохранения смысла legacy-фикстур; полный прогон — **78 наборов / 25 249 passed / 0 failed**. На эмуляторе Android (debug APK) подтверждены старт в лобби, Магнус в мире/меню, touch-контролы, панель точки и тап по маркеру, закрытие панели; GUI Windows: `preview_screenshots/fix_*.png` (не коммитятся; сейв владельца не изменён). **Следующий шаг:** пересборка debug APK под реальное Android-устройство и проверка на нём, затем **этап 5 (позиционный бой)**.

### Этап 5. Позиционный бой — P0 — 10–15 PD — **следующий после hotfix этапа 52 (пересборка APK и Android-проверка)**

- **Цель:** позиционная тактическая модель (ряды/слоты или сетка) за флагом правил.
- **Задачи:** позиции (2–3 ряда × слоты на сторону или сетка), дистанции/дальность, роли (фронт/поддержка/тыл), шаги/позиционные решения, угрозы, вражеский ИИ по угрозе (не случайная цель), события позиций (`position_changed`), `EncounterSpec` из данных (`creatures/variants`), враги/элита/боссы из контента (`content/creatures/*`; `monsters.json` — механика по `rpg_ref`); старый тиковый режим — fallback; флаг правил `positioning_enabled` (или аналог).
- **Зависит от:** этап 4.
- **Критерии приёмки:** флаг выключен — все старые тесты/баланс зелёные; флаг включён — одинаковый seed → идентичные события/лог; герои выбирают позицию по личности (базовая версия), враги — по угрозе; property-инварианты (HP 0..max, конец боя ≤ N тиков/раундов, нет «зависания»); события позиций/решений в логе.
- **Тесты:** `test_combat_positioning.gd` (новый); старые `test_battle_manager`, `test_rpg_combat`, `test_battle_arena` без изменений ожиданий.
- **Риски:** см. этап 4 (идентификация врагов по `creature_id`/`variant`; паритет `ENEMY_SPECS`); баланс — симуляторы должны оставаться зелёными при выключенном флаге.
- **Изменяет:** TD-56 (основное), TD-55 (позиционные решения — частично).

### Этап 6. Автономный ИИ — P0 — 10–15 PD

- **Цель:** единый объяснимый контракт решений и приказы 5 типов.
- **Задачи:** `DecisionContext → DecisionResult`; `AiArbiter`/`AutonomyPolicy`; влияние личности/состояния/памяти/отношений/целей на выбор цели, способности/заклинания/расходника, позиции, помощи союзнику (лечение/защита), отступления; приказы (5 типов — `ARCHITECTURE.md` §3.3) как модификаторы весов; редкий объяснимый отказ (≤1 на героя за бой; при HP < 20% — исполняется; причина/память/журнал); `intent_decided`; панель приказов 48 dp (значки/тултипы, wide/compact); существующие `choose_*` — адаптеры (старые тесты зелёные).
- **Зависит от:** этап 5.
- **Критерии приёмки (матрица «персонаж × ситуация»):**
  - два героя одного класса с разными личностью/состоянием/памятью/отношениями дают разные видимые решения (≥3 сценария в `test_autonomous_party.gd`);
  - каждое решение содержит `reason`/`explanation`/`scores`;
  - все 5 приказов меняют поведение; критическая ситуация (HP < 20%) — приказ исполняется; отказ ≤1 на героя за бой, только по правилу и с причиной в журнале; 0 случайного саботажа;
  - одинаковый seed + одинаковое состояние → идентичные `DecisionResult`/события; вход не мутируется;
  - помощь союзнику (лечение/защита) реально применяется к союзникам, а не только к себе.
- **Тесты:** `test_autonomous_party.gd`, `test_orders.gd`, `test_ai_determinism.gd` (имена уточняются); старые `test_character_decision_service`, `test_rpg_combat` зелёные (адаптеры).
- **Изменяет:** TD-55 (основное), TD-29/TD-30 (влияние памяти/отношений).

### Этап 7. Гильдия и Character Life — P0 (7a, минимум среза) / P1 (7b, полная гильдия) — 4–6 PD (7a) + 5–8 PD (7b) — **7a (пространственное лобби/гильдия «Приют Подножия», вид сверху) — следующий приоритет после этапа 4 по прямому запросу владельца**

- **Цель:** пространственный лагерь и живая жизнь героев. Этап разделён явно: **7a** — минимум, необходимый вертикальному срезу (входит в P0-обязательство среза); **7b** — полная пространственная гильдия (P1, вне обязательств среза).
- **Задачи 7a (P0, для среза):** лагерь как пространственная сцена (актёры по расписанию, приближение/реплика/взаимодействие, смотритель у Врат и NPC); реплики героев по личности/состоянию/памяти (совместно с этапом 8-ядро); живое поведение героев видно в лагере; «Завершить день» — взаимодействие в лагере (объект/зона, а не кнопка-замена жизни) с прогоном `simulate_guild_cycle` и видимым расписанием; `GuildSimulationService`/`HubService`/`CharacterLifeService` — доменное ядро; `HubLobby` — fallback.
- **Задачи 7b (P1):** инициативы и просьбы с выбором (2–3 в день: тренировка/ресурс/сомнение в приказе → принять/отклонить/дать ресурс → память/отношения/цели); события дня и последствия следующего дня; интеграция `professions`/`missions`/`hub_events` по волне M4 (`CONTENT_ARCHITECTURE.md` §8.3); расширенные расписания/здания/рабочие места.
- **Зависит от:** 7a — этапы 2 (мир/лагерь) и 8-ядро (диалоги/реплики); 7b — дополнительно этап 6 (приказ/«сомнение в приказе») и этап 4 (последствия боя).
- **Критерии приёмки (7a):** в лагере можно ходить и взаимодействовать с героями/NPC; реплика зависит от личности/состояния/памяти; живое поведение героев видно (переходы актёров по расписанию); «Завершить день» работает в пространстве и влияет на следующий день; нет необратимых потерь; headless-тест соответствия расписания `get_hub_view()["schedule"]`; детерминизм.
- **Критерии приёмки (7b):** выбор в просьбе имеет последствие в `life` и видимой реплике; события дня/последствия видны; тесты `test_initiatives_choice.gd`; отсутствие регрессий.
- **Тесты:** `test_guild_life_loop.gd` (7a), `test_initiatives_choice.gd` (7b).
- **Изменяет:** TD-59, TD-53/TD-51 (интеграция — 7b), TD-32.

### Этап 8. Narrative — P0 (ядро) / P1 (объём) — 12–18 PD

- **Цель:** сюжет, диалоги, выборы, флаги, события, оригинальный мир; Башня — загадка.
- **Задачи (ядро, P0):** `docs/WORLD_BIBLE.md` (создаётся; оригинальный мир; вариант — §8 вопрос 1), `content/**/dialogue/*` + `data/narrative/*` (сцены, шаблоны, слухи, личные истории), `NarrativeLoader` (строгая валидация), `NarrativeService` (условия/эффекты/флаги/доступность; детерминирован), `SceneView` (оверлей, пропуск, wide/compact), заполнение секции `narrative` схемы v3, эффекты → `CharacterLifeService`/журнал/кодекс; контент среза: пролог, смотритель у Врат, лагерь, порог этажа, записка/лор, возврат, слух/зацепка.
- **Задачи (объём, P1/P2):** главы, фракции, личные истории героев, полноценные NPC-диалоги, последствия выборов.
- **Зависит от:** этапы 2, 3 (секция `narrative`), 4 (события боя). Для «сомнения в приказе» — этап 7 использует реплики.
- **Критерии приёмки:** сцены/условия/эффекты/флаги/достижимость проходят headless-тесты; 0 сети/LLM; тексты в данных; выбор виден в последующей реплике/кодексе/памяти; старый сейв грузится без сцен; сцена пропускается и не блокирует игру; оригинальные имена/тексты (без D&D-имён).
- **Тесты:** `test_story_flags_slice.gd`, `test_narrative_reachability.gd`.
- **Изменяет:** TD-57, TD-67 (allowlist/лор-слой).

### Этап 9. Визуальное развитие — P3 — 12–20 PD + арт/звук (внешняя зависимость)

- **Цель:** переход к настоящему 2D pixel art и звуку поверх функционального каркаса.
- **Задачи:** тайлсеты/окружения, спрайты и анимации (idle/walk/attack/skill/hurt/death) для героев/существ/NPC, портреты/карточки/полный арт/иконки (`content/heroes/<id>/identity/`), 9-patch UI-рамы, bitmap-шрифт с кириллицей (OFL/CC0/собственный), FX, музыка/эмбиент/SFX (`content/audio/*`), `CharacterVisual`/`AudioDirector`, атласы/паковка, `manifest.json` палитры/лицензий, `--check`; пиксельные состояния/визуальные индикаторы.
- **Зависит от:** этапы 2 (технический каркас), 8 (контент).
- **Критерии приёмки:** все ассеты из контентной системы; палитра/стиль единообразны (валидатор); `--check` exit 0; UI читается на 800×450/1280×720; headless exit 0; звук отключаем/опционален; APK собирается; лицензии зафиксированы (`CREDITS`);
- **Тесты:** `test_pixel_pipeline.gd` (расширение), `test_golden_screenshots.gd`.
- **Риски:** отсутствие художника/звука — плейсхолдеры до готовности; внешний арт — решение владельца (§8).
- **Изменяет:** TD-58, TD-47 (заменяется).

### Этап 10. Масштабирование — P2 — 12–20 PD

- **Цель:** расширение мира и контента без переписывания кода.
- **Задачи:** новые этажи (`content/floors/floor_002+`), регионы, фракции, герои (`content/heroes/*`), существа (варианты/элита/боссы данными), классы/специализации (выборочно `data/rpg/*` → `content/`), предметы/экипировка, сюжетные главы (этап 8-объём), дополнительные механики; начальный контент после пилота — в объёме «пилотного расширения этапа 10»; перенос/обёртка общих каталогов по волне M6; локализация (TD-66) и оптимизация (TD-64) по готовности.
- **Зависит от:** этапы 1–9 (стабильные P0/P1).
- **Критерии приёмки:** новый этаж/герой/существо/класс добавляются **без изменения кода** (только контент + валидатор); валидатор/тесты контента зелёные; регрессия зелёная; бюджеты производительности не ухудшаются (замеры); сейвы совместимы (новые id — аддитивно).
- **Итоговая оценка:** см. §6.

---

## 4. Вертикальный срез (директива §13) — главный результат первого большого этапа

### 4.1 Сценарий (директива §13)

1. **Начало:** игрок начинает с **одним сгенерированным героем** в лагере **«Приют Подножия»**; есть **смотритель у Врат** и **короткий пролог**.
2. **Лагерь:** игрок свободно перемещается; может поговорить с NPC, взаимодействовать с объектами, исследовать лагерь, увидеть живое поведение героев, получить первую сюжетную зацепку.
3. **Башня:** игрок переходит на первый этаж. Этаж включает: одну исследуемую локацию; около трёх комнат; записку или элемент лора; простую головоломку; тайник; встречу с противниками.
4. **Бой:** запускается автономное позиционное сражение; герой самостоятельно принимает решения; владелец (игрок) может отдавать тактические приказы; поведение противников определяется их собственными параметрами.
5. **Возвращение:** после боя начисляются награды, изменяется состояние героя, появляются воспоминания и реакции, игрок возвращается в лагерь, можно поговорить о произошедшем, появляется новая зацепка о Башне.
6. **Сохранение:** игрок может сохранить прогресс, закрыть игру и продолжить с сохранённого состояния.

### 4.2 Критерии приёмки вертикального среза — все 16 критериев директивы

| № | Критерий (директива §13) | Этап, где достигается | Как проверяется |
|---:|---|---|---|
| 1 | Игрок начинает с одним героем | 2 (старт/лагерь), 8 (пролог) | `test_vertical_slice_flow.gd` (старт новой игры → 1 герой); `test_solo_start` (регрессия) |
| 2 | Можно свободно перемещаться по лагерю | 2 | `test_exploration_control.gd`; headless-сценарий «3 минуты движением» |
| 3 | Работают камера и коллизии | 2 | `test_exploration_control.gd` (камера в bounds, 1000 шагов, коллизии/скольжение) |
| 4 | NPC доступны для взаимодействия | 2/7a/8 | `test_world_locations.gd` (NPC/зоны), `test_guild_life_loop.gd`, E2E |
| 5 | Есть диалоги | 8 | `test_story_flags_slice.gd`, `test_narrative_reachability.gd` |
| 6 | Есть исследуемая локация Башни | 2 (контент `floor_001`) | `test_floor_content.gd`, `test_world_locations.gd` |
| 7 | Работают комнаты и переходы | 2 | `test_exploration_control.gd` (переходы достижимы), `test_floor_content.gd` (граф комнат) |
| 8 | Есть интерактивные объекты | 2/4 | `test_floor_content.gd` (objects/схемы), `test_encounter_trigger.gd`/E2E (сундук/рычаг/записка) |
| 9 | Работает хотя бы одна головоломка | 2 (данные объекта/механизма) | сценарий E2E/`test_floor_content.gd` (рычаг открывает проход/тайник); ручной чек-лист |
| 10 | Есть встреча с противниками | 4 | `test_encounter_trigger.gd`, E2E |
| 11 | Бой использует позиционную модель | 5 | `test_combat_positioning.gd` |
| 12 | Герои самостоятельно выбирают действия | 6 | `test_autonomous_party.gd` |
| 13 | Приказы действительно меняют поведение | 6 | `test_orders.gd`; E2E (приказ → изменение лога/поведения) |
| 14 | Решения объяснимы и воспроизводимы | 1/6 | `test_ai_determinism.gd` (seed), `reason`/`explanation`/`scores` в событиях; `intent_decided` |
| 15 | После боя есть последствия | 4/6/7a | E2E (память/состояние/отношения/флаги/журнал после боя), `test_guild_life_loop.gd` |
| 16 | Сохранение корректно работает после перезапуска | 3/4 | `test_save_v3_migration.gd`, E2E save→reload→сравнение состояния (включая позицию/флаги/память/отношения) |

**Дополнительные измеримые условия (критерии качества среза):**
- **Главный принцип:** в одинаковой ситуации два героя одного класса с разными личностью/состоянием/памятью/отношениями принимают разные объяснимые решения (≥3 сценария в `test_autonomous_party.gd`); каждое решение — с `reason`/`explanation`/`scores`; детерминизм по seed.
- **Путь игрока:** до первого действия/первой встречи — движение и взаимодействие в мире, а не меню (ручной/headless чек-лист сценария); вход в игру до первого действия — ориентир ≤ 90 с (ручной замер, если доступен GUI).
- **Приказы:** 5 типов доступны; отказ ≤1 на героя за бой, только по правилу, с причиной; при HP < 20% приказ исполняется; 0 случайного саботажа.
- **Нет постоянной смерти героев**; поражение = последствия.
- **Offline:** 0 сетевых вызовов/LLM; всё локально.
- **Регрессия:** все 51 существующих набора зелёные (осознанные обновления ожиданий — только с сохранением проверок и фиксацией); headless-сцена (обычная/800×450/1920×1080) exit 0 без WARNING/ERROR; `--import`, `--check-only` изменённых скриптов, `tools/validate_content.gd -- --check` exit 0.
- **Производительность:** зафиксированы замеры p95 боя/входа в локацию/памяти; при отсутствии устройства/замеров — явная пометка «не проверено» и ручной чек-лист (`docs/ROADMAP_V2.md` §4.5).

### 4.3 Состав работ среза и оценка (этапы 1–8, без финального арта)

| Этап | Блок | PD (±25%) | Зависит от |
|---|---|---:|---|
| 1 | Декомпозиция и фундамент (`ContentRegistry`, `EventBus`, `ScreenStack`/`WorldHost`, seed, `SaveApplier`) | 6–10 | — |
| 2 | Мир, исследование, ведущий герой, контент лагеря/этажа, технический пиксельный каркас, touch | 20–28 | 1 |
| 3 | Сохранение v3 и миграция | 4–6 | 1, 2 |
| 4 | Встреча → бой → возврат, последствия | 5–8 | 2, 3 |
| 5 | Позиционный бой | 10–15 | 4 |
| 6 | Автономный ИИ и приказы | 10–15 | 5 |
| 7a | Лагерь-минимум среза (P0): пространство лагеря, NPC/смотритель, базовые реплики, живое поведение героев, «Завершить день» в пространстве | 4–6 | 2, 8-ядро |
| 7b | Полная пространственная гильдия (P1; вне обязательств среза): просьбы/инициативы с выбором, события/последствия, интеграция профессий/миссий | 5–8 (вне итога среза) | 7a, 6, 4, 8 |
| 8 | Narrative-ядро (P0) | 12–18 | 2, 3, 4 |
| **Итого срез (этапы 1–8, включая 7a; 7b — P1 вне среза)** | без финального арта/звука и внешнего арт-контента | **~71–106 PD** | |

### 4.4 Ограничения среза (вне первого прохода)
- Один этаж/локация (лагерь + этаж 1 с ~3 комнатами), 2–3 типа противников; без боссов/глубокого контента (P2).
- Narrative — пролог + 4–6 сцен + 1–2 выбора/флага + зацепка; без глав/антагониста (P1/P2).
- 5 приказов работают; расширение UX приказов — по обратной связи.
- Пиксельный каркас — плейсхолдеры/скриптовые спрайты с минимумом анимаций (idle/walk); финальный арт — этап 9 (P3).
- Gacha/обыватели/производство/миссии-счётчики в срезе не перерабатываются (совместимость сохраняется); переработка — этапы 7/10 по §5 и решению владельца.
- Локализация/оптимизация — позже (этап 10/9).

### 4.5 Тест-план среза (новые наборы; имена проектируемые)

1. `test_content_registry.gd` — реестр/адаптеры/ленивость/кэш/копии.
2. `test_content_validation.gd` — id (уникальность внутри вида и глобально), схемы, лимиты.
3. `test_content_links.gd` — корректность ссылок, `unknown_ref`.
4. `test_content_errors.gd` — понятные ошибки/битый JSON/будущая версия/отсутствующий ассет.
5. `test_content_reuse.gd` — переиспользование (классовый визуал, общая комната, общие способности/аудио).
6. `test_content_variants.gd` — варианты существ/костюмы героев не ломают базу; детерминированный выбор.
7. `test_hero_content.gd`, `test_creature_content.gd`, `test_floor_content.gd` — схемы и полнота контентных единиц.
8. `test_world_locations.gd` — валидация данных мира, спавны, переходы, достижимость, границы.
9. `test_exploration_control.gd` — движение/скольжение/камера/взаимодействие/переходы headless; детерминизм 1000 шагов.
10. `test_encounter_trigger.gd` — зона/объект → `EncounterRequest`; идемпотентность; награды/память один раз.
11. `test_combat_positioning.gd` — позиции/дистанции/роли/движение/вражеский ИИ по угрозе; property-инварианты; флаг правил; детерминизм.
12. `test_autonomous_party.gd` + `test_orders.gd` — матрица «персонаж × ситуация», 5 приказов, отказ (≤1/бой, HP<20% — исполняется), 0 саботажа, `intent_decided`, seed-детерминизм.
13. `test_save_v3_migration.gd` — 2→3, roundtrip, битые данные, backup/rollback, downgrade-политика.
14. `test_story_flags_slice.gd` — пролог/сцены/выбор/флаг/кодекс; offline; пропуск; достижимость.
15. `test_guild_life_loop.gd` — день после боя: расписание в пространстве, реплики, последствия.
16. `test_vertical_slice_flow.gd` — E2E: старт с 1 героем в лагере → движение/взаимодействие (NPC/смотритель, диалог, первая зацепка) → переход на этаж → записка/лор → головоломка (рычаг → проход) → тайник (сундук/награда) → встреча → позиционный бой с приказом → награды/последствия → возврат в лагерь → разговор о случившемся → save/load → идентичное состояние.
17. `test_slice_performance.gd` — замеры/бюджеты (p95 тика/время загрузки/память/размер).
18. `test_scene_loading.gd` — загрузка/переключение/выгрузка сцен мира и контента (`scenes/world/*`, `WorldHost`) без ошибок и утечек (scene loading tests, директива §16).
19. `test_pixel_pipeline.gd` + `test_golden_screenshots.gd` (SubViewport → эталон с допуском; по готовности).

**Регрессия:** 51 существующий набор (`tests/test_*.gd` и `tests/python/test_dndsu_import_homebrew.py`) — зелёные; headless-сцена; `balance_sim -- --solo` и `campaign_sim` — без регрессии баланса (пока правила боя меняются — флаги отката).

**Бюджеты-ориентиры (уточняются замерами, требуют утверждения):** p95 доменного тика боя (5×5) ≤ 5 мс desktop / ≤ 16 мс слабый Android; 60 FPS Windows, ≥30 FPS Android (сцена с ≤ 8–12 активными персонажами); вход до меню ≤ 3 с desktop / ≤ 5 с Android; загрузка локации ≤ 1.5 с; peak RSS Android ≤ 256 МБ, Windows ≤ 400 МБ; APK ≤ 35 МБ при текущих 29.2 МБ; текстуры контента ≤ 25 МБ, аудио ≤ 40 МБ; `data/` в сборке ≤ 10 МиБ до сжатия/выборочной упаковки.

### 4.6 Риски среза и митигация

| Риск | Митигация |
|---|---|
| «Большой взрыв» при вводе мира в UI-проект | `WorldHost` рядом с `main.tscn`; этап 1 до этапа 2; регрессия 51 набора после каждого шага |
| Рефакторинг боя/решений ломает десятки тестов | флаги правил; старый тик — fallback; адаптеры `choose_*`; тонкие события |
| Headless-тесты физики/камеры | доменная модель шагов/коллизий; сцены — тонкий адаптер + smoke |
| Хрупкие проверки исходного текста | известный список (`ARCHITECTURE.md` §6); обновлять осознанно в том же PR |
| Замена 3 врагов на существ из контента ломает паритет `test_procedural_assets` (`enemy_names`/`ENEMY_SPECS`, `size() == 3`) и `test_battle_arena` (сопоставление по имени) | события боя несут `creature_id`/`variant`; арена/fallback сопоставляют по id, имя — fallback; паритетные тесты обновляются осознанно, с проверкой на двух существ с одинаковым именем |
| Перемещение `SaveManager` в `infrastructure` ломает preload-пути (34 файла, включая 20 в `tests` и `tests/faulty_save_manager.gd`) | шим по старому пути или механическое обновление путей в одном PR с явным перечнем; то же для `hero_content_loader.gd` (44 файла, 30 тестов) |
| Сейв v3 и откат прошивки | миграция 2→3; тесты; downgrade-политика (не перезаписывать) |
| Нет художника/звука/устройства | плейсхолдеры; арт — этап 9; честные пометки «не проверено» |
| Объём JSON/APK | бюджеты; ленивая загрузка; выборочная упаковка `data/rpg` (TD-64) |
| Расползание объёма | §4.4 «вне среза»; новые идеи — P1/P2/P3 |

---

## 5. Судьба существующих подсистем (директива §15)

Перед изменением каждой системы определяются: текущая роль, зависимости, используемые данные, возможность повторного использования, стоимость миграции, риски регрессии. Не удалять существующие подсистемы; не создавать дублирующие.

| Система (факт) | Текущая роль | Направление по директиве §15 | Что делаем и когда | Риск регрессии |
|---|---|---|---|---|
| **Gacha / призыв** (`GachaService`, `gacha_banners.json`, 2 баннера, 24 legacy-героя `h001–h005`/`g101–g119`; новые герои — авторские из `content/heroes/`, H1) | случайное получение героев/обывателей за золото с pity; герои уникальны, дубликат → золото + счётчик (ресурс развития — proposal H1, `docs/AUTHORED_HEROES.md` §9) | → **Круг Призыва** и получение героев в рамках приключений; уникальные авторские герои, дубликат → специальный ресурс развития | Сохранить API/сейвы; в срезе не ломать (решение владельца по ресурсу развития — ITDS-100); переработка — этап 7/10 (P2): Круг Призыва как объект в лагере/сюжетные условия, награды приключений | Средний: `test_gacha_*`, `test_gacha_ui`, сейвы `gacha`/`reserve` |
| **Миссии-счётчики** (`MissionService`, `missions.json`, 9 заданий) | задания с целями-счётчиками и наградами золотом | → поручения, задания и сюжетные задачи | Сохранить; переработка в поручения гильдии/сюжетные задачи — этап 7/8 (P1/P2); в срезе — совместимость | Средний: `test_missions_*`, `test_missions_ui` |
| **Обыватели и профессии** (`professions.json`, 6 профессий, `CivilianService`/`CitizenGenerator`, производство/обучение) | производство золота/лечения/настроения за день | → жизнь и деятельность гильдии | Сохранить; интегрировать в пространственную гильдию (этап 7) — рабочие точки/NPC/распорядок; не удалять | Средний: `test_civilians_professions`, `test_hub_life` |
| **«День в гильдии»** (кнопка/`G` → `simulate_guild_cycle`) | проживание дня одной кнопкой | → завершение дня в пространственной локации | Доменный `simulate_guild_cycle` сохраняется; UI-кнопка заменяется взаимодействием в лагере (этап 7); `HubLobby` — fallback | Средний: `test_game_session`, `test_guild_simulation_service` |
| **Единственный приказ `focus_order`** | «атаковать первую доступную цель» | → один из 5 приказов | Сохранить как адаптер/частный случай `focus_target` (этап 6); старые тесты зелёные | Средний: `test_character_decision_service`, `test_battle_manager`, `test_game_flow` |
| **Обыватели/хаб-лобби** (`HubLobby`, `HubService`, `hub_locations.json`, `hub_events.json`) | диорама-оверлей с расписанием день/вечер | → основа пространственного лагеря | Данные/расписания/события сохранить; сцена мира — этап 2/7; `HubLobby` — fallback | Низкий–средний: `test_hub_lobby`, `test_hub_life` |
| **RPG-каталоги** (`data/rpg/*`, 13 каталогов, 2.1.0) | основа RPG Identity (народы/классы/заклинания/монстры/предметы…) | → основа RPG | Сохранить; доступ через `ContentRegistry`-адаптер (этап 1); расширять выборочно (этап 10); монстры — `rpg_ref` из существ (этап 5) | Низкий: `test_rpg_catalog_loader` (4318) |
| **Character Life** (`CharacterLifeModel/Service/Initiative`) | личность/состояние/цели/память/отношения/инициативы | → основа автономных личностей | Сохранить и расширить: идемпотентность событий (этап 1/4), влияние на все решения (этап 6), диалоги/инициативы (этап 7/8) | Средний: `test_character_life_*`, `test_character_persistence` |
| **BattleManager** | тиковый автобаттл по массивам | → основа боевой симуляции | Сохранить ядро; перенос в `domain/combat` (этап 1), позиционный режим за флагом (этап 5), встречи из данных (этап 4) | Высокий: `test_battle_manager`, `test_rpg_combat`, `test_battle_arena`, `balance_sim` |
| **AssetLibrary / ProceduralArt** | единая точка загрузки PNG + fallback | → основа управления ресурсами | Сохранить; контентный резолвер поверх (этап 2), пиксельные ассеты (этап 9); 122 PNG и их тесты не трогать | Высокий при неаккуратности: `test_procedural_assets`, `test_battle_arena` |
| **GameSession / game.gd** | монолитная сессия (3968) + контроллер (1348) | → поэтапная декомпозиция (¬ большой рефакторинг) | `ARCHITECTURE.md` §6 (шаги 1–7); шаги 1–2 на этапе 1, далее по необходимости | Высокий: много тестов; хрупкие проверки исходного текста |
| **SaveManager / SaveMigrations / SaveRepository** | схема v2, backup/rollback | → основа Save System | Сохранить; перенос в `infrastructure` (этап 1), v3 (этап 3) | Средний: `test_save_*`, `test_*_persistence` |
| **Scenes / UI (`main.tscn`, `GameView`, `BattleArena`, форматтеры, тема)** | UI прототипа | → Presentation | Сохранить каркас и адаптивность; мир-сцены рядом; пиксельные рамы/шрифт — этап 9 | Средний: `test_adaptive_ui`, `test_game_flow`, UI-тесты |

---

## 6. Сводная оценка объёмов

| Этап | Приоритет | Оценка (PD, ±25%) | Внешние зависимости |
|---:|---|---:|---|
| 0. Архитектурная подготовка | P0 | выполнено (1–2) | — |
| 1. Декомпозиция и фундамент | P0 | 6–10 | — |
| 2. Мир и исследование | P0 | 20–28 | — |
| 3. Сохранения | P0 | 4–6 | — |
| 4. Связка исследования и боя | P0 | 5–8 | — |
| 5. Позиционный бой | P0 | 10–15 | — |
| 6. Автономный ИИ | P0 | 10–15 | — |
| 7a. Лагерь-минимум среза (пространство лагеря/NPC/реплики/день) | P0 | 4–6 | — |
| 7b. Полная пространственная гильдия (просьбы/инициативы/события) | P1 | 5–8 | — |
| 8. Narrative (ядро + минимальный объём среза) | P0/P1 | 12–18 | решение по миру (§8) |
| 9. Визуальное развитие | P3 | 12–20 | арт/звук/шрифт (внешняя зависимость) |
| 10. Масштабирование (пилотный объём) | P2 | 12–20 | арт/звук для новых сущностей |
| **Всего (этапы 0–10, пилотные объёмы, без внешнего арт-контента)** | | **~96–148 PD (с 7a) / ~101–156 PD (с полной 7b)** | |
| в т. ч. вертикальный срез (этапы 1–8, включая 7a, технический пиксельный каркас, тесты) | P0 | **~71–106 PD** | |

Оценки экспертные (±25%), не обязательства; уточняются по факту этапов. Производство финального арта/звука (этап 9) в оценку не входит.

---

## 7. Последовательность ближайших шагов

1. **Этап 0:** документы, решения, план (выполнено; PR стеком поверх PR #53; не сливается).
2. **Этап 1:** `ContentRegistry` + адаптеры, `EventBus`, `ScreenStack`/`WorldHost`, `SaveApplier`, детерминизм (`battle_seed`/`world_seed`) — выполнено (PR #55 / ITDS-59).
3. **Этап H1 (выполнен, PR #56 открыт, не слит):** авторские герои — эталонный комплект Магнуса, стандарт authored-hero, стартовый пул, загрузчик/валидатор, runtime/витрина; `docs/AUTHORED_HEROES.md`. **Этап H2 (выполнен, PR открыт, не слит):** Магнус по концепт-пакету владельца (гифф-паладин 5★, `docs/art/magnus/`, новый `hero.json` + identity/спрайты/диалоги/аудио, расширение схемы `stars/element/roles` и гибкий `full_art`, витрина fit-with-aspect) — `docs/AUTHORED_HEROES.md` §12. Остальные 9 героев концепт-листа 10 героев — после утверждения стандарта владельцем; призыв/дубликаты — после решения владельца по предложению.
4. **Этап 2 (выполнен: 2A PR #58, 2B PR #59):** мир/исследование (лагерь + этаж 1), ведущий герой (со спрайтами/анимациями по стандарту H1), контент `content/` (существа/этажи/окружения; авторские герои — по стандарту H1, legacy-герои не обязательны к переносу), технический пиксельный каркас, touch; расширение валидатора контента.
5. **Этап 3 (выполнен; ветка `feature/v2-stage3-saves-v3`):** сохранение v3 + миграция `2→3` (`docs/SAVE_SYSTEM_V3.md`); `roster`/`hero_sparks` не добавлены — ожидают утверждения владельцем.
6. **Этап 4 (выполнен; ветка `feature/v2-stage4-encounter-combat`):** связка исследования и боя — встреча → бой существ контента → возврат с последствиями (`docs/ENCOUNTER_COMBAT_LINK.md`; 74 набора / 24 446 passed).
7. **Этап 7a — пространственное лобби/гильдия «Приют Подножия» (вид сверху) — выполнен в этапе 51** по прямому запросу владельца (ветка `feature/v2-stage7a-spatial-hub`): 4 комнаты, все 10 точек хаба, актёры по расписанию, взаимодействия через существующие механики, сохранение v3, старая диорама `HubLobby` — fallback; `docs/SPATIAL_HUB.md`. **Следующий — этап 5** (позиционный бой), затем 7b (глубина гильдии/инициативы/Character Life), **этап 6** (автономный ИИ и 5 приказов); интеграция authored-анимаций в арену/мир — здесь/этап 9.
8. **Этап 8-ядро** (зависит от 2, 3, 4; может идти параллельно 5–6): пролог/диалоги/флаги/зацепка; `dialogue/*.json` авторских героев подключаются Narrative-плеером; **этап 7b** (P1, полная пространственная гильдия) — после 6 и 4.
9. **Приёмка вертикального среза** по 16 критериям (§4.2) → затем **этап 9** (P3, финальный арт/звук/остальные authored-комплекты по стандарту H1) и **этап 10** (P2).

Вопросы владельцу (§8) не блокируют этапы 1–7; решение по миру нужно до наполнения Narrative (этап 8-ядро), по арту/звуку — до этапа 9.

---

## 8. Вопросы владельцу (только не решённые директивой) и рекомендации

Директива закрыла: формат ведущего героя (один из команды со сменой), 5 приказов, приоритет функционального среза на плейсхолдерах, направление по legacy-подсистемам (§15), оригинальность имён/текстов, объём и содержание вертикального среза (§13), приоритеты P0–P3 (§20). Открытыми остаются:

**Допущения, не требующие решения владельца (зафиксированы для этапов 1–8):** тексты контента и UI — на русском до этапа 10 (локализация/ключи — TD-66, вынос ключей аддитивен и не ломает контент); числовые бюджеты §4.5 — ориентиры, уточняются замерами; имена файлов/загрузчиков и формат индексов Content System уточняются на этапе 1 по фактической архитектуре; язык программирования/движок не меняются (Godot 4.x/GDScript).



1. **Название и канон оригинального мира** (нужно до контента Narrative, этап 8-ядро; до решения — кодовое имя `tower_draft`, лагерь «Приют Подножия» и «Врата» уже заданы директивой).
   *Рекомендация:* утвердить вариант **«Башня-Черновик»** из аудита (Башня — место, куда оседает отвергнутое/незавершённое; этажи повторяют места и людей; гильдии — «хранители имён»; тайна раскрывается слоями: аномалии этажей → реестр имён → личная память героя → соперничающие Смотрители → «Первый Приют») — тёплая приключенческая подача, собственная терминология; альтернатива «Башня-Меняла» мрачнее. Либо дать собственное название/канон — тогда контент этапа 8 будет наполнен по нему.
2. **Подзаголовок игры:** README сейчас «INFINITE TOWER: Summoner's Path» (наследие прототипа с призывом). *Рекомендация:* убрать подзаголовок или заменить на оригинальный к этапу 9–10; в документации V2 использовать «INFINITE TOWER».
3. **Источник и объём финального арта/звука (этап 9, P3):** собственный арт/заказ/бесплатные лицензированные ассеты с атрибуцией. *Рекомендация:* до готовности — пиксельные плейсхолдеры; использовать только собственные или лицензированные (OFL/CC0/CC-BY с атрибуцией) ассеты; платные сервисы и чужие ассеты без лицензии не подключать.
4. **Постоянная смерть героев** — по-прежнему запрещена без отдельного решения владельца (не открытый вопрос; подтверждение: поражение = последствия, герой не теряется). Если владелец захочет ввести смерть — потребуется отдельное решение и новый дизайн.
5. **Авторские герои (этап H1):** решения владельца по хранению/старту/уникальности/дубликатам зафиксированы в `docs/DECISIONS.md` и `docs/AUTHORED_HEROES.md`. Открытыми остаются: утверждение стандарта Магнуса и запуск остальных 9 героев; название/модель ресурса развития за дубликат и судьба золота за дубликат; судьба процедурных героев `train_resident_class` и legacy-шаблонов призыва; приоритет интеграции authored-анимаций в бой; приемлемость синтезированных вокальных заглушек (`docs/AUTHORED_HEROES.md` §10).

---

## 9. Связь с ITDS и правила ветвления

- **Ветвление:** каждый этап — новая feature-ветка от ветки предыдущего этапа (стек) и отдельный PR с базой = ветка предыдущего этапа; `main` не трогается без разрешения владельца. Этап 0: игра — `docs/concept-v2-stage0-architecture` от `docs/concept-alignment-audit` (PR с base `docs/concept-alignment-audit`, PR #53 не тронут); ITDS — `feature/itds-58-stage0-architecture` от `feature/itds-57-concept-v2-audit` (PR с base `feature/itds-57-concept-v2-audit`, PR #11 не тронут). Этап 1: игра — `feature/v2-stage1-foundation` (PR #55), ITDS — `feature/itds-59-stage1-foundation` (PR #13). Этап H1: игра — `feature/authored-heroes-magnus` от `feature/v2-stage1-foundation` (PR с base `feature/v2-stage1-foundation`, PR #53/#54/#55 не тронуты); ITDS — `feature/itds-60-authored-heroes-magnus` от `feature/itds-59-stage1-foundation` (PR с base `feature/itds-59-stage1-foundation`, PR #11/#12/#13 не тронуты). Этап 2 — от ветки H1 (или этапа 1, если H1 ещё не слит в стек).
- **ITDS (`D:\AI\Infinite-Tower-DevSystem`):** `state/BACKLOG.md` — задачи этапов 0–10 с ID, зависимостями, критериями; `state/PLAN.md` — последовательность; `state/DECISIONS.md` — решения директивы; `knowledge/GAME_VISION.md` — видение V2; `knowledge/REPOSITORY_MAP.md` — состояние; `knowledge/CONTENT_SYSTEM.md` — сводка Content System.
- **Определение готовности этапа (DoD):** код + тесты + фактические прогоны (включая регрессию 51 набора и новые наборы) + независимый read-only аудит существенного diff (findings исправлены) + обновлённые документы (`CONCEPT_V2`/`TECHNICAL_SPEC` — при изменении требований, `ARCHITECTURE`/`CONTENT_ARCHITECTURE` — при изменении контрактов, `ROADMAP_V2` — статус, `TECHNICAL_DEBT` — открытые/закрытые, `DEVELOPMENT_LOG` — запись этапа, `README` — при изменении «сейчас») + commit/PR + запись в ITDS (`BACKLOG`, `DEVELOPMENT_LOG`, `PLAN`, `REPOSITORY_MAP`).

---

# План этапов V2.1 (N1–N7)

**Статус:** утверждён владельцем 2027-01-01 (этап 54) в редакции концепции V2.1; имеет приоритет над планом этапов 0–10 выше (который сохранён как историческая редакция V2.0). Решения — `docs/CONCEPT_V2.md` §0, `docs/DECISIONS.md` («Редакция концепции V2.1 (этап 54, 2027-01-01)»). Архитектура N1 — `docs/ARCHITECTURE.md`, `docs/AUTONOMOUS_EXPEDITION.md`.

## 1. Что уже сделано (факты до N1)

| Прежний этап | Факт | Статус |
|---|---|---|
| Этап 0 (директива V2) | Архитектурная подготовка: документы `docs/*`, аудит, план | Выполнен |
| Этап 1 (этап 44, PR #55) | `ContentRegistry`, `EventBus`/`ScreenStack`/`WorldHost`, `SaveApplier`, `SeedPolicy` | Выполнен |
| Этап H1 (этап 45, PR #56) | Авторские герои: эталон Магнуса, стандарт authored-hero, стартовый пул | Выполнен |
| Этап H2 (этап 46, PR #57) | Магнус по концепт-пакету владельца | Выполнен |
| Этап 2A (этап 47, PR #58) | Мир и исследование: `camp_foothold`, пиксельный каркас, `WorldHost`/`WorldScreen` | Выполнен |
| Этап 2B (этап 48) | `floor_001` «Забытые руины», `content/creatures`, встречи-данные | Выполнен |
| Этап 3 (этап 49, PR #60) | Сохранения v3 (`schema_version=3`), миграция `2→3`, персистентность мира | Выполнен |
| Этап 4 (этап 50) | Связка исследования и боя: `EncounterRequest`/`EncounterResult`, `BattleOutcomeApplier`, возврат в мир | Выполнен |
| Этап 7a (этап 51, PR #62) | Пространственный хаб «Приют Подножия» (4 комнаты, 10 точек, актёры по расписанию) | Выполнен |
| Hotfix этапа 52 (PR #63, ITDS PR #21) | Старт в лобби, архив pre-V2 сохранений, визуал Магнуса в UI/бою/хабе, ввод лобби | Выполнен |

## 2. Этапы N1–N7

| Этап | Содержание | Результат / критерии приёмки | Статус / зависимости |
|---|---|---|---|
| **N1** | Автономная экспедиция: ИИ героев в мире и режим наблюдателя | ИИ сам исследует, взаимодействует и вступает в бой; HUD наблюдателя; пауза, ×2/×4, приоритеты, отзыв; ручной ввод только debug/legacy; E2E `floor_001` отрядом ИИ | **Выполнен** (этап 54, 2027-01-01): ветка `feature/v2-autonomous-expedition`, игра PR #64 (открыт, не слит); тесты 82 набора / 25 630 passed / 0 failed (новые 93/118/91/79); аудит Critical/High/Medium исправлены; зависит от 2A/2B/3/4 (выполнены) |
| **N2** | UX-каркас: пространственный хаб как главный экран, хаб-меню, отряд 4, Магнус везде, старые сейвы | Разделы «Герой», «Приключение», «Гильдия», «Призыв», Party Settings (4 слота + коллекция), карточка героя, настройки; Магнус во всех экранах; старые сейвы не теряются | Частично закрыт hotfix этапа 52 (старт в лобби, Магнус в UI/бою/хабе, pre-V2 архив); остальное — после/параллельно N1 |
| **N3** | Призыв/«Печати Зова»/обучение/туториал/забеги/карта | Один общий пул за «Печати Зова» (бойцы/рабочие/без профессии, авторские личности, дубликаты → ресурс развития, «без профессии» обучаемы); старт: 1 случайный герой → обучающий этаж → хаб и призыв → `floor_001`; этажи-забеги (сброс комнат/сундуков/встреч/механизмов; сохраняются этажи/звёзды/флаги/лор/кодекс); карта со звёздами; детерминированный автоотчёт пройденных этажей | Зависит от N1/N2; схема v3 сейчас не меняется (проектируемые поля — `SAVE_SYSTEM_V3.md`) |
| **N4** | Боевая глубина: позиционная модель и 5 приказов | **N4a выполнен (этап 58, 2027-01-02):** 5 ситуационных приказов (приоритетная цель, защищать союзника, удерживать позицию, отступить/перегруппироваться, свободная тактика) как модификаторы решений, редкий объяснимый отказ (≤1/героя/бой, HP<20% — исполняется), `intent_decided`/`order_issued`/`order_refused`, панель приказов 48 dp (wide/compact), `order_summary` в `EncounterResult`, `docs/BATTLE_ORDERS.md`; ветка `feature/v2-battle-orders`, PR открыт, не слит. **N4b (перенос):** позиционная модель (ряды/слоты/дистанции/перемещение), враги по `tactical_preferences`/угрозе, позиционные приказы (TD-75/TD-88) | Зависит от N1/N3; ранее TD-55/TD-56; N4a — этап 58, N4b — далее |
| **N5** | Жизнь гильдии и Character Life | Не-бойцы как живые личности в хабе (производство еды/экипировки/лечения/материалов, события, отношения); полная жизнь гильдии, инициативы/просьбы, последствия | Зависит от N3; ранее 7b/TD-59 |
| **N6** | Сюжет и мир | Narrative-система, диалоги, выборы, флаги, главы, личные истории, кодекс, загадка Башни; оригинальный мир | Зависит от N2–N5; ранее этап 8 |
| **N7** | Контент, визуал, релиз | Этажи/герои/существа/предметы, финальный оригинальный арт/звук/шрифт, UI-полировка, производительность, Windows/Android релиз | Зависит от N1–N6; ранее этапы 9–10 |

## 3. Критерии приёмки N1 (автономная экспедиция и наблюдатель)

**Обязательные (проверяемые) критерии:**

1. **Автономия в мире:** отряд (лидер + спутники в ростере) проходит экспедицию без прямого ввода игрока: ИИ сам строит путь по комнате, переходит между комнатами/локациями, взаимодействует с объектами/NPC/механизмами, запускает встречи и бой, отступает/отзывается по приоритету или команде. Ручное движение/атака игроком отсутствуют в обычном режиме.
2. **Навигация:** чистый домен `scripts/domain/exploration/expedition_navigation.gd`: сетка 8 px над комнатой, коллайдер 12×10, детерминированный BFS (4 направления) с фиксированным порядком соседей и tie-break по индексу клетки (A* в N1 не реализован), waypoint-движение; путь воспроизводим и не зависит от RNG.
3. **Решение ИИ:** `scripts/domain/exploration/expedition_director.gd` (`ExpeditionDirector`/ExplorationAI): приоритеты `explore_all` (по умолчанию), `seek_treasure`, `reach_goal`, `retreat`, `avoid_combat`; личность/ценности/состояние из Character Life; оценка кандидатов с `score`/`scores` (карта кандидатов `{key: score}`)/`score_factors` (вклады компонентов)/`reason`/`explanation`; детерминизм без RNG и tie-break по id; фиксированный шаг 1/60; события `intent_decided`, `order_refused`, `expedition_status_changed`; лимит тактов, защита от петель и повторного взаимодействия с использованными объектами.
4. **Наблюдатель:** `scripts/presentation/ui/expedition_hud.gd` показывает статус и решение ИИ, приоритет, скорость ×1/×2/×4, паузу, отзыв; кнопки 48 px (touch-friendly); клавиши `Space`/`P` — пауза, `F` — скорость, `G` — приоритет, `R` — отозвать, `Esc` — назад/выйти из мира (через `InputAdapter`); ручной ввод в наблюдателе недоступен.
5. **Интеграция:** `WorldScreen` поддерживает режимы `observer` (по умолчанию) и `manual` (debug/legacy, флаг `force_manual_world`/`set_control_mode`); `game.gd` передаёт `control_mode`; камера следует за лидером; диалог останавливает тики экспедиции (автозакрытие ~0.9 с в `observer` / `close_dialogue()`, HUD скрыт), бой/панель — через `set_world_paused(true)` (HUD скрыт, после продолжения виден); пространственный хаб `camp_foothold` в N1 остаётся в ручном режиме навигации до UX-каркаса N2 (временное ограничение); `PlayerController`/джойстик — только debug/legacy.
6. **E2E `floor_001` отрядом ИИ:** автоматизированный сценарий проходит этаж 1 «Забытые руины» отрядом под управлением ИИ (исследование, взаимодействия, встреча/бой через существующую связку, получение наград/переход) без прямого ввода; повтор с теми же исходными данными даёт тот же результат (детерминизм).
7. **Совместимость и качество:** сохранения v3 не ломаются; существующие проверки регрессии зелёные; новые наборы `tests/test_expedition_navigation.gd`, `tests/test_expedition_ai.gd`, `tests/test_expedition_observer.gd`, `tests/test_autonomous_floor_001_flow.gd` (фактические числа — `docs/DEVELOPMENT_LOG.md`); ручной/legacy-режим по-прежнему доступен для отладки и старых сценариев.
8. **Документация:** `docs/AUTONOMOUS_EXPEDITION.md`, обновления `CONCEPT_V2`, `DECISIONS`, `ROADMAP_V2`, `ARCHITECTURE`, `TECHNICAL_SPEC`, `TECHNICAL_DEBT`, `README`.

**Вне N1 (переносы):** отображение спутников в мире/строй — TD-71 (N2/N5); хаб `camp_foothold` в автономном режиме — N2 (TD-72); автоотчёт и забеги — N3 (TD-73); призыв/Печати Зова/обучение — N3 (TD-74); боевая глубина/позиции/5 приказов — N4 (TD-75); расширенное влияние Character Life в экспедиции — N5 (TD-76).

## 4. Приоритеты и правила

- Порядок работ: **N1 → N2 → N3 → N4 → N5 → N6 → N7**; N2 частично выполнен hotfix этапа 52; допустимо параллельное выполнение независимых частей N2/N3 после стабилизации контрактов N1, без конфликтов в одних файлах.
- Каждый этап — отдельная feature-ветка и PR (в `main` не сливать без разрешения владельца), с тестами, фактическими прогонами, независимым read-only аудитом существенного diff и обновлением документации.
- Качество: offline-first; детерминизм решений; объяснимость (`reason`/`explanation`/`scores`/`score_factors`); отсутствие обязательного LLM/облака; оригинальные ассеты; постоянная смерть героев запрещена без решения владельца.
- Детализация N1 по слоям, формуле скоринга, приоритетам/отказам, HUD, тест-плану и ограничениям — `docs/AUTONOMOUS_EXPEDITION.md`.

## N2 выполнен (этап 55): UX-каркас V2.1

- Автономный хаб `camp_foothold` (observer/жизнь гильдии, маркеры точек, Врата → `floor_001`), UX-каркас `HubShell` (верхняя панель, нижняя навигация «Герой/Приключение/Гильдия/Призыв/Меню», экраны, «Назад»/Esc, «Меню» = legacy-пульт с возвратом в хаб), Party Settings на 4 героя (лимит 4, резерв 21, перенос 5-го героя старых сейвов в резерв без потерь), карта приключений (`floor_001` → автономная экспедиция N1 observer; звёзды — заглушка 0★; `floor_002+` — «Скоро»), «Призыв» — навигационный каркас к прежнему призыву (N3-валюта не вводилась). Детали — `docs/UX_HUB_MENUS.md`, числа тестов — `docs/DEVELOPMENT_LOG.md` (этап 55).
- **N3 (следующий):** «Печати Зова»/кристаллы, общий призыв (бойцы/рабочие/без профессии), дубликаты → ресурс развития, обучение, туториал/старт с обучающего этажа, забеги этажей, звёзды этажей и карта со звёздами, автоотчёт по пройденным этажам (TD-73/TD-74).

## N3a выполнен (этап 56): Печати Зова, единый призыв, искры, авторские не-бойцы, обучение, туториал

- Печати Зова (`zov_seals`, data/zov_economy.json: курс 100 золота → 10 Печатей, туториал 150, первое прохождение этажа 1 +50), обмен золота (атомарный), сохранение v3 (`zov`, `tutorial_done`, аддитивно, схема остаётся v3), строгая валидация/дефолты старых сейвов.
- Единый общий призыв (`UnifiedSummonService`, `GameSession.summon_unified`): один баннер `banner_zov_call` за Печати (100/900 ×10), 3 категории (боец 50 / рабочий 30 / без профессии 20), data-driven редкости/pity (20/80), общий детерминированный seed от world_seed/счётчика/дня, шансы в UI, история (20), legacy-призыв за золото сохранён.
- Дубликаты → искры развития (`character_sparks`, `SparkService`, zov.sparks); уникальность персонажей; вложение искр бойца → XP через RpgProgressionService (5 искр → +60 XP, экран «Герой»); для не-бойцов искры копятся (трата — N5).
- Авторские не-бойцы: kind `citizens` (content/citizens, 6 персонажей: 3 рабочих — повар/кузнец/травник, 3 без профессии с боевым талантом; оригинальные портреты 48×48 `tools/build_citizen_assets.gd`), `content_version 0.6.0`; рабочие → residents/назначение/выработка/день гильдии/хаб; «без профессии» → `train_resident_profession` (становится рабочим) и `train_resident_class` (становится бойцом с личностью/памятью/портретом; H1-запрет на авторских не-бойцов не распространяется); UI «Гильдия» — жители/обучение.
- Туториальный этаж `content/floors/tutorial_floor` (1 комната, 2 объекта-цели, без боёв; floors=3) и новый старт: fresh/новый V2 → стартовый герой (magnus) → туториал в observer → `complete_tutorial()` (+150 Печатей, `tutorial_done=true`, снятие сольной блокировки) → хаб; до обучения «Призыв» и этаж 1 закрыты (гейты с сообщениями, «Обучение» на карте доступно всегда); старые сейвы считаются прошедшими обучение (tutorial_done=true по умолчанию).
- UI: верхняя панель «Печати Зова: N», экран «Призыв» (цены, ×1/×10, обмен, шансы/pity, карточки результата, история, legacy-кнопка), «Гильдия» (жители/обучение/назначение/мастер), «Герой» (искры/вложение), карта (узел «Обучение», гейт этажа 1), wide 1280×720 и compact 800×450.
- Тесты: новые `test_zov_currency`, `test_unified_summon`, `test_hero_sparks`, `test_authored_citizens`, `test_tutorial_floor`; осознанные правки существующих тестов перечислены в docs/DEVELOPMENT_LOG.md (этап 56).
- Документация: `docs/SUMMON_TUTORIAL.md`; обновлены ROADMAP_V2, CONCEPT_V2/DECISIONS, CONTENT_ARCHITECTURE, AUTHORED_HEROES, SAVE_SYSTEM_V3, ARCHITECTURE, TECHNICAL_SPEC, TECHNICAL_DEBT, DEVELOPMENT_LOG, README.

### N3b выполнен (этап 57): забеги/звёзды, первое прохождение, повтор и быстрый автоотчёт

- Модель забегов: `floor_progress` (мета: `first_clear`, `clears`, `best_stars`, `runs`, `unique_items`, `last_run`; `run_counter`; `last_report`) + маркер активного забега в `exploration` (`run_floor_id`/`run_id`/`run_baseline`), Save v3 аддитивно (без v4) со строгой валидацией и миграцией старых сейвов по флагам (`floor_001_completed`/`floor_cleared`/`guardian_defeated` → `first_clear=true`, `best_stars>=1`).
- Новый заход (карта/Врата): активный забег → «Продолжить»; завершённый/прерванный/новый → сброс состояния этажа (комнаты/объекты/встречи/триггеры/флаги этажа/`reward_claims`/позиция — вход этажа), мета/герои/жители/Печати/искры/туториал/сюжет/коллекция предметов сохраняются. Отзыв отряда прерывает забег без наград; новый старт не блокируется; перезапуск приложения посреди забега продолжает его.
- Звёзды 0..3 (детерминированно из состояния забега): 1★ — завершение (печать/флаг `floor_clear`), +1★ — все сундуки (объекты `type=chest`, 4/4 у floor_001), +1★ — тайник (secret-флаг/комната `kind=secret`); критерии суммируются (`1 + all_chests + secret_found`; 4/4 сундуков floor_001 включают тайник ⇒ 3★, 2★ — завершение + тайник без всех сундуков); `best_stars = max`, фиксация в момент завершения (`FloorRunRules`).
- Награды: первое прохождение — `reward_floor_clear` (25 золота, 50 Печатей, флаг) один раз; повтор — 15 Печатей (`seals.floor_repeat_reward`) + 25 золота (`floor_runs.repeat_gold`), уникальные предметы (`book`/`equipment`) один раз на этаж (`unique_items`), на повторе/повторной попытке конвертируются в 50 золота (`floor_runs.unique_item_repeat_gold`), без эксплойтов; идемпотентность на забег.
- Автоотчёт «Быстрый отчёт» (только `first_clear=true` и без активного забега): headless-повторный забег через `FloorRunAutoReport` — сброс → `ExplorationService`+`ExpeditionDirector` → бои `EncounterBuilder`+`BattleManager`+`BattleOutcomeApplier` → награды `apply_world_reward` → финализация/звёзды/мета/отчёт; детерминизм от `world_seed` (seed забега + существующие seed встреч), поражение/блокировка — прерывание без наград за прохождение и без постоянной потери героев; отчёт сохраняется в `floor_progress.last_report`.
- UI: карта «Приключение» — реальные звёзды/бейджи/кнопки по состоянию («Отправить отряд»/«Продолжить на этаже»/«Отправить отряд (повторный забег)»/«Быстрый отчёт»), панель «Итог забега» (`WorldScreen.RunReportPanel`, «В хаб» → лагерь + карта), оверлей отчёта в `HubShell` (прокрутка, wide/compact, ≥48 dp), «Обучение» без сброса, `floor_002` «Скоро» + unlocked-механика (`is_floor_progress_unlocked`: открыт после `first_clear` этажа 1, контента нет).
- Тесты: новые `test_floor_runs.gd`, `test_auto_report.gd`; осознанные правки `test_adventure_map.gd`, `test_floor_001_flow.gd`, `test_save_v3_migration.gd`; полный прогон и GUI — `docs/DEVELOPMENT_LOG.md` (этап 57). Детали — `docs/FLOOR_RUNS.md`.
- **Дальше:** N4 — боевая глубина (позиционная модель + 5 ситуационных приказов, `TD-75`), либо N5 — жизнь гильдии/Character Life (`TD-76`, трата искр не-бойцов `TD-78`); награды заданий в Печатях Зова и полные паки бойцов остаются в бэклоге N4–N7.
- **Остатки N3b:** мгновенный фарм повторов через автоотчёт — кандидат на баланс/кулдаун (TD-84); живой отчёт не считает шаги/поражения (TD-82); контент `floor_002` (TD-85).
@@DECISIONS
## Этап 56 / N3a (2027-01-02) — Печати Зова, единый призыв, искры, не-бойцы, туториал

- **Печати Зова** — отдельная валюта `zov_seals`, не продаётся за реальные деньги; курс обмена золота 100 → 10 Печатей (data/zov_economy.json), обратного обмена нет; награда обучения 150 (ровно один призыв ×1), первое прохождение этажа 1 +50 (запись `seals` в награде этажа).
- **Единый призыв**: один баннер, 100/900 за ×1/×10, категории 50/30/20, редкости 50/35/12/3, pity 20/80 (SR+/SSR всегда боец — у не-бойцов нет SR/SSR). Бойцы: `magnus` + временный legacy-пул 24 фиксированных шаблонов (data/heroes.json + data/gacha_heroes.json) — не процедурная генерация; не-бойцы: `content/citizens`. Старый призыв за золото сохранён.
- **Дубликаты**: персонажи уникальны; повторный выпад даёт искры по редкости (5/10/20/40), не создаёт второй экземпляр; для бойцов искры вкладываются в XP (5 → 60 XP); не-бойцы копят (трата — N5). При полном ростере/жителях новый персонаж — безопасный атомарный отказ (`roster_full`/`residents_full`).
- **Авторские не-бойцы** — новый контентный вид `citizens` (не дублирует загрузчики: отдельные `CitizenContentLoader`/`CitizenContentAdapter`). Житель «без профессии» хранится в `residents` с пустым `profession_id` + обязательным `authored_citizen` (строгая валидация); обучается профессии (`train_resident_profession`, профессия должна совпадать по редкости) или классу (`train_resident_class`, становится бойцом с `content_source: authored_citizen`, личностью/памятью/портретом). H1-запрет `authored_roster_only` для обычных жителей сохранён.
- **Туториал**: `tutorial_floor` + новый старт (observer, ИИ проходит сам) → `complete_tutorial()`: +150 Печатей, `tutorial_done=true`, `solo_start=false`; до этого Призыв (API/UI) и запуск этажа 1 закрыты; старые сейвы не блокируются (`tutorial_done` по умолчанию true при загрузке/миграции). Схема сейва остаётся v3 (аддитивные `zov`, `tutorial_done`).
- **Риски/переносы**: N3b — забеги/звёзды/автоотчёт/награды заданий; legacy-пул бойцов до полных паков; трата искр не-бойцов — N5.
@@CONTENT_ARCHITECTURE
## §6.x Вид `citizens` (этап N3a)

- `content/citizens/index.json` (`kind: "citizens"`) → `content/citizens/<id>/citizen.json` + `portrait.png` 48×48. Загрузчик/валидатор: `scripts/infrastructure/content/citizen_content_loader.gd` + `citizen_content_adapter.gd` (`set_kind_validator("citizens", …)`), регистрируются в `GameSession._init` и `tools/validate_content.gd` (аналогично `creatures`). `content/manifest.json`: `content_version 0.6.0`, kinds + `citizens`, pack `authored_citizens`, credits (`content/citizens`, `tools/build_citizen_assets.gd`).
- Схема: `id, name, title, rarity (N|R), profession_id ("" или профессия из data/professions.json, редкость совпадает), class_id ("" или класс из professions.talent.class_ids; обязателен при пустой профессии), biography, quote, personality{traits(9), values(7), bio, strengths, weaknesses, preferences}, appearance{hair, eyes, build, feature, height_cm}, portrait`.
- Портреты — оригинальные процедурные PNG (`tools/build_citizen_assets.gd`, `--check` — 6 файлов).
- Legacy-вид `zov_economy`: `data/zov_economy.json` (`ZovEconomyLoader`, `LegacyContentAdapter` kind `zov_economy`) — Печати Зова/искры/единый призыв/туториал.
- Награды этажей: запись `{"seals": N}` (0..1000000) в `entries[]` награды (`FloorContentLoader._load_reward`, `GameSession.apply_world_reward`), пример — `floor_001/rewards/reward_floor_clear.json` (`seals: 50`).
- Локация `tutorial_floor`: `content/floors/tutorial_floor/` (kind/type `tower_floor`, 1 комната, 2 объекта-цели, выход в camp_foothold, окружение `env_tower_floor_001`, сцена `scenes/world/tutorial_floor.tscn`); `content/floors/index.json` — floors=3.
@@AUTHORED_HEROES
## §13 Этап N3a: авторские не-бойцы и временный пул бойцов

- Авторские не-бойцы — отдельный вид `citizens` (см. `docs/SUMMON_TUTORIAL.md` §4, `docs/CONTENT_ARCHITECTURE.md`): 6 персонажей (3 рабочих профессий, 3 без профессии с боевым талантом), оригинальные портреты `tools/build_citizen_assets.gd`. В основном призыве (`UnifiedSummonService`) не-бойцы выдаются в `residents` как `civ_<citizen_id>` с `authored_citizen`; «без профессии» обучаются профессии или классу (H1-запрет `authored_roster_only` на них не распространяется: это авторские персонажи, а не процедурные герои).
- Бойцы единого призыва: `magnus` (`content/heroes`) + **временный legacy-пул** из 24 фиксированных именованных шаблонов (`data/heroes.json` h001–h005, `data/gacha_heroes.json` g101–g119; `data/zov_economy.json → summon.fighter_include_legacy_templates = true`). Процедурная генерация в основном пуле призыва не используется; после появления полных авторских паков бойцов (9 паков по концепту) legacy-пул заменяется.
- Дубликаты в едином призыве: искры развития персонажа (`character_sparks`), подробности — `docs/SUMMON_TUTORIAL.md` §3.
@@SAVE_SYSTEM_V3
## 17. Этап N3a: аддитивные поля v3 `zov` и `tutorial_done` (схема остаётся v3)

- Корневые поля: `zov = {seals: int 0..2^31-1, sparks: {character_id: int 0..1000000}, summon: {total_pulls, pulls_since_sr_plus, pulls_since_ssr}}`, `tutorial_done: bool`. Добавлены в `SAVE_ROOT_FIELDS`; строгая проверка (`SaveManager._validate_zov`, `tutorial_done` только bool; неизвестные поля/ключа/ид/значения за пределами — `LOAD_INVALID_STRUCTURE`), лимиты: ≤512 ключей искр, id `[a-z0-9_]{1,64}`.
- Отсутствие полей (старые v2/v3-сейвы): `zov` — дефолт (`SaveMigrations.default_zov_state()`), `tutorial_done = true` (чтобы не блокировать уже идущую игру обучением). Миграция `2→3` добавляет `zov` и `tutorial_done = true`; v3-миграция остаётся identity. Новые игры пишут `tutorial_done = false` (до завершения обучения).
- `SaveApplier.build_snapshot`/`apply_loaded` прокидывают `zov`/`tutorial_done`; `GameSession.save_progress`/`load_or_create` — `zov_state`/`tutorial_done`.
- Жители: необязательное поле `authored_citizen` (slug) в `residents[i]`; пустой `profession_id` допустим только с ним (авторский не-боец «без профессии»). Схема v3 не меняется (аддитивные поля жителя).
@@ARCHITECTURE
## §3.x Этап N3a: экономика призыва, не-бойцы, туториал

- Домен: `scripts/domain/summon/unified_summon_service.gd` (единый призыв, RNG explicit seed, odds_view), `scripts/domain/summon/spark_service.gd` (искры), `civilian_service.gd` (`authored_citizen`, пустой `profession_id`).
- Инфраструктура: legacy-вид `zov_economy` (`data/zov_economy.json`), вид `citizens` (`CitizenContentAdapter` + `CitizenContentLoader`), награды `seals` в `FloorContentLoader`, `SaveManager._validate_zov`, миграции `SaveMigrations` (zov/tutorial_done), `SaveApplier`.
- Приложение: `GameSession` — `zov_seals`, `character_sparks`, `zov_summon_state`, `tutorial_done`; `exchange_gold_for_seals`, `summon_unified`, `get_unified_summon_view`, `complete_tutorial`, `get_tutorial_view`, `get_floor_access`, `invest_character_sparks`, `train_resident_profession`, расширенный `train_resident_class`; `game.gd` — `start_tutorial_on_new_game`, отложенное завершение обучения по `expedition_status_changed`, гейт запуска этажей, новые обработчики UI.
- Презентация: `HubShell` (реальные Печати в верхней панели, экран «Призыв», жители/обучение в «Гильдии», искры/вложение в «Герое», узел «Обучение» и гейт на карте), `GameView` (сигналы `hub_shell_summons_action_requested`, `hub_shell_hero_spark_requested`), `event_log_formatter` (подписи новых отказов).
- Подробности и ограничения — `docs/SUMMON_TUTORIAL.md`.
@@TECHNICAL_SPEC
## N3a (этап 56)

- Данные: `data/zov_economy.json` (`seals`, `sparks`, `summon`, `tutorial`); `content/citizens` (6, `citizens` kind); `content/floors/tutorial_floor`.
- API GameSession: `exchange_gold_for_seals(units=1) -> {ok, reason, ...}`; `summon_unified(multi=false, seed=0)`; `get_unified_summon_view()`; `complete_tutorial()`; `get_tutorial_view()`; `get_floor_access(floor_id)`; `invest_character_sparks(hero_id)`; `train_resident_profession(citizen_id, profession_id)`; `train_resident_class(citizen_id)` (авторские не-бойцы); `get_zov_seals()`, `get_zov_status()`, `get_character_sparks_view()`, `get_spark_invest_cost()`, `get_spark_invest_xp()`.
- UI-сигналы HubShell: `summons_action_requested(action)` (`pull_single`, `pull_multi`, `exchange_gold`), `hero_spark_requested(hero_id)`; `guild_action_requested` — `guild_train_profession|<cit>|<prof>`, `guild_train_class|<cit>`, `guild_assign|<cit>`, `guild_unassign|<cit>`, `guild_promote|<cit>`.
- Game flag `start_tutorial_on_new_game` (default true; тесты старого старта — false + `tutorial_done = true`).
- Полная спецификация — `docs/SUMMON_TUTORIAL.md`.
@@TECHNICAL_DEBT
## Этап 56 / N3a

- **TD-73/TD-74 (N3, частично закрыты):** Печати Зова, единый призыв (3 категории, дубликаты → искры), обучение авторских не-бойцов, туториальный этаж и гейты — сделаны в N3a. Остаётся N3b: забеги/звёзды (заглушка `☆☆☆ · 0★`), первое прохождение/повторные награды (`seals.floor_repeat_reward = 15` зарезервировано), автоотчёт, награды заданий в Печатах.
- **TD-77 (временный пул бойцов):** единый призыв использует `magnus` + 24 фиксированных legacy-шаблона (`data/heroes.json`, `data/gacha_heroes.json`) до полных авторских паков бойцов; процедурной генерации в общем пуле нет.
- **TD-78 (искры не-бойцов):** копятся/отображаются, трата (развитие профессии/личности) — N5.
- **TD-79 (переполнение ростера/жителей в едином призыве):** новый персонаж при полном ростере/жителях отклоняется (`roster_full`/`residents_full`) без авто-конвертации в искры/золото; возможная доработка — N3b.
- **TD-80 (история призыва):** `unified_summon_history` — in-memory (не сохраняется); сохраняются только счётчики `zov.summon`.
- **TD-81 (legacy-призыв за золото):** `summon_heroes`/`summon_civilians` не переведены на искры (совместимость); старые баннеры сохранены.
- **TD-75/TD-76:** без изменений (N4/N5).
@@DEVELOPMENT_LOG
## Этап 56 / N3a (ITDS-112, 2027-01-02) — Печати Зова, единый призыв, искры, авторские не-бойцы, туториал

- Ветки: игра `feature/v2-summon-tutorial` (PR открыт, base `feature/v2-ux-hub-menus`), ITDS `feature/itds-70-summon-tutorial` (PR открыт, base `feature/itds-69-ux-hub-menus`); в `main` не сливалось.
- Реализовано: `data/zov_economy.json` + `ZovEconomyLoader` (legacy-вид `zov_economy`); `UnifiedSummonService`/`SparkService` (домен); `content/citizens` (6 авторских не-бойцов, kind `citizens`, `CitizenContentAdapter`/`CitizenContentLoader`, портреты `tools/build_citizen_assets.gd --check` = 6); `content/floors/tutorial_floor` (+ `scenes/world/tutorial_floor.tscn`, floors=3); `content/manifest.json` 0.6.0; Save v3 аддитивно (`zov`, `tutorial_done`, `authored_citizen` жителя; `_validate_zov`; миграция 2→3; дефолты старых сейвов); `GameSession` (экономика/обмен/призыв/искры/обучение/туториал/гейты); `game.gd` (старт обучения, отложенное завершение, UI-обработчики, гейт этажей); `HubShell`/`GameView`/`event_log_formatter`; награда `seals` в наградах этажей (`reward_floor_clear` +50).
- Осознанные правки существующих тестов: `test_save_applier` (20 корневых полей снапшота: +`zov`, `tutorial_done`; дефолты); `test_floor_content`/`test_floor_001_content` (floors index + `tutorial_floor`); `test_authored_heroes` (фикстура копирует `citizens`); `test_hub_ui_shell` (`start_tutorial_on_new_game=false` + `tutorial_done=true` в хелпере; текст экрана Призыва); `test_world_persistence` (content_version 0.6.0) и прочие стартовые хелперы (см. итог прогона ниже).
- Новые наборы: `test_zov_currency.gd` (92), `test_unified_summon.gd` (171), `test_hero_sparks.gd` (63), `test_authored_citizens.gd` (178), `test_tutorial_floor.gd` (125).
- Проверки (фактические результаты — см. запись ITDS state/DEVELOPMENT_LOG и финальный отчёт PR): полный прогон всех `tests/test_*.gd`, `--import`, `validate_content -- --check` (content_version=0.6.0, floors=3, citizens=6, errors=0), `build_citizen_assets -- --check` (6), `build_world_assets -- --check`, `build_placeholder_assets -- --check`, `build_hero_assets -- --check`, headless-сцена 4 разрешений, `git diff --check`, GUI Windows (скриншоты `preview_screenshots/n3_*.png`).
- Документация: `docs/SUMMON_TUTORIAL.md`; обновлены ROADMAP_V2, DECISIONS, CONCEPT_V2, CONTENT_ARCHITECTURE, AUTHORED_HEROES, SAVE_SYSTEM_V3, ARCHITECTURE, TECHNICAL_SPEC, TECHNICAL_DEBT, DEVELOPMENT_LOG, README.
@@README
## Этап 56 / N3a: Печати Зова, единый призыв, туториал

- Новая валюта **Печати Зова** (`data/zov_economy.json`): обучение +150, первое прохождение этажа 1 +50, обмен золота 100 → 10 Печатей. Верхняя панель хаба показывает баланс.
- **Единый призыв** (экран «Призыв»): 100 Печатей за ×1, 900 за ×10; один пул трёх категорий — боец / рабочий профессии / персонаж без профессии; шансы и pity (20/80) в UI; дубликаты дают **искры развития** (вкладываются бойцам в «Герое»: 5 искр → +60 XP), без второго экземпляра персонажа. Прежний призыв за золото сохранён (кнопка в меню).
- **Авторские не-бойцы** (`content/citizens`, 6 персонажей): рабочие (повар, кузнец, травник) работают в «Дне гильдии»; «без профессии» в «Гильдии» обучаются профессии или боевому классу (становятся бойцом с сохранением личности/памяти/портрета).
- **Новая игра**: стартовый герой → туториальный этаж `tutorial_floor` (наблюдатель: ИИ проходит сам, вы учитесь паузе/скорости/приоритетам/отзыву) → 150 Печатей и хаб; до обучения «Призыв» и этаж 1 закрыты. Старые сохранения не блокируются.
- Проверки: `tools/validate_content.gd -- --check` (floors=3, citizens=6), `tools/build_citizen_assets.gd -- --check` (6), новые тесты `tests/test_{zov_currency,unified_summon,hero_sparks,authored_citizens,tutorial_floor}.gd`. Подробно — `docs/SUMMON_TUTORIAL.md`.

## Этап 57 / N3b (2027-01-02) — забеги этажей, звёзды, первое/повторное прохождение, быстрый автоотчёт

- Ветки: игра `feature/v2-floor-runs` (PR открыт, base `feature/v2-summon-tutorial`), ITDS `feature/itds-71-floor-runs` (PR открыт, base `feature/itds-70-summon-tutorial`); в `main` не сливалось.
- Реализовано: `scripts/domain/exploration/floor_run_rules.gd` (критерии звёзд, флаги/сундуки/тайник этажа, `stars_text`, unlocked-механика); `scripts/application/floor_run_auto_report.gd` (headless-повторный забег/отчёт); `data/zov_economy.json` → `floor_runs` + `ZovEconomyLoader` (дефолты, валидация); Save v3 аддитивно: `floor_progress`, `exploration.run_floor_id/run_id/run_baseline`, валидация `SaveManager`, снапшот/загрузка `SaveApplier`, `SaveMigrations` (миграция 2→3 добавляет `floor_progress`, нормализует старые сейвы), миграция прогресса по флагам (`GameSession._migrate_legacy_floor_progress`); `GameSession`: `begin_or_resume_floor_run`, `_start_new_floor_run`/`_reset_floor_run_state`/`_apply_floor_entry_point`, `abort_floor_run`, `_finalize_floor_run`, `compute_floor_stars`, `get_floor_run_info`/`get_floor_progress*`/`get_active_floor_run`/`has_active_floor_run`, `is_floor_progress_unlocked`, `set_last_floor_report`/`get_last_floor_report`, повторные награды и конвертация уникальных предметов в `apply_world_reward`; `SeedPolicy.floor_run_seed_for`; `game.gd`: старт/продолжение забега на Вратах/карте, отзыв → прерывание забега, синхронизация перед наградой, панель «Итог забега», «В хаб» → карта, «Быстрый отчёт», карта со звёздами/бейджами/кнопками, unlocked-подпись `floor_002`; `WorldScreen`: `RunReportPanel` + сигнал `run_report_closed`; `HubShell`: кнопки по состоянию/«Быстрый отчёт»/оверлей отчёта + сигналы; `GameView`: проброс сигналов.
- Критерии звёзд (зафиксированы в `docs/FLOOR_RUNS.md` §3): 1★ — завершение (печать/флаг `floor_clear`), 2★ — все сундуки (4/4) или тайник, 3★ — завершение + все сундуки + тайник; `best_stars=max`.
- Награды: first clear — `reward_floor_clear` (25 золота/50 Печатей/флаг) один раз; repeat — 15 Печатей + 25 золота; уникальные предметы (`book`/`equipment`) один раз на этаж, на повторе/повторной попытке → 50 золота; кристаллы/золото сундуков повторяемы; идемпотентность за забег (claims + `last_finalized_run_id`), атомарность при лимитах.
- Тесты: новые `test_floor_runs.gd` (219), `test_auto_report.gd` (80); осознанные правки `test_adventure_map.gd` (реальные звёзды/бейджи/кнопки/отчёт/floor_002; «сохранение на этаже» = активный забег; 59), `test_floor_001_flow.gd` (итог забега/звёзды; повторный вход через Врата = новый повторный забег со сбросом; непересечение панели с HUD на wide/compact; 278), `test_save_v3_migration.gd` (аддитивные дефолты полей забега в exploration; 344), `test_save_applier.gd` (21 корневое поле: +`floor_progress`; 110). Полный прогон — **93 набора — 26 892 passed, 0 failed** (было 91 / 26 536); проверки/аудит — `docs/DEVELOPMENT_LOG.md` (этап 57).
- Документация: `docs/FLOOR_RUNS.md` (новый); обновлены ROADMAP_V2, SAVE_SYSTEM_V3 (§18), CONTENT_ARCHITECTURE (§6.y), UX_HUB_MENUS (§11), SUMMON_TUTORIAL (§10–11), ARCHITECTURE, TECHNICAL_SPEC, TECHNICAL_DEBT (TD-73/TD-74 закрыты, TD-82…TD-85), DECISIONS, DEVELOPMENT_LOG, README.
- Ограничения/переносы: мгновенный фарм повторов автоотчётом — TD-84 (баланс N4/N5); живой отчёт без счётчика шагов/поражений — TD-82; `floor_002` без контента — TD-85; награды заданий в Печатях Зова и полные паки бойцов — бэклог; следующий шаг — N4 (боевая глубина) или N5 (жизнь гильдии/Character Life).

## N4a выполнен (этап 58, 2027-01-02): пять боевых приказов и объяснимые отказы

- Ветки: игра `feature/v2-battle-orders` (от `feature/v2-floor-runs`, открытый PR, base `feature/v2-floor-runs`, не слит); ITDS `feature/itds-72-battle-orders` (от `feature/itds-71-floor-runs`, открытый PR, не слит). PR #53–#67 и ITDS #11–#25 не тронуты; `main` не менялся.
- Домен: `scripts/domain/combat/battle_order_service.gd` (`BattleOrderService`: 5 типов `focus_target`/`protect_ally`/`hold_position`/`retreat_regroup`/`free_tactics`, названия/объяснения, нормализация, `evaluate_order` — детерминированные правила отказов `no_abandon_allies`/`too_reckless`/`distrusts_command`/`distrusts_ally`, HP < 20% → исполняется, ≤1 отказ на героя за бой, fallback без `life`).
- Влияние на бой: `CharacterDecisionService` — компонент `order` в скоринге цели и `reason = order_protect_ally/order_hold_position/order_retreat_regroup`, `focus_target` — жёсткий приоритет цели (включая контроль), пороги лечения/заклинаний/расходников по приказу, защитный self-бафф важнее контроля, запрет `self_damage` при HP ≤ 50%; `free_tactics` — прежнее поведение (регрессия). `BattleManager` — `issue_order`/`issue_focus_order` (legacy-адаптер), события `order_issued`/`order_refused`/`intent_decided`, `order_id`/`order_target_id` в действиях, `guard_bonus +1` для `protect_ally`, `is_retreat_signal`, история/сводка приказов; приказ не сохраняется между боями.
- Контракт: `EncounterResult` — `orders` + `order_summary` (аддитивно). События/форматтер/арена (`ПРИКАЗ`/`ОТКАЗ`), `InputAdapter.CMD_BATTLE_ORDER`.
- UI: панель «ПРИКАЗЫ В БОЮ» в колонке «Управление» (wide и compact-вкладка «Штаб») + компактная полоса в боевой вкладке (compact 800×450); 5 кнопок 48 dp без фокуса, иконки/тултипы, цикл цели/союзника, статус активного приказа/последнего отказа; скрыта вне боя (обычный HUD мира/хаба), на экране результата неактивна.
- Тесты: новый `test_battle_orders.gd` (346); осознанные расширения `test_character_decision_service` (53), `test_battle_manager` (158), `test_rpg_combat` (801), `test_battle_arena` (547), `test_encounter_trigger` (126), `test_vertical_slice_flow` (79), `test_world_ui_flow` (142); полный прогон — `docs/DEVELOPMENT_LOG.md` (этап 58). GUI: `preview_screenshots/n4a_orders_panel.png`, `n4a_order_refused.png`, `n4a_compact.png`.
- Документация: `docs/BATTLE_ORDERS.md` (новый); ARCHITECTURE §3.3–3.4, ENCOUNTER_COMBAT_LINK §12, TECHNICAL_SPEC, TECHNICAL_DEBT (TD-75 частично; TD-88/TD-89), DECISIONS, DEVELOPMENT_LOG, README, CONCEPT_V2.
- **Дальше:** N4b — позиционная модель (ряды/слоты/дистанции/перемещение) и вражеский ИИ по `tactical_preferences`/угрозе (TD-75/TD-88); либо N5 — жизнь гильдии/Character Life (TD-76/TD-78). Остатки N4a: адресные приказы, ally-target лечение, память об отказе, балансовый проход с приказами (TD-89).
