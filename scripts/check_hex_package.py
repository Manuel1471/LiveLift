"""Verify the files actually shipped in a locally built Hex tarball; never extract it."""
import io
import re
from pathlib import Path
import sys
import tarfile

ROOT_FILES = {"README.md", "CHANGELOG.md", "LICENSE", "mix.exs"}
RUNTIME = "assets/js/live_lift/"
ROOT = Path(__file__).resolve().parents[1]


def payload_files(archive):
    with tarfile.open(archive, "r:") as outer:
        contents = outer.extractfile("contents.tar.gz")
        if contents is None:
            raise ValueError("missing Hex contents.tar.gz")
        with tarfile.open(fileobj=io.BytesIO(contents.read()), mode="r:gz") as inner:
            for entry in inner:
                if not entry.isfile():
                    raise ValueError(f"unexpected non-file entry: {entry.name}")
                yield entry.name, inner.extractfile(entry).read()


def check(entries, root):
    # The Hex manifest deliberately enumerates individual runtime sources. Make a
    # forgotten helper fail the PR even when the checkout itself compiles fine.
    required = set(ROOT_FILES)
    # Directly linked local guides are part of the adopter-facing contract, not
    # just nice-to-have extras. Remote, repository-only references stay external.
    readme = (root / "README.md").read_text(encoding="utf-8")
    required.update(re.findall(r"\]\((docs/[a-zA-Z0-9_-]+\.md)(?:#[^)]*)?\)", readme))
    for pattern in ["lib/**/*.ex", RUNTIME + "*.js", RUNTIME + "*.d.ts", "docs/errors/*.md"]:
        for path in root.glob(pattern):
            if not path.name.endswith(".test.js"):
                required.add(path.relative_to(root).as_posix())
    required.add("docs/images/livelift-demo.png")
    seen = set()
    for name, body in entries:
        # Guides may be added individually at docs/*.md (not all maintainer
        # notes are meant to ship). No build caches, tests, archives or dotfiles.
        parts = name.split("/")
        guide = len(parts) == 2 and parts[0] == "docs" and parts[1].endswith(".md")
        if (name not in required and not guide) or any(p.startswith(".") or not p for p in parts):
            raise ValueError(f"unexpected package file: {name}")
        if name in seen:
            raise ValueError(f"duplicate package file: {name}")
        if (root / name).read_bytes() != body:
            raise ValueError(f"package differs from checkout: {name}")
        seen.add(name)
    missing = sorted(required - seen)
    if missing:
        raise ValueError("missing package files: " + ", ".join(missing))
    return len(seen)


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit("usage: python3 scripts/check_hex_package.py path/to/live_lift-VERSION.tar")
    try:
        count = check(payload_files(sys.argv[1]), ROOT)
    except (OSError, KeyError, tarfile.TarError, ValueError) as error:
        sys.exit(str(error))
    print(f"Verified {count} Hex package files against this checkout.")
