#!/usr/bin/env python3
"""Offline converter: DND_Master_AI catalogs -> INFINITE TOWER data/rpg/*.json.

The converter is an offline development tool. It is NOT part of the game
runtime: INFINITE TOWER reads only its own data/rpg/*.json catalogs.

Usage (run with a Python environment that can import DND_Master_AI):
    python tools/dnd_convert.py --source <path-to-DND_Master_AI>
    python tools/dnd_convert.py --source <path-to-DND_Master_AI> --check

Mechanics that can be read directly (hit dice, saves, skill ability map,
spell fields, item stats, monster stat blocks, progression tables, race
bonuses) are extracted and asserted against the source. Deliberate slice
adaptations (short rest limits, simplified heal values, etc.) are marked by
an explicit `adaptation` field in the generated catalogs and listed in
docs/RPG_CONTENT_SLICE.md. Names and descriptions are adapted to the
original INFINITE TOWER setting; no protected long-form source texts are
copied.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import sys
from pathlib import Path
from typing import Any

SOURCE_REPOSITORY = "https://github.com/maxnemolist/DND_Master_AI"
SOURCE_COMMIT = "1e53c8145c3c1e5c41677facbf25a8d0b0feada3"
CONTENT_VERSION = "1.0.0"
MANIFEST_SCHEMA_VERSION = 1
CATALOG_SCHEMA_VERSION = 1

DAMAGE_TYPES = {
    "Slashing": "slashing",
    "Piercing": "piercing",
    "Bludgeoning": "bludgeoning",
    "Fire": "fire",
    "Cold": "cold",
    "Lightning": "lightning",
    "Thunder": "thunder",
    "Poison": "poison",
    "Acid": "acid",
    "Psychic": "psychic",
    "Radiant": "radiant",
    "Necrotic": "necrotic",
    "Force": "force",
}

SCHOOLS = {
    "Evocation": "evocation",
    "Abjuration": "abjuration",
    "Divination": "divination",
    "Enchantment": "enchantment",
    "Conjuration": "conjuration",
    "Transmutation": "transmutation",
    "Necromancy": "necromancy",
    "Illusion": "illusion",
}

CASTING_TIMES = {
    "Action": "action",
    "Bonus Action": "bonus_action",
    "Reaction": "reaction",
}

ITEM_TYPES = {
    "Weapon": "weapon",
    "Armor": "armor",
    "Shield": "shield",
    "Potion": "potion",
    "Adventuring Gear": "adventuring_gear",
    "Ammunition": "ammunition",
}

WEAPON_CATEGORIES = {
    "Simple Melee": "simple_melee",
    "Martial Melee": "martial_melee",
    "Simple Ranged": "simple_ranged",
    "Martial Ranged": "martial_ranged",
}

ARMOR_CATEGORIES = {
    "Light": "light",
    "Medium": "medium",
    "Heavy": "heavy",
}

WEAPON_PROPERTIES = {
    "Finesse": "finesse",
    "Light": "light",
    "Thrown": "thrown",
    "Versatile": "versatile",
    "Heavy": "heavy",
    "Two-Handed": "two_handed",
    "Ammunition": "ammunition",
    "Reach": "reach",
}

SIZES = {"Small": "small", "Medium": "medium", "Large": "large"}

ATTACK_RANGE_TYPES = {"melee": "melee", "ranged": "ranged", "reach": "reach"}

SOURCE_FILES = (
    "engine/character/enums.py",
    "engine/character/classes.py",
    "engine/character/races.py",
    "engine/character/features.py",
    "engine/character/progression.py",
    "engine/spells.py",
    "engine/inventory.py",
    "engine/npc_library.py",
    "engine/npc_stat_block.py",
    "engine/conditions.py",
)

SKILL_OPTIONS_ADAPTATION = "Набор навыков для выбора ограничен шестью навыками среза; число выборов при необходимости уменьшено."
NO_CASTING_ADAPTATION = " Колдовство класса (Рейнджер/Паладин) в срезе не подключено: spell_ids пуст, ячейки не задаются."

CLASS_ABILITY_ADAPTATIONS = {
    "ability_second_wind": "Число применений в срезе фиксировано (2; в источнике — бонус мастерства), добавка «+ уровень воина» к лечению опущена. База лечения 1d10 сохранена.",
    "ability_favored_enemy": "В срезе — +2 к навыку Выживание; в источнике — преимущество на проверки Выживания/Интеллекта по избранному врагу.",
    "ability_mending_prayer": "Оригинальная адаптация Divine Domain: лечение 1d4; выбор домена в срез не входит.",
    "ability_lay_on_hands": "Упрощено до лечения 1d8 за применение; в источнике — запас лечения 5 × уровень.",
    "ability_hearth_ward": "В срезе — фиксированный +2 к лечению; в источнике — 2 + уровень заклинания.",
    "ability_colossus_slayer": "Условие «по уже раненой цели» и «раз за раунд» — уточнение среза; база 1d8 из источника.",
}

# Expected source feature effect (effect_type, value) for each class ability.
SOURCE_FEATURE_EFFECTS = {
    "ability_second_wind": ("second_wind", "1d10"),
    "ability_action_surge": ("action_surge", 1),
    "ability_favored_enemy": ("favored_enemy", 1),
    "ability_extra_attack": ("extra_attack", 1),
    "ability_arcane_recovery": ("arcane_recovery", 1),
    "ability_mending_prayer": ("divine_domain", 1),
    "ability_lay_on_hands": ("lay_on_hands", 5),
    "ability_improved_critical": ("improved_critical", 19),
    "ability_hearth_ward": ("disciple_of_life", 2),
    "ability_colossus_slayer": ("colossus_slayer", "1d8"),
}

# ---------------------------------------------------------------------------
# Original INFINITE TOWER adaptation overlay (names, ids, Russian texts).
# Mechanics below are pulled from DND_Master_AI and asserted against source.
# ---------------------------------------------------------------------------

ABILITIES = [
    ("STR", "Сила", "СИЛ", "Физическая мощь, ближний бой и перенос тяжестей."),
    ("DEX", "Ловкость", "ЛОВ", "Реакция, точность и скрытность."),
    ("CON", "Телосложение", "ТЕЛ", "Выносливость, здоровье и сопротивление невзгодам."),
    ("INT", "Интеллект", "ИНТ", "Знания, логика и постижение магии."),
    ("WIS", "Мудрость", "МДР", "Внимание, воля и чутьё."),
    ("CHA", "Харизма", "ХАР", "Обаяние, воля и убедительность."),
]

SKILLS = [
    ("skill_athletics", "Athletics", "Атлетика", "Бег, лазанье, плавание и применение грубой силы."),
    ("skill_perception", "Perception", "Внимательность", "Замечать детали, засады и скрытые угрозы."),
    ("skill_arcana", "Arcana", "Магия", "Знание заклинаний, рун и магических явлений."),
    ("skill_persuasion", "Persuasion", "Убеждение", "Влиять на людей словом, обаянием и доводами."),
    ("skill_stealth", "Stealth", "Скрытность", "Прятаться, красться и действовать незаметно."),
    ("skill_survival", "Survival", "Выживание", "Ориентироваться, выслеживать и жить в дикой местности."),
]

RACES = [
    {
        "id": "race_human",
        "source_race": "Human",
        "name": "Люди",
        "description": "Самый многочисленный народ долин: быстро приспосабливаются к новым ремёслам и обычаям.",
        "languages": ["common"],
        "tags": ["civilized"],
        "traits": [
            {
                "id": "trait_human_versatility",
                "name": "Разносторонность",
                "description": "Люди легко осваивают новое дело и получают один дополнительный навык на выбор.",
                "effects": [{"type": "skill_choice", "value": "any", "amount": 1}],
                "adaptation": "Оригинальная особенность среза: в источнике у людей только бонусы характеристик.",
            }
        ],
    },
    {
        "id": "race_elf",
        "source_race": "Elf",
        "name": "Эльфы",
        "description": "Древний лесной народ с острым восприятием и долгой памятью о первых песнях мира.",
        "languages": ["common", "elvish"],
        "tags": ["woodland", "ancient"],
        "traits": [
            {
                "id": "trait_elf_darkvision",
                "name": "Ночное зрение",
                "description": "В полумраке эльф видит так же ясно, как при свете дня.",
                "effects": [{"type": "sense", "value": "darkvision", "amount": 60}],
            },
            {
                "id": "trait_elf_keen_senses",
                "name": "Острый взгляд",
                "description": "Эльф владеет навыком Внимательность.",
                "effects": [{"type": "skill_proficiency", "value": "skill_perception"}],
            },
            {
                "id": "trait_elf_fey_ancestry",
                "name": "Стойкость к чарам",
                "description": "Эльф с преимуществом сопротивляется эффектам, вызывающим очарование.",
                "effects": [{"type": "save_advantage", "value": "charmed"}],
            },
        ],
    },
    {
        "id": "race_dwarf",
        "source_race": "Dwarf",
        "name": "Дворфы",
        "description": "Упорный подгорный народ, чтящий мастерство, договор и память предков.",
        "languages": ["common", "dwarvish"],
        "tags": ["mountain", "craftsmen"],
        "traits": [
            {
                "id": "trait_dwarf_darkvision",
                "name": "Ночное зрение",
                "description": "В полумраке дворф видит так же ясно, как при свете дня.",
                "effects": [{"type": "sense", "value": "darkvision", "amount": 60}],
            },
            {
                "id": "trait_dwarf_resilience",
                "name": "Стойкость к яду",
                "description": "Дворф с преимуществом сопротивляется яду и получает сопротивление урону ядом.",
                "effects": [
                    {"type": "save_advantage", "value": "poison"},
                    {"type": "damage_resistance", "value": "poison"},
                ],
            },
            {
                "id": "trait_dwarf_stonecunning",
                "name": "Камнерезный глаз",
                "description": "При проверках, связанных с камнем и кладкой, дворф удваивает бонус мастерства.",
                "effects": [{"type": "expertise_conditional", "value": "stonework"}],
            },
        ],
    },
]

CLASSES = [
    {
        "id": "class_warrior",
        "source_class": "Fighter",
        "name": "Воин",
        "description": "Закалённый боец переднего края: держит строй и выдерживает натиск.",
        "skill_choices": {"choose": 2, "options": ["skill_athletics", "skill_perception", "skill_survival"]},
        "proficiencies": ["armor_light", "armor_medium", "armor_heavy", "shield", "weapons_simple", "weapons_martial"],
        "spell_ids": [],
        "ability_ids": ["ability_second_wind", "ability_action_surge"],
        "tags": ["martial", "frontline"],
    },
    {
        "id": "class_archer",
        "source_class": "Ranger",
        "name": "Лучник",
        "description": "Меткий охотник и следопыт, бьющий с расстояния и читающий местность.",
        "skill_choices": {"choose": 2, "options": ["skill_athletics", "skill_perception", "skill_stealth", "skill_survival"]},
        "proficiencies": ["armor_light", "armor_medium", "shield", "weapons_simple", "weapons_martial"],
        "spell_ids": [],
        "ability_ids": ["ability_favored_enemy", "ability_extra_attack"],
        "tags": ["martial", "ranged"],
    },
    {
        "id": "class_mage",
        "source_class": "Wizard",
        "name": "Маг",
        "description": "Учёный чародей, обращающий знание в разрушительную и защитную силу.",
        "skill_choices": {"choose": 1, "options": ["skill_arcana"]},
        "proficiencies": ["weapons_simple"],
        "spellcasting_ability": "INT",
        "spell_ids": ["spell_ember_bolt", "spell_warding_veil", "spell_cinder_fan"],
        "ability_ids": ["ability_arcane_recovery"],
        "tags": ["caster", "scholar"],
    },
    {
        "id": "class_support",
        "source_class": "Cleric",
        "name": "Поддержка",
        "description": "Наставник и целитель отряда, поддерживающий союзников словом и светом.",
        "skill_choices": {"choose": 1, "options": ["skill_persuasion"]},
        "proficiencies": ["armor_light", "armor_medium", "shield", "weapons_simple"],
        "spellcasting_ability": "WIS",
        "spell_ids": ["spell_mending_light", "spell_warding_veil", "spell_shield_of_faith", "spell_guiding_bolt"],
        "ability_ids": ["ability_mending_prayer"],
        "tags": ["caster", "support"],
    },
    {
        "id": "class_guardian",
        "source_class": "Paladin",
        "name": "Страж",
        "description": "Несокрушимый защитник клятвы, принимающий удар на себя.",
        "skill_choices": {"choose": 1, "options": ["skill_athletics", "skill_persuasion"]},
        "proficiencies": ["armor_light", "armor_medium", "armor_heavy", "shield", "weapons_simple", "weapons_martial"],
        "spell_ids": [],
        "ability_ids": ["ability_lay_on_hands", "ability_extra_attack"],
        "tags": ["martial", "frontline", "oath"],
    },
]

SUBCLASSES = [
    {
        "id": "subclass_vanguard",
        "source_class": "Fighter",
        "source_subclass": "champion",
        "name": "Авангард",
        "description": "Мастер решающего удара: быстрее замечает брешь в обороне врага.",
        "ability_ids": ["ability_improved_critical"],
        "tags": ["martial", "offense"],
    },
    {
        "id": "subclass_hearth_keeper",
        "source_class": "Cleric",
        "source_subclass": "life",
        "name": "Хранитель очага",
        "description": "Хранитель тепла и уюта гильдии: его лечение особенно надёжно.",
        "ability_ids": ["ability_hearth_ward"],
        "tags": ["support", "healing"],
    },
    {
        "id": "subclass_shadow_master",
        "source_class": "Ranger",
        "source_subclass": "hunter",
        "name": "Мастер тени",
        "description": "Охотник, добивающий уже раненую добычу.",
        "ability_ids": ["ability_colossus_slayer"],
        "tags": ["ranged", "hunter"],
    },
]

BACKGROUNDS = [
    {
        "id": "background_veteran_guard",
        "name": "Ветеран стражи",
        "description": "Годы службы у городских ворот научили читать людей и держать удар.",
        "skill_ids": ["skill_athletics", "skill_perception"],
        "feature": {
            "name": "Страж порядка",
            "description": "В городах и крепостях стража охотнее идёт на контакт и делится слухами.",
        },
        "tags": ["urban", "military"],
    },
    {
        "id": "background_library_apprentice",
        "name": "Ученик библиотеки",
        "description": "Тишина читальных залов заменила ему детские игры.",
        "skill_ids": ["skill_arcana", "skill_persuasion"],
        "feature": {
            "name": "Учёный собеседник",
            "description": "В библиотеках и у образованных людей легче найти нужные сведения и поддержку.",
        },
        "tags": ["scholarly"],
    },
]

CLASS_ABILITIES = [
    {
        "id": "ability_second_wind",
        "source_class": "Fighter",
        "source_feature": "Second Wind",
        "name": "Второе дыхание",
        "description": "Бонусным действием воин восстанавливает 1d10 здоровья. Два применения до длительного отдыха.",
        "activation": "bonus_action",
        "uses_per_rest": 2,
        "effects": [{"type": "heal", "value": "1d10"}],
        "tags": ["warrior", "healing"],
    },
    {
        "id": "ability_action_surge",
        "source_class": "Fighter",
        "source_feature": "Action Surge",
        "name": "Рывок действия",
        "description": "Один раз до длительного отдыха воин получает дополнительное действие.",
        "activation": "free",
        "uses_per_rest": 1,
        "effects": [{"type": "action_grant", "value": "extra_action", "amount": 1}],
        "tags": ["warrior", "tempo"],
    },
    {
        "id": "ability_favored_enemy",
        "source_class": "Ranger",
        "source_feature": "Favored Enemy",
        "name": "Заклятый враг",
        "description": "Следопыт получает +2 к проверкам Выживания при выслеживании избранного врага.",
        "activation": "passive",
        "uses_per_rest": 0,
        "effects": [{"type": "skill_bonus", "value": "skill_survival", "amount": 2}],
        "tags": ["archer", "tracking"],
    },
    {
        "id": "ability_extra_attack",
        "source_class": "Ranger",
        "source_feature": "Extra Attack",
        "name": "Дополнительная атака",
        "description": "При действии атаки персонаж совершает две атаки вместо одной.",
        "activation": "passive",
        "uses_per_rest": 0,
        "effects": [{"type": "extra_attack", "amount": 1}],
        "tags": ["martial"],
    },
    {
        "id": "ability_arcane_recovery",
        "source_class": "Wizard",
        "source_feature": "Arcane Recovery",
        "name": "Магическое восстановление",
        "description": "Во время короткого отдыха маг восстанавливает одну потраченную ячейку заклинаний. Одно применение до длительного отдыха.",
        "activation": "rest",
        "uses_per_rest": 1,
        "effects": [{"type": "resource_grant", "value": "spell_slot", "amount": 1}],
        "tags": ["mage", "resource"],
    },
    {
        "id": "ability_mending_prayer",
        "source_class": "Cleric",
        "source_feature": "Divine Domain",
        "name": "Молитва восстановления",
        "description": "Действием поддержка лечит союзника на 1d4 здоровья. Два применения до длительного отдыха.",
        "activation": "action",
        "uses_per_rest": 2,
        "effects": [{"type": "heal", "value": "1d4"}],
        "tags": ["support", "healing"],
    },
    {
        "id": "ability_lay_on_hands",
        "source_class": "Paladin",
        "source_feature": "Lay on Hands",
        "name": "Возложение рук",
        "description": "Действием страж лечит союзника на 1d8 здоровья. Одно применение до длительного отдыха.",
        "activation": "action",
        "uses_per_rest": 1,
        "effects": [{"type": "heal", "value": "1d8"}],
        "tags": ["guardian", "healing"],
    },
    {
        "id": "ability_improved_critical",
        "source_class": "Fighter",
        "source_subclass": "champion",
        "source_feature": "Improved Critical",
        "name": "Точный расчёт",
        "description": "Критический удар при результате 19–20 на к20.",
        "activation": "passive",
        "uses_per_rest": 0,
        "effects": [{"type": "critical_range", "amount": 19}],
        "tags": ["vanguard", "offense"],
    },
    {
        "id": "ability_hearth_ward",
        "source_class": "Cleric",
        "source_subclass": "life",
        "source_feature": "Disciple of Life",
        "name": "Тепло очага",
        "description": "Любое лечебное заклинание восстанавливает на 2 дополнительных здоровья.",
        "activation": "passive",
        "uses_per_rest": 0,
        "effects": [{"type": "heal_bonus", "amount": 2}],
        "tags": ["hearth_keeper", "healing"],
    },
    {
        "id": "ability_colossus_slayer",
        "source_class": "Ranger",
        "source_subclass": "hunter",
        "source_feature": "Colossus Slayer",
        "name": "Добивающий удар",
        "description": "Против уже раненой цели один раз за раунд персонаж добавляет 1d8 урона.",
        "activation": "passive",
        "uses_per_rest": 0,
        "effects": [{"type": "damage_bonus", "value": "1d8"}],
        "tags": ["shadow_master", "offense"],
    },
]

SPELLS = [
    {
        "id": "spell_ember_bolt",
        "source_spell": "Fire Bolt",
        "name": "Уголёк",
        "description": "Сгусток огня срывается с ладони и жжёт выбранную цель.",
        "level": 0,
        "school": "evocation",
        "casting_time": "action",
        "range_ft": 120,
        "components": ["V", "S"],
        "concentration": False,
        "duration_rounds": 0,
        "damage_dice": "1d10",
        "damage_type": "fire",
        "healing_dice": None,
        "saving_throw": None,
        "requires_attack_roll": True,
        "source_condition": None,
        "condition_ids": [],
        "area_radius_ft": 0,
        "effects": [],
        "tags": ["offense", "fire"],
    },
    {
        "id": "spell_warding_veil",
        "source_spell": "Shield",
        "name": "Мерцающая завеса",
        "description": "Плотная пелена света на миг отклоняет удар: заклинатель получает +5 к защите до начала своего следующего хода.",
        "level": 1,
        "school": "abjuration",
        "casting_time": "reaction",
        "range_ft": 0,
        "components": ["V", "S"],
        "concentration": False,
        "duration_rounds": 1,
        "damage_dice": None,
        "damage_type": None,
        "healing_dice": None,
        "saving_throw": None,
        "requires_attack_roll": False,
        "source_condition": None,
        "condition_ids": [],
        "area_radius_ft": 0,
        "effects": [{"type": "defense_bonus", "amount": 5, "note": "до начала следующего хода"}],
        "tags": ["defense"],
    },
    {
        "id": "spell_mending_light",
        "source_spell": "Cure Wounds",
        "name": "Тёплый свет",
        "description": "Тёплое сияние затягивает раны существа, которого коснулся заклинатель.",
        "level": 1,
        "school": "evocation",
        "casting_time": "action",
        "range_ft": 0,
        "components": ["V", "S"],
        "concentration": False,
        "duration_rounds": 0,
        "damage_dice": None,
        "damage_type": None,
        "healing_dice": "1d8",
        "saving_throw": None,
        "requires_attack_roll": False,
        "source_condition": None,
        "condition_ids": [],
        "area_radius_ft": 0,
        "effects": [],
        "tags": ["healing"],
    },
    {
        "id": "spell_cinder_fan",
        "source_spell": "Burning Hands",
        "name": "Веер искр",
        "description": "Широкий веер искр вырывается из ладоней и опаляет всех впереди.",
        "level": 1,
        "school": "evocation",
        "casting_time": "action",
        "range_ft": 0,
        "components": ["V", "S"],
        "concentration": False,
        "duration_rounds": 0,
        "damage_dice": "3d6",
        "damage_type": "fire",
        "healing_dice": None,
        "saving_throw": "DEX",
        "requires_attack_roll": False,
        "source_condition": None,
        "condition_ids": [],
        "area_radius_ft": 15,
        "effects": [],
        "tags": ["area", "fire"],
    },
    {
        # Адаптация среза: в источнике — бонусное действие и цель-союзник в
        # пределах 60 футов; в срезе — действие, цель — сам заклинатель;
        # концентрация не моделируется, длительность — 10 раундов из состояния.
        "id": "spell_shield_of_faith",
        "source_spell": "Shield of Faith",
        "name": "Щит веры",
        "description": "Мерцающий щит света окутывает заклинателя: +2 к защите на 10 раундов.",
        "level": 1,
        "school": "abjuration",
        "casting_time": "action",
        "source_casting_time": "bonus_action",
        "range_ft": 60,
        "components": ["V", "S", "M"],
        "concentration": True,
        "duration_rounds": 10,
        "damage_dice": None,
        "damage_type": None,
        "healing_dice": None,
        "saving_throw": None,
        "requires_attack_roll": False,
        "source_condition": "Shielded",
        "condition_ids": ["condition_shielded"],
        "area_radius_ft": 0,
        "effects": [],
        "tags": ["buff", "defense", "radiant"],
    },
    {
        "id": "spell_guiding_bolt",
        "source_spell": "Guiding Bolt",
        "name": "Путеводный луч",
        "description": "Сноп света обжигает цель и указывает путь союзникам: следующая атака по цели совершается с преимуществом.",
        "level": 1,
        "school": "evocation",
        "casting_time": "action",
        "range_ft": 120,
        "components": ["V", "S"],
        "concentration": False,
        "duration_rounds": 0,
        "damage_dice": "4d6",
        "damage_type": "radiant",
        "healing_dice": None,
        "saving_throw": None,
        "requires_attack_roll": True,
        "source_condition": "Helped",
        "condition_ids": ["condition_helped"],
        "area_radius_ft": 0,
        "effects": [],
        "tags": ["offense", "radiant"],
    },
]

ITEMS = [
    {
        "id": "item_guard_blade",
        "source_item": "Longsword",
        "name": "Клинок стража",
        "description": "Надёжный прямой меч с широким долом — оружие тех, кто привык держать строй.",
        "tags": ["weapon", "martial"],
    },
    {
        "id": "item_scout_bow",
        "source_item": "Shortbow",
        "name": "Лук разведчика",
        "description": "Короткий гибкий лук, удобный в тесных коридорах и зарослях.",
        "tags": ["weapon", "ranged"],
    },
    {
        "id": "item_leather_armor",
        "source_item": "Leather",
        "name": "Кожаный доспех",
        "description": "Просмоленная кожа с мягкой подкладкой: не сковывает движений.",
        "tags": ["armor", "light"],
    },
    {
        "id": "item_restoration_draught",
        "source_item": "Healing Potion",
        "name": "Настой восстановления",
        "description": "Терпкий травяной настой, возвращающий силы раненому.",
        "tags": ["consumable", "healing"],
    },
    {
        "id": "item_scout_lantern",
        "source_item": "Torch",
        "name": "Походный фонарь",
        "description": "Закрытый фонарь с тёплым огоньком: освещает путь и не выдаёт отряд издалека.",
        "tags": ["gear", "light"],
    },
    {
        "id": "item_guard_shield",
        "source_item": "Shield",
        "name": "Щит стража",
        "description": "Обитый железом круглый щит, добавляющий +2 к защите.",
        "tags": ["armor", "shield"],
    },
]

MONSTERS = [
    {
        "id": "monster_cave_beast",
        "source_archetype": "bear",
        "name": "Пещерный зверь",
        "description": "Мохнатый обитатель нижних ярусов: бьёт лапой и клыками, полагаясь на ярость, а не на хитрость.",
        "attack_names": {"Bite": "Укус", "Claw": "Коготь"},
        "tags": ["beast", "cave"],
    },
    {
        "id": "monster_shadow_hunter",
        "source_archetype": "ghoul",
        "name": "Теневой охотник",
        "description": "Сутулая фигура, скользящая по краю света: в её когтях застывает тепло.",
        "attack_names": {"Bite": "Укус", "Claws": "Когти"},
        "tags": ["undead", "shadow"],
    },
    {
        "id": "monster_ruin_guardian",
        "source_archetype": "ogre",
        "name": "Страж руин",
        "description": "Огромный древний великан, сросшийся с камнем и корнями: охраняет забытые залы от непрошеных гостей.",
        "attack_names": {"Greatclub": "Дубина"},
        "tags": ["giant", "ruins"],
    },
]

CONDITIONS = [
    {
        "id": "condition_slowed",
        "source_condition": "Slowed",
        "name": "Замедление",
        "description": "Движение даётся тяжелее: скорость снижена на 10 футов.",
        "effects": [{"type": "movement", "amount": -10}],
        "stackable": False,
        "duration_rounds": 0,
        "tags": ["debuff"],
    },
    {
        "id": "condition_shielded",
        "source_condition": "Shielded",
        "name": "Под защитой",
        "description": "Мерцающая пелена или щит веры дают +2 к защите.",
        "effects": [{"type": "defense_bonus", "amount": 2}],
        "stackable": False,
        "duration_rounds": 10,
        "tags": ["buff"],
    },
    {
        "id": "condition_frightened",
        "source_condition": "Frightened",
        "name": "Испуг",
        "description": "Пока источник страха виден, броски атаки совершаются с помехой: бросок d20 делается дважды и берётся худший результат.",
        "adaptation": "Учитывается только помеха на броски атаки (как в источнике: ConditionType.FRIGHTENED в CONDITIONS_IMPOSING_ATTACK_DISADVANTAGE); запрет приближаться к источнику страха и штрафы к проверкам не моделируются.",
        "effects": [{"type": "attack_disadvantage"}],
        "stackable": False,
        "duration_rounds": 10,
        "tags": ["debuff"],
    },
    {
        "id": "condition_helped",
        "source_condition": "Helped",
        "name": "Наведённая цель",
        "description": "Следующая атака по цели совершается с преимуществом: бросок d20 делается дважды и берётся лучший результат.",
        "adaptation": "Преимущество на следующую атаку по цели (как в источнике: ConditionType.HELPED в CONDITIONS_GRANTING_ADVANTAGE_AGAINST); снимается после первого броска атаки по цели (независимо от попадания), без ограничения по раундам (duration_rounds 0 — до расхода или конца боя).",
        "effects": [{"type": "attack_advantage"}],
        "stackable": False,
        "duration_rounds": 0,
        "tags": ["debuff"],
    },
]


def _entry(catalog: str, entries: list[dict[str, Any]]) -> dict[str, Any]:
    return {
        "schema_version": CATALOG_SCHEMA_VERSION,
        "catalog": catalog,
        "entries": entries,
    }


def _assert(condition: bool, message: str) -> None:
    if not condition:
        raise RuntimeError(f"DND_Master_AI source mismatch: {message}")


def _spell_range_ft(value: str) -> int:
    """Convert a DND_Master_AI SpellRange value ('120 feet', 'Touch', 'Self') to feet."""
    text = str(value).strip()
    if text in ("Touch", "Self"):
        return 0
    if text.endswith(" feet"):
        return int(text.split()[0])
    raise RuntimeError(f"DND_Master_AI source mismatch: unsupported spell range {text!r}")


def _source_file_hashes(source: Path) -> dict[str, str]:
    hashes: dict[str, str] = {}
    for relative in SOURCE_FILES:
        path = source / relative
        if not path.is_file():
            raise RuntimeError(f"DND_Master_AI source file missing: {relative}")
        hashes[relative] = hashlib.sha256(path.read_bytes()).hexdigest()
    return hashes


def build_catalogs(source: Path) -> dict[str, bytes]:
    """Read DND_Master_AI source modules and build deterministic catalog bytes."""
    src = str(source.resolve())
    if src not in sys.path:
        sys.path.insert(0, src)
    # Do not write __pycache__ into the source repository.
    sys.dont_write_bytecode = True

    from engine.character.enums import Ability, CharacterClass, Race, Skill, SKILL_ABILITY
    from engine.character.races import (
        RACIAL_ABILITY_BONUSES,
        RACIAL_FEATURES,
        RACIAL_SIZE,
        RACIAL_SPEED,
    )
    from engine.character.classes import (
        CLASS_FEATURES,
        CLASS_HIT_DIE,
        CLASS_SAVING_THROWS,
        CLASS_SKILL_CHOICES,
        SUBCLASS_FEATURES,
    )
    from engine.character.progression import (
        PROFICIENCY_BONUS_BY_LEVEL,
        XP_THRESHOLDS,
    )
    from engine.spells import SPELL_CATALOG, get_spell_slots
    from engine.inventory import ITEM_CATALOG
    from engine.npc_library import get_archetype
    from engine.conditions import (
        CONDITIONS_GRANTING_ADVANTAGE_AGAINST,
        CONDITIONS_IMPOSING_ATTACK_DISADVANTAGE,
        ConditionType,
    )

    catalogs: dict[str, Any] = {}

    # --- abilities ---
    catalogs["abilities"] = _entry(
        "abilities",
        [
            {"id": ability_id, "name": name, "short": short, "description": description}
            for ability_id, name, short, description in ABILITIES
        ],
    )

    # --- skills (ability_id must match source SKILL_ABILITY) ---
    skill_entries = []
    for skill_id, source_name, name, description in SKILLS:
        source_skill = Skill(source_name)
        ability_id = SKILL_ABILITY[source_skill].value
        skill_entries.append(
            {
                "id": skill_id,
                "name": name,
                "ability_id": ability_id,
                "description": description,
            }
        )
    catalogs["skills"] = _entry("skills", skill_entries)

    # --- races (bonuses/size/speed/features from source, effects asserted) ---
    skill_source_by_id = {row[0]: row[1] for row in SKILLS}

    def _source_race_effects(race: Race) -> set[tuple[str, str]]:
        return {
            (effect.effect_type, str(effect.value))
            for feature in RACIAL_FEATURES[race]
            for effect in feature.effects
        }

    def _slice_race_effects(traits: list[dict[str, Any]]) -> set[tuple[str, str]]:
        result: set[tuple[str, str]] = set()
        for trait_spec in traits:
            for effect in trait_spec["effects"]:
                effect_type = effect["type"]
                if effect_type in ("skill_proficiency", "skill_bonus"):
                    value: Any = skill_source_by_id[effect["value"]]
                elif effect_type == "sense":
                    # Slice: {"type": "sense", "value": "darkvision", "amount": 60}
                    # Source: ("darkvision", 60)
                    result.add((str(effect["value"]), str(effect.get("amount"))))
                    continue
                elif "value" in effect:
                    value = effect["value"]
                else:
                    value = effect.get("amount")
                result.add((effect_type, str(value)))
        return result

    race_entries = []
    for spec in RACES:
        race = Race(spec["source_race"])
        bonuses = RACIAL_ABILITY_BONUSES[race]
        size = SIZES[RACIAL_SIZE[race].value]
        speed = int(RACIAL_SPEED[race])
        if race in (Race.ELF, Race.DWARF):
            _assert(
                _slice_race_effects(spec["traits"]) == _source_race_effects(race),
                f"{race.value} trait effects",
            )
        else:
            _assert(not RACIAL_FEATURES[race], f"{race.value} has no source features")
            _assert(
                all("adaptation" in trait_spec for trait_spec in spec["traits"]),
                f"{spec['id']} original traits must be marked as adaptation",
            )
        traits_output = []
        for trait_spec in spec["traits"]:
            trait_out = {
                "id": trait_spec["id"],
                "name": trait_spec["name"],
                "description": trait_spec["description"],
                "effects": trait_spec["effects"],
            }
            if "adaptation" in trait_spec:
                trait_out["adaptation"] = trait_spec["adaptation"]
            traits_output.append(trait_out)
        race_entries.append(
            {
                "id": spec["id"],
                "name": spec["name"],
                "description": spec["description"],
                "size": size,
                "speed": speed,
                "ability_bonuses": {ability.value: int(bonus) for ability, bonus in bonuses.items()},
                "traits": traits_output,
                "languages": spec["languages"],
                "tags": spec["tags"],
            }
        )
    _assert(RACIAL_ABILITY_BONUSES[Race.HUMAN] == {a: 1 for a in Ability}, "Human bonuses")
    _assert(RACIAL_ABILITY_BONUSES[Race.ELF] == {Ability.DEX: 2}, "Elf bonuses")
    _assert(RACIAL_ABILITY_BONUSES[Race.DWARF] == {Ability.CON: 2}, "Dwarf bonuses")
    _assert(RACIAL_SPEED[Race.DWARF] == 25 and RACIAL_SPEED[Race.ELF] == 30, "Race speeds")
    _assert(len(RACIAL_FEATURES[Race.ELF]) >= 3 and len(RACIAL_FEATURES[Race.DWARF]) >= 3, "Race features")
    catalogs["races"] = _entry("races", race_entries)

    # --- conditions ---
    # Механика состояний сверяется с таблицами источника:
    # - Frightened → помеха на броски атаки (CONDITIONS_IMPOSING_ATTACK_DISADVANTAGE);
    # - Helped → преимущество для атакующих по цели (CONDITIONS_GRANTING_ADVANTAGE_AGAINST);
    # - Shielded → +2 к защите (_shield_ac_bonus в engine/combat.py; здесь — defense_bonus 2);
    # - Slowed → −10 футов скорости (movement; в срезе движение не моделируется).
    _assert(
        ConditionType.FRIGHTENED in CONDITIONS_IMPOSING_ATTACK_DISADVANTAGE,
        "source: Frightened imposes attack disadvantage",
    )
    _assert(
        ConditionType.HELPED in CONDITIONS_GRANTING_ADVANTAGE_AGAINST,
        "source: Helped grants advantage against the target",
    )
    condition_entries = []
    for spec in CONDITIONS:
        condition_type = ConditionType(spec["source_condition"])
        if condition_type == ConditionType.FRIGHTENED:
            _assert(
                condition_type in CONDITIONS_IMPOSING_ATTACK_DISADVANTAGE,
                "frightened: attack disadvantage set",
            )
            _assert(
                spec["effects"] == [{"type": "attack_disadvantage"}],
                "frightened: slice effect is attack_disadvantage",
            )
        if condition_type == ConditionType.HELPED:
            _assert(
                condition_type in CONDITIONS_GRANTING_ADVANTAGE_AGAINST,
                "helped: advantage against set",
            )
            _assert(
                spec["effects"] == [{"type": "attack_advantage"}],
                "helped: slice effect is attack_advantage",
            )
        condition_out = {
            "id": spec["id"],
            "name": spec["name"],
            "description": spec["description"],
            "effects": spec["effects"],
            "stackable": spec["stackable"],
            "duration_rounds": spec["duration_rounds"],
            "tags": spec["tags"],
        }
        if "adaptation" in spec:
            condition_out["adaptation"] = spec["adaptation"]
        condition_entries.append(condition_out)
    catalogs["conditions"] = _entry("conditions", condition_entries)

    # --- spells (mechanics extracted from SPELL_CATALOG and asserted) ---
    conditions_by_id = {condition_spec["id"]: condition_spec for condition_spec in CONDITIONS}
    spell_entries = []
    for spec in SPELLS:
        source_spell = SPELL_CATALOG[spec["source_spell"]]
        # Длительность заклинания в раундах и (для заклинаний с состояниями)
        # длительность накладываемого состояния сверяются с источником/каталогом.
        _assert(
            int(source_spell.duration_rounds or 0) == spec["duration_rounds"],
            f"{spec['source_spell']} duration_rounds",
        )
        for condition_id in spec["condition_ids"]:
            _assert(condition_id in conditions_by_id, f"{spec['id']} condition {condition_id} exists")
            _assert(
                conditions_by_id[condition_id]["duration_rounds"] == spec["duration_rounds"],
                f"{spec['id']} condition {condition_id} duration matches spell",
            )
        _assert(source_spell.level == spec["level"], f"{spec['source_spell']} level")
        _assert(SCHOOLS[source_spell.school.value] == spec["school"], f"{spec['source_spell']} school")
        # source_casting_time задаётся только при осознанной адаптации типа
        # исполнения (Shield of Faith: bonus_action → action); иначе тип
        # исполнения совпадает с источником.
        source_casting_time = CASTING_TIMES[source_spell.casting_time.value]
        _assert(
            source_casting_time == spec.get("source_casting_time", spec["casting_time"]),
            f"{spec['source_spell']} source casting_time",
        )
        _assert(
            source_spell.condition_applied == spec["source_condition"],
            f"{spec['source_spell']} condition_applied",
        )
        _assert(bool(source_spell.concentration) == spec["concentration"], f"{spec['source_spell']} concentration")
        _assert(
            bool(source_spell.requires_attack_roll) == spec["requires_attack_roll"],
            f"{spec['source_spell']} attack roll",
        )
        source_damage = source_spell.damage_dice
        source_heal = source_spell.healing_dice
        _assert(source_damage == spec["damage_dice"], f"{spec['source_spell']} damage dice")
        _assert(source_heal == spec["healing_dice"], f"{spec['source_spell']} healing dice")
        if source_spell.damage_type is not None:
            _assert(
                DAMAGE_TYPES[source_spell.damage_type.value] == spec["damage_type"],
                f"{spec['source_spell']} damage type",
            )
        else:
            _assert(spec["damage_type"] is None, f"{spec['source_spell']} has no damage type")
        source_save = source_spell.saving_throw.value if source_spell.saving_throw is not None else None
        _assert(source_save == spec["saving_throw"], f"{spec['source_spell']} saving throw")
        source_radius = source_spell.area_radius_ft or 0
        _assert(int(source_radius) == spec["area_radius_ft"], f"{spec['source_spell']} area radius")
        source_range_ft = _spell_range_ft(source_spell.spell_range)
        _assert(source_range_ft == spec["range_ft"], f"{spec['source_spell']} range")
        _assert(
            [str(component) for component in source_spell.components] == spec["components"],
            f"{spec['source_spell']} components",
        )
        spell_entries.append(
            {
                "id": spec["id"],
                "name": spec["name"],
                "description": spec["description"],
                "level": spec["level"],
                "school": spec["school"],
                "casting_time": spec["casting_time"],
                "range_ft": source_range_ft,
                "components": spec["components"],
                "concentration": bool(source_spell.concentration),
                "duration_rounds": int(source_spell.duration_rounds or 0),
                "damage_dice": source_damage,
                "damage_type": spec["damage_type"],
                "healing_dice": source_heal,
                "saving_throw": source_save,
                "requires_attack_roll": bool(source_spell.requires_attack_roll),
                "condition_ids": list(spec["condition_ids"]),
                "area_radius_ft": int(source_radius),
                "effects": spec["effects"],
                "tags": spec["tags"],
            }
        )
    catalogs["spells"] = _entry("spells", spell_entries)

    # --- class abilities (source feature effects and level requirements asserted) ---
    ability_entries = []
    for spec in CLASS_ABILITIES:
        char_class = CharacterClass(spec["source_class"])
        features = CLASS_FEATURES.get(char_class, [])
        if "source_subclass" in spec:
            sub_key = (char_class, spec["source_subclass"])
            _assert(sub_key in SUBCLASS_FEATURES, f"subclass {sub_key} exists")
            features = SUBCLASS_FEATURES[sub_key]
        feature = next((item for item in features if item.name == spec["source_feature"]), None)
        _assert(feature is not None, f"{spec['source_feature']} exists for {char_class.value}")
        expected_type, expected_value = SOURCE_FEATURE_EFFECTS[spec["id"]]
        source_effects = [(str(effect.effect_type), str(effect.value)) for effect in feature.effects]
        _assert(
            (expected_type, str(expected_value)) in source_effects,
            f"{spec['source_feature']} effect {expected_type}={expected_value}",
        )
        min_level = int(getattr(feature, "level_requirement", 1) or 1)
        _assert(1 <= min_level <= 20, f"{spec['source_feature']} level requirement")
        effects_by_type = {effect["type"]: effect for effect in spec["effects"]}
        if spec["id"] == "ability_second_wind":
            _assert(effects_by_type["heal"]["value"] == str(expected_value), "second wind dice")
        if spec["id"] in ("ability_action_surge", "ability_extra_attack", "ability_arcane_recovery"):
            _assert(int(effects_by_type[next(iter(effects_by_type))]["amount"]) == int(expected_value), f"{spec['id']} amount")
        if spec["id"] == "ability_improved_critical":
            _assert(int(effects_by_type["critical_range"]["amount"]) == int(expected_value), "improved critical range")
        if spec["id"] == "ability_hearth_ward":
            _assert(int(effects_by_type["heal_bonus"]["amount"]) == int(expected_value), "hearth ward amount")
        if spec["id"] == "ability_colossus_slayer":
            _assert(effects_by_type["damage_bonus"]["value"] == str(expected_value), "colossus slayer dice")
        ability_out = {
            "id": spec["id"],
            "name": spec["name"],
            "description": spec["description"],
            "activation": spec["activation"],
            "uses_per_rest": spec["uses_per_rest"],
            "min_level": min_level,
            "effects": spec["effects"],
        }
        if spec["id"] in CLASS_ABILITY_ADAPTATIONS:
            ability_out["adaptation"] = CLASS_ABILITY_ADAPTATIONS[spec["id"]]
        ability_out["tags"] = spec["tags"]
        ability_entries.append(ability_out)
    catalogs["class_abilities"] = _entry("class_abilities", ability_entries)

    # --- items (mechanics extracted from ITEM_CATALOG) ---
    item_entries = []
    for spec in ITEMS:
        source_item = ITEM_CATALOG[spec["source_item"]]
        source_type = ITEM_TYPES[source_item.item_type.value]
        entry: dict[str, Any] = {
            "id": spec["id"],
            "name": spec["name"],
            "description": spec["description"],
            "item_type": source_type,
            "weight": float(source_item.weight),
            "value_gp": int(source_item.value_gp),
            "rarity": str(source_item.rarity.value).lower(),
            "stackable": bool(source_item.stackable),
            "tags": spec["tags"],
        }
        if source_type == "weapon":
            _assert(source_item.damage_dice is not None, f"{spec['source_item']} damage dice")
            entry["weapon_category"] = WEAPON_CATEGORIES[source_item.weapon_category.value]
            entry["damage_dice"] = source_item.damage_dice
            entry["damage_type"] = DAMAGE_TYPES[source_item.damage_type.value]
            entry["properties"] = [WEAPON_PROPERTIES[p.value] for p in source_item.properties]
            entry["range_ft"] = int(source_item.range_ft or 0)
        elif source_type == "armor":
            entry["armor_category"] = ARMOR_CATEGORIES[source_item.armor_category.value]
            entry["base_ac"] = int(source_item.base_ac)
            entry["dex_cap"] = None if source_item.dex_cap is None else int(source_item.dex_cap)
            entry["strength_required"] = int(source_item.strength_required or 0)
            entry["stealth_disadvantage"] = bool(source_item.stealth_disadvantage)
        elif source_type == "shield":
            entry["defense_bonus"] = 2
        elif source_type == "potion":
            _assert(source_item.heal_dice is not None, f"{spec['source_item']} heal dice")
            entry["heal_dice"] = source_item.heal_dice
        item_entries.append(entry)
    _assert(ITEM_CATALOG["Longsword"].damage_dice == "1d8", "Longsword dice")
    _assert(ITEM_CATALOG["Leather"].base_ac == 11, "Leather base AC")
    _assert(ITEM_CATALOG["Shield"].item_type.value == "Shield", "Shield type")
    catalogs["items"] = _entry("items", item_entries)

    # --- classes (hit die/saves/skill option validity/spellcasting from source) ---
    class_entries = []
    for spec in CLASSES:
        char_class = CharacterClass(spec["source_class"])
        hit_die = CLASS_HIT_DIE[char_class]
        saves = [ability.value for ability in CLASS_SAVING_THROWS[char_class]]
        _assert(len(saves) == 2, f"{char_class.value} saving throws")
        source_choices = CLASS_SKILL_CHOICES[char_class]
        source_option_names = {option.value for option in source_choices.options}
        for option_id in spec["skill_choices"]["options"]:
            _assert(option_id in skill_source_by_id, f"{spec['id']} skill option id {option_id}")
            _assert(
                skill_source_by_id[option_id] in source_option_names,
                f"{char_class.value} skill option {option_id}",
            )
            _assert(option_id in {row[0] for row in SKILLS}, f"{option_id} in slice skills")
        _assert(
            int(spec["skill_choices"]["choose"]) <= int(source_choices.choose),
            f"{char_class.value} skill choice count",
        )
        has_casting = "spellcasting_ability" in spec
        _assert(bool(spec["spell_ids"]) == has_casting, f"{spec['id']} spellcasting/spell_ids consistency")
        if has_casting:
            spellcasting_features = [
                feature for feature in CLASS_FEATURES.get(char_class, []) if feature.name == "Spellcasting"
            ]
            _assert(bool(spellcasting_features), f"{char_class.value} Spellcasting feature exists")
            _assert(
                any(
                    str(effect.effect_type) == "spellcasting" and str(effect.value) == spec["spellcasting_ability"]
                    for feature in spellcasting_features
                    for effect in feature.effects
                ),
                f"{char_class.value} spellcasting ability",
            )
        entry = {
            "id": spec["id"],
            "name": spec["name"],
            "description": spec["description"],
            "hit_die": hit_die,
            "saving_throws": saves,
            "skill_choices": spec["skill_choices"],
            "proficiencies": spec["proficiencies"],
            "spell_ids": spec["spell_ids"],
            "ability_ids": spec["ability_ids"],
            "adaptation": SKILL_OPTIONS_ADAPTATION
            + (NO_CASTING_ADAPTATION if spec["id"] in ("class_archer", "class_guardian") else ""),
        }
        if has_casting:
            entry["spellcasting_ability"] = spec["spellcasting_ability"]
        entry["tags"] = spec["tags"]
        class_entries.append(entry)
    catalogs["classes"] = _entry("classes", class_entries)

    # --- subclasses ---
    subclass_entries = []
    for spec in SUBCLASSES:
        char_class = CharacterClass(spec["source_class"])
        _assert(
            (char_class, spec["source_subclass"]) in SUBCLASS_FEATURES,
            f"subclass {spec['source_subclass']} for {char_class.value}",
        )
        subclass_entries.append(
            {
                "id": spec["id"],
                "name": spec["name"],
                "description": spec["description"],
                "class_id": {
                    "Fighter": "class_warrior",
                    "Cleric": "class_support",
                    "Ranger": "class_archer",
                }[spec["source_class"]],
                "ability_ids": spec["ability_ids"],
                "tags": spec["tags"],
            }
        )
    catalogs["subclasses"] = _entry("subclasses", subclass_entries)

    # --- backgrounds ---
    catalogs["backgrounds"] = _entry(
        "backgrounds",
        [
            {
                "id": spec["id"],
                "name": spec["name"],
                "description": spec["description"],
                "skill_ids": spec["skill_ids"],
                "feature": spec["feature"],
                "tags": spec["tags"],
            }
            for spec in BACKGROUNDS
        ],
    )

    # --- monsters (stat blocks extracted from get_archetype) ---
    monster_entries = []
    for spec in MONSTERS:
        block = get_archetype(spec["source_archetype"])
        attacks = []
        for attack in block.attacks:
            source_range_type = str(attack.range_type).lower()
            _assert(source_range_type in ATTACK_RANGE_TYPES, f"{attack.name} range type {source_range_type}")
            attacks.append(
                {
                    "name": spec["attack_names"][attack.name],
                    "damage_dice": attack.damage_dice,
                    "damage_type": DAMAGE_TYPES[attack.damage_type.value],
                    "to_hit_bonus": int(attack.to_hit_bonus),
                    "range_type": ATTACK_RANGE_TYPES[source_range_type],
                    "range_ft": int(attack.range_value or 0),
                }
            )
        monster_entries.append(
            {
                "id": spec["id"],
                "name": spec["name"],
                "description": spec["description"],
                "tier": str(block.tier.value),
                "challenge_rating": str(block.challenge_rating),
                "creature_type": str(block.creature_type),
                "size": SIZES[block.size],
                "armor_class": int(block.armor_class),
                "hit_points": int(block.hit_points),
                "speed_ft": int(block.speed_ft),
                "ability_scores": {key: int(value) for key, value in block.ability_scores.items()},
                "multiattack_count": int(block.multiattack_count),
                "attacks": attacks,
                "damage_resistances": [DAMAGE_TYPES[d.value] for d in block.damage_resistances],
                "damage_immunities": [DAMAGE_TYPES[d.value] for d in block.damage_immunities],
                "damage_vulnerabilities": [DAMAGE_TYPES[d.value] for d in block.damage_vulnerabilities],
                "tags": spec["tags"],
            }
        )
    _assert(get_archetype("bear").hit_points == 34, "bear HP")
    _assert(get_archetype("ghoul").armor_class == 12, "ghoul AC")
    _assert(get_archetype("ogre").multiattack_count == 1, "ogre multiattack")
    catalogs["monsters"] = _entry("monsters", monster_entries)

    # --- progression (XP thresholds, proficiency bonus, ASI, slots) ---
    # Полная таблица 1–20: XP-пороги и бонус мастерства — из XP_THRESHOLDS /
    # PROFICIENCY_BONUS_BY_LEVEL источника DND_Master_AI, ячейки полных кастеров —
    # из get_spell_slots (уровни ячеек 1–9). ASI-уровни 4/8/12/16/19 — правило среза
    # (в engine/character/progression.py таблицы ASI нет; в источнике лишь
    # упомянуты дополнительные ASI Fighter 6/14 и Rogue 10), проверяются ассертом.
    progression_max_level = 20
    asi_levels = {4, 8, 12, 16, 19}
    levels = []
    for level in range(1, progression_max_level + 1):
        slots = {}
        for class_id, source_class in (
            ("class_mage", CharacterClass.WIZARD),
            ("class_support", CharacterClass.CLERIC),
        ):
            source_slots = get_spell_slots(source_class, level)
            slots[class_id] = {str(slot_level): int(count) for slot_level, count in sorted(source_slots.items())}
        levels.append(
            {
                "level": level,
                "xp_required": int(XP_THRESHOLDS[level]),
                "proficiency_bonus": int(PROFICIENCY_BONUS_BY_LEVEL[level]),
                "ability_score_improvement": level in asi_levels,
                "spell_slots": slots,
            }
        )
    _assert(len(XP_THRESHOLDS) == 21 and len(PROFICIENCY_BONUS_BY_LEVEL) == 21, "source progression tables have 20 levels")
    _assert(progression_max_level == len(XP_THRESHOLDS) - 1 == len(PROFICIENCY_BONUS_BY_LEVEL) - 1 == 20, "progression max level matches source tables")
    _assert(XP_THRESHOLDS[2] == 300 and XP_THRESHOLDS[5] == 6500, "XP thresholds")
    _assert(XP_THRESHOLDS[20] == 355000, "XP threshold 20")
    _assert(PROFICIENCY_BONUS_BY_LEVEL[5] == 3 and PROFICIENCY_BONUS_BY_LEVEL[20] == 6, "proficiency bonus")
    _assert(PROFICIENCY_BONUS_BY_LEVEL == [0, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 6, 6, 6, 6], "full proficiency bonus table")
    _assert(len(levels) == 20 and levels[19]["level"] == 20, "progression table 1-20")
    _assert(
        [entry["level"] for entry in levels if entry["ability_score_improvement"]] == [4, 8, 12, 16, 19],
        "ASI levels 4/8/12/16/19 (slice rule) exactly in table",
    )
    _assert(sum(1 for entry in levels if entry["ability_score_improvement"]) == 5, "exactly five ASI levels")
    full_caster_20 = {"1": 4, "2": 3, "3": 3, "4": 3, "5": 3, "6": 2, "7": 2, "8": 1, "9": 1}
    _assert(levels[19]["spell_slots"]["class_mage"] == full_caster_20, "mage level-20 slots full vector")
    _assert(levels[19]["spell_slots"]["class_support"] == full_caster_20, "support level-20 slots full vector")
    _assert(levels[0]["spell_slots"]["class_mage"] == {"1": 2} and levels[0]["spell_slots"]["class_support"] == {"1": 2}, "level-1 caster slots")
    _assert(
        all(levels[index]["spell_slots"]["class_mage"] == levels[index]["spell_slots"]["class_support"] for index in range(20)),
        "both full casters share the same slot table",
    )
    catalogs["progression"] = {
        "schema_version": CATALOG_SCHEMA_VERSION,
        "catalog": "progression",
        "max_level": progression_max_level,
        "levels": levels,
    }

    files: dict[str, bytes] = {}
    catalog_summaries = []
    for catalog in CATALOG_ORDER:
        payload = catalogs[catalog]
        raw = (json.dumps(payload, ensure_ascii=False, indent=2) + "\n").encode("utf-8")
        files[f"{catalog}.json"] = raw
        count = len(payload["levels"]) if catalog == "progression" else len(payload["entries"])
        catalog_summaries.append(
            {
                "catalog": catalog,
                "file": f"{catalog}.json",
                "schema_version": CATALOG_SCHEMA_VERSION,
                "entry_count": count,
                "sha256": hashlib.sha256(raw).hexdigest(),
            }
        )

    manifest = {
        "schema_version": MANIFEST_SCHEMA_VERSION,
        "content_version": CONTENT_VERSION,
        "generated_by": "tools/dnd_convert.py",
        "sources": [
            {
                "name": "DND_Master_AI",
                "repository": SOURCE_REPOSITORY,
                "commit": SOURCE_COMMIT,
                "file_sha256": _source_file_hashes(source),
                "rights": (
                    "Owner-confirmed content (decision 2026-12-31, docs/DND_CONTENT_AUDIT.md); "
                    "converted offline and adapted into original INFINITE TOWER catalogs; "
                    "not a runtime dependency."
                ),
            },
            {
                "name": "RealmAI Engine",
                "repository": "https://github.com/CocoLng/RealmAI-Engine",
                "license": "MIT",
                "rights": "MIT License, Copyright (c) 2026 CocoLng; upstream attribution preserved; no upstream runtime code is bundled.",
            },
        ],
        "catalogs": catalog_summaries,
    }
    files["manifest.json"] = (json.dumps(manifest, ensure_ascii=False, indent=2) + "\n").encode("utf-8")
    return files


CATALOG_ORDER = [
    "abilities",
    "skills",
    "races",
    "classes",
    "subclasses",
    "backgrounds",
    "class_abilities",
    "spells",
    "items",
    "monsters",
    "conditions",
    "progression",
]


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", required=True, help="Path to a DND_Master_AI checkout with engine/")
    parser.add_argument(
        "--output",
        default=str(Path(__file__).resolve().parent.parent / "data" / "rpg"),
        help="Output catalog directory (default: <repo>/data/rpg)",
    )
    parser.add_argument("--check", action="store_true", help="Do not write; fail if output differs")
    args = parser.parse_args(argv)

    source = Path(args.source)
    if not (source / "engine").is_dir():
        print(f"error: {source} does not contain engine/", file=sys.stderr)
        return 2
    out_dir = Path(args.output)
    files = build_catalogs(source)

    if args.check:
        mismatches = []
        for name, raw in sorted(files.items()):
            path = out_dir / name
            if not path.is_file() or path.read_bytes() != raw:
                mismatches.append(name)
        if out_dir.is_dir():
            for path in sorted(out_dir.glob("*.json")):
                if path.name not in files:
                    mismatches.append(f"extra:{path.name}")
        if mismatches:
            print("output is out of date: " + ", ".join(mismatches), file=sys.stderr)
            return 1
        print(f"catalogs up to date ({len(files)} files)")
        return 0

    out_dir.mkdir(parents=True, exist_ok=True)
    for name, raw in sorted(files.items()):
        (out_dir / name).write_bytes(raw)
    print(f"wrote {len(files)} files to {out_dir}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
