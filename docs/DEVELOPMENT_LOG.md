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

## Шаблон записи

```markdown
## YYYY-MM-DD — <название этапа>

- **Ветка/PR:**
- **Сделано:**
- **Проверено:**
- **Осталось:**
- **Следующий этап:**
```
