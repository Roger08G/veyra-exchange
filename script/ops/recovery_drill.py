"""Exercise init, restart, live backup, isolated restore and settlement on real Anvil."""

import argparse
import shutil
import subprocess
import sys
import tempfile
import time
import zipfile
from contextlib import contextmanager
from pathlib import Path

from instance import Node, atomic_json, backup, file_digest, free_port, head, init, read, restore, stop
from anvil import Contract, ROOT, check
from checkpoint import atomic_file
from monitor import inspect

USD, ETH, YEAR = 10**6, 10**18, 365 * 86_400
CLI = Path(__file__).with_name("instance.py")


@contextmanager
def online(home, port):
    child = subprocess.Popen([sys.executable, str(CLI), "start", "--home", str(home), "--port", str(port)],
                             creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0))
    started = False
    try:
        deadline = time.monotonic() + 20
        while child.poll() is None and time.monotonic() < deadline:
            if (home / "running.json").exists():
                started = True
                break
            time.sleep(0.05)
        if not started:
            raise RuntimeError(f"Could not start {home}")
        yield Node(f"http://127.0.0.1:{port}")
    finally:
        try:
            if started and child.poll() is None:
                stop(home)
        finally:
            try:
                child.wait(timeout=8)
            except subprocess.TimeoutExpired:
                child.kill()
                child.wait()
            if started:
                check("supervisor exit", child.returncode, 0)


class LiveMarket:
    def __init__(self, home, node):
        identity = read(home / "instance.json")
        self.roles, self.node = identity["roles"], node
        contracts = identity["contracts"]
        self.veyra = Contract("Veyra", contracts["Veyra"], node)
        self.usd = Contract("MockUSD", contracts["MockUSD"], node)
        self.eth = Contract("MockETH", contracts["MockETH"], node)

    def send(self, role, contract, name, *args):
        tx_hash = self.node.rpc("eth_sendTransaction", {
            "from": self.roles[role], "to": contract.address, "data": contract.data(name, args),
            "gas": hex(900_000),
        })
        deadline = time.monotonic() + 8
        while time.monotonic() < deadline:
            receipt = self.node.rpc("eth_getTransactionReceipt", tx_hash)
            if receipt:
                check(f"{role}.{name} status", int(receipt["status"], 16), 1)
                return receipt
            time.sleep(0.03)
        raise TimeoutError(f"Missing receipt {tx_hash}")

    def open_fixture(self):
        p = self.veyra
        for who, token, amount in (("lp1", self.usd, 1000 * USD),
                                   ("borrower1", self.usd, 100 * USD), ("borrower1", self.eth, ETH)):
            self.send("minter", token, "mint", self.roles[who], amount)
            self.send(who, token, "approve", p.address, amount)
            self.send(who, p, "deposit", token.address, amount)
        self.send("lp1", p, "supply", 1000 * USD)
        self.send("oracle", p, "publishPrice", 2000 * USD)
        receipt = self.send("borrower1", p, "openLoan", 500 * USD, ETH)
        loan_id = p.read("activeLoan", self.roles["borrower1"])
        self.node.rpc("evm_setNextBlockTimestamp", p.read("loanOpenedAt", loan_id) + YEAR)
        self.node.rpc("evm_mine")
        return loan_id, receipt

    def reconcile(self, loan_id):
        p, usd, eth, role = self.veyra, self.usd, self.eth, self.roles
        snapshot = {}
        for label, token in (("usd", usd), ("eth", eth)):
            available = p.read("totalAvailable", token.address)
            individual = sum(p.read("available", actor, token.address) for actor in role.values())
            check(f"{label} available", available, individual)
            reserve = p.read("cash" if token is usd else "totalCollateral")
            retained = p.read("retained", token.address)
            custody = token.read("balanceOf", p.address)
            protection = p.read("reserve") if token is usd else 0
            check(f"{label} custody", custody, available + reserve + retained + protection)
            snapshot[label] = {"available": available, "reserve": reserve, "protection": protection, "retained": retained, "custody": custody}
        loan = p.read("loan", loan_id)
        totals = p.read("portfolioTotals")
        check("aggregate principal and weight", totals, (loan[2], loan[2] * loan[7]))
        snapshot["portfolioTotals"] = totals
        snapshot["currentWindow"] = p.read("portfolioStatus", False)
        snapshot["followingWindow"] = p.read("portfolioStatus", True)
        equity = p.read("equity")
        check("fund equity", equity, p.read("cash") + loan[4])
        shares = p.read("totalShares")
        check("shares", shares, sum(p.read("sharesOf", actor) for actor in role.values()))
        snapshot.update({"loanId": loan_id, "loanStatus": loan[1], "debt": loan[4],
                         "principal": loan[2], "interest": loan[3], "equity": equity, "shares": shares,
                         "activeLoans": p.read("activeLoanCount"), "locked": p.read("totalCollateral"),
                         "borrowerUSD": p.read("available", role["borrower1"], usd.address),
                         "borrowerETH": p.read("available", role["borrower1"], eth.address)})
        return snapshot


def verify_backup_failures(work, archive, sha):
    def interrupted_write(stream):
        stream.write(b"partial checkpoint")
        raise OSError("simulated write interruption")

    previous = work / "unchanged.zip"
    shutil.copyfile(archive, previous)
    try:
        atomic_file(previous, interrupted_write)
    except OSError:
        check("previous checkpoint survived an interrupted write", file_digest(previous), sha)
    else:
        raise ValueError("An interrupted checkpoint appeared successful")

    damaged = work / "corrupt.zip"
    with zipfile.ZipFile(archive) as before, zipfile.ZipFile(damaged, "w") as after:
        for name in before.namelist():
            content = before.read(name)
            if name == "state.json.gz":
                content = content[:-1] + bytes([content[-1] ^ 1])
            after.writestr(name, content)
    for sample, expected in ((archive, "0" * 64), (damaged, file_digest(damaged))):
        try:
            restore(work / "invalid", sample, expected)
        except ValueError:
            check("invalid backup rejected before install", (work / "invalid").exists(), False)
        else:
            raise ValueError("An invalid backup was accepted")


def exercise(work):
    source, clone, archive = work / "source", work / "restored", work / "live-loan.zip"
    init(source)
    try:
        init(source)
    except FileExistsError:
        pass
    else:
        raise RuntimeError("Init unexpectedly accepted an existing instance")
    with online(source, free_port()) as original:
        duplicate = subprocess.run([sys.executable, str(CLI), "start", "--home", str(source), "--port", str(free_port())],
                                   capture_output=True, text=True, timeout=10)
        check("second supervisor rejected", duplicate.returncode != 0 and "owns this instance" in duplicate.stderr, True)
        market = LiveMarket(source, original)
        loan_id, open_receipt = market.open_fixture()
        before = market.reconcile(loan_id)
        check("protected reserve", before["usd"]["protection"], USD)
        check("one outstanding loan", before["activeLoans"], 1)
        check("debt after one year", before["debt"], 540 * USD)
        saved_head = head(original)
        borrower = market.roles["borrower1"]
        original_nonce = original.rpc("eth_getTransactionCount", borrower, "latest")
        original_gas_balance = original.rpc("eth_getBalance", borrower, "latest")
        backup(source, archive)
    sha = file_digest(archive)
    with online(source, free_port()) as original:
        market = LiveMarket(source, original)
        check("source head after restart", head(original), saved_head)
        check("source balances after restart", market.reconcile(loan_id), before)
        verify_backup_failures(work, archive, sha)
        restore(clone, archive, sha)
        clone_port = free_port()
        with online(clone, clone_port) as isolated:
            after = LiveMarket(clone, isolated)
            check("restored canonical head", head(isolated), saved_head)
            check("restored economic state", after.reconcile(loan_id), before)
            check("restored opening receipt", isolated.rpc("eth_getTransactionReceipt", open_receipt["transactionHash"]), open_receipt)
            check("restored account nonce", isolated.rpc("eth_getTransactionCount", borrower, "latest"), original_nonce)
            check("restored native gas balance", isolated.rpc("eth_getBalance", borrower, "latest"), original_gas_balance)
            stale = inspect(clone, clone_port)
            check("stale price monitor", (stale["status"], stale["liquidatableIds"], stale["alerts"]),
                  ("warning", None, [{"level": "warning", "reason": "price_unavailable"}]))
            isolated.rpc("evm_setNextBlockTimestamp", saved_head["timestamp"] + 1)
            after.send("oracle", after.veyra, "publishPrice", 630 * USD)
            at_risk = inspect(clone, clone_port)
            check("liquidatable position monitor", (at_risk["status"], at_risk["liquidatableIds"], at_risk["alerts"]),
                  ("warning", [loan_id], [{"level": "warning", "reason": "liquidatable_positions"}]))
            isolated.rpc("evm_setNextBlockTimestamp", saved_head["timestamp"] + 2)
            close_receipt = after.send("borrower1", after.veyra, "repayAll", loan_id)
            final = after.reconcile(loan_id)
            settled = inspect(clone, clone_port)
            check("settled monitor", (settled["status"], settled["liquidatableIds"], settled["alerts"]), ("ok", [], []))
            interest = (500 * USD * 800 * (YEAR + 2)) // (10_000 * YEAR)
            check("full close", (final["loanStatus"], final["activeLoans"], final["debt"]), (2, 0, 0))
            check("released collateral", (final["locked"], final["borrowerETH"]), (0, ETH))
            check("borrower remaining USD", final["borrowerUSD"], 595 * USD - 500 * USD - interest)
            check("cash with interest received", final["usd"]["reserve"], 1000 * USD + interest)
            check("source untouched by isolated settlement", head(original), saved_head)
            check("source still active", market.reconcile(loan_id), before)
    return {"passed": True, "backupSha256": sha, "restoredHead": saved_head, "openingTx": open_receipt["transactionHash"],
            "repaymentTx": close_receipt["transactionHash"], "repaymentBlock": close_receipt["blockHash"],
            "sourceAfterRestart": before, "restoredAfterRepayment": final, "sourceUnchanged": True,
            "invalidDigestRejected": True, "damagedStateRejected": True, "interruptedWritePreservedBackup": True,
            "monitor": {"stale": stale, "liquidatable": at_risk, "settled": settled}}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, default=ROOT / "cache" / "operations" / "recovery-drill.json")
    args = parser.parse_args()
    with tempfile.TemporaryDirectory(prefix="veyra-drill-") as directory:
        report = exercise(Path(directory))
    args.output.parent.mkdir(exist_ok=True, parents=True)
    atomic_json(args.output, report)
    print(f"Recovery drill passed: {args.output}")


if __name__ == "__main__":
    main()
