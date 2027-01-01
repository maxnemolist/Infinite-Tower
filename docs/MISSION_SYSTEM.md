# Система заданий гильдии (миссии) — первый вертикальный срез

**Статус:** реализован первый вертикальный срез (этап 29, TD-46).  
**Связанные документы:** `TECHNICAL_SPEC.md`, `ARCHITECTURE.md`, `ROADMAP.md`, `TECHNICAL_DEBT.md`, `DEVELOPMENT_LOG.md`.

## 1. Назначение

Задания гильдии — это data-driven контракты с измеримой целью, прогрессом и наградой. В первом вертикальном срезе:

- контент заданий хранится в `data/missions.json` (schema_version 1) и валидируется `MissionsLoader`;
- прогресс ведётся доменным `MissionService` детерминированно по событиям игры (победа в бою, день гильдии);
- награды (золото) выдаются игроком вручную после выполнения задания;
- состояние заданий сохраняется в локальном сейве (аддитивное опциональное поле `missions`, `schema_version` остаётся 2);
- в UI есть панель «ЗАДАНИЯ ГИЛЬДИИ» и кнопка «Забрать награды» (клавиша C), строки прогресса/завершения/получения пишутся в журнал.

Срез не зависит от сети, LLM и RNG; мир и тексты заданий оригинальные.

## 2. Контент (`data/missions.json`)

Схема:

```json
{
  "schema_version": 1,
  "missions": [
    {
      "id": "mission_first_victory",
      "title": "Первый шаг к вершине",
      "description": "Одержите первую победу на этажах Башни.",
      "objective": {"type": "win_battles", "required": 1},
      "rewards": {"gold": 40}
    }
  ]
}
```

Правила валидации (`scripts/infrastructure/missions_loader.gd`):

- корень — объект только с полями `schema_version` (целое, поддерживается 1) и `missions`;
- `missions` — непустой массив, не более 32 заданий;
- задание — объект строго с полями `id`, `title`, `description`, `objective`, `rewards`; строки непустые после trim; `id` уникален после trim;
- `objective` — объект строго с полями `type` и `required`; `type` из списка `win_battles`, `reach_floor`, `guild_days`, `explore_successes`; `required` — целое 1..100000;
- `rewards` — объект строго с полем `gold` (целое 0..2147483647);
- целочисленные `float` из JSON (например, `3.0`) нормализуются в `int`; при ошибке возвращается пустой список и заполняется `last_error`.

### Типы целей

| `type` | Событие | Прогресс |
|---|---|---|
| `win_battles` | `battle_victory` | +1 за победу в бою |
| `reach_floor` | `battle_victory` | `max(прогресс, floor)`, где `floor` — достигнутый этаж (новый номер этажа после победы) |
| `guild_days` | `guild_day` | +`days` за прожитые дни гильдии |
| `explore_successes` | `guild_day` | +число успешных проверок разведки (`explore`) за дни гильдии |

### Текущий набор заданий

| `id` | Название | Цель | Награда |
|---|---|---|---|
| `mission_first_victory` | Первый шаг к вершине | 1 победа | 40 золота |
| `mission_floor_3` | Третий рубеж | дойти до 3 этажа | 60 золота |
| `mission_guild_life` | Жизнь гильдии | 3 дня в гильдии | 45 золота |
| `mission_scouts` | Глаза гильдии | 2 успешные разведки | 35 золота |
| `mission_five_victories` | Проверка отряда | 5 побед | 120 золота |
| `mission_floor_8` | Глубина Башни | дойти до 8 этажа | 180 золота |

Суммарная награда — 480 золота за кампанию (история среза этапа 29; актуальный набор из 9 заданий и 700 золота — §9; ручная выдача, на баланс боёв напрямую не влияет; настройка — TD-22/TD-46).

## 3. Доменный сервис (`scripts/domain/missions/mission_service.gd`)

Состояние: `{"progress": {mission_id: int}, "claimed": {mission_id: true}}`.

- `default_state()` — новое пустое состояние.
- `normalize_state(raw)` — мягкая нормализация для загрузки: некорректные записи отбрасываются, целочисленные `float` → `int`, ключи нормализуются trim; коллизии ключей после trim (несколько валидных записей с одним id) отбрасываются детерминированно.
- `apply_event(missions, state, event)` — применяет событие:
  - `{"type": "battle_victory", "floor": int >= 1}`;
  - `{"type": "guild_day", "days": int >= 1, "explore_successes": int >= 0}` (`explore_successes` необязателен, по умолчанию 0).
  
  Правила: прогресс не уменьшается, ограничен `required`; уже полученные награды (`claimed`) не прогрессируют повторно; некорректное/неизвестное событие → `ok=false`, `reason="invalid_event"`, состояние не меняется. Результат: `{ok, reason, event_type, changed, state, progressed[], completed[]}`; `progressed[]` — все изменившиеся задания (`mission_id`, `title`, `progress_before`, `progress`, `required`, `completed` — завершено этим событием, `reward_gold`), `completed[]` — только новые завершения. Входные данные не мутируются; результат детерминирован.
- `list_missions(missions, state)` — представление для UI: `{mission_id, title, description, objective_type, required, progress, completed, claimed, claimable, reward_gold}`; для полученных наград прогресс равен `required`; малформленные/дублирующиеся описания пропускаются (домен требует те же поля, что и загрузчик: непустые строки `title`/`description`, валидные `objective`/`rewards`).
- `claim_mission(missions, state, mission_id)` — проверка и выдача награды за одно задание (без изменения золота): `{ok, reason, mission_id, title, reward_gold, state}`; причины отказа: `mission_not_found`, `not_completed`, `already_claimed`.
- `claim_completed(missions, state)` — выдача всех готовых наград в порядке контента: `{ok, reason, missions[], count, total_gold, state}`, `missions[]` — `{mission_id, title, reward_gold}`; если готовых наград нет — `nothing_to_claim`.

## 4. Интеграция в `GameSession` (`scripts/application/game_session.gd`)

- `missions_state` — состояние заданий сессии; `missions_loader`/`mission_service` — подменяемые зависимости.
- `get_missions()` — глубокая копия контента; `get_missions_error()` — текст последней ошибки; неудачная загрузка не кэшируется и повторяется при следующем вызове; `load_or_create()` сбрасывает кэш.
- `get_missions_view()`, `get_claimable_mission_count()` — для UI.
- `apply_battle_result(...)`: при победе применяется `battle_victory` с достигнутым этажом (`floor_number` после победы); при поражении прогресс не меняется (`event_type: "battle_defeat"`, `changed: false`). Отчёт дополняется полем `missions`. Награды заданий автоматически не выдаются.
- `simulate_guild_cycle(cycles)`: после успешной симуляции и проверок разведки применяется `guild_day` с `days = cycles` и числом успешных `skill_checks` (`explore_successes`); отчёт дополняется полем `missions`. При ошибке цикла события нет.
- `claim_mission(mission_id)` — начисляет `reward_gold` в золото сессии; переполнение int32 → `gold_limit` без изменений; результат `{ok, reason, mission_id, title, reward_gold, gold}`.
- `claim_completed_missions()` — начисляет сумму наград всех готовых заданий; переполнение int32 → `gold_limit` без изменений; результат `{ok, reason, missions[], count, total_gold, gold}`.
- `save_progress()`: при доступном контенте в сейв записываются только задания текущего каталога (неизвестные id отбрасываются), поэтому лимит `SaveManager.MAX_MISSION_KEYS` не может быть превышен добавлением прогресса к сейву с множеством неизвестных id; если контент недоступен, состояние записывается как есть (новые события/награды в этом случае не применяются).
- Если контент недоступен: события заданий возвращают `{ok: false, reason: "missions_unavailable", ...}`, состояние не меняется; `claim_*` возвращают `missions_unavailable`; игра и сохранение продолжают работать.

## 5. Сохранение

В схеме сейва `schema_version = 2` добавлено аддитивное опциональное поле корня `"missions"`:

```json
"missions": {
  "progress": {"mission_first_victory": 1, "mission_floor_3": 2},
  "claimed": {"mission_first_victory": true}
}
```

Валидация `SaveManager` (`_validate_missions`):

- отсутствующее поле или `null` → пустое состояние `{"progress": {}, "claimed": {}}` (старые сейвы совместимы, миграция не требуется);
- `missions` — объект только с полями `progress` и `claimed`;
- `progress` — объект `id задания → неотрицательное целое (int32)`; ключи — непустые строки, уникальные после trim; не более 256 записей;
- `claimed` — объект `id задания → true` (строго bool `true`); те же ограничения ключей и лимит 256;
- целочисленные `float` нормализуются в `int`; неизвестные поля, неверные типы, отрицательные/дробные значения, дубликаты после trim и переполнение отклоняются (`LOAD_INVALID_STRUCTURE` при загрузке, отказ `save_game` при сохранении).

Неизвестные `id` заданий в сохранении загружаются без ошибки и игнорируются представлением/правилами (устойчивость к изменению контента); при следующем сохранении с доступным контентом они отбрасываются. Коллизии ключей после trim в `missions.progress`/`missions.claimed` отклоняются `SaveManager`; `MissionService.normalize_state` (для нестандартных репозиториев) детерминированно отбрасывает такие записи.

## 6. UI и журнал

- В центральной панели добавлен блок «ЗАДАНИЯ ГИЛЬДИИ» (`ScrollContainer` + `mission_label`): по каждому заданию — название, прогресс `P/R`, награда, статус (`— выполнено, награда доступна` / `— награда получена`) и описание; при недоступном контенте — «Задания гильдии недоступны.».
- В панели «УПРАВЛЕНИЕ» — кнопка «Забрать награды» / «Забрать награды (N)» (`InputAdapter.CMD_CLAIM_MISSIONS = "claim_missions"`, клавиша C). Кнопка недоступна в бою и когда нет готовых наград.
- Форматтер `scripts/presentation/mission_formatter.gd`:
  - `format_panel(view)` — текст панели;
  - `format_completion(entry)` — `Задание выполнено: «X» (награда: G золота).`;
  - `format_progress(entry)` — `Задание «X»: P/R.`;
  - `format_claim_result(result)` — `Получены награды за задания: «A» (+40), «B» (+60). Всего золота: +100 (осталось 250).`;
  - `failure_label(reason)` — подписи причин (`mission_not_found`, `not_completed`, `already_claimed`, `nothing_to_claim`, `gold_limit`, `missions_unavailable`).
- `game.gd`: `_on_battle_finished` и `_on_guild_day` выводят строки прогресса/завершения из отчёта (`_log_mission_events`), `_on_claim_missions` обрабатывает команду, пишет результат и автосохраняет; при отказе — сообщение без изменений.

## 7. Тесты и проверки

| Набор | Что проверяет | Проверок |
|---|---|---|
| `tests/test_missions_loader.gd` | реальный контент (6 заданий, все 4 типа целей, сумма наград 480), отсутствующие/битые файлы, схема/корень/лимиты, все поля задания/цели/награды, дубликаты после trim, целочисленные float, границы | 135 |
| `tests/test_mission_service.gd` | `default_state`/`normalize_state` (мусор, trim, типы, float→int, коллизии после trim), представление и пропуск малформленных описаний (включая нестроковые/пустые `title`/`description`), `battle_victory` (`win_battles`, `reach_floor`, клэмпы, идемпотентность, claimed-skip), `guild_day` (дни, разведка, необязательный `explore_successes`), невалидные события, `claim_mission`/`claim_completed`, неизменность входа, детерминизм | 164 |
| `tests/test_missions_persistence.gd` | валидация `SaveManager` (default/null/валидные/все негативные случаи/дубликаты после trim/лимит 256/отказ записи), дефолты и roundtrip `GameSession`, legacy v1 без `missions`, неизвестные id и их очистка при сохранении, регрессия «256 неизвестных ключей + событие/награда → сохранение успешно», прогресс от боёв и дней гильдии (включая поражение и невалидный цикл), `claim_mission`/`claim_completed`, `gold_limit` и точная граница int32, недоступный контент/ретрай/кэш/копия, сохранение после наград | 167 |
| `tests/test_missions_ui.gd` | `MissionFormatter` (панель, строки, fallback, подписи), клавиша C/команда, панель заданий в главной сцене, блокировка наград в бою, награда кнопкой и клавишей C, журнал и автосохранение, день гильдии, сохранённое состояние | 65 |

Также обновлён `tests/test_input_adapter.gd` (59 → 64: команда `CMD_CLAIM_MISSIONS`, клавиша C). Полный прогон — 38 наборов, **6916 passed / 0 failed**; headless-сцена (обычная и 800x450) — exit 0; `campaign_sim.gd` — exit 0 (награды заданий не выдаются автоматически, баланс не меняется).

## 8. Ограничения и следующие шаги (TD-46)

- Нет принятия/отказа, ротации, сроков, ежедневных/повторяемых заданий и цепочек — все задания активны с начала игры и одноразовые.
- Цели четырёх типов в исходном срезе (победы, этаж, дни гильдии, успешные разведки; в §9 добавлены `summon_heroes` и `party_size` — всего 6 типов); нет побед над конкретными врагами, трат золота, сбора/покупки предметов, прохождения без потерь и т.п.
- Награда только золотом; опыт, предметы, репутация и персональные награды героям — не реализованы.
- Нет отдельного экрана заданий/подробностей и уведомлений; панель показывает компактный список.
- Награды не выдаются автоматически; баланс наград (480 золота в исходном срезе; актуально 700 золота и авто-клейм после открытия гильдии в `campaign_sim -- --solo-start` — §9) проверяется симулятором кампании с этапа 37 — TD-22/TD-46.
- Задания общие для гильдии и не связаны с личными целями героев (`life.goals`) и их инициативами.
- Смена контента не мигрирует сохранённый прогресс (неизвестные id загружаются, но не отображаются и отбрасываются при следующем сохранении с доступным контентом).

## 9. Одиночный старт: задания первых шагов (этап 37)

`data/missions.json` расширен до 9 заданий (суммарная награда 700 золота); прежние id `mission_first_victory`, `mission_floor_3`, `mission_guild_life`, `mission_scouts`, `mission_five_victories`, `mission_floor_8` сохранены, добавлены `mission_solo_milestone` (`reach_floor` 6 — завершается после победы на этаже 5 и открытия гильдии), `mission_first_summon` (`summon_heroes` 1) и `mission_party_of_three` (`party_size` 3). Описание `mission_floor_3` уточнено («в одиночку»).

- `MissionsLoader`/`MissionService` поддерживают цели `summon_heroes` и `party_size`.
- Новые события: `{"type": "summon_result", "count": int ≥ 1}` — прогресс `summon_heroes += count` с клэмпом; `{"type": "roster_update", "party_size": int ≥ 1, "reserve_size": int ≥ 0 (опц.)}` — прогресс `party_size = max(прогресс, party_size)` с клэмпом. Некорректные count/party_size/reserve_size → `invalid_event` без изменения состояния; claimed-задания прогресс не получают; вход не мутируется.
- `GameSession.summon_heroes` при успехе возвращает `missions` (результат `summon_result`), а при новом герое в отряде — `roster_missions` (`roster_update`). `promote_reserve_hero`/`demote_party_hero`/`swap_reserve_and_party` при успехе возвращают `missions` (`roster_update`).
- Пока гильдия закрыта (новая игра, сольные этажи 1–5), `claim_mission`/`claim_completed_missions` отказывают с причиной `"guild_locked"` (Доска заказов на хабе disabled, подпись «Откроется после этажа 5»); прогресс заданий от побед продолжает копиться. После открытия гильдии награды за завершённые задания доступны (первый забор — до 300 золота за первые шаги).
- Схема состояния в сейве не изменилась (`missions.progress`/`missions.claimed`).

## Обыватели и ремесленники (этап 38)

- Призыв обывателей (`GameSession.summon_civilians`, баннер «Клич у Подножия»), их обучение в бойца (`train_resident_class`) и производство в «День в гильдии» пока **не засчитывают** задания гильдии: `missions` в результате призыва — no-op (`_mission_noop_result("summon_residents")`), обучение героя в отряд отправляет событие `roster_update` (может продвинуть `party_size`). Причина: в `MissionService` нет типов целей для жителей; добавление новых целей (`summon_residents`, `train_resident`, `assign_resident`) — в backlog (TD-51). Существующие 9 заданий и их цели (`win_battles`, `reach_floor`, `summon_heroes`, `party_size`, `guild_days`, `explore_successes`) не менялись; прогресс/награды по-прежнему закрыты до открытия гильдии (`guild_locked`). Подробности — `docs/CIVILIANS_PROFESSIONS.md`.
