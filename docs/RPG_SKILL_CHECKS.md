# RPG Skill Checks — навыковые проверки вне боя (TD-43, срез 10)

**Статус:** TD-43 выполнен частично: `ability_favored_enemy` («Заклятый враг», +2 к проверкам Выживания) подключена вне боя через `RpgSkillCheckService`; в день гильдии разведка (`explore`) героя завершается детерминированной проверкой Выживания (d20 + модификатор против DC 12), успех приносит золото. В бою `ability_favored_enemy` не действует (`passive_state` её не включает). Проверка попадания d20 в бою реализована (этап 24, `rpg_attack_rolls_enabled`), преимущество/помеха и состояния — этап 26 (`rpg_conditions_enabled`, срез 11, `docs/RPG_COMBAT_ADAPTATION.md`); источник испуга, спасброски от состояний/способностей и остальные заклинания/классы/подклассы остаются в TD-43 (спасброски заклинаний подключены — этап 27, срез 12).
**Дата:** 2026-12-31.
**Связанные документы:** `docs/RPG_COMBAT_ADAPTATION.md`, `docs/DND_RPG_INTEGRATION.md`, `docs/RPG_CONTENT_SLICE.md`, `docs/CHARACTER_LIFE_SYSTEM.md`, `docs/HERO_PROGRESSION.md`, `docs/TECHNICAL_DEBT.md`, `docs/DEVELOPMENT_WORKFLOW.md`.

## 1. Формула проверки

`scripts/domain/rpg/rpg_skill_check_service.gd` — `RpgSkillCheckService`:

**Модификатор навыка** (`skill_check_modifier(hero, skill_id, catalogs, options = {}) -> Dictionary`):

- профиль героя валидируется `RpgProfileModel.validate(hero.rpg, catalogs, hero.level)`; невалидный `hero`/`rpg`/каталоги → `{ok: false, reason}` без броска;
- навык берётся из каталога `skills` (`id`, `name`, `ability_id`); неизвестный навык → `unknown_skill`, недопустимая характеристика → `invalid_skill`;
- **модификатор характеристики** = `RpgProfileModel.ability_modifier(эффективная характеристика)` — эффективные характеристики включают расовые бонусы (`effective_ability_scores`) и ASI-повышения характеристики при уровне (`docs/HERO_PROGRESSION.md`);
- **бонус мастерства** = `proficiency_bonus` уровня героя из `progression.json`, если навык есть в `hero.rpg.skills` (владение навыком), иначе 0;
- **бонусы способностей** = сумма эффектов `{type: "skill_bonus", value: "<skill_id>", amount: N}` пассивных (`activation: "passive"`) способностей из `hero.rpg.abilities` (каталог `class_abilities`); каждое `amount` — целое 1..20, иначе эффект игнорируется; сумма ограничена `MAX_SKILL_BONUS = 20`; имена способностей возвращаются в `ability_bonus_names`. Опция `options.abilities_enabled` (bool, по умолчанию `true`) отключает бонусы способностей; не-bool значение игнорируется (остаётся `true`). Боевое правило `rpg_abilities_enabled` внебоевые проверки не отключает (в `data/battle_rules.json` оно `true`); для отката/тестов используйте опцию;
- `total_modifier = ability_modifier + proficiency_bonus + ability_bonus`.

Результат: `{ok, reason, skill_id, skill_name, ability_id, ability_modifier, proficient, proficiency_bonus, ability_bonus, ability_bonus_ids, ability_bonus_names, total_modifier}`.

**Бросок** (`roll_skill_check(hero, skill_id, catalogs, dc, seed_value, options = {}) -> Dictionary`):

- `dc` и `seed_value` — целые (integral float допускается); иначе `invalid_dc`/`invalid_seed` без броска;
- локальный `RandomNumberGenerator` с `seed = seed_value`, `roll = randi_range(1, 20)` (без автоуспеха/автопровала на 1/20);
- `total = roll + total_modifier`, `success = total >= dc` (граница `total == dc` — успех);
- результат дополняется `roll`, `dc`, `total`, `success`, `seed`; одинаковые входы и seed дают одинаковый результат.

**Seed** (`check_seed(salt, hero_id, skill_id, game_time) -> int`): детерминированное полиномиальное смешивание кодов символов строки `"salt|hero_id|skill_id|game_time"` (без встроенного хеширования строк), значение в диапазоне `0..2147483646`.

`ability_favored_enemy` («Заклятый враг», Лучник): в каталоге `class_abilities` эффект `skill_bonus` `skill_survival` +2 (адаптация источника: +2 к Выживанию). В проверке Выживания даёт `ability_bonus = 2`, `ability_bonus_ids = ["ability_favored_enemy"]`, `ability_bonus_names = ["Заклятый враг"]`.

## 2. Интеграция: разведка в день гильдии

`GameSession.simulate_guild_cycle(cycles)` после успешной симуляции гильдии (события не меняются) вызывает `_resolve_guild_skill_checks(report)`:

- для каждого события с `type == "explore"` (герой выбрал «Разведку» в этот день) ищется герой по `hero_id`, вызывается `RpgSkillCheckService.explore_check(hero, catalogs, game_time)`: навык `skill_survival`, `EXPLORE_DC = 12`, seed = `check_seed("guild_explore", hero_id, "skill_survival", game_time)` (герой, день — уникальны), `abilities_enabled = true`; успех → `reward_gold = EXPLORE_GOLD_REWARD = 10`, провал → 0;
- в отчёт добавляются `skill_checks` (список проверок: поля `RpgSkillCheckService` + `hero_id`, `hero_name`, `cycle`, `game_time`, `reward_gold` — номинальная награда 10/0) и `exploration_gold` (фактический прирост золота сессии с учётом clamp по int32);
- успешные проверки увеличивают `session.gold` (clamp по int32); золото сохраняется существующей схемой `schema_version=2` (`save_progress`, автосохранение в `game.gd._on_guild_day`);
- при недоступных RPG-каталогах проверки безопасно пропускаются: `skill_checks: []`, `exploration_gold: 0`, золото/гильдия не ломаются;
- невалидный цикл (`simulate_guild_cycle(0)` и т.п.) отклоняется до проверок — отчёт без `skill_checks`.

**Журнал (UI):** `game.gd._on_guild_day` после строк событий гильдии выводит строки `EventLogFormatter.format_skill_check(check)`:

- успех: `Лира: проверка «Выживание»: d20 13 + 6 (характеристика +2, мастерство +2, способности +2 («Заклятый враг»)) = 19 против 12 — успех; найдено золота: +10.`
- провал: `... = 9 против 12 — провал.` (без суффикса золота);
- разбивка модификатора: `характеристика ±N` (если ≠ 0), `мастерство ±N` (если владение и ≠ 0), `способности +N («Имя»...)` (если > 0); при пустых именах — без скобок; fallback имён — `Герой`/`Навык`.

## 3. Пример (Лира, h002, уровень 1)

WIS 14 (модификатор +2), владение `skill_survival` (PB +2), `ability_favored_enemy` (+2) → модификатор **+6**; DC 12 → успех при d20 ≥ 6. У Воина Рейна (h001, уровень 1, человек: WIS 14 → +2, PB +2, способности нет) — **+4**; у Лиры без способности (`abilities_enabled=false` или способность убрана) — **+4**; на 5 уровне PB +3 (Лира: +7, Рейн: +5).

## 4. Проверки

- `tests/test_rpg_skill_check_service.gd` — **96** проверок (новый 30-й набор; после аудита добавлены границы int32 для dc/seed (`1e20`, `±2147483648+1`, `-1e20`), неизменность героя/каталогов, уровень 6 с PB 3, уровень 20 с PB 6 и уровень 21 → `invalid_rpg`): модификаторы Лиры/Рейна/5 уровня (WIS, PB, способности, trim id, пустой/неизвестный навык), `ability_favored_enemy` (+2, источник id/имя, `abilities_enabled=false`, не-bool опция, отсутствие способности/удаление из профиля), варианты каталога (кап 20, amount 25 игнорируется, другой навык, не-passive способность, невалидные эффекты 0/1.5/строка/bool/-3/чужой тип/строка, повреждённый `class_abilities` → `invalid_rpg`), броски (d20 1..20, total = roll + модификатор, success = total >= dc, граница `total == dc`, детерминизм по seed, разброс по seed, отрицательный модификатор, `abilities_enabled=false` −2), `explore_check` (DC 12, game_time, seed, +2 favored, награда 10/0, достижимость успеха и провала по game_time, Воин +4), `check_seed` (стабильность, различие по времени/герою/навыку, диапазон), невалидные входы (`null`/пустые каталоги/без rpg/битый rpg/`invalid_skill`/невалидные dc и seed/проброс ошибок).
- `tests/test_game_session.gd` — 149 → **182**: `_test_guild_skill_checks` — цикл гильдии с разведкой Лиры: одна проверка, поля (hero_id/hero_name/skill_id/dc/cycle/game_time/WIS+2/PB+2/favored +2/имя/total +6/d20/total/success/reward), `exploration_gold`, изменение `session.gold`, детерминизм в новой сессии, второй день гильдии (время 2, другой seed, бонус сохранён), сохранение/загрузка золота, недоступные каталоги (проверки пропущены, золото не изменилось), отклонение невалидного цикла; после аудита: два дня подряд (`cycles = 2`, времена 1 и 2, сумма наград), clamp золота у int32 (отчётный `exploration_gold` — фактический прирост), fallback `game_time` на `guild_time` при отсутствии поля в событии.
- `tests/test_game_flow.gd` — 167 → **173**: день гильдии логирует `Лира: проверка «Выживание»: d20 …`, `способности +2 («Заклятый враг»)`, итог/исход и суффикс награды сверяются с `RpgSkillCheckService` динамически (без жёстких roll/total), золото 135 + награда и автосохранение награды.
- `tests/test_presentation_formatters.gd` — 94 → **101**: `format_skill_check` — успех/провал, пустая запись, fallback имён, отрицательный модификатор, отсутствие бонуса/награды, фильтрация имён и произвольная награда, нулевой модификатор.
- Полный прогон (после этапа 26, с аудитом): **30 наборов — 5274 passed, 0 failed**, все exit 0; headless-сцена (обычная и 800x450) — exit 0; `--check-only` изменённых скриптов — exit 0.

## 5. Ограничения и следующие шаги

- Вне боя проверяется только Выживание при разведке; выбора навыка/сложности в UI нет, другие навыки (`skill_athletics`, `skill_perception`, `skill_arcana`, `skill_persuasion`, `skill_stealth`) считаются сервисом, но пока не используются в игровом цикле.
- `ability_favored_enemy` — адаптация источника: +2 к Выживанию (в источнике — преимущество на проверки Выживания/Интеллекта по избранному врагу); избранный враг как сущность и преимущество (2d20) не моделируются.
- В навыковых проверках преимущество/помеха, автоматические успех/провал на 1/20, соревновательные проверки и спасброски не введены; в бою проверка попадания d20 реализована (этап 24), преимущество/помеха (2d20) и состояния — этап 26 (`docs/RPG_COMBAT_ADAPTATION.md`, срез 11); остальные навыки/проверки — TD-43.
- Экономика награды (10 золота за успешную разведку в день гильдии, безлимит) проверена симулятором кампании `tools/campaign_sim.gd` (`docs/ECONOMY_SIM.md`, этап 22): за 12 побед ≈70 золота (≈7 успешных проверок) ≈ 1.4 настоя; без разведки 12 этаж — 57.7% потерь против 57.5% с разведкой (20 seed, в пределах шума; `--no-guild` отключает и эволюцию `life`); seed проверки зависит от `guild_time`/героя/навыка, а не от seed'а кампании, поэтому паттерн успехов во всех прогонах одинаков (7 из 12); при изменении формулы/DC/награды обновить тесты и этот документ.
- Проверки не зависят от боевого правила `rpg_abilities_enabled` (в `data/battle_rules.json` — `true`); отключение бонусов способностей — опцией `abilities_enabled` в сервисе (в игровом цикле всегда включено).
- Детерминизм броска зависит от `RandomNumberGenerator` Godot; seed вычисляется собственным полиномиальным смешиванием, поэтому номера бросков стабильны для фиксированных `game_time`/героя/навыка.
