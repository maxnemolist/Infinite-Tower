# DEVELOPMENT_LOG — журнал этапов INFINITE TOWER

Формат записи: дата, ветка/PR, что сделано, что проверено, что осталось, следующий этап.

---

## 2026-12-31 — Bootstrap репозитория

- **Ветка/PR:** `feature/project-bootstrap`, PR #1.
- **Сделано:** локальная Git-идентичность; `.gitignore` (Godot exe, `.godot/`, временные файлы и сохранения; `.uid` и `export_presets.cfg` отслеживаются); коммиты P0.1/P0.1.1 (`SaveManager`, загрузка в `game.gd`), тесты `SaveManager` + `faulty_save_manager.gd`, отчёты аудита/review/runtime, `AGENTS.md`, `docs/DEVELOPMENT_WORKFLOW.md`, `docs/GITHUB_BOOTSTRAP_REPORT.md`.
- **Проверено:** `SaveManager tests: 154 passed, 0 failed` (exit 0); headless-загрузка сцены exit 0; сканирование на секреты — чисто.
- **Осталось:** технический долг из `docs/TECHNICAL_DEBT.md` (BUG-01, 05–20, 23–27).
- **Следующий этап:** боевое ядро — изоляция боевого состояния от профиля и автотесты.

---

## 2026-12-31 — Этап 1: боевое ядро и разделение профиля

- **Ветка/PR:** `feature/project-bootstrap`, PR #1 (продолжение).
- **Сделано:** `battle_manager.gd` работает с глубокой копией отряда (`duplicate(true)`), профиль больше не мутирует во время боя (BUG-05/06); полный сброс состояния в `setup`/`start` (BUG-14); внедряемый `RandomNumberGenerator` с seed (BUG-15); ограничение `delta` и числа раундов за кадр (BUG-13); тактический приказ сохраняется до конца боя (BUG-12); BBCode удалён из домена — структурированные события `battle_event`, форматирование перенесено в `game.gd` (BUG-08). Добавлены `tests/test_battle_manager.gd` (9 групп проверок).
- **Проверено:** `BattleManager tests: 112 passed, 0 failed` (exit 0); `SaveManager tests: 154 passed, 0 failed` (exit 0); синтаксис `game.gd`, `battle_manager.gd`, теста — exit 0; headless-загрузка сцены — exit 0.
- **Осталось:** TD-09–TD-28 (см. `docs/TECHNICAL_DEBT.md`).
- **Следующий этап:** выделение результатов боя/наград из `game.gd`, smoke-тест игрового потока и UI-обновления по сигналам.

---

## 2026-12-31 — Этап 2: результаты боя, UI по сигналам и smoke-тест потока

- **Ветка/PR:** `feature/project-bootstrap`, PR #1 (продолжение).
- **Сделано:** награда и восстановление героев вынесены в `scripts/application/battle_result_service.gd` (BUG-27 частично); `game.gd` обновляет UI только по событиям/состоянию, а не каждый кадр (BUG-10); карточки героев показывают боевое состояние из `battle.party` и обновляются на `state_changed` (BUG-11); корневой `MarginContainer` вместо неработающих margin-констант (BUG-09); кнопки 48 dp, `ScrollContainer` для отряда; `focus_button` переименован, показывает «Приказ активен», кнопки паузы/скорости/приказа корректно disabled вне боя (BUG-12). Добавлен `tests/test_game_flow.gd`: старт → бой → урон → сохранение посреди боя (профиль не повреждён) → победа → награда → сохранение → перезагрузка.
- **Проверено:** `BattleResultService tests: 14 passed, 0 failed`; `BattleManager tests: 112 passed, 0 failed`; `SaveManager tests: 154 passed, 0 failed`; `GameFlow tests: 38 passed, 0 failed` (все exit 0); синтаксис и headless-сцена — exit 0; headless import — exit 0.
- **Осталось:** TD-09 (UI/профиль/сохранение всё ещё в `game.gd`), TD-14 (safe area/адаптивность), TD-15–TD-28.
- **Следующий этап:** платформенные настройки (`orientation=0`, `stretch/aspect="expand"`), UI-адаптивность и дальнейшее разгружение `game.gd`.

---

## 2026-12-31 — Этап 2.1: платформенные настройки Android/UI

- **Ветка/PR:** `feature/project-bootstrap`, PR #1 (продолжение).
- **Сделано:** в `project.godot` исправлена ориентация Android `window/handheld/orientation=0` (Landscape, BUG-01) и добавлен `window/stretch/aspect="expand"` (BUG-20 частично). Добавлен `tests/test_project_settings.gd` (5 проверок: ориентация, stretch mode/aspect, main scene).
- **Проверено:** `ProjectSettings tests: 5 passed, 0 failed`; `BattleManager tests: 112 passed, 0 failed`; `BattleResultService tests: 14 passed, 0 failed`; `SaveManager tests: 154 passed, 0 failed`; `GameFlow tests: 38 passed, 0 failed`; headless-сцена exit 0.
- **Осталось:** TD-14 (safe area/адаптивные колонки), TD-16–TD-28.
- **Следующий этап:** data-driven контент героев из `data/heroes.json` с валидацией (BUG-07, BUG-16).

---

## 2026-12-31 — Этап 3.1: data-driven герои из `data/heroes.json`

- **Ветка/PR:** `feature/project-bootstrap`, PR #1 (продолжение).
- **Сделано:** добавлен `scripts/infrastructure/hero_content_loader.gd`: читает `data/heroes.json`, проверяет `schema_version=1`, массив `heroes` (1–5), обязательные строковые/числовые поля, `hp >= 1`, неотрицательные атаку/защиту, уникальные `id`, нормализует `level/max_hp/alive/xp` и числовые типы. `game.gd` формирует стартовый отряд через загрузчик; при ошибке данных использует встроенный fallback с предупреждением. Добавлен `tests/test_hero_content_loader.gd` (46 проверок: реальный файл, отсутствие файла, 15+ невалидных случаев, нормализация float и пробелов).
- **Проверено:** `HeroContentLoader tests: 46 passed, 0 failed`; `GameFlow tests: 38 passed, 0 failed`; `BattleManager tests: 112 passed, 0 failed`; `SaveManager tests: 154 passed, 0 failed`; `ProjectSettings tests: 5 passed, 0 failed`; headless-сцена exit 0.
- **Осталось:** враги/награды/формулы всё ещё в коде (BUG-07), доменная DTO-модель (BUG-16), TD-18–TD-28.
- **Следующий этап:** вынести правила боя (враги, награды, формулы) в данные или заняться метаданными/миграциями сохранения (BUG-24).

---

## 2026-12-31 — Этап 3.2: data-driven правила боя

- **Ветка/PR:** `feature/project-bootstrap`, PR #1 (продолжение).
- **Сделано:** добавлен `data/battle_rules.json` (интервал хода, лимиты шага/раундов, разбросы урона, параметры и имена врагов, награда) и `scripts/infrastructure/battle_rules_loader.gd` с валидацией schema_version, типов, минимумов и непустых имён. `BattleManager.setup()` принимает правила и сбрасывает их к дефолтам при следующем вызове без правил; `BattleResultService` принимает правила для награды; `game.gd` загружает правила один раз и передаёт в бой/награды. Дефолтные константы сохранены как fallback. Добавлен `tests/test_battle_rules_loader.gd` (44 проверки), расширены тесты боя (122) и сервиса (18) на кастомные правила и отсутствие утечки состояния между боями.
- **Проверено:** `BattleRulesLoader tests: 44 passed, 0 failed`; `BattleManager tests: 122 passed, 0 failed`; `BattleResultService tests: 18 passed, 0 failed`; `HeroContentLoader tests: 46 passed, 0 failed`; `SaveManager tests: 154 passed, 0 failed`; `GameFlow tests: 38 passed, 0 failed`; `ProjectSettings tests: 5 passed, 0 failed`; синтаксис и headless-сцена exit 0.
- **Осталось:** TD-16 (формулы/fallback в коде), TD-17–TD-28.
- **Следующий этап:** метаданные и миграции сохранений (BUG-24, TD-18) либо разгрузка `game.gd` (TD-09).

---

## 2026-12-31 — Этап 4.1: метаданные и ревизии сохранения

- **Ветка/PR:** `feature/project-bootstrap`, PR #1 (продолжение).
- **Сделано:** `SaveManager` сохраняет `schema_version`, `profile_id`, `revision`, `base_revision`, `client_id`, `operation_id`, `updated_at`; ревизия увеличивается на 1 при каждом успешном сохранении (в том числе после перезагрузки), `operation_id` уникален, `client_id` задаётся конструктором. Метаданные валидируются; legacy-сейвы v1 без метаданных загружаются с дефолтами и при следующем сохранении получают метаданные. Формат `version=1` сохранён для обратной совместимости. Добавлен `tests/test_save_metadata.gd` (69 проверок: новые поля, ревизии, backup, reload, явные metadata из state, legacy-миграция, 9 невалидных случаев).
- **Проверено:** `SaveMetadata tests: 69 passed, 0 failed`; `SaveManager tests: 154 passed, 0 failed`; headless-сцена exit 0.
- **Осталось:** TD-18 (интерфейс `SaveRepository`, миграции будущих версий), TD-20–TD-28.
- **Следующий этап:** автосохранение при сворачивании/закрытии/Back (BUG-18) и подготовка платформенных пресетов.

---

## 2026-12-31 — Этап 4.2: автосохранение жизненного цикла

- **Ветка/PR:** `feature/project-bootstrap`, PR #1 (продолжение).
- **Сделано:** `game.gd` обрабатывает `NOTIFICATION_WM_CLOSE_REQUEST`, `NOTIFICATION_APPLICATION_PAUSED`, `NOTIFICATION_WM_GO_BACK_REQUEST` и сохраняет постоянный профиль (без UI-логов/отрисовки до готовности и при пустом отряде — guard). В `test_game_flow.gd` добавлена проверка автосохранения по `NOTIFICATION_APPLICATION_PAUSED` (39 проверок).
- **Проверено:** `GameFlow tests: 39 passed, 0 failed`; синтаксис `game.gd` и теста — exit 0.
- **Осталось:** TD-20 (реальная проверка на Android-устройстве), TD-21–TD-28.
- **Следующий этап:** экспортные пресеты Windows/Android (BUG-22) или дальнейшая разгрузка `game.gd` / UI-адаптивность.

---

## 2026-12-31 — Этап 5: игровая сессия и разгрузка `game.gd`

- **Ветка/PR:** `feature/project-bootstrap`, PR #1 (продолжение).
- **Сделано:** добавлен `scripts/application/game_session.gd`: загрузка/создание профиля, стартовый отряд через контент-загрузчик, сохранение, применение результата боя; уведомления о повреждённом/восстановленном сейве перенесены туда же. `game.gd` стал тоньше: только UI, боевой цикл-контроллер и форматирование событий; для совместимости тестов оставлены property-геттеры `save_manager`, `heroes`, `floor_number`, `gold`. Добавлен `tests/test_game_session.gd` (23 проверки: старт из данных, победа/поражение, сохранение/загрузка, повреждённый сейв). Обновлены README (структура и команды проверок), техдолг и roadmap.
- **Проверено:** `GameSession tests: 23 passed, 0 failed`; `GameFlow tests: 39 passed, 0 failed`; headless-сцена exit 0; синтаксис `game_session.gd`, `game.gd`, теста — exit 0.
- **Осталось:** TD-09 (UI/контроллер в `game.gd`), TD-14 (safe area/адаптивные колонки), TD-19 (`SaveRepository`, `InputAdapter`), TD-21–TD-28.
- **Следующий этап:** `InputAdapter` и команды ввода (BUG-26) или `export_presets.cfg` (BUG-22) в зависимости от доступности шаблонов экспорта.

---

## 2026-12-31 — Этап 6: слой команд ввода (`InputAdapter`)

- **Ветка/PR:** `feature/project-bootstrap`, PR #1 (продолжение).
- **Сделано:** добавлен `scripts/input/input_adapter.gd` с командами `start_battle`, `toggle_pause`, `toggle_speed`, `focus_target`, `save`; кнопки `game.gd` подключаются через `bind_button`, UI-контроллер маршрутизирует команды `_on_command_requested` (BUG-26 частично). `test_game_flow.gd` теперь запускает бой и приказ через `pressed.emit()` кнопок. Добавлен `tests/test_input_adapter.gd` (9 проверок). Актуализированы покрытие и состояние в `docs/DEVELOPMENT_WORKFLOW.md`.
- **Проверено:** `InputAdapter tests: 9 passed, 0 failed`; `GameFlow tests: 39 passed, 0 failed`; headless-сцена exit 0; синтаксис — exit 0.
- **Осталось:** TD-14 (safe area/адаптивные колонки), TD-19 (`SaveRepository`, presentation, клавиатура/жесты), TD-21–TD-28.
- **Следующий этап:** платформенные export presets (если доступны шаблоны) либо UI-адаптивность/разгрузка оставшегося UI-контроллера.

---

## 2026-12-31 — Этап B1: фундамент личности героев (PR #2)

- **Ветка/PR:** `feature/character-autonomy-foundation`, PR #2 (база — `feature/project-bootstrap`). Ветка PR #2 объединена с актуальной `feature/project-bootstrap` без потери изменений; конфликтов не было.
- **Аудит:** `docs/CHARACTER_SYSTEM_AUDIT.md` — зафиксированы текущая модель героя (словарь), боевое ядро (работает с копией), сохранения и принятые решения по инкрементальному расширению.
- **Сделано:** добавлен `scripts/domain/character/character_life_model.gd` (черты, ценности, биография, внутреннее состояние, цели, память, отношения; значения по умолчанию, строгая валидация); `character_life_service.gd` (детерминированные события `battle_victory`, `battle_defeat`, `commander_praise`, `commander_unfair`, `rest`, `shared_training`; лимит памяти 20 с удалением наименее значимой записи; направленные отношения; `adjust_trait`). В `data/heroes.json` добавлены индивидуальные профили для Рейна, Лиры, Элвина, Миры и Брана. `HeroContentLoader` валидирует `life`; `SaveManager` сохраняет/валидирует `life` и выдаёт нейтральный профиль legacy-героям; `GameSession.apply_battle_result` применяет события победы/поражения к постоянному профилю (не к боевой копии).
- **Тесты:** `CharacterLifeModel tests: 133 passed`; `CharacterLifeService tests: 85 passed`; `CharacterPersistence tests: 36 passed`; `HeroContentLoader tests: 58 passed`; `GameSession tests: 33 passed`; все прежние наборы зелёные; суммарно **805 passed, 0 failed**.
- **Ограничения:** UI пока не показывает личность/состояние; память и отношения ещё не влияют на решения; автономного выбора действий в бою и симуляции жизни гильдии пока нет (TD-29–TD-34).
- **Следующий этап:** автономное принятие решений в бою с объяснимой детерминированной оценкой действий (этап 2 из `CHARACTER_LIFE_SYSTEM.md`).

---

## 2026-12-31 — Этап C1: автономный выбор цели в бою (PR #2)

- **Ветка/PR:** `feature/character-autonomy-foundation`, PR #2.
- **Сделано:** добавлен `scripts/domain/character/character_decision_service.gd`: детерминированная оценка целей по чертам (осторожность, смелость, амбиции, эмпатия), внутреннему состоянию (стресс, уверенность), раненым союзникам и приказу командира; результат содержит причину, пояснение и таблицу оценок. `BattleManager` использует сервис для выбора цели героя, добавляет `target_id`, `decision_reason`, `decision_score` в событие `hero_attack`; `game.gd` выводит причину решения в журнал боя. Боевая копия и профиль не мутируются решением. Добавлен `tests/test_character_decision_service.gd` (33 проверки: приказ, угроза, добивание, слабость, защита союзника, стресс, мёртвые цели, детерминизм, чистота, legacy-герой), обновлены тесты боя и потока.
- **Проверено:** `CharacterDecisionService tests: 42 passed, 0 failed`; `BattleManager tests: 119 passed, 0 failed`; `GameFlow tests: 40 passed, 0 failed`; все 14 наборов зелёные; суммарно **845 passed, 0 failed**; headless-сцена exit 0.
- **Следующее дополнение (в том же этапе):** негативная память (`defeat`/`humiliation`/`injustice`) повышает вес угрозы до +20% при importance 100, а связь с раненым союзником (`trust + affection + gratitude`) усиливает защитную мотивацию; добавлены 9 проверок.
- **Ограничения:** выбирается только цель атаки; навыков, позиционирования и защиты в прототипе нет; позитивные воспоминания и социальные решения пока не используют память/отношения.
- **Следующий этап:** цели и инициативы героев, затем симуляция жизни гильдии (этапы 4–5 CHARACTER_LIFE_SYSTEM); экспорт Windows/Android остаётся заблокирован отсутствием export templates и Android SDK/JDK.

---

## 2026-12-31 — Этап 0 (D&D): аудит DND_Master_AI и подготовка интеграции

- **Ветка/PR:** `feature/dnd-content-audit` (от `feature/character-autonomy-foundation`, отдельный PR).
- **Что сделано:** проведён аудит `maxnemolist/DND_Master_AI` (GitHub `main` `1e53c81`, 300 отслеживаемых файлов) и локальной runtime-копии `D:\project\DND_Master_AI_github2` без изменений исходного репозитория. Подготовлен `docs/DND_CONTENT_AUDIT.md`: фактическая структура, инвентаризация Python-каталогов и локальных SQLite-БД, лицензионная классификация, карта соответствия INFINITE TOWER, риски, предлагаемая структура `data/rpg/*`, минимальный вертикальный срез с примером Рейна (h001), план этапов и оценка сложности.
- **Ключевые выводы:** готового JSON/SQLite-справочника нет — каталоги захардкожены в Python; SQLite-базы (`campaign.db`, `data/realmai.db`) содержат пользовательские кампании/персонажей/NPC (позднее владелец подтвердил права и разрешил использование); 118 рас (9 PHB, 22 MPMM, 7 Theros, 6 Spelljammer, 4 Ravnica, 4 Eberron, 2 Critical Role, 73 dnd.su), 31 класс (12 PHB, 4 Tasha, 1 Critical Role, 14 dnd.su), 14 записей подклассов, 8 собственных + 13 PHB-предысторий, 68 заклинаний, 28 базовых предметов, 29 боевых NPC-архетипов, 33 состояния; единого каталога черт нет. На момент аудита была подтверждена только лицензия MIT upstream RealmAI (`REALMAI_LICENSE`, CocoLng); позднее владелец подтвердил права на весь контент DND_Master_AI и разрешил его использование (см. запись ниже).
- **Проверки:** игровой код, сохранения, боевая система и DND_Master_AI не изменялись; изменения только документационные. В рамках этапа Godot-тесты не запускались (код не менялся); предыдущий подтверждённый прогон — 845 passed, 0 failed в 14 наборах.
- **Ограничения:** на момент аудита лицензионная политика и минимальный срез требовали согласования; позднее владелец снял лицензионные ограничения (см. запись ниже). TD-31/TD-32/TD-33 остаются приоритетными и не блокируются аудитом.
- **Следующий безопасный этап основного backlog:** TD-31 (личные цели и инициативы) или TD-33 (UI личности/состояния/журнала) — без ожидания согласования по D&D.

---

## 2026-12-31 — Этап TD-31: личные цели и инициативы героев

- **Ветка/PR:** `feature/character-goals-initiatives` (от `feature/dnd-content-audit`; отдельный PR, база — ветка аудита).
- **Сделано:** расширена схема целей (`trigger`, `progress_per_trigger` с валидацией допустимых триггеров событий и активностей); `CharacterLifeService` продвигает активные цели по событиям (`battle_victory`, `commander_praise`, `rest`, `shared_training` и др.), поддерживает `add_goal`, `progress_goal` (ручной прогресс/спад), `fail_goal`, `remove_goal` (только неактивные цели); при переполнении списка вытесняется старейшая неактивная цель, а список из одних активных целей отклоняет новую. Завершение цели даёт +3 настроения, +2 уверенности и запоминание `achievement` с контекстом `goal_completed:<id>`, провал — память `defeat` и −2 настроения. Активная цель с `progress=100` завершается на следующем подходящем триггере; валидация требует `progress=100` для `completed`. В `data/heroes.json` добавлены личные цели всем 5 героям с разными триггерами (`battle_victory`, `explore`, `study`, `shared_training`, `rest`) и шагами прогресса. Добавлен `CharacterInitiativeService`: детерминированно выбирает инициативу из валидированных вариантов (`rest`, `training`, `study`, `social`, `explore`) по состоянию, чертам, ценностям и активным целям, возвращает `reason`, `explanation`, `goal_id` и `components`; невалидные/дублирующиеся options и неизвестные типы пропускаются. `GameSession.suggest_party_initiatives` формирует предложения для отряда. `GameSession.apply_battle_result` агрегирует `goals_progressed`/`goals_completed`. Неуспешные операции `add_goal`/`progress_goal`/`fail_goal`/`remove_goal` больше не создают дефолтный `life` у legacy-героя.
- **Аудит:** независимый read-only аудит diff (Critical/High — нет); по findings исправлены Medium (валидация options в инициативах, тупик `MAX_GOALS` с неактивными целями) и Low (активная цель с progress 100, мутация при отказе, согласованность `status`/`progress`, разнообразие целей, тесты legacy-формата целей, документация); event-идемпотентность (TD-35) и downgrade-совместимость вложенной схемы (TD-36) зафиксированы в техдолге.
- **Тесты:** `CharacterLifeModel tests: 150 passed`; `CharacterLifeService tests: 186 passed`; `CharacterInitiativeService tests: 46 passed`; `CharacterPersistence tests: 49 passed`; `HeroContentLoader tests: 63 passed`; `GameSession tests: 47 passed`; `GameFlow tests: 40 passed`; все прежние наборы зелёные; суммарно **1041 passed, 0 failed** в 15 наборах. Синтаксис затронутых скриптов — exit 0; headless-загрузка основной сцены — exit 0.
- **Ограничения:** прогресс целей и инициативы пока не отображаются в UI и не запускаются автоматически в гильдии; activity-триггеры (`training/study/social/explore`) продвигаются вручную через `progress_goal` до реализации TD-32. Повторное применение одного события не дедуплицируется (TD-35). После события прогресс цели сохраняется в профиле и переносится в сохранении.
- **Следующий этап:** TD-33 (UI личности/состояния/целей и журнала решений) или TD-32 (симуляция жизни гильдии на основе `CharacterInitiativeService`).

---

## 2026-12-31 — Этап TD-32: симуляция жизни гильдии

- **Ветка/PR:** `feature/guild-life-simulation` (от `feature/character-goals-initiatives`; отдельный PR).
- **Сделано:** добавлен `data/guild_activities.json` (5 активностей: отдых, тренировка, учёба, общение, разведка) и валидируемый `scripts/infrastructure/guild_activities_loader.gd` (schema_version, типы, уникальность id, допустимые типы активностей из общего `CharacterLifeModel.ACTIVITY_TYPES`, лимит записей). В `CharacterLifeService` добавлены routinely-события активностей `training/study/social/explore` (без записи в память, с влиянием на состояние и прогрессом соответствующих целей; память от завершения цели агрегируется в `memory_added`). Добавлен доменный `scripts/domain/guild/guild_simulation_service.gd`: детерминированные циклы (1..8), валидация героев (уникальный непустой id) и активностей, каждый герой выбирает занятие через `CharacterInitiativeService`, события применяются через `CharacterLifeService`; пары в `social` (trust+2, affection+1, gratitude+1) и `training` (trust+2, respect+1) обновляют направленные отношения; нет RNG, необратимых потерь и изменений боевого состояния; отчёт содержит события, причины/объяснения, прогресс и завершение целей, `initiative_counts`, `skipped`, следующее `game_time`. В `GameSession` добавлен use case `simulate_guild_cycle(cycles)` с ленивой загрузкой активностей из данных (и fallback в коде), счётчиком `guild_time` (пока не сохраняется — TD-37), сбросом `guild_time` при `load_or_create()` и миграцией старого сохранения с целью Миры (`goal_mira_care`, `shared_training`→`training`). `CharacterInitiativeService` больше не приравнивает solo-тренировку к `shared_training`; цель Миры переведена на триггер `training`. Добавлены тесты `test_guild_activities_loader.gd` (56) и `test_guild_simulation_service.gd` (100), расширены тесты `CharacterLifeService` (202), `CharacterInitiativeService` (47), `GameSession` (76); добавлены `.uid` новых скриптов.
- **Аудит:** независимый read-only аудит (Critical/High нет); по findings исправлены Medium (миграция старого триггера цели Миры) и Low (агрегация `memory_added` при завершении цели, сброс `guild_time` при перезагрузке, TD-37 для персистентности `guild_time`, `.uid`, тесты нечётных групп/одиночного social/MAX_CYCLES/валидации id/миграции Mira, осмысленная проверка изоляции боя, строгая валидация активностей и `no_valid_activities`, общий список типов активностей, README).
- **Проверено:** все 17 наборов — **1243 passed, 0 failed**, exit 0; синтаксис затронутых скриптов, headless-импорт и headless-загрузка сцены — exit 0.
- **Ограничения:** UI-хук/журнал гильдейских событий и сохранение `guild_time` в схеме сейва остаются (TD-33/TD-37); `shared_training` как значимое групповое событие с отношениями/памятью доступен сервису, но гильдейский цикл использует routine `training` + парные отношения.
- **Следующий этап:** TD-33 (UI личности/состояния/целей, журнал решений и гильдейских событий).

---

## 2026-12-31 — Решение владельца: контент DND_Master_AI разрешён

- **Ветка/PR:** документационное уточнение в текущей рабочей ветке.
- **Решение владельца:** владелец подтвердил, что `DND_Master_AI` — его репозиторий и его контент. Весь контент `DND_Master_AI` (каталоги, код, данные, БД, ассеты) разрешён к использованию, импорту и адаптации в INFINITE TOWER без лицензионных ограничений и без дополнительного согласования.
- **Что обновлено:** `docs/DND_CONTENT_AUDIT.md`, `docs/DND_RPG_INTEGRATION.md`, `docs/TECHNICAL_SPEC.md`, `docs/ROADMAP.md`, `AGENTS.md`: сняты лицензионные запреты и блокировки; сохранены рекомендации по MIT-атрибуции upstream RealmAI и ведению `data/rpg/manifest.json` источников; `DND_Master_AI` остаётся источником, а не runtime-зависимостью.
- **Проверки:** изменения документационные; игровой код не изменялся. Следующий этап — офлайн-конвертер и минимальные каталоги `data/rpg/*`.

---

## 2026-12-31 — Этап TD-33: UI личности героя, дня гильдии и журнала

- **Ветка/PR:** `feature/character-ui-journal` (от `feature/guild-life-simulation`; отдельный PR).
- **Сделано:** карточки отряда в `game.gd` переведены на выбираемые `Button` (выбор хранится по `id`, подсветка выбранного); под списком добавлена панель «Личность героя» (`_format_hero_life`): имя/класс, био, сильные/слабые стороны, предпочтения, черты, ценности, все 7 шкал состояния, личные цели с прогрессом и статусом (legacy-герой показывает «Личность ещё не раскрыта»). В `InputAdapter` добавлена команда `CMD_GUILD_DAY`; в панели управления — кнопка «День в гильдии», недоступная во время боя: запускает `GameSession.simulate_guild_cycle(1)`, пишет в журнал день, события с объяснениями, партнёров по занятию, прогресс/завершение целей, обновляет UI и автосохраняет. После боя в журнал выводится сводка прогресса/завершения личных целей; в статусе отображается день гильдии. UI использует только данные `session`/отчёта и не рассчитывает правила.
- **Аудит:** независимый read-only аудит (Critical/High нет); по findings исправлены Medium (подсветка выбранной карточки и выбор первого героя; день гильдии помечен «в сессии», чтобы не заявлять несохраняемое состояние) и Low (безопасные проверки типов/null в форматировании отчёта и событий, fallback названий целей, показ неизвестных числовых полей жизни, убраны двойные перерисовки UI, агрегированная сводка целей после дня гильдии и дедупликация `goals_completed`, актуализированы устаревшие разделы ROADMAP/DEVELOPMENT_WORKFLOW/TECHNICAL_DEBT, TD-33 переведён в Fixed, остатки вынесены в TD-38, расширены тесты подсветки/выбора в бою/legacy-форматирования/сводок, константа `CMD_GUILD_DAY` в тесте).
- **Проверено:** все 17 наборов — **1288 passed, 0 failed**, exit 0 (в т.ч. `GameFlow` 84, `InputAdapter` 10); синтаксис `game.gd`/`input_adapter.gd` — exit 0; headless-загрузка сцены — exit 0 (включая запуск с `--resolution 800x450`).
- **Ограничения:** визуальная проверка в графическом режиме на Windows и на Android-устройстве не выполнялась (нет устройства/сборки); память/отношения/инициативы в панели пока не отображаются (TD-38); день гильдии не сохраняется в сейв (TD-37); UI-код остаётся в `game.gd` (TD-09).
- **Следующий этап:** TD-37 (сохранение `guild_time` в схеме сейва) или TD-34 (миграция legacy-героев).

---

## 2026-12-31 — Этап TD-37: сохранение `guild_time` в схеме сейва

- **Ветка/PR:** `feature/save-guild-time` (от `feature/character-ui-journal`; отдельный PR).
- **Сделано:** в `SaveManager` добавлено опциональное поле верхнего уровня `guild_time` (целое ≥0 в диапазоне int32; при отсутствии — 0 для legacy-сейвов; целочисленный float нормализуется в int; отрицательные, дробные, строки, bool, null, массивы, объекты и переполнение int32 отклоняются с `LOAD_INVALID_STRUCTURE`); поле включается в `_prepare_payload` и возвращается в payload; `_is_integral_number` теперь применяет одинаковый int32-диапазон к `TYPE_INT` и `TYPE_FLOAT`. `GameSession.save_progress()` сохраняет `guild_time`, `load_or_create()` загружает его (fallback 0, сброс при новой/повреждённой игре, восстановление из backup). Из статуса UI убрана пометка «(в сессии)»; README обновлён. `schema_version` остался 1 (поле аддитивное, старые сейвы совместимы).
- **Аудит:** независимый read-only аудит (Critical/High/Medium нет); по Low/Nit исправлены: единый int32-диапазон для int/float, тесты границ 0/2147483647, невалидных null/array/object/overflow и отказа `save_game` без перезаписи, тесты backup/rollback `guild_time` и сброса при повреждённом сейве, уточнена документация.
- **Тесты:** `SaveManager` 189 (roundtrip, default 0, float→int, 8 невалидных типов/значений, границы 0/2147483647, guard-сохранение), `SaveMetadata` 70 (legacy default 0), `GameSession` 82 (персистентность, backup-восстановление, сброс при повреждённом сейве), `GameFlow` 88 (сохранение/автосохранение/перезагрузка дня гильдии); всего 17 наборов — **1334 passed, 0 failed**.
- **Проверено:** полный прогон 17 наборов — 1334 passed, 0 failed, exit 0; синтаксис затронутых скриптов и headless-сцена — exit 0.
- **Ограничения:** визуальная проверка UI на Windows/Android не выполнялась; UI-код остаётся в `game.gd` (TD-09).
- **Следующий этап:** TD-34 (миграция legacy-героев) или TD-18/TD-19 (`SaveRepository`).

---

## 2026-12-31 — Этап TD-34: миграция legacy-героев

- **Ветка/PR:** `feature/legacy-hero-migration` (от `feature/save-guild-time`; отдельный PR).
- **Сделано:** в `CharacterLifeModel` добавлен предикат `is_neutral_placeholder(life)` (все 9 черт и 7 ценностей = 50, строковый пустой bio, пустые массивы strengths/weaknesses/preferences и goals; state/память/отношения не учитываются, не-массивы считаются не-нейтральными). В `GameSession` при загрузке сейва нейтральный placeholder-`life` сопоставляется по `id` с `data/heroes.json`; герой получает контентные `personality` и `goals`; `state` заменяется контентным только если сохранённое состояние совпадает с дефолтным (иначе сохраняется прогресс), память и отношения сохраняются; неизвестные `id` остаются нейтральными; контентный `life` валидируется моделью перед использованием; при ошибке загрузки контента миграция пропускается без поломки загрузки, ошибка не кэшируется (повторная попытка при следующей загрузке или подмене загрузчика); миграция идемпотентна, не-нейтральные `life` не перезаписываются. Прежняя миграция триггера цели Миры (`shared_training`→`training`) выделена в `_migrate_legacy_goal_triggers`. `hero_content_loader` в `GameSession` сделан подменяемым для тестов.
- **Аудит:** независимый read-only аудит (Critical/High/Medium нет); по Low/Nit исправлены: кэш контента не залипает при ошибке/подмене загрузчика, предикат нейтральности вынесен в домен, проверка структуры контентного `life` перед индексацией, тесты сохранения памяти/отношений, не-нейтрального bio при нейтральных чертах, повторной миграции после восстановления загрузчика, юнит-тесты `is_neutral_placeholder`, пометка в историческом аудите.
- **Тесты:** `GameSession` 107 (миграция neutral→content, неизвестный id, сохранение изменённого state/памяти/отношений, не-нейтральный bio, идемпотентность, неизменность не-нейтрального профиля, отказ и повтор загрузчика контента), `CharacterLifeModel` 162 (предикат `is_neutral_placeholder`); всего 17 наборов — **1371 passed, 0 failed**.
- **Проверено:** полный прогон 17 наборов — 1371 passed, 0 failed, exit 0; синтаксис затронутых скриптов и headless-сцена — exit 0.
- **Ограничения:** визуальная проверка UI на Windows/Android не выполнялась; миграция не переписывает legacy-героев с неизвестными `id` (остаются нейтральными); события не дедуплицируются (TD-35).
- **Следующий этап:** TD-18/TD-19 (`SaveRepository`, миграции схем) или TD-38 (память/отношения/инициативы и командирские инструменты в UI).

---

## 2026-12-31 — Этап TD-18/TD-19: SaveRepository и версионные миграции

- **Ветка/PR:** `feature/save-repository-migrations` (от `feature/legacy-hero-migration`; отдельный PR).
- **Сделано:** добавлен интерфейс `SaveRepository` (`scripts/infrastructure/save_repository.gd`): статусы загрузки, `last_save_error`, `last_archived_path`, `last_found_version`, контракт `load_game()`/`save_game()` (plain dictionaries, без Node); `SaveManager` теперь наследует `SaveRepository` (удалены дублирующие объявления статусов/полей, поведение сохранено); `GameSession` работает через подменяемый `save_repository` (инъекция в конструктор/сеттер; для не-`SaveManager` репозитория `save_manager` обнуляется, UI читает `last_save_error` из репозитория; `load_or_create` сбрасывает `floor`/`gold`/`guild_time`). Добавлен `SaveMigrations` (`scripts/infrastructure/save_migrations.gd`): определяет версию схемы (отсутствие `schema_version` = legacy 0), применяет цепочку миграций к deep copy входа до `LATEST_SCHEMA_VERSION=1` (0→1; identity для 1 с нормализацией float→int), возвращает `error_code`; будущие/отрицательные версии → `LOAD_UNSUPPORTED_VERSION` (без автоподгрузки backup) с `found_version`, невалидные типы → `LOAD_INVALID_STRUCTURE`; общий `is_integral_int32` используется и в `SaveManager`. Интегрирован в `SaveManager._validate_payload` до валидации полей. Формат и `schema_version=1` сохранены; legacy-сейвы и явный `schema_version=0` грузятся через миграцию.
- **Аудит:** независимый read-only аудит (Critical/High нет); исправлены Medium (будущая `schema_version` → `LOAD_UNSUPPORTED_VERSION` без отката на backup; синхронизация `save_manager`/`save_repository` через сеттер и инъекцию, UI читает ошибку репозитория) и Low/Nit (общий int32-хелпер, удалён магический сентинел, тесты deep-copy вложенных данных, точные статусы репозитория, файловые тесты schema edge cases/backup schema 0, коды ошибок в `SaveMigrations`, сброс `floor`/`gold` при новой игре).
- **Тесты:** новые `test_save_migrations.gd` (35) и `test_save_repository.gd` (31; in-memory репозиторий, инъекция, обнуление stale `save_manager`, recovered notice, ошибка сохранения); `SaveMetadata` 104 (миграция schema 0, backup schema 0, future schema → unsupported без backup, файловые edge cases типов/границ); `SaveManager` 189 и остальные наборы без регрессий; всего **19 наборов — 1471 passed, 0 failed**.
- **Проверено:** полный прогон 19 наборов — 1471 passed, 0 failed, exit 0; синтаксис затронутых скриптов и headless-сцена — exit 0; добавлены `.uid` новых скриптов.
- **Ограничения:** слой `presentation` и клавиатурные привязки не выделены (TD-19 остаётся partial); вложенная схема `life.goals` / downgrade — TD-36; облачный репозиторий не реализуется без решения владельца.
- **Следующий этап:** аудит diff TD-18/TD-19, затем TD-38 (память/отношения/инициативы и командирские инструменты в UI) или `presentation`-слой/клавиатурные привязки.

---

## 2026-12-31 — Этап TD-38 / TD-09 / TD-19: память, отношения, командир и presentation-слой

- **Ветка/PR:** `feature/hero-social-ui` (от `feature/save-repository-migrations`; отдельный PR).
- **Сделано:** в `scripts/presentation` выделены `HeroLifeFormatter` (панель «Личность героя»: био, черты, ценности, состояние, цели, склонность/инициатива с объяснением, отношения с именами и ненулевыми шкалами, память — тип, день, тон, важность, контекст, партнёры; последние 5 записей из 20; защита от некорректных данных и legacy-placeholder) и `EventLogFormatter` (события боя, гильдии, действия командира, ярлыки ошибок); `game.gd` делегирует форматирование и стал короче (~480 строк). В `GameSession` добавлены `get_guild_activities()` и `apply_commander_action(hero_id, praise/reprimand/rest)` — применяет `commander_praise`/`commander_unfair`/`rest` через `CharacterLifeService` с `game_time = guild_time`, отклоняет неизвестное действие/героя и no-effect (`no_effect`), не мутирует профиль при отказе. В UI добавлены кнопки «Похвалить»/«Порицание»/«Дать отдых» для выбранного героя вне боя (результат и причины в журнале, автосохранение), склонность и память/отношения в панели героя; кнопки и карточки героев не берут клавиатурный фокус (`FOCUS_NONE`), чтобы Space/Enter не активировали последнюю нажатую кнопку. В `InputAdapter` добавлены команды `CMD_PRAISE`/`CMD_REPRIMAND`/`CMD_REST`, карта клавиш по умолчанию (Enter/Space/T/F/G/S/1/2/3), `bind_key` (включая unbind пустой командой) и `handle_key_event` (физический keycode для не-латинских раскладок, игнор отпускания/повтора/модификаторов Ctrl/Alt/Meta); `game.gd` помечает обработанное событие и передаёт его из `_unhandled_input`. Кнопки командира отключаются при отсутствии валидного выбранного героя.
- **Аудит:** независимый read-only аудит (Critical нет); по findings исправлены High (фокус кнопок перехватывал Enter/Space → `FOCUS_NONE` для кнопок и карточек) и Medium/Low (раскладка клавиатуры → приоритет `physical_keycode`; no-op действия командира → `no_effect`; модификаторы/снятие привязки в `InputAdapter`; проверка числовых known-полей в форматтерах; счётчик видимых записей памяти; fallback неизвестного `partner_id` в журнале; `_refresh_controls` проверяет существование выбранного героя; тесты UI для порицания/отдыха/клавиш 2-3, ошибок командира, фокуса, no-effect, модификаторов/раскладки). Неограниченность влияния командира зафиксирована как осознанное решение прототипа в TD-39.
- **Тесты:** новый `test_presentation_formatters.gd` (85); `GameSession` 149, `GameFlow` 116, `InputAdapter` 49; всего **20 наборов — 1665 passed, 0 failed**, exit 0. Headless-загрузка сцены (в т.ч. `--resolution 800x450`) — exit 0. Добавлены `.uid` новых скриптов.
- **Ограничения:** визуальная проверка UI в графическом режиме на Windows/Android не выполнялась (нет устройства/сборки); влияние командира пока без лимита/стоимости (TD-39); safe area/адаптивные колонки остаются (TD-14); UI-сборка и боевой цикл-контроллер остаются в `game.gd` (TD-09).
- **Следующий этап:** TD-14/TD-09 (safe area, адаптивные колонки, дальнейшее разгружение `game.gd`) или ITDS-10 (D&D-inspired RPG-слой `data/rpg/*` после решения владельца) / прогрессия героев (TD-22).

---

## 2026-12-31 — Этап 7.1: D&D-inspired RPG-слой, минимальный вертикальный срез (`data/rpg/*`)

- **Ветка/PR:** `feature/rpg-content-slice` (от `feature/hero-social-ui`; отдельный PR).
- **Сделано:** офлайн-конвертер `tools/dnd_convert.py` (Python 3.12; импортирует модули DND_Master_AI без записи `__pycache__`, сверяет `_assert`-ами извлечённые механики — бонусы/размер/скорость и эффекты народов, hit die/спасброски/навыки/колдовство классов, эффекты и `min_level` способностей, поля заклинаний включая радиус, стат-блоки монстров, таблицы прогрессии — и пишет детерминированный UTF-8 JSON; `--check` проверяет актуальность и отсутствие лишних `*.json`; в runtime/export не входит). Созданы `data/rpg/manifest.json` (schema_version, content_version, `generated_by`, источники: DND_Master_AI с закреплённым коммитом, правами владельца и `file_sha256` использованных исходных модулей + MIT-атрибуция RealmAI; 12 каталогов с `entry_count` и sha256) и каталоги: `abilities.json` (6 характеристик), `skills.json` (6 навыков с привязкой к характеристикам), `races.json` (3 народа: Люди/Эльфы/Дворфы с бонусами, размером, скоростью, особенностями-эффектами), `classes.json` (5 классов: Воин/Лучник/Маг/Поддержка/Страж: hit die, спасброски, выбор навыков, владения, способности, заклинания, характеристика колдовства, `adaptation`), `subclasses.json` (3 специализации), `backgrounds.json` (2 предыстории: 2 навыка + черта), `class_abilities.json` (10 записей: 7 классовых на 8 назначений между 5 классами + 3 подклассовых; `min_level` из источника, `adaptation` у упрощённых), `spells.json` (4 заклинания: атака/защита/лечение/область), `items.json` (6 предметов: оружие/броня/щит/зелье/снаряжение), `monsters.json` (3 монстра: Пещерный зверь, Теневой охотник, Страж руин), `conditions.json` (3 состояния; `adaptation` у Испуга), `progression.json` (уровни 1–5: XP 0/300/900/2700/6500, бонус мастерства 2/2/2/2/3, ASI на 4, ячейки заклинаний Мага и Поддержки). Добавлен валидируемый загрузчик `scripts/infrastructure/rpg/rpg_catalog_loader.gd`: manifest/источники (обязательны DND_Master_AI и MIT-атрибуция) и `file_sha256`, sha256 файлов, schema_version, отсутствие неизвестных полей, лимит записей, уникальность/префиксы ID с непустым суффиксом, диапазоны и enum-значения, кубики (1..20 кубиков, модификатор ±1..99), whitelist эффектов с allowlist-значениями и проверкой ссылок, двухпроходная проверка ссылок (работают `condition_apply` в состояниях и `spell_grant` в заклинаниях), `min_level` ≤ `progression.max_level`, согласованность `spell_ids` ↔ `spellcasting_ability`, ASI только на 4/8/12/16/19, `reach` в типах атак, пустые ячейки кастера допустимы; нормализация int; при ошибке возвращает `{}` и `last_error` с контекстом. `life` и сохранения не менялись; runtime-зависимости от DND_Master_AI нет. Документация: новый `docs/RPG_CONTENT_SLICE.md` (включая таблицу явных адаптаций среза), обновлены `docs/ROADMAP.md`, `docs/DND_CONTENT_AUDIT.md` (статус + §12), `docs/DND_RPG_INTEGRATION.md`, `docs/ARCHITECTURE.md`, `docs/DEVELOPMENT_WORKFLOW.md`, `docs/TECHNICAL_DEBT.md` (TD-40), `README.md`.
- **Проверки:** новый `tests/test_rpg_catalog_loader.gd` — 613 проверок (реальные каталоги и значения, manifest/атрибуция/`file_sha256`, ссылки/эффекты/allowlist, `min_level`/`adaptation`, ASI, отсутствие локальных путей/runtime-зависимости, негативные manifest- и catalog-кейсы, позитивные фикстуры `condition_apply`/`spell_grant`/пустых ячеек/`reach`, изолированный `user://rpg_catalog_tests` с очисткой); полный прогон **21 набор — 2278 passed, 0 failed**, все exit 0 (прежние 20 наборов 1665 passed без регрессий); `--headless --path . --quit-after 10` и `--resolution 800x450` — exit 0; `tools/dnd_convert.py --check` — «catalogs up to date (13 files)», exit 0; добавлены `.uid` новых скриптов.
- **Аудит:** независимый read-only аудит diff; Critical нет; исправлены High (заявления о проверке механик: добавлены ассерты источника, `spell_range` из источника, эффекты народов сверяются с источником, явные `adaptation` для упрощений и честная документация), Medium (уровневые требования `Feature.level_requirement` → `min_level`; строгие allowlist эффектов, диапазон `critical_range` 15–20, ограничение кубиков, ASI по уровням; двухпроходные ссылки; согласованность `spell_ids` ↔ `spellcasting_ability` и пустые ячейки кастера; `file_sha256` источника в manifest; исправлены ложноположительные parse-тесты и добавлены негативные/позитивные кейсы) и Low/Nit (формулировки оригинальности/документации, удалены абсолютные пути, `reach` в enum, snake_case `trait_`, непустой суффикс ID, обязательная MIT-атрибуция в manifest, `--check` ловит лишние файлы, очистка тестового каталога).
- **Ограничения:** RPG-профиль героя, сохранения (`schema_version` v2), прогрессия в `GameSession`, боевая адаптация, экипировка и мир — следующие этапы (`docs/DND_CONTENT_AUDIT.md` §9, TD-40). Визуальная проверка не требовалась (UI не менялся).
- **Следующий этап:** RPG-профиль героя и сохранения (этап 2) или иная задача по приоритету ITDS.

---

## 2026-12-31 — Этап 7.2: RPG-профиль героя и сохранения `schema_version` v2

- **Ветка/PR:** `feature/rpg-profile-integration` (от `feature/rpg-content-slice`; отдельный PR).
- **Сделано:** `data/heroes.json` — блок `rpg` для всех 5 героев (народ/класс/специализация/предыстория, базовые `ability_scores` по стандартному массиву, навыки с учётом предыстории и выбора класса, владения, заклинания, способности с `min_level ≤ 1`, экипировка; h003/h005 без специализации `null`). Доменная `scripts/domain/rpg/rpg_profile_model.gd`: `validate` (строгие поля, ссылки по каталогам, подкласс принадлежит классу, 6 характеристик 3..20, навыки = предыстория + варианты класса ≤ choose, владения ⊆ класс, заклинания ⊆ класс, способности класса/подкласса с `min_level ≤ level`, слоты экипировки weapon/armor/trinket с проверкой типа предмета), `effective_ability_scores` (+ расовые бонусы), `ability_modifier`, `proficiency_bonus`; `level`/`xp` остаются полями верхнего уровня (единый источник истины), `life` и `rpg` не смешиваются. `HeroContentLoader` загружает каталоги через `RpgCatalogLoader`, валидирует `rpg` при наличии, legacy-герой без `rpg` допустим; ошибка каталогов отклоняет героя с `rpg`. `SaveMigrations`: `LATEST_SCHEMA_VERSION=2`, шаг `1->2` (без структурных изменений, `rpg` не выдумывается); `SaveManager`: новые сейвы schema 2, `rpg` валидируется `RpgProfileModel` при наличии с учётом `hero.level`, `rpg: null` нормализуется в отсутствие, legacy v0/v1 без `rpg` грузятся, future schema 3 → `LOAD_UNSUPPORTED_VERSION`, при недоступных каталогах и наличии `rpg` — ошибка загрузки с архивированием. `GameSession.load_or_create` восстанавливает `rpg` из `data/heroes.json` по `id` для legacy-героя без `rpg`/с пустым `{}` (валидируя через `RpgProfileModel`; не перезаписывая существующий; неизвестные `id` без `rpg`; ошибка контента не ломает загрузку; контент `life`/`rpg` грузится один раз на цикл загрузки). Документация: новый `docs/RPG_PROFILE_INTEGRATION.md`; обновлены ROADMAP, DND_CONTENT_AUDIT (§12), DND_RPG_INTEGRATION, ARCHITECTURE, DEVELOPMENT_WORKFLOW, TECHNICAL_DEBT (TD-40 partial, TD-41), RPG_CONTENT_SLICE, README.
- **Проверки:** новые `tests/test_rpg_profile_model.gd` (319), `tests/test_rpg_persistence.gd` (84); расширен `tests/test_hero_content_loader.gd` (63 → 135); обновлены `tests/test_save_migrations.gd` (35 → 46), `tests/test_save_metadata.gd` (104 → 107); полный прогон **23 набора — 2767 passed, 0 failed**, все exit 0; headless-сцена (обычная и 800x450) — exit 0 (проверено после правок).
- **Аудит:** независимый read-only аудит diff (Critical/High/Medium нет); исправлены Low/Nit: единый лимит уровня 1..20 в `RpgProfileModel.MAX_LEVEL` и `SaveManager` (в т.ч. для героев без `rpg`); восстановленный в `GameSession` `rpg` валидируется моделью на уровне героя (невалидный/недоступный контент пропускается с предупреждением; пустой `{}` считается отсутствием), общий однократный кэш контента `life`/`rpg` на цикл загрузки; кэширование каталогов только при успешной загрузке (повтор при сбое) в `HeroContentLoader`/`SaveManager`/`GameSession`; `effective_ability_scores` ограничены 20; документированы предусловия модели, строгая деградация при недоступных RPG-каталогах и fallback-отряд без `rpg`; добавлены тесты недоступных каталогов, лимита уровня 20, `rpg: null` на диске, INF/NAN/лимита заклинаний/уровня-bool-null-string; исправлены ложноположительная проверка дварфа и мёртвая переменная в тесте; обновлены устаревшие строки документации (`schema_version` v2 / `0→1→2`).
- **Ограничения:** UI не отображает `rpg` (TD-41); бой/прогрессия/экипировка/мир — этапы 3–6 (TD-40); расовые `skill_choice`/`skill_proficiency` автоматически в `skills` не добавляются (ограничение среза до этапа прогрессии/создания персонажа).
- **Следующий этап:** этап 3 D&D-слоя (прогрессия XP/уровней по `progression.json` в `GameSession`, выдача способностей с учётом `min_level`) или задача по приоритету ITDS.

---

## 2026-12-31 — Этап 7.3: прогрессия героев (XP, уровни, способности, ячейки)

- **Ветка/PR:** `feature/hero-progression` (от `feature/rpg-profile-integration`; отдельный PR).
- **Сделано:** `scripts/domain/rpg/rpg_progression_service.gd` — доменный сервис прогрессии по `data/rpg/progression.json`: `xp_required_for_level`, `level_for_xp`, `next_level_xp`, `proficiency_bonus_for_level`, `spell_slots_for`, `progression_summary`, `apply_xp` (целые XP ≥0, int32-предел, уровни 1..20, проверка целостности таблицы; мультиуровневый прыжок; `xp` — суммарный; уровень не снижается; при каждом уровне автоматически добавляются недостающие способности класса/подкласса с `min_level ≤ level` в порядке каталога; ASI-уровни фиксируются в `asi_levels`; при ошибке герой не мутируется; каталоги не мутируются). `data/battle_rules.json` + `BattleRulesLoader`: обязательные `reward_base_xp=60`, `reward_xp_per_floor=15` (целые ≥0); `BattleResultService.victory_xp_reward`/`xp_reward` в результате (0 при поражении, fallback 60/15 для словарей без XP-полей, герои не мутируются). `GameSession.apply_battle_result`: при победе начисляет XP каждому герою через `RpgProgressionService`; результат дополнен `xp_events`, `xp_applied`, `level_ups`; при недоступных RPG-каталогах — `xp_skipped=true` (бой/золото продолжаются; сохранение героев с `rpg` требует доступных каталогов `SaveManager`, герои без `rpg` сохраняются); добавлен `get_progression_summary(hero_id)`. UI `game.gd`: карточка героя показывает `ОПЫТ`, журнал победы — `Опыт отряда: +N (получено героям: K)`, повышения уровня, новые способности и уведомление о доступном ASI, строку пропуска при недоступных каталогах. Схема сохранений не менялась (v2: `level`/`xp`/`rpg.abilities` уже сохранялись и валидируются). Docs: новый `docs/HERO_PROGRESSION.md`; обновлены ROADMAP (этап 5 BUG-17, этап 7), DND_CONTENT_AUDIT (статус, §12), DND_RPG_INTEGRATION, ARCHITECTURE, DEVELOPMENT_WORKFLOW, TECHNICAL_DEBT (TD-22 partial, TD-40 partial, TD-41 note, TD-42), README.
- **Проверки:** новые `tests/test_rpg_progression_service.gd` (345), `tests/test_progression_persistence.gd` (118), `tests/test_progression_ui.gd` (24); обновлены `test_battle_rules_loader.gd` (44 → 52), `test_battle_result_service.gd` (18 → 26), `test_game_flow.gd` (116 → 119: лог опыта, XP в сохранении и после перезагрузки); полный прогон **26 наборов — 3273 passed, 0 failed**, все exit 0; headless-сцена (обычная и 800x450) — exit 0.
- **Аудит:** независимый read-only аудит diff (Critical/High нет); исправлены Medium/Low/Nit: `next_level_xp` для валидных уровней 6..20 возвращает 0 (согласовано с `progression_summary`, тесты `apply_xp` на уровне 6); разблокировка способностей выполняется только после полной валидации `hero.rpg` через `RpgProfileModel` (невалидный/неполный `rpg` не мутируется: нет полей, чужой/неизвестный подкласс, дубликаты/нестроковые/неизвестные способности — тесты); уточнено поведение при недоступных каталогах (тест с одновременно сломанными загрузчиками `GameSession` и `SaveManager`: XP пропущен, сохранение героев с `rpg` отклоняется с ошибкой про RPG-каталоги, герой без `rpg` сохраняется; документация синхронизирована); усилена проверка целостности таблицы прогрессии в сервисе (обязательные `max_level` 1..20 и `spell_slots`, вложенные ячейки `"1".."9"` → 1..9, неубывающий PB, ASI только на 4/8/12/16/19; негативные тесты); журнал победы логирует повышения по каждой записи `level_ups` (мультиуровень), после боя вызывается `_refresh_ui`; добавлен UI-набор `test_progression_ui.gd` (карточка, журнал, ASI/способности, автосохранение, ветка недоступных каталогов); унифицированы поля ошибок `progression_summary` (нулевые значения по умолчанию).
- **Ограничения:** ASI (+2 к характеристикам) не распределяется, `hp/max_hp/attack/defense` при уровне не растут (TD-42); враги по-прежнему растут линейно (TD-22); `BattleManager`/`CharacterDecisionService` способности не используют (этап 4); полная панель `rpg` в UI — TD-41.
- **Следующий этап:** этап 4 D&D-слоя (боевая адаптация) или задача по приоритету ITDS.

---

## 2026-12-31 — Этап 7.4: боевая адаптация RPG, первый срез (Воин, 2 способности)

- **Ветка/PR:** `feature/rpg-combat-slice` (от `feature/hero-progression`; отдельный PR).
- **Сделано:** `scripts/domain/rpg/rpg_combat_service.gd` — `ability_state(hero, catalogs)` (поддерживаемые способности только после полной валидации `hero.rpg` через `RpgProfileModel`: `ability_second_wind` 2 применения, `ability_action_surge` 1 применение, копия эффектов каталога), `roll_dice` (`NdM±K`, детерминированный RNG), `heal_roll` (эффект `heal`). `CharacterDecisionService.choose_rpg_ability` — детерминированный объяснимый выбор: Второе дыхание при `hp < max_hp` и `hp/max_hp ≤ 0.5` (порог переопределяется контекстом), иначе Рывок действия при живых врагах; проверяет живого актора, живых врагов, `uses_remaining`; состояние/актор не мутируются; причины `wounded_self`/`press_advantage`/`no_ability`, explanation. `BattleManager`: `setup(..., source_rpg_catalogs = {})`, правило `rpg_abilities_enabled` (`_rule_bool`, default true), `_init_rpg_ability_state` (поле `rpg_abilities` только у копии героя при наличии каталогов и включённых способностях), `_process_rpg_ability` перед обычной атакой (лечение 1d10 не выше `max_hp`, лечение/доп. атака, списание применений), `_perform_hero_attack` (вынесен общий удар; доп. атака использует обычную формулу урона), события `ability_used` (`ability_id/name`, `actor`, `target`, `heal`, `hp`, `uses_remaining`, `decision_reason`, `explanation`) и прежние `hero_attack`/`enemy_defeated`; профиль в `GameSession` не мутируется. `GameSession.get_rpg_catalogs()`, `game.gd` передаёт каталоги в `battle.setup`. `data/battle_rules.json` + `BattleRulesLoader`: обязательное bool `rpg_abilities_enabled` (откат: `false` полностью выключает способности, старое поведение боя сохраняется; без каталогов поведение тоже прежнее). `EventLogFormatter`: `ability_used` → строка журнала с актором, способностью, лечением и объяснением. Docs: новый `docs/RPG_COMBAT_ADAPTATION.md`; обновлены ROADMAP, DND_CONTENT_AUDIT (статус, §12), DND_RPG_INTEGRATION, ARCHITECTURE, DEVELOPMENT_WORKFLOW, TECHNICAL_DEBT (TD-40 partial, TD-43), RPG_CONTENT_SLICE, README.
- **Проверки:** новый `tests/test_rpg_combat.gd` (126); обновлён `test_battle_rules_loader.gd` (52 → 58); полный прогон **27 наборов — 3405 passed, 0 failed**, все exit 0; прежние 26 наборов (включая `test_battle_manager.gd` 119, `test_game_flow.gd` 119, `test_game_session.gd` 149) без регрессий; headless-сцена (обычная и 800x450) — exit 0.
- **Аудит:** независимый read-only аудит diff (Critical/High нет); исправлены Medium/Low/Nit: `BattleManager.setup` всегда удаляет `rpg_abilities` из копий героев и пересчитывает состояние через `RpgCombatService.ability_state` (подставленное состояние из входных данных больше не принимается; тесты для rule=false/пустых каталогов/невалидного `rpg`/не-Воина/валидного Воина с подменой); событие `ability_used` для «Рывка действия» дополнено полем `hp`; документация синхронизирована (боевой срез в HERO_PROGRESSION/RPG_PROFILE_INTEGRATION, формат журнала, `hp_ratio`/`hp` в RPG_COMBAT_ADAPTATION); добавлены тесты: ограничение лечения `max_hp` с фактическим heal, фокус-приказ на цель доп. атаки, убийство последнего врага доп. атакой без обычной атаки/двойного хода и одним victory, наличие `hp` в событии; `roll_dice` использует предкомпилированный `RegEx`.
- **Ограничения:** только Воин и 2 способности; AC/d20-проверки/преимущество, состояния, заклинания, остальные классы и экипировка в бою не подключены (TD-43); применения способностей не восстанавливаются вне боя; полная панель `rpg` в UI — TD-41; ASI/рост характеристик — TD-42; враги линейны — TD-22.
- **Следующий этап:** расширение боевой адаптации (TD-43), экипировка (этап 5) или UI-профиль (TD-41) по приоритету ITDS.

---

## 2026-12-31 — Этап 7.5: экипировка в бою, первый срез (оружие/броня/щит)

- **Ветка/PR:** `feature/rpg-equipment-slice` (от `feature/rpg-combat-slice`; отдельный PR).
- **Сделано:** `scripts/domain/rpg/rpg_equipment_service.gd` — `equipment_modifiers(hero, catalogs)` (после полной валидации `hero.rpg` через `RpgProfileModel`; `weapon` → `attack_bonus = dice_average(damage_dice)` = `floor(N*(M+1)/2)+K`; `armor` типа `armor` → `defense_bonus = max(0, base_ac-10)`; `armor` типа `shield` → `defense_bonus` предмета; `trinket` без боевого эффекта; пустые бонусы при отсутствии экипировки; `{}` при невалидном `rpg`/пустых каталогах; герой/каталоги не мутируются), `dice_average` с предкомпилированным `RegEx`. `BattleManager`: `_init_rpg_equipment_state()` (всегда удаляет подставленное `rpg_equipment` из копий героев; при включённом правиле и каталогах применяет `attack_bonus`/`defense_bonus` к `attack`/`defense` боевой копии и добавляет служебное поле `rpg_equipment` с id/именами/кубиками/типом урона, если надеты оружие или броня/щит — при пустой экипировке/только `trinket` поле не ставится; профиль в `GameSession` не мутируется); правило `rpg_equipment_enabled` (`_rule_bool`, default true; `false`/без каталогов — старое поведение). `data/battle_rules.json` + `BattleRulesLoader`: обязательное bool `rpg_equipment_enabled`. `data/heroes.json`: h005 носит щит в слоте `armor` (`item_guard_shield`), фонарь — в `trinket` (щит теперь даёт +2 защиты). Docs: новый `docs/RPG_EQUIPMENT.md`; обновлены ROADMAP, DND_CONTENT_AUDIT (статус, §12), DND_RPG_INTEGRATION, ARCHITECTURE, DEVELOPMENT_WORKFLOW, TECHNICAL_DEBT (TD-40 partial, TD-44), RPG_CONTENT_SLICE, RPG_PROFILE_INTEGRATION, README.
- **Проверки:** новый `tests/test_rpg_equipment.gd` (70); обновлены `test_battle_rules_loader.gd` (58 → 64: `rpg_equipment_enabled`), `test_game_flow.gd` (119 → 121: экипировка в боевом отряде и неизменность профиля); полный прогон **28 наборов — 3483 passed, 0 failed**, все exit 0; прежние наборы без регрессий; headless-сцена (обычная и 800x450) — exit 0.
- **Аудит:** независимый read-only аудит diff (Critical/High/Medium нет); исправлены Low/Nit: актуализированы статусы в RPG_COMBAT_ADAPTATION/ROADMAP/HERO_PROGRESSION/DEVELOPMENT_WORKFLOW/RPG_PROFILE_INTEGRATION/README (экипировка подключена первым срезом, `RpgCombatService`/`RpgEquipmentService` в описании `domain/rpg`); `BattleManager` не добавляет `rpg_equipment` при пустой экипировке/только `trinket` (нулевые бонусы и пустые id — поле не ставится; тесты в `test_rpg_equipment.gd`); `tests/test_rpg_combat.gd` явно отключает экипировку (`rpg_equipment_enabled=false`) для изоляции тестов способностей; `_index_items`/`_index_abilities` тримят id; документация и счётчики синхронизированы.
- **Ограничения:** инвентаря/UI выбора экипировки нет; `trinket` и расходники без эффекта; свойства оружия/типы урона/сопротивления не учитываются; AC/d20-модель не вводилась; остальные способности/классы/состояния/заклинания — TD-43; полная панель `rpg` — TD-41; ASI/рост характеристик — TD-42; враги линейны — TD-22.
- **Следующий этап:** расширение боевой адаптации (TD-43), UI-профиль (TD-41) или инвентарь/расходники (TD-44) по приоритету ITDS.

---

## 2026-12-31 — Этап 7.6: UI-блок «RPG-профиль» в панели героя (TD-41)

- **Ветка/PR:** `feature/rpg-profile-ui` (от `feature/rpg-equipment-slice`; отдельный PR).
- **Сделано:** `scripts/presentation/rpg_profile_formatter.gd` — `RpgProfileFormatter.format(hero, catalogs) -> String`: отдельный блок «RPG-профиль» (заголовок + 9 строк: народ/класс/специализация, предыстория, уровень/опыт/бонус мастерства, характеристики с модификаторами, навыки, владения, заклинания, способности, экипировка с бонусами `+N к урону/защите`), только чтение, без файлов/UI/мутаций; нормализует каталоги (`_normalize_catalogs` — только массивы для каталогов-списков и словарь для `progression`), поэтому частично повреждённые каталоги не роняют панель; для невалидного `hero.rpg` — безопасный fallback (`_sanitize_raw_profile`): raw id/базовые характеристики без расовых бонусов/без бонусов экипировки, `—` для пустых полей; числовые fallback-значения проверяются с границами int32; для героя без `rpg` — `RPG-профиль: не назначен.`, для не-словаря — `RPG-профиль: данные недоступны.`. `scripts/core/game.gd`: `rpg_profile_formatter`, `_refresh_hero_detail()` склеивает `life`-блок, пустую строку и RPG-блок (`"%s\n\n%s"`), каталоги через `session.get_rpg_catalogs()`; заголовок панели — «ПАНЕЛЬ ГЕРОЯ» (вместо «ЛИЧНОСТЬ ГЕРОЯ», т.к. панель содержит оба слоя). `HeroLifeFormatter` не менялся — слои `life` и `rpg` разделены. Docs: новый `docs/RPG_UI_PROFILE.md`; обновлены ROADMAP, DND_CONTENT_AUDIT (статус, §12), DND_RPG_INTEGRATION, ARCHITECTURE, DEVELOPMENT_WORKFLOW, TECHNICAL_DEBT (TD-41 Fixed, TD-40), RPG_PROFILE_INTEGRATION, HERO_PROGRESSION, RPG_EQUIPMENT, RPG_COMBAT_ADAPTATION, RPG_CONTENT_SLICE, README.
- **Проверки:** новый `tests/test_rpg_profile_formatter.gd` (89); обновлены `test_game_flow.gd` (121 → 129: блок в панели h001/h002/h003, порядок `life` → `rpg`), `test_progression_ui.gd` (24 → 26: сброс кэша каталогов сессии в ветке недоступных каталогов + fallback-панель без каталогов); полный прогон **29 наборов — 3582 passed, 0 failed**, все exit 0; `test_presentation_formatters.gd` 85 без регрессий; headless-сцена (обычная и 800x450) — exit 0.
- **Аудит:** независимый read-only аудит diff (Critical/High нет); исправлены Medium/Low/Nit: актуализированы противоречивые статусы TD-41 в RPG_PROFILE_INTEGRATION/TECHNICAL_DEBT/HERO_PROGRESSION/RPG_EQUIPMENT/RPG_COMBAT_ADAPTATION и пометка исторического счётчика в RPG_CONTENT_SLICE; `_normalize_catalogs` + тесты `races: null`/число; для невалидного профиля — базовые характеристики без расового бонуса (+тест); границы int32 в `_is_integral_number` (+тест переполнения XP); тесты сломанной таблицы прогрессии при валидном профиле; заголовок панели «ПАНЕЛЬ ГЕРОЯ»; убрано бессмысленное утверждение `"ДЕК"`; комментарий в `test_progression_ui.gd`; ограничение degraded-режима (повторное чтение каталогов) задокументировано в `RPG_UI_PROFILE.md`.
- **Ограничения:** панель в одном `Label` без отдельной вёрстки/адаптивных колонок (TD-14); нет UI выбора/смены экипировки, инвентаря и создания персонажа (TD-44); AC/d20/состояния/заклинания/остальные классы в бою — TD-43; ASI/рост характеристик — TD-42; враги линейны — TD-22; в degraded-режиме каталоги перечитываются при каждом обновлении панели.
- **Следующий этап:** расширение боевой адаптации (TD-43), инвентарь/расходники/UI экипировки (TD-44) или баланс/прогрессия (TD-42) по приоритету ITDS.

---

## Шаблон записи

```markdown
## YYYY-MM-DD — <название этапа>

- **Ветка/PR:**
- **Сделано:**
- **Проверено:**
- **Осталось:**
- **Следующий этап:**
```
