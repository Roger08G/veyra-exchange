"""Manage a private, resumable Veyra chain on localhost. See docs/operacion.md."""

import argparse
import json
import os
import secrets
import shutil
import signal
import socket
import subprocess
import sys
import time
import uuid
from contextlib import contextmanager, suppress
from pathlib import Path
from tempfile import TemporaryDirectory
from urllib.error import URLError

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "verify"))
from anvil import Market, Node, ROLES, command
from checkpoint import FORMAT, atomic_file, atomic_json, capture, digest, file_digest, head, unpack, verify_market

SNAPSHOT = "checkpoint.zip"
INTERVAL = 2


def read(path):
    return json.loads(path.read_text(encoding="utf-8"))


def free_port():
    with socket.socket() as sock:
        sock.bind(("127.0.0.1", 0))
        return sock.getsockname()[1]


@contextmanager
def exclusive(home):
    with (home / "instance.lock").open("a+b") as lock:
        if lock.tell() == 0:
            lock.write(b"0")
            lock.flush()
        lock.seek(0)
        try:
            if os.name == "nt":
                import msvcrt
                msvcrt.locking(lock.fileno(), msvcrt.LK_NBLCK, 1)
            else:
                import fcntl
                fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except OSError as exc:
            raise RuntimeError("Another supervisor owns this instance") from exc
        yield


def stop_child(child):
    if child.poll() is None:
        child.terminate()
        try:
            child.wait(timeout=5)
        except subprocess.TimeoutExpired:
            child.kill()
            child.wait()


@contextmanager
def local_node(port, state=None):
    if not 1 <= port <= 65535:
        raise ValueError("Port must be between 1 and 65535")
    with socket.socket() as probe:
        probe.bind(("127.0.0.1", port))
    args = ["anvil", "--host", "127.0.0.1", "--port", str(port), "--chain-id", "31337",
            "--hardfork", "cancun", "--gas-limit", "30000000", "--order", "fifo", "--quiet", "--no-cors",
            "--preserve-historical-states", "--accounts", str(len(ROLES))]
    if state is not None:
        args += ["--load-state", str(state)]
    child = subprocess.Popen(args, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                             creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0))
    node = Node(f"http://127.0.0.1:{port}")
    try:
        deadline = time.monotonic() + 12
        while child.poll() is None and time.monotonic() < deadline:
            try:
                node.rpc("eth_chainId")
                break
            except (URLError, ConnectionError):
                time.sleep(0.05)
        else:
            raise RuntimeError(f"Anvil did not start on 127.0.0.1:{port}")
        yield node, child
    finally:
        stop_child(child)


def descriptor(node, report):
    receipts = report["deploymentReceipts"]
    first = min(receipts, key=lambda tx: int(tx["blockNumber"], 16))
    return {
        "schema": FORMAT, "chainId": 31337, "anvil": command("anvil", "--version").splitlines()[0],
        "instanceId": str(uuid.uuid4()), "contracts": report["contracts"], "roles": report["roles"],
        "deploymentBlock": int(first["blockNumber"], 16), "deploymentBlockHash": first["blockHash"],
        "deploymentTransactions": [tx["transactionHash"] for tx in receipts],
        "runtimeSha256": {name: digest(bytes.fromhex(node.rpc("eth_getCode", addr, "latest")[2:]))
                          for name, addr in report["contracts"].items()},
    }


def init(home):
    # Refuse existing or partially initialized directories, including an older market.
    home.mkdir(parents=True, exist_ok=False)
    with exclusive(home), local_node(free_port()) as (node, _):
        # Give each fresh deployment its own block identity, even with the same dev senders/nonces.
        node.rpc("anvil_setCoinbase", "0x" + secrets.token_hex(20))
        report = {}
        Market(node, report)
        identity = descriptor(node, report)
        capture(node, identity, home / SNAPSHOT)
        atomic_json(home / "instance.json", identity)
        print(f"Initialized {identity['instanceId']} at {home}", flush=True)


def check_loaded(node, identity, checkpoint_head):
    if head(node) != checkpoint_head:
        raise ValueError("Restored chain head differs from checkpoint")
    verify_market(node, identity)


def node_for_session(session):
    return Node(f"http://127.0.0.1:{int(session['port'])}")


def stale_supervisor(home, identity):
    path = home / "running.json"
    if path.exists():
        node = node_for_session(read(path))
        try:
            node.rpc("eth_chainId")
        except (URLError, ConnectionError):
            return
        verify_market(node, identity)
        raise RuntimeError("Anvil still serves the previous session. Export a live backup before recovery.")


def serve(home, port):
    with exclusive(home), TemporaryDirectory() as temp:
        identity = read(home / "instance.json")
        stale_supervisor(home, identity)
        plain_state = Path(temp) / "state.json"
        backup_identity, saved_head = unpack(home / SNAPSHOT, plain_state)
        if identity != backup_identity:
            raise ValueError("Checkpoint belongs to a different instance")
        with local_node(port, plain_state) as (node, child):
            check_loaded(node, identity, saved_head)
            session = {"id": str(uuid.uuid4()), "port": port, "pid": child.pid}
            session_path, stop_path = home / "running.json", home / "stop-request.json"
            stop_path.unlink(missing_ok=True)
            atomic_json(session_path, session)
            print(f"Serving {identity['instanceId']} at {node.url}, block {saved_head['number']}", flush=True)
            keyboard_stop = False
            try:
                while child.poll() is None:
                    request = {}
                    try:
                        request = read(stop_path) if stop_path.exists() else {}
                        if keyboard_stop or request.get("id") == session["id"]:
                            node.rpc("evm_setAutomine", False)
                            if any(int(count, 16) for count in node.rpc("txpool_status").values()):
                                raise RuntimeError("Pending transactions must be settled before stopping")
                            saved_head = capture(node, identity, home / SNAPSHOT)
                            atomic_json(home / "stopped.json", {"id": session["id"], "head": saved_head})
                            print(f"Final checkpoint: {saved_head['number']} {saved_head['hash']}", flush=True)
                            return
                        if head(node) != saved_head:
                            saved_head = capture(node, identity, home / SNAPSHOT)
                        time.sleep(INTERVAL)
                    except KeyboardInterrupt:
                        keyboard_stop = True
                    except (OSError, RuntimeError, ValueError) as exc:
                        print(f"Checkpoint failed. Anvil is still serving: {exc}", file=sys.stderr, flush=True)
                        if keyboard_stop or request.get("id") == session["id"]:
                            node.rpc("evm_setAutomine", True)
                            keyboard_stop = False
                            if request:
                                # A full or read-only volume can also prevent persisting the diagnostic.
                                # Keep the live market available for export to another volume.
                                with suppress(OSError):
                                    atomic_json(home / "stop-error.json", {"request": request.get("request"), "error": str(exc)})
                                    stop_path.unlink(missing_ok=True)
                        time.sleep(INTERVAL)
                raise RuntimeError("Anvil exited unexpectedly. The last durable checkpoint is available.")
            finally:
                stop_child(child)
                session_path.unlink(missing_ok=True)
                stop_path.unlink(missing_ok=True)


def stop(home):
    session = read(home / "running.json")
    verify_market(node_for_session(session), read(home / "instance.json"))
    request = str(uuid.uuid4())
    atomic_json(home / "stop-request.json", {"id": session["id"], "request": request})
    deadline = time.monotonic() + 30
    while time.monotonic() < deadline:
        failed = home / "stop-error.json"
        if failed.exists():
            error = read(failed)
            if error.get("request") == request:
                raise RuntimeError(f"Shutdown deferred: {error['error']}")
        if not (home / "running.json").exists():
            if read(home / "stopped.json")["id"] != session["id"]:
                raise RuntimeError("The session ended without confirming its final checkpoint")
            print(f"Stopped; checkpoint {home / SNAPSHOT}")
            return
        time.sleep(0.1)
    raise TimeoutError("Supervisor did not acknowledge the stop request")


def copy_backup(source, target):
    def write(out):
        with source.open("rb") as inp:
            shutil.copyfileobj(inp, out)
    atomic_file(target, write, replace=False)


def backup(home, output):
    if output.exists():
        raise FileExistsError(f"Backup already exists: {output}")
    identity = read(home / "instance.json")
    running = home / "running.json"
    if running.exists():
        chain_head = capture(node_for_session(read(running)), identity, output, replace=False)
    else:
        with exclusive(home), TemporaryDirectory() as temp:
            owner, chain_head = unpack(home / SNAPSHOT, Path(temp) / "state.json")
            if owner != identity:
                raise ValueError("Instance and local checkpoint differ")
            copy_backup(home / SNAPSHOT, output)
    print(f"Block {chain_head['number']} {chain_head['hash']}\nSHA-256 {file_digest(output)}\n{output}", flush=True)


def restore(home, source, expected_digest):
    if home.exists():
        raise FileExistsError(f"Restore requires a new directory: {home}")
    with TemporaryDirectory() as temp:
        # Verify and install exactly the same bytes, even if the source path changes concurrently.
        staged = Path(temp) / SNAPSHOT
        shutil.copyfile(source, staged)
        plain_state = Path(temp) / "state.json"
        identity, checkpoint_head = unpack(staged, plain_state, expected_digest)
        with local_node(free_port(), plain_state) as (node, _):
            check_loaded(node, identity, checkpoint_head)
        home.mkdir(parents=True, exist_ok=False)
        with exclusive(home):
            copy_backup(staged, home / SNAPSHOT)
            atomic_json(home / "instance.json", identity)
        print(f"Restored {identity['instanceId']} at block {checkpoint_head['number']} to {home}", flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="action", required=True)
    for name in ("init", "start", "stop", "backup", "restore"):
        action = sub.add_parser(name)
        action.add_argument("--home", type=Path, required=True)
        if name == "start":
            action.add_argument("--port", type=int, default=8545)
        if name == "backup":
            action.add_argument("--output", type=Path, required=True)
        if name == "restore":
            action.add_argument("--from", dest="source", type=Path, required=True)
            action.add_argument("--sha256", required=True)
    args = parser.parse_args()
    home = args.home.resolve()
    if args.action == "init":
        init(home)
    elif args.action == "start":
        if hasattr(signal, "SIGTERM"):
            def interrupted(_number, _frame):
                raise KeyboardInterrupt
            signal.signal(signal.SIGTERM, interrupted)
        serve(home, args.port)
    elif args.action == "stop":
        stop(home)
    elif args.action == "backup":
        backup(home, args.output.resolve())
    else:
        restore(home, args.source.resolve(), args.sha256)


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, RuntimeError, subprocess.CalledProcessError) as exc:
        print(getattr(exc, "stderr", None) or str(exc), file=sys.stderr)
        sys.exit(1)
