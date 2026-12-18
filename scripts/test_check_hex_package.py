import tempfile
import unittest
from pathlib import Path

from check_hex_package import ROOT_FILES, check


class ArchiveContract(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        names = ROOT_FILES | {
            "lib/live_lift.ex", "assets/js/live_lift/helper.js",
            "assets/js/live_lift/client_hook.d.ts", "docs/errors/E001.md",
            "docs/images/livelift-demo.png", "docs/production-readiness.md",
        }
        self.entries = [(name, name.encode()) for name in sorted(names)]
        for name, data in self.entries:
            path = self.root / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(data)

    def test_complete_package(self):
        self.assertEqual(check(self.entries, self.root), len(self.entries))

    def test_missing_locally_advertised_guide(self):
        readme = b"[Operate](docs/operations.md#canary) and [repo](https://example.test/only.md)"
        (self.root / "README.md").write_bytes(readme)
        entries = [(n, readme if n == "README.md" else b) for n, b in self.entries]
        with self.assertRaisesRegex(ValueError, "missing package files: docs/operations.md"):
            check(entries, self.root)
        (self.root / "docs/operations.md").write_bytes(b"Operate")
        entries.append(("docs/operations.md", b"Operate"))
        self.assertEqual(check(entries, self.root), len(entries))

    def test_missing_runtime_helper(self):
        with self.assertRaisesRegex(ValueError, "missing package files: assets/"):
            check([(n, b) for n, b in self.entries if not n.endswith("helper.js")], self.root)

    def test_build_output_and_hidden_files_are_not_shipped(self):
        for name in ["_build/app.beam", "assets/js/live_lift/client_hook.test.js", "docs/.notes.md"]:
            with self.subTest(name=name), self.assertRaisesRegex(ValueError, "unexpected package file"):
                check(self.entries + [(name, b"")], self.root)

    def test_stale_bytes(self):
        with self.assertRaisesRegex(ValueError, "differs from checkout"):
            check([(self.entries[0][0], b"stale")] + self.entries[1:], self.root)

    def test_duplicate_file(self):
        with self.assertRaisesRegex(ValueError, "duplicate package file"):
            check(self.entries + self.entries[:1], self.root)


if __name__ == "__main__":
    unittest.main()
