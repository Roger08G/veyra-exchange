"""Check the cold-call scaling curve from a verbose Forge test run."""

import argparse
import json
import re
from pathlib import Path

from anvil import ROOT, check, source_identity

OUTPUT = ROOT / "cache" / "scaling.json"
SIZES = ("1", "10", "10WithHistory", "99", "100", "999", "1000")
OPERATIONS = ("equity", "supply", "redeem")


def measurements(log):
    suites = {}
    current = None
    for line in log.splitlines():
        if line.startswith("Ran "):
            match = re.search(r"MarketGas\.t\.sol:MarketGas(\w+)$", line)
            current = suites.setdefault(match[1], {}) if match else None
        elif current is not None:
            result = re.fullmatch(r"  (\w+): (\d+)", line)
            if result:
                name, value = result.groups()
                current[name] = int(value)
    return suites


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("log", type=Path, help="Output of forge test -vvv --color never")
    args = parser.parse_args()
    suites = measurements(args.log.read_text(encoding="utf-8-sig"))
    spread = {}
    for operation in OPERATIONS:
        samples = [suites[size][operation] for size in SIZES]
        spread[operation] = max(samples) - min(samples)
        check(f"{operation} gas spread <= 1000", spread[operation] <= 1000, True)
    spread["open"] = abs(suites["99"]["hundredth"] - suites["999"]["lastSlot"])
    check("100th vs 1000th opening gas spread <= 1000", spread["open"] <= 1000, True)
    for operation in ("sync64", "impaired64"):
        check(f"{operation} budget", suites["1000"][operation] <= 4_000_000, True)
    report = {**source_identity(), "gas": suites, "gasSpread": spread, "passed": True}
    OUTPUT.parent.mkdir(parents=True, exist_ok=True)
    OUTPUT.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    print(f"Scaling passed. Cold gas spread: {spread}. {OUTPUT}")


if __name__ == "__main__":
    main()
