# GITHUB_BOOTSTRAP_REPORT — подготовка репозитория к автономной разработке

**Дата:** 2026-12-31  
**Репозиторий:** `https://github.com/maxnemolist/Infinite-Tower`  
**Базовая ветка:** `main` (`origin/main` = `07d9998583482f3cc0c601f61abe3c860199e9c9`)  
**Рабочая ветка:** `feature/project-bootstrap`  
**Основной коммит:** `5de14e03794daf0986912fedcbfcf6991c859fa7` (`chore(repo): bootstrap project baseline`)  
**Pull Request:** https://github.com/maxnemolist/Infinite-Tower/pull/1 (в `main`, не слит)

---

## 1. Git identity

| Параметр | Значение |
|---|---|
| GitHub-пользователь | `maxnemolist` (`gh api user`) |
| GitHub user id | `45651494` |
| Отображаемое имя | не задано (`name: null`) |
| Локальный `user.name` | `maxnemolist` |
| Локальный `user.email` | `45651494+maxnemolist@users.noreply.github.com` |
| Область настройки | только текущий репозиторий (`git config --local`) |
| Глобальные настройки Git | не изменялись (остались пустыми) |

`gh api user` вернул `email: null`; запрос списка email требует scope `user`, которого нет в текущей авторизации (`repo`, `read:org`, `gist`). Использован стандартный подтверждённый GitHub noreply-адрес вида `<id>+<login>@users.noreply.github.com`. Этот же адрес указан автором всех предыдущих коммитов репозитория. Токены и секреты не выводились и в файлы не записывались.

---

## 2. Аудит рабочего дерева до коммита

`git status` до изменений: 3 изменённых отслеживаемых файла и неотслеживаемые файлы:

| Группа | Файлы | Решение |
|---|---|---|
| Исправления P0.1/P0.1.1 | `scripts/core/save_manager.gd`, `scripts/core/game.gd` | включены в коммит |
| Тесты | `tests/test_save_manager.gd`, `tests/faulty_save_manager.gd` | включены в коммит |
| Техническая документация | `docs/AUDIT_REPORT.md`, `docs/P01_REVIEW.md`, `docs/RUNTIME_VALIDATION.md` | включены в коммит |
| Инструкции агента | `AGENTS.md`, `docs/DEVELOPMENT_WORKFLOW.md` | включены в коммит |
| Локальные инструменты | `Godot_v4.8-stable_win64.exe` | исключён `.gitignore`, не коммитится |
| Генерируемые ресурсы Godot | `*.gd.uid` (5 файлов) | включены в коммит как часть ресурсов проекта |
| Кэш и локальные данные | `.godot/` | исключён `.gitignore`, не коммитится |
| Временные/локальные сохранения | `*.tmp`, `*.bak`, `*.save`, `*.sav`, `save_v1.json*`, `saves/`, `user_data/`, `*.log` | исключены `.gitignore` |

Изменения не удалялись и не перезаписывались. Конфликтов с `origin/main` нет: ветка создана от `origin/main` на ревизии `07d9998`.

---

## 3. Изменения `.gitignore`

- `.godot/`, `.import/`, `.export/` — кэш и генерируемые каталоги Godot исключены.
- `/Godot*.exe`, `/Godot*.pck`, `*.exe` — локальный исполняемый файл Godot и сборки не коммитятся.
- `*.tmp`, `*.bak`, `*.old`, `*.log` — временные файлы, резервные копии и логи исключены.
- `*.save`, `*.sav`, `save_v1.json*`, `saves/`, `user_data/` — локальные сохранения и runtime-данные исключены.
- `*.local`, `.env`, `.env.*` (кроме `!.env.example`) — локальные секреты исключены.
- `export_presets.cfg` больше не игнорируется: это конфигурация проекта; ключи и пароли подписи должны храниться вне репозитория.
- `.uid` не игнорируются: файлы `*.gd.uid`, сгенерированные Godot 4.8, являются частью ресурсов и отслеживаются для стабильных ссылок.
- Важные исходники, данные и тесты (`scripts/`, `data/`, `tests/`, `docs/`, `scenes/`) не затронуты.

---

## 4. Включённые файлы (основной коммит `5de14e0`)

```text
.gitignore
AGENTS.md
docs/AUDIT_REPORT.md
docs/DEVELOPMENT_WORKFLOW.md
docs/P01_REVIEW.md
docs/RUNTIME_VALIDATION.md
scripts/combat/battle_manager.gd.uid
scripts/core/game.gd
scripts/core/game.gd.uid
scripts/core/save_manager.gd
scripts/core/save_manager.gd.uid
tests/faulty_save_manager.gd
tests/faulty_save_manager.gd.uid
tests/test_save_manager.gd
tests/test_save_manager.gd.uid
```

Итого: 15 файлов, `+2111 / -31`, удалений нет, бинарных файлов нет.

Отдельным коммитом после создания PR в ту же ветку добавлены:

```text
docs/GITHUB_BOOTSTRAP_REPORT.md
docs/DEVELOPMENT_WORKFLOW.md (актуализация раздела 8 после bootstrap)
```

---

## 5. Проверки перед публикацией

| Проверка | Команда | Результат |
|---|---|---|
| Сканирование на секреты | поиск токенов/ключей/паролей по файлам (кроме `.git/`, `.godot/`, `.exe`) | совпадений нет |
| Автотесты `SaveManager` | `Godot_v4.8-stable_win64.exe --headless --path . --script res://tests/test_save_manager.gd` | `SaveManager tests: 154 passed, 0 failed`, exit code 0 |
| Headless-загрузка сцены | `Godot_v4.8-stable_win64.exe --headless --path . --quit-after 10` | exit code 0, ошибок загрузки нет |
| Состав изменений | `git diff --cached --stat`, `git status --short` | только 15 намеренных файлов; `.godot/` и `Godot_v4.8-stable_win64.exe` ignored |
| Удаления | `git diff 07d9998..HEAD --name-status` | строк с `D` нет |
| `git diff --cached --check` | проверка пробелов | замечания только о trailing whitespace в Markdown-отчётах (жёсткие переносы строк, не код) |

Ожидаемые `ERROR`/`WARNING` в выводе тестов (инъекция отказов, повреждённые сохранения, невалидные структуры) не являются падением: итог `154 passed, 0 failed`, exit code 0. Реальный `user://save_v1.json` тестами не затрагивается.

---

## 6. Публикация

- Ветка `feature/project-bootstrap` отправлена в `origin` (`git push -u origin feature/project-bootstrap`).
- Создан Pull Request #1 в `main`: https://github.com/maxnemolist/Infinite-Tower/pull/1
- PR не слит; слияние выполняется после review.
- В описание PR включены: что изменено, исправленные проблемы, тесты, оставшиеся ограничения.

---

## 7. Что осталось за пределами коммита

- `Godot_v4.8-stable_win64.exe` — остаётся локально в корне, исключён `.gitignore`, в Git не добавлен.
- `.godot/` — кэш редактора, исключён `.gitignore`.
- `export_presets.cfg` — не создавался; Windows/Android export presets, иконка и подпись остаются отдельной задачей (BUG-22).
- Игровые механики и `project.godot` не изменялись; новые механики не начинались.
- Открытые пункты аудита: BUG-01 (`orientation=1`, portrait), BUG-05/BUG-06 (сохранение и мутация профиля в бою), BUG-07/BUG-08 (хардкод и BBCode), BUG-09–BUG-20, BUG-23, BUG-24, BUG-26, BUG-27.
- Автотесты боя, загрузчика контента и smoke-теста сцены отсутствуют; Android SDK/JDK, export templates и проверка на устройстве не выполнялись.
- Ручное интерактивное прохождение в графическом режиме в рамках bootstrap не выполнялось.
- Pull Request не слит; ветка `main` не изменялась.
