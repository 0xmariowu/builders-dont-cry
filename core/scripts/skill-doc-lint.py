#!/usr/bin/env python3
import re
import sys
import os
import hashlib
from pathlib import Path


ROOT = Path(__file__).resolve().parents[2]
SKILLS = ROOT / "core" / "skills"
STANDARDS = ROOT / "core" / "standards"

EXPECTED = {
    "autoloop",
    "execute",
    "handoff",
    "health",
    "idea",
    "pickup",
    "plan",
    "ship",
    "skill-snapshot",
    "using-bdc",
    "verification-before-completion",
    "verify",
    "watch-pr",
}

GENERIC_FORBIDDEN_PATTERNS = {
    "absolute home path": r"/(?:Users|home)/[^ \t\n\r\"'`]+",
    "host-private config path": r"~/\.(?:claude|codex|cursor)\b",
    "legacy nested script path": r"\$BDC_HOME/scripts/[^` \n]+/",
    "private local state doc": r"\.bdc/(?:CLAUDE\.md|cross-project/|experience(?:/|`|\\b)|handoffs(?:/|`|\\b))",
    "private lesson pointer": r"standards/lessons\.md",
}

HASHED_FORBIDDEN_TERMS = {
    "7aeb6fe187c1def430e465adc20a53a1c1f5c626f2a4af6279e8ee2232c0f28d",
    "5d7258def11798ab6b135eb2a4dcb7e475415db400bd047d06a99187db212af5",
    "e7d5f32512394f60570aefa11e92627edc74311931d182228658a623cae56fd7",
    "79cb722909b58dfb1d35e5569a7d1c405e4125101c51f8d05acc1f2be5b89593",
    "53cbb53045cab711c8f70b271561b95331f4e1d2893c846dbd8bbff2cc887c92",
    "366fddcf62f8c7b055897340d525bc2bb333f88c3963473113850a1dd0dc3d07",
    "55828eac4c04d577c174a371922626a6b698cd13d6a6e07cfa16e62ac515c7c2",
    "a3dadf9ef4e006b184bb92252357d9947c59d18820ad4e44d1fedfff6962f4af",
    "23568f2097b5f55c9c11a7474843d5cf70404fb5b5eb95f84cddb5cc608c70e5",
    "73589748c7304eced824adfc5d7b993e704906dea8ce37ebec4d0688ff4f5a85",
    "7ee3dcd7efbbf5330eff5eeff4afb45a15819de22990655d31997e0da960cd50",
    "7cc94cbe9fff0461b0a3ad824fdf5716f030dd26ba1c7f8ea83783bfaa45d211",
    "be61ad986644dbabf363c550de8737c826c85aba60eb76a600e8af42d0a964e8",
    "39f2ccd563ab3c6a683b33bba406f9631b1a83aad065ce4ab3ace9d8524e8738",
    "ac63fb3ad7abb69bdebaae57cfcb79e373d0e828b55c3309378c270199984e7c",
    "aaef3928cdb8052e107b1f5fb01b60a1e9461a72fbd484f0df71b8553196d0e9",
    "1a0e2bb496c0f285d9f40beddaca45b99333d0223c5d5f9adfec9d9433e32c64",
    "5bce98f73f3ed0c837f2729ed9509b38ea66a156db7f653356cb6fe37b366e85",
    "aacd54f850d898912e504795e8e955a8640b36175890cbb5ef3adf643cfe98a2",
    "6ae4ccff84dee1adf3753cd7f009cf853aada852e9955122ed7d185745714db4",
    "1c5bd6c664db9de55a38dc8f1c8107d0c24d7df80529f98e32e2c9bdd7cdfd7e",
    "e78ffb89112cd41fb5c94d4f2bc4fe29b32dc15a6eeffae8ede13ca987983175",
    "caba61728db6db016b8c73d7da119b962357e8c6c9d85ff89acf923ebcd7e456",
    "574e7a97e7aef37ead09b9e2717847a89321da0b9dda77b6f29d582f3c0628c0",
    "74019eff6da010831471862d68c908e32440625936bfb53e78ccfb6892ca93fa",
    "6c88139dd08804b3e38f987f487d5f213ef9a4953c8c77961c3f953a90c01ae8",
    "abe55b23eb41e50f4777bcbd575d4f5f58498f7ed50825335351d65bf7162d49",
    "dc8727cde19f866317e87250ee704845aa8f43c8a99893f177de0ba065913cc1",
}

USING_BDC_FORBIDDEN_ROUTE_PATTERNS = [
    r"browser automation",
    r"cloud sandbox",
    r"local vm",
    r"media extraction",
    r"knowledge graph",
    r"daily digest",
    r"statusline",
    r"usage monitor",
    r"cost surface",
    r"lesson crystallization",
    r"paid route",
    r"route eval",
]


def load_private_patterns() -> list[str]:
    denylist = os.environ.get("BDC_PRIVATE_DENYLIST", "")
    if not denylist:
        return []
    path = Path(denylist)
    if not path.is_file():
        print(f"skill-doc-lint: BDC_PRIVATE_DENYLIST is not a file: {denylist}", file=sys.stderr)
        sys.exit(3)
    patterns: list[str] = []
    for raw in path.read_text(encoding="utf-8").splitlines():
        line = raw.strip()
        if line and not line.startswith("#"):
            patterns.append(re.escape(line))
    return patterns


PRIVATE_PATTERNS = load_private_patterns()
DENY = re.compile("|".join([*GENERIC_FORBIDDEN_PATTERNS.values(), *PRIVATE_PATTERNS]))


def normalized_candidates(text: str) -> set[str]:
    candidates: set[str] = set()
    for line in text.lower().splitlines():
        tokens = re.findall(r"[a-z0-9][a-z0-9_.-]*", line)
        candidates.update(tokens)
        for width in range(2, 5):
            for idx in range(0, max(0, len(tokens) - width + 1)):
                candidates.add(" ".join(tokens[idx:idx + width]))
    return candidates


def contains_hashed_forbidden(text: str) -> bool:
    for candidate in normalized_candidates(text):
        digest = hashlib.sha256(candidate.encode("utf-8")).hexdigest()
        if digest in HASHED_FORBIDDEN_TERMS:
            return True
    return False


def frontmatter_value(text: str, key: str) -> str:
    match = re.search(rf"^{re.escape(key)}:\s*(.+)$", text, re.M)
    return match.group(1).strip() if match else ""


def check_skill(path: Path) -> list[str]:
    rel = path.relative_to(ROOT)
    text = path.read_text(encoding="utf-8")
    errors: list[str] = []
    lines = text.splitlines()
    name = frontmatter_value(text, "name")
    skill_dir = path.parent.name

    if not text.startswith("---"):
        errors.append(f"{rel}: missing frontmatter")
    if name != skill_dir:
        errors.append(f"{rel}: frontmatter name {name!r} does not match directory {skill_dir!r}")
    if not frontmatter_value(text, "description"):
        errors.append(f"{rel}: missing description")
    if len(lines) < 50:
        errors.append(f"{rel}: too short ({len(lines)} lines); retained skills must carry the operating manual")
    if len(re.findall(r"^##\s+", text, re.M)) < 4:
        errors.append(f"{rel}: too few second-level sections")
    if DENY.search(text):
        errors.append(f"{rel}: contains private or excluded harness terms")
    if contains_hashed_forbidden(text):
        errors.append(f"{rel}: contains hashed private or excluded harness terms")
    if skill_dir == "using-bdc":
        lowered = text.lower()
        for pattern in USING_BDC_FORBIDDEN_ROUTE_PATTERNS:
            if re.search(pattern, lowered):
                errors.append(f"{rel}: using-bdc must not route excluded workflow pattern {pattern!r}")
        for line in text.splitlines():
            if "| Need local knowledge or domain-specific tooling |" in line and "Out of BDC core" not in line:
                errors.append(f"{rel}: local knowledge route must stay outside BDC core")
            if "| Create or improve a skill |" in line and "Out of BDC core" not in line:
                errors.append(f"{rel}: contributor-tool route must stay outside BDC core")
            if "| Check harness health |" in line and "bdc doctor" not in line:
                errors.append(f"{rel}: health route must use public bdc doctor")

    for match in re.finditer(r"`(references/[^`]+?\.md|helpers\.py|admin\.py|install\.md)`", text):
        target = path.parent / match.group(1)
        if not target.exists():
            errors.append(f"{rel}: referenced file missing: {match.group(1)}")

    return errors


def check_public_markdown(path: Path) -> list[str]:
    rel = path.relative_to(ROOT)
    text = path.read_text(encoding="utf-8")
    errors: list[str] = []
    if DENY.search(text):
        errors.append(f"{rel}: contains private or excluded harness terms")
    if contains_hashed_forbidden(text):
        errors.append(f"{rel}: contains hashed private or excluded harness terms")
    return errors


def main() -> int:
    skill_files = sorted(SKILLS.glob("*/SKILL.md"))
    found = {path.parent.name for path in skill_files}
    errors: list[str] = []

    missing = sorted(EXPECTED - found)
    extra = sorted(found - EXPECTED)
    if missing:
        errors.append(f"missing expected retained skills: {', '.join(missing)}")
    if extra:
        errors.append(f"unexpected skill directories: {', '.join(extra)}")

    for path in skill_files:
        errors.extend(check_skill(path))
    for root in [SKILLS, STANDARDS]:
        for path in sorted(root.rglob("*.md")):
            if path.name == "SKILL.md":
                continue
            errors.extend(check_public_markdown(path))

    if errors:
        for error in errors:
            print(f"skill-doc-lint: {error}", file=sys.stderr)
        return 1

    print(f"skill-doc-lint: ok skills={len(skill_files)}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
