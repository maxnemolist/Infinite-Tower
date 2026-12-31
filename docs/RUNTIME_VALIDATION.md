# RUNTIME_VALIDATION — проверка проекта на Windows

**Дата:** 2026-12-31  
**Проект:** `D:\project\Infinite-Tower` (INFINITE TOWER: Summoner's Path)  
**Задача:** организовать фактический запуск и проверку P0.1/P0.1.1 на Windows.

---

## 1. Окружение

| Параметр | Значение |
|---|---|
| ОС | Windows 11 Pro, версия `10.0.26300`, сборка `26300`, 64-bit |
| Godot в `PATH` | отсутствует (`Get-Command godot, godot4` — не найдено) |
| Исполняемый файл | `D:\project\Infinite-Tower\Godot_v4.8-stable_win64.exe` (найден в корне проекта до начала проверки) |
| Размер / file version | 159 709 848 байт / `4.8` |
| Цифровая подпись | `Valid`, `CN=Prehensile Tales B.V., O=Prehensile Tales B.V., L=Uitgeest, S=Noord Holland, C=NL` |
| Вывод `--version` | `4.8.stable.official.6b1d9928d` |
| Источник | официальный дистрибутив Godot 4.x Standard для Windows; страница `https://godotengine.org/download/windows/` доступна (HTTP 200) |
| Действия с системой | ничего не устанавливалось, `PATH` и настройки Windows не изменялись, сторонние сборки не использовались |

**Способ получения:** скачивание не потребовалось — официальный подписанный исполняемый файл Godot 4.8 уже находился в корне проекта. Все запуски выполнялись по полному пути к этому файлу; в `PATH` он не добавлялся.

**Примечание:** после импорта в корне проекта также появились неотслеживаемые git файлы `.uid` (`scripts/combat/battle_manager.gd.uid`, `scripts/core/game.gd.uid`, `scripts/core/save_manager.gd.uid`) и каталог `.godot/` (он в `.gitignore`). Они не удалялись.

---

## 2. Импорт проекта (headless)

Команда:

```powershell
& .\Godot_v4.8-stable_win64.exe --headless --path . --import
```

**Результат:** `EXIT_CODE=0`. Выполнены этапы `first_scan_filesystem`, `update_scripts_classes`, `loading_editor_layout`; ошибок и предупреждений импорта в выводе нет. Создан каталог `.godot/` (игнорируется git) и `.uid`-файлы рядом со скриптами.

---

## 3. Проверка синтаксиса GDScript

Команда для каждого файла:

```powershell
& .\Godot_v4.8-stable_win64.exe --headless --path . --check-only --script <res://путь>
```

### Первый прогон — найдена ошибка

```
SCRIPT ERROR: Parse Error: Cannot infer the type of "archived_path" variable because the value doesn't have a set type.
   at: GDScript::reload (res://tests/test_save_manager.gd:273)
SCRIPT ERROR: Parse Error: Cannot infer the type of "archived_path" variable because the value doesn't have a set type.
   at: GDScript::reload (res://tests/test_save_manager.gd:384)
ERROR: Failed to load script "res://tests/test_save_manager.gd" with error "Parse error".
EXIT_CODE=1
```

**Причина:** `var archived_path := manager.last_archived_path` — тип свойства `manager` не выводится компилятором GDScript 4.8 через `:=`.  
**Исправление в рамках P0.1:** в `tests/test_save_manager.gd:273` и `:384` указан явный тип:

```gdscript
var archived_path: String = manager.last_archived_path
```

### Повторный прогон после исправления

| Скрипт | Результат |
|---|---|
| `res://scripts/core/game.gd` | `EXIT_CODE=0` |
| `res://scripts/combat/battle_manager.gd` | `EXIT_CODE=0` |
| `res://scripts/core/save_manager.gd` | `EXIT_CODE=0` |
| `res://tests/test_save_manager.gd` | `EXIT_CODE=0` |
| `res://tests/faulty_save_manager.gd` | `EXIT_CODE=0` |

Ошибок и предупреждений парсинга после исправления нет.

---

## 4. Тесты `SaveManager`

Команда:

```powershell
& .\Godot_v4.8-stable_win64.exe --headless --path . --script res://tests/test_save_manager.gd
```

**Фактический результат:**

```
SaveManager tests: 154 passed, 0 failed
EXIT_CODE=0
```

Тест `tests/test_save_manager.gd` содержит 17 групп проверок, включая новые сценарии P01-фикса: ротация существующего `.bak`, отказ копирования `.bak.tmp`, отказ rename `.bak` с удалением и без удаления destination, отказ rename main с восстановлением из `.bak`.

### Тестовый наследник `faulty_save_manager.gd`

- Синтаксическая проверка: `EXIT_CODE=0`.
- Используется в тестах `_test_backup_copy_failure_preserves_previous_files`, `_test_backup_rename_failure_removes_destination_restores_backup`, `_test_backup_rename_failure_keeps_existing_backup`, `_test_main_rename_failure_restores_main_from_backup` (через `_new_failing_manager()`).
- В выводе тестов присутствуют ожидаемые `ERROR` из `save_manager.gd:87, 306, 318` и `save_game:66` — это срабатывание инъекции отказа в наследнике и штатная обработка ошибок, а не падение тестов.
- Итог: инъекция отказа копирования и rename работает, `154 passed, 0 failed`.

### Ошибки и предупреждения в выводе тестов

Все сообщения ниже — **ожидаемые**, вызваны негативными сценариями (намеренные сбои копирования/rename, невалидные сохранения, ошибка записи в отсутствующий каталог), и не привели к падению:

- `ERROR` (8 сообщений): `Не удалось создать резервную копию...`, `Unable to replace ... previous file restored/kept`, `Не удалось заменить файл сохранения (код 1)`, `Save validation failed: список героев пуст`, `Не удалось открыть временный файл для записи (код 7)`.
- `WARNING`: `Primary save is missing; loaded backup.`, `Save file is damaged; loaded backup.`, `Save file is invalid: ...` (различные причины невалидной структуры/JSON), `Unsupported save version 2.` — соответствуют проверкам восстановления из `.bak`, повреждённых и несовместимых файлов.
- Неожиданных ошибок/предупреждений нет.

### Изоляция пользовательского сохранения

- Каталог пользователя: `C:\Users\Макс\AppData\Roaming\Godot\app_userdata\Infinite Tower- Summoner's Path`.
- До запуска тестов: `save_v1.json` и `save_v1.json.bak` в корне этого каталога отсутствуют; была только служебная папка `logs`/`objectdb_snapshots`.
- Тесты работают только с `user://save_manager_tests/save_v1.json`.
- После запуска тестов: `save_v1.json` и `.bak` в корне пользовательского каталога по-прежнему отсутствуют; в `user://save_manager_tests/` — **0 файлов** (временные и архивные файлы вычищены).
- В тестовом harness (раздел 5) дополнительно проверялось `FileAccess.file_exists("user://save_v1.json")` до и после — состояние не изменилось.

---

## 5. Проверка запуска игры

### 5.1. Headless-загрузка основной сцены

```powershell
& .\Godot_v4.8-stable_win64.exe --headless --path . --quit-after 10
```

**Результат:** `EXIT_CODE=0`, в выводе только строка версии Godot; ошибок загрузки ресурсов/скриптов и runtime-ошибок нет.

### 5.2. Обычный (графический) запуск

```powershell
& .\Godot_v4.8-stable_win64.exe --path .
```

**Результат:**
- процесс оставался жив; окно создано: `Infinite Tower: Summoner's Path (DEBUG)`;
- stdout:

```
Godot Engine v4.8.stable.official.6b1d9928d - https://godotengine.org
OpenGL API 3.3.0 NVIDIA 610.88 - Compatibility - Using Device: NVIDIA - NVIDIA GeForce RTX 2060 SUPER
```

- stderr пустой; ошибок загрузки ресурсов/скриптов нет;
- процесс был остановлен агентом после проверки (не пользователем);
- снят скриншот окна (временный файл `C:\Users\Макс\AppData\Local\Temp\opencode\it_gui_20261231_081028.png`): виден экран с заголовком «INFINITE TOWER / SUMMONER'S PATH», статусом «Этаж 1 • Золото 100», пятью героями (Рейн, Лира, Элвин, Мира, Бран), панелью «ПОЛЕ СРАЖЕНИЯ» с подсказкой, пятью кнопками («Начать бой», «Пауза», «Скорость: x1», «Тактический приказ», «Сохранить»). Визуально UI работоспособен на 1280×720.

### 5.3. Автоматизированный игровой сценарий (headless)

Временный harness (вне репозитория, `C:\Users\Макс\AppData\Local\Temp\opencode\it_runtime_smoke.gd`) запускался командой:

```powershell
& .\Godot_v4.8-stable_win64.exe --headless --path . --script C:\Users\Макс\AppData\Local\Temp\opencode\it_runtime_smoke.gd
```

Harness подменял `game.save_manager.save_path` на изолированный `user://save_manager_tests/runtime_smoke_save.json` до добавления сцены в дерево, поэтому реальное сохранение не затрагивалось.

**Результат:** `22 PASS`, `0 FAIL`, `RUNTIME_SMOKE_OK rounds=3`, `EXIT_CODE=0`.

Проверенные шаги:
- старт без сохранения: 5 героев, этаж 1, золото 100, бой не идёт;
- `_on_start_battle()`: бой запущен, 3 врага на этаже 1, кнопка «Начать бой» заблокирована;
- пауза/продолжение: `battle.paused`, текст кнопки «Продолжить»/«Пауза»;
- скорость x1 → x2 → x1;
- тактический приказ: `focus_order == true`;
- урон врагам нанесён, бой завершился за 3 раунда;
- победа: этаж 2, золото 135 (100 + 30 + 5), кнопка старта разблокирована, герои восстановлены;
- автосохранение создано в изолированном пути;
- повторный экземпляр сцены загрузил 5 героев, этаж 2 и золото 135 без предупреждений;
- наличие реального `user://save_v1.json` не изменилось; тестовые файлы удалены после прогона.

**Ограничение harness:** использованы прямые вызовы методов `_on_*` и `battle.advance(0.9)` в headless-режиме, без реальных кликов мышью и без ожидания `_process`-таймеров. Интерактивное прохождение через UI остаётся ручной проверкой.

---

## 6. Что выполнено фактически, а что осталось ручным

| Проверка | Статус |
|---|---|
| Определение версии Windows, проверка PATH | **Выполнено фактически** |
| Получение/проверка исполняемого файла Godot | **Выполнено фактически** (файл уже был в проекте, подпись проверена) |
| Headless-импорт проекта | **Выполнено фактически**, exit 0 |
| Синтаксис всех 5 GDScript-файлов | **Выполнено фактически**; ошибка теста найдена и исправлена, повторно exit 0 |
| `tests/test_save_manager.gd` | **Выполнено фактически**: 154 passed, 0 failed |
| Наследник `faulty_save_manager.gd` | **Выполнено фактически** (syntax check + инъекции в тестах) |
| Изоляция реального сохранения | **Выполнено фактически** (проверка каталога до/после) |
| Headless-загрузка основной сцены | **Выполнено фактически**, exit 0 |
| Обычный графический запуск | **Выполнено фактически**, окно открыто, ошибок нет, процесс остановлен агентом |
| Автоматизированный сценарий боя/победы/сохранения/перезагрузки | **Выполнено фактически** (headless harness, 22/22 PASS) |
| Ручное интерактивное прохождение мышью/с клавиатуры | **Осталось ручным** (см. ниже) |
| Проверка на Android | Не выполнялась (вне задачи) |

---

## 7. Инструкция для ручной проверки в графическом режиме

1. Открыть PowerShell в `D:\project\Infinite-Tower` и выполнить:

```powershell
& .\Godot_v4.8-stable_win64.exe --path .
```

2. Убедиться, что открылось окно `Infinite Tower: Summoner's Path (DEBUG)` с 5 героями, «Этаж 1 • Золото 100», панелью боя и кнопками управления. (Примечание: реальный `save_v1.json` сейчас отсутствует; если он уже создан вами ранее, стартовые значения будут из него.)
3. Нажать «Начать бой»: должны появиться 3 врага, пойти раунды, в журнале — записи атак, кнопка «Начать бой» станет неактивной.
4. Нажать «Пауза» — бой должен остановиться, текст кнопки смениться на «Продолжить»; нажать снова для продолжения.
5. Нажать «Скорость: x1» — должно стать «Скорость: x2», бой ускорится; нажать ещё раз для возврата x1.
6. Нажать «Тактический приказ» — в журнале появится сообщение о сосредоточении атак на первой доступной цели.
7. Дождаться победы: в журнале «Победа! Получено золото. Открыт следующий этаж.» и «Прогресс сохранён.»; статус должен стать «Этаж 2 • Золото 135».
8. Проверить наличие файла:

```powershell
Get-ChildItem "$env:APPDATA\Godot\app_userdata\Infinite Tower- Summoner's Path\save_v1.json*"
```

9. Закрыть окно игры и запустить её снова той же командой; должны загрузиться этаж 2 и золото 135, предупреждений в журнале быть не должно.
10. Дополнительно можно нажать «Сохранить» ещё раз (появится `.bak`) и проверить восстановление из `.bak`/архивирование повреждённого файла по инструкции из `docs/AUDIT_REPORT.md`.

---

## 8. Изменённые и созданные файлы по итогам проверки

- `tests/test_save_manager.gd` — исправлены две строки (`:273`, `:384`): явная типизация `archived_path: String` для совместимости с GDScript 4.8.
- `docs/RUNTIME_VALIDATION.md` — этот отчёт (новый файл).
- Сгенерировано Godot (не изменялось вручную): `.godot/`, `scripts/combat/battle_manager.gd.uid`, `scripts/core/game.gd.uid`, `scripts/core/save_manager.gd.uid`; логи в `%APPDATA%\Godot\app_userdata\Infinite Tower- Summoner's Path\logs\`.
- Временные файлы проверки (вне репозитория): `C:\Users\Макс\AppData\Local\Temp\opencode\it_gui_*.png`, `it_gui_*_out.txt`, `it_gui_*_err.txt`, `it_runtime_smoke.gd`.
- Игровая логика, UI, структура героев, Android-настройки и `project.godot` не изменялись.
