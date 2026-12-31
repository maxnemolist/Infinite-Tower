# TECHNICAL_DEBT — реестр технического долга INFINITE TOWER

**Обновлено:** 2026-12-31.  
**Источник:** `docs/AUDIT_REPORT.md`, `docs/P01_REVIEW.md`, фактическая проверка кода на ветке `feature/project-bootstrap`.  
**Правило:** статус меняется только после фактического коммита и пройденных проверок.

## Статусы

- **Open** — не исправлено.
- **In progress** — взято в текущий этап.
- **Fixed** — исправлено в коде и покрыто проверкой/тестом.
- **Partial** — исправлено частично, остаток описан.

## Реестр

| ID | Категория | Приоритет | Проблема | Источник | Статус |
|---|---|---|---|---|---|
| TD-01 | Сохранения | P0 | Сохранение во время боя записывает боевые `hp`/`alive` героев | BUG-05 | Fixed: бой работает с копией отряда, профиль не мутирует |
| TD-02 | Архитектура | P0 | `battle_manager.setup()` хранит ссылку на массив профиля и мутирует его | BUG-06 | Fixed: `duplicate(true)` в `setup()` |
| TD-03 | Тестирование | P0 | Нет автотестов боевой системы | BUG-21 | Fixed: `tests/test_battle_manager.gd` |
| TD-04 | Надёжность боя | P0 | Нет ограничения шага `delta`/числа раундов за кадр | BUG-13 | Fixed: clamp `delta` и лимит раундов |
| TD-05 | Надёжность боя | P1 | `setup()`/`start()` сбрасывают состояние не полностью | BUG-14 | Fixed: полный сброс состояния |
| TD-06 | Тестируемость | P1 | Глобальный RNG без seed и внедрения | BUG-15 | Fixed: `RandomNumberGenerator` с seed в конструкторе |
| TD-07 | Логика боя | P1 | Тактический приказ сбрасывается после первого убийства | BUG-12 | Fixed: приказ действует до конца боя; сбрасывается в `setup`/`start` |
| TD-08 | Архитектура | P1 | BBCode-разметка в событиях боевой логики | BUG-08 | Fixed: структурированные события, форматирование в `game.gd` |
| TD-09 | Архитектура | P1 | `game.gd` — god object: UI, профиль, награды, бой, сохранение | BUG-27 | Partial: профиль/сохранение/результаты вынесены в `game_session.gd` и `battle_result_service.gd`; в `game.gd` остались UI, боевой цикл-контроллер и форматирование событий |
| TD-10 | Тестирование | P1 | Нет smoke-теста сценария игры (старт → бой → победа → сохранение → загрузка) | BUG-21, RUNTIME_VALIDATION | Fixed: `tests/test_game_flow.gd` (38 проверок), включая сохранение посреди боя |
| TD-11 | UI/UX | P1 | Отступы `margin_*` заданы у `VBoxContainer` и не работают | BUG-09 | Fixed: корневой `MarginContainer` |
| TD-12 | Производительность | P1 | UI врагов пересоздаётся каждый кадр боя | BUG-10 | Fixed: обновление только по `state_changed`/UI-событиям |
| TD-13 | UI/UX | P1 | Карточки героев не обновляются во время боя | BUG-11 | Fixed: карточки строятся из `battle.party` на `state_changed` |
| TD-14 | UI/UX | P1 | Малые touch-цели, нет scroll/safe area, `aspect=keep` | BUG-20 | Partial: `MarginContainer`, кнопки 48 dp, прокрутка отряда, `aspect="expand"`; safe area и адаптивные колонки остаются |
| TD-15 | Android | P1 | `window/handheld/orientation=1` (Portrait) вместо landscape | BUG-01 | Fixed: `orientation=0` (Landscape), тест `test_project_settings.gd` |
| TD-16 | Данные | P1 | `data/heroes.json` не используется, герои/враги/награды захардкожены | BUG-07 | Partial: герои (`data/heroes.json`), параметры врагов, имена, награды и разбросы (`data/battle_rules.json`) загружаются с валидацией; формулы урона/награды остаются кодом с data-коэффициентами, fallback в коде |
| TD-17 | Данные | P1 | Нет DTO/модели героя и единой нормализации | BUG-16 | Partial: загрузчик контента нормализует поля героя; доменной DTO-модели и единого кодека с `SaveManager` нет |
| TD-18 | Сохранения | P1 | Нет метаданных профиля и миграций версий | BUG-24 | Partial: добавлены `schema_version` и метаданные (`profile_id`, `revision`, `base_revision`, `client_id`, `operation_id`, `updated_at`) с валидацией; legacy v1 без метаданных загружается и при следующем сохранении получает метаданные. Отдельного `SaveRepository` и миграций будущих версий пока нет |
| TD-19 | Архитектура | P1 | Нет целевых слоёв и `SaveRepository`/`InputAdapter` | BUG-23, BUG-26 | Partial: выделены `scripts/application` (`game_session`, `battle_result_service`), `scripts/infrastructure` (загрузчики), `scripts/input/input_adapter.gd` (команды кнопок); нет `SaveRepository`, `presentation` и клавиатурных привязок |
| TD-20 | Жизненный цикл | P2 | Нет сохранения при закрытии/сворачивании и обработки Android Back | BUG-18 | Partial: `_notification` сохраняет игру при `WM_CLOSE_REQUEST`, `APPLICATION_PAUSED`, `WM_GO_BACK_REQUEST`; проверено симуляцией уведомления, на Android-устройстве не проверялось |
| TD-21 | Сборка | P2 | Нет `export_presets.cfg`, иконки, версии, package id | BUG-22 | Partial: игнор убран, presets не созданы; каталог `%APPDATA%/Godot/export_templates` пуст, `ANDROID_HOME`/`ANDROID_SDK_ROOT`/`java` не найдены — для проверяемой сборки нужны export templates и Android SDK/JDK |
| TD-22 | Баланс | P2 | Нет прогрессии героев, враги растут линейно, возможен стенд | BUG-17 | Open |
| TD-23 | Локализация | P2 | Строки захардкожены по-русски, классы в данных — отображаемые имена | BUG-19 | Open |
| TD-24 | Документация | P2 | Расхождения README/SPRINT/AGENTS с фактическим состоянием | BUG-23 | Partial: README обновлён; SPRINT_01/AGENTS требуют сверки статусов |
| TD-25 | Сохранения | P1 | `SaveManager`: `get_error()` после `flush()` ненадёжен в Godot 4.3 | P01-03 | Partial (комментарий, защита чтением) |
| TD-26 | Тестирование | P1 | Нет автотестов загрузчика контента и UI-компонентов | AUDIT | Partial: добавлены тесты загрузчика героев; UI-компоненты покрыты smoke-тестом потока |
| TD-27 | Сохранения | P2 | Остаточные риски атомарности без `fsync`/power-loss | P01_REVIEW §9 | Open (принятый риск) |
| TD-28 | Безопасность | P2 | Нет проверки, что `export_presets.cfg` не содержит секретов при добавлении | AUDIT | Open (процессное) |

## Закрытые пункты (для истории)

| Пункт | Решение | Где подтверждено |
|---|---|---|
| BUG-02, BUG-03, BUG-04, BUG-25 | Атомарное сохранение, backup/rollback, валидация, честный статус в UI | `docs/P01_REVIEW.md`, `tests/test_save_manager.gd` (154 passed) |
| BUG-21 (частично) | Тесты `SaveManager` и тестовый наследник для инъекции сбоев | `tests/` |
| BUG-22 (частично) | `export_presets.cfg` больше не игнорируется | `.gitignore` |

## Приоритет следующего этапа

1. TD-01/TD-02/TD-03 — изоляция боевого состояния и тесты боя.
2. TD-04–TD-08 — надёжность и чистота боевой логики.
3. TD-09/TD-10 — выделение результатов боя и smoke-тест потока.
4. TD-11–TD-15 — UI и платформенные настройки.
5. TD-16–TD-20 — данные, слои, сохранения.
