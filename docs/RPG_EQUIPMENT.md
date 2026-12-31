# RPG Equipment — этап 5 D&D-inspired слоя (экипировка в бою, первый срез)

**Статус:** этап 5 плана `docs/DND_CONTENT_AUDIT.md` §9 выполнен частично: боевые модификаторы от надетой экипировки в `BattleManager`; инвентарь `hero.rpg.inventory`, расходники в бою, списание израсходованного, пополнение расходников (победа на этаже, кратном 3), покупка лечебных расходников за золото (лавка: кнопка «Купить настой»/клавиша B), продажа (`sell_item`, кнопка «Продать настой»/клавиша V), передача между героями (`transfer_item`, кнопка «Передать настой»/клавиша N — следующему герою по кругу) и выдача без оплаты (`grant_item`, API без UI) — отдельные срезы `docs/RPG_INVENTORY_CONSUMABLES.md`. Безделушки с эффектами, выбор экипировки в UI, выбор произвольного получателя передачи в UI, расход вне боя и учёт свойств оружия/типов урона не реализованы (TD-44).
**Дата:** 2026-12-31.
**Связанные документы:** `docs/RPG_CONTENT_SLICE.md`, `docs/RPG_PROFILE_INTEGRATION.md`, `docs/HERO_PROGRESSION.md`, `docs/RPG_COMBAT_ADAPTATION.md`, `docs/ROADMAP.md`, `docs/TECHNICAL_DEBT.md`.

## 1. Что подключено

Экипировка героя уже хранится в `hero.rpg.equipment` (слоты `weapon`, `armor`, `trinket`), валидируется `RpgProfileModel` (существование предмета, `weapon` — только `item_type=weapon`, `armor` — `armor` или `shield`, `trinket` — любой предмет) и сохраняется в `schema_version=2`. Первый срез добавляет боевые эффекты:

| Слот | Предмет | Бонус |
|---|---|---|
| `weapon` | `item_type=weapon` | `attack_bonus = floor(N × (M + 1) / 2) + K` для `damage_dice` вида `NdM±K` (среднее значение кубика, floor); например `1d8` → +4, `1d6` → +3 |
| `armor` | `item_type=armor` | `defense_bonus = max(0, base_ac − 10)`; например кожаный доспех (11) → +1 |
| `armor` | `item_type=shield` | `defense_bonus = defense_bonus` предмета; щит стража → +2 |
| `trinket` | любой | боевого эффекта в срезе нет (только профиль/сохранение) |

Стартовый отряд после среза: h001 Рейн `+4/+1` (клинок стража + кожаный доспех), h002 Лира `+3/+1` (лук разведчика + кожаный доспех), h003 Элвин `0/+1`, h004 Мира `0/+1`, h005 Бран `+4/+2` (клинок стража + щит стража; в `data/heroes.json` щит перенесён в слот `armor`, фонарь — в `trinket`).

Бонусы применяются к **копии** отряда в бою: `BattleManager.setup` после расчёта экипировки добавляет `attack_bonus` к `hero.attack` и `defense_bonus` к `hero.defense` копии; обычные формулы урона (`hero.attack` против `enemy.defense`, `enemy.attack` против `hero.defense`) и `CharacterDecisionService` используют уже изменённые значения. Профиль героя в `GameSession`/сохранении не меняется. Служебное поле `rpg_equipment` (`attack_bonus`, `defense_bonus`, `weapon_id`, `weapon_name`, `weapon_damage_dice`, `weapon_damage_type`, `armor_id`, `armor_name`) добавляется к копии героя только если надеты оружие или броня/щит (валидный `rpg` с пустой экипировкой или только `trinket` поля не получает и статы не меняет).

## 2. Состав и слои

- `scripts/domain/rpg/rpg_equipment_service.gd` (домен, без файлов/UI):
  - `equipment_modifiers(hero, catalogs) -> Dictionary` — проверяет `hero.rpg` через `RpgProfileModel.validate` (уровень героя учитывается), читает `rpg.equipment`, находит предметы в `catalogs.items`, возвращает словарь бонусов/метаданных; при отсутствии/невалидности `rpg`, пустых каталогах или невалидном профиле возвращает `{}`; герой и каталоги не мутируются; если экипировки нет — возвращает нулевые бонусы с пустыми id.
  - `dice_average(expression) -> int` — среднее `NdM±K` (floor), `0` для некорректной строки; предкомпилированный `RegEx`.
- `BattleManager`:
  - `_init_rpg_equipment_state()` вызывается в `setup` после копирования отряда: всегда удаляет подставленное `rpg_equipment` из копий героев (как и `rpg_abilities`), затем при включённом правиле и непустых каталогах считает модификаторы и применяет их к `attack`/`defense` копии, добавляя `rpg_equipment`;
  - при `rpg_equipment_enabled=false` или пустых каталогах поведение боя прежнее (статы не меняются, поле не добавляется).
- Правило отката: `data/battle_rules.json` → `rpg_equipment_enabled: true` (обязательный bool в `BattleRulesLoader`; `BattleManager._rule_bool("rpg_equipment_enabled", true)` — отсутствие поля в кастомном словаре = `true`, но без каталогов эффекта нет). В `game.gd` каталоги уже передаются в `battle.setup` через `session.get_rpg_catalogs()`.

## 3. Проверки

- `tests/test_rpg_equipment.gd` — 70 проверок: `dice_average` (1d4/1d6/1d8/1d10/1d12/2d6/1d8+2/trim/некорректные), `equipment_modifiers` для h001/h002/h003/h005 (клинок/лук/кожа/щит/без оружия), пустая экипировка, только безделушка, невалидный `rpg`, нет `rpg`, пустые каталоги, неверный слот, невалидный уровень, неизменность героя/каталогов, интеграция `BattleManager` (статы h001 26/9, h005 19/15, h002 30/4; урон героя 26 и урон врага 1 при экипировке; откат `rpg_equipment_enabled=false` → 22/8, урон 22/2; без каталогов; подставленное `rpg_equipment` очищается и заменяется каталожным либо удаляется; невалидный `rpg`; пустая экипировка/только `trinket` — поле не добавляется; совместная работа с «Вторым дыханием» и бонусом урона).
- Обновлены `tests/test_battle_rules_loader.gd` (58 → 64: `rpg_equipment_enabled` обязателен/bool/чтение false) и `tests/test_game_flow.gd` (119 → 121: боевой отряд получает экипировку из каталогов, профиль героя не меняется); `tests/test_rpg_combat.gd` явно отключает экипировку (`rpg_equipment_enabled=false`) для изоляции тестов способностей (совместная работа покрыта в `tests/test_rpg_equipment.gd`).
- Полный прогон на момент среза (28 наборов): **3483 passed, 0 failed**, все exit 0; прежние тесты боя/потока/профиля зелёные. Headless-сцена (обычная и 800x450) — exit 0. Актуальные счётчики — в `docs/DEVELOPMENT_WORKFLOW.md`.

## 4. Ограничения и следующие шаги

- Предметы задаются в `data/heroes.json` (`rpg.equipment`, `rpg.inventory`), UI выбора/смены экипировки отсутствует.
- `trinket` не даёт боевых эффектов; свойства оружия (`properties`), типы урона и сопротивления монстров не учитываются; `defense` — плоское значение, проверка попадания d20 введена (этап 24, `rpg_attack_rolls_enabled`, AC = `defense + 10`), преимущество/помеха и состояния — этап 26 (`rpg_conditions_enabled`, `docs/RPG_COMBAT_ADAPTATION.md`, срез 11). Инвентарь и применение расходников (`item_restoration_draught`) вынесены в отдельный срез — `docs/RPG_INVENTORY_CONSUMABLES.md`.
- `favored_enemy` (вне боя подключён — `docs/RPG_SKILL_CHECKS.md`), источник испуга, остальные заклинания/классы/подклассы и спасброски от состояний/способностей в бою не подключены (TD-43; проверка попадания d20 — этап 24; преимущество/помеха и состояния — этап 26; активные и пассивные способности, включая «Магическое восстановление» Мага, критические удары d20, заклинания `ember_bolt`/`cinder_fan`/`mending_light`/`shield_of_faith`/`guiding_bolt` и реакция `warding_veil` — `docs/RPG_COMBAT_ADAPTATION.md`); UI-блок «RPG-профиль» выполнен в TD-41 (`docs/RPG_UI_PROFILE.md`); рост боевых характеристик и ASI реализованы (этапы 17/21), таблица прогрессии расширена до 1–20 (этап 25: ASI 8/12/16/19 в таблице), за 12 этажей достижим 4 уровень (5 — 6500 XP) — TD-42; враги линейны — TD-22.
- Остаток этапа 5 (выбор/смена экипировки, расход вне боя, свойства/типы урона) — TD-44; инвентарь `hero.rpg.inventory` и расходники в бою — `docs/RPG_INVENTORY_CONSUMABLES.md`.
