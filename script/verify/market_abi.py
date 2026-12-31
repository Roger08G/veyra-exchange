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
    "addCollateral(uint256,uint256)", "removeCollateral(uint256,uint256)", "setLiquidationsPaused(bool)",
    "liquidateBounded(uint256,uint256,uint256,uint256)",
    "openLoanBounded(uint256,uint256,uint256)", "syncPortfolio(bool,uint256)",
}


def verify(name, expected):
    root = Path(__file__).resolve().parents[2]
    abi = json.loads((root / f"out/{name}.sol/{name}.json").read_text(encoding="utf-8"))["abi"]
    mutations = set()
    for item in abi:
        if item["type"] in ("receive", "fallback"):
            raise SystemExit("Unexpected generic entry point: " + item["type"])
        if item["type"] == "function" and item["stateMutability"] not in ("view", "pure"):
            inputs = ",".join(param["type"] for param in item["inputs"])
            mutations.add(f"{item['name']}({inputs})")
    if mutations != expected:
        raise SystemExit(f"Unexpected: {sorted(mutations - expected)}, missing: {sorted(expected - mutations)}")
    print(f"{name} verified {len(mutations)} public mutations and no fallback or receive entry point.")


if __name__ == "__main__":
    verify("Veyra", EXPECTED)
    verify("ConfiguredVeyra", (EXPECTED - {"publishPrice(uint256)"}) | {"refreshPrice()"})
    verify("ChainlinkOracle", set())
    verify("RiskEngine", set())
