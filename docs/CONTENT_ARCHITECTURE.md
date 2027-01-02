# CONTENT_ARCHITECTURE — Content System INFINITE TOWER (целевая архитектура)

**Статус:** проектная архитектура этапа 0 (директива владельца FINAL V2 DEVELOPMENT DIRECTIVE §7, §12; `docs/CONCEPT_V2.md`). **Код на этапе 0 не менялся**: документ описывает целевую Content System, план её внедрения по этапам 0–10 и связь с существующими механизмами. Ничего из описанного здесь не считается реализованным, пока не подтверждено кодом, тестами и фактическим прогоном.
**Связанные документы:** `docs/CONCEPT_V2.md` (концепция), `docs/ARCHITECTURE.md` (слои и интерфейсы), `docs/ROADMAP_V2.md` (этапы 0–10), `docs/TECHNICAL_DEBT.md` (TD-54+, TD-68), `docs/CONCEPT_ALIGNMENT_AUDIT.md` (факт), `docs/PLACEHOLDER_ASSETS.md` (текущие ассеты), `docs/RPG_CONTENT_SLICE.md` / `docs/DND_RPG_INTEGRATION.md` (RPG-каталоги), `docs/PLACEHOLDER_ASSETS.md` / `docs/HUB_LOBBY.md` / `docs/BATTLE_ARENA.md` (визуал).
**Обозначения:** `цель` — проектируемое поведение; `факт` — существующий код/данные этого репозитория (проверено на этапе 0).

---

## 0. Задача Content System

1. Герои, существа, этажи, карты, комнаты, предметы, экипировка, способности, классы, народы, окружения, фракции и аудио — **самостоятельные контентные единицы**, добавляемые данными, а не переписыванием кода.
2. Игровые системы **не зависят от жёстких путей файлов** и не содержат контент в коде.
3. Данные отделены от логики: домен/приложение получают из `ContentRegistry` валидированные данные; Presentation получает ресурсы (спрайты, звук, шрифты) через контентную систему.
4. Ссылки между сущностями проверяются; обязательные ресурсы ищет валидатор; ошибки понятны разработчику; форматы версионируются; сохранения совместимы.
5. Общие ресурсы переиспользуются (классовые визуалы, видовые способности, общее аудио); варианты существ и костюмы героев — данными.
6. Всё работает offline, без обязательных облака/LLM, на Windows и слабых Android-устройствах.

**Исходное правило этапа 0:** перед внедрением изучены существующие механизмы (см. §10). Ничего не дублируется: там, где существующий загрузчик/каталог подходит, Content System его **обёртывает и расширяет**, а не создаёт второй параллельный мир.

---

## 1. Целевая логическая структура `content/`

```text
content/
├── manifest.json             # манифест контента: версия, паки, индексы, лицензии/атрибуция
├── heroes/
│   └── h001/                 # папка одного героя (авторский контентный герой)
│       ├── hero.json         # Character Data + Character Behaviour + ссылки на визуал/аудио/диалоги
│       ├── identity/         # portrait.png, card.png, full_art.png, icon.png
│       ├── sprites/          # idle/, walk/, attack/, skill/, hurt/, death/
│       ├── animations/       # animations.json (кадры, fps, события, зацикливание)
│       ├── audio/            # voice/, effects/
│       ├── dialogue/         # introduction.json, personal_story.json
│       └── costumes/         # (опционально) дополнительные образы: costumes/<costume_id>/...
├── creatures/
│   └── goblin/
│       ├── creature.json     # id, name, type, origin, stats, level, traits, abilities, тактика, поведение, варианты
│       ├── sprites/          # idle/, walk/, attack/, skill/, hurt/, death/
│       ├── animations/
│       ├── abilities/        # creature-специфичные способности (данными; общие — ссылками)
│       └── audio/
├── floors/
│   └── floor_001/
│       ├── floor.json        # id, название, описание, сложность, связи, конфигурация, ссылки
│       ├── map/              # карта(ы), тайлсеты, пространственные данные, точки переходов
│       ├── rooms/            # отдельные помещения (room_001.json, ...), связи, входы/выходы
│       ├── objects/          # двери, ловушки, сундуки, механизмы, рычаги, разрушаемые/интерактивные
│       ├── encounters/       # состав противников, сценарии встреч, условия запуска, параметры боя
│       ├── npcs/             # размещение, расписания, поведение, взаимодействия
│       └── rewards/          # награды, предметы, опыт, добыча, условия получения
├── items/
├── equipment/
├── abilities/
├── classes/
├── races/
├── environments/
├── factions/
└── audio/
    ├── music/
    ├── sfx/
    ├── ambient/
    ├── ui/
    └── audio.json            # реестр аудиоключей (bus, gain, loop, файл, вариант)
```

**Факт (этап 0):** каталога `content/` в репозитории **нет**; существуют `data/*.json` (10 файлов) и `data/rpg/*` (13 каталогов + `manifest.json`), `assets/generated/` (122 PNG + `manifest.json`), `assets/ui/` (тема). Целевая структура выше — логическая; в Godot она размещается в `res://content/...` (см. §2.2).

### 1.1 Правила размещения файлов

- Имена каталогов и файлов — `snake_case`, латиница/цифры/`_`; `id` сущности = имя её каталога (герой/существо/этаж) или `id` внутри файла (общие каталоги).
- Один файл — одна сущность (или один индекс/реестр вида). Крупные списки (индексы, таблицы наград, расписания) допускаются как отдельные файлы внутри папки сущности.
- Ассеты — только внутри папки своей сущности или общих каталогов (`content/audio`, `content/environments`, классовые визуалы в `content/classes/<class_id>/visual/`). «Общие» ассеты не копируются в папку каждой сущности — на них ссылаются.
- Дополнительные материалы (артбук, дополнительные истории) — в папке сущности; индексация — через `manifest.json`/индекс вида.
- Язык текстов в данных — русский (текущая политика проекта; вынос строк в ключи — TD-66/этап 10). Тексты **контента** (имена, описания, реплики, диалоги) лежат в JSON, а не в коде.

### 1.2 Размещение в Godot и экспорт

- `content/manifest.json`, индексы и все `*.json` — обычные файлы; в `export_presets.cfg` уже есть `include_filter="*.json"` (факт), т.е. JSON контента попадут в сборку. При появлении других форматов (например, BMFont `*.fnt`) — добавить в `include_filter`.
- PNG-ассеты контента используют стандартный импорт Godot (`.import`, `--import` при первом добавлении). Для пиксель-арта: `compress/mode=0`, mipmaps off, nearest filtering (настройка рендера — `ARCHITECTURE.md`/этап 2); `process/fix_alpha_border` для пиксель-арта не применять (меняет прозрачные пиксели; сейчас `fix_alpha_border=true` у `assets/generated`).
- Служебные файлы (`*.md`, включая `content/**/README*` и `CREDITS.md`) уже покрываются `exclude_filter="...*.md"` (`export_presets.cfg`, факт) и в экспорт не попадают; при появлении форматов, не покрытых `include_filter="*.json"` (например, BMFont `*.fnt`), — добавить их в `include_filter`; `tools/`, `tests/`, `docs/` уже исключены.
- Пути внутри контента — **относительные ссылки-ключи** (`<kind>/<id>`, имена файлов внутри папки сущности), а не `res://...`. Абсолютные пути разрешает только `ContentRegistry`/резолвер Presentation-слоя.

---

## 2. Единые схемы, идентификаторы и версии

### 2.1 Общие соглашения форматов

| Соглашение | Значение |
|---|---|
| Кодировка | JSON UTF-8 без BOM; отступ 2 пробела; `snake_case` для ключей; числа — обычные JSON-числа (int/float) |
| Версия схемы файла | обязательное целое `"schema_version": N` в корне каждого файла сущности/индекса/манифеста; поддерживаемые версии объявляет загрузчик (`SUPPORTED_SCHEMA_VERSIONS`) |
| Версия контента | `content_version` (semver, строка) в `content/manifest.json` — версия всего набора контента; в RPG-каталогах уже используется (`data/rpg/manifest.json` → `"2.1.0"`, факт) |
| Обратная совместимость схем | добавление необязательного поля — та же `schema_version` (валидатор предупреждает о неизвестных ключах только там, где это политика набора); изменение смысла/удаление/обязательное поле — `schema_version + 1`; будущая версия → понятная ошибка (`schema_version_unsupported`), без падения игры |
| Идемпотентность | чтение валидатором не мутирует исходные данные; `ContentRegistry` отдаёт копии/только-чтение; запись в контент во время игры запрещена |
| Детерминизм | порядок обхода сущностей — по `id` (отсортированно), а не по порядку файлов в файловой системе; никакого скрытого RNG/времени при загрузке |
| Никаких абсолютных путей | внутри контента только относительные ссылки; базовый каталог (`res://content`) инжектируется в `ContentRegistry` (для тестов — временный каталог/фикстуры) |
| Лицензии/атрибуция | для каждого внешнего ассета — `source/author/license` в `manifest.json` (или `content/CREDITS.md` + запись в индексе); без лицензии — ассет не добавляется |
| Оригинальность | имена, тексты, образы, звук — собственные; защищённые материалы сторонних сеттингов не переносятся (TD-67); импортированные D&D-имена из `data/rpg/*` в контент/нарратив не выводятся |

### 2.2 Идентификаторы и ссылки

- **Канонический ключ сущности** — `<kind>/<id>`, где `kind` — каталог верхнего уровня `content/` (`heroes`, `creatures`, `floors`, `items`, `equipment`, `abilities`, `classes`, `races`, `environments`, `factions`, `audio`), `id` — идентификатор сущности (или ключ аудио).
  Примеры: `heroes/h001`, `heroes/g101`, `creatures/goblin`, `floors/floor_001`, `items/item_restoration_draught`, `classes/class_warrior`, `races/race_human`.
- **Правила `id`:**
  - `id` сущности — строка (`slug`), `[a-z0-9_]+`, длина ≤ 64; без пробелов и кириллицы; уникален внутри своего `kind` (ошибка `duplicate_id`);
  - **глобальная уникальность:** `id` не должен совпадать между разными `kind` обобщённого контента `content/` (ошибка `duplicate_global_id`; реализовано в `ContentRegistry.validate_all` на этапе H1 — проверяются виды из `manifest.kinds` и каталоги с `index.json`; legacy-виды `data/*.json` и RPG-каталоги `data/rpg/*` проверяются своими загрузчиками и в этот проход не входят). В существующих данных `data/*.json` и `data/rpg/*` **4 850** идентификаторов, коллизий между каталогами нет (проверено на этапе 0);
  - новые `id` используют префикс вида (`creature_...`, `floor_...`, `env_...`, `faction_...`), но правило уникальности не зависит от префикса;
  - существующие `id` сохраняются без переименования (совместимость сохранений): `h001`–`h005`, `g101`–`g119`, `hero_<8hex>` (генерируемые), `item_restoration_draught`, `class_*`, `race_*`, `spell_*`, `ability_*`, `monster_*` и т.д.
- **Ссылки между сущностями:** строка `"<kind>/<id>"` в поле с суффиксом `_ref` (одна ссылка) или `_refs` (массив). Необязательные уточнения — объект:
  ```json
  "class_ref": "classes/class_warrior",
  "abilities": [
    { "ref": "abilities/ability_second_wind", "min_level": 1 },
    { "ref": "abilities/ability_action_surge", "min_level": 1, "source": "class" }
  ],
  "loot_table": { "rolls": 2, "entries": [ { "ref": "items/item_restoration_draught", "weight": 30, "min": 1, "max": 2 } ] }
  ```
- **Виртуальные пространства имён (`kind`), унаследованные из RPG-каталогов:** `spells`, `skills`, `subclasses`, `backgrounds`, `conditions`, `feats`, `monsters`, `progression` — на этапе миграции они остаются в `data/rpg/*` и доступны через те же правила ссылок (`spells/spell_ember_bolt`, `monsters/monster_cave_beast`, `subclasses/subclass_vanguard`, ...). `ContentRegistry` обслуживает их адаптером (`RpgCatalogLoader`), не копируя данные; при переносе в `content/` ссылки не меняются (сохраняется `kind/id`).
- **Ссылка «по экземпляру» vs «по контенту»:** сущности контента адресуются ключом `kind/id`; **экземпляры** в сохранении (сгенерированный герой `hero_<8hex>`, сохранённый объект комнаты `floor_001/room_001/object_003`) адресуются своим runtime-id и хранят ссылку на контент отдельным полем.
- **Отсутствующие ссылки:** валидатор контента — ошибка (`unknown_ref`). В рантайме при загрузке сохранения отсутствующий контент — по политике §7.4 (не удалять данные пользователя).

### 2.3 Формат ошибок (валидатор и загрузчики)

```json
{
  "code": "unknown_ref",
  "kind": "floors", "id": "floor_001",
  "file": "content/floors/floor_001/encounters/encounter_001.json",
  "field": "waves[0].entries[1].creature_ref",
  "message": "Ссылка 'creatures/goblin' не найдена (kind=creatures)",
  "hint": "Добавьте content/creatures/goblin/creature.json или исправьте ссылку"
}
```

| Код | Когда | Поведение загрузчика/игры |
|---|---|---|
| `file_not_found` | файл/папка отсутствует | ошибка, пустой результат, `last_error`; игра работает с fallback |
| `invalid_json` | синтаксическая ошибка JSON | ошибка с номером строки/символа |
| `schema_version_unsupported` | `schema_version` > поддерживаемой / не число | ошибка, сущность не загружается, остальные грузятся |
| `missing_field` / `unknown_field` | отсутствует обязательное / лишнее поле (там, где политика строгая — как в существующих загрузчиках) | ошибка с путём поля |
| `bad_id` / `duplicate_id` / `duplicate_global_id` | неверный формат / дубликат | ошибка; второй дубликат отклоняется (`duplicate_global_id` — между видами `content/`, этап H1) |
| `unknown_ref` | ссылка не разрешилась | ошибка (контент) / мягкая обработка (сейв) |
| `out_of_range` / `bad_type` | число/строка/enum вне правил | ошибка |
| `missing_asset` | обязательный файл ассета (портрет/спрайт/звук/диалог) не существует/не импортируется | ошибка валидатора; в рантайме — fallback-плейсхолдер |
| `manifest_mismatch` | `sha256`/`entry_count`/`asset_count` не совпали с манифестом | ошибка `--check` (как в `RpgCatalogLoader` и `build_placeholder_assets -- --check`) |
| `limit_exceeded` | превышен лимит размера/количества (лимиты сохраняются, как в существующих загрузчиках: `MAX_ENTRIES=4096`, `MAX_TEXT_LENGTH=240`, `MAX_LOCATIONS=12` и т.д.) | ошибка |

Требования к сообщениям: путь к файлу, сущность, поле, что ожидалось, что получено, подсказка; **без** молчаливого игнорирования. Формат `last_error` у существующих загрузчиков — строка; новые загрузчики дополнительно отдают структурированный список (`errors()`) при сохранении строкового `last_error` для совместимости.

---

## 3. Герой (`content/heroes/<hero_id>/`)

### 3.1 Разделение сущностей

| Блок | Что содержит | Где хранится | Меняется костюмом? |
|---|---|---|---|
| **Character Data** | `id`, имя, редкость, класс/народ/подкласс/предыстория (ссылки), RPG-профиль (характеристики, навыки, заклинания, способности, экипировка), базовая экипировка/инвентарь | `hero.json` → `data` | нет |
| **Character Behaviour** | личность (черты, ценности, био, сильные/слабые стороны, предпочтения), стартовые цели, шаблоны реплик/реакций, диалоги (вступление, личная история) | `hero.json` → `behaviour`, `dialogue/*` | нет (личность/память/отношения/цели — часть Character Life и не зависят от внешнего вида) |
| **Character Visual** | портрет, карточка, полный арт, иконка, спрайты и анимации (`idle/walk/attack/skill/hurt/death`), голос/эффекты, привязка к общему классовому визуалу или индивидуальный | `identity/`, `sprites/`, `animations/`, `audio/`, `hero.json` → `visual` | да (костюм/образ) |

Связь блоков — через **`hero_id`** (`id` в `hero.json` = имя папки; ключ `heroes/<hero_id>`). `CharacterVisual` представлен в Presentation-слое объектом `CharacterVisual` (резолвер ресурсов по `hero_id` + `costume_id` + `class_ref`), а не в домене. Домен (RPG Identity, Character Life, AI) о визуале не знает и в сохранении хранит только `hero_id` + выбранный `costume_id` (секция визуала, не влияет на личность/память/отношения).

**Костюмы и альтернативные образы.** Базовый образ лежит в корне папки героя (`identity/`, `sprites/`, `animations/`, `audio/`). Дополнительные — в `costumes/<costume_id>/` с такой же структурой (переопределяют только указанные файлы/анимации; остальное наследуется от базового). `hero.json`:
```json
"visual": {
  "default_costume": "default",
  "costumes": [
    { "id": "default", "title": "Походный", "path": "." },
    { "id": "festival", "title": "Праздничный", "path": "costumes/festival", "unlock": { "flag_ref": null, "story_beat": null } }
  ],
  "class_visual": "classes/class_warrior",
  "sprites": { "frame_size": [32, 48], "pivot": [16, 44], "anim_file": "animations/animations.json" }
}
```
Инвариант: смена `costume_id` меняет только разрешение ресурсов Presentation; `life` (память, отношения, цели, состояние) и RPG-профиль не затрагиваются. Смена костюма сохраняется отдельным полем (в секции визуала/презентации сейва).

### 3.2 `hero.json` — схема `hero/1`

```json
{
  "schema_version": 1,
  "id": "h001",
  "name": "Имя героя",
  "rarity": "R",
  "data": {
    "rpg": {
      "race_ref": "races/race_human",
      "class_ref": "classes/class_warrior",
      "subclass_ref": null,
      "background_ref": "backgrounds/background_veteran_guard",
      "ability_scores": { "STR": 15, "DEX": 12, "CON": 14, "INT": 10, "WIS": 11, "CHA": 8 },
      "skills": ["skill_athletics", "skill_perception"],
      "proficiencies": ["simple_weapons", "all_armor", "shields"],
      "known_spells": [],
      "abilities": ["ability_second_wind", "ability_action_surge"],
      "equipment": { "weapon": "item_guard_blade", "armor": "item_chain_mail", "trinket": null },
      "inventory": [ { "item_id": "item_restoration_draught", "quantity": 2 } ]
    },
    "base": { "hp": 14, "attack": 10, "defense": 4, "level": 1 }
  },
  "behaviour": {
    "life": { "personality": { "traits": { "courage": 72, "caution": 55, "empathy": 60 }, "values": { "loyalty": 70 }, "bio": "…", "strengths": ["…"], "weaknesses": ["…"], "preferences": ["…"] }, "state": { "mood": 60, "stress": 20, "fatigue": 10, "confidence": 55, "satisfaction": 60, "trust_in_commander": 50, "motivation": 60 }, "goals": [ { "id": "goal_…", "title": "…", "description": "…", "progress": 0, "status": "active", "trigger": "battle_victory", "progress_per_trigger": 1 } ] },
    "life_schema_ref": "legacy:CharacterLifeModel"
  },
  "visual": { "default_costume": "default", "costumes": [ … ], "class_visual": "classes/class_warrior" },
  "audio": { "voice": "audio/voice/", "effects": "audio/effects/" },
  "dialogue": { "introduction_ref": "dialogue/introduction.json", "personal_story_ref": "dialogue/personal_story.json" },
  "abilities_refs": [ … ],
  "tags": ["starter", "original_world"],
  "content_notes": "…"
}
```

Правила:
- `data.rpg` — это **Character Data** (источник RPG Identity); значения `race_ref`/`class_ref`/`background_ref` — ссылки на общие каталоги (`races`, `classes`, `backgrounds`), а `skills`/`proficiencies`/`known_spells`/`abilities`/`item_id` — на `skills`, `spells`, `abilities`, `items` (в т.ч. legacy-виды `data/rpg/*`, §2.2).
- `behaviour.life` — **Character Behaviour** (стартовые значения, валидируемые `CharacterLifeModel.validate`); дальше жизнь героя меняется в Character Life и сохраняется в сейве — контент не перетирает состояние.
- Визуальные ключи (`portrait`/`icon`/...) по умолчанию берутся по фиксированным именам файлов внутри `identity/` (`portrait.png`, `card.png`, `full_art.png`, `icon.png`); допускается явное переопределение путём внутри папки сущности, абсолютные пути запрещены.
- `dialogue/introduction.json` и `dialogue/personal_story.json` — данные Narrative (схема `dialogue/1`, см. `ARCHITECTURE.md`, этап 8); на этапе 0/2 допускаются как заготовки (пустые узлы не обязательны: отсутствие файла — не ошибка, если `dialogue` не ссылается на него).
- `audio/voice/`, `audio/effects/` — ссылки на аудиоключи `audio/<key>`; файлы могут лежать как в папке героя, так и в общем `content/audio` (тогда — только ссылка).

### 3.3 Переиспользование общих классовых ресурсов

- Если у героя нет собственного файла анимации/спрайта — он наследует `content/classes/<class_id>/visual/` (`class_visual`), а при его отсутствии — процедурный fallback (`ProceduralArt`), как сейчас: любой неизвестный `hero_id` (включая сгенерированных `hero_<8hex>`) получает портрет/спрайт (факт: тесты `test_hero_generator`/`test_homebrew_classes` требуют fallback для произвольного id — сохранить!).
- Порядок разрешения визуала: `heroes/<hero_id>/costumes/<costume_id>` → `heroes/<hero_id>` (базовый костюм) → `classes/<class_id>/visual` → `ProceduralArt` fallback. Каждый шаг — только для отсутствующих ресурсов; явное переопределение героем сильнее классового.
- В `hero.json` не дублируются общие тексты/способности/спрайты классов — только ссылки.

### 3.4 Сгенерированные герои и совместимость

- **Этап H1 (факт, 2027-01-01) + H2 (2027-01-01):** авторские герои — основной и единственный источник героев новой игры (`content/heroes/<id>/`, эталон — `content/heroes/magnus/`, с H2 — концепт владельца: гифф-паладин 5★/SSR); старт — настраиваемый стартовый пул `content/heroes/starter_pool.json`, детерминированный выбор по seed. Фактическая схема `hero.json`/`animations.json`/диалогов, стандарт ассетов, маппинг в runtime и аудит — **`docs/AUTHORED_HEROES.md`** (этот раздел §3 — целевая архитектура этапа 0; при расхождении фактических имён полей приоритет у `docs/AUTHORED_HEROES.md` §3–§6, §12). Фактические отличия от целевой схемы §3.2: `rpg` использует id каталогов напрямую (`race_id`/`class_id`/`subclass_id`/`background_id`), а не `*_ref`; `life` лежит в корне `hero.json` (валидируется `CharacterLifeModel`); добавлены блоки `identity` (биография/история/внешность/стартовые способности) и `behavior` (роль, темперамент, приоритеты, активности, реплики); `assets` фиксирует стандартные относительные пути (`identity/`, `sprites/`, `animations/animations.json`, `audio/{voice,effects}`, `dialogue/{introduction,personal_story}`); `costumes` — зарезервированный массив (≤4, пусто у Магнуса); `title` — авторский титул; опциональные H2-поля `stars` (1..6), `element`, `roles` (1..3). Спрайт-кадр 48×48, anchor (24, 46); identity: portrait 64×64, card 96×128, icon 24×24; `full_art` — H1 128×192, с H2 128..1024 px и аспект 0.5..2.0 (Магнус H2 — 480×519); 6 анимаций (idle/walk/attack/skill/hurt/death) с fps/loop/events.
- **Legacy-герои (24: `h001`–`h005` + `g101`–`g119`, факт)** остаются временным совместимым путём (старые сейвы, призыв `data/gacha_heroes.json`) до отдельного решения владельца; перенос 24 legacy-героев в `content/heroes/` **не обязателен для этапа 2** (ROADMAP_V2) — приоритет у авторских героев (Магнус — эталон H1; остальные 9 — после утверждения стандарта). При переносе id/имя/класс/редкость сохраняются без изменения.
- Генерируемые `HeroGenerator` (`hero_<8hex>`, факт) — **runtime-экземпляры/инструмент разработчика**, а не контентные папки; папка героя на каждый seed не создаётся; в основной ростер новых игр случайно сгенерированные герои не попадают (решение владельца, H1). Их визуал — `class_visual`/`ProceduralArt`.
- `HeroGenerator` остаётся **производителем данных** (`data/hero_generator.json` — шаблоны/пулы генератора) для инструментов (`tools/balance_sim.gd`, `tools/campaign_sim.gd`), тестов, временных заглушек, legacy-совместимости и существующей механики обучения обывателя (`train_resident_class`); контракт `generate(seed, catalogs, config, options)` не изменён.
- **Прогрессомерная заметка о классе/визуале:** `ProceduralArt.HERO_SPECS`/`ENEMY_SPECS` остаются fallback-слоем (этап 9); authored-ресурсы подключаются через `HeroContentLoader.build_authored_hero_view` → `AssetLibrary.texture_from_path` / `HeroShowcase`, без жёстких путей в UI.

---

## 4. Существо (`content/creatures/<creature_id>/`)

### 4.1 `creature.json` — схема `creature/1`

Обязательные блоки по директиве §7.3: идентификатор, название, тип, происхождение, характеристики, уровень, особенности, способности, тактические предпочтения, параметры поведения, визуальные ресурсы, звуки.

```json
{
  "schema_version": 1,
  "id": "goblin",
  "name": "Гоблин-разведчик",
  "type": "humanoid",
  "origin": "tower_foothills",
  "level": 1,
  "stats": { "hp": 18, "attack": 8, "defense": 12, "speed": 3, "ability_scores": { "STR": 8, "DEX": 14, "CON": 10, "INT": 10, "WIS": 8, "CHA": 8 } },
  "traits": [ { "id": "trait_cowardly", "title": "Трусливый", "description": "…", "effects": { "retreat_hp_percent": 35 } } ],
  "abilities": [ { "ref": "creatures/goblin/abilities/sling_shot", "weight": 60 }, { "ref": "abilities/ability_scurry", "weight": 40 } ],
  "tactics": {
    "role": "skirmisher",
    "preferred_range": 2,
    "target_priority": [ { "kind": "lowest_hp", "weight": 40 }, { "kind": "healer", "weight": 30 }, { "kind": "nearest", "weight": 30 } ],
    "protect_allies": 0.2,
    "focus_fire": 0.5
  },
  "behavior": {
    "aggression": 55,
    "caution": 40,
    "retreat_below_hp_percent": 30,
    "regroup_on_ally_death": 0.4,
    "threat_weight": 1.0,
    "initiative": 12,
    "commander_focus_override": 0.0
  },
  "visual": {
    "sprite_frame": [32, 32], "pivot": [16, 28],
    "sprite_key": "creatures/goblin",
    "anim_scale": 1.0,
    "portrait": "portraits/goblin.png"
  },
  "sounds": { "voice": "creatures/goblin/voice", "effects": "creatures/goblin/effects" },
  "rpg_ref": null,
  "variants": [
    { "id": "scout", "title": "Разведчик", "level_min": 1, "level_max": 3, "stat_multipliers": { "hp": 0.9, "attack": 0.9 }, "traits": [], "abilities": [] },
    { "id": "elite_raider", "title": "Элитный налётчик", "elite": true, "level_min": 3, "level_max": 6, "stat_multipliers": { "hp": 1.6, "attack": 1.3 }, "modifiers": ["trait_tough"], "loot_ref": "floors/floor_001/rewards/loot_goblin_raider.json", "visual": { "tint": [1.0, 0.85, 0.7], "scale": 1.1 } },
    { "id": "boss_warchief", "title": "Вождь", "boss": true, "level": 5, "stat_multipliers": { "hp": 3.0, "attack": 1.5 }, "abilities": [ { "ref": "creatures/goblin/abilities/war_cry", "weight": 100 } ], "boss_phase_rules": [ { "hp_below_percent": 50, "adds": [ { "creature_ref": "creatures/goblin", "variant": "scout", "count": 2 } ] } ] }
  ]
}
```

Правила:
- **Один общий движок ИИ существ** (Combat Simulation + Autonomous Character AI, этап 6): поведение задаётся `tactics`/`behavior`/`traits`/`abilities` и `variants`, а не отдельными классами/скриптами на существо. Различия гоблина, скелета, дракона — данные.
- Варианты (уровень, экипировка, модификаторы, способности, особенности, элита, босс) — **данные** в `variants`; копии базового существа на каждое появление не создаются. Встреча ссылается на `creatures/<id>` + `variant` + `level`/`count` (см. §6.5).
- `rpg_ref` — необязательная ссылка на запись RPG-каталога (`monsters/monster_...` в `data/rpg/monsters.json`, 2 675 записей, факт) для механики (спасброски/сопротивления/атаки). Связь — ссылкой; данные монстра не копируются в контент без необходимости; при противоречии приоритет у `creature.json` (контент), а RPG-каталог — справочная механика.
- `abilities/` внутри папки существа — его собственные способности (схема `ability/1`, та же, что в общем `content/abilities/`); общие способности — ссылками `abilities/<id>`.
- `sprites/` содержит те же анимации, что и герой (`idle/walk/attack/skill/hurt/death`); при отсутствии — `ProceduralArt` fallback (как сейчас для 3 врагов: `enemy_*`, факт).
- **Идентификация в бою:** события боя, `EncounterResult` и арена используют `creature_id` + `variant` (а не только отображаемое `name`); два существа с одинаковым `name` не должны смешиваться (fallback-сопоставление по имени — только для legacy 3 врагов до этапа 4–5).

---

## 5. Этаж Башни (`content/floors/<floor_id>/`)

### 5.1 `floor.json` — схема `floor/1`

```json
{
  "schema_version": 1,
  "id": "floor_001",
  "name": "Порог",
  "description": "Первый этаж Башни: входной зал, галерея с рычагом и тайник.",
  "difficulty": { "tier": 1, "party_size_min": 1, "party_size_max": 5, "level_hint": [1, 2] },
  "links": {
    "parent_ref": "floors/floor_000",
    "next_ref": null,
    "exits": [ { "id": "exit_gate", "room_ref": "floors/floor_001/rooms/room_001", "to_floor_ref": null, "to_exit_id": "to_camp" } ]
  },
  "config": {
    "environment_ref": "environments/env_tower_foothold",
    "theme": "tower_draft",
    "tile_size": 16,
    "music_ref": "audio/music/tower_floor_01",
    "battle_rules_ref": null,
    "ambient_ref": "audio/ambient/tower_draft"
  },
  "rooms": [ "floors/floor_001/rooms/room_001", "floors/floor_001/rooms/room_002", "floors/floor_001/rooms/room_003" ],
  "entry_point": { "room_ref": "floors/floor_001/rooms/room_001", "spawn_id": "spawn_entry" },
  "rewards": [ "floors/floor_001/rewards/reward_floor_clear" ],
  "content_notes": "…"
}
```

`floor.json` содержит: идентификатор, название, описание, параметры сложности, связи (выходы/переходы, предыдущий/следующий этаж, внешние локации вроде лагеря), конфигурацию (окружение, тема, размер тайла, музыка/эмбиент, ссылка на правила боя при необходимости), ссылки на комнаты/награды/точку входа.

### 5.2 Семантика разделов

| Раздел | Что содержит | Ключевые поля / правила |
|---|---|---|
| `map/` | Основная карта (тайловые слои/компоновка комнат), тайлсеты, пространственные данные (границы, коллизии, зоны), точки переходов | `map/map.json`: `schema_version`, `tile_size: 16`, `layers[]` (ground/decor/walls/foreground), `bounds`, `tilesets[]` (ссылки на PNG + описание тайлов), `transitions[]` (`id`, `room_ref`/`floor_ref`, `rect`/`point`, `kind`: door/stairs/portal, `condition_ref`), `spawns[]`. Тайлсеты — в `content/environments/<env_id>/tilesets/` или в `map/` этажа (этаж может переиспользовать окружение). |
| `rooms/` | Отдельные помещения: конфигурация, связи, точки входа и выхода | `rooms/room_XXX.json`: `id`, `title`, `kind`: open/room/dungeon/treasure/puzzle/story/arena/secret, `size` (в тайлах), `tiles` или ссылка на часть карты, `entrances[]`/`exits[]` (`id`, `spawn_id`, `to_room_ref`/`to_floor_ref`), `objects[]` (ссылки на экземпляры объектов `objects/<id>.json` с позицией), `triggers[]` (зоны встреч/сцен/секретов), `npcs[]` (ссылки на `npcs/`), `ambient_ref`, `secret_of` (для секретных комнат), `reusable`: да (комнату можно переиспользовать в другом этаже по `room_ref`). |
| `objects/` | Определения и экземпляры: двери, ловушки, сундуки, механизмы, рычаги, разрушаемые и интерактивные объекты | `objects/object_XXX.json`: `id`, `type` (`door`/`chest`/`lever`/`trap`/`mechanism`/`breakable`/`interactable`/`note`), `name`, `description`, `sprite_key`, `interaction` (`prompt`, `action`: open/unlock/activate/pickup/read/break/toggle, `requires` (`item_ref`/`flag_ref`/`check`), `consumes`, `grants` (флаг, предмет, открытие прохода, награда `rewards_ref`)), `state` (начальное: `locked`/`closed`/`hidden`/`active`, `hidden_until`), `persistence_id` — канонический ключ для сохранения состояния объекта: `floors/<floor_id>/objects/<object_id>` (совпадает с ключами `objects` в Save v3, `ARCHITECTURE.md` §3.7). |
| `encounters/` | Состав противников, сценарии встреч, условия запуска, параметры боевых событий | `encounters/encounter_XXX.json`: `id`, `title`, `trigger` (`zone_ref`/`on_enter`/`on_interact`/`flag_ref` + `condition`), `once` (bool; идемпотентность), `waves[]` (за `waves` допустимо несколько; `entries[]` — `creature_ref`, `variant`, `level`, `count`), `battle` (`arena_ref`, `music_ref`, `victory_condition`, `escape_allowed`, `max_rounds`, `bonus_initiative_if` (условие «незаметно подобраться»)), `on_victory` (флаги, награды `rewards_ref`, `unlock`), `on_defeat` (последствия без необратимой потери героев — память/состояние/откат), `seed_salt` (детерминизм при одинаковом состоянии). |
| `npcs/` | Размещение, расписания, поведение, взаимодействия | `npcs/npc_XXX.json`: `id`, `name`, `kind` (`hero`/`ally`/`npc`/`creature_talk`), `spawn` (комната/точка/расписание), `schedule[]` (`phase`/`time`, `room_ref`/`point`, `activity`), `behavior` (`wander`/`idle`/`scripted`, `dialogue_ref`, `repeatable`, `conditions`), `interactions[]` (`prompt`, `action`, `requires`, `grants`), `persistence_id` — канонический ключ `floors/<floor_id>/npcs/<npc_id>` (совпадает с ключами `npcs` в Save v3). Расписания согласуются с `services/GuildLife` (домен) — контент описывает данные, время считает домен. |
| `rewards/` | Награды: предметы, опыт, золото, добыча, условия получения | `rewards/reward_XXX.json`: `id`, `title`, `kind` (`floor_clear`/`chest`/`encounter`/`puzzle`/`secret`), `entries[]` (`items`/`gold`/`xp`; fixed или `loot_table` с `rolls`/`entries[{item_ref, weight, min, max}]`), `once` (bool), `conditions[]` (`flag_ref`, `skill_check`, `first_visit`), `on_grant` (флаги/память). |

Дополнительно (по директиве §7.4): объединение комнат, переходы между областями, секретные помещения (`secret_of` + условие входа), несколько маршрутов (граф комнат без обязательной линейности), повторное использование комнат (ссылка `room_ref` без копирования файлов), расширяемость этажей (добавление комнат/встреч без изменения кода; новые поля — аддитивно с `schema_version`).

### 5.3 Лагерь и не-Башенные пространства

Лагерь «Приют Подножия» (обязательный контент вертикального среза) описывается той же моделью пространства: `content/floors/camp_foothold/` (или `content/floors/hub_foothold/` в терминах домена `HubService`; размещение — решением этапа 2) с `floor.json`, комнатами/зонами, объектами (Врата, костёр, таверна, Круг Призыва, доска заказов), NPC (смотритель у Врат) и `npcs/` для героев по расписанию. Лагерь — не «этаж Башни» по смыслу, но использует ту же контентную модель пространства (`kind: location`, `type: camp|town|wild|tower_floor|room`). Это устраняет дублирование между миром и гильдией.

### 5.4 Факт этапа 2A (2027-01-01, ветка `feature/v2-stage2a-world-foundation`)

Реализовано и проверено `tools/validate_content.gd -- --check` (exit 0; `content_version=0.4.0, kinds=[... heroes, floors, environments ...], floors=1, environments=1`):

- **Загрузчик:** `scripts/infrastructure/content/floor_content_loader.gd` (`FloorContentLoader`) + `floor_content_adapter.gd` (`FloorContentAdapter`, регистрирует kind-валидаторы `floors`/`environments` в `ContentRegistry`, кладётся в `GameSession` рядом с `AuthoredHeroAdapter`). `load_floor(registry, id)` → `{ok, errors, model}`; `load_environment(registry, id)`; `validate_floor_entity`/`validate_environment_entity` (для `validate_all`); `validate_world(registry)` (все локации/окружения). Ошибки структурированные `{code, kind, id, file, field, message, hint}` (коды — `docs/WORLD_EXPLORATION.md` §2.8).
- **Схема `floor/1`:** `floor.json` (как §5.1; для не-Башенных локаций `kind: location`, `type: camp|town|wild`; `config.scene` — `res://`-путь сцены мира, обязателен; `config.environment_ref` → `environments/<env_id>`). `map/map.json` — каркас карты: `schema_version`, `floor_id`, `tile_size: 16`, `tileset_ref` (= `config.environment_ref`), `rooms[]`, `entry`. Пространственная геометрия комнат — в `rooms/<room_id>.json`: `id`, `floor_id`, `title`, `kind`, `size{w,h}` (тайлы 1..128), `layers.ground{fill, patches[{tile, rect{x,y,w,h}}]}` + `layers.decor{tiles[{tile, rect}]}`, `collisions[{x,y,w,h}]` (тайлы), `spawns[{id, x, y}]` (px, anchor ног), `exits[{id, title, kind, rect(px), to_room_ref, to_spawn_id, to_floor_ref, requires{flags}, blocked_message}]`, `objects[{ref, position}]`, `npcs[{ref, position}]`, `props[{sprite, x, y}]`, `triggers[{id, kind, rect, ref, once}]`.
- **Объекты/итеракции:** `objects/<id>.json` — `type` (`door/chest/lever/trap/mechanism/breakable/interactable/note/campfire/gate`), `sprite_key` (из `environment.sprites`), `persistence_id` обязан совпадать с `floors/<floor_id>/objects/<id>` (`bad_persistence_id`), `interaction{prompt, action, requires{flags}, consumes, grants{flags}, lines[], repeat_lines[], starts_dialogue_ref, opens_room_ref, starts_encounter_ref}`, `state{initial}`. `npcs/<id>.json` — `kind` (`npc/hero/ally/creature_talk`), `persistence_id` = `floors/<floor_id>/npcs/<id>`, `interaction` (аналогично), `schedule[{phase, room_ref, activity}]`, `behavior{mode, wander}`. Реплики `lines`/`repeat_lines` — заглушки Narrative (этап 8).
- **Встречи/награды (схемы этапа 4, уже валидируются):** `encounters/<id>.json` (`waves[{entries[{creature_ref, ...}]}]` — непустые волны, `trigger`, `once`, `battle`, `on_victory`, `on_defeat`, `seed_salt`); `rewards/<id>.json` (`kind` из `floor_clear/chest/encounter/puzzle/secret`, непустые `entries[]`, `once`, `conditions[]`, `on_grant`). У лагеря разделы пусты (допустимо, зафиксировано в `floor.json → content_notes`).
- **Окружения `environment/1`:** `content/environments/<env_id>.json` + PNG: `tile_size: 16`, `tileset{sheet, columns, rows, tiles{<tile_id>:{col,row}}}`, `sprites{<sprite_key>: путь}`, `palette["#rrggbb"]`, `collision_hints[]`, `ambient_light`, `weather[]`, `music_ref`, `ambient_ref`. Валидация: PNG существуют и декодируются (сигнатура/размеры), лист = `columns*16 × rows*16`, координаты тайлов в сетке, спрайты 8..256 px кратно 8, hex-палитра.
- **Валидация связей:** неизвестный тайл/спрайт/файл/ссылка, дубли id, границы прямоугольников/позиций, спавн в проходимой зоне (`spawn_blocked` — пересечение с коллизией или выход за границы с учётом коллайдера игрока 12×10), спавн входа, переходы (целевая комната/спавн/локация), `entry_point`, `links.exits`, `requires/grant flags`, `persistence_id`, `schema_version`. `validate_all` проверяет `floor.json` + все комнаты/объекты/NPC/встречи/награды/окружение; негативные кейсы — `tests/test_floor_content.gd` (132 проверки).
- **Контент 2A:** `content/environments/env_camp_foothold` (тайлсет 8×2 тайлов 16 px, 10 спрайтов — `tools/build_world_assets.gd`, `--check` 11 файлов) и `content/floors/camp_foothold` (2 комнаты: `room_camp_center` 46×28, `room_gate_path` 44×26; 5 объектов: campfire/tent/notice_board/signpost/gate; NPC `npc_gatekeeper` — Бранн, смотритель у Врат; переходы `exit_north`/`exit_south`). `content/manifest.json` → `0.4.0`, `kinds: ["heroes","floors","environments"]`, пак `world_locations`, credits для `env_camp_foothold`.
- **Загрузка в рантайме:** `GameSession.load_world_model(floor_id)` → `FloorContentAdapter.load_floor(content_registry, floor_id)`; сцену мира монтирует `WorldScreen`/`WorldHost` (`docs/WORLD_EXPLORATION.md` §4).

---

## 6. Общие каталоги (`content/{items,equipment,abilities,classes,races,environments,factions,audio}`)

Единые схемы (JSON), глобально уникальные `id`, ссылки `<kind>/<id>`. Общие поля любой записи: `schema_version`, `id`, `name`, `description`, `tags[]`, `visual` (опционально: `sprite_key`/`icon`/`art`), `audio` (опционально: `sfx`/`voice`).

| Каталог | Схема | Ключевые поля | Связи и текущее соответствие |
|---|---|---|---|
| `items/` | `item/1` | `kind` (consumable/treasure/quest/key), `rarity`, `value_gp`, `stack_max`, `use_effect` (например, `heal_dice: "2d4+2"`), `visual.icon` | Ссылки из инвентарей, наград, сундуков. **Факт:** `data/rpg/items.json` (929) + `item_restoration_draught`; перенос/обёртка — §10. `equipment` ссылается на `items` или содержит собственные записи (политика: экипировка — свой каталог, при необходимости `item_ref`). |
| `equipment/` | `equipment/1` | `slot` (weapon/armor/shield/trinket), `damage_dice*`, `damage_type`, `defense_bonus`, `properties[]`, `value_gp`, `proficiencies[]`, `visual.icon` | Ссылки из `hero.json` (`equipment.weapon/armor/trinket`), `classes` (ограничения владений). Опирается на `RpgEquipmentService` (факт). |
| `abilities/` | `ability/1` | `kind` (active/passive/reaction/spell-like), `min_level`, `activation` (action/bonus/reaction), `uses`/`cooldown`, `target` (self/ally/enemy/all_enemies/all_allies), `range`, `effects[]` (allowlist типов: `damage_dice`, `heal`, `self_damage`, `condition_apply`, `action_grant`, `defense_bonus`, `move`, ...), `visual.fx`, `audio.sfx` | Ссылки из `classes`, `creatures`, `hero.json`. **Факт:** `data/rpg/class_abilities.json` (40) + `abilities.json` (6 — «характеристики»-эффекты, отдельного смысла «способности»; не путать), `spells.json` (528). Новый общий `abilities/` объединяет классовые способности (классовые — по-прежнему в `data/rpg/class_abilities.json` до этапа 10), существа ссылаются на `<ability_ref>`. |
| `classes/` | `class/1` | `id` (совместимый `class_warrior`...), `role` (warrior/guardian/archer/mage/support + хоумбрю), `hit_die`, `primary_abilities[]`, `proficiencies[]`, `spellcasting` (опц.), `visual` (классовый визуал: `visual/sprites/*`, `visual/identity/*`), `starting_equipment_refs[]`, `ability_refs[]` | Ссылки из `heroes` (`data.rpg.class_ref`), `creatures` (редко), генератора (`data/hero_generator.json` `class_ids`). **Факт:** `data/rpg/classes.json` (36), 20 играбельных; `hero_generator.json` (20 классов). |
| `races/` | `race/1` | `ability_bonuses`, `traits[]`, `languages[]`, `visual` (опц.), `lore_ref` | Не определяет жёстко класс/характер (директива §8). **Факт:** `data/rpg/races.json` (87). |
| `environments/` | `environment/1` | `kind` (tower_floor/camp/town/wild/ruins/dungeon), `tilesets[]` (`sheet`, `tile_size: 16`, `tiles`), `palette[]`, `ambient_light`, `weather[]`, `music_ref`/`ambient_ref`, `collision_hints`, `autotile_rules` | Новый каталог (сейчас ближайшее — `data/hub_locations.json` как точки хаба). Используется `floors` (`config.environment_ref`) и сценой мира. |
| `factions/` | `faction/1` | `id`, `name`, `kind`, `relations` (другие фракции), `emblems`/`colors`, `lore_ref`, `reputation_hooks` | Новый каталог (для Narrative этапа 8/10; сейчас нет). |
| `audio/` | `audio/1` (реестр `audio/audio.json`) | `key`, `file`, `bus` (Music/SFX/Voice/UI/Ambient), `gain_db`, `loop`, `variants[]`, `preload` (bool, по умолчанию false) | Новый каталог (аудиофайлов сейчас 0 — факт). Ссылки из героев/существ/этажей/UI через `audio.<key>`. |

---

## 7. ContentRegistry и загрузчики

### 7.1 Состав (целевые классы, `scripts/infrastructure/content/`)

| Класс | Ответственность |
|---|---|
| `ContentRegistry` | Единая точка доступа: манифест, индексы видов, ленивая загрузка через зарегистрированные загрузчики, кэш, разрешение ссылок, глобальная проверка, ошибки, выгрузка. Без знания форматов конкретных сущностей (делегирует загрузчикам). |
| `ContentLoader` (базовый контракт) | `kind()`, `load_index(base_dir)`, `load_entity(ctx, kind, id)`, `validate(ctx, entity)`, `errors()`, `last_error`. |
| `HeroContentLoader` | `heroes/*`: `hero.json`, ссылки на ассеты, `dialogue/*`, костюмы. **Факт H1 (2027-01-01):** существующий `scripts/infrastructure/hero_content_loader.gd` **расширен на месте** (не переименован, legacy-API `load_starting_party`/`load_hero_templates` сохранён; файл подключён в ~35+ файлах / 44 preload-ссылки) методами authored-героев: `validate_authored_hero`, `authored_hero_to_runtime`, `build_authored_hero_view`, `read_authored_starter_pool`/`validate_starter_pool`, `resolve_authored_asset_path`, `select_starter_hero_id`. **Второй загрузчик `scripts/infrastructure/content/hero_content_loader.gd` не создавался** (дублирование не нужно): вместо него тонкий адаптер `scripts/infrastructure/content/authored_hero_adapter.gd` связывает `ContentRegistry.set_kind_validator("heroes", …)` с этим загрузчиком и проверяет стандартный путь `heroes/<id>/hero.json` + стартовый пул. UI не строит пути контента: view-модель с разрешёнными путями отдаёт `HeroContentLoader` через `GameSession.get_authored_hero_view(…)/get_authored_views(…)`; `AssetLibrary.texture_from_path(path)` и `HeroShowcase` (`scripts/presentation/ui/hero_showcase.gd`) только загружают/проигрывают. `ProceduralArt` остаётся fallback для не-authored героев. |
| `CreatureContentLoader` | `creatures/*`: `creature.json`, варианты, ссылки, ассеты. |
| `FloorContentLoader` | `floors/*`: `floor.json`, `map/`, `rooms/`, `objects/`, `encounters/`, `npcs/`, `rewards/`; индексы комнат/встреч объекта этажа. |
| `CatalogContentLoader` (или отдельные `Item/Equipment/Ability/Class/Race/Environment/Faction`-загрузчики по мере надобности) | Общие каталоги `items/equipment/abilities/classes/races/environments/factions`. |
| `AudioContentLoader` | `audio/audio.json` и аудиофайлы (без загрузки потоков в память). |
| `ContentValidator` | Полная проверка: схемы → id → ссылки (2 прохода) → ассеты → кросс-сущности. CLI: `tools/validate_content.gd -- --check` (exit 1 при ошибках). |
| Адаптеры legacy | `RpgCatalogAdapter` (обёртка `RpgCatalogLoader`), `LegacyDataAdapter` (`data/*.json`: `hero_generator.json`, `gacha_banners.json`, `battle_rules.json`, `professions.json`, `missions.json`, `hub_locations.json`, `hub_events.json`, `guild_activities.json`). |

### 7.2 API `ContentRegistry` (контракт; имена могут быть уточнены на этапе 1)

```gdscript
class_name ContentRegistry      # RefCounted; владелец — Application (не глобальный синглтон)
func configure(base_dir: String, loader_ctx: Dictionary) -> void
func load_manifest() -> bool                                  # content/manifest.json; false + last_error/errors()
func available_kinds() -> PackedStringArray
func read_index(kind: String) -> Dictionary                   # content/<kind>/index.json (лениво, кэш)
func has(kind: String, id: String) -> bool
func get_entity(kind: String, id: String) -> Dictionary       # глубокая копия; {} при ошибке + error
func require_entity(kind: String, id: String) -> Dictionary   # как get_entity, но фиксирует ошибку «обязательная сущность»
func list_ids(kind: String) -> PackedStringArray              # отсортировано, детерминированно
func get_index(kind: String, index_name: String) -> Dictionary# напр. индексы kinds: "floors/floor_001/rooms"
func resolve_ref(ref: String) -> Dictionary                   # "<kind>/<id>" → сущность или ошибка unknown_ref
func validate_all(opts: Dictionary = {}) -> Array             # массив ContentError; [] — чисто
func errors() -> Array
func last_error() -> String
func unload(kind: String) -> void                             # освобождение кэша (память Android)
func stats() -> Dictionary                                    # загружено/кэш/ошибки/время
```

Правила: реестр **не** знает абсолютных путей в бизнес-логике; базовый каталог и пути индексов инжектируются; загрузка ленива (манифест → индекс вида по запросу → сущность по запросу); кэш с `unload`; `GameSession` перестаёт держать `_get_*`-кэш и загрузчики напрямую (этап 1).

**Факт этапа 1 (PR #55, M1):** реализовано в `scripts/infrastructure/content/content_registry.gd` и `legacy_content_adapter.gd` (без `class_name` — локальные `preload`-алиасы, как во всём проекте; `configure(base_dir, ctx)` поддерживает `ctx.event_bus`). Уточнения контракта, принятые на этапе 1:
- **`schema_version` обязателен** в `manifest.json`, `index.json` и файле сущности; поддерживается версия `1` (иначе `missing_field`/`bad_type`/`schema_version_unsupported`). `manifest.json`: `content_version` (непустая строка) обязателен; `packs`/`kinds` — необязательные массивы; `kinds` может перечислять виды контента (для `available_kinds`/`validate_all`), каталоги видов с `index.json` также обнаруживаются автоматически.
- **Индекс вида** `content/<kind>/index.json`: `schema_version`, необязательный `kind` (должен совпадать), `entries:[{id, path}]` **или** `ids:[...]` (тогда путь сущности по умолчанию `<kind>/<id>.json`); `id` — `[a-z0-9_]` ≤ 64, `path` — относительный путь внутри `base_dir` (без `..`/абсолютных/`\`); дубликаты id → `duplicate_id`; порядок `entries`/`list_ids` детерминирован (сортировка по id); лимит 4096 записей (`limit_exceeded`).
- **Сущность** `<base_dir>/<path>`: JSON-объект с `schema_version`; необязательное `id` должно совпадать с запрошенным (`bad_id`); наружу отдаётся глубокая копия; кэш по `(kind,id)`; `require_entity` дополнительно фиксирует `missing_required_entity`.
- **Под-индекс** `get_index(kind, name)` читает `<base_dir>/<kind>/<name>.json` (например `get_index("floors/floor_001", "rooms")` → `content/floors/floor_001/rooms.json`), пустой `name` возвращает индекс вида.
- **Виртуальные RPG-виды** (`spells`, `skills`, `races`, `classes`, `subclasses`, `backgrounds`, `class_abilities`, `items`, `monsters`, `conditions`, `feats`, `progression`) разрешаются через legacy-адаптер `rpg_catalogs` (`get_entity`/`has`/`list_ids`/`read_index`/`resolve_ref`); `resolve_ref("floors/<floor_id>/rooms/<room_id>")` (≥3 сегментов) читает `<base_dir>/<ref>.json`.
- **Legacy-адаптеры** (10 видов: `battle_rules`, `guild_activities`, `gacha`, `hero_content`, `hero_generator_config`, `hub`, `hub_events`, `missions`, `professions`, `rpg_catalogs`) доступны через `legacy_kinds()`, `legacy_data(kind)` (ленивая загрузка/кэш; та же семантика, что прежние `_get_*` сессии), `legacy_error`, `legacy_attempted`, `legacy_loader`/`set_legacy_loader` (замена загрузчика сбрасывает кэш), `reset_legacy`, `set_legacy_data`/`error`/`attempted`. `hub_events` получает индекс профессий из `professions` через реестр; `rpg_catalogs` кэширует только непустой результат; `hero_content` — попытка один раз до `reset`; `guild_activities` кэширует fallback; `battle_rules` fallback не помечает попытку успешной (повтор при следующем обращении).
- **Ошибки** — структурированные `{code, kind, id, file, field, message, hint}` (`file_not_found`, `invalid_json`, `schema_version_unsupported`, `missing_field`, `bad_type`, `bad_id`, `duplicate_id`, `unknown_ref`, `missing_required_entity`, `limit_exceeded`); `errors()` — копия накопленных (≤256), `last_error()` — строка, `clear_errors()`; ошибки не залипают в кэше; `validate_all(opts={"refs": true})` возвращает ошибки текущего вызова (индексы/сущности/ссылки `*_ref`/`*_refs`/`ref`, кроме `legacy:`) и добавляет их в `errors()`.
- **События:** при переданном `EventBus` реестр публикует `content_loaded` (`{kind, id, content_version?}` — манифест, индекс/сущность при первой загрузке, восстановление legacy-вида) и `content_error` (`{kind, id, code?, error}`); кэшированные чтения событий не повторяют.
- **`stats()`** — `{base_dir, manifest_loaded, available_kinds, indexes_cached, sub_indexes_cached, entities_cached, errors, last_error, legacy:{kind:{attempted, cached, error}}}` (без таймеров — детерминированно). **`unload(kind)`** сбрасывает индексы/под-индексы/сущности вида и legacy-адаптер (если `kind` — legacy-вид).
- `available_kinds()` включает и legacy data-виды (`battle_rules`, `hub`, `professions`, …), и виртуальные RPG-виды, и виды контента из manifest/каталогов: это интроспекция реестра. Для legacy data-видов обобщённые `read_index`/`get_entity`/`list_ids` не предназначены — их данные читаются через `legacy_data(kind)` (виртуальные RPG-виды, наоборот, поддерживаются и обобщённым API, и `resolve_ref`).
- `content/manifest.json` создан в этапе 1: `schema_version 1`, `content_version "0.1.0"`, `kinds: []`, один legacy-пак (`legacy: true`). **Факт H1 (2027-01-01):** `content_version "0.2.0"`, `kinds: ["heroes"]`, пак `authored_heroes`; первая сущность — `content/heroes/magnus/hero.json` (`content/heroes/index.json`, `starter_pool.json`), `HeroContentLoader`/`AuthoredHeroAdapter`, CLI `tools/validate_content.gd -- --check` (exit 0). `ContentRegistry.validate_all()` дополнен: (а) `set_kind_validator(kind, callable)` — валидаторы видов, подключаемые адаптерами (реестр не знает схем); (б) глобальная проверка уникальности id между видами контента (`duplicate_global_id`).
- `GameSession` больше не содержит файлового I/O и путей `res://data/...`: доступ к данным — только через `ContentRegistry` (фасад-делегаты `get_*`/`_get_*` и прокси-совместимость приватных полей/загрузчиков для существующих тестов). Единственное статическое обращение — чистая функция `HubEventsLoader.render_text` (без I/O), сохранена для совместимости форматирования журнала.

### 7.3 Индексы и manifest

- `content/manifest.json`: `schema_version`, `content_version`, `packs[]` (имя, список `kind`, `sha256` файлов/индексов), `credits[]` (ассеты/лицензии). Манифест не перечисляет все сущности — только паки и индексы (лёгкий старт).
- `content/<kind>/index.json`: `schema_version`, `kind`, `ids[]` (или `entries: [{id, path}]` для сущностей-файлов), `sha256` содержимого (опционально; для `--check`).
- Ленивость: загрузка `heroes` не тянет `floors`; вход в `content/floors/floor_001` не читает `floor_002`; `monsters.json` (5.46 МБ, факт) не парсится, пока нет ссылки/запроса.

### 7.4 Совместимость с сохранениями

- Сохранение хранит **id контента строками** (`floor_id`, `room_id`, `object_id`, `encounter_id`, `npc_id`, `hero_id`, `costume_id`) и версию контента (`content_version` на момент сохранения) — не индексы и не пути.
- При загрузке: неизвестный/удалённый контент — **данные пользователя не удаляются**; секция помечается как «неизвестная»/`orphaned` и сохраняется; игра предлагает безопасный fallback (пропуск сущности/переход в лагерь), ошибка пишется в лог; валидатор контента заранее сообщает о несоответствии. Конкретная политика (коды, поведение) фиксируется вместе со схемой сейва v3 (`ARCHITECTURE.md`, этап 3) и тестируется.
- **Факт этапа 3 (`docs/SAVE_SYSTEM_V3.md` §7–§8):** валидатор v3 **структурный, не контентный**: ссылки `floors/<floor>`, `floors/<floor>/rooms/<room>`, `/objects/<persistence_id>`, `/npcs/<npc_id>`, `/encounters/<encounter_id>`, `/triggers/<trigger_id>`, `/rewards/<reward_id>` проверяются по форме (slug/префикс/лимиты), но существование id в контенте не требуется; неизвестные id в `exploration` (комнаты/объекты/встречи/триггеры/флаги/награды/предметы) и `npcs` сохраняются при загрузке и повторном сохранении. Неизвестная сохранённая `location_ref` при открытии мира не открывается — безопасный fallback в лагерь (`camp_foothold`), при этом остальные неизвестные записи остаются в сессии/сейве (обновляется только фактическая текущая точка `location_ref/room_ref/position`). `content_version` на момент сохранения пишется из `ContentRegistry.content_version()`; для мигрированного v2-сейва — `"0.0.0"` до следующего сохранения. Секция `roster`/`hero_sparks` не добавлялась (ожидает решения владельца, `docs/AUTHORED_HEROES.md` §9). Тесты: `test_save_v3_migration.gd`, `test_world_persistence.gd`, `test_save_manager.gd` (неизвестные id).
- Переименование id контента запрещено в пределах одной мажорной версии контента; при переименовании — алиас (`"aliases": ["old_id"]`) и повышение `schema_version`/`content_version` с записью в `docs/DECISIONS.md`.

### 7.5 Связи с Presentation (визуал/аудио)

- `CharacterVisual` (Presentation, `scripts/presentation/content/`): резолвер `hero_id + costume_id + class_ref` → текстуры/кадры/анимации/аудио; источник правды — `animations/animations.json` и `sprites/`; `AnimatedSprite2D`/`SpriteFrames` собираются из данных; `AnimationPlayer` не обязателен. Порядок: контент → классовый визуал → `ProceduralArt` fallback (`TEST`-совместимо). **Факт H1:** роль резолвера выполняют (без жёстких путей в UI) `HeroContentLoader.build_authored_hero_view` (view-модель с разрешёнными путями + fps/loop/кадры/события) и `HeroShowcase` (проигрывание по манифесту, `advance(delta)` детерминирован, nearest; сигналы `frame_changed`/`event_triggered`/`animation_finished`); `GameView` показывает authored identity в карточках/панели и оверлей «Витрина героя» (только для authored-героев). `BattleArena`/`ProceduralArt` пока используют прежний fallback (интеграция authored-анимаций в арену — этап 5/9).
- `AssetLibrary` (факт) сохраняет существующий API и остаётся fallback-слоем; добавлен `texture_from_path(path)` для уже разрешённых путей контента (импортированный ресурс → PNG из байтов; кэш по пути); 122 существующих ассета и `assets/generated/manifest.json` не изменены (`test_procedural_assets`/`test_battle_arena` зелёные).
- Аудио: `AudioDirector` (Presentation; создаётся на этапе 9) читает `content/audio/audio.json`, играет по `audio`-ключам; шины `Master→Music/SFX/Voice/UI/Ambient`; по умолчанию — без предзагрузки тяжёлых потоков (музыка — `load_threaded_request`), выгрузка при смене сцены.

---

## 8. Миграция существующего в Content System (без дублирования)

### 8.1 Что уже есть (факт этапа 0)

- 10 JSON-загрузчиков (`scripts/infrastructure/*.gd`, все `RefCounted`, строгая валидация, `last_error`, ошибка → `{}`/`[]` + предупреждение): `rpg/rpg_catalog_loader.gd` (1946 строк, 13 каталогов + manifest, sha256, 2-проходная проверка ссылок), `hero_content_loader.gd` (149), `gacha_content_loader.gd` (394), `hub_loader.gd` (235), `hub_events_loader.gd` (258), `professions_loader.gd` (406), `missions_loader.gd` (166), `hero_generator_config_loader.gd` (511), `guild_activities_loader.gd` (83), `battle_rules_loader.gd` (183).
- `GameSession` (`scripts/application/game_session.gd`, 3968 строк) держит ленивые кэши и обёртки `_get_*` (`_get_battle_rules` :250, `_get_hub_content` :389, `_get_hub_events_content` :416, `_get_professions_content` :723, `_get_gacha_content` :3031, `_get_missions` :3555, `_get_rpg_catalogs` :3814, `_get_hero_generator_config` :3936, `_ensure_guild_activities` :3873, `_ensure_content_heroes` :3784). В `game_session.gd` нет путей `res://data/...` (они в `DEFAULT_PATH` загрузчиков) — загрузчики уже принимают путь параметром.
- Данные: `data/heroes.json` (5 героев `h001`–`h005`, поля `id,name,class,rarity,hp,attack,defense,rpg,life`), `gacha_heroes.json` (19 шаблонов `g101`–`g119`), `hero_generator.json` (22 корневых поля, 20 классов, 7 народов, 10 предысторий, пулы имён/личности, 57 запрещённых имён), `gacha_banners.json` (2 баннера), `hub_locations.json` (10 точек), `hub_events.json` (18+5+6), `professions.json` (6), `missions.json` (9), `guild_activities.json` (5), `battle_rules.json` (38 ключей). `data/rpg/*`: 13 каталогов (abilities 6, skills 18, races 87, classes 36, subclasses 241, backgrounds 86, class_abilities 40, spells 528, items 929, monsters 2675, conditions 20, feats 105, progression 20) + `manifest.json` (`content_version` 2.1.0, sha256, 4 источника).
- Визуал: `ProceduralArt` (3983 строки; `SUPERSAMPLE=2` + `INTERPOLATE_BILINEAR`, 122 PNG в `assets/generated/`, `manifest.json` с `sha256`/`pixel_sha256`), `AssetLibrary` (310 строк; порядок: импортированный ресурс → PNG из байтов → `ProceduralArt` fallback), `tools/build_placeholder_assets.gd` (`--check`). Сопоставление id → (класс, редкость) захардкожено в `ProceduralArt.HERO_SPECS` (24) и дублирует `data/heroes.json`/`gacha_heroes.json` (синхронизируется тестом); враги — по отображаемому имени (`ENEMY_SPECS`, 3, совпадает с `battle_rules.enemy_names`); обыватели — `CITIZEN_PROFESSION_IDS` (6).
- RPG-модели (`scripts/domain/rpg/`): `RpgProfileModel`, `RpgProgressionService`, `RpgCombatService`, `RpgEquipmentService`, `RpgSkillCheckService` — все принимают `catalogs` = результат `RpgCatalogLoader.load_all()`.
- `HeroGenerator`: `generate(seed, catalogs, config, options)`, `generate_fallback`, `validate_hero`, `generate_person_name`, `config_has_rarity`; детерминирован (FNV-1a + xorshift32), id `hero_<8hex>`.
- `ContentRegistry`/`WorldLoader`/`HeroContentLoader` (нового формата)/`CreatureContentLoader`/`FloorContentLoader`/каталога `content/` — **нет** (проверено; упоминания только в планирующих документах).

### 8.2 Решение по каждому существующему элементу

| Существующее | Решение | Когда (этап) | Почему без дублирования |
|---|---|---|---|
| `RpgCatalogLoader` + `data/rpg/*` (13 каталогов + manifest) | **Сохранить как есть**; обернуть `RpgCatalogAdapter` в `ContentRegistry`; `kind`-ссылки совместимы (`spells/...`, `monsters/...`) | 1 | Уже версионируемый каталог с sha256 и строгой валидацией — прототип Content System; копировать в `content/` не нужно |
| `data/heroes.json` + `gacha_heroes.json` | **Перенести** в `content/heroes/<id>/hero.json` (те же id/поля) на этапе 2; на этапе 1 — адаптер `HeroRosterLoader` | 1 (адаптер) → 2 (перенос) | Не держать два источника: `hero.json` становится единственным; `HeroContentLoader` (старый) → тонкий адаптер на время миграции |
| `data/hero_generator.json` | **Оставить** как конфигурацию генератора (не каталог сущностей); `ContentRegistry` отдаёт через адаптер; при переносе шаблонов/пулов в `content/` — отдельным решением (этап 10) | 1 | Генератор — производитель, а не контент-единица |
| `data/gacha_banners.json` | **Оставить** как механическую конфигурацию до переработки призыва (этап 7/10: Круг Призыва) | 7/10 | Баннеры — правила механики, не сущность мира |
| `data/battle_rules.json`, `data/guild_activities.json`, `data/hub_events.json`, `data/professions.json`, `data/missions.json`, `data/hub_locations.json` | **Обернуть адаптерами**; `hub_locations`/`hub_events`/`missions`/`professions` постепенно мигрируют в `content/` (пространственный лагерь — `floors`-модель; поручения — `Narrative`/`missions`-контент); до миграции — единственный источник — `data/` | 1 (адаптеры), 7–8 (миграция по нужде) | Не переписывать работающее; чистый шов реестра |
| `HeroGenerator` | **Сохранить**; получает `catalogs`/`config` через реестр; `hero_<8hex>` — runtime, не контент | 1 | Контент героев — данные; генератор — алгоритм |
| RPG-модели (`RpgProfileModel` и др.) | **Сохранить**; вход — данные из реестра (копии, не мутируются) | — | Домен не знает про файлы |
| `AssetLibrary` + `ProceduralArt` + `assets/generated` (122 PNG) | **Сохранить** как слой плейсхолдеров/fallback; расширить порядок поиска контентом; 122 PNG и их тесты не трогать | 2 (расширение), 9 (пиксельные ассеты) | `content/` хранит только новые пиксельные ассеты; `assets/generated` не перегенерируется под `content/` (иначе `--check` увидит лишние PNG) |
| `GameSession` `_get_*`-кэши и загрузчики | **Перенести** логику загрузки/кэша/ошибок в `ContentRegistry`; `GameSession` получает контент через реестр | 1 | TD-61; снимает god-object |
| `SaveManager` (`scripts/core/save_manager.gd`, 901) | **Перенести** в `scripts/infrastructure/` и расширить схемой v3; `SaveMigrations.LATEST_SCHEMA_VERSION` 2 → 3 | 1 (перенос), 3 (v3) | Сейв хранит id контента строками; политика §7.4. **Факт этапа 3:** схема v3 реализована, `LATEST_SCHEMA_VERSION = 3`; перенос в `infrastructure` отложен (34 preload-ссылки; TD-61), `SaveManager` остаётся в `scripts/core/save_manager.gd` |
| `ProceduralArt.HERO_SPECS`/`ENEMY_SPECS`/`CITIZEN_PROFESSION_IDS` (дублируют данные) | На этапе 2–9 **заменить** чтением из контента (id → класс/редкость/визуал), списки — из реестра; тесты синхронизации обновить осознанно (проверки сохранить) | 2/9 | Устраняет ручную синхронизацию; до замены — тесты паритета остаются |
| `data/rpg/monsters.json` (2675) | **Остаётся** RPG-каталогом (`monsters/<id>`); контентные существа ссылаются `rpg_ref`; массовый перенос не нужен | 4 | 2 675 записей — справочная механика; контент существ — отдельные авторские единицы |
| `data/rpg/items.json` (929), `spells.json` (528), `classes.json` (36), `races.json` (87) | На этапе 10 — выборочно в `content/{items,abilities,classes,races}` (с `source`-тегом) при необходимости; до тех пор — legacy-виды через адаптер | 10 | Не копировать всё; переносить только то, что нужно игре |

### 8.3 Волны миграции

- **M0 (этап 0, этот PR):** только документация (этот файл, `ARCHITECTURE.md`, `ROADMAP_V2.md`). Код/данные не меняются.
- **M1 (этап 1) — выполнено (PR #55):** `ContentRegistry` + `LegacyContentAdapter` над существующими 10 загрузчиками; перенос загрузки/кэша/ошибок из `GameSession` (фасад-делегаты); `content/manifest.json` (0.1.0, `kinds: []`, `legacy`-пак); `tests/test_content_registry.gd`; все существующие наборы зелёные, `GameSession` без файлового I/O/путей (тест границ).
- **H1 (этап 45, 2027-01-01) — выполнено (ветка `feature/authored-heroes-magnus`, PR открыт):** первый авторский герой `content/heroes/magnus/` (hero.json + identity + sprites 28 кадров + animations.json + audio + dialogue), `content/heroes/index.json`, `starter_pool.json`, `content/manifest.json` 0.2.0 (`kinds: ["heroes"]`, пак `authored_heroes`); расширение `hero_content_loader.gd` + `AuthoredHeroAdapter` + `ContentRegistry.set_kind_validator` + `duplicate_global_id`; `tools/build_hero_assets.gd` и `tools/validate_content.gd -- --check`; runtime-конвертация/стартовый пул/витрина `HeroShowcase`; тесты `test_authored_heroes.gd`, `test_hero_animation.gd`, `test_hero_showcase.gd`. Подробно — `docs/AUTHORED_HEROES.md`.
- **M2 (этап 2):** `content/heroes/` — авторские герои по стандарту H1 (Магнус уже есть; остальные 9 — после утверждения стандарта владельцем; перенос 24 legacy-героев `h001–h005`/`g101–g119` не обязателен и выполняется по решению/этап 10), `content/floors/camp_foothold/`, `content/floors/floor_001/` (пилотный этаж), `content/environments/` (первый тайлсет), `content/creatures/` (2–3 существа среза), `content/audio/audio.json` (каркас); `CreatureContentLoader`/`FloorContentLoader` + расширение `tools/validate_content.gd` на новые виды (загрузчик героев и валидатор authored-героев уже есть из H1 — не дублировать); переключение отображения героев на `content/` (уже для authored-героев: identity + `HeroShowcase`; ведущий герой в мире — по стандарту H1).
- **M3 (этап 4):** `encounters/`, `rewards/` этого этажа; существующие 3 имени врагов заменяются существами из данных.
- **M4 (этап 7):** пространственный лагерь и NPC/расписания — в `floors`-модель; `professions`/`missions`/`hub_events` — по мере переработки.
- **M5 (этап 9):** пиксельные спрайты/анимации/тайлсеты/UI/шрифты/звук в `content/`; `CharacterVisual`/`AudioDirector`; `ProceduralArt` остаётся fallback.
- **M6 (этап 10):** новые этажи/регионы/герои/существа/классы/предметы и (выборочно) общие каталоги `items/equipment/abilities/classes/races/factions`.

---

## 9. Производительность Android и ленивая загрузка

- **Индексы и ленивая загрузка:** старт читает `content/manifest.json` и только нужные индексы видов; сущности — по требованию; в кадре — только ресурсы текущей локации; `unload(kind)`/выгрузка при смене этажа.
- **Без тяжёлых preload:** запрещены `preload` больших JSON/текстур/аудио; `data/rpg/monsters.json` (5.46 МБ) и `items.json` (1.44 МБ) — по требованию; аудио-потоки — `load_threaded_request` (музыка) / короткие SFX в пуле; текстуры — атласы/тайлсеты.
- **Ориентиры бюджета (уточняются замерами на этапах 2/3/9):** текстуры контента ≤ ~25 МБ (RGBA8, без mipmaps, ETC2 для пиксель-арта не включать — «мылит»); аудио ≤ ~40 МБ; активный кэш спрайтов LRU ≤ ~16 МБ; `data/` в сборке ≤ ~10 МиБ до сжатия/выборочной упаковки (`data/` ≈ 8.94 МиБ, факт; TD-64); время входа в локацию — ориентир ≤ 1.5 с; инициализация реестра — не блокирует первый кадр (лениво).
- **Сохранение параметров при росте контента:** число файлов в `content/` растёт, но стоимость старта зависит от `manifest.json` + используемых видов, а не от общего числа сущностей; валидация `validate_all` — офлайн/инструмент (`tools/validate_content.gd`), не в рантайме (в рантайме — только мягкая проверка загружаемого).
- **Примерный формат манифеста** не должен перечислять все сущности (запрет: один гигантский JSON).

---

## 10. Стратегия тестирования Content System

**Стиль (факт проекта):** отдельный файл `tests/test_*.gd`, `extends SceneTree`, собственные `_check(condition, message)`, итог `print("<Name> tests: N passed, M failed")`, `quit(1 if _failed > 0 else 0)`; запуск `Godot --headless --path . --script res://tests/test_<name>.gd` (агрегатора нет). Все 51 существующих набора остаются зелёными (при осознанном изменении ожиданий проверки сохраняются).

**Новые наборы (имена — проектируемые; состав уточняется на этапе 1):**

| Набор | Что проверяет (требования директивы §16) |
|---|---|
| `test_content_manifest.gd` | `manifest.json`: схема, `content_version` (semver), паки/индексы, `sha256`/`--check`, отсутствующий/битый манифест → понятная ошибка, будущая `schema_version` → `schema_version_unsupported` |
| `test_content_registry.gd` | `ContentRegistry`: ленивость (загрузка `heroes` не читает `floors`), кэш/`unload`, детерминированный порядок `list_ids`, копии (вход не мутируется), `resolve_ref`, ошибки не «залипают», `GameSession` не читает файлы напрямую (граничный тест по исходнику, как в существующих тестах слоёв) |
| `test_content_validation.gd` | **Уникальность id**: внутри вида (`duplicate_id`) и глобально между видами `content/` (`duplicate_global_id`, этап H1; legacy/RPG-виды проверяются своими загрузчиками); формат id; `missing_field`/`unknown_field`/`bad_type`/`out_of_range`; лимиты |
| `test_content_links.gd` | **Ссылки корректны**: все `*_ref`/`*_refs` разрешаются; `unknown_ref` с путём/полем/подсказкой; 2-проходная проверка (сущность ссылается на ещё не загруженную); циклические ссылки допустимы там, где предусмотрены (комнаты ↔ переходы), недопустимые циклы — ошибка |
| `test_content_errors.gd` | **Понятные ошибки**: битый JSON, отсутствующий файл, отсутствующий обязательный ассет (`missing_asset`), `manifest_mismatch`, будущая версия; игра не падает, fallback, `last_error`; ошибка не кэшируется (повторная попытка) |
| `test_content_reuse.gd` | **Переиспользование ресурсов**: классовый визуал (`class_visual`) используется героем без собственных спрайтов; комната переиспользуется двумя этажами по ссылке без копирования файлов; общая способность доступна нескольким существам/классам; общее аудио — одному файлу у нескольких записей; изменения базовой сущности видны ссылающимся; `deep-copy` входов |
| `test_content_variants.gd` | **Варианты не ломают базовые сущности**: `variants` существа (уровень/элита/босс/модификаторы) не меняют базовую запись; одинаковый seed/состояние → один и тот же выбор варианта; некорректный вариант (неизвестная способность/черта) отклоняется; костюмы героя не меняют `life`/RPG-профиль |
| `test_authored_heroes.gd` (**H1 226 → H2 285 проверок**; проектный `test_hero_content.gd` объединён сюда) | `hero.json`: схема/ошибки/уникальность id/ссылки RPG/life/starting_abilities/behavior/обязательный `kind`; H2: концепт Магнуса (гифф/паладин/SSR/5★, `stars`/`element`/`roles`, сигнатурные приёмы и цитата владельца, отсутствие старого «магуса», `docs/art/magnus`), опциональные мета-поля и их нормализация (trim), гибкий `full_art` (границы 128..1024, аспект 0.5..2.0, alpha, повреждённый IHDR), H1-сейв Магнуса и валидация мета-полей в сейве; `identity/`+`sprites/`+`animations/`+`audio/`+`dialogue/` PNG-размеры/альфа/кадры/fps/loop/события/orphan (`orphan_frame`/`orphan_asset`, дерево файлов героя); `ContentRegistry` kind `heroes` + валидатор + `duplicate_global_id`; стартовый пул (настраиваемость/детерминизм/выбор по seed на пуле из 1 и 2 героев; runtime-фильтр дублей/неизвестных); безопасность путей view/`AssetLibrary`; runtime-конвертация (в т.ч. JSON-only контент без PNG/WAV — экспорт), новая игра = Магнус без `HeroGenerator`; save/load v2 roundtrip и старые сейвы; `HeroGenerator` как dev-инструмент; `train_resident_class` → `authored_roster_only` в авторском ростере (вкл. `authored_fallback`), legacy — прежнее поведение; view-модель |
| `test_hero_animation.gd` (**H1 94 → H2 98**) | `HeroShowcase`: fps/loop/кадры/события (`hit`/`cast`) по манифесту, детерминизм `advance(delta)` (малые/большие delta, цикл/без цикла, завершение), huge delta (ограниченные сигналы/прыжок по модулю), `frames=null` (очистка спрайта), подпись view (вкл. class/events), nearest, identity/кадры через `AssetLibrary` (full_art 480×519, мета-заголовок 5★/Свет/Танк/Поддержка), переключение анимаций, пустое состояние |
| `test_hero_showcase.gd` (**H1 72 → H2 75**) | UI-smoke реальной сцены `main.tscn`: новая игра = Магнус с authored-портретом в карточках/панели; открытие/проигрывание/закрытие «Витрины героя» (full_art 480×519, fit-with-aspect, бокс 192×208, заголовок); обновление UI не сбрасывает анимацию; пустой выбор блокирует/очищает витрину; legacy-сейв — fallback и disabled-кнопка; адаптивные размеры 800×450/1280×720/1920×1080 (оверлей помещается; детерминированный idle) |
| `test_creature_content.gd` | `creature.json`: обязательные поля по директиве, `tactics`/`behavior`, варианты, `rpg_ref`, общий движок ИИ читает параметры (без per-creature кода) |
| `test_floor_content.gd` | `floor.json`/`map/`/`rooms/`/`objects/`/`encounters/`/`npcs/`/`rewards/`: схемы, связи, достижимость комнат (граф), точки входа/выхода, уникальность `persistence_id`, переиспользование комнат |
| `test_content_performance.gd` (этап 2/9) | Время инициализации реестра, чтения индекса, загрузки этажа; число читаемых файлов на старте (не зависит от общего объёма); память кэша |
| `tools/validate_content.gd -- --check` | Офлайн-проверка всего контента (аналог `build_placeholder_assets -- --check` и `rpg` manifest); exit 0/1; используется в регрессии |

**Проверки интеграции:** контент-система дополнительно тестируется через сценарные наборы вертикального среза (`test_vertical_slice_flow.gd` — E2E) и существующие наборы (`test_hero_content_loader`, `test_gacha_content_loader`, `test_rpg_catalog_loader`, `test_procedural_assets`, `test_battle_arena` и др.) — они должны оставаться зелёными.

**Риски для существующих тестов (известны заранее):**
- `test_procedural_assets.gd` жёстко фиксирует 122 спецификации, размеры, пути `res://assets/generated/...`, `asset_count`, `sha256`/`pixel_sha256` и паритет с живым рендером → контент класть только в `content/`, `assets/generated` не трогать; `-- --check` считает лишние PNG в `assets/generated` ошибкой.
- `test_battle_arena.gd` сравнивает `AssetLibrary` с генератором → новый резолвер не должен подменять существующие ответы `AssetLibrary` для 24 героев/3 врагов до этапа 9; делать «content → generated → procedural» только поверх.
- `test_hero_generator.gd`/`test_homebrew_classes.gd` требуют fallback-портрет/спрайт для произвольного `hero_<hex>` → процедурный fallback обязателен всегда.
- `test_project_settings.gd` проверяет `stretch/mode=canvas_items`/`expand`/orientation → смена настроек рендера для pixel art (этап 2) потребует осознанной правки теста с сохранением проверок.
- `test_procedural_assets.gd` проверяет паритет имён врагов (`enemy_names.size() == 3`, `ENEMY_SPECS` ↔ `battle_rules.enemy_names`), `test_battle_arena.gd` содержит проверку коллизии одинаковых имён врагов → замена 3 врагов на существ из контента (этап 4/5) требует осознанного обновления этих проверок с сохранением смысла и теста на два существа с одинаковым именем.
- `HeroContentLoader` (имя) и `AssetLibrary` (пути) — менять аккуратно и поэтапно; на переходный период — адаптеры и тесты совместимости.

---

## 11. Определение готовности Content System (по этапам)

- **Этап 1:** `ContentRegistry`/адаптеры работают поверх существующих данных; `GameSession` не читает файлы; все 51 набор зелёные; новые тесты реестра/валидации проходят; `--import`/headless smoke exit 0.
- **H1 (выполнено):** `content/heroes/magnus/` + `index.json` + `starter_pool.json` + manifest 0.2.0 (`kinds: ["heroes"]`); расширение `hero_content_loader.gd`/`AuthoredHeroAdapter`/`ContentRegistry.set_kind_validator`/`duplicate_global_id`; `tools/validate_content.gd -- --check` exit 0; `tools/build_hero_assets.gd -- --check` exit 0; тесты `test_authored_heroes.gd`/`test_hero_animation.gd`/`test_hero_showcase.gd`; `docs/AUTHORED_HEROES.md`.
- **Этап 2:** `content/floors` (лагерь + этаж 1), `content/creatures` (2–3), `content/environments` (первый тайлсет), `content/audio/audio.json`; загрузчики `CreatureContentLoader`/`FloorContentLoader` (герои — уже готовый расширенный `hero_content_loader.gd` + `AuthoredHeroAdapter` из H1); расширение валидатора + `--check`; тесты Content System зелёные; сохранения совместимы.
- **Этап 4/7/8/9/10:** расширение контента и каталогов по волнам M3–M6; каждый шаг — отдельный PR с тестами и `docs/CONTENT_ARCHITECTURE.md` в актуальном состоянии.

## 12. Открытые вопросы (не решаются этим документом)

1. Источник финальных пиксельных ассетов и звука (этап 9; внешняя зависимость) — вопрос владельцу (`docs/ROADMAP_V2.md` §8).
2. Название/канон мира и терминология (`tower_draft` — кодовое имя) — вопрос владельцу.
3. Окончательные имена загрузчиков и файлов (`index.json` vs манифест с сущностями) — уточняются на этапе 1 по фактической архитектуре; направление — ленивые индексы из этого документа.
4. Локализация: тексты контента сейчас на русском; вынос в ключи (`text_key`) — этап 10 (TD-66); формат ключей будет добавлен аддитивно.

---

## 4.4 Факт этапа 2B: `content/creatures/` (реализовано)

- **Структура:** `content/creatures/index.json` (`entries: [{id, path: "creatures/<id>/creature.json"}]`), `content/creatures/<id>/creature.json` (schema 1) + `sprites/idle.png` 48×48 (anchor (24,46), прозрачный фон; один idle-кадр — обоснование в `docs/WORLD_EXPLORATION.md` §8.2).
- **Поля `creature.json` (2B, плоская схема вместо примеров §4.1):** `id`, `name`, `description`, `type` (`construct/guardian/spirit/beast/undead/elemental/boss`), `origin`, `level` 1..99, `stats {hp, attack, defense, speed}`, `traits[]`, `abilities[] {id, name, description, type: attack|defend|special|passive}`, `tactical_preferences {targeting: nearest|weakest|strongest|random, engagement: melee|ranged|mixed, aggression: passive|normal|aggressive}`, `behavior {patrol, aggro_radius_px 0..640, idle_behavior}`, `variants[] {id, name, level, stat_multiplier 0.25..5.0, is_elite, is_boss, flags}`, `visuals {sprite, frame_size {width:48,height:48}, anchor {x,y}}`, `sounds {<key>: null|путь}`, `rpg_ref` (опционально, формат `<kind>/<id>`). Варианты/элита/босс — только данными; общий движок ИИ существ — этап 6.
- **Загрузчик/адаптер:** `scripts/infrastructure/content/creature_content_loader.gd` (`CreatureContentLoader`: `load_creature`, `validate_creature_entity`, `validate_creatures`; структурные ошибки `{code, kind, id, file, field, message, hint}`, коды `unknown_ref/schema_version_unsupported/bad_type/bad_value/missing_field/bad_id/duplicate_id/unsupported_field/file_not_found/bad_asset/bad_ref`), `creature_content_adapter.gd` (`CreatureContentAdapter`: kind-валидатор `creatures` в `ContentRegistry`). `GameSession`: `creature_content_adapter`, `load_creature_model(id)`, `get_creature_ids()`; `tools/validate_content.gd` регистрирует адаптер и требует kind `creatures` в manifest.
- **Существа 2B:** `ruin_sentinel` «Страж-автоматон» (уровень 2), `training_automaton` «Учебный автоматон» (уровень 3), `ruin_keeper` «Хранитель руин» (уровень 5, босс). Спрайты — оригинальная процедурная графика `tools/build_world_assets.gd` (`-- --check`, 36 файлов всего).
- **Тесты:** `tests/test_creature_content.gd` (178: реальные существа/варианты/PNG, `validate_all`, `GameSession`, 30 негативных кейсов, реестр-валидатор, boundaries). Строгая типизация `tactical_preferences.*`, `behavior.aggro_radius_px`/`idle_behavior`, `variants[].level`; срез только новых ошибок реестра.

---

## 5.5 Факт этапа 2B: `floor_001` и расширения схемы этажа (реализовано)

- **`content/floors/floor_001/`** (этаж 1 «Башня Завоевателей. Этаж 1 — Забытые руины»): 6 основных комнат (`room_entrance_hall`, `room_ruined_corridors`, `room_training_hall`, `room_mechanical_bridge`, `room_archive`, `room_guardian_hall`) + скрытая `room_secret_vault`; 19 объектов; 3 встречи; 7 наград; `map/map.json`; `scenes/world/floor_001.tscn` (общий `WorldScene`).
- **Расширения `floor.json` (обратно-совместимые):** `difficulty {tier, party_size_min, party_size_max, level_hint [min,max]}` и `links {parent_ref, previous_ref, next_ref, exits}` — валидируются, старые `camp_foothold` без `previous_ref`/с `null` допустимы.
- **Расширения `objects/<id>.json` → `interaction`:** `grants.reward_ref` (`floors/<floor>/rewards/<id>`, однократно через `first_time` + журнал application), `travel_to` (`floors/<id>` — переход на другую локацию при взаимодействии, Врата лагеря), `save_point: true` (точка сохранения — запрос сохранения). `grants` принимает `flags` и `reward_ref`.
- **Расширения комнат → `triggers[]`:** добавлен `kind: trap` (поля `ref` на объект с `type: trap`, `message`, `grants.flags`, `skip_if_flags`, `once`); `story`/`secret`-триггеры: `message`/`grants.flags`/`skip_if_flags` (в домене `secret` обрабатывается как story-подобное событие); `once` — строго bool; `id` триггеров/выходов/`links.exits` уникальны.
- **Перекрёстные проверки (аудит 2B):** `interaction.grants.reward_ref` и `on_victory.reward_ref` обязаны входить в `floor.rewards`; `travel_to`/`to_floor_ref` — в индекс `floors`; `creature_ref` — в индекс `creatures` (и файл); `variant` — в `variants[]` существа; межэтажный `to_spawn_id` — в спавны входной комнаты целевой локации.
- **Расширения `encounters/<id>.json`:** `level`, `trigger`, `battle`, `seed_salt`, `on_victory {flags[], reward_ref, floor_cleared}`, `waves[].entries[].{creature_ref, count (1..12), variant (из `variants[]` существа), level (1..99)}`; `creature_ref` проверяется на существование `content/creatures/<id>/creature.json`, `variant` — на наличие в `creature.json`.
- **Расширения `rewards/<id>.json`:** `entries[]` — ровно один ключ на элемент: `gold` (целое 0..1 000 000), `flag` (`[a-z0-9_]`), `item {id, name, quantity 1..99, category: loot|crystal|book|equipment}`.
- **`content/manifest.json` 0.5.0:** `kinds: ["heroes","floors","environments","creatures"]`, паки `world_locations` (2A/2B) и `creature_bestiary`, credits для `env_tower_floor_001` и `content/creatures`.
- **Окружение `env_tower_floor_001`:** тайлсет 16 px 8×4 (32 тайла), 21 спрайт, палитра 47 цветов; генератор `tools/build_world_assets.gd` (`--check`, 36 файлов). `tools/validate_content.gd -- --check`: `content_version=0.5.0, heroes=1, floors=2, environments=2, creatures=3, errors=0`.
- Подробности — `docs/WORLD_EXPLORATION.md` §8.

---

## V2.1: общий призыв, не-бойцы, забеги

**Статус:** решения владельца V2.1 от 2027-01-01 (этап 54), зафиксированные в `docs/CONCEPT_V2.md` §0 и `docs/DECISIONS.md`. **Реализация — этап N3** (кроме самих зафиксированных решений); текущие схемы `content/*`, загрузчики, валидатор и действующий призыв за золото в N1 не меняются. Ниже — целевая контентная модель для N3.

### 1. Один общий призыв и «Печати Зова»

- **Один общий пул призыва** за отдельную валюту **«Печати Зова»** (рабочее название). Отдельных баннеров-пулов «герои» и «обыватели» в целевой модели нет: призыв — единый общий пул.
- **Источники Печатей:** первые прохождения этажей, повторные забеги, автономные походы (экспедиции), задания. **Золото можно обменять на Печати**; обратный обмен (Печати → золото) не нужен. За реальные деньги Печати не продаются (донат отсутствует).
- **Редкости и pity сохраняются** (текущие принципы редкостей N/R/SR/SSR и гарантии pity переносятся на новую валюту; конкретные веса/цены/ресурс дубликата — настройка N3, без изменения редкостей и pity-механики).
- **Случайно выпадает:** боец / рабочий профессии / персонаж без профессии. Все — **авторские уникальные личности** (не процедурная генерация в основном ростере); личность, ценности, память/цели — в данных персонажа, совместимых с `docs/AUTHORED_HEROES.md` и Character Life.
- **Дубликат** не создаёт второй экземпляр, а даёт **ресурс развития персонажа** (название/модель ресурса и поля сохранения — N3, см. `docs/AUTHORED_HEROES.md` и `docs/SAVE_SYSTEM_V3.md`).
- **«Без профессии»** можно обучить профессии или боевому классу (обучение — N3; не-бойцы с профессией работают в хабе; в подземелья ходят бойцы или обученные до боевого класса).

### 2. Авторские не-бойцы и профессии

- Не-бойцы — полноценные живые личности (характер, память, отношения, цели), а не процедурные «обыватели» основного ростера: они входят в **общий призыв** как авторские персонажи с профессией или без неё.
- Профессии (еда, экипировка, лечение, материалы) и их носители описываются данными в Content System; формат/каталог авторских не-бойцов и профессий проектируется в N3 и валидируется общим валидатором (глобально уникальные id, ссылки, версии формата).
- В N1/N2 существующие `content/heroes/*` и legacy-обыватели/профессии сохраняются без изменений; перенос/расширение — N3/N5. Процедурная генерация остаётся инструментом разработки/тестов/legacy и не поставляет основных героев/не-бойцов в новую игру.

### 3. Этажи — забеги

- **Первое прохождение этажа** даёт уникальные награды (first-clear), звёзды и открывает следующий этаж.
- **Повторные прохождения (забеги)** дают ресурсы, опыт и случайный дроп по таблицам повторных наград.
- **На каждый забег сбрасываются:** комнаты/их состояние, сундуки, встречи, механизмы/ловушки/головоломки. Состояние забега отделено от постоянного прогресса.
- **Между забегами сохраняются:** открытые этажи, звёзды, сюжетные флаги, лор и кодекс.
- В контенте этажа разделяются данные постоянного прогресса (открытие этажа, звёзды, флаги/лор/кодекс) и данные забега (объекты/сундуки/встречи/механизмы, условия сброса, таблицы first-clear и repeat-наград). Валидатор N3 проверяет ссылки rewards/encounters/objects/flags.
- Для уже пройденных этажей предусматривается быстрый детерминированный **автоотчёт** с теми же последствиями (та же модель наград/последствий, детерминированный результат; перенос в N3).

### 4. Границы и совместимость

- **Сейчас (до N3):** действующий призыв за золото (100/900, редкости/pity/дубликаты-золото), `floor_001` как однократное прохождение в рамках сессии/v3, текущие схемы контента и сохранения v3 не меняются; `docs/SAVE_SYSTEM_V3.md` содержит только план будущих полей.
- **N3:** общий призыв/«Печати Зова», авторские не-бойцы/профессии в общем пуле, дубликаты → ресурс развития, обучение «без профессии», забеги/сброс/звёзды/карта, автоотчёт пройденных этажей; сохранения — по плану полей V2.1 (без потери v3-совместимости, с миграцией).
- Связанные документы: `docs/CONCEPT_V2.md` §0, `docs/DECISIONS.md`, `docs/AUTHORED_HEROES.md` (раздел V2.1), `docs/SAVE_SYSTEM_V3.md` (план полей V2.1), `docs/ROADMAP_V2.md` (N3).

## §6.x Вид `citizens` (этап N3a)

- `content/citizens/index.json` (`kind: "citizens"`) → `content/citizens/<id>/citizen.json` + `portrait.png` 48×48. Загрузчик/валидатор: `scripts/infrastructure/content/citizen_content_loader.gd` + `citizen_content_adapter.gd` (`set_kind_validator("citizens", …)`), регистрируются в `GameSession._init` и `tools/validate_content.gd` (аналогично `creatures`). `content/manifest.json`: `content_version 0.6.0`, kinds + `citizens`, pack `authored_citizens`, credits (`content/citizens`, `tools/build_citizen_assets.gd`).
- Схема: `id, name, title, rarity (N|R), profession_id ("" или профессия из data/professions.json, редкость совпадает), class_id ("" или класс из professions.talent.class_ids; обязателен при пустой профессии), biography, quote, personality{traits(9), values(7), bio, strengths, weaknesses, preferences}, appearance{hair, eyes, build, feature, height_cm}, portrait`.
- Портреты — оригинальные процедурные PNG (`tools/build_citizen_assets.gd`, `--check` — 6 файлов).
- Legacy-вид `zov_economy`: `data/zov_economy.json` (`ZovEconomyLoader`, `LegacyContentAdapter` kind `zov_economy`) — Печати Зова/искры/единый призыв/туториал.
- Награды этажей: запись `{"seals": N}` (0..1000000) в `entries[]` награды (`FloorContentLoader._load_reward`, `GameSession.apply_world_reward`), пример — `floor_001/rewards/reward_floor_clear.json` (`seals: 50`).
- Локация `tutorial_floor`: `content/floors/tutorial_floor/` (kind/type `tower_floor`, 1 комната, 2 объекта-цели, выход в camp_foothold, окружение `env_tower_floor_001`, сцена `scenes/world/tutorial_floor.tscn`); `content/floors/index.json` — floors=3.

## §6.y Награды/уникальные предметы и забеги этажей (этап N3b)

- **Данные `data/zov_economy.json` → `floor_runs`** (аддитивная секция, `ZovEconomyLoader`: дефолты при отсутствии, строгая проверка типов): `repeat_gold = 25` (золото за повторное прохождение), `unique_item_repeat_gold = 50` (конвертация уникального предмета в золото при повторе/повторной попытке), `unique_item_categories = ["book", "equipment"]` (категории наград-предметов, считающиеся уникальными на этаж; `crystal`/`loot` — повторяемые), `auto_report_max_ticks = 90000` (лимит шагов headless-симуляции). `seals.floor_repeat_reward = 15` теперь начисляется; `seals.floor_first_clear_reward = 50` — справка (фактически первое прохождение даёт `seals: 50` награды `reward_floor_clear`).
- **Семантика наград (`GameSession.apply_world_reward`)**:
  - `kind = floor_clear` (`reward_floor_clear`): первое прохождение — вся награда один раз (25 золота, 50 Печатей, флаг `floor_001_cleared`); повтор — 15 Печатей (`floor_repeat_reward`) + 25 золота (`floor_runs.repeat_gold`) + флаг этапа, без уникальной награды;
  - `chest`/`puzzle`/`encounter`/`secret`: золото/Печати/флаги/повторяемые предметы (`crystal`/`loot`) — каждый забег; уникальные предметы (`book`/`equipment`) — один раз на этаж навсегда (мета `floor_progress.floors[f].unique_items`), при повторе (`first_clear=true`) или повторной попытке (предмет уже в `unique_items`) конвертируются в `unique_item_repeat_gold` золота за штуку (`converted_items` в результате/сообщении);
  - идемпотентность в забеге — `reward_claims` (сбрасываются новым забегом) + `last_finalized_run_id`; лимиты золота/Печатей проверяются до применения (атомарный отказ).
- **Звёзды и сброс забега** — доменные правила `FloorRunRules` (`scripts/domain/exploration/floor_run_rules.gd`): флаги этажа для сброса (из контента: объекты/триггеры/встречи/награды), сундуки (`type=chest` 4/4 у floor_001), тайник (флаги объектов с `secret` + комнаты `kind=secret`), флаги завершения (`<floor>_completed`, флаги награды `floor_clear`). Полная модель — `docs/FLOOR_RUNS.md`.
- **Контент `floor_002+`:** отсутствует; unlocked-механика `GameSession.is_floor_progress_unlocked` (этаж N открыт по прогрессу после `first_clear` этажа N−1) заложена, узел карты остаётся «Скоро». Новых ассетов/сущностей N3b не добавлял.
