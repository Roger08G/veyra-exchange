"""Check that each economic ID has one matrix entry and every named test exists."""
import re
from collections import Counter
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
IDENTIFIER = re.compile(r"(CL|INV)-(\d+)(?:–(CL|INV)-(\d+))?")


def identifiers(cell):
    for item in cell.split(","):
        match = IDENTIFIER.fullmatch(item.strip())
        if not match:
            raise ValueError(f"Invalid ID in {cell}")
        prefix, first, last_prefix, last = match.groups()
        if last and (last_prefix != prefix or int(last) < int(first)):
            raise ValueError(f"Invalid range in {cell}")
        for number in range(int(first), int(last or first) + 1):
            yield f"{prefix}-{number:02d}"


def main():
    docs = ROOT / "docs"
    expected = {}
    actual = {}
    for spec in (docs / "chains").glob("ec-*.md"):
        chain = spec.name[:5].upper()
        anchors = re.findall(r"^(?:### Invariante |\| )`((?:INV|CL)-\d+)`", spec.read_text(encoding="utf-8"), re.M)
        expected[chain] = Counter(anchors)
    tests = set()
    for source in (ROOT / "test").rglob("*.sol"):
        tests.update(re.findall(r"\bfunction\s+(\w+)\s*\(", source.read_text(encoding="utf-8")))
    for matrix in (docs / "validacion").glob("*.md"):
        chain = None
        for line in matrix.read_text(encoding="utf-8").splitlines():
            if line.startswith("## EC-"):
                chain = line.split()[1]
            if line.startswith(("| CL-", "| INV-")):
                actual.setdefault(chain, Counter()).update(identifiers(line.split("|")[1]))
                references = re.findall(r"`((?:test|invariant_)\w+)`", line)
                for name in references:
                    if name not in tests:
                        raise ValueError(f"{matrix.name}, {chain}: missing test {name}")
    if set(expected) != set(actual):
        raise ValueError("Chain headings differ between specifications and matrices")
    for chain, counts in sorted(expected.items()):
        if counts != actual[chain] or any(n != 1 for n in counts.values()):
            raise ValueError(f"{chain}: missing {counts - actual[chain]}, unexpected {actual[chain] - counts}")
        print(f"{chain}: {len(counts)} economic IDs")


if __name__ == "__main__":
    main()
