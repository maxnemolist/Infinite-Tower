# P01_REVIEW — технический review реализации P0.1

**Дата:** 2026-12-31  
**Область review:** `scripts/core/save_manager.gd`, `scripts/core/game.gd` (функции загрузки/сохранения), `tests/test_save_manager.gd`.  
**Метод:** статический разбор кода + сверка используемых API с документацией Godot 4.3 и исходниками Godot 4.3 (`core/io/json.cpp`, `core/io/dir_access.cpp`, `drivers/windows/dir_access_windows.cpp`, `drivers/{windows,unix}/file_access_*.cpp`, `core/io/file_access.cpp`, `platform/windows/os_windows.cpp`).  
**Запуск не выполнялся:** Godot в среде отсутствует (`GODOT_AND_LINTERS_NOT_FOUND`), поэтому ниже нет утверждений о подтверждённой работе кода. Всё, что помечено «ожидается» или «по исходникам», требует проверки запуском.

---

## Статус исправлений (обновление от 2026-12-31)

Исправления внесены по итогам review; **Godot не запускался, тесты не выполнялись**, поэтому статус «исправлено» означает готовность кода и тестов к проверке, а не подтверждённый результат.

| Пункт | Статус | Что изменено |
|---|---|---|
| P01-01 | **Исправлено (статически)** | `tests/test_save_manager.gd`: архив разбирается через `JSON.parse_string()`, проверяется `int(archived_dict["version"]) == 2` — форматирование JSON больше не важно |
| P01-02 | **Исправлено (статически)** | `scripts/core/save_manager.gd`: `_replace_file_copy()` копирует в `to + ".tmp"`, проверяет копию через `_read_file()`, сохраняет старый файл в `to + ".old"` как rollback, затем заменяет цель через `_rename_file()`; при сбое старый файл остаётся/восстанавливается; временные файлы удаляются, когда это безопасно |
| P01-03 | **Принято как ограничение API + комментарий** | `scripts/core/save_manager.gd`: добавлен комментарий, что `get_error()` после `flush()` в Godot 4.3 может остаться `OK`; основной контроль целостности — обязательная проверка чтением `.tmp` (без изменения поведения) |
| P01-04 | **Частично исправлено (статически)** | Добавлена обёртка `_rename_file()` в `SaveManager` и тестовый наследник `tests/faulty_save_manager.gd` (override `_copy_file`/`_rename_file`); добавлены тесты ротации `.bak`, отказа копирования, отказа rename с удалением и без удаления destination, отказа rename main с восстановлением из `.bak`. Не покрыты: отказ `_remove_file()`, отказ восстановления rollback, отказ записи на реальном переполнении диска |
| P01-05 | **Исправлено (статически)** | `tests/test_save_manager.gd`: проверяется ошибка создания тестового каталога, ошибки удаления в `_cleanup()` фиксируются как FAIL, `_write_raw()` проверяет `FileAccess.open() == null` и сообщает ошибку открытия |

**Изменённые файлы (P01-fix):**
- `scripts/core/save_manager.gd`
- `tests/test_save_manager.gd`
- `tests/faulty_save_manager.gd` (новый)
- `docs/P01_REVIEW.md` (этот файл)

**Команда для запуска тестов (при установленном Godot 4.3+ в `PATH`):**

```powershell
godot --headless --path . --script res://tests/test_save_manager.gd
```

Ожидаемый результат: `SaveManager tests: N passed, 0 failed`, код возврата 0. **Фактически не проверено из-за отсутствия Godot.**

---

## 1. Итог

Реализация P0.1 в целом совместима с API Godot 4.3: используемые методы `FileAccess`/`DirAccess` существуют, сигнатуры вызовов корректны, преобразование JSON → `Array[Dictionary]` выполнено безопасно, `user://`-пути и имена архивов на Windows корректны. Логика атомарного сохранения защищает предыдущий рабочий сейв на всех разобранных сбоях, **но**:

1. **Найден гарантированный сбой теста** (`tests/test_save_manager.gd:266`): проверка архивированного содержимого ищет `"version": 2` с пробелом, тогда как `JSON.stringify()` без `indent` в Godot 4.3 даёт `"version":2` без пробела. При запуске тест завершится с `FAIL` и кодом возврата 1.
2. **Ротация `.bak` неатомарна** (`save_manager.gd:270-274`): старый `.bak` удаляется до копирования нового. При сбое копирования предыдущий рабочий сейв (main) не теряется, но резервная копия предыдущего поколения теряется/остаётся частичной.
3. **Проверка ошибки записи через `flush()` + `get_error()` ненадёжна** (`save_manager.gd:43-51`): в Godot 4.3 `store_buffer()`/`flush()` не обновляют `last_error` при неудачном `fwrite`/`fflush`. От потери данных спасает последующая проверка чтением `.tmp` (`:52-57`), но ветка `write_error != OK` сама по себе может не сработать.
4. **Нет тестов инъекции сбоев** на промежуточных этапах (сбой копирования `.bak`, удаления main, `rename`, восстановления): покрыт только отказ открытия `.tmp`.
5. Тестовые хелперы игнорируют ошибки создания каталога/записи (`tests/test_save_manager.gd:11, 51-53`).

---

## 2. Проверка API Godot 4.3

| API | Где используется | Проверка | Вывод |
|---|---|---|---|
| `FileAccess.open(path, FileAccess.READ/WRITE)` | `save_manager.gd:38, 241`; тесты `:51, 288` | Есть в 4.3; `WRITE` создаёт/усекает файл, но **не создаёт родительский каталог** | Корректно; тест `write error` (отсутствующий каталог) обоснован |
| `FileAccess.get_open_error()` (static) | `save_manager.gd:40, 243` | Есть; возвращает результат последнего `open` в текущем потоке | Корректно |
| `FileAccess.store_string()` | `save_manager.gd:43`, тесты `:52` | `void store_string(String)`; при ошибке `fwrite` в 4.3 не гарантирует обновление `last_error` | Вызов корректен, но см. P01-03 |
| `FileAccess.flush()` | `save_manager.gd:44` | `void flush()`; в 4.3 возврат `fflush()` не проверяется и `last_error` не меняет | См. P01-03 |
| `FileAccess.get_error()` | `save_manager.gd:45` | Есть; возвращает `last_error` | Может остаться `OK` после сбоя записи, см. P01-03 |
| `FileAccess.close()` | `save_manager.gd:46, 245`; тесты `:53` | Есть | Корректно |
| `FileAccess.get_as_text()` | `save_manager.gd:244` | Есть | Корректно |
| `FileAccess.file_exists()` | `save_manager.gd:58, 239, 271, 277, 286, 291` | Есть; работает с `user://` | Корректно |
| `FileAccess.get_file_as_string()` | тест `:265` | Есть; при ошибке вернёт пустую строку | Корректно |
| `DirAccess.copy_absolute(from, to)` (static) | `save_manager.gd:264` | Есть в 4.3; принимает абсолютные пути, включая `res://`/`user://`; внутри сам вызывает `globalize_path`; существующий dest перезаписывается | Вызов с уже глобализованным путём корректен; повторная глобализация абсолютного пути — no-op |
| `DirAccess.rename_absolute(from, to)` (static) | `save_manager.gd:79` | Есть; в Windows-реализации при существующем dest сначала удаляет его, затем `_wrename` | Код сам удаляет main до вызова — безопасно, но создаёт окно, закрытое восстановлением из `.bak` |
| `DirAccess.remove_absolute(path)` (static) | `save_manager.gd:279`; тесты `:48, 147` | Есть; принимает абсолютные пути | Корректно |
| `DirAccess.make_dir_recursive_absolute(path)` (static) | тест `:11` | Есть | Корректно, но результат не проверяется (P01-05) |
| `DirAccess.open()` / `get_files()` | тест `:43, 46` | Есть | Корректно |
| `JSON.new().parse()` / `.data` | `save_manager.gd:248-252` | Есть | Корректно |
| `JSON.stringify(value, indent)` | `save_manager.gd:43`, тест `:241, 257` | В 4.3 `colon = ":"`; пробел после `:` добавляется только при непустом `indent` | **См. P01-01** |
| `ProjectSettings.globalize_path()` | `save_manager.gd:261`; тесты `:48, 147` | Есть; `user://` → абсолютный путь ОС | Корректно |
| `Time.get_datetime_string_from_system()` | `save_manager.gd:288` | Есть; формат `YYYY-MM-DDTHH:MM:SS`; `:` заменяются на `-` | Корректно для имён файлов Windows |
| `SceneTree._init()` + `quit(code)` | тест `:1, 10-16` | Штатный шаблон запуска `--script` (документация Godot 4.3, `extends SceneTree`, `func _init()`, `quit()`) | Совместимо; см. раздел 6 |

---

## 3. Найденные проблемы

### P01-01 · High · Тест гарантированно падает из-за формата `JSON.stringify()`

**Файл:** `tests/test_save_manager.gd:257`, `tests/test_save_manager.gd:265-266`

```gdscript
_write_raw(JSON.stringify(payload))                    # строка 257, indent по умолчанию ""
...
var archived_text := FileAccess.get_file_as_string(manager.last_archived_path)
_check(archived_text.contains("\"version\": 2"), "...") # строка 266
```

**Причина:** в Godot 4.3 (`core/io/json.cpp`, `JSON::_stringify`) двоеточие инициализируется как `":"`, и `colon += " "` выполняется только если `!p_indent.is_empty()`. Вызов `JSON.stringify(payload)` без `indent` даёт компактную строку `{"floor":5,"gold":500,...,"version":2}` — без пробела после двоеточия. Проверка `contains("\"version\": 2")` вернёт `false`, `_test_unsupported_version_is_preserved` напечатает `FAIL` и тест завершится с кодом 1. (Боевой `save_manager.gd:43` использует `indent = "\t"`, там пробел есть, поэтому сам формат сохранения не страдает.)

**Рекомендуемое исправление:** не проверять форматирование строки, а разобрать архив:

```gdscript
var archived_data: Variant = JSON.parse_string(archived_text)
_check(typeof(archived_data) == TYPE_DICTIONARY and int(archived_data.get("version", 0)) == 2, "...")
```

Либо проверять `archived_text.contains("\"version\":2")`, либо писать исходный JSON с пробелом. Первый вариант устойчивее.

**Статус:** исправлено в `tests/test_save_manager.gd:376-382` — используется `JSON.parse_string()` и проверка `archived_version == 2`.

---

### P01-02 · Medium · Ротация `.bak` удаляет старую резервную копию до успешной новой

**Файл:** `scripts/core/save_manager.gd:61`, `scripts/core/save_manager.gd:270-274`

```gdscript
if not _replace_file_copy(save_path, save_path + BACKUP_SUFFIX):

func _replace_file_copy(from_path: String, to_path: String) -> bool:
    if FileAccess.file_exists(to_path):
        if not _remove_file(to_path):
            return false
    return _copy_file(from_path, to_path)
```

**Причина:** при существующем `.bak` сначала вызывается `_remove_file(.bak)`, и только потом `copy_absolute(main → .bak)`. Если копирование сорвалось (диск полон, I/O-ошибка, процесс убит) или приложение упало между удалением и копированием:

- main остаётся валидным (последний рабочий сейв не теряется);
- старый `.bak` уже удалён, новый отсутствует или частичен — резервная копия предыдущего поколения потеряна;
- `save_game()` вернёт `false`, temp будет удалён.

Документация Godot 4.3 подтверждает, что `DirAccess.copy_absolute()` сама перезаписывает существующий dest; предварительное удаление не требуется. Тем не менее и прямая перезапись неатомарна.

**Рекомендуемое исправление:** ротацию `.bak` делать через временный файл: `copy_absolute(main → save_path + ".bak.tmp")`, затем `rename_absolute(.bak.tmp → .bak)` (на Windows `DirAccessWindows::rename` сам удаляет существующий dest, на POSIX `rename` атомарен). Либо как минимум не удалять `.bak` вручную до копирования. Риск ограничен потерей резервного поколения, а не main, поэтому severity Medium, а не Critical.

**Статус:** исправлено в `scripts/core/save_manager.gd:275-322`. Новая `_replace_file_copy()`:
1. удаляет только устаревший `to + ".tmp"` (не `.bak`);
2. копирует источник в `to + ".tmp"` и проверяет его `_read_file()` (статус `LOAD_OK`);
3. если целевой файл существует, копирует его в `to + ".old"` как rollback, не удаляя цель;
4. заменяет цель через `_rename_file(temp → to)`;
5. при успехе удаляет `.old`, при ошибке сохраняет/восстанавливает старую цель и удаляет `.tmp`, если восстановление успешно; если восстановить не удалось, `.old` и `.tmp` не удаляются.

Учтён Windows-нюанс: `DirAccessWindows::rename()` удаляет существующий dest до `_wrename`; если `_wrename` упадёт после удаления, rollback `.old` восстанавливает предыдущий `.bak`.

---

### P01-03 · Medium (смягчено проверкой чтением) · `get_error()` после `flush()` не ловит ошибку записи в Godot 4.3

**Файл:** `scripts/core/save_manager.gd:43-51`

```gdscript
file.store_string(JSON.stringify(payload, "\t"))
file.flush()
var write_error := file.get_error()
file.close()
if write_error != OK:
    _remove_file(temp_path)
    ...
    return false
```

**Причина (по исходникам Godot 4.3):**
- `FileAccessWindows::store_buffer()` / `FileAccessUnix::store_buffer()` используют `ERR_FAIL_COND(fwrite(...) != length)` и не присваивают `last_error = ERR_FILE_CANT_WRITE`;
- `FileAccessWindows::flush()` / `FileAccessUnix::flush()` вызывают `fflush(f)` без проверки результата и без изменения `last_error`;
- `get_error()` просто возвращает `last_error`, который после успешного `open` остаётся `OK`.

Поэтому при переполнении диска/сбое `fwrite` ветка `if write_error != OK` может не выполниться. **От реальной потери данных защищает следующая строка** — `verification := _read_file(temp_path)` (`:52-57`): усечённый/пустой/недописанный `.tmp` не пройдёт `JSON.parse` или валидацию, после чего temp удаляется и main/backup не трогаются. Однако:
- сообщение об ошибке будет более общим («не прошёл проверку»), а не про запись;
- если сбой проявится только при сбросе кэшей ОС/питании, проверка чтения из кэша может этого не увидеть;
- код создаёт впечатление, что `write_error` надёжно детектирует сбой записи.

**Рекомендуемое исправление:** считать проверку чтением `.tmp` основным контролем (уже есть), добавить комментарий о ненадёжности `get_error()` в 4.3; при желании проверять `FileAccess.get_length()` / ожидаемую длину или перечитывать temp с проверкой. Не удалять проверку `get_error()` (она не вредит), но не полагаться на неё.

**Статус:** поведение сохранено (проверка чтением `.tmp` уже была основным контролем); в `scripts/core/save_manager.gd:43-44` добавлен комментарий об ограничении `get_error()` в Godot 4.3. Остаточный риск: сбой, не проявившийся при чтении из кэша ОС (например, отложенная ошибка записи на диск), этой проверкой не обнаруживается.

---

### P01-04 · Medium (тестовый долг) · Нет инъекции сбоев на этапах атомарного сохранения

**Файл:** `tests/test_save_manager.gd:286-307` (и весь файл); `scripts/core/save_manager.gd:58-86`, `263-296`

**Причина:** тесты покрывают только:
- отказ открытия `.tmp` из-за отсутствующего каталога (`:286-292`);
- невалидное состояние до записи (`:274-284`);
- логические сценарии backup/corrupt/unsupported.

Не покрыты сбои:
- `copy_absolute(main → .bak)` (сейчас ещё и с удалением `.bak` — P01-02);
- `remove(.bak)` / `remove(main)` / `remove(.tmp)`;
- `rename_absolute(.tmp → main)`;
- восстановление `backup → main` после неудачного `rename`;
- падение процесса между удалением main и `rename` (можно эмулировать вручную: удалить main при существующем `.bak` и вызвать `load_game()`).

Причина отсутствия тестов — прямые вызовы статических `FileAccess`/`DirAccess` внутри `SaveManager`, без точки внедрения файловых операций.

**Рекомендуемое исправление:** после исправления P01-01 добавить минимальный seam (например, переопределяемые Callable/обёртка файловых операций) или хотя бы ручной чек-лист сценариев из раздела 5. Без этого регрессия по этапам сохранения не ловится автоматически.

**Статус:** частично исправлено.
- Минимальный seam: в `SaveManager` добавлена обёртка `_rename_file()` (`scripts/core/save_manager.gd:272-273`), используемая и в `save_game()`, и в `_replace_file_copy()`. Отдельного hook-кода в production-классе нет.
- `tests/faulty_save_manager.gd` — тестовый наследник `SaveManager`, переопределяющий `_copy_file()` и `_rename_file()` для точечной инъекции отказа (по суффиксу целевого пути, с опциональным удалением destination при отказе rename).
- Добавлены тесты: `_test_backup_rotation_replaces_existing_backup` (`tests/test_save_manager.gd:166`), `_test_backup_copy_failure_preserves_previous_files` (`:180`), `_test_backup_rename_failure_removes_destination_restores_backup` (`:197`), `_test_backup_rename_failure_keeps_existing_backup` (`:216`), `_test_main_rename_failure_restores_main_from_backup` (`:234`).
- Остаётся не покрытым: отказ `_remove_file()` на разных шагах, отказ восстановления rollback (двойной сбой rename), реальный диск-full/short write, отказ архивирования повреждённого файла.

---

### P01-05 · Low · Тестовые хелперы игнорируют ошибки I/O

**Файл:** `tests/test_save_manager.gd:10-12`, `tests/test_save_manager.gd:50-53`

```gdscript
DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_test_dir))
...
func _write_raw(text: String) -> void:
    var file := FileAccess.open(_base_path, FileAccess.WRITE)
    file.store_string(text)
    file.close()
```

**Причина:** результат `make_dir_recursive_absolute` не проверяется; при `FileAccess.open(...) == null` (например, каталог не создан, нет прав, блокировка антивирусом) произойдёт ошибка «null instance» на `file.store_string`, и тест упадёт неинформативно.

**Рекомендуемое исправление:** проверять `Error` от `make_dir_recursive_absolute`; в `_write_raw` проверять `file == null`, при ошибке увеличивать `_failed`/печатать `FileAccess.get_open_error()` и прерывать сценарий; очищать/создавать каталог безопасно.

**Статус:** исправлено (`tests/test_save_manager.gd:11-16, 57-76`): ошибка создания каталога завершает тест с кодом 1; ошибки удаления в `_cleanup()` фиксируются как FAIL; `_write_raw()` возвращает `bool` и при `FileAccess.open() == null` печатает ошибку открытия и увеличивает `_failed`.

---

## 4. Проверка типизации `Array[Dictionary]`, `Variant` и `Dictionary`

| Место | Код | Вывод |
|---|---|---|
| `save_manager.gd:152-166` | `typeof(raw_heroes) != TYPE_ARRAY` → `var raw_heroes_array: Array = raw_heroes` → `normalized_heroes: Array[Dictionary] = []` → `append(normalized_hero)` | Корректно: сырой JSON-массив не присваивается типизированному напрямую; элементы проверяются и приводятся к `Dictionary` внутри `_validate_hero` |
| `save_manager.gd:179-184` | `"heroes": normalized_heroes` в `Dictionary` payload | Корректно: `Array[Dictionary]` — это `Array` с метаданными типа; `JSON.stringify` сериализует его как обычный массив |
| `game.gd:38-44` | `heroes.clear()`, `loaded_heroes: Variant`, `typeof(...) == TYPE_ARRAY`, `typeof(hero_data) == TYPE_DICTIONARY`, `var hero: Dictionary = hero_data`, `heroes.append(hero)` | Корректно, исходная проблема BUG-02 (`heroes = saved.get("heroes", [])`) устранена: присваивания нетипизированного массива в `Array[Dictionary]` нет |
| `game.gd:49-50` | `maxi(1, int(saved.get("floor", 1)))`, `maxi(0, int(saved.get("gold", 100)))` | Корректно; значения уже нормализованы в `int` в `SaveManager`, повторное `int()` безопасно |
| `save_manager.gd:227-233` | `_is_integral_number(value: Variant)`: `is_finite`, `floor`, диапазон int32 | Корректно; JSON-числа (`float`) 145.0 и т.п. принимаются, дробные/строки/`null` — нет |
| `save_manager.gd:194-202` | `hero[field]` после `hero.has(field)`; `String(hero[field]).strip_edges()` после проверки `typeof == TYPE_STRING`; `or` короткозамкнут | Корректно; отсутствующий ключ не читается |
| `save_manager.gd:217-224` | `hero.duplicate(true)`, нормализация полей | Корректно: глубокая копия, исходный словарь не мутируется |
| `save_manager.gd:141, 155, 165` | `var root: Dictionary = parsed`, `var raw_heroes_array: Array = raw_heroes`, `var normalized_hero: Dictionary = hero_result["hero"]` | Корректно: присваивания выполняются только после проверки `typeof`/известного типа значения |
| `save_manager.gd:107` | `int(primary.get("found_version", -1))` | Корректно |
| `save_manager.gd:138-186` | ранние `return` из `Dictionary`-результатов | Корректно |

**Замечание по строгости:** валидатор не проверяет согласованность `alive` и `hp` (например, `alive = true, hp = 0` пройдёт). Это осознанно не ломает сохранения посреди боя (BUG-05 не входил в P0.1), но означает, что «структурная валидность» не равна «игровой консистентности».

---

## 5. Сбой на каждом этапе атомарного сохранения

Обозначения: **M** — `save_v1.json` (main), **B** — `.bak`, **T** — `.tmp`. Поведение — по коду `save_manager.gd:28-87`; запуском не подтверждено.

| Этап | Сбой | Поведение кода | Предыдущий рабочий сейв |
|---|---|---|---|
| 0. `_prepare_payload` | Невалидное состояние | `return false` до любых операций с файлами | M и B не тронуты |
| 1. Открытие T | `FileAccess.open(T, WRITE) == null` | `last_save_error`, `return false` | M и B не тронуты; старый T (если был) игнорируется загрузчиком |
| 2. Запись T | `fwrite`/`fflush` не удались | `get_error()` может вернуть `OK` (P01-03); если ошибка поймана — T удаляется, `false`. Если не поймана — этап 3 | M и B не тронуты |
| 3. Проверка T | T пуст/усечён/невалиден | `_read_file(T)` ≠ `OK` → T удаляется, `false` | M и B не тронуты |
| 4. Есть валидный M → безопасная замена B (после P01-02) | Сбой копирования M→`.bak.tmp` или проверки копии; сбой копирования B→`.bak.old`; сбой rename `.bak.tmp`→`.bak` | T удаляется, `false`. B не удаляется до создания проверенного `.bak.tmp` и rollback `.bak.old`; при сбое rename старый B остаётся или восстанавливается из `.bak.old`; при сбое восстановления `.bak.old` (старый B) сохраняется на диске | M цел; предыдущий B сохранён (в худшем случае в `.bak.old`, если не удалось вернуть имя `.bak`) |
| 5. Есть невалидный M → архив | `copy_absolute(M → архив)` не удался | T удаляется, `false`; M и B не тронуты | Валидный B (если есть) цел |
| 6. Удаление невалидного M / старого M | `remove_absolute(M)` не удался | T удаляется, `false`; M и B на месте (B уже обновлён на этапе 4) | M цел (если был валиден), B цел |
| 7. `rename_absolute(T → M)` | Ошибка rename | T удаляется; если M отсутствует и B есть — `_replace_file_copy(B → M)`; `false` | M восстановлен из B; если восстановление не удалось — B цел, загрузчик восстановит из B |
| 8. Падение процесса между удалением M и rename | Процесс убит | T остаётся, M отсутствует, B — копия старого M | При следующем запуске `load_game()`: M `NOT_FOUND` → B `OK` → `LOAD_RECOVERED_FROM_BACKUP`; состояние — предыдущее сохранение (последняя попытка не применилась) |
| 9. Успех | — | M — новое состояние, B — предыдущее валидное M (если существовало), T отсутствует | Предыдущий рабочий сейв в B |
| 10. Загрузка: M повреждён, B валиден | — | M архивируется (`*.corrupt-*`), удаляется; возвращается B, статус `LOAD_RECOVERED_FROM_BACKUP` | Данные B доступны, повреждённый M сохранён в архиве |
| 11. Загрузка: M повреждён/несовместим, B нет | — | M архивируется, удаляется; `{}` + статус `CORRUPT`/`INVALID_STRUCTURE`/`UNSUPPORTED_VERSION`; в журнале предупреждение с путём архива | Данные не удалены молча: архив + предупреждение |
| 12. Загрузка: M отсутствует, B валиден | — | B загружается, статус `LOAD_RECOVERED_FROM_BACKUP`; M не восстанавливается файлом, но данные в памяти | Данные B доступны |

**Вывод по сохранности:** при корректной работе файловой системы и `DirAccess` предыдущий рабочий main не теряется ни на одном этапе обычного сохранения; исключение — неатомарная ротация B (P01-02) и непроверенные сценарии power-loss/fsync (см. раздел 9).

---

## 6. Запуск `tests/test_save_manager.gd` через `--headless --script`

- Скрипт `extends SceneTree`, использует `_init()` и `quit(exit_code)` — это документированный в Godot 4.3 шаблон для `-s/--script`; `quit(exit_code: int = 0)` существует.
- `preload("res://scripts/core/save_manager.gd")` и `SaveManagerScript.new(_base_path)` совместимы: `_init(path: String = SAVE_PATH)` допускает аргумент.
- Прямые вызовы `DirAccess.make_dir_recursive_absolute`, `ProjectSettings.globalize_path`, `FileAccess.*` в `_init()` не требуют сцены/дерева нод.
- Ожидаемая команда (при установленном Godot 4.3+ в `PATH`):

```powershell
godot --headless --path . --script res://tests/test_save_manager.gd
```

или эквивалентно `godot --headless --path . -s tests/test_save_manager.gd`. Точный синтаксис пути к скрипту (`res://...` против относительного) не проверялся запуском; при проблеме использовать вариант `-s tests/test_save_manager.gd`.

- **Ожидаемый результат сейчас:** тест **не пройдёт** из-за P01-01 (минимум один `FAIL` в `_test_unsupported_version_is_preserved`), код возврата 1. Это не проблема запуска через `--headless`, а ошибка ожидания в тесте.
- После исправления P01-01 ожидается прохождение 12 групп проверок; фактическое количество `_check` не проверялось запуском.

---

## 7. Тесты на Windows

- **Изоляция:** тесты используют `user://save_manager_tests/save_v1.json`; реальный сейв `user://save_v1.json` не затрагивается. `_cleanup()` удаляет только файлы с префиксом `save_v1.json` в тестовом каталоге.
- **Пути:** `user://` на Windows разворачивается в `%APPDATA%/Godot/app_userdata/<safe_project_name>/`; `ProjectSettings.globalize_path()` возвращает абсолютный путь ОС. Наличие двоеточия в `config/name` (`Infinite Tower: Summoner's Path`) безопасно: `OS_Windows::get_user_data_dir()` применяет `get_safe_dir_name()` (по исходникам 4.3). Кириллическое имя пользователя в пути (`C:\Users\Макс\...`) передаётся через UTF-16 API Godot; на этой машине запуском не проверялось.
- **`DirAccess` на Windows:** статические `copy_absolute`/`rename_absolute`/`remove_absolute` используют `ACCESS_FILESYSTEM` и `globalize_path`; `DirAccessWindows::rename` при существующем dest удаляет его и вызывает `_wrename`. Код удаляет main заранее, поэтому конфликтующего dest нет. Ошибки возвращаются как `Error != OK` и обрабатываются.
- **Имена архивов:** `Time.get_datetime_string_from_system()` → `2026-12-31T12:34:56`, после `replace(":", "-")` → `2026-12-31T12-34-56`; недопустимых для Windows символов (`:`, `*`, `?` и т.д.) нет. При совпадении секунды добавляется числовой суффикс (`save_manager.gd:290-293`).
- **Кириллица в тестовых данных:** файл `tests/test_save_manager.gd` в UTF-8; `JSON.stringify`/`parse` и `store_string` работают с UTF-8. Вывод `printerr` в консоль Windows может отображаться в кодировке консоли, но на результат проверок не влияет.
- **Ограничение:** фактический запуск на Windows не выполнен; все утверждения — по исходникам и документации Godot 4.3.

---

## 8. Пути `user://` и резервные копии

| Аспект | Оценка |
|---|---|
| Основной путь | `SAVE_PATH = "user://save_v1.json"` — не изменился, совместимость с существующими сохранениями сохранена |
| Backup | `save_v1.json.bak` — создаётся при сохранении поверх валидного main; при отсутствии main backup не создаётся (нормально) |
| Temp | `save_v1.json.tmp` — не загружается; при падении остаётся и перезаписывается при следующем сохранении |
| Архивы | `save_v1.json.corrupt-<timestamp>[-N]`, `save_v1.json.damaged-<timestamp>`, `save_v1.json.v<version>-<timestamp>`; уникальность через `while file_exists` + суффикс |
| Восстановление из `.bak` | При отсутствии или повреждении/невалидности main загружается `.bak` со статусом `LOAD_RECOVERED_FROM_BACKUP`; повреждённый main перед этим архивируется и удаляется |
| Восстановление main файлом | При загрузке из `.bak` из-за отсутствующего main сам main не пересоздаётся; данные в памяти, следующий `save_game()` создаст main. Это не ошибка, но означает, что до сохранения каждый запуск снова идёт через backup-ветку |
| Ротация `.bak` | Неатомарна (P01-02): старый `.bak` удаляется до копирования |
| Несовместимая версия | main архивируется и удаляется, возвращается `{}` + `LOAD_UNSUPPORTED_VERSION`; `.bak` не загружается автоматически и остаётся нетронутым. После второго нового сохранения старый `.bak` может быть перезаписан — это ожидаемая ротация, но стоит помнить |
| Ошибка архивирования | Если копия не удалась, main не удаляется; при загрузке — новый старт с предупреждением; при последующем `save_game()` попытка архивировать main повторится, и при неудаче сохранение будет отклонено (защита от перезаписи) |
| Опасные пути | `save_path` задаётся конструктором; при пользовательском пути без родительского каталога `save_game()` вернёт `false` (проверено логикой, тест `:286-292`). В игре используется `user://`, каталог существует |

---

## 9. Что не проверено запуском / остаточные риски

- Godot 4.3+ не запускался: синтаксис GDScript (включая новый `tests/faulty_save_manager.gd` и переопределение методов через `super`), фактическое прохождение тестов, поведение `FileAccess`/`DirAccess` на Windows и Android не подтверждены.
- Автотестами покрыты ротация `.bak`, отказ копирования `.bak.tmp`, отказ rename `.bak` (с удалением destination и без) и отказ rename main с восстановлением из `.bak`; **не покрыты** отказ `_remove_file()` на разных шагах, двойной сбой (rename + восстановление rollback), сбой архивирования повреждённого файла, реальный disk-full/short write. Поведение при правах/блокировках антивирусом проверено только по коду.
- `FileAccess` не даёт гарантии `fsync`; при внезапном отключении питания возможна потеря последнего сохранения/повреждение ФС вне контроля кода. Backup-поколение помогает, но не является транзакционным журналом.
- При аварийном завершении между rename и удалением `.bak.old` в каталоге может остаться файл `save_v1.json.bak.old`; загрузчик его не читает, при следующей успешной ротации он удаляется. Это остаток, а не потеря данных.
- Копия rollback `.old` не проверяется повторно через `_read_file()` (проверяется только новая временная копия); для main/backup, уже прошедших валидацию, риск минимален, но не исключён при внешнем повреждении файла между шагами.
- Известный BUG-05 остаётся: сохранение во время боя записывает боевые `hp`/`alive` героев; валидатор их пропускает (в пределах `0..max_hp`). В P0.1 не исправлялось.
- Метаданные профиля и миграции версий (BUG-24) не реализованы; `version: 1` поддерживается только как единственная версия.
- Проверка `write_error` после `flush()` может не срабатывать (P01-03); защита держится на проверке чтением `.tmp`, которая не тестировалась на реальном переполнении диска.

---

## 10. Рекомендуемый порядок действий

1. ~~Исправить P01-01 в `tests/test_save_manager.gd` (разбор архива вместо сравнения с пробелом).~~ — выполнено.
2. ~~Исправить P01-02: безопасная ротация `.bak` через `.bak.tmp` + проверка + rollback.~~ — выполнено.
3. ~~Учесть P01-03 в комментарии/логике (проверка чтением — основной контроль; не полагаться на `get_error()`).~~ — выполнено (комментарий; см. остаточный риск в разделе 9).
4. ~~Усилить тестовые хелперы (P01-05) и добавить сценарии сбоев (P01-04).~~ — выполнено частично (см. раздел 9).
5. **Следующий шаг:** запустить в Godot 4.3+:

```powershell
godot --headless --path . --script res://tests/test_save_manager.gd
```

и вручную проверить сценарии из `docs/AUDIT_REPORT.md` (сохранение, перезапуск, восстановление из `.bak`, повреждённый/несовместимый файл, ошибка записи). Без фактического запуска задача P0.1 не может считаться проверенной.
