import hashlib
import json
import sys
sys.dont_write_bytecode = True
import tempfile
import unittest
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
TOOLS_DIR = REPO_ROOT / "tools"
sys.path.insert(0, str(TOOLS_DIR))
import dndsu_import as imp  # noqa: E402

FIXTURES = REPO_ROOT / "tests" / "fixtures" / "homebrew"


def _put(cache_dir: Path, path: str, content: str) -> None:
    key = hashlib.sha256(path.encode("utf-8")).hexdigest()[:24] + ".html"
    (cache_dir / key).write_text(content, encoding="utf-8")


class HomebrewParserFixtureTests(unittest.TestCase):
    def setUp(self) -> None:
        self._tmp = tempfile.TemporaryDirectory()
        self.cache_dir = Path(self._tmp.name)
        _put(self.cache_dir, "/homebrew/class/", (FIXTURES / "homebrew_class_listing.html").read_text(encoding="utf-8"))
        _put(self.cache_dir, "/homebrew/class/901-alchemist/", (FIXTURES / "homebrew_class_alchemist.html").read_text(encoding="utf-8"))
        _put(self.cache_dir, "/homebrew/class/902-shaman/", (FIXTURES / "homebrew_class_shaman.html").read_text(encoding="utf-8"))
        _put(self.cache_dir, "/homebrew/class/903-broken/", (FIXTURES / "homebrew_class_broken.html").read_text(encoding="utf-8"))
        self.cache = imp.Cache(self.cache_dir, allow_network=False)
        self.output_dir = REPO_ROOT / "data" / "rpg"
        self.ru_skills, _tips = imp.base_skill_map(self.output_dir)
        self.paths = imp.discover_homebrew_class_paths(self.cache)

    def tearDown(self) -> None:
        self._tmp.cleanup()

    def _parse_classes(self, paths):
        base = imp.base_entries(self.output_dir / "classes.json", "classes")
        return imp.parse_homebrew_classes(self.cache, paths, base, self.ru_skills)

    def test_discover_listing_offline(self):
        self.assertEqual(
            self.paths,
            ["/homebrew/class/901-alchemist/", "/homebrew/class/902-shaman/"],
        )
        self.assertEqual(self.cache.errors, [])

    def test_discover_missing_listing_reports_cache_miss(self):
        with tempfile.TemporaryDirectory() as empty:
            cache = imp.Cache(Path(empty), allow_network=False)
            self.assertEqual(imp.discover_homebrew_class_paths(cache), [])
            self.assertTrue(any("cache miss: /homebrew/class/" in e for e in cache.errors))

    def test_parse_homebrew_classes(self):
        entries, mapping = self._parse_classes(self.paths)
        self.assertEqual(len(entries), 2)
        by_id = {e["id"]: e for e in entries}
        self.assertNotIn("adaptation", by_id["class_alchemist"])
        self.assertEqual(mapping["/homebrew/class/901-alchemist/"], "class_alchemist")
        alch = by_id["class_alchemist"]
        self.assertEqual(alch["name"], "Алхимик")
        self.assertEqual(alch["hit_die"], "1d6")
        self.assertEqual(alch["saving_throws"], ["DEX", "INT"])
        self.assertIn("armor_light", alch["proficiencies"])
        self.assertIn("weapons_simple", alch["proficiencies"])
        self.assertEqual(alch["skill_choices"]["choose"], 3)
        for skill in ("skill_perception", "skill_survival", "skill_history", "skill_arcana", "skill_medicine", "skill_nature"):
            self.assertIn(skill, alch["skill_choices"]["options"])
        self.assertIn("Кожаный доспех", alch["starting_equipment"])
        self.assertIn("кинжал", alch["starting_equipment"].lower())
        self.assertNotIn("Классовое умение", alch["starting_equipment"])
        self.assertNotIn("Описание инструментов", alch["starting_equipment"])
        self.assertNotIn("Инструменты", alch["starting_equipment"])
        self.assertEqual(imp.IMPORT_STATS["homebrew_classes"]["skills_fallback"], 0)
        self.assertEqual(imp.IMPORT_STATS["homebrew_classes"]["feature_table_complete"], 2)
        self.assertEqual(alch["tags"], ["dndsu", "homebrew"])
        self.assertEqual(alch["source_url"], "https://dnd.su/homebrew/class/901-alchemist/")
        self.assertEqual(alch["ability_ids"], ["ability_alchemist_acid_bomb", "ability_alchemist_healing_salve"])
        self.assertNotIn("spellcasting_ability", alch)
        self.assertEqual(alch["spell_ids"], [])
        self.assertEqual(len(alch["feature_table"]), 20)
        self.assertEqual([row["level"] for row in alch["feature_table"]], list(range(1, 21)))
        self.assertEqual(alch["feature_table"][0]["features"], ["Бомбы", "Естествоиспытатель"])
        self.assertEqual(alch["feature_table"][19]["features"], ["Философский камень"])
        self.assertTrue(alch["description"].startswith("Оригинальное описание"))
        shaman = by_id["class_shaman"]
        self.assertEqual(shaman["name"], "Шаман")
        self.assertEqual(shaman["hit_die"], "1d8")
        self.assertEqual(shaman["saving_throws"], ["WIS", "CHA"])
        self.assertEqual(set(shaman["proficiencies"]), {"armor_light", "shield", "weapons_simple"})
        self.assertEqual(shaman["skill_choices"]["choose"], 2)
        self.assertEqual(shaman["spellcasting_ability"], "WIS")
        self.assertEqual(shaman["ability_ids"], ["ability_shaman_healing_totem", "ability_shaman_spirit_ward"])
        self.assertEqual(
            shaman["spell_ids"],
            sorted([
                "spell_cure_wounds", "spell_entangle", "spell_frostbite",
                "spell_ray_of_frost", "spell_sacred_flame", "spell_thunderwave",
            ]),
        )
        self.assertEqual(imp.IMPORT_STATS["homebrew_classes"]["imported"], 2)

    def test_parse_homebrew_subclasses_filters_and_dedups(self):
        entries, mapping = self._parse_classes(self.paths)
        names = {e["id"]: e["name"] for e in entries}
        base_sub = imp.base_entries(self.output_dir / "subclasses.json", "subclasses")
        subs = imp.parse_homebrew_subclasses(self.cache, self.paths, base_sub, mapping, names)
        ids = [s["id"] for s in subs]
        self.assertEqual(len(ids), len(set(ids)))
        self.assertEqual(
            set(ids),
            {
                "subclass_alchemist_amorist",
                "subclass_alchemist_apotekarij",
                "subclass_shaman_curse_binder",
                "subclass_shaman_wild_heart",
            },
        )
        by_id = {s["id"]: s for s in subs}
        self.assertEqual(by_id["subclass_alchemist_amorist"]["name"], "Аморист")
        self.assertEqual(by_id["subclass_alchemist_amorist"]["class_id"], "class_alchemist")
        self.assertEqual(by_id["subclass_shaman_curse_binder"]["class_id"], "class_shaman")
        self.assertEqual(by_id["subclass_alchemist_amorist"]["tags"], ["dndsu", "homebrew"])
        self.assertTrue(by_id["subclass_alchemist_amorist"]["source_url"].startswith("https://dnd.su/homebrew/class/"))
        self.assertEqual(by_id["subclass_alchemist_amorist"]["ability_ids"], [])
        # Групповые заголовки/списки заклинаний/дубли не попадают в каталог.
        self.assertFalse(any("spisok" in i or "spell" in i for i in ids))
        # Повторный разбор идемпотентен, merge_entries не плодит дублей.
        again = imp.parse_homebrew_subclasses(self.cache, self.paths, base_sub, mapping, names)
        self.assertEqual([s["id"] for s in again], ids)
        merged = imp.merge_entries(base_sub, subs + again)
        self.assertEqual(len(merged), len({e["id"] for e in merged}))
        self.assertEqual(len(merged), len(base_sub) + 4)

    def test_discover_sitemap_fallback_offline(self):
        with tempfile.TemporaryDirectory() as tmp:
            cache_dir = Path(tmp)
            sitemap = (
                "<urlset>"
                "<url><loc>https://dnd.su/homebrew/class/999-test_class/</loc></url>"
                "<url><loc>https://dnd.su/homebrew/class/998-other-class/</loc></url>"
                "<url><loc>https://dnd.su/spells/1-fireball/</loc></url>"
                "</urlset>"
            )
            _put(cache_dir, "/sitemap.xml", sitemap)
            cache = imp.Cache(cache_dir, allow_network=False)
            paths = imp.discover_homebrew_class_paths(cache)
            self.assertEqual(
                paths,
                ["/homebrew/class/998-other-class/", "/homebrew/class/999-test-class/"],
            )
            self.assertFalse(any("/homebrew/class/" in e for e in cache.errors))

    def test_subclass_id_collision_suffix(self):
        with tempfile.TemporaryDirectory() as tmp:
            cache_dir = Path(tmp)
            page_html = (
                "<html><body><ul>"
                '<li data-parent="archetypes"><a href="#foo.bar-baz">Первый</a></li>'
                '<li data-parent="archetypes"><a href="#foo.bar_baz">Второй</a></li>'
                "</ul></body></html>"
            )
            _put(cache_dir, "/homebrew/class/999-test/", page_html)
            cache = imp.Cache(cache_dir, allow_network=False)
            subs = imp.parse_homebrew_subclasses(
                cache, ["/homebrew/class/999-test/"], [],
                {"/homebrew/class/999-test/": "class_test"},
                {"class_test": "Тест"},
            )
            self.assertEqual(
                [s["id"] for s in subs],
                ["subclass_test_bar_baz", "subclass_test_bar_baz_2"],
            )
            self.assertEqual([s["name"] for s in subs], ["Первый", "Второй"])

    def test_negative_malformed_and_missing(self):
        entries, mapping = self._parse_classes(["/homebrew/class/903-broken/"])
        self.assertEqual(entries, [])
        self.assertEqual(mapping, {})
        self.assertEqual(imp.IMPORT_STATS["homebrew_classes"]["parse_failed"], 1)
        with tempfile.TemporaryDirectory() as empty:
            cache = imp.Cache(Path(empty), allow_network=False)
            entries2, mapping2 = imp.parse_homebrew_classes(cache, ["/homebrew/class/999-missing/"], [], self.ru_skills)
            self.assertEqual(entries2, [])
            self.assertEqual(mapping2, {})
            self.assertTrue(any("cache miss: /homebrew/class/999-missing/" in e for e in cache.errors))

    def test_feature_table_incomplete_and_malformed(self):
        table, complete = imp.parse_feature_table("<table><tr><td>Уровень</td><td>Умения</td></tr></table>")
        self.assertFalse(complete)
        self.assertEqual(len(table), 20)
        self.assertEqual(table[0], {"level": 1, "features": []})
        table2, complete2 = imp.parse_feature_table("<p>no table</p>")
        self.assertFalse(complete2)
        self.assertEqual(len(table2), 20)
        # Строки-подзаголовки без бонуса мастерства не считаются уровнями.
        html = "<table><tr><th>Уровень</th><th>Бонус мастерства</th><th>Умения</th></tr>" \
               "<tr><td>1</td><td>2</td><td>3</td></tr>" \
               "<tr><td>1</td><td>+2</td><td>Умение A, Умение B</td></tr></table>"
        table3, complete3 = imp.parse_feature_table(html)
        self.assertFalse(complete3)
        self.assertEqual(table3[0]["features"], ["Умение A", "Умение B"])


class HomebrewRepositoryCatalogTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        rpg = REPO_ROOT / "data" / "rpg"
        cls.classes_root = json.loads((rpg / "classes.json").read_text(encoding="utf-8"))
        cls.subclasses_root = json.loads((rpg / "subclasses.json").read_text(encoding="utf-8"))
        cls.manifest = json.loads((rpg / "manifest.json").read_text(encoding="utf-8"))
        cls.progression = json.loads((rpg / "progression.json").read_text(encoding="utf-8"))
        cls.abilities_root = json.loads((rpg / "class_abilities.json").read_text(encoding="utf-8"))

    def test_counts_and_preserved_ids(self):
        classes = self.classes_root["entries"]
        subclasses = self.subclasses_root["entries"]
        self.assertEqual(len(classes), 36)
        self.assertEqual(len({c["id"] for c in classes}), 36)
        self.assertEqual(len(subclasses), 241)
        self.assertEqual(len({s["id"] for s in subclasses}), 241)
        base_classes = [c for c in classes if "dndsu" not in c.get("tags", [])]
        official_classes = [c for c in classes if "dndsu" in c.get("tags", []) and "homebrew" not in c.get("tags", [])]
        hb_classes = [c for c in classes if "homebrew" in c.get("tags", [])]
        self.assertEqual(len(base_classes), 5)
        self.assertEqual(len(official_classes), 16)
        self.assertEqual(len(hb_classes), 15)
        self.assertTrue(all("dndsu" in c.get("tags", []) for c in hb_classes))
        base_subs = [s for s in subclasses if "dndsu" not in s.get("tags", [])]
        official_subs = [s for s in subclasses if "dndsu" in s.get("tags", []) and "homebrew" not in s.get("tags", [])]
        hb_subs = [s for s in subclasses if "homebrew" in s.get("tags", [])]
        self.assertEqual(len(base_subs), 3)
        self.assertEqual(len(official_subs), 118)
        self.assertEqual(len(hb_subs), 120)
        self.assertEqual(
            {c["id"] for c in base_classes},
            {"class_warrior", "class_archer", "class_mage", "class_support", "class_guardian"},
        )

    def test_homebrew_classes_completeness(self):
        classes = self.classes_root["entries"]
        hb_classes = [c for c in classes if "homebrew" in c.get("tags", [])]
        expected_ids = {
            "class_alchemist", "class_alternate_barbarian", "class_alternate_fighter",
            "class_alternate_monk", "class_alternate_rogue", "class_warlord", "class_jaeger",
            "class_stargazer", "class_blood_hunter", "class_magus", "class_mystic",
            "class_the_lingering_soul", "class_savant", "class_runekeeper", "class_shaman",
        }
        self.assertEqual({c["id"] for c in hb_classes}, expected_ids)
        for entry in hb_classes:
            self.assertRegex(entry["id"], r"^class_[a-z0-9_]+$")
            self.assertTrue(entry["name"])
            self.assertTrue(entry["description"])
            self.assertRegex(entry["hit_die"], r"^1d(6|8|10|12)$")
            self.assertTrue(1 <= len(entry["saving_throws"]) <= 2)
            self.assertGreaterEqual(len(entry["skill_choices"]["options"]), entry["skill_choices"]["choose"])
            self.assertTrue(entry["source_url"].startswith("https://dnd.su/homebrew/class/"))
            self.assertTrue(entry["starting_equipment"])
            table = entry["feature_table"]
            self.assertEqual(len(table), 20)
            self.assertEqual([row["level"] for row in table], list(range(1, 21)))
            self.assertTrue(any(row["features"] for row in table))
        lingering = next(c for c in hb_classes if c["id"] == "class_the_lingering_soul")
        self.assertEqual(lingering["saving_throws"], ["CON"])
        self.assertEqual(lingering["proficiencies"], [])
        self.assertIn("один спасбросок", lingering["adaptation"].lower())
        stargazer = next(c for c in hb_classes if c["id"] == "class_stargazer")
        self.assertIn("weapons_martial", stargazer["proficiencies"])
        self.assertIn("скимитары", stargazer["adaptation"].lower())
        self.assertNotIn("Описание инструментов", stargazer["starting_equipment"])
        self.assertNotIn("Компоненты.", stargazer["starting_equipment"])
        for entry in hb_classes:
            self.assertNotIn("…", entry["starting_equipment"])
            self.assertTrue(entry["starting_equipment"])

    def test_homebrew_playable_classes(self):
        classes = {c["id"]: c for c in self.classes_root["entries"]}
        abilities = {a["id"]: a for a in self.abilities_root["entries"]}
        playable = {
            "class_alchemist": (["ability_alchemist_acid_bomb", "ability_alchemist_healing_salve"], None),
            "class_blood_hunter": (["ability_blood_hunter_crimson_rite", "ability_blood_hunter_blood_curse"], None),
            "class_shaman": (["ability_shaman_healing_totem", "ability_shaman_spirit_ward"], "WIS"),
            "class_warlord": (["ability_warlord_command_strike", "ability_warlord_tactical_stance"], None),
            "class_stargazer": (["ability_stargazer_fate_seal", "ability_stargazer_astral_ward"], "WIS"),
            "class_magus": (["ability_magus_arcane_strike", "ability_magus_runic_ward"], "INT"),
            "class_mystic": (["ability_mystic_psychic_blade", "ability_mystic_mind_barrier"], None),
            "class_jaeger": (["ability_jaeger_aimed_shot", "ability_jaeger_beast_companion"], None),
            "class_runekeeper": (["ability_runekeeper_rune_of_flame", "ability_runekeeper_rune_of_warding"], None),
            "class_savant": (["ability_savant_analytic_strike", "ability_savant_predictive_ward"], None),
            "class_alternate_barbarian": (["ability_alt_barbarian_rage", "ability_alt_barbarian_frenzied_blow"], None),
            "class_alternate_fighter": (["ability_alt_fighter_second_wind", "ability_alt_fighter_power_strike"], None),
            "class_alternate_monk": (["ability_alt_monk_flurry", "ability_alt_monk_breath_ward"], None),
            "class_alternate_rogue": (["ability_alt_rogue_sneak_strike", "ability_alt_rogue_evasion"], None),
            "class_the_lingering_soul": (["ability_lingering_soul_phantom_call", "ability_lingering_soul_spectral_form"], None),
        }
        for class_id, (ability_ids, casting) in playable.items():
            entry = classes[class_id]
            self.assertEqual(entry["ability_ids"], ability_ids)
            for ability_id in ability_ids:
                self.assertIn(ability_id, abilities)
                self.assertEqual(int(abilities[ability_id]["min_level"]), 1)
            if casting is None:
                self.assertNotIn("spellcasting_ability", entry)
                self.assertEqual(entry["spell_ids"], [])
            else:
                self.assertEqual(entry["spellcasting_ability"], casting)
                self.assertGreaterEqual(len(entry["spell_ids"]), 4)
                self.assertEqual(entry["spell_ids"], sorted(set(entry["spell_ids"])))

    def test_homebrew_subclasses_and_manifest(self):
        classes = {c["id"] for c in self.classes_root["entries"]}
        hb_subs = [s for s in self.subclasses_root["entries"] if "homebrew" in s.get("tags", [])]
        self.assertEqual(len(hb_subs), 120)
        for sub in hb_subs:
            self.assertIn(sub["class_id"], classes)
            self.assertIn("dndsu", sub["tags"])
            self.assertTrue(sub["source_url"].startswith("https://dnd.su/homebrew/class/"))
            self.assertEqual(sub["ability_ids"], [])
        sources = {s["name"]: s for s in self.manifest["sources"]}
        self.assertEqual(set(sources), {"DND_Master_AI", "RealmAI Engine", "dnd.su", "dnd.su homebrew"})
        hb_source = sources["dnd.su homebrew"]
        self.assertEqual(hb_source["repository"], "https://dnd.su/homebrew/class/")
        self.assertEqual(hb_source["commit"], "snapshot-2026-12-31")
        self.assertIn("homebrew", hb_source["rights"].lower())
        self.assertEqual(self.manifest["content_version"], "2.1.0")
        for name in ("DND_Master_AI", "RealmAI Engine"):
            self.assertIn(name, sources)

    def test_progression_homebrew_casters(self):
        levels = self.progression["levels"]
        for level_entry in levels:
            slots = level_entry["spell_slots"]
            for caster in ("class_shaman", "class_stargazer", "class_magus"):
                self.assertIn(caster, slots)
        self.assertEqual(levels[0]["spell_slots"]["class_shaman"], {})
        self.assertEqual(levels[1]["spell_slots"]["class_shaman"], {"1": 2})
        self.assertEqual(levels[0]["spell_slots"]["class_stargazer"], {"1": 2})
        self.assertEqual(levels[0]["spell_slots"]["class_magus"], {})
        self.assertEqual(levels[1]["spell_slots"]["class_magus"], {"1": 2})
        self.assertEqual(levels[2]["spell_slots"]["class_magus"], {"1": 3})
        self.assertEqual(levels[4]["spell_slots"]["class_magus"], {"1": 4, "2": 2})


if __name__ == "__main__":
    unittest.main()
