"""A button made an accessibility element of its own must keep its press.

`.accessibilityElement(children: .ignore)` on a Button replaces the button's
own element, press and all: VoiceOver said "Pulse, button" and pressing it did
nothing (found 25 Dec 2026, every picture tile in Settings). Such a button
needs `.accessibilityAction { ... }` with it.
"""
import pathlib
import re
import unittest

SOURCES = pathlib.Path(__file__).resolve().parents[2] / "Sources"
IGNORES = ".accessibilityElement(children: .ignore)"
DEFAULT_ACTION = re.compile(r"\.accessibilityAction\s*(\{|\(\.default|\(action)")


def modified_view(lines, at):
    """The first line of the view the modifier on line `at` belongs to, and
    every modifier around it at the same depth."""
    indent = len(lines[at]) - len(lines[at].lstrip())
    first = at
    while first > 0:
        line = lines[first]
        depth = len(line) - len(line.lstrip())
        if line.strip() and depth < indent and not line.strip().startswith(("}", ")")):
            break
        if line.strip() and depth <= indent and not line.strip().startswith((".", "}", ")", "//")):
            break
        first -= 1
    last = at
    while last + 1 < len(lines):
        line = lines[last + 1]
        depth = len(line) - len(line.lstrip())
        if line.strip() and (depth < indent or (depth == indent and not line.strip().startswith((".", "}", ")", "//")))):
            break
        last += 1
    return lines[first].strip(), "\n".join(lines[first:last + 1])


def dead_buttons(text):
    lines = text.split("\n")
    for number, line in enumerate(lines):
        if IGNORES in line:
            opening, view = modified_view(lines, number)
            if re.match(r"(return\s+|let \w+ = )?Button\b", opening) and not DEFAULT_ACTION.search(view):
                yield number + 1


class AccessibleButtonTests(unittest.TestCase):
    def test_every_button_keeps_its_press(self):
        found = [f"{path.relative_to(SOURCES.parent)}:{line}" for path in sorted(SOURCES.rglob("*.swift"))
                 for line in dead_buttons(path.read_text(encoding="utf-8"))]
        self.assertEqual(found, [], "give these buttons an .accessibilityAction")

    def test_the_check_sees_one(self):
        dead = ("struct A: View {\n    var body: some View {\n        Button(action: go) {\n            Text(\"Go\")\n        }\n"
                "        .buttonStyle(.plain)\n        .accessibilityElement(children: .ignore)\n        .accessibilityLabel(\"Go\")\n    }\n}\n")
        self.assertEqual(list(dead_buttons(dead)), [7])
        self.assertEqual(list(dead_buttons(dead.replace(".accessibilityLabel(", ".accessibilityAction { go() }\n        .accessibilityLabel("))), [])
        # A name for another press is not the press.
        self.assertEqual(list(dead_buttons(dead.replace(".accessibilityLabel(", ".accessibilityAction(named: \"Stop\") { go() }\n        .accessibilityLabel("))), [7])
        self.assertEqual(list(dead_buttons(dead.replace("Button(action: go)", "HStack"))), [])


if __name__ == "__main__":
    unittest.main()
