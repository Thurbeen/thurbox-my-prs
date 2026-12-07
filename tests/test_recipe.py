import os
import re
import tomllib
import unittest

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
SECTIONS = ["What you see", "Interface", "Setup", "Integration", "Watch out", "Remove", "Done when"]


def read(name):
    with open(os.path.join(ROOT, name), encoding="utf-8") as f:
        return f.read()


class Recipe(unittest.TestCase):
    def setUp(self):
        with open(os.path.join(ROOT, "mod.toml"), "rb") as f:
            self.manifest = tomllib.load(f)
        self.agent = self.manifest.get("agent") or {}
        self.text = read(self.agent.get("recipe", "RECIPE.md"))

    def test_the_manifest_names_the_recipe_and_plain_topics(self):
        self.assertEqual(self.agent.get("recipe"), "RECIPE.md")
        for topic in self.agent.get("provides", []) + self.agent.get("accepts", []):
            self.assertRegex(topic, r"^[a-z0-9-]+$")

    def test_the_recipe_has_the_contract_sections_in_order(self):
        self.assertRegex(self.text, r"\A# my-prs\n\n\S")
        headings = re.findall(r"^## (.+)$", self.text, re.M)
        self.assertEqual(headings, SECTIONS)

    def test_the_recipe_states_every_topic_the_manifest_declares(self):
        integration = self.text.split("## Integration", 1)[1].split("\n## ", 1)[0]
        for topic in self.agent.get("provides", []) + self.agent.get("accepts", []):
            self.assertIn(f"`{topic}`", integration)

    def test_the_recipe_interface_names_what_the_readme_interface_reads_and_exposes(self):
        readme = read("README.md").split("## Interface", 1)[1].split("\n## ", 1)[0]
        interface = self.text.split("## Interface", 1)[1].split("\n## ", 1)[0]
        names = set(re.findall(r"`((?:gh|glab|az|git) [a-z][^`<]*?)(?: --|`)", readme))
        names |= set(re.findall(r"`(myprs\.[a-z]+)`", readme))
        names |= {"F3", "layout/column.snippet", "list.tsv", "azure-ids.json", "thurbox-cli ui state"}
        self.assertTrue(names)
        for name in sorted(names):
            self.assertIn(name, interface, name)

    def test_the_recipe_states_what_the_code_runs_binds_and_sizes(self):
        plugin = read("plugins/60_my_prs.lua")
        helper = read("bin/my-prs")
        snippet = read("layout/column.snippet")
        keys = set(re.findall(r'key = "([a-z0-9]+)"', plugin)) | set(re.findall(r'^\s+([a-z])\s*=\s*"myprs\.', plugin, re.M))
        self.assertIn("f3", keys)
        for key in sorted(keys):
            self.assertRegex(self.text, rf"`{re.escape(key)}`" if key != "f3" else r"`F3`", key)
        for tool in re.findall(r'\["([a-z.-]+)"', helper.split("CLIPBOARDS = ", 1)[1].split("\n", 1)[0]):
            self.assertIn(f"`{tool}`", self.text, tool)
        for program in ("python3", "gh", "glab", "az", "git -C"):
            self.assertIn(program, self.text, program)
        flat = " ".join(self.text.split())
        ttl = int(re.search(r"LIST_TTL = (\d+)", plugin).group(1))
        self.assertIn(f"every {ttl // 60} minutes", flat)
        size = re.search(r"pct = (\d+), min = (\d+), max = (\d+)", snippet)
        self.assertIn(f"{size.group(1)}% of the screen, between {size.group(2)} and {size.group(3)} columns", flat)
        self.assertIn("~/.cache", self.text)

    def test_the_recipe_names_no_other_mod(self):
        others = set(re.findall(r"thurbox-[a-z][a-z0-9-]+", self.text)) - {"thurbox-my-prs", "thurbox-cli", "thurbox-mods"}
        self.assertEqual(others, set())


if __name__ == "__main__":
    unittest.main()
