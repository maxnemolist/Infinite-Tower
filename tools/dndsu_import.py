#!/usr/bin/env python3
"""Offline/online importer of the dnd.su reference catalog into data/rpg/*.

The owner explicitly permitted using https://dnd.su as a reference source for
INFINITE TOWER content (2026-12-31).  The importer downloads public reference
pages into a local HTML cache, parses the mechanics of the official sections
(spells, magic items, bestiary, races, classes, backgrounds, feats, conditions)
and merges the result into the game's own `data/rpg/*.json` catalogs.

Existing game-catalog entries (hand-adapted D&D-inspired slice) are preserved
by id; imported entries are tagged `dndsu` so that re-running the importer is
idempotent (base entries = all entries without the `dndsu` tag).

Usage:
    python tools/dndsu_import.py --cache-dir <dir>            # fetch+write
    python tools/dndsu_import.py --cache-dir <dir> --check    # offline check
    python tools/dndsu_import.py --cache-dir <dir> --no-network --check

Runtime of the game never invokes this tool; catalogs are plain JSON.
"""

from __future__ import annotations

import argparse
import concurrent.futures
import hashlib
import html
import json
import os
import re
import sys
import time
import urllib.request
from pathlib import Path

BASE_URL = "https://dnd.su"
USER_AGENT = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) ITDS-Content-Import/1.0"
TAG = "dndsu"
HOMEBREW_TAG = "homebrew"
HOMEBREW_LISTING = "/homebrew/class/"
HOMEBREW_CLASS_PREFIX = "/homebrew/class/"
POLITE_DELAY_SECONDS = 1.0
FETCH_RETRIES = 3
FETCH_WORKERS = 16
FETCHED_AT = "2026-12-31"
IMPORT_STATS: dict = {}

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
    "feats",
    "progression",
]
MERGE_CATALOGS = [
    "races",
    "classes",
    "subclasses",
    "backgrounds",
    "spells",
    "items",
    "monsters",
    "conditions",
    "feats",
]

ABILITY_MAP = {
    "сила": "STR",
    "ловкость": "DEX",
    "телосложение": "CON",
    "интеллект": "INT",
    "мудрость": "WIS",
    "харизма": "CHA",
}
ABILITY_GENITIVE = {
    "силы": "STR",
    "ловкости": "DEX",
    "телосложения": "CON",
    "интеллекта": "INT",
    "мудрости": "WIS",
    "харизмы": "CHA",
}
SCHOOL_MAP = {
    "воплощение": "evocation",
    "ограждение": "abjuration",
    "прорицание": "divination",
    "очарование": "enchantment",
    "вызов": "conjuration",
    "созыв": "conjuration",
    "преобразование": "transmutation",
    "некромантия": "necromancy",
    "иллюзия": "illusion",
}
SIZE_MAP = {
    "крошечный": "tiny",
    "крошечная": "tiny",
    "крошечное": "tiny",
    "маленький": "small",
    "маленькая": "small",
    "маленькое": "small",
    "средний": "medium",
    "средняя": "medium",
    "среднее": "medium",
    "большой": "large",
    "большая": "large",
    "большое": "large",
    "огромный": "huge",
    "огромная": "huge",
    "огромное": "huge",
    "громадный": "gargantuan",
    "громадная": "gargantuan",
    "громадное": "gargantuan",
}
CREATURE_TYPE_MAP = {
    "гуманоид": "humanoid",
    "зверь": "beast",
    "небожитель": "celestial",
    "исчадие": "fiend",
    "дракон": "dragon",
    "элементаль": "elemental",
    "фея": "fey",
    "великан": "giant",
    "конструкт": "construct",
    "растение": "plant",
    "нежить": "undead",
    "слизь": "ooze",
    "чудовище": "monstrosity",
    "абоминация": "monstrosity",
    "рой крошечных зверей": "swarm of tiny beasts",
}
DAMAGE_TYPE_WORDS = [
    (r"дробящ", "bludgeoning"),
    (r"колющ", "piercing"),
    (r"рубящ", "slashing"),
    (r"огн[еёя]|огненн", "fire"),
    (r"холод", "cold"),
    (r"электричеств|молни", "lightning"),
    (r"звук", "thunder"),
    (r"яд", "poison"),
    (r"кислот", "acid"),
    (r"психическ", "psychic"),
    (r"излучени", "radiant"),
    (r"некротическ", "necrotic"),
    (r"силов", "force"),
]
CONDITION_PATTERNS = [
    (r"очарован(?:ы|а|о|н|ной|ным|ное|ные)", "condition_charmed"),
    (r"испуган(?:ы|а|о|н|ной|ным|ное|ные)", "condition_frightened"),
    (r"отравлен(?:ы|а|о|н|ной|ным|ное|ные)", "condition_poisoned"),
    (r"ослеплён|ослеплен", "condition_blinded"),
    (r"оглох", "condition_deafened"),
    (r"парализован", "condition_paralyzed"),
    (r"окаменел", "condition_petrified"),
    (r"опутан(?:ы|а|о|н|ной|ным|ное|ные)", "condition_restrained"),
    (r"оглушён|оглушен|ошеломлён|ошеломлен", "condition_stunned"),
    (r"сбит с ног|сбитого с ног|сбивает с ног|падает ничком|лежит ничком", "condition_prone"),
    (r"захвачен(?:ы|а|о|н|ной|ным|ное|ные)|схвачен(?:ы|а|о|н|ной|ным|ное|ные)", "condition_grappled"),
    (r"недееспособ", "condition_incapacitated"),
    (r"(?:станов\w*|стан\w*|дела\w*|сдела\w*|оста\w*|счита\w*)\s+[^.]{0,30}невидим", "condition_invisible"),
    (r"без сознания|теряет сознание", "condition_unconscious"),
    (r"истощени[ея]", "condition_exhaustion"),
    (r"замедлен(?:ы|а|о|н|ной|ным)", "condition_slowed"),
]
RARITY_ORDER = [
    (r"артефакт", "artifact"),
    (r"варьиру", "varies"),
    (r"не имеет редкости", "common"),
    (r"легендарн", "legendary"),
    (r"очень редк", "very_rare"),
    (r"редк", "rare"),
    (r"необыч", "uncommon"),
    (r"обычн", "common"),
]
WEAPON_BASE = {
    "дубинка": ("simple_melee", "1d4", "bludgeoning", ["light"], 0),
    "кинжал": ("simple_melee", "1d4", "piercing", ["finesse", "light", "thrown"], 20),
    "палица": ("simple_melee", "1d6", "bludgeoning", [], 0),
    "боевой посох": ("simple_melee", "1d6", "bludgeoning", ["versatile"], 0),
    "топор": ("simple_melee", "1d6", "slashing", ["light", "thrown"], 20),
    "метательное копьё": ("simple_melee", "1d6", "piercing", ["thrown"], 30),
    "метательное копье": ("simple_melee", "1d6", "piercing", ["thrown"], 30),
    "лёгкий молот": ("simple_melee", "1d4", "bludgeoning", ["light", "thrown"], 20),
    "легкий молот": ("simple_melee", "1d4", "bludgeoning", ["light", "thrown"], 20),
    "серп": ("simple_melee", "1d4", "slashing", ["light"], 0),
    "копьё": ("simple_melee", "1d6", "piercing", ["thrown", "versatile"], 20),
    "копье": ("simple_melee", "1d6", "piercing", ["thrown", "versatile"], 20),
    "арбалет": ("simple_ranged", "1d8", "piercing", ["ammunition", "two_handed"], 80),
    "дротик": ("simple_ranged", "1d4", "piercing", ["finesse", "thrown"], 20),
    "праща": ("simple_ranged", "1d4", "bludgeoning", ["ammunition"], 30),
    "боевой топор": ("martial_melee", "1d8", "slashing", ["versatile"], 0),
    "двуручный топор": ("martial_melee", "1d12", "slashing", ["heavy", "two_handed"], 0),
    "глефа": ("martial_melee", "1d10", "slashing", ["heavy", "reach", "two_handed"], 0),
    "двуручный меч": ("martial_melee", "2d6", "slashing", ["heavy", "two_handed"], 0),
    "алебарда": ("martial_melee", "1d10", "slashing", ["heavy", "reach", "two_handed"], 0),
    "ланцет": ("martial_melee", "1d10", "piercing", ["heavy", "reach", "two_handed"], 0),
    "длинный меч": ("martial_melee", "1d8", "slashing", ["versatile"], 0),
    "моринген": ("martial_melee", "1d8", "bludgeoning", ["versatile"], 0),
    "пика": ("martial_melee", "1d10", "piercing", ["heavy", "reach", "two_handed"], 0),
    "рапира": ("martial_melee", "1d8", "piercing", ["finesse"], 0),
    "короткий меч": ("martial_melee", "1d6", "piercing", ["finesse", "light"], 0),
    "трезубец": ("martial_melee", "1d6", "piercing", ["thrown", "versatile"], 20),
    "боевой молот": ("martial_melee", "1d8", "bludgeoning", ["versatile"], 0),
    "молот": ("martial_melee", "1d8", "bludgeoning", ["versatile"], 0),
    "кнуты": ("martial_melee", "1d4", "slashing", ["finesse", "reach"], 0),
    "кнут": ("martial_melee", "1d4", "slashing", ["finesse", "reach"], 0),
    "кинжал парии": ("simple_melee", "1d4", "piercing", ["finesse", "light", "thrown"], 20),
    "короткий лук": ("simple_ranged", "1d6", "piercing", ["ammunition", "two_handed"], 80),
    "тяжёлый арбалет": ("martial_ranged", "1d10", "piercing", ["ammunition", "heavy", "two_handed"], 100),
    "тяжелый арбалет": ("martial_ranged", "1d10", "piercing", ["ammunition", "heavy", "two_handed"], 100),
    "лёгкий арбалет": ("martial_ranged", "1d8", "piercing", ["ammunition", "two_handed"], 80),
    "легкий арбалет": ("martial_ranged", "1d8", "piercing", ["ammunition", "two_handed"], 80),
    "длинный лук": ("martial_ranged", "1d8", "piercing", ["ammunition", "heavy", "two_handed"], 150),
    "кулак": ("simple_melee", "1d4", "bludgeoning", [], 0),
}
ARMOR_BASE = {
    "стёганый": ("light", 11, None),
    "стеганый": ("light", 11, None),
    "кожаный": ("light", 11, None),
    "клёпаный кожаный": ("light", 12, None),
    "клепаный кожаный": ("light", 12, None),
    "шкурный": ("light", 12, None),
    "кольчужная рубаха": ("medium", 13, 2),
    "чешуйчатый": ("medium", 14, 2),
    "кираса": ("medium", 14, 2),
    "полулаты": ("medium", 15, 2),
    "кольчуга": ("heavy", 16, 0),
    "кольчужный доспех": ("heavy", 16, 0),
    "наборный": ("heavy", 17, 0),
    "латы": ("heavy", 18, 0),
}
CLASS_RU_TO_SLUG = {
    "варвар": "barbarian",
    "бард": "bard",
    "жрец": "cleric",
    "друид": "druid",
    "воин": "fighter",
    "монах": "monk",
    "паладин": "paladin",
    "следопыт": "ranger",
    "плут": "rogue",
    "чародей": "sorcerer",
    "колдун": "warlock",
    "волшебник": "wizard",
    "изобретатель": "artificer",
    "воин-эксперт": "warrior-sidekick",
    "эксперт": "expert-sidekick",
    "заклинатель": "spellcaster-sidekick",
}
CLASS_CASTING = {
    "barbarian": None,
    "bard": "CHA",
    "cleric": "WIS",
    "druid": "WIS",
    "fighter": None,
    "monk": None,
    "paladin": "CHA",
    "ranger": "WIS",
    "rogue": None,
    "sorcerer": "CHA",
    "warlock": "CHA",
    "wizard": "INT",
    "artificer": "INT",
    "warrior-sidekick": None,
    "expert-sidekick": None,
    "spellcaster-sidekick": "INT",
}
# Ручные уточнения для карточек, где эвристика текста даёт ложную боевую
# механику (проверено аудитом этапа 35: Wish/Animate Objects/Sleep/Color Spray/
# Tenser's Transformation).
SPELL_OVERRIDES = {
    "wish": {
        "damage_dice": None, "damage_type": None, "healing_dice": None,
        "saving_throw": None, "requires_attack_roll": False, "condition_ids": [],
        "area_radius_ft": 0, "effects": [], "tags_extra": ["utility"],
    },
    "animate_objects": {
        "damage_dice": None, "damage_type": None, "healing_dice": None,
        "saving_throw": None, "requires_attack_roll": False, "condition_ids": [],
        "area_radius_ft": 0, "effects": [], "tags_extra": ["utility"],
    },
    "sleep": {
        "damage_dice": None, "damage_type": None, "healing_dice": None,
        "saving_throw": None, "requires_attack_roll": False,
        "condition_ids": ["condition_unconscious"], "area_radius_ft": 0,
        "effects": [],
    },
    "color_spray": {
        "damage_dice": None, "damage_type": None, "healing_dice": None,
        "saving_throw": None, "requires_attack_roll": False,
        "condition_ids": ["condition_blinded"], "area_radius_ft": 15,
        "effects": [],
    },
    "fire_shield": {
        "damage_dice": None, "damage_type": None, "healing_dice": None,
        "saving_throw": None, "requires_attack_roll": False, "condition_ids": [],
        "area_radius_ft": 0, "effects": [], "tags_extra": ["utility"],
    },
    "prismatic_spray": {
        "damage_dice": None, "damage_type": None, "healing_dice": None,
        "saving_throw": None, "requires_attack_roll": False, "condition_ids": [],
        "area_radius_ft": 0, "effects": [], "tags_extra": ["utility"],
    },
    "tenser_s_transformation": {
        "damage_dice": None, "damage_type": None, "healing_dice": None,
        "saving_throw": None, "requires_attack_roll": False, "condition_ids": [],
        "area_radius_ft": 0, "effects": [], "tags_extra": ["utility"],
    },
    "tensers_transformation": {
        "damage_dice": None, "damage_type": None, "healing_dice": None,
        "saving_throw": None, "requires_attack_roll": False, "condition_ids": [],
        "area_radius_ft": 0, "effects": [], "tags_extra": ["utility"],
    },
}
# caster spell slot model: full, half, half_up, pact, pact_delayed, none
CLASS_SLOT_MODEL = {
    "bard": "full",
    "cleric": "full",
    "druid": "full",
    "sorcerer": "full",
    "wizard": "full",
    "paladin": "half",
    "ranger": "half",
    "artificer": "half_up",
    "warlock": "pact",
    "spellcaster-sidekick": "full",
    # Homebrew (этап 39): списки заклинаний среза — только уровни 0–1, поэтому
    # ячейки выше 1 уровня без upcast-механики были бы недоступны. Адаптация:
    # шаман — полукастер (ячейки 1 уровня со 2 уровня, как в источнике),
    # звездочёт — полный кастер (в источнике 1 ячейка на 1 уровне — в срезе 2),
    # магус — полукастер (совпадает с таблицей источника).
    "shaman": "half",
    "stargazer": "full",
    "magus": "half",
}
# Играбельные хоумбрю-классы (этапы 39–40): сигнатурные способности из
# data/rpg/class_abilities.json и (для кастеров) адаптированные списки заклинаний
# уровня 0–1 из data/rpg/spells.json. С этапа 40 играбельны все 15 хоумбрю-классов.
HOMEBREW_PLAYABLE = {
    "class_alchemist": {
        "ability_ids": [
            "ability_alchemist_acid_bomb",
            "ability_alchemist_healing_salve",
        ],
    },
    "class_blood_hunter": {
        "ability_ids": [
            "ability_blood_hunter_crimson_rite",
            "ability_blood_hunter_blood_curse",
        ],
    },
    "class_shaman": {
        "ability_ids": [
            "ability_shaman_healing_totem",
            "ability_shaman_spirit_ward",
        ],
        "spellcasting_ability": "WIS",
        "spell_ids": [
            "spell_cure_wounds",
            "spell_entangle",
            "spell_frostbite",
            "spell_ray_of_frost",
            "spell_sacred_flame",
            "spell_thunderwave",
        ],
    },
    "class_warlord": {
        "ability_ids": [
            "ability_warlord_command_strike",
            "ability_warlord_tactical_stance",
        ],
    },
    "class_stargazer": {
        "ability_ids": [
            "ability_stargazer_fate_seal",
            "ability_stargazer_astral_ward",
        ],
        "spellcasting_ability": "WIS",
        "spell_ids": [
            "spell_frostbite",
            "spell_guiding_bolt",
            "spell_magic_missile",
            "spell_ray_of_frost",
            "spell_sacred_flame",
            "spell_shield",
        ],
    },
    "class_magus": {
        "ability_ids": [
            "ability_magus_arcane_strike",
            "ability_magus_runic_ward",
        ],
        "spellcasting_ability": "INT",
        "spell_ids": [
            "spell_frostbite",
            "spell_magic_missile",
            "spell_ray_of_frost",
            "spell_shield",
            "spell_shocking_grasp",
            "spell_thunderwave",
        ],
    },
    "class_mystic": {
        "ability_ids": [
            "ability_mystic_psychic_blade",
            "ability_mystic_mind_barrier",
        ],
    },
    "class_jaeger": {
        "ability_ids": [
            "ability_jaeger_aimed_shot",
            "ability_jaeger_beast_companion",
        ],
    },
    "class_runekeeper": {
        "ability_ids": [
            "ability_runekeeper_rune_of_flame",
            "ability_runekeeper_rune_of_warding",
        ],
    },
    "class_savant": {
        "ability_ids": [
            "ability_savant_analytic_strike",
            "ability_savant_predictive_ward",
        ],
    },
    "class_alternate_barbarian": {
        "ability_ids": [
            "ability_alt_barbarian_rage",
            "ability_alt_barbarian_frenzied_blow",
        ],
    },
    "class_alternate_fighter": {
        "ability_ids": [
            "ability_alt_fighter_second_wind",
            "ability_alt_fighter_power_strike",
        ],
    },
    "class_alternate_monk": {
        "ability_ids": [
            "ability_alt_monk_flurry",
            "ability_alt_monk_breath_ward",
        ],
    },
    "class_alternate_rogue": {
        "ability_ids": [
            "ability_alt_rogue_sneak_strike",
            "ability_alt_rogue_evasion",
        ],
    },
    "class_the_lingering_soul": {
        "ability_ids": [
            "ability_lingering_soul_phantom_call",
            "ability_lingering_soul_spectral_form",
        ],
    },
}
# Резервные кости хитов хоумбрю-классов (если карточка не распарсилась).
HOMEBREW_HIT_DIE = {
    "alchemist": 6,
    "blood-hunter": 10,
    "shaman": 8,
    "stargazer": 8,
    "warlord": 8,
    "jaeger": 8,
    "the-lingering-soul": 6,
    "mystic": 8,
    "magus": 10,
    "alternate-fighter": 10,
    "alternate-monk": 10,
    "savant": 8,
    "runekeeper": 8,
    "alternate-barbarian": 12,
    "alternate-rogue": 8,
}
# Явные пометки адаптации для отдельных хоумбрю-классов (метаданные среза).
HOMEBREW_CLASS_ADAPTATIONS = {
    "class_stargazer": (
        "Владение оружием в источнике: простое оружие и скимитары; в схеме среза "
        "скимитары отражены категорией weapons_martial (пулы генератора используют "
        "простое оружие), см. docs/HOMEBREW_CLASSES.md."
    ),
    "class_warlord": (
        "В источнике перечислены конкретные воинские оружия (длинные луки, длинные "
        "и короткие мечи, рапиры, ручные арбалеты, скимитары); в схеме среза они "
        "отражены категорией weapons_martial."
    ),
    "class_mystic": (
        "Псионика мистика (дисциплины и очки psi) в источнике не является "
        "заклинаниями и не имеет списка заклинаний: класс не кастер; "
        "сигнатурные способности адаптированы в class_abilities."
    ),
    "class_jaeger": (
        "Егерь в источнике не является кастером (концентрация и мистический "
        "охотник — классовые черты без списка заклинаний): класс не кастер; "
        "сигнатурные способности адаптированы в class_abilities."
    ),
    "class_runekeeper": (
        "Руны хранителя в источнике не являются заклинаниями и не имеют "
        "списка заклинаний: класс не кастер; сигнатурные способности "
        "адаптированы в class_abilities."
    ),
    "class_savant": (
        "Исследования саванта в источнике не являются заклинаниями и не имеют "
        "списка заклинаний: класс не кастер; сигнатурные способности "
        "адаптированы в class_abilities."
    ),
    "class_the_lingering_soul": (
        "В источнике один спасбросок (Телосложение) и нет владений доспехами и "
        "оружием; для homebrew-классов схема допускает 1–2 спасброска и пустые "
        "proficiencies. «Зов фантома» адаптирован как способность с ценой 3 HP "
        "(не ниже 1 HP) и уроном база атаки + 2d6, «Призрачная форма» — состояние "
        "«Под защитой» (+2 защиты, 10 раундов); призрачная форма как отдельное "
        "состояние/полёт и реликвии не моделируются."
    ),
    "class_alternate_barbarian": (
        "Черта «Защита без доспехов» в срезе отдельно не моделируется; «Ярость» "
        "адаптирована как дополнительная атака бонусным действием (2 применения "
        "до отдыха), «Яростный замах» — база обычной атаки + 2d8. Безрассудная "
        "атака, сопротивления урону и фичи 2+ уровня не моделируются."
    ),
    "class_alternate_fighter": (
        "В источнике «Второе дыхание (1)» — 1 применение на 1 уровне; в срезе "
        "способность ability_alt_fighter_second_wind даёт 2 применения до отдыха "
        "по единому стандарту homebrew-среза. «Силовой удар» — база обычной "
        "атаки + 2d6; боевые стили и приёмы 2+ уровня не моделируются."
    ),
    "class_alternate_monk": (
        "«Защита без доспехов» адаптирована пассивным бонусом защиты +2 "
        "(ability_alt_monk_breath_ward); «Серия ударов» — дополнительная атака "
        "бонусным действием (2 применения). Очки Ци, боевые искусства 2+ уровня "
        "и безоружные кубики не моделируются."
    ),
    "class_alternate_rogue": (
        "«Коварная атака» адаптирована как активная способность «база обычной "
        "атаки + 2d6» без условия преимущества/скрытности; «Ускользание» — "
        "состояние «Под защитой» (+2 защиты, 10 раундов) бонусным действием. "
        "Компетентность, воровской жаргон и реактивное уклонение не моделируются."
    ),
}
HOMEBREW_SAVE_FALLBACK = {
    "alchemist": ["DEX", "INT"],
    "blood-hunter": ["DEX", "INT"],
    "shaman": ["WIS", "CHA"],
    "stargazer": ["WIS", "CHA"],
    "warlord": ["WIS", "CHA"],
    "jaeger": ["DEX", "INT"],
    "the-lingering-soul": ["CON"],
    "mystic": ["INT", "WIS"],
    "magus": ["CON", "INT"],
    "alternate-fighter": ["STR", "CON"],
    "alternate-monk": ["STR", "DEX"],
    "savant": ["INT", "WIS"],
    "runekeeper": ["INT", "WIS"],
    "alternate-barbarian": ["STR", "CON"],
    "alternate-rogue": ["DEX", "INT"],
}
LANGUAGE_MAP = {
    "общ": "common",
    "дварф": "dwarvish",
    "эльф": "elvish",
    "великан": "giant",
    "гном": "gnomish",
    "гоблин": "goblin",
    "ороч": "orc",
    "дракон": "draconic",
    "небесн": "celestial",
    "инфернал": "infernal",
    "бездн": "abyssal",
    "сильван": "sylvan",
    "подземн": "undercommon",
    "акван": "aquan",
    "ауран": "auran",
    "игни": "ignan",
    "терран": "terran",
    "глубин": "deep speech",
}


def cache_key(path: str) -> str:
    return hashlib.sha256(path.encode("utf-8")).hexdigest()[:24] + ".html"


def fetch_url(url: str) -> bytes | None:
    for attempt in range(FETCH_RETRIES):
        try:
            req = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
            with urllib.request.urlopen(req, timeout=30) as response:
                return response.read()
        except Exception:
            if attempt == FETCH_RETRIES - 1:
                return None
            time.sleep(1.5 * (attempt + 1))
    return None


class Cache:
    def __init__(self, directory: Path, allow_network: bool):
        self.directory = directory
        self.allow_network = allow_network
        self.directory.mkdir(parents=True, exist_ok=True)
        self.errors: list[str] = []
        self._last_network_at = 0.0

    def _wait_polite(self) -> None:
        """Пауза между одиночными сетевыми запросами (вежливый обход)."""
        elapsed = time.monotonic() - self._last_network_at
        if self._last_network_at > 0.0 and elapsed < POLITE_DELAY_SECONDS:
            time.sleep(POLITE_DELAY_SECONDS - elapsed)

    def get(self, path: str) -> str:
        file_path = self.directory / cache_key(path)
        if file_path.is_file():
            return file_path.read_bytes().decode("utf-8", errors="replace")
        if not self.allow_network:
            self.errors.append(f"cache miss: {path}")
            return ""
        self._wait_polite()
        data = fetch_url(BASE_URL + path)
        self._last_network_at = time.monotonic()
        if data is None:
            self.errors.append(f"fetch failed: {path}")
            return ""
        tmp = file_path.with_suffix(".tmp")
        tmp.write_bytes(data)
        os.replace(tmp, file_path)
        return data.decode("utf-8", errors="replace")

    def get_many(self, paths: list[str]) -> None:
        missing = [
            p for p in paths
            if not (self.directory / cache_key(p)).is_file()
        ]
        if not missing or not self.allow_network:
            for p in paths:
                if not (self.directory / cache_key(p)).is_file():
                    self.errors.append(f"cache miss: {p}")
            return
        def work(p: str):
            data = fetch_url(BASE_URL + p)
            if data is None:
                return p, False
            fp = self.directory / cache_key(p)
            tmp = fp.with_suffix(".tmp")
            tmp.write_bytes(data)
            os.replace(tmp, fp)
            return p, True
        with concurrent.futures.ThreadPoolExecutor(max_workers=FETCH_WORKERS) as ex:
            for p, ok in ex.map(work, missing):
                if not ok:
                    self.errors.append(f"fetch failed: {p}")

    def get_many_polite(self, paths: list[str]) -> None:
        """Последовательная загрузка с паузой >= 1 с между сетевыми запросами
        (для раздела /homebrew/class/: 15 страниц + список)."""
        for p in paths:
            fp = self.directory / cache_key(p)
            if fp.is_file():
                continue
            if not self.allow_network:
                self.errors.append(f"cache miss: {p}")
                continue
            self._wait_polite()
            data = fetch_url(BASE_URL + p)
            self._last_network_at = time.monotonic()
            if data is None:
                self.errors.append(f"fetch failed: {p}")
                continue
            tmp = fp.with_suffix(".tmp")
            tmp.write_bytes(data)
            os.replace(tmp, fp)


def discover_paths(cache: Cache) -> list[str]:
    sitemap = cache.get("/sitemap.xml")
    locs = re.findall(r"<loc>([^<]+)</loc>", sitemap)
    paths: list[str] = []
    for loc in locs:
        p = loc[len(BASE_URL):] if loc.startswith(BASE_URL) else loc
        if p.startswith(("/homebrew/", "/multiverse/", "/articles/", "/@")):
            continue
        if p.startswith(("/spells/", "/items/", "/bestiary/", "/race/", "/class/")):
            if p.rstrip("/") not in ("/spells", "/items", "/bestiary", "/race", "/class"):
                paths.append(p)
    for section in ("backgrounds", "feats"):
        listing = cache.get(f"/{section}/")
        for match in re.findall(r"href=['\"](/%s/[^'\"#]+)['\"]" % section, listing):
            if match.rstrip("/") != "/" + section and "/homebrew/" not in match:
                paths.append(match)
    paths.append("/articles/mechanics/27-conditions/")
    return sorted(set(paths))


def discover_homebrew_class_paths(cache: Cache) -> list[str]:
    """Список страниц раздела «Классы Homebrew» (/homebrew/class/...).

    Основной источник — страница-список /homebrew/class/ (15 классов);
    sitemap.xml — резерв, если список недоступен (в sitemap часть адресов
    записана с подчёркиваниями, нормализуем к дефисам страницы-списка).
    """
    listing = cache.get(HOMEBREW_LISTING)
    paths: list[str] = []
    if listing:
        for href in re.findall(r"href=['\"](/homebrew/class/[^'\"#?]+)['\"]", listing):
            path = href.strip()
            if not path.endswith("/"):
                path += "/"
            if path == HOMEBREW_LISTING:
                continue
            paths.append(path)
    if not paths:
        sitemap = cache.get("/sitemap.xml")
        for loc in re.findall(r"<loc>([^<]+)</loc>", sitemap):
            if "/homebrew/class/" not in loc:
                continue
            p = loc[len(BASE_URL):] if loc.startswith(BASE_URL) else loc
            slug = p.strip("/").split("/")[-1].replace("_", "-")
            candidate = f"{HOMEBREW_CLASS_PREFIX}{slug}/"
            if candidate != HOMEBREW_LISTING:
                paths.append(candidate)
        if paths:
            # Резервный sitemap сработал: ошибка отсутствия страницы-списка не
            # должна быть фатальной (build проверяет cache.errors).
            listing_errors = {
                f"cache miss: {HOMEBREW_LISTING}",
                f"fetch failed: {HOMEBREW_LISTING}",
            }
            cache.errors = [error for error in cache.errors if error not in listing_errors]
    return sorted(set(paths))


# ----------------------------- HTML helpers -----------------------------

def strip_tags(fragment: str) -> str:
    text = re.sub(r"<script[\s\S]*?</script>", " ", fragment, flags=re.I)
    text = re.sub(r"<style[\s\S]*?</style>", " ", text, flags=re.I)
    text = re.sub(r"<br\s*/?>", "\n", text, flags=re.I)
    text = re.sub(r"</(p|li|tr|h[1-6]|div|td|th)>", "\n", text, flags=re.I)
    text = re.sub(r"<li[^>]*>", "\n", text, flags=re.I)
    text = re.sub(r"<[^>]+>", " ", text)
    text = html.unescape(text)
    text = text.replace("\u2009", " ").replace("\u00a0", " ").replace("\u202f", " ")
    text = re.sub(r"[ \t\r\f\v]+", " ", text)
    text = re.sub(r"\n\s*\n+", "\n", text)
    return text.strip()


def one_line(text: str) -> str:
    return re.sub(r"\s+", " ", text).strip()


def clip(text: str, limit: int) -> str:
    text = one_line(text)
    if len(text) <= limit:
        return text
    cut = text[: limit - 1].rstrip()
    return cut + "…"


def card_parts(page: str) -> tuple[str, str, str]:
    """Returns (title span, card body html, full card html) of the first card."""
    start_match = re.search(r"<div class=['\"]paper-1 card[^>]*>", page)
    if not start_match:
        # Some pages wrap the cards in articles without the paper-1 class.
        start_match = re.search(r"<div class=['\"][^'\"]*card[^'\"]*card__category-[^>]*>", page)
    if not start_match:
        return "", "", ""
    start = start_match.start()
    end = page.find("</section>", start)
    if end < 0:
        end = len(page)
    card = page[start:end]
    title_match = re.search(r'data-copy="([^"]+)"', card) or re.search(r"data-copy='([^']+)'", card)
    title = html.unescape(title_match.group(1)) if title_match else ""
    body_match = re.search(
        r"<div class=[\"']card__body new-article[\"'][^>]*>(.*?)</div>\s*<div class=[\"']card__footer[\"']",
        card,
        flags=re.S,
    )
    body = body_match.group(1) if body_match else card
    return title, body, card


def split_title(title: str) -> tuple[str, str]:
    """'Адское возмездие [Hellish rebuke]' -> ('Адское возмездие', 'Hellish rebuke')."""
    title = one_line(title)
    match = re.match(r"^(.*?)\s*\[([^\]]+)\]\s*$", title)
    if match:
        return match.group(1).strip(), match.group(2).strip()
    return title, ""


def slugify(name: str) -> str:
    text = name.strip().lower()
    text = text.replace("’", "'").replace("`", "'")
    text = re.sub(r"[^a-z0-9]+", "_", text)
    return text.strip("_")


def id_from_english(name_en: str, fallback: str, prefix: str) -> str:
    slug = slugify(name_en) if name_en else ""
    if not slug:
        slug = slugify(fallback)
    if not slug:
        slug = "entry"
    return f"{prefix}{slug}"


def parse_russian_dice(raw: str) -> str | None:
    """Normalize a dice formula ('2к10', '1d6+2', '3к8 - 1') to loader syntax.

    Compound formulas such as '2к8 + 1к6' are reduced to one dominant dice term
    (the loader schema supports a single NdM±K expression); the full formula
    remains available in the spell description.  A '+'/'-' modifier never
    swallows the next dice term.
    """
    term_re = re.compile(r"([+-]?)\s*(\d+)\s*[кkдd]\s*(\d+)", flags=re.I)
    terms = list(term_re.finditer(raw))
    if not terms:
        return None
    parsed: list[tuple[int, int, int, int, int]] = []  # (start, end, sign, count, sides)
    for match in terms:
        sign = -1 if match.group(1) == "-" else 1
        count = int(match.group(2))
        sides = int(match.group(3))
        if sides not in (4, 6, 8, 10, 12, 20) or count < 1 or count > 20:
            continue
        parsed.append((match.start(), match.end(), sign, count, sides))
    if not parsed:
        return None
    if len(set(item[4] for item in parsed)) == 1:
        # одинаковые грани — суммируем количество кубиков
        sides = parsed[0][4]
        count = sum(item[3] for item in parsed)
        if count > 20:
            return None
    else:
        # разные грани — берём терм с наибольшим средним уроном
        best = max(parsed, key=lambda item: item[3] * (item[4] + 1) / 2.0)
        _, _, _, count, sides = best
    last_end = max(item[1] for item in parsed)
    tail = raw[last_end:]
    mod = 0
    mod_match = re.match(r"\s*([+-])\s*(\d+)(?!\s*[кkдd])", tail, flags=re.I)
    if mod_match:
        mod = int(mod_match.group(2)) * (1 if mod_match.group(1) == "+" else -1)
    if abs(mod) > 99:
        return None
    result = f"{count}d{sides}"
    if mod > 0:
        result += f"+{mod}"
    elif mod < 0:
        result += f"{mod}"
    return result


def find_dice(text: str) -> list[tuple[int, int, str]]:
    results = []
    # Захватываем кубик вместе с возможным продолжением составной формулы,
    # чтобы parse_russian_dice видел "2к8 + 1к6" целиком.
    pattern = r"\d+\s*[кkдd]\s*\d+(?:\s*[+-]\s*\d+\s*[кkдd]\s*\d+|\s*[+-]\s*\d+(?!\s*[кkдd]))*"
    for match in re.finditer(pattern, text, flags=re.I):
        normalized = parse_russian_dice(match.group(0))
        if normalized:
            results.append((match.start(), match.end(), normalized))
    return results


def detect_damage_type(text: str, anchor: int) -> str | None:
    best: tuple[int, str] | None = None
    for pattern, damage_type in DAMAGE_TYPE_WORDS:
        for match in re.finditer(pattern, text, flags=re.I):
            distance = abs(match.start() - anchor)
            if best is None or distance < best[0]:
                best = (distance, damage_type)
    return best[1] if best else None


def parse_int_number(text: str) -> int | None:
    cleaned = text.replace("\u2009", "").replace("\u00a0", "").replace("\u202f", "")
    match = re.search(r"\d[\d\s]*", cleaned)
    if not match:
        return None
    digits = re.sub(r"\s+", "", match.group(0))
    try:
        return int(digits)
    except ValueError:
        return None


# ----------------------------- catalog loading -----------------------------

def load_json(path: Path) -> dict:
    return json.loads(path.read_text(encoding="utf-8"))


def base_entries(catalog_file: Path, catalog_name: str) -> list[dict]:
    if not catalog_file.is_file():
        return []
    root = load_json(catalog_file)
    entries = root.get("entries", [])
    return [e for e in entries if TAG not in (e.get("tags") or [])]


def existing_ids(entries: list[dict]) -> set[str]:
    return {str(e.get("id")) for e in entries if e.get("id")}


def add_tag(entry: dict, tag: str) -> None:
    tags = list(entry.get("tags") or [])
    if tag not in tags:
        tags.append(tag)
    entry["tags"] = tags


def base_skill_map(output_dir: Path) -> tuple[dict[str, str], dict[str, str]]:
    """Russian skill name (lower) -> skill id, plus tooltip key -> skill id."""
    ru: dict[str, str] = {}
    tips: dict[str, str] = {}
    root = load_json(output_dir / "skills.json")
    for entry in root.get("entries", []):
        skill_id = str(entry["id"])
        ru[one_line(str(entry.get("name", ""))).lower()] = skill_id
    # dnd.su tooltip keys (English) map onto the 18 canonical skills.
    tip_map = {
        "acrobatics": "skill_acrobatics",
        "animal_handling": "skill_animal_handling",
        "arcana": "skill_arcana",
        "athletics": "skill_athletics",
        "deception": "skill_deception",
        "history": "skill_history",
        "insight": "skill_insight",
        "intimidation": "skill_intimidation",
        "investigation": "skill_investigation",
        "medicine": "skill_medicine",
        "nature": "skill_nature",
        "perception": "skill_perception",
        "performance": "skill_performance",
        "persuasion": "skill_persuasion",
        "religion": "skill_religion",
        "sleight_of_hand": "skill_sleight_of_hand",
        "stealth": "skill_stealth",
        "survival": "skill_survival",
    }
    for key, value in tip_map.items():
        tips["skill." + key] = value
    # dnd.su uses alternative Russian skill names compared to the adapted base
    # catalogs; register them as aliases so classes/backgrounds/races parse.
    aliases = {
        "внимательность": "skill_perception",
        "восприятие": "skill_perception",
        "уход за животными": "skill_animal_handling",
        "обращение с животными": "skill_animal_handling",
        "убеждение": "skill_persuasion",
        "магия": "skill_arcana",
        "скрытность": "skill_stealth",
        "выживание": "skill_survival",
        "атлетика": "skill_athletics",
        "акробатика": "skill_acrobatics",
        "ловкость рук": "skill_sleight_of_hand",
        "история": "skill_history",
        "расследование": "skill_investigation",
        "природа": "skill_nature",
        "религия": "skill_religion",
        "проницательность": "skill_insight",
        "медицина": "skill_medicine",
        "обман": "skill_deception",
        "запугивание": "skill_intimidation",
        "выступление": "skill_performance",
    }
    for name, skill_id in aliases.items():
        ru.setdefault(name, skill_id)
    return ru, tips


# ----------------------------- classes -----------------------------

def parse_classes(cache: Cache, paths: list[str], base: list[dict]) -> tuple[list[dict], dict[str, str], dict[str, str]]:
    """Parse dnd.su class pages. Returns (entries, ru_name->class_id, slug->class_id)."""
    class_paths = sorted(p for p in paths if p.startswith("/class/"))
    entries: list[dict] = []
    ru_to_id: dict[str, str] = {}
    slug_to_id: dict[str, str] = {}
    base_by_id = {e["id"]: e for e in base}
    for path in class_paths:
        slug = path.strip("/").split("/")[-1]
        url_slug = re.sub(r"^\d+-", "", slug).replace("_", "-")
        page = cache.get(path)
        if not page:
            continue
        title_match = re.search(r"<title>([^<]+)</title>", page)
        title_text = html.unescape(title_match.group(1)) if title_match else ""
        ru_name = title_text.split("—")[0].split("/")[0].strip()
        class_id = f"class_{url_slug.replace('-', '_')}"
        ru_to_id[ru_name.lower()] = class_id
        # common Russian variants
        ru_to_id[url_slug.replace("_", " ").lower()] = class_id
        slug_to_id[url_slug] = class_id
        if class_id in base_by_id:
            # preserve adapted base class; still register Russian name
            continue
        # main article region: after the page title, before comments
        clean_page = re.sub(r"<script[\s\S]*?</script>", " ", page, flags=re.I)
        clean_page = re.sub(r"<style[\s\S]*?</style>", " ", clean_page, flags=re.I)
        h1_match = re.search(
            r"<h1 class=['\"]center-page_title['\"][^>]*>\s*<a[^>]*>([\s\S]*?)</a>",
            clean_page,
        )
        if h1_match:
            h1_name = one_line(strip_tags(h1_match.group(1)))
            if h1_name:
                ru_name = h1_name
                ru_to_id[ru_name.lower()] = class_id
            start = h1_match.start()
        else:
            start = 0
        end = clean_page.find("comments-block", start)
        if end < 0:
            end = clean_page.find("</main>", start)
        if end < 0:
            end = len(clean_page)
        flat = one_line(strip_tags(clean_page[start:end]))
        hit_die_match = re.search(r"Кость\s+[Хх]итов\s*:?\s*1\s*[кk]\s*(\d+)", flat, flags=re.I)
        hit_die = None
        if hit_die_match:
            sides = int(hit_die_match.group(1))
            if sides in (6, 8, 10, 12):
                hit_die = f"1d{sides}"
        if hit_die is None:
            fallback_dice = {
                "barbarian": 12, "fighter": 10, "paladin": 10, "ranger": 10,
                "bard": 8, "cleric": 8, "druid": 8, "monk": 8, "rogue": 8,
                "warlock": 8, "artificer": 8,
                "sorcerer": 6, "wizard": 6,
                "expert-sidekick": 8, "spellcaster-sidekick": 8, "warrior-sidekick": 8,
            }
            sides = fallback_dice.get(url_slug)
            if sides is None:
                continue
            hit_die = f"1d{sides}"
        saves_match = re.search(r"Спасброски\s*:\s*([А-Яа-яЁё ,]+?)(?:\s+Навыки|\s+СНАРЯЖЕНИЕ|\s+[А-ЯЁ]{2,})", flat)
        saves: list[str] = []
        if saves_match:
            for part in re.split(r"[,и]\s*", saves_match.group(1)):
                key = part.strip().lower()
                if key in ABILITY_MAP:
                    saves.append(ABILITY_MAP[key])
        saves = list(dict.fromkeys(saves))[:2]
        if len(saves) < 2:
            # deterministic fallback: known official saves by class
            fallback_saves = {
                "barbarian": ["STR", "CON"], "bard": ["DEX", "CHA"], "cleric": ["WIS", "CHA"],
                "druid": ["INT", "WIS"], "fighter": ["STR", "CON"], "monk": ["STR", "DEX"],
                "paladin": ["WIS", "CHA"], "ranger": ["STR", "DEX"], "rogue": ["DEX", "INT"],
                "sorcerer": ["CON", "CHA"], "warlock": ["WIS", "CHA"], "wizard": ["INT", "WIS"],
                "artificer": ["CON", "INT"], "warrior-sidekick": ["STR", "CON"],
                "expert-sidekick": ["DEX", "CHA"], "spellcaster-sidekick": ["INT", "WIS"],
            }
            saves = fallback_saves.get(url_slug, ["STR", "CON"])
        # skills
        skills_section_match = re.search(r"Навыки\s*:\s*(.*?)(?:СНАРЯЖЕНИЕ|Снаряжение|$)", flat)
        skills_text = skills_section_match.group(1) if skills_section_match else ""
        choose = 2
        choose_match = re.search(r"Выберите\s+(один|одну|два|две|три|четыре|\d+)", skills_text, flags=re.I)
        if choose_match:
            word = choose_match.group(1).lower()
            choose = {"один": 1, "одну": 1, "два": 2, "две": 2, "три": 3, "четыре": 4}.get(word, 2)
            if word.isdigit():
                choose = max(1, min(6, int(word)))
        # options resolved with skill map later via callback; store raw text in temp field
        desc_region = flat
        desc_marker = clean_page.find('class="desc card__article-body"', start, end)
        if desc_marker >= 0:
            tag_end = clean_page.find(">", desc_marker)
            if tag_end >= 0:
                desc_region = one_line(strip_tags(clean_page[tag_end + 1:end])) or flat
        entry = {
            "id": class_id,
            "name": ru_name or url_slug.replace("_", " ").title(),
            "description": clip(desc_region, 1200),
            "hit_die": hit_die,
            "saving_throws": saves,
            "_skills_text": skills_text,
            "_choose": choose,
            "proficiencies": parse_proficiencies(flat),
            "spell_ids": [],
            "ability_ids": [],
            "tags": [TAG],
        }
        casting = CLASS_CASTING.get(url_slug)
        if casting:
            entry["spellcasting_ability"] = casting
        entries.append(entry)
    return entries, ru_to_id, slug_to_id


def parse_proficiencies(flat: str) -> list[str]:
    prof: list[str] = []
    armor_match = re.search(r"Доспехи\s*:\s*(.*?)(?:Оружие\s*:|$)", flat)
    armor_text = (armor_match.group(1) if armor_match else "").lower()
    if "все доспех" in armor_text:
        prof.extend(["armor_light", "armor_medium", "armor_heavy"])
    else:
        if "лёгк" in armor_text or "легк" in armor_text:
            prof.append("armor_light")
        if "средн" in armor_text:
            prof.append("armor_medium")
        if "тяж" in armor_text:
            prof.append("armor_heavy")
    if "щит" in armor_text:
        prof.append("shield")
    weapon_match = re.search(r"Оружие\s*:\s*(.*?)(?:Инструменты\s*:|$)", flat)
    weapon_text = (weapon_match.group(1) if weapon_match else "").lower()
    if "прост" in weapon_text:
        prof.append("weapons_simple")
    if "воинск" in weapon_text or "маршальск" in weapon_text:
        prof.append("weapons_martial")
    if not prof:
        prof.append("weapons_simple")
    return list(dict.fromkeys(prof))


def resolve_skill_options(entries: list[dict], ru_skills: dict[str, str]) -> None:
    all_ids = sorted(set(ru_skills.values()))
    for entry in entries:
        text = str(entry.pop("_skills_text", ""))
        choose = int(entry.pop("_choose", 2))
        options: list[str] = []
        lower = text.lower()
        for ru_name, skill_id in ru_skills.items():
            if ru_name and ru_name in lower:
                options.append(skill_id)
        options = list(dict.fromkeys(options))
        if not options:
            options = all_ids
        if choose > len(options):
            choose = len(options)
        entry["skill_choices"] = {"choose": choose, "options": options}
        if "spellcasting_ability" in entry and "spell_ids" not in entry:
            entry["spell_ids"] = []


# ----------------------------- spells -----------------------------

def parse_spells(cache: Cache, paths: list[str], base: list[dict], class_ru: dict[str, str], class_slug: dict[str, str]):
    spell_paths = sorted(p for p in paths if p.startswith("/spells/"))
    base_by_id = {e["id"]: e for e in base}
    final_entries: list[dict] = []
    used_ids: set[str] = set(base_by_id.keys())
    class_spell_ids: dict[str, list[str]] = {}
    stats = {"pages": len(spell_paths), "base_collision": 0, "parse_failed": 0, "empty_title": 0, "imported": 0}
    for path in spell_paths:
        page = cache.get(path)
        if not page:
            stats["parse_failed"] += 1
            continue
        title, body, _card = card_parts(page)
        name_ru, name_en = split_title(title)
        if not name_ru:
            stats["empty_title"] += 1
            continue
        base_id = id_from_english(name_en, name_ru, "spell_")
        spell_id = base_id
        suffix = 2
        while spell_id in used_ids and spell_id not in base_by_id:
            spell_id = f"{base_id}_{suffix}"
            suffix += 1
        # class mapping uses Russian "Классы:" field
        classes_field_match = re.search(
            r"<strong>Классы:</strong>\s*([\s\S]*?)</li>", body
        )
        classes_text = strip_tags(classes_field_match.group(1)) if classes_field_match else ""
        spell_class_ids: list[str] = []
        for raw_name in re.split(r"[,;]", classes_text):
            key = one_line(raw_name).strip().lower()
            if not key:
                continue
            cid = class_ru.get(key) or class_slug.get(key)
            if cid:
                spell_class_ids.append(cid)
        if spell_id in base_by_id:
            used_ids.add(spell_id)
            stats["base_collision"] += 1
            for cid in spell_class_ids:
                class_spell_ids.setdefault(cid, []).append(spell_id)
            continue
        entry = parse_spell_body(spell_id, name_ru, body)
        if entry is None:
            stats["parse_failed"] += 1
            continue
        apply_spell_override(entry, slugify(name_en) if name_en else "")
        add_tag(entry, TAG)
        final_entries.append(entry)
        stats["imported"] += 1
        used_ids.add(spell_id)
        for cid in spell_class_ids:
            class_spell_ids.setdefault(cid, []).append(spell_id)
    IMPORT_STATS["spells"] = stats
    return final_entries, class_spell_ids


def apply_spell_override(entry: dict, slug: str) -> None:
    override = SPELL_OVERRIDES.get(slug)
    if not override:
        return
    for key, value in override.items():
        if key == "tags_extra":
            for tag in value:
                add_tag(entry, tag)
        else:
            entry[key] = value


def parse_spell_body(spell_id: str, name_ru: str, body: str) -> dict | None:
    first_li = re.search(r"<li class=['\"]size-type-alignment['\"]>\s*([\s\S]*?)</li>", body)
    first_text = one_line(strip_tags(first_li.group(1))) if first_li else ""
    level = 0
    match = re.search(r"(\d+)\s*уровень", first_text)
    if match:
        level = int(match.group(1))
    school = "evocation"
    lower_first = first_text.lower()
    for school_ru, school_en in SCHOOL_MAP.items():
        if re.search(r"(?<![а-яё])" + re.escape(school_ru), lower_first):
            school = school_en
            break
    if "заговор" in lower_first:
        level = 0

    def field(label: str) -> str:
        m = re.search(r"<strong>%s\s*:\s*</strong>\s*([\s\S]*?)</li>" % re.escape(label), body)
        return one_line(strip_tags(m.group(1))) if m else ""

    casting_raw = field("Время накладывания")
    range_raw = field("Дистанция")
    components_raw = field("Компоненты")
    duration_raw = field("Длительность")
    casting_time = "action"
    low_cast = casting_raw.lower()
    if "реакци" in low_cast:
        casting_time = "reaction"
    elif "бонусн" in low_cast:
        casting_time = "bonus_action"
    tags = [TAG]
    if "ритуал" in low_cast:
        tags.append("ritual")
    # range
    range_ft = 0
    m_range = re.search(r"(\d[\d\s]*)фут", range_raw, flags=re.I)
    if m_range:
        value = parse_int_number(m_range.group(1))
        range_ft = value if value is not None else 0
    elif "мил" in range_raw.lower():
        m_mile = re.search(r"(\d+)", range_raw)
        if m_mile:
            range_ft = int(m_mile.group(1)) * 5280
    # clamp to loader max (we raise to 6000)
    range_ft = max(0, min(range_ft, 6000))
    # components
    comp_text = components_raw.replace("ё", "е")
    components: list[str] = []
    for token in re.split(r"[,;]", comp_text):
        token = token.strip().upper()
        if not token:
            continue
        if token.startswith("В") or token.startswith("V"):
            components.append("V")
        elif token.startswith("С") or token.startswith("S"):
            components.append("S")
        elif token.startswith("М") or token.startswith("M"):
            components.append("M")
    components = [c for c in ("V", "S", "M") if c in components]
    if not components:
        components = ["V"]
    # duration
    concentration = "концентрация" in duration_raw.lower()
    duration_rounds = 0
    low_dur = duration_raw.lower()
    m_dur = re.search(r"(\d+)\s*(раунд|минут|час|день|сутк|недел)", low_dur)
    if m_dur:
        amount = int(m_dur.group(1))
        unit = m_dur.group(2)
        multiplier = {"раунд": 1, "минут": 10, "час": 600, "день": 14400, "сутк": 14400, "недел": 100800}[unit]
        duration_rounds = amount * multiplier
    duration_rounds = max(0, min(duration_rounds, 100000))
    # description
    desc_html_match = re.search(r'itemprop="description">\s*([\s\S]*?)</div>', body)
    if desc_html_match:
        desc_html = desc_html_match.group(1)
    else:
        desc_html = body
    desc_text = one_line(strip_tags(desc_html))
    if not desc_text:
        return None
    # mechanics from description (контекстные эвристики: не считаем урон/лечение
    # по любому упоминанию кубика — только явное «урон»/«восстанавливает хиты»
    # и без условных бонусов оружию/призыву/пулам хитов)
    dice = find_dice(desc_text)
    damage_dice = None
    healing_dice = None
    damage_type = None
    damage_anchor = 0
    lower_desc = desc_text.lower()
    # заклинания с выбором одного из нескольких эффектов (Alter Self, Control
    # Water, Prismatic Spray и т.п.) не сводятся к одному урону/лечению
    multi_option = bool(re.search(
        r"выберите\s+(?:один|одну|одно)\s+(?:из\s+)?(?:представленных|следующих|вариант|эффект)"
        r"|вы\s+можете\s+выбрать\s+один\s+(?:эффект|вариант)",
        lower_desc,
    ))
    for start, end, expr in dice:
        if multi_option:
            break
        context = desc_text[max(0, start - 110): min(len(desc_text), end + 110)].lower()
        if healing_dice is None and "урон" not in context and "хит" in context:
            if re.search(r"восстанавлива|леч|исцеля", context):
                healing_dice = expr
        if damage_dice is None and "урон" in context:
            if re.search(
                r"дополнительн\w*\s+урон|атак\w*\s+оружием|урон\w*\s+оружия|объект\w*|призыв"
                r"|вы\s+получа\w*[^.]{0,30}урон|получаете\b[^.]{0,35}урон",
                context,
            ):
                continue
            damage_dice = expr
            damage_anchor = start
    if damage_dice:
        damage_type = detect_damage_type(desc_text, damage_anchor)
        if damage_type is None:
            damage_dice = None
    saving_throw = None
    m_save = re.search(
        r"спасброс\w*\s+(?:от\s+)?(Силы|Ловкости|Телосложения|Интеллекта|Мудрости|Харизмы)",
        desc_text,
        flags=re.I,
    )
    if m_save:
        saving_throw = ABILITY_GENITIVE.get(m_save.group(1).lower())
    requires_attack_roll = bool(
        re.search(r"атак\w*\s+заклинани\w*|бросок\s+атаки|броска\s+атаки", desc_text, flags=re.I)
    )
    condition_ids: list[str] = []
    for pattern, condition_id in CONDITION_PATTERNS:
        if re.search(pattern, desc_text, flags=re.I):
            condition_ids.append(condition_id)
    area_radius_ft = 0
    m_area = re.search(r"радиус\w*\s+(\d+)\s*фут|(\d+)\s*-?\s*футов\w*\s+радиус", desc_text, flags=re.I)
    if m_area:
        value = m_area.group(1) or m_area.group(2)
        area_radius_ft = max(0, min(int(value), 300))
    effects: list[dict] = []
    if casting_time == "reaction":
        m_def = re.search(r"\+\s*(\d+)\s*к\s*(?:Классу\s+Доспеха|КД)", desc_text, flags=re.I)
        if m_def:
            bonus = int(m_def.group(1))
            if 1 <= bonus <= 20:
                effects.append({"type": "defense_bonus", "amount": bonus})
    if damage_dice is None and healing_dice is None and not condition_ids and not effects:
        tags.append("utility")
    description = clip(desc_text, 1500)
    return {
        "id": spell_id,
        "name": one_line(name_ru),
        "description": description,
        "level": level,
        "school": school,
        "casting_time": casting_time,
        "range_ft": range_ft,
        "components": components,
        "concentration": concentration,
        "duration_rounds": duration_rounds,
        "damage_dice": damage_dice,
        "damage_type": damage_type,
        "healing_dice": healing_dice,
        "saving_throw": saving_throw,
        "requires_attack_roll": requires_attack_roll,
        "condition_ids": condition_ids,
        "area_radius_ft": area_radius_ft,
        "effects": effects,
        "tags": tags,
    }


# ----------------------------- monsters -----------------------------

def parse_monsters(cache: Cache, paths: list[str], base: list[dict]) -> list[dict]:
    monster_paths = sorted(p for p in paths if p.startswith("/bestiary/"))
    base_by_id = {e["id"]: e for e in base}
    imported: list[dict] = []
    used_ids: set[str] = set(base_by_id.keys())
    stats = {"pages": len(monster_paths), "base_collision": 0, "parse_failed": 0, "empty_title": 0, "imported": 0}
    for path in monster_paths:
        page = cache.get(path)
        if not page:
            stats["parse_failed"] += 1
            continue
        title, body, _card = card_parts(page)
        name_ru, name_en = split_title(title)
        if not name_ru:
            stats["empty_title"] += 1
            continue
        base_id = id_from_english(name_en, name_ru, "monster_")
        monster_id = base_id
        suffix = 2
        while monster_id in used_ids:
            if monster_id in base_by_id:
                monster_id = base_id
                break
            monster_id = f"{base_id}_{suffix}"
            suffix += 1
        if monster_id in base_by_id:
            used_ids.add(monster_id)
            stats["base_collision"] += 1
            continue
        entry = parse_monster_body(monster_id, name_ru, body)
        if entry is None:
            stats["parse_failed"] += 1
            continue
        add_tag(entry, TAG)
        imported.append(entry)
        stats["imported"] += 1
        used_ids.add(monster_id)
    IMPORT_STATS["monsters"] = stats
    return imported


def parse_monster_body(monster_id: str, name_ru: str, body: str) -> dict | None:
    flat_html = body
    flat = one_line(strip_tags(flat_html))
    first_li = re.search(r"<li class=['\"]size-type-alignment['\"]>\s*([\s\S]*?)</li>", flat_html)
    first_text = one_line(strip_tags(first_li.group(1))) if first_li else flat[:120]
    size = "medium"
    creature_type = "humanoid"
    match_size = None
    for ru, en in SIZE_MAP.items():
        m = re.search(r"\b%s\b" % re.escape(ru), first_text, flags=re.I)
        if m and (match_size is None or m.start() < match_size[0]):
            match_size = (m.start(), en)
            size = en
    for ru, en in CREATURE_TYPE_MAP.items():
        if ru in first_text.lower():
            creature_type = en
            break
    ac_match = re.search(r"Класс Доспеха\s*</strong>\s*(?:<[^>]+>\s*)*(\d+)", flat_html)
    if ac_match:
        armor_class = int(ac_match.group(1))
    else:
        ac_text_match = re.search(r"Класс Доспеха\s*(\d+)", flat)
        armor_class = int(ac_text_match.group(1)) if ac_text_match else 10
    hp_match = re.search(r"Хиты\s*</strong>\s*(?:<[^>]+>\s*)*(\d+)", flat_html)
    if hp_match:
        hit_points = int(hp_match.group(1))
    else:
        hp_text_match = re.search(r"Хиты\s*(\d+)", flat)
        hit_points = int(hp_text_match.group(1)) if hp_text_match else 1
    speed_match = re.search(r"Скорость\s*</strong>\s*([\s\S]*?)</li>", flat_html)
    speed_ft = 0
    if speed_match:
        speed_text = strip_tags(speed_match.group(1))
        m_speed = re.search(r"(\d+)\s*фут", speed_text)
        if m_speed:
            speed_ft = int(m_speed.group(1))
    # ability scores
    ability_scores: dict[str, int] = {}
    for ru_name, stat in [
        ("Сила", "STR"), ("Ловкость", "DEX"), ("Телосложение", "CON"),
        ("Интеллект", "INT"), ("Мудрость", "WIS"), ("Харизма", "CHA"),
    ]:
        m = re.search(
            r"title=['\"]%s['\"][^>]*>[\s\S]{0,200}?<div>\s*(\d+)" % re.escape(ru_name),
            flat_html,
        )
        if not m:
            m = re.search(
                r"title=['\"]%s['\"][\s\S]{0,200}?<strong>\(?[+-]?\d+\)?</strong>" % re.escape(ru_name),
                flat_html,
            )
        if m:
            digits = re.search(r"<div>\s*(\d+)", flat_html[m.start(): m.start() + 300])
            if digits:
                ability_scores[stat] = int(digits.group(1))
    if len(ability_scores) < 6:
        # fallback: parse compact stat block "<div ...>Сил</div><div>10 (...)" style
        for short, stat in [("Сил", "STR"), ("Лов", "DEX"), ("Тел", "CON"), ("Инт", "INT"), ("Мдр", "WIS"), ("Хар", "CHA")]:
            m = re.search(r">%s</div>\s*<div>\s*(\d+)" % short, flat_html)
            if m and stat not in ability_scores:
                ability_scores[stat] = int(m.group(1))
        for ru_name, stat in [
            ("Сила", "STR"), ("Ловкость", "DEX"), ("Телосложение", "CON"),
            ("Интеллект", "INT"), ("Мудрость", "WIS"), ("Харизма", "CHA"),
        ]:
            if stat not in ability_scores:
                m = re.search(r"%s\s*(\d+)\s*\([+-]?\d+\)" % ru_name, flat)
                if m:
                    ability_scores[stat] = int(m.group(1))
    for stat in ("STR", "DEX", "CON", "INT", "WIS", "CHA"):
        ability_scores.setdefault(stat, 10)
    for stat in list(ability_scores.keys()):
        ability_scores[stat] = max(1, min(30, ability_scores[stat]))
    # challenge rating
    cr_match = re.search(r"Опасность\s*</strong>\s*([0-9]+(?:/[0-9]+)?)", flat_html)
    if not cr_match:
        cr_match = re.search(r"Опасность\s*([0-9]+(?:/[0-9]+)?)", flat)
    challenge_rating = cr_match.group(1) if cr_match else "0"
    tier = "minion"
    cr_value = 0.0
    if "/" in challenge_rating:
        num, den = challenge_rating.split("/", 1)
        cr_value = float(num) / float(den) if float(den) != 0 else 0.0
    else:
        try:
            cr_value = float(challenge_rating)
        except ValueError:
            cr_value = 0.0
    if cr_value >= 7:
        tier = "boss"
    elif cr_value >= 2:
        tier = "elite"

    def parse_damage_types(text: str) -> list[str]:
        found = []
        for pattern, dtype in DAMAGE_TYPE_WORDS:
            if re.search(pattern, text, flags=re.I):
                found.append(dtype)
        return [d for d in ("slashing", "piercing", "bludgeoning", "fire", "cold", "lightning", "thunder", "poison", "acid", "psychic", "radiant", "necrotic", "force") if d in found]

    resistances: list[str] = []
    immunities: list[str] = []
    vulnerabilities: list[str] = []
    for li_match in re.finditer(r"<li[^>]*>([\s\S]*?)</li>", flat_html):
        li_text = one_line(strip_tags(li_match.group(1)))
        low = li_text.lower()
        if "сопротивлен" in low and "урон" in low:
            resistances.extend(parse_damage_types(li_text))
        if "иммунитет" in low and "урон" in low:
            immunities.extend(parse_damage_types(li_text))
        if "уязвим" in low:
            vulnerabilities.extend(parse_damage_types(li_text))
    resistances = [d for d in ("slashing", "piercing", "bludgeoning", "fire", "cold", "lightning", "thunder", "poison", "acid", "psychic", "radiant", "necrotic", "force") if d in resistances]
    immunities = [d for d in ("slashing", "piercing", "bludgeoning", "fire", "cold", "lightning", "thunder", "poison", "acid", "psychic", "radiant", "necrotic", "force") if d in immunities]
    vulnerabilities = [d for d in ("slashing", "piercing", "bludgeoning", "fire", "cold", "lightning", "thunder", "poison", "acid", "psychic", "radiant", "necrotic", "force") if d in vulnerabilities]
    # attacks from <p> blocks
    attacks: list[dict] = []
    multiattack_count = 1
    blocks = re.findall(r"<p[^>]*>([\s\S]*?)</p>", flat_html)
    for block_html in blocks:
        block_text = one_line(strip_tags(block_html))
        low = block_text.lower()
        if "мультиатака" in low:
            word_count = {"две": 2, "два": 2, "три": 3, "четыре": 4, "пять": 5, "шесть": 6}
            m_digit = re.search(r"(\d+)\s+атак", low)
            if m_digit:
                multiattack_count = max(1, min(10, int(m_digit.group(1))))
            else:
                for word, value in word_count.items():
                    if word + " атак" in low:
                        multiattack_count = value
                        break
            continue
        if len(attacks) >= 5:
            continue
        if "к попаданию" not in low or ("атак" not in low):
            continue
        if "попадание" not in low and "урон" not in low:
            continue
        name_match = re.search(r"<(?:strong|em)>\s*<(?:strong|em)>\s*(.*?)\s*</(?:strong|em)>", block_html, flags=re.S)
        if not name_match:
            name_match = re.search(r"<strong>\s*<em>(.*?)</em>", block_html, flags=re.S)
        if not name_match:
            name_match = re.search(r"<em>\s*<strong>(.*?)</strong>", block_html, flags=re.S)
        attack_name = one_line(strip_tags(name_match.group(1))) if name_match else "Атака"
        attack_name = attack_name.rstrip(".")
        to_hit_match = re.search(r"([+-]?\d+)\s*к\s*попаданию", block_text, flags=re.I)
        to_hit = int(to_hit_match.group(1)) if to_hit_match else 0
        to_hit = max(-5, min(20, to_hit))
        range_type = "melee"
        range_ft = 0
        if "дальнобойная" in low and "рукопашная" not in low:
            range_type = "ranged"
        reach_match = re.search(r"досягаемость\s+(\d+)\s*фут", block_text, flags=re.I)
        distance_match = re.search(r"дистанция\s+(\d+)(?:/(\d+))?\s*фут", block_text, flags=re.I)
        if range_type == "melee" and reach_match:
            range_ft = int(reach_match.group(1))
        elif distance_match:
            range_ft = int(distance_match.group(1)) if range_type == "ranged" else int(distance_match.group(1))
        elif reach_match:
            range_ft = int(reach_match.group(1))
        range_ft = max(0, min(600, range_ft))
        dice_match = re.search(r"Попадание\s*:?\s*.*?\(([^)]+)\)", block_text, flags=re.I)
        damage_dice = None
        if dice_match:
            damage_dice = parse_russian_dice(dice_match.group(1))
        if damage_dice is None:
            continue
        hit_start = dice_match.start() if dice_match else 0
        damage_type = detect_damage_type(block_text[max(0, hit_start - 20):], max(0, 20))
        if damage_type is None:
            damage_type = detect_damage_type(block_text, hit_start)
        if damage_type is None:
            damage_type = "bludgeoning"
        attacks.append({
            "name": attack_name or "Атака",
            "damage_dice": damage_dice,
            "damage_type": damage_type,
            "to_hit_bonus": to_hit,
            "range_type": range_type,
            "range_ft": range_ft,
        })
    if not attacks:
        attacks.append({
            "name": "Атака",
            "damage_dice": "1d4",
            "damage_type": "bludgeoning",
            "to_hit_bonus": 0,
            "range_type": "melee",
            "range_ft": 0,
        })
    # description: action/trait text (brief)
    desc_blocks = []
    for block_html in blocks[:4]:
        text = one_line(strip_tags(block_html))
        if text:
            desc_blocks.append(text)
    description = clip(" ".join(desc_blocks) if desc_blocks else flat[:500], 700)
    if not description:
        description = clip(flat, 600) or name_ru
    return {
        "id": monster_id,
        "name": one_line(name_ru),
        "description": description,
        "tier": tier,
        "challenge_rating": challenge_rating,
        "creature_type": creature_type,
        "size": size,
        "armor_class": max(1, min(40, armor_class)),
        "hit_points": max(1, min(10000, hit_points)),
        "speed_ft": max(0, min(300, speed_ft)),
        "ability_scores": ability_scores,
        "multiattack_count": multiattack_count,
        "attacks": attacks,
        "damage_resistances": resistances,
        "damage_immunities": immunities,
        "damage_vulnerabilities": vulnerabilities,
    }


# ----------------------------- items -----------------------------

def parse_items(cache: Cache, paths: list[str], base: list[dict]) -> list[dict]:
    item_paths = sorted(p for p in paths if p.startswith("/items/"))
    base_by_id = {e["id"]: e for e in base}
    imported: list[dict] = []
    used_ids: set[str] = set(base_by_id.keys())
    stats = {"pages": len(item_paths), "base_collision": 0, "parse_failed": 0, "empty_title": 0, "imported": 0}
    for path in item_paths:
        page = cache.get(path)
        if not page:
            stats["parse_failed"] += 1
            continue
        title, body, _card = card_parts(page)
        name_ru, name_en = split_title(title)
        if not name_ru:
            stats["empty_title"] += 1
            continue
        base_id = id_from_english(name_en, name_ru, "item_")
        item_id = base_id
        suffix = 2
        while item_id in used_ids:
            if item_id in base_by_id:
                item_id = base_id
                break
            item_id = f"{base_id}_{suffix}"
            suffix += 1
        if item_id in base_by_id:
            used_ids.add(item_id)
            stats["base_collision"] += 1
            continue
        entry = parse_item_body(item_id, name_ru, body)
        if entry is None:
            stats["parse_failed"] += 1
            continue
        add_tag(entry, TAG)
        imported.append(entry)
        stats["imported"] += 1
        used_ids.add(item_id)
    IMPORT_STATS["items"] = stats
    return imported


def parse_item_body(item_id: str, name_ru: str, body: str) -> dict | None:
    flat = one_line(strip_tags(body))
    first_li = re.search(r"<li class=['\"]size-type-alignment['\"]>\s*([\s\S]*?)</li>", body)
    first_text = one_line(strip_tags(first_li.group(1))) if first_li else ""
    low_first = first_text.lower()
    base_type = ""
    subtype = ""
    m_type = re.match(r"^([^,(]+?)(?:\s*\(([^)]*)\))?\s*,\s*(.+)$", first_text)
    if m_type:
        base_type = m_type.group(1).strip().lower()
        subtype = (m_type.group(2) or "").strip().lower()
    else:
        base_type = first_text.lower()
    rarity = "common"
    for pattern, value in RARITY_ORDER:
        if re.search(pattern, low_first):
            rarity = value
            break
    price = 0
    price_match = re.search(r"Рекомендованная стоимость\s*:\s*</strong>\s*([^<]+)", body)
    if price_match:
        price_text = html.unescape(price_match.group(1))
        cleaned = price_text.replace("\u2009", " ").replace("\u00a0", " ").replace("\u202f", " ").strip()
        # Для диапазона ("101-500 зм", "5 001-50 000 зм") берём нижнюю границу.
        m_num = re.search(r"\d[\d\s]*", cleaned)
        if m_num:
            price = int(re.sub(r"\s+", "", m_num.group(0)))
    desc_match = re.search(r'itemprop="description">\s*([\s\S]*?)</div>', body)
    desc_text = one_line(strip_tags(desc_match.group(1) if desc_match else body))
    if not desc_text:
        return None
    weight = 0.0
    m_weight = re.search(r"Вес\s*:?\s*([\d.,]+)\s*фунт", flat, flags=re.I)
    if m_weight:
        try:
            weight = float(m_weight.group(1).replace(",", "."))
        except ValueError:
            weight = 0.0
    tags = [TAG]
    item_type = "wondrous_item"
    extra: dict = {}
    if "щит" in base_type or (("доспех" in base_type or "броня" in base_type) and "щит" in subtype):
        item_type = "shield"
        extra = {"defense_bonus": 2}
    elif "доспех" in base_type or "броня" in base_type or "кольчуг" in base_type:
        subtype_key = subtype.split(",")[0].strip()
        armor_info = ARMOR_BASE.get(subtype_key)
        if armor_info is None and subtype_key:
            for key, value in ARMOR_BASE.items():
                if key in subtype_key or subtype_key in key:
                    armor_info = value
                    break
        if armor_info:
            item_type = "armor"
            category, base_ac, dex_cap = armor_info
            extra = {
                "armor_category": category,
                "base_ac": base_ac,
                "dex_cap": dex_cap,
                "strength_required": 13 if category == "heavy" else 0,
                "stealth_disadvantage": category == "heavy" and subtype_key not in ("латы", "наборный"),
            }
        else:
            item_type = "magic_armor"
    elif "оружие" in base_type:
        subtype_key = subtype.strip()
        weapon_info = WEAPON_BASE.get(subtype_key)
        if weapon_info is None and subtype_key:
            for key, value in WEAPON_BASE.items():
                if key in subtype_key or subtype_key in key:
                    weapon_info = value
                    break
        if weapon_info and subtype_key not in ("любое", "любое оружие", "любого вида"):
            category, dice, dtype, props, range_ft = weapon_info
            item_type = "weapon"
            extra = {
                "weapon_category": category,
                "damage_dice": dice,
                "damage_type": dtype,
                "properties": list(props),
                "range_ft": range_ft,
            }
        else:
            item_type = "magic_weapon"
    elif "зелье" in base_type:
        item_type = "potion"
        heal_match = re.search(
            r"(?:восстанавливает|восстановить|лечит|исцеляет)[^.]{0,80}?(\d+\s*[кkдd]\s*\d+(?:\s*[+-]\s*\d+)?)", desc_text, flags=re.I
        )
        heal_dice = parse_russian_dice(heal_match.group(1)) if heal_match else None
        if not heal_dice:
            name_key = name_ru.lower()
            healing_potions = [
                ("превосходн", "10d4+20"),
                ("отличн", "8d4+8"),
                ("больш", "4d4+4"),
                ("лечени", "2d4+2"),
            ]
            if "зелье" in name_key and "лечени" in name_key:
                for marker, dice in healing_potions:
                    if marker in name_key:
                        heal_dice = dice
                        break
        if heal_dice:
            extra = {"heal_dice": heal_dice}
    elif "кольц" in base_type:
        item_type = "ring"
    elif "жезл" in base_type:
        item_type = "rod"
    elif "посох" in base_type:
        item_type = "staff"
    elif "палочк" in base_type:
        item_type = "wand"
    elif "свиток" in base_type:
        item_type = "scroll"
    elif "боеприпас" in base_type:
        item_type = "ammunition"
    elif "чудесн" in base_type:
        item_type = "wondrous_item"
    elif "инструмент" in base_type:
        item_type = "tool"
    if item_type == "potion" and extra.get("heal_dice"):
        if "consumable" not in tags:
            tags.append("consumable")
        if price == 0 and "лечени" in name_ru.lower() and "зелье" in name_ru.lower():
            price = 50
    entry = {
        "id": item_id,
        "name": one_line(name_ru),
        "description": clip(desc_text, 1200),
        "item_type": item_type,
        "weight": weight,
        "value_gp": min(price, 2147483647),
        "rarity": rarity,
        "stackable": False,
        "tags": tags,
    }
    entry.update(extra)
    return entry


# ----------------------------- races -----------------------------

def parse_races(cache: Cache, paths: list[str], base: list[dict], ru_skills: dict[str, str]) -> list[dict]:
    race_paths = sorted(p for p in paths if p.startswith("/race/"))
    base_by_id = {e["id"]: e for e in base}
    imported: list[dict] = []
    used_ids: set[str] = set(base_by_id.keys())
    for path in race_paths:
        page = cache.get(path)
        if not page:
            continue
        # page title: first h2 containing "[English]"
        page_title = ""
        for h2 in re.findall(r"<h2[^>]*>([\s\S]*?)</h2>", page):
            text = one_line(strip_tags(h2))
            if "[" in text and "]" in text:
                page_title = text
                break
        if not page_title:
            tmatch = re.search(r"<title>([^<]+)</title>", page)
            page_title = html.unescape(tmatch.group(1)).split("—")[0].split("/")[0].strip() if tmatch else path
        name_ru, name_en = split_title(page_title)
        if not name_ru:
            name_ru = page_title or path
        if not name_en:
            en_match = re.search(r"\[([^\]]+)\]", page[:40000])
            name_en = en_match.group(1) if en_match else ""
        url_slug = re.sub(r"^\d+-", "", path.strip("/").split("/")[-1]).replace("-", "_")
        # subrace blocks
        block_matches = list(re.finditer(
            r"<div class=['\"]multiforo['\"][^>]*caption=(\"([^\"]*)\"|'([^']*)')[^>]*>",
            page,
        ))
        blocks: list[tuple[str, str, str]] = []
        for idx, match in enumerate(block_matches):
            caption_html = match.group(2) if match.group(2) is not None else match.group(3)
            id_match = re.search(r"id=['\"]([^'\"]+)['\"]", caption_html)
            anchor = id_match.group(1) if id_match else ""
            cap_text = one_line(strip_tags(caption_html))
            segment_end = block_matches[idx + 1].start() if idx + 1 < len(block_matches) else len(page)
            # trim at article end / comments for the last block
            if idx + 1 == len(block_matches):
                cut = page.find('<div class="additionalInfo"', match.end())
                if cut > match.end() and cut < segment_end:
                    segment_end = cut
            blocks.append((cap_text, anchor, page[match.start():segment_end]))
        if not blocks:
            # main article region (h1 center-page_title .. comments)
            start = page.find("center-page_title")
            if start < 0:
                start = 0
            end = page.find("comments-block", start)
            if end < 0:
                end = len(page)
            blocks = [(name_ru, "", page[start:end])]
        for index, (caption, anchor, segment) in enumerate(blocks):
            sub_name = re.sub(r"\s*\([A-Z]{2,}[^)]*\)\s*$", "", caption.strip()).strip() or name_ru
            anchor_slug = re.sub(r"[^a-z0-9]+", "_", anchor.lower()).strip("_") if anchor else ""
            sub_slug = anchor_slug or slugify(sub_name) or f"variant_{index}"
            base_id = f"race_{url_slug}"
            if len(blocks) > 1:
                base_id = f"race_{url_slug}_{sub_slug}"
            elif base_id in base_by_id and sub_slug != url_slug and anchor_slug:
                base_id = f"race_{url_slug}_{sub_slug}"
            race_id = base_id
            suffix = 2
            while race_id in used_ids:
                if race_id in base_by_id:
                    break
                race_id = f"{base_id}_{suffix}"
                suffix += 1
            if race_id in base_by_id:
                used_ids.add(race_id)
                continue
            entry = parse_race_block(race_id, sub_name, segment, ru_skills)
            if entry is None:
                continue
            add_tag(entry, TAG)
            imported.append(entry)
            used_ids.add(race_id)
    return imported


def parse_race_block(race_id: str, name_ru: str, segment: str, ru_skills: dict[str, str]) -> dict | None:
    # drop further nested subrace captions and common nav noise
    flat = one_line(strip_tags(segment))
    if not flat:
        return None
    bonuses: dict[str, int] = {}
    # "Значение вашего Телосложения увеличивается на 2, а значение вашей Силы
    # увеличивается на 2." / "Интеллекта, Мудрости и Харизмы увеличивается на 1".
    # Берём только первый блок особенностей (не накапливаем бонусы подрас из
    # текста ниже, где варианты взаимоисключающие).
    feature_anchor = flat.find("Увеличение характеристик")
    bonus_scope = flat[feature_anchor: feature_anchor + 500] if feature_anchor >= 0 else flat[:500]
    for gen_match in re.finditer(r"(Силы|Ловкости|Телосложения|Интеллекта|Мудрости|Харизмы)", bonus_scope, flags=re.I):
        tail = bonus_scope[gen_match.end(): gen_match.end() + 90]
        value_match = re.search(r"увеличива\w*\s+на\s+(\d+)", tail, flags=re.I)
        if not value_match:
            continue
        if "." in tail[:value_match.start()]:
            continue
        code = ABILITY_GENITIVE[gen_match.group(1).lower()]
        value = int(value_match.group(1))
        bonuses[code] = max(bonuses.get(code, 0), value)
    size = "medium"
    m_size = re.search(
        r"(?:размер|размером)\s*[—:-]?\s*(Крошечный|Маленький|Средний|Большой|Огромный|Громадный)"
        r"|\b(Крошечный|Маленький|Средний|Большой|Огромный|Громадный)\s+размер",
        flat,
        flags=re.I,
    )
    if m_size:
        raw_size = (m_size.group(1) or m_size.group(2) or "").lower()
        size = SIZE_MAP.get(raw_size, "medium")
    speed = 30
    m_speed = re.search(r"скорост[а-я]*[^.]{0,80}?(\d+)\s*фут", flat, flags=re.I)
    if not m_speed:
        m_speed = re.search(r"(\d+)\s*фут[а-я]*\s+(?:скорост|ходьб)", flat, flags=re.I)
    if m_speed:
        try:
            speed = max(5, min(120, int(m_speed.group(1))))
        except ValueError:
            speed = 30
    languages: list[str] = []
    m_lang = re.search(r"язык[а-я]*\s*\.\s*(.*?)(?:\.|$)", flat, flags=re.I)
    if m_lang:
        lang_text = m_lang.group(1).lower()
        for stem, lang in LANGUAGE_MAP.items():
            if stem in lang_text:
                languages.append(lang)
    languages = list(dict.fromkeys(languages)) or ["common"]
    # trait extraction: three markup variants across the dnd.su race pages
    raw_traits: list[tuple[str, str]] = []
    for match in re.finditer(
        r"<p class=[\"']article-body__feature[\"']>\s*<span class=[\"']article-body__feature-name[\"']>([\s\S]*?)</span>\s*\.?\s*([\s\S]*?)</p>",
        segment,
    ):
        raw_traits.append((match.group(1), match.group(2)))
    if not raw_traits:
        for match in re.finditer(
            r"<p[^>]*>\s*<strong>\s*<em>([\s\S]*?)</em>\s*\.?\s*</strong>\s*([\s\S]*?)</p>",
            segment,
        ):
            raw_traits.append((match.group(1), match.group(2)))
    if not raw_traits:
        for match in re.finditer(
            r"<p[^>]*>\s*<strong>\s*<em>([\s\S]*?)</em>([\s\S]*?)</strong>\s*([\s\S]*?)</p>",
            segment,
        ):
            raw_traits.append((match.group(1), match.group(2) + " " + match.group(3)))
    if not raw_traits:
        for match in re.finditer(
            r"<h3[^>]*>\s*([\s\S]*?)</h3>\s*<p[^>]*>([\s\S]*?)</p>",
            segment,
        ):
            heading = one_line(strip_tags(match.group(1)))
            if heading and len(heading) <= 60 and heading.lower() not in ("особенности", "описание"):
                raw_traits.append((heading, match.group(2)))
    traits: list[dict] = []
    used_traits: set[str] = set()
    for trait_index, (trait_name_html, trait_desc_html) in enumerate(raw_traits[:24]):
        trait_name = one_line(strip_tags(trait_name_html)).strip(" .:")
        trait_desc = one_line(strip_tags(trait_desc_html))
        if not trait_name or not trait_desc or len(trait_name) > 80:
            continue
        trait_slug = slugify(trait_name)
        if not trait_slug:
            trait_slug = f"feature_{trait_index}"
        trait_id = f"trait_{trait_slug}"
        suffix = 2
        while trait_id in used_traits:
            trait_id = f"trait_{trait_slug}_{suffix}"
            suffix += 1
        used_traits.add(trait_id)
        effects = race_trait_effects(trait_name, trait_desc)
        traits.append({
            "id": trait_id,
            "name": trait_name,
            "description": clip(trait_desc, 700),
            "effects": effects,
        })
    if not traits:
        suffix_id = re.sub(r"[^a-z0-9_]+", "_", race_id[len("race_"):]).strip("_") or "features"
        traits.append({
            "id": f"trait_{suffix_id}_features",
            "name": "Особенности",
            "description": clip(flat, 700),
            "effects": [{"type": "rule_note", "note": "Справочное описание особенностей расы."}],
        })
    description = clip(flat[:1200], 900) or name_ru
    return {
        "id": race_id,
        "name": one_line(name_ru),
        "description": description,
        "size": size,
        "speed": speed,
        "ability_bonuses": bonuses,
        "traits": traits,
        "languages": languages,
    }


def race_trait_effects(name: str, desc: str) -> list[dict]:
    low_name = name.lower()
    low_desc = desc.lower()
    effects: list[dict] = []
    if "тёмное зрение" in low_name or "темное зрение" in low_name:
        m = re.search(r"(\d+)\s*фут", low_desc)
        distance = int(m.group(1)) if m else 60
        effects.append({"type": "sense", "value": "darkvision", "amount": max(0, min(600, distance))})
    if "устойчивост" in low_name or "сопротивлени" in low_desc:
        for pattern, dtype in DAMAGE_TYPE_WORDS:
            if re.search(pattern, low_desc):
                effects.append({"type": "damage_resistance", "value": dtype})
        if "яд" in low_desc and "спасброс" in low_desc:
            effects.append({"type": "save_advantage", "value": "poison"})
    if "знание камня" in low_name or ("камен" in low_desc and "удвоенный бонус мастерства" in low_desc):
        effects.append({"type": "expertise_conditional", "value": "stonework"})
    if "полёт" in low_name or "полет" in low_name or "лета" in low_name or "полёт" in low_desc or "летая" in low_desc:
        m = re.search(r"(\d+)\s*фут", low_desc)
        distance = int(m.group(1)) if m else 30
        effects.append({"type": "flight", "amount": max(1, min(120, distance))})
    # skill proficiency mentions in trait text
    for ru_name, skill_id in RU_SKILL_CACHE.items():
        if ru_name and ru_name in low_desc and ("владеете" in low_desc or "владение" in low_desc) and len(effects) < 4:
            if not any(e.get("value") == skill_id for e in effects if e.get("type") == "skill_proficiency"):
                effects.append({"type": "skill_proficiency", "value": skill_id})
    if not effects:
        effects.append({"type": "rule_note", "note": "Справочная особенность (в боевых расчётах не участвует)."})
    return effects[:6]


RU_SKILL_CACHE: dict[str, str] = {}


# ----------------------------- backgrounds -----------------------------

def parse_backgrounds(cache: Cache, paths: list[str], base: list[dict], ru_skills: dict[str, str], tip_skills: dict[str, str]) -> list[dict]:
    bg_paths = sorted(p for p in paths if p.startswith("/backgrounds/"))
    base_by_id = {e["id"]: e for e in base}
    imported: list[dict] = []
    used_ids: set[str] = set(base_by_id.keys())
    stats = {"pages": len(bg_paths), "base_collision": 0, "no_skills": 0, "empty_title": 0, "imported": 0}
    for path in bg_paths:
        page = cache.get(path)
        if not page:
            stats["empty_title"] += 1
            continue
        title, body, _card = card_parts(page)
        name_ru, name_en = split_title(title)
        if not name_ru:
            stats["empty_title"] += 1
            continue
        base_id = id_from_english(name_en, name_ru, "background_")
        bg_id = base_id
        suffix = 2
        while bg_id in used_ids:
            if bg_id in base_by_id:
                bg_id = base_id
                break
            bg_id = f"{base_id}_{suffix}"
            suffix += 1
        if bg_id in base_by_id:
            used_ids.add(bg_id)
            stats["base_collision"] += 1
            continue
        flat = one_line(strip_tags(body))
        if not flat:
            stats["empty_title"] += 1
            continue
        skill_ids = extract_skills_from_text(flat, ru_skills)
        if not skill_ids:
            # tooltips anywhere in description before feature
            skill_ids = [tip_skills[t] for t in re.findall(r'tooltip-for=["\'](skill\.[a-z_]+)', body) if t in tip_skills]
        skill_ids = list(dict.fromkeys(skill_ids))[:4]
        if not skill_ids:
            stats["no_skills"] += 1
            continue
        feature_name = ""
        feature_desc = ""
        m_feat = re.search(r"(?:УМЕНИЕ|Умение|Особенность|Особенности)\s*:\s*([^\n.<]+)", flat)
        if m_feat:
            feature_name = m_feat.group(1).strip(" .")
        m_h3 = re.search(r"<h3[^>]*>\s*(?:УМЕНИЕ|Умение|Особенность)\s*:?\s*([\s\S]*?)</h3>\s*(?:<p[^>]*>)?([\s\S]*?)(?:</p>|<h3|$)", body)
        if m_h3:
            candidate_name = one_line(strip_tags(m_h3.group(1))).strip(" :.")
            if candidate_name:
                feature_name = candidate_name
            candidate_desc = one_line(strip_tags(m_h3.group(2)))
            if candidate_desc:
                feature_desc = candidate_desc
        if not feature_name:
            m_feat2 = re.search(r"Умение\s*[:\-]\s*([^.]{2,80})", flat)
            if m_feat2:
                feature_name = m_feat2.group(1).strip()
        if not feature_name:
            feature_name = name_ru
        if not feature_desc:
            feature_desc = clip(flat, 500)
        entry = {
            "id": bg_id,
            "name": one_line(name_ru),
            "description": clip(flat, 900),
            "skill_ids": skill_ids,
            "feature": {"name": one_line(feature_name), "description": clip(feature_desc, 700)},
        }
        add_tag(entry, TAG)
        imported.append(entry)
        stats["imported"] += 1
        used_ids.add(bg_id)
    IMPORT_STATS["backgrounds"] = stats
    return imported


def extract_skills_from_text(text: str, ru_skills: dict[str, str]) -> list[str]:
    found: list[str] = []
    lower = text.lower()
    # limit to the "Владение навыками" clause when present
    clause = lower
    m_clause = re.search(r"владение навыками\s*:\s*([^.]{0,200})", lower)
    if m_clause:
        clause = m_clause.group(1)
    for ru_name, skill_id in ru_skills.items():
        if ru_name and ru_name in clause:
            found.append(skill_id)
    return list(dict.fromkeys(found))


# ----------------------------- feats -----------------------------

def parse_feats(cache: Cache, paths: list[str], base: list[dict]) -> list[dict]:
    feat_paths = sorted(p for p in paths if p.startswith("/feats/"))
    base_by_id = {e["id"]: e for e in base}
    imported: list[dict] = []
    used_ids: set[str] = set(base_by_id.keys())
    stats = {"pages": len(feat_paths), "base_collision": 0, "empty_title": 0, "imported": 0}
    for path in feat_paths:
        page = cache.get(path)
        if not page:
            stats["empty_title"] += 1
            continue
        title, body, _card = card_parts(page)
        name_ru, name_en = split_title(title)
        if not name_ru:
            stats["empty_title"] += 1
            continue
        base_id = id_from_english(name_en, name_ru, "feat_")
        feat_id = base_id
        suffix = 2
        while feat_id in used_ids:
            if feat_id in base_by_id:
                feat_id = base_id
                break
            feat_id = f"{base_id}_{suffix}"
            suffix += 1
        if feat_id in base_by_id:
            used_ids.add(feat_id)
            stats["base_collision"] += 1
            continue
        flat = one_line(strip_tags(body))
        if not flat:
            stats["empty_title"] += 1
            continue
        prerequisite = ""
        m_prereq = re.search(r"(?:Требовани[ея]|Предварительн[а-я]+ услови[яе])\s*:\s*([^.<\n]{1,120})", flat)
        if m_prereq:
            prerequisite = m_prereq.group(1).strip(" .")
        entry = {
            "id": feat_id,
            "name": one_line(name_ru),
            "description": clip(flat, 900),
            "prerequisite": prerequisite,
            "effects": [],
            "tags": [TAG],
        }
        imported.append(entry)
        stats["imported"] += 1
        used_ids.add(feat_id)
    IMPORT_STATS["feats"] = stats
    return imported


# ----------------------------- conditions -----------------------------

CONDITION_ANCHOR_TO_ID = {
    "unconscious": "condition_unconscious",
    "frightened": "condition_frightened",
    "exhaustion": "condition_exhaustion",
    "invisible": "condition_invisible",
    "incapacitated": "condition_incapacitated",
    "deafened": "condition_deafened",
    "petrified": "condition_petrified",
    "restrained": "condition_restrained",
    "blinded": "condition_blinded",
    "poisoned": "condition_poisoned",
    "charmed": "condition_charmed",
    "stunned": "condition_stunned",
    "paralyzed": "condition_paralyzed",
    "prone": "condition_prone",
    "grappled": "condition_grappled",
}


def parse_conditions(cache: Cache, base: list[dict]) -> list[dict]:
    page = cache.get("/articles/mechanics/27-conditions/")
    if not page:
        return []
    base_by_id = {e["id"]: e for e in base}
    imported: list[dict] = []
    # every condition section carries a <span id='<english anchor>'>Name</span>
    matches = [
        m for m in re.finditer(r"<span id=['\"]([a-z_]+)['\"][^>]*>([^<]+)</span>", page)
        if m.group(1) in CONDITION_ANCHOR_TO_ID
    ]
    for index, match in enumerate(matches):
        anchor = match.group(1)
        cond_id = CONDITION_ANCHOR_TO_ID[anchor]
        if cond_id in base_by_id:
            continue
        ru_name = one_line(html.unescape(match.group(2))).strip()
        heading_end = page.find("</h3>", match.end())
        start = heading_end + 5 if heading_end >= 0 else match.end()
        end = matches[index + 1].start() if index + 1 < len(matches) else page.find('<section class="comments-block', start)
        if end < 0:
            end = min(len(page), start + 6000)
        segment = page[start:end]
        text = one_line(strip_tags(segment))
        if not text:
            continue
        effects: list[dict] = []
        if anchor in ("unconscious", "petrified"):
            effects.append({"type": "attack_advantage"})
        effects.append({"type": "rule_note", "note": "Справочное описание состояния (полные эффекты dnd.su)."})
        description = clip(text, 900)
        if anchor == "unconscious":
            description = clip(text, 900) + " (В бою: атаки по цели совершаются с преимуществом.)"
        entry = {
            "id": cond_id,
            "name": ru_name,
            "description": description,
            "effects": effects,
            "stackable": False,
            "duration_rounds": 0,
            "tags": [TAG],
            "adaptation": (
                "Боевые эффекты состояния в runtime не моделируются полностью: "
                + ("учтено только преимущество атак по цели (attack_advantage); " if anchor in ("unconscious", "petrified") else "")
                + "остальное — справочное описание dnd.su (rule_note)."
            ),
        }
        imported.append(entry)
    IMPORT_STATS["conditions"] = {"imported": len(imported)}
    return imported


# ----------------------------- subclasses from class pages -----------------------------

SUB_PARENT_HINT = re.compile(
    r"(archetype|tradition|domain|patron|oath|college|circle|path|origin|specialist|style|discipline|archetypes|traditions|domains|patrons|oaths|colleges|circles|paths|origins)",
    re.I,
)


def parse_subclasses(cache: Cache, paths: list[str], base: list[dict], class_slug: dict[str, str]) -> list[dict]:
    class_paths = sorted(p for p in paths if p.startswith("/class/"))
    base_by_id = {e["id"]: e for e in base}
    imported: list[dict] = []
    used_ids: set[str] = set(base_by_id.keys())
    for path in class_paths:
        url_slug = re.sub(r"^\d+-", "", path.strip("/").split("/")[-1]).replace("_", "-")
        class_id = class_slug.get(url_slug)
        if not class_id:
            continue
        page = cache.get(path)
        if not page:
            continue
        # second-level menu links grouped by parent
        for m in re.finditer(
            r"<li[^>]*data-parent=['\"]([^'\"]+)['\"][^>]*>\s*<a href=['\"]#([^'\"]+)['\"][^>]*>([\s\S]*?)</a>",
            page,
        ):
            parent, anchor, label_html = m.group(1), m.group(2), m.group(3)
            label = one_line(strip_tags(label_html))
            if not label:
                continue
            low_parent = parent.lower()
            low_anchor = anchor.lower()
            if low_parent in ("features", "class-features", "creation", "features2") or "unofficial" in low_parent:
                continue
            if low_anchor.startswith(("feature.", "ua.", "hb.", "mhh.", "unofficial")):
                continue
            # group heading link (e.g. "Воинские архетипы") is not a subclass
            if anchor == parent:
                continue
            if not SUB_PARENT_HINT.search(parent) and not SUB_PARENT_HINT.search(anchor):
                continue
            if "homebrew" in low_parent or "unearthed" in low_parent:
                continue
            if any(word in label.lower() for word in ("unearthed", "unofficial", "homebrew", "кровавый охотник")):
                continue
            slug_part = slugify(re.sub(r"[^\w\-]+", "-", anchor.split(".")[-1]).replace("-", "_"))
            slug_part = re.sub(r"[^a-z0-9_]+", "", slug_part)
            if not slug_part:
                slug_part = slugify(label)
            sub_id = f"subclass_{url_slug.replace('-', '_')}_{slug_part}"
            suffix = 2
            while sub_id in used_ids:
                if sub_id in base_by_id:
                    sub_id = ""
                    break
                sub_id = f"subclass_{url_slug.replace('-', '_')}_{slug_part}_{suffix}"
                suffix += 1
            if not sub_id or sub_id in base_by_id:
                continue
            entry = {
                "id": sub_id,
                "name": label,
                "description": clip(f"Архетип класса «{path.strip('/').split('/')[-1]}» (dnd.su).", 300),
                "class_id": class_id,
                "ability_ids": [],
                "tags": [TAG],
            }
            imported.append(entry)
            used_ids.add(sub_id)
    return imported


# ----------------------------- homebrew classes -----------------------------

HOMEBREW_DISCLAIMER_MARKERS = (
    "не является официальным продуктом",
    "данный материал",
    "данный класс был взят",
    "wizards of the coast",
    "dungeons & dragons",
)


def _homebrew_class_id(path: str) -> tuple[str, str]:
    """URL-слаг страницы хоумбрю-класса → (class_id, url_slug)."""
    raw = path.strip("/").split("/")[-1]
    slug = re.sub(r"^\d+-", "", raw).replace("_", "-").strip("-")
    return f"class_{slug.replace('-', '_')}", slug


def parse_feature_table(page: str) -> tuple[list[dict], bool]:
    """Таблица умений класса по уровням из HTML-таблицы dnd.su.

    Возвращает (feature_table[20], complete): записи `{level, features}` для
    каждого уровня 1..20. Ищется таблица с заголовком «Уровень» и строками
    уровней (вторая ячейка — бонус мастерства вида `+2`); подзаголовочные
    строки вроде «1 | 2 | 3 | 4 | 5» (уровни ячеек магуса) отбрасываются.
    """
    fallback = [{"level": level, "features": []} for level in range(1, 21)]
    chosen_rows: list[list[str]] | None = None
    chosen_features_index = -1
    for table_html in re.findall(r"<table[\s\S]*?</table>", page):
        rows: list[list[str]] = []
        for tr in re.findall(r"<tr[\s\S]*?</tr>", table_html):
            cells = [
                one_line(strip_tags(cell))
                for cell in re.findall(r"<t[dh][^>]*>([\s\S]*?)</t[dh]>", tr)
            ]
            if cells:
                rows.append(cells)
        if not rows:
            continue
        header_text = " ".join(rows[0])
        if "Уровень" not in header_text:
            continue
        features_index = -1
        for index, cell in enumerate(rows[0]):
            if "Умения" in cell:
                features_index = index
                break
        if features_index < 0:
            continue
        level_rows: list[list[str]] = []
        for row in rows[1:]:
            if len(row) < 2:
                continue
            if not re.fullmatch(r"\d{1,2}", row[0].strip()):
                continue
            level_no = int(row[0].strip())
            if level_no < 1 or level_no > 20:
                continue
            if not re.match(r"^\+\s*\d+", row[1].strip()):
                continue
            level_rows.append(row)
        if len(level_rows) >= 1:
            chosen_rows = level_rows
            chosen_features_index = features_index
            break
    if chosen_rows is None:
        return fallback, False
    table = [{"level": level, "features": []} for level in range(1, 21)]
    seen_levels: set[int] = set()
    for row in chosen_rows:
        level_no = int(row[0].strip())
        if level_no in seen_levels:
            continue
        seen_levels.add(level_no)
        raw_features = (
            row[chosen_features_index]
            if chosen_features_index < len(row)
            else ""
        )
        raw_features = raw_features.strip(" .")
        features: list[str] = []
        if raw_features and raw_features not in ("—", "-", "–"):
            for part in re.split(r"\s*,\s*", raw_features):
                name = one_line(part).strip(" .;")
                if name and name not in features:
                    features.append(name)
        table[level_no - 1] = {"level": level_no, "features": features}
    complete = len(seen_levels) == 20
    return table, complete


def parse_homebrew_proficiencies(flat: str) -> list[str]:
    """Владения хоумбрю-класса (доспехи/оружие/щиты) из блока «ВЛАДЕНИЕ»."""
    prof: list[str] = []
    armor_match = re.search(r"Доспехи\s*:\s*(.*?)(?=\s*Оружие\s*:|\s*Инструменты\s*:|\s*Спасброски\s*:|\n|$)", flat)
    armor_text = (armor_match.group(1) if armor_match else "").lower()
    if "все доспех" in armor_text:
        prof.extend(["armor_light", "armor_medium", "armor_heavy"])
    else:
        if "лёгк" in armor_text or "легк" in armor_text:
            prof.append("armor_light")
        if "средн" in armor_text:
            prof.append("armor_medium")
        if "тяж" in armor_text:
            prof.append("armor_heavy")
    if "щит" in armor_text:
        prof.append("shield")
    weapon_match = re.search(r"Оружие\s*:\s*(.*?)(?=\s*Инструменты\s*:|\s*Спасброски\s*:|\n|$)", flat)
    weapon_text = (weapon_match.group(1) if weapon_match else "").lower()
    if "прост" in weapon_text:
        prof.append("weapons_simple")
    martial_markers = (
        "воинск", "маршальск", "длинные мечи", "короткие мечи", "рапиры",
        "длинные луки", "короткие луки", "ручные арбалеты", "скимитар",
        "боевые молоты", "древковое", "секир", "двуручн", "алебард", "глеф",
    )
    if any(marker in weapon_text for marker in martial_markers):
        prof.append("weapons_martial")
    return list(dict.fromkeys(prof))


def parse_homebrew_equipment(page: str, hits_region: str = "") -> str:
    """Строка снаряжения из блока «СНАРЯЖЕНИЕ» (краткая выдержка).

    Основной путь — HTML-список `<ul>` сразу после заголовка «СНАРЯЖЕНИЕ»
    (обрывается на `</ul>`; описание инструментов в `additionalInfo` и
    следующие классовые умения не попадают). Если списка нет — плоский
    fallback с отсечением по строке «N-й уровень, ...».
    """
    index = page.find("СНАРЯЖЕНИЕ")
    if index >= 0:
        segment = page[index: index + 8000]
        ul_match = re.search(r"<ul[^>]*>([\s\S]*?)</ul>", segment)
        if ul_match:
            items: list[str] = []
            for li_html in re.findall(r"<li[^>]*>([\s\S]*?)</li>", ul_match.group(1)):
                text = one_line(strip_tags(li_html)).strip(" .;")
                if text:
                    items.append(text)
            tail = segment[ul_match.end():]
            add_idx = tail.find('class="additionalInfo"')
            if add_idx >= 0:
                tail = tail[:add_idx]
            next_heading = re.search(r"<h[23][^>]*>", tail)
            if next_heading:
                tail = tail[:next_heading.start()]
            for paragraph_html in re.findall(r"<p[^>]*>([\s\S]*?)</p>", tail)[:2]:
                text = one_line(strip_tags(paragraph_html)).strip()
                lower = text.lower()
                if text and ("альтернатив" in lower or "откажетесь" in lower):
                    items.append(text)
            if items:
                return clip(" • ".join(items), 700)
    if not hits_region:
        if index < 0:
            return ""
        hits_region = strip_tags(page[max(0, index - 200): index + 4000])
    index = hits_region.find("СНАРЯЖЕНИЕ")
    if index < 0:
        return ""
    text = hits_region[index + len("СНАРЯЖЕНИЕ"):]
    cut = re.search(r"\n[^\n]{1,80}\n\s*\d+\s*[-–]?й?\s*уровень\s*,", text)
    if cut:
        text = text[:cut.start()]
    else:
        cut = re.search(r"\n\s*\d+\s*[-–]?й?\s*уровень\s*,", text)
        if cut:
            text = text[:cut.start()]
    lines = [one_line(line).strip(" .") for line in text.split("\n")]
    lines = [line for line in lines if line and line not in ("—", "-")]
    return clip(" • ".join(lines), 700)


def parse_homebrew_description(page: str) -> str:
    """Краткое описание класса: первый содержательный абзац после card-title
    (без дисклеймеров издательства и навигационного меню)."""
    title_match = re.search(
        r'<h2[^>]*class=["\'][^"\']*card-title[^"\']*["\'][^>]*>([\s\S]*?)</h2>',
        page,
    )
    start = title_match.end() if title_match else 0
    window = page[start:start + 18000]
    for paragraph_html in re.findall(r"<p[^>]*>([\s\S]*?)</p>", window):
        text = one_line(strip_tags(paragraph_html)).strip()
        lower = text.lower()
        if len(text) < 60 or len(text) > 1200:
            continue
        if any(marker in lower for marker in HOMEBREW_DISCLAIMER_MARKERS):
            continue
        if "классовые умения" in lower and len(text) < 400:
            continue
        if text.count(" ") < 8:
            continue
        return clip(text, 900)
    return ""


def parse_homebrew_classes(
    cache: Cache,
    hb_paths: list[str],
    base: list[dict],
    ru_skills: dict[str, str],
) -> tuple[list[dict], dict[str, str]]:
    """Парсит /homebrew/class/* в записи каталога classes.

    Возвращает (entries, path→class_id). Поля: название, hit die, спасброски,
    навыки (выбор), владения, снаряжение, таблица умений по уровням, теги
    `dndsu` + `homebrew`, `source_url`; для играбельных классов из
    HOMEBREW_PLAYABLE добавляются ability_ids и (кастерам) spellcasting_ability
    + spell_ids.
    """
    imported: list[dict] = []
    path_to_class: dict[str, str] = {}
    base_ids = existing_ids(base)
    stats = {
        "pages": len(hb_paths),
        "imported": 0,
        "source_collisions": 0,
        "parse_failed": 0,
        "empty_title": 0,
        "feature_table_complete": 0,
        "feature_table_incomplete": 0,
        "saves_fallback": 0,
        "skills_fallback": 0,
    }
    for path in hb_paths:
        page = cache.get(path)
        if not page:
            stats["parse_failed"] += 1
            continue
        class_id, url_slug = _homebrew_class_id(path)
        class_name = ""
        name_en = ""
        title_match = re.search(
            r'<h2[^>]*class=["\'][^"\']*card-title[^"\']*["\'][^>]*>([\s\S]*?)</h2>',
            page,
        )
        if title_match:
            class_name, name_en = split_title(strip_tags(title_match.group(1)))
        if not class_name:
            h1_match = re.search(
                r"<h1[^>]*class=['\"]center-page_title['\"][^>]*>\s*<a[^>]*>([\s\S]*?)</a>",
                page,
            )
            if h1_match:
                class_name = one_line(strip_tags(h1_match.group(1)))
        if not class_name:
            stats["empty_title"] += 1
            continue
        class_name = one_line(class_name).strip(" .")
        if class_id in base_ids:
            stats["source_collisions"] += 1
            path_to_class[path] = class_id
            continue
        # Контент статьи: от заголовка страницы до комментариев.
        start = page.find("center-page_title")
        if start < 0:
            start = 0
        end = page.find("comments-block", start)
        if end < 0:
            end = page.find("</main>", start)
        if end < 0:
            end = len(page)
        article = re.sub(r"<script[\s\S]*?</script>", " ", page[start:end], flags=re.I)
        article = re.sub(r"<style[\s\S]*?</style>", " ", article, flags=re.I)
        flat = strip_tags(article)
        hit_match = re.search(r"Кость\s*[Хх]итов\s*:?\s*1\s*[кk]\s*(\d+)", flat)
        hit_sides = int(hit_match.group(1)) if hit_match else 0
        if hit_sides not in (6, 8, 10, 12):
            hit_sides = HOMEBREW_HIT_DIE.get(url_slug, 0)
        if not hit_sides:
            stats["parse_failed"] += 1
            continue
        hit_die = f"1d{hit_sides}"
        # Регион блока «Хиты/владение/снаряжение» — от строки «Кость хитов».
        if hit_match:
            hits_region = flat[hit_match.start(): hit_match.start() + 2600]
        else:
            hits_region = flat[:2600]
        saves_match = re.search(
            r"Спасброски\s*:\s*([^\n]+?)(?=\s*Навыки\s*:|\n|$)",
            hits_region,
        )
        saves: list[str] = []
        if saves_match:
            for part in re.split(r"\s*[,;]\s*|\s+и\s+", saves_match.group(1)):
                key = part.strip().strip(".").lower()
                if key in ABILITY_MAP:
                    saves.append(ABILITY_MAP[key])
        saves = list(dict.fromkeys(saves))[:2]
        if not saves:
            stats["saves_fallback"] += 1
            saves = list(HOMEBREW_SAVE_FALLBACK.get(url_slug, ["STR", "CON"]))
        skills_match = re.search(
            r"Навыки\s*:\s*([^\n]+)",
            hits_region,
        )
        skills_text = skills_match.group(1) if skills_match else ""
        choose = 2
        choose_match = re.search(
            r"Выберите\s+(один|одну|два|две|три|четыре|пять|шесть|\d+)",
            skills_text,
            flags=re.I,
        )
        if choose_match:
            word = choose_match.group(1).lower()
            choose = {
                "один": 1, "одну": 1, "два": 2, "две": 2, "три": 3,
                "четыре": 4, "пять": 5, "шесть": 6,
            }.get(word, 2)
            if word.isdigit():
                choose = max(1, min(6, int(word)))
        table, table_complete = parse_feature_table(page)
        if table_complete:
            stats["feature_table_complete"] += 1
        else:
            stats["feature_table_incomplete"] += 1
        description = parse_homebrew_description(page)
        if not description:
            description = (
                "Хоумбрю-класс «%s» (dnd.su, раздел «Классы Homebrew»): "
                "кость хитов %s." % (class_name, hit_die)
            )
        entry: dict = {
            "id": class_id,
            "name": class_name,
            "description": description,
            "hit_die": hit_die,
            "saving_throws": saves,
            "_skills_text": skills_text,
            "_choose": choose,
            "proficiencies": parse_homebrew_proficiencies(hits_region),
            "starting_equipment": parse_homebrew_equipment(page, hits_region),
            "feature_table": table,
            "spell_ids": [],
            "ability_ids": [],
            "source_url": BASE_URL + path,
            "tags": [TAG, HOMEBREW_TAG],
        }
        adaptation = HOMEBREW_CLASS_ADAPTATIONS.get(class_id)
        if adaptation:
            entry["adaptation"] = adaptation
        playable = HOMEBREW_PLAYABLE.get(class_id)
        if playable:
            entry["ability_ids"] = list(playable.get("ability_ids", []))
            casting = playable.get("spellcasting_ability")
            if casting:
                entry["spellcasting_ability"] = casting
                entry["spell_ids"] = sorted(set(playable.get("spell_ids", [])))
        lower_skills_text = skills_text.lower()
        if not any(name and name in lower_skills_text for name in ru_skills):
            stats["skills_fallback"] += 1
        resolve_skill_options([entry], ru_skills)
        imported.append(entry)
        path_to_class[path] = class_id
        stats["imported"] += 1
    IMPORT_STATS["homebrew_classes"] = stats
    return imported, path_to_class


HOMEBREW_SUBCLASS_SKIP_LABEL_PREFIXES = (
    "список", "варианты", "использование", "чудовищные", "псионические",
    "опьянение", "чертежи", "пайки", "руны", "о рунах",
)


def parse_homebrew_subclasses(
    cache: Cache,
    hb_paths: list[str],
    base: list[dict],
    path_to_class: dict[str, str],
    class_names: dict[str, str],
) -> list[dict]:
    """Подклассы (архетипы/ордена/традиции) хоумбрю-классов из меню страниц."""
    base_by_id = {e["id"]: e for e in base}
    imported: list[dict] = []
    used_ids: set[str] = set(base_by_id.keys())
    stats = {
        "pages": len(hb_paths),
        "imported": 0,
        "skipped_entries": 0,
        "empty_title": 0,
        "parse_failed": 0,
    }
    for path in hb_paths:
        page = cache.get(path)
        if not page:
            stats["parse_failed"] += 1
            continue
        class_id = path_to_class.get(path)
        if not class_id:
            stats["parse_failed"] += 1
            continue
        class_short = class_id[len("class_"):]
        class_name = class_names.get(class_id, class_id)
        seen_menu: set[tuple[str, str]] = set()
        for match in re.finditer(
            r"<li[^>]*data-parent=['\"]([^'\"]+)['\"][^>]*>\s*<a href=['\"]#([^'\"]+)['\"][^>]*>([\s\S]*?)</a>",
            page,
        ):
            parent, anchor, label_html = match.group(1), match.group(2), match.group(3)
            if (parent, anchor) in seen_menu:
                continue
            seen_menu.add((parent, anchor))
            label = one_line(strip_tags(label_html)).strip()
            parent_lower = parent.lower()
            anchor_lower = anchor.lower()
            label_lower = label.lower()
            if not label:
                stats["skipped_entries"] += 1
                continue
            if parent_lower in ("class-features", "class_features") or anchor_lower == parent_lower:
                stats["skipped_entries"] += 1
                continue
            if parent_lower.startswith("dopolnitelnye") or "variant" in anchor_lower:
                stats["skipped_entries"] += 1
                continue
            if anchor_lower.startswith(("feature.", "ua.", "hb.", "mhh.", "unofficial")):
                stats["skipped_entries"] += 1
                continue
            if any(label_lower.startswith(prefix) for prefix in HOMEBREW_SUBCLASS_SKIP_LABEL_PREFIXES):
                stats["skipped_entries"] += 1
                continue
            if "список" in label_lower or "варианты" in label_lower or "использование" in label_lower:
                stats["skipped_entries"] += 1
                continue
            anchor_tail = anchor.split(".")[-1]
            slug_part = slugify(anchor_tail)
            if not slug_part:
                slug_part = slugify(label)
            if not slug_part:
                slug_part = "option"
            sub_id = f"subclass_{class_short}_{slug_part}"
            suffix = 2
            while sub_id in used_ids:
                sub_id = f"subclass_{class_short}_{slug_part}_{suffix}"
                suffix += 1
            used_ids.add(sub_id)
            entry = {
                "id": sub_id,
                "name": label,
                "description": (
                    "Хоумбрю-подкласс класса «%s» (dnd.su, раздел «Классы Homebrew»)."
                    % class_name
                ),
                "class_id": class_id,
                "ability_ids": [],
                "source_url": "%s%s#%s" % (BASE_URL, path, anchor),
                "tags": [TAG, HOMEBREW_TAG],
            }
            imported.append(entry)
            stats["imported"] += 1
    IMPORT_STATS["homebrew_subclasses"] = stats
    return imported


# ----------------------------- progression slots -----------------------------

FULL_CASTER_SLOTS = {
    0: {}, 1: {1: 2}, 2: {1: 3}, 3: {1: 4, 2: 2}, 4: {1: 4, 2: 3}, 5: {1: 4, 2: 3, 3: 2},
    6: {1: 4, 2: 3, 3: 3}, 7: {1: 4, 2: 3, 3: 3, 4: 1}, 8: {1: 4, 2: 3, 3: 3, 4: 2},
    9: {1: 4, 2: 3, 3: 3, 4: 3, 5: 1}, 10: {1: 4, 2: 3, 3: 3, 4: 3, 5: 2},
    11: {1: 4, 2: 3, 3: 3, 4: 3, 5: 2, 6: 1}, 12: {1: 4, 2: 3, 3: 3, 4: 3, 5: 2, 6: 1},
    13: {1: 4, 2: 3, 3: 3, 4: 3, 5: 2, 6: 1, 7: 1},
    14: {1: 4, 2: 3, 3: 3, 4: 3, 5: 2, 6: 1, 7: 1},
    15: {1: 4, 2: 3, 3: 3, 4: 3, 5: 2, 6: 1, 7: 1, 8: 1},
    16: {1: 4, 2: 3, 3: 3, 4: 3, 5: 2, 6: 1, 7: 1, 8: 1},
    17: {1: 4, 2: 3, 3: 3, 4: 3, 5: 2, 6: 1, 7: 1, 8: 1, 9: 1},
    18: {1: 4, 2: 3, 3: 3, 4: 3, 5: 3, 6: 1, 7: 1, 8: 1, 9: 1},
    19: {1: 4, 2: 3, 3: 3, 4: 3, 5: 3, 6: 2, 7: 1, 8: 1, 9: 1},
    20: {1: 4, 2: 3, 3: 3, 4: 3, 5: 3, 6: 2, 7: 2, 8: 1, 9: 1},
}


def spell_slots_for_model(level: int, model: str | None) -> dict[str, int]:
    if not model:
        return {}
    if model == "full":
        return {str(k): v for k, v in FULL_CASTER_SLOTS.get(level, {}).items()}
    if model in ("half", "half_up"):
        # paladin/ranger получают колдовство со 2 уровня (half, вверх);
        # artificer — с 1 уровня (Tasha), эффективный уровень = ceil(level/2)
        if model == "half" and level < 2:
            return {}
        effective = max(0, min(20, (level + 1) // 2))
        return {str(k): v for k, v in FULL_CASTER_SLOTS.get(effective, {}).items()}
    if model == "pact":
        table = {
            1: {1: 1}, 2: {1: 2}, 3: {2: 2}, 4: {2: 2}, 5: {3: 2}, 6: {3: 2}, 7: {4: 2},
            8: {4: 2}, 9: {5: 2}, 10: {5: 2}, 11: {5: 3}, 12: {5: 3}, 13: {5: 3}, 14: {5: 3},
            15: {5: 3}, 16: {5: 3}, 17: {5: 4}, 18: {5: 4}, 19: {5: 4}, 20: {5: 4},
        }
        return {str(k): v for k, v in table.get(level, {}).items()}
    return {}


def extend_progression(output_dir: Path, base_progression: dict, class_entries: list[dict], class_slug: dict[str, str]) -> dict:
    progression = json.loads(json.dumps(base_progression))
    levels = progression["levels"]
    # original adapted caster classes stay as-is
    original_slots = {level["level"]: level["spell_slots"] for level in levels}
    caster_models: dict[str, str] = {}
    for entry in class_entries:
        class_id = entry["id"]
        if "spellcasting_ability" not in entry:
            continue
        url_slug = class_id[len("class_"):].replace("_", "-")
        model = CLASS_SLOT_MODEL.get(url_slug)
        original_models = {"class_mage": "full", "class_support": "full"}
        if class_id in original_models:
            model = original_models[class_id]
        if not model:
            model = "full"
        caster_models[class_id] = model
    for level_entry in levels:
        level_no = int(level_entry["level"])
        old_slots = original_slots.get(level_no, {})
        # убрать устаревшие ключи не-кастеров (идемпотентность пересборки)
        slots = {key: value for key, value in old_slots.items() if key in caster_models}
        for class_id, model in caster_models.items():
            if class_id in ("class_mage", "class_support") and class_id in slots:
                continue
            slots[class_id] = spell_slots_for_model(level_no, model)
        level_entry["spell_slots"] = slots
    progression["levels"] = levels
    return progression


# ----------------------------- merge & output -----------------------------

def merge_entries(base: list[dict], imported: list[dict]) -> list[dict]:
    merged = list(base)
    seen = {str(e.get("id")) for e in merged}
    for entry in imported:
        if entry["id"] in seen:
            continue
        merged.append(entry)
        seen.add(entry["id"])
    return merged


def _stage(label: str, fn, *args):
    started = time.time()
    result = fn(*args)
    print(f"[dndsu_import] {label}: {time.time() - started:.1f}s", file=sys.stderr, flush=True)
    return result


def build(output_dir: Path, cache: Cache, allow_network: bool, snapshot_date: str = FETCHED_AT) -> dict[str, bytes]:
    started = time.time()
    IMPORT_STATS.clear()
    hb_paths = _stage("homebrew/discover", discover_homebrew_class_paths, cache)
    _stage("homebrew/fetch", cache.get_many_polite, hb_paths)
    if cache.errors:
        raise RuntimeError("; ".join(cache.errors[:5]))
    paths = discover_paths(cache)
    if cache.errors:
        raise RuntimeError("; ".join(cache.errors[:5]))
    cache.get_many(paths)
    if cache.errors:
        raise RuntimeError("; ".join(cache.errors[:5]))
    paths = sorted(set(paths + hb_paths))
    print(f"[dndsu_import] cache/discover: {time.time() - started:.1f}s ({len(paths)} pages, {len(hb_paths)} homebrew classes)", file=sys.stderr, flush=True)
    ru_skills, tip_skills = base_skill_map(output_dir)
    RU_SKILL_CACHE.clear()
    RU_SKILL_CACHE.update(ru_skills)
    bases = {name: base_entries(output_dir / f"{name}.json", name) for name in MERGE_CATALOGS}
    class_base = bases["classes"]
    class_entries, class_ru, class_slug = _stage("classes", parse_classes, cache, paths, class_base)
    resolve_skill_options(class_entries, ru_skills)
    imported_classes = [e for e in class_entries if e["id"] not in existing_ids(class_base)]
    spell_imported, class_spell_ids = _stage("spells", parse_spells, cache, paths, bases["spells"], class_ru, class_slug)
    # apply spell lists to new classes
    for entry in class_entries:
        if "spellcasting_ability" in entry:
            entry["spell_ids"] = sorted(set(class_spell_ids.get(entry["id"], [])))
            if not entry["spell_ids"]:
                # адаптация: у справочного класса нет распознанного списка заклинаний
                # (например, sidekick-заклинатель) — не помечаем его кастером,
                # иначе пара spell_ids/spellcasting_ability невалидна.
                entry.pop("spellcasting_ability", None)
    imported_subclasses = _stage("subclasses", parse_subclasses, cache, paths, bases["subclasses"], class_slug)
    hb_classes, hb_path_to_class = _stage(
        "homebrew_classes", parse_homebrew_classes, cache, hb_paths, class_base, ru_skills
    )
    if hb_paths:
        hb_stats = IMPORT_STATS.get("homebrew_classes", {})
        if (
            hb_stats.get("parse_failed", 0)
            or hb_stats.get("empty_title", 0)
            or hb_stats.get("feature_table_incomplete", 0)
            or hb_stats.get("skills_fallback", 0)
        ):
            raise RuntimeError(
                "homebrew class parsing incomplete: %s"
                % json.dumps(hb_stats, ensure_ascii=False)
            )
        for hb_entry in hb_classes:
            if not hb_entry.get("starting_equipment"):
                raise RuntimeError(
                    "homebrew class %s has empty starting_equipment" % hb_entry["id"]
                )
            table = hb_entry.get("feature_table", [])
            if len(table) != 20 or not any(row.get("features") for row in table):
                raise RuntimeError(
                    "homebrew class %s has incomplete feature_table" % hb_entry["id"]
                )
            options = (hb_entry.get("skill_choices") or {}).get("options") or []
            if not options:
                raise RuntimeError(
                    "homebrew class %s has no skill options" % hb_entry["id"]
                )
    final_spell_ids = {str(e.get("id")) for e in bases["spells"]} | {str(e.get("id")) for e in spell_imported}
    for hb_entry in hb_classes:
        unknown_spells = [sid for sid in hb_entry.get("spell_ids", []) if sid not in final_spell_ids]
        if unknown_spells:
            raise RuntimeError(
                "homebrew class %s references unknown spells: %s"
                % (hb_entry["id"], ", ".join(unknown_spells))
            )
    hb_class_names = {str(e["id"]): str(e["name"]) for e in hb_classes}
    hb_subclasses = _stage(
        "homebrew_subclasses", parse_homebrew_subclasses, cache, hb_paths,
        bases["subclasses"], hb_path_to_class, hb_class_names,
    )
    imported_races = _stage("races", parse_races, cache, paths, bases["races"], ru_skills)
    imported_backgrounds = _stage("backgrounds", parse_backgrounds, cache, paths, bases["backgrounds"], ru_skills, tip_skills)
    imported_feats = _stage("feats", parse_feats, cache, paths, bases["feats"])
    imported_monsters = _stage("monsters", parse_monsters, cache, paths, bases["monsters"])
    imported_items = _stage("items", parse_items, cache, paths, bases["items"])
    imported_conditions = _stage("conditions", parse_conditions, cache, bases["conditions"])

    final_entries: dict[str, list[dict]] = {}
    final_entries["abilities"] = load_json(output_dir / "abilities.json")["entries"]
    final_entries["skills"] = load_json(output_dir / "skills.json")["entries"]
    final_entries["class_abilities"] = base_entries(output_dir / "class_abilities.json", "class_abilities")
    final_entries["races"] = merge_entries(bases["races"], imported_races)
    final_entries["classes"] = merge_entries(bases["classes"], imported_classes + hb_classes)
    final_entries["subclasses"] = merge_entries(bases["subclasses"], imported_subclasses + hb_subclasses)
    final_entries["backgrounds"] = merge_entries(bases["backgrounds"], imported_backgrounds)
    final_entries["spells"] = merge_entries(bases["spells"], spell_imported)
    final_entries["items"] = merge_entries(bases["items"], imported_items)
    final_entries["monsters"] = merge_entries(bases["monsters"], imported_monsters)
    final_entries["conditions"] = merge_entries(bases["conditions"], imported_conditions)
    final_entries["feats"] = merge_entries(bases["feats"], imported_feats)

    files: dict[str, bytes] = {}
    catalog_summaries = []
    for catalog in CATALOG_ORDER:
        if catalog == "progression":
            base_prog = json.loads((output_dir / "progression.json").read_text(encoding="utf-8"))
            catalog_payload = extend_progression(output_dir, base_prog, final_entries["classes"], class_slug)
            count = len(catalog_payload["levels"])
        else:
            catalog_payload = {
                "schema_version": 1,
                "catalog": catalog,
                "entries": final_entries[catalog],
            }
            count = len(final_entries[catalog])
        raw = (json.dumps(catalog_payload, ensure_ascii=False, indent=2) + "\n").encode("utf-8")
        files[f"{catalog}.json"] = raw
        catalog_summaries.append({
            "catalog": catalog,
            "file": f"{catalog}.json",
            "schema_version": 1,
            "entry_count": count,
            "sha256": hashlib.sha256(raw).hexdigest(),
        })
    previous_manifest = load_json(output_dir / "manifest.json")
    previous_sources = list(previous_manifest.get("sources", []))
    # keep DND_Master_AI + RealmAI; заново добавляем источники dnd.su (официальный
    # и homebrew) в стабильном порядке, чтобы пересборка была идемпотентной.
    existing_dndsu = [s for s in previous_sources if s.get("name") == "dnd.su"]
    existing_hb = [s for s in previous_sources if s.get("name") == "dnd.su homebrew"]
    sources = [
        s for s in previous_sources
        if s.get("name") not in ("dnd.su", "dnd.su homebrew")
    ]
    dndsu_source = existing_dndsu[0] if existing_dndsu else {
        "name": "dnd.su",
        "repository": "https://dnd.su",
    }
    dndsu_source["rights"] = (
        "Owner decision 2026-12-31: the owner explicitly authorized taking all "
        "information from https://dnd.su as a reference source for the project. "
        "Official reference pages were imported offline by tools/dndsu_import.py and "
        "adapted into the INFINITE TOWER catalog schema; descriptions are abridged "
        "reference excerpts up to 700-1500 characters; not a runtime dependency; "
        "third-party rights/attribution remain with their respective holders."
    )
    dndsu_source["commit"] = f"snapshot-{snapshot_date}"
    sources.append(dndsu_source)
    hb_source = existing_hb[0] if existing_hb else {
        "name": "dnd.su homebrew",
        "repository": "https://dnd.su/homebrew/class/",
    }
    hb_source["repository"] = "https://dnd.su/homebrew/class/"
    hb_source["rights"] = (
        "Owner decision 2026-12-31: https://dnd.su is allowed as a reference source. "
        "Homebrew class pages (/homebrew/class/..., 15 classes and their subclasses) "
        "were imported offline by tools/dndsu_import.py with polite sequential "
        "crawling (>=1s pause, cache outside the repository) and adapted into the "
        "INFINITE TOWER catalog schema; descriptions are short reference excerpts; "
        "not a runtime dependency; third-party rights/attribution remain with their "
        "respective holders (homebrew authors are credited on the source pages)."
    )
    hb_source["commit"] = f"snapshot-{snapshot_date}"
    sources.append(hb_source)
    manifest = {
        "schema_version": 1,
        "content_version": "2.1.0",
        "generated_by": "tools/dndsu_import.py (base: tools/dnd_convert.py)",
        "sources": sources,
        "catalogs": catalog_summaries,
    }
    files["manifest.json"] = (json.dumps(manifest, ensure_ascii=False, indent=2) + "\n").encode("utf-8")
    report = {
        "imported": {
            "classes": len(imported_classes),
            "subclasses": len(imported_subclasses),
            "races": len(imported_races),
            "backgrounds": len(imported_backgrounds),
            "spells": len(spell_imported),
            "items": len(imported_items),
            "monsters": len(imported_monsters),
            "conditions": len(imported_conditions),
            "feats": len(imported_feats),
            "homebrew_classes": len(hb_classes),
            "homebrew_subclasses": len(hb_subclasses),
        },
        "total": {name: len(final_entries[name]) for name in final_entries},
        "stats": {key: dict(value) if isinstance(value, dict) else value for key, value in IMPORT_STATS.items()},
    }
    return {"files": files, "report": report}


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--cache-dir", required=True, help="Directory with cached dnd.su HTML pages")
    parser.add_argument("--output", default=str(Path(__file__).resolve().parent.parent / "data" / "rpg"))
    parser.add_argument("--check", action="store_true", help="Do not write; fail if output differs")
    parser.add_argument("--no-network", action="store_true", help="Never fetch; use cache only")
    parser.add_argument("--snapshot-date", default=FETCHED_AT, help="Snapshot date recorded in manifest (default: 2026-12-31)")
    args = parser.parse_args(argv)
    output_dir = Path(args.output)
    cache = Cache(Path(args.cache_dir), allow_network=not args.no_network)
    try:
        result = build(output_dir, cache, allow_network=not args.no_network, snapshot_date=args.snapshot_date)
    except Exception as exc:
        print(f"error: {exc}", file=sys.stderr)
        return 2
    files = result["files"]
    report = result["report"]
    print("imported:", json.dumps(report["imported"], ensure_ascii=False))
    print("total:", json.dumps(report["total"], ensure_ascii=False))
    print("stats:", json.dumps(report.get("stats", {}), ensure_ascii=False))
    if args.check:
        mismatches = []
        for name, raw in sorted(files.items()):
            path = output_dir / name
            if not path.is_file() or path.read_bytes() != raw:
                mismatches.append(name)
        if output_dir.is_dir():
            for path in sorted(output_dir.glob("*.json")):
                if path.name not in files:
                    mismatches.append(f"extra:{path.name}")
        if mismatches:
            print("output is out of date: " + ", ".join(mismatches), file=sys.stderr)
            return 1
        print(f"catalogs up to date ({len(files)} files)")
        return 0
    output_dir.mkdir(parents=True, exist_ok=True)
    for name, raw in sorted(files.items()):
        (output_dir / name).write_bytes(raw)
    print(f"wrote {len(files)} files to {output_dir}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
