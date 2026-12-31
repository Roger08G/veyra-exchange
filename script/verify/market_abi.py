"""Verify the complete public mutation surface of the built market."""
import json
from pathlib import Path

EXPECTED = {
    "deposit(address,uint256)", "withdraw(address,uint256)", "pay(address,uint256)",
    "subscribe()", "renew()", "supply(uint256)", "redeem(uint256)",
    "openLoan(uint256,uint256)", "repay(uint256,uint256)", "repayAll(uint256)", "liquidate(uint256)",
    "setEnabled(address,bool)", "publishPrice(uint256)", "pauseOpenings()", "resumeOpenings()",
    "withdrawRevenue(address,uint256)", "fundReserve(uint256)", "recapitalize(uint256)",
    "requestRedemption(uint256)", "cancelRedemption()", "processRedemption()",
    "openLoanBounded(uint256,uint256,uint256)", "syncPortfolio(bool,uint256)",
}


def main():
    root = Path(__file__).resolve().parents[2]
    abi = json.loads((root / "out/Veyra.sol/Veyra.json").read_text(encoding="utf-8"))["abi"]
    mutations = set()
    for item in abi:
        if item["type"] in ("receive", "fallback"):
            raise SystemExit("Unexpected generic entry point: " + item["type"])
        if item["type"] == "function" and item["stateMutability"] not in ("view", "pure"):
            inputs = ",".join(param["type"] for param in item["inputs"])
            mutations.add(f"{item['name']}({inputs})")
    if mutations != EXPECTED:
        raise SystemExit(f"Unexpected: {sorted(mutations - EXPECTED)}, missing: {sorted(EXPECTED - mutations)}")
    print(f"Verified {len(mutations)} public mutations and no fallback or receive entry point.")


if __name__ == "__main__":
    main()
