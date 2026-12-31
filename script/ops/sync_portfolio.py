"""Prepare current and next valuation on the verified local Anvil instance."""

import argparse
import json
import time
from pathlib import Path

from instance import Node, read
from anvil import Contract, check
from checkpoint import verify_market


def prepare(home, port):
    manifest = read(home / "instance.json")
    node = Node(f"http://127.0.0.1:{port}")
    check("local chain", manifest["chainId"], 31337)
    verify_market(node, manifest)
    market = Contract("Veyra", manifest["contracts"]["Veyra"], node)
    window, batch, direct = market.read("portfolioParameters")
    check("portfolio parameters", (window, batch, direct), (60, 64, 8))
    # No special privileges. The payer is one of the simulation's ordinary accounts.
    sender = manifest["roles"]["payer"]
    receipts = []
    for _ in range(52):  # Current and next, plus a rollover and bounded retries.
        current, following = (market.read("portfolioStatus", future) for future in (False, True))
        pending = int(node.rpc("eth_getBlockByNumber", "pending", False)["timestamp"], 16)
        # With automining, the pending timestamp can be far ahead of the last block.
        rollover = pending >= current[0] + window
        if current[2] <= direct or (current[3] and following[3] and not rollover):
            return {"current": current, "next": following, "transactions": receipts}
        future = bool(current[3]) and not rollover
        tx = node.rpc("eth_sendTransaction", {
            "from": sender, "to": market.address, "data": market.data("syncPortfolio", (future, batch)),
            "gas": hex(4_000_000),
        })
        deadline = time.monotonic() + 10
        while True:
            result = node.rpc("eth_getTransactionReceipt", tx)
            if result is not None:
                check("sync receipt", int(result["status"], 16), 1)
                receipts.append({"hash": tx, "gas": int(result["gasUsed"], 16)})
                break
            if time.monotonic() >= deadline:
                raise TimeoutError(f"Missing sync receipt {tx}")
            time.sleep(0.05)
    raise RuntimeError("Valuation changed during preparation. Check price activity and retry.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--home", required=True, type=Path)
    parser.add_argument("--port", type=int, default=8545)
    parser.add_argument("--watch", type=int, metavar="SECONDS")
    args = parser.parse_args()
    if args.watch is not None and not 1 <= args.watch <= 30:
        parser.error("--watch must be between 1 and 30 seconds")
    while True:
        print(json.dumps(prepare(args.home, args.port)), flush=True)
        if args.watch is None:
            return
        time.sleep(args.watch)


if __name__ == "__main__":
    main()
