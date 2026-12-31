# Архитектура v2.0 — INFINITE TOWER

## Принцип
Единая кодовая база Godot для Windows и Android. Игровое ядро не зависит от платформы, типа ввода, backend и UI.

## Слои
1. **Presentation** — сцены, UI, анимации, звук, адаптивная раскладка.
2. **Input** — преобразование мыши/клавиатуры и touch в игровые команды.
3. **Application** — сценарии: начать бой, сформировать отряд, призвать героя, завершить этаж, синхронизировать профиль.
4. **Domain** — модели героев, навыков, предметов, профиль, правила боя и прогрессии.
5. **Infrastructure** — локальные файлы, сериализация, RNG, настройки, сеть, авторизация и облачные репозитории.

## Целевая структура
```text
InfiniteTower/
├── project.godot
├── AGENTS.md
├── README.md
├── assets/
│   ├── ui/                   # infinite_tower_theme.tres (генератор tools/build_ui_theme.gd; docs/UI_VISUAL_LAYER.md)
│   └── generated/            # процедурные плейсхолдер-ассеты: портреты героев/врагов, фон Башни, иконки (30), боевые спрайты, фон арены, фон хаба 960×360 (57 PNG) + manifest.json (tools/build_placeholder_assets.gd; docs/PLACEHOLDER_ASSETS.md, docs/BATTLE_ARENA.md, docs/HUB_LOBBY.md)
├── data/                     # heroes.json, gacha_*, missions.json, hub_locations.json, battle_rules.json, guild_activities.json
│   └── rpg/                  # D&D-inspired каталоги + manifest.json (docs/RPG_CONTENT_SLICE.md)
├── scenes/
├── scripts/
│   ├── domain/               # character (life), guild, rpg (RpgProfileModel), gacha, missions, hub (HubService)
│   ├── application/
│   ├── presentation/         # форматтеры текста (в т.ч. HubFormatter) + ui/ (GameView, BattleArena, HubLobby, UiTheme, UiLayout, ProceduralArt, AssetLibrary)
│   ├── input/
│   └── infrastructure/       # загрузчики, SaveRepository, rpg/rpg_catalog_loader.gd
├── tools/                    # офлайн-конвертеры и симуляторы (runtime не использует; исключить из export — TD-21)
├── tests/
├── docs/
└── export_presets.cfg
```

Существующий прототип мигрируется постепенно, без массового переписывания.

## Платформенные адаптеры
- Общие экраны и view-models; адаптивные Containers/anchors.
- Все интерактивные элементы доступны через touch; hover не обязателен.
- InputAdapter преобразует физический ввод в команды: SelectHero, StartBattle, PauseBattle, SetBattleSpeed, FocusTarget, UseSkill.
- PlatformService изолирует сведения о платформе. Domain не обращается к нему напрямую.

## Сохранение и облако
Интерфейсы:
- SaveRepository — локальный snapshot.
- CloudProfileRepository — чтение и запись облачной ревизии.
- AuthProvider — управление сессией.
- CloudSyncService — очередь изменений, сравнение ревизий, повторные попытки и конфликты.

Конкретный backend пока не выбран. До выбора использовать mock/local adapter.

### Offline-first
1. Профиль загружается локально.
2. Изменения сначала фиксируются локально.
3. При наличии сети и авторизации они попадают в очередь синхронизации.
4. Sync service сравнивает base_revision с серверной ревизией.
5. При совпадении отправляет обновление.
6. При конфликте не перезаписывает данные автоматически.

Метаданные профиля: profile_id, schema_version, revision, base_revision, client_id, operation_id, updated_at. Время устройства не является единственным критерием разрешения конфликтов. operation_id обеспечивает идемпотентность.

## Безопасность
- Никаких service/admin keys в клиентской сборке.
- Токены не писать в логи и обычные JSON-сохранения.
- Доступ к профилю проверяется backend-политиками.
- TLS для сетевого транспорта.
- Облачные вызовы не размещать в игровых модулях.

## Правила зависимостей
- Domain не зависит от UI, сети и файловой системы.
- Combat принимает модели/данные и выдаёт события; не создаёт UI-ноды.
- UI вызывает application use cases, но не рассчитывает урон.
- SaveRepository сохраняет DTO/словари, а не ссылки на Node.
- Контент загружается из JSON/Resources и валидируется.
- D&D-inspired RPG-контент читается только из собственных `data/rpg/*` через `rpg_catalog_loader.gd` (manifest + sha256 + схема + ссылки); DND_Master_AI и `tools/` не входят в runtime (исключение `tools/*` и `tests/*` из export — при создании пресета, TD-21).
- RPG-профиль героя (`hero.rpg`) отделён от `hero.life` и валидируется доменной `RpgProfileModel` (без UI/файлов); сохранения — `schema_version=2` с миграцией `0→1→2` и опциональным `rpg` для legacy-героев (`docs/RPG_PROFILE_INTEGRATION.md`).
- Прогрессия героев — доменный `RpgProgressionService` (`scripts/domain/rpg/rpg_progression_service.gd`): таблицы `data/rpg/progression.json`, начисление XP, открытие способностей по `min_level`, рост боевых характеристик (`combat_growth`) и ASI (+2 к заклинательной/наибольшей характеристике на 4/8/12/16/19, потолок 20; `asi_applied`/`ability_score_improvements`); `GameSession.apply_battle_result` применяет награду XP из `data/battle_rules.json` (80 + 30×этаж) (`docs/HERO_PROGRESSION.md`, `docs/BALANCE_PASS.md` §8).
- Боевая адаптация (активные и пассивные способности, критические удары d20, заклинания) — `RpgCombatService` (`scripts/domain/rpg/rpg_combat_service.gd`) + `CharacterDecisionService.choose_rpg_ability`/`choose_rpg_spell`: активные (Воин: `ability_second_wind`, `ability_action_surge`; Поддержка: `ability_mending_prayer`; Страж: `ability_lay_on_hands`; Маг: `ability_arcane_recovery` — адаптация rest-способности в бою), пассивные (`ability_colossus_slayer`, `ability_hearth_ward`, `ability_extra_attack`, `ability_improved_critical`) заклинания (`spell_ember_bolt`, `spell_cinder_fan`, `spell_mending_light`, реакция `spell_warding_veil` — +`defense_bonus` к защите в фазе врагов, «Щит веры» `spell_shield_of_faith` → `condition_shielded`, «Путеводный луч» `spell_guiding_bolt` → `condition_helped`) и состояния с преимуществом/помехой (`rpg_conditions`, 2d20 — `_roll_attack_d20`, `condition_applied`/`condition_expired`, `attack_rolls`/`attack_mode`) в `BattleManager` (копия отряда, события `ability_used`/`hero_attack`/`spell_cast`, поля `rpg_abilities`/`rpg_passives`/`rpg_passive_round`/`rpg_spells`/`rpg_conditions`/`rpg_warding_active`, крит d20 с `critical_roll`/`critical_threshold`/`critical`), каталоги передаются из `GameSession.get_rpg_catalogs()`, откат через правила `rpg_abilities_enabled`/`rpg_critical_enabled`/`rpg_spells_enabled`/`rpg_attack_rolls_enabled`/`rpg_conditions_enabled`/`rpg_saving_throws_enabled` (проверка попадания d20: `roll + attack >= 10 + defense`, натуральные 1/20, промах — 0 урона; спасброски заклинаний: `d20 + модификатор` против `save_dc` = 8 + PB + модификатор кастера, успех — половина урона, модификатор врага — из `monsters.json` по имени (`rpg_saving_throws_enabled`); `docs/RPG_COMBAT_ADAPTATION.md`).
- Навыковые проверки вне боя — `RpgSkillCheckService` (`scripts/domain/rpg/rpg_skill_check_service.gd`): d20 + модификатор характеристики (эффективные характеристики с расой) + бонус мастерства (владение навыком) + пассивные `skill_bonus` способности (например, `ability_favored_enemy` +2 к Выживанию; кап 20, опция `abilities_enabled`); детерминированный `RandomNumberGenerator` по `check_seed`; `GameSession.simulate_guild_cycle` проводит проверку Выживания для `explore`-событий (DC 12, успех +10 золота, `skill_checks`/`exploration_gold`), журнал — `EventLogFormatter.format_skill_check` (`docs/RPG_SKILL_CHECKS.md`).
- Экипировка и предметы (частично) — `RpgEquipmentService` (`scripts/domain/rpg/rpg_equipment_service.gd`): бонусы `hero.rpg.equipment` (оружие → урон, броня/щит → защита) применяются к копии героя в `BattleManager`, откат через `rpg_equipment_enabled` (`docs/RPG_EQUIPMENT.md`); инвентарь `hero.rpg.inventory` (валидируемые расходуемые предметы в `RpgProfileModel`), расходники в бою (`consumable_state`, `choose_rpg_consumable`, событие `consumable_used`, откат `rpg_consumables_enabled`), учёт расхода (`BattleManager.get_rpg_consumable_usage`), списание из инвентаря по завершении боя и пополнение расходников (победа на этаже, кратном 3 — герою без лечебных расходников 1 «Настой восстановления», `consumables_granted`, `format_consumable_granted`) в `GameSession.apply_battle_result` (`docs/RPG_INVENTORY_CONSUMABLES.md`).
- Офлайн-инструменты разработки (`tools/`): `dnd_convert.py` (конвертер), `balance_sim.gd` (баланс боёв, `docs/BALANCE_PASS.md`), `campaign_sim.gd` + `memory_save_repository.gd` (кампания с экономикой через `GameSession` с хранилищем в памяти, `docs/ECONOMY_SIM.md`); runtime на `tools/` не ссылается; при создании `export_presets.cfg` (TD-21) исключить `tools/*` и `tests/*` (`exclude_filter`).
- UI RPG-профиля — `RpgProfileFormatter` (`scripts/presentation/rpg_profile_formatter.gd`): отдельный блок в панели героя после `life`-блока (идентичность, прогрессия, характеристики, навыки, владения, заклинания, способности, экипировка с бонусами), fallback-и для legacy/невалидных данных (`docs/RPG_UI_PROFILE.md`).
- Оригинальные процедурные плейсхолдер-ассеты (этап 31) — `ProceduralArt` (`scripts/presentation/ui/procedural_art.gd`: чистые детерминированные функции над `Image` — портреты героев/врагов, фон Башни, иконки; без файлов/сцены/игровой логики) и `AssetLibrary` (`scripts/presentation/ui/asset_library.gd`: единственная точка загрузки PNG из `assets/generated/` + fallback в памяти + кеш; Presentation-слой). Офлайн-генератор `tools/build_placeholder_assets.gd` пишет 49 PNG (включая иконки `promote`/`demote`, боевые спрайты 96×128 и фон арены 720×240) и `manifest.json` (`sha256`/`pixel_sha256`, `-- --check`) и исключается из runtime/export (TD-21); `GameView` использует только `AssetLibrary` (без `FileAccess`/`Image.load_from_file`), `game.gd` остаётся контроллером и передаёт id/класс/редкость выбранного героя в `set_hero_detail`; список героев/врагов синхронизируется тестом с `data/heroes.json`, `data/gacha_heroes.json`, `data/battle_rules.json` (`docs/PLACEHOLDER_ASSETS.md`).
- Визуальный слой и адаптивный UI (TD-09/TD-14, этап 30) — `scripts/presentation/ui/`: `game_view.gd` (`GameView` — сборка узлов, отрисовка карточек/врагов/журнала, сигнал `hero_selected`, адаптивная раскладка и safe area; не обращается к сессии/бою/сохранениям), `ui_theme.gd` (палитра, `StyleBoxFlat`, строгая проверка и `load_or_build(path)` с fallback), `ui_layout.gd` (чистые правила: режим wide/compact, ширины колонок, safe-area отступы, мобильный масштабный коэффициент DPI/160); выбор режима в реальном окне учитывает `min(логический размер, физический размер Window)`, на Android/iOS `Window.content_scale_factor` приводит логическую единицу к ~1 dp; тема-ассет `assets/ui/infinite_tower_theme.tres` генерируется офлайн `tools/build_ui_theme.gd` и подключён через `gui/theme/custom`; `game.gd` — контроллер (сессия, бой, команды, форматирование) с делегирующими свойствами узлов для совместимости (`docs/UI_VISUAL_LAYER.md`, `tests/test_adaptive_ui.gd`).
- Графическая боевая арена (этап 33, первый срез визуального переворота боя) — `BattleArena` (`scripts/presentation/ui/battle_arena.gd`, Presentation, без сессии/боя/файлов): рисует оригинальный фон 720×240 (композиция в центральной полосе — луна/шпили/пол видны и в wide, и в compact) и чиби-спрайты 96×128 (процедурные `battle_hero_sprite`/`battle_enemy_sprite`/`arena_background` в `ProceduralArt`, загрузка через `AssetLibrary`), раскладывает отряд слева и врагов справа (2 ряда, `layout_slots`; высота спрайта `min(0.55·H, 0.1467·W)`, полосы HP и подписи подгоняются под шаг слотов — без наездов), показывает полосы HP с плавным `display_hp`, имена, чип этажа; детерминированно (`advance(delta)`, без ГПСЧ/часов; `paused`/`time_scale`, кэш раскладки) проигрывает события `BattleManager` — `battle_started` (баннер этажа), `hero_attack`/`enemy_attack` (выпад, дуга, вспышка/дрожь, «-N»/«КРИТ -N»/«Промах»), `enemy_defeated`/`hero_defeated` (наклон/приглушение/кольцо), `ability_used`/`spell_cast`/`consumable_used` (ауры, снаряды по цвету заклинания, лечение «+N», защита/бафф), `condition_applied`, `focus_order` (прицелы + баннер); бойцы ищутся по `id` (`target_id`/`actor_id`, добавлены в события врагов `BattleManager`), затем по имени — одинаковые имена врагов с этажа 3 не путаются; постоянный баннер «ПОБЕДА»/«ПОРАЖЕНИЕ» через `show_result(victory, completed_floor)` (подзаголовок по пройденному этажу); `GameView` держит арену в центральной панели (160/132 px), список врагов — в собственном `ScrollContainer` (136/120 px; 6 врагов без общей прокрутки на 1280×720), делегирует `sync_arena_roster`/`sync_arena_state`/`play_arena_event`/`show_arena_result`/`set_arena_paused`/`set_arena_time_scale`; `game.gd` передаёт простые словари состава/состояния и события боя, удерживает финальный кадр боя под баннером результата до следующего действия игрока, не создавая UI-узлов (`docs/BATTLE_ARENA.md`, `tests/test_battle_arena.gd`); покадровые анимации/звук/ручная визуальная проверка — TD-47.
- Призыв героев (Gacha / Summon, первый вертикальный срез) — контент `data/gacha_banners.json` (цены одиночного/пакетного призыва, веса редкостей, pity, компенсация за дубликаты, пул) и `data/gacha_heroes.json` (оригинальные шаблоны N/R/SR/SSR), валидируемые `GachaContentLoader` (`scripts/infrastructure/gacha_content_loader.gd`; шаблоны проходят `HeroContentLoader.load_hero_templates`, id не пересекаются со стартовым отрядом); детерминированный доменный `GachaService` (`scripts/domain/gacha/gacha_service.gd`: RNG с явным seed, веса, выбор из пула редкости, счётчики pity SR+/SSR); применение — `GameSession.summon_heroes` (списание золота, новый герой в отряд при < 5 или в `reserve` до 20, дубликат → золото по редкости и счётчик `gacha.duplicates`, атомарный откат при нехватке золота/мест); сохранение — аддитивные опциональные поля корня `reserve` и `gacha` в схеме v2 (`SaveManager` строго валидирует, старые сейвы получают значения по умолчанию); UI — кнопки «Призвать героя» (R) / «Призыв ×10» (M), строки журнала `EventLogFormatter.format_gacha_summon`/`format_gacha_result` (`docs/GACHA_SUMMON.md`). Коллекция героев и состав отряда (этап 32) — операции сессии `promote_reserve_hero`/`demote_party_hero`/`swap_reserve_and_party` (перенос героя между `heroes` и `reserve` без изменения данных, инварианты отряд 1..5 / резерв 0..20 / уникальные id, при отказе без мутаций) и `get_collection_view()` (копии значений); форматтер `HeroCollectionFormatter` (`scripts/presentation/hero_collection_formatter.gd`); `GameView.render_collection` — карточки коллекции, выбор героя резерва, `InputAdapter.CMD_PROMOTE_RESERVE`/`CMD_DEMOTE_PARTY` (клавиши E/Q), журнал и автосохранение (`docs/HERO_COLLECTION.md`); дополнительные баннеры, отдельный экран коллекции и интеграция резерва в гильдию/бой — TD-45.
- Задания гильдии (система миссий, первый вертикальный срез) — контент `data/missions.json` (schema 1: id/название/описание, цель `objective` типов `win_battles`/`reach_floor`/`guild_days`/`explore_successes` с `required`, награда `rewards.gold`), валидируемый `MissionsLoader` (`scripts/infrastructure/missions_loader.gd`); доменный `MissionService` (`scripts/domain/missions/mission_service.gd`: состояние `progress`/`claimed`, детерминированные события `battle_victory`/`guild_day`, клэмпы, идемпотентность, `claim_mission`/`claim_completed`, вход не мутируется); применение — `GameSession` (`apply_battle_result` при победе, `simulate_guild_cycle` с днями и успешными разведками, `claim_mission`/`claim_completed_missions` с проверкой переполнения золота, `get_missions`/`get_missions_view`, `missions_unavailable` при недоступном контенте); сохранение — аддитивное опциональное поле корня `missions` в схеме v2 (`SaveManager` строго валидирует `progress`/`claimed`, старые сейвы получают пустое состояние, `schema_version` остаётся 2); UI — панель «ЗАДАНИЯ ГИЛЬДИИ», кнопка «Забрать награды» (`InputAdapter.CMD_CLAIM_MISSIONS`, клавиша C), строки журнала `MissionFormatter` (`docs/MISSION_SYSTEM.md`). Остатки (принятие/ротация/сроки, другие цели и награды, баланс) — TD-46.

## План внедрения
1. Стабилизировать локальную модель профиля и версионированные сохранения.
2. Перевести UI на адаптивные контейнеры и общий слой команд ввода.
3. Настроить Android export preset и проверить landscape.
4. Ввести репозитории и mock-реализации.
5. Выбрать backend, реализовать авторизацию и синхронизацию.
6. Протестировать offline/online, конфликты и перенос между Windows и Android.


## Обновление этапа 35 (полный импорт dnd.su)

- `data/rpg/*` — 13 каталогов + `manifest.json` (добавлен `feats.json`): полный импорт официальных справочников dnd.su (528 заклинаний, 929 предметов, 2675 монстров, 87 народов, 21 класс, 121 подкласс, 86 предысторий, 105 черт, 20 состояний, прогрессия 1–20). Импортированные записи помечены тегом `dndsu`, базовые адаптированные записи сохранены.
- `tools/dndsu_import.py` — офлайн-импортер с HTML-кэшем вне репозитория (`--cache-dir`, `--no-network`, `--check`); runtime на `tools/` не ссылается.
- `RpgCatalogLoader` — 13 каталогов, лимит 4096 записей, новые размеры/типы/редкости, `utility`-заклинания, `rule_note`, пустой `ability_ids` классов/подклассов; `RpgCombatService.spell_state` обобщён на все заклинания каталога с валидной механикой.

## Обновление этапа 36 (хаб-лобби, 2026-12-31)

- **Данные/инфраструктура:** `data/hub_locations.json` (schema 1: метаданные хаба + 6 интерактивных точек с иконкой, действием, описанием, якорем 0..1 и признаком `heroes_reside`), валидируемый `HubLoader` (`scripts/infrastructure/hub_loader.gd`, лимиты/слаги/действия/якоря, `last_error`, ошибка не кэшируется в сессии).
- **Domain:** `HubService` (`scripts/domain/hub/hub_service.gd`) — чистый детерминированный сервис: нормализация состояния `{visited, last_location}`, `mark_visited` (лимит 64, причины `location_not_found`/`visited_limit`), FNV-1a `stable_hash`, `hero_home_location`/`residents_by_location` (жильё героев в жилых точках), `summary`.
- **Application/сохранения:** `GameSession` — `hub_state`, `get_hub_content`/`get_hub_error`/`get_hub_view` (глубокая копия; точки с `visited` и `residents` отряда и резерва), `visit_hub_location`, `_hub_state_for_save` (фильтрация неизвестных id при доступном контенте), `save_progress` пишет `hub`. `SaveManager` — аддитивное необязательное поле `hub` в схеме v2 (`visited` ≤ 64 ключей-слагов → `true`, `last_location` строка ≤ 64; строгая валидация, старые сейвы получают пустое состояние).
- **Presentation:** `HubFormatter` (тексты точки/жителей/сводки/первого посещения, таблица действий `action → [{command, label, icon}]`, причины отказа); `HubLobby` (`scripts/presentation/ui/hub_lobby.gd`, Control: фон `cover` 960×360, маркеры точек с иконками и подписями, жители-спрайты у жилых точек, выбранная/посещённые точки, чистые `layout_markers`/`marker_at`/`layout_hero_slots` с hit-зоной ≥ 56 px, ввод мышь/touch → `location_selected`); `GameView` — кнопка «Хаб» в шапке (вне колонки из 17 кнопок), оверлей `hub_overlay` (шапка, сцена, панель точки с кнопками-командами и `hub_log`, `ScrollContainer` на низких окнах), размеры wide/compact, кнопка «Хаб» 48 dp в обоих режимах, `hub_log` — кольцевой буфер 24 строки только при открытом хабе (очищается при открытии и старте боя), кнопки действий получают `disabled` из `_hub_action_disabled`; `InputAdapter` — `CMD_TOGGLE_HUB` (H) и `CMD_CLOSE_HUB` (Esc).
- **Контроллер:** `game.gd` — `_toggle_hub`/`_open_hub`/`_close_hub`/`_select_hub_location`/`_refresh_hub`; открытие выбирает `last_location` или первую точку и отмечает её посещённой (тихое сохранение, строка первого посещения в журнал); выбор точки кликом/тапом обновляет панель; `_refresh_ui` обновляет хаб при каждом автосохранении действий; «Войти в Башню» (`CMD_START_BATTLE`) закрывает хаб и запускает бой; в бою кнопка «Хаб» заблокирована, открыть хаб нельзя. Границы TD-09 сохранены (`game.gd` не создаёт узлы UI, `GameView`/`HubLobby` не трогают сессию/сохранения/файлы).
- **Графика:** `ProceduralArt.hub_background()` 960×360 (ночной лагерь у подножия Башни: небо/луна/горы/Башня, Врата с порталом, Круг Призыва, таверна, лавка, шатёр, доска заказов, фонари, кусты) и 7 иконок `hub`, `hub_summon`, `hub_tavern`, `hub_merchant`, `hub_missions`, `hub_barracks`, `hub_gate`; `AssetLibrary.hub_background()`; 57 ассетов, `manifest.json`, `-- --check`. Оригинальность: никаких сторонних ассетов/имён/образов (проверяется тестом). Подробности — `docs/HUB_LOBBY.md`.
