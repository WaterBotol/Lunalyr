"""The relay the app can set up by itself is the one in relay/src."""

import hashlib
import json
import re
import shutil
import subprocess
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
BUNDLE = ROOT / "Sources/Resources/Relay"
SOURCES = ["src/index.ts", "src/room.ts", "src/listen.html", "wrangler.toml"]


class RelayBundleTests(unittest.TestCase):
    def test_it_was_made_from_these_sources(self):
        text = "\n".join(f"{path}\n{(ROOT / 'relay' / path).read_text(encoding='utf-8')}" for path in SOURCES)
        made = hashlib.sha256(text.encode("utf-8")).hexdigest()
        settings = json.loads((BUNDLE / "ListenRelay.json").read_text(encoding="utf-8"))
        again = "relay/src or wrangler.toml changed: run node relay/scripts/bundle.mjs"
        self.assertEqual(settings["sources"], made, again)
        self.assertIn(made, (BUNDLE / "ListenRelay.js").read_text(encoding="utf-8")[:400], again)

    def test_its_settings_are_wranglers(self):
        toml = (ROOT / "relay/wrangler.toml").read_text(encoding="utf-8")
        settings = json.loads((BUNDLE / "ListenRelay.json").read_text(encoding="utf-8"))
        self.assertEqual(settings["name"], re.search(r'^name = "(.+)"$', toml, re.M)[1])
        self.assertEqual(settings["metadata"]["compatibility_date"], re.search(r'^compatibility_date = "(.+)"$', toml, re.M)[1])
        self.assertEqual([m["tag"] for m in settings["migrations"]], re.findall(r'^tag = "(.+)"$', toml, re.M))
        self.assertEqual({b["type"] for b in settings["metadata"]["bindings"]}, {"durable_object_namespace", "ratelimit"})

    def test_it_is_one_plain_module(self):
        code = (BUNDLE / "ListenRelay.js").read_text(encoding="utf-8")
        self.assertEqual(re.findall(r"^import .*$", code, re.M), ['import { DurableObject } from "cloudflare:workers";'])
        self.assertEqual(len(re.findall(r"^export default ", code, re.M)), 1)
        self.assertIn("export { Room };", code)

    def test_it_runs(self):
        node = shutil.which("node")
        able = node and subprocess.run([node, "-e", "const m=require('module');process.exit(m.registerHooks&&m.stripTypeScriptTypes?0:1)"],
                                       capture_output=True).returncode == 0
        if not able:
            self.skipTest("needs a newer Node")
        run = subprocess.run([node, ROOT / "relay/scripts/bundle-check.mjs"], capture_output=True, text=True)
        self.assertEqual(run.returncode, 0, run.stderr)


if __name__ == "__main__":
    unittest.main()
