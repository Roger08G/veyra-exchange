"""Atomic, hash-checked Anvil checkpoints. Archives contain public chain state."""

import gzip
import hashlib
import json
import os
import shutil
import tempfile
import time
import zipfile
from pathlib import Path

FORMAT = 1


def digest(data):
    return hashlib.sha256(data).hexdigest()


def file_digest(path):
    with path.open("rb") as source:
        value = hashlib.sha256()
        for part in iter(lambda: source.read(1024 * 1024), b""):
            value.update(part)
        return value.hexdigest()


def json_bytes(value):
    return (json.dumps(value, sort_keys=True, indent=2) + "\n").encode()


def atomic_file(path, write, replace=True):
    """A failed or concurrent export never exposes a partial checkpoint as complete."""
    with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as scratch:
        temporary = Path(scratch.name)
        try:
            write(scratch)
            scratch.flush()
            os.fsync(scratch.fileno())
        except BaseException:
            scratch.close()
            temporary.unlink(missing_ok=True)
            raise
    try:
        if replace:
            os.replace(temporary, path)
        elif os.name == "nt":
            # Windows rename is atomic and fails when the destination exists.
            os.rename(temporary, path)
        else:
            os.link(temporary, path)
        if os.name != "nt":
            fd = os.open(path.parent, os.O_RDONLY)
            try:
                os.fsync(fd)
            finally:
                os.close(fd)
    finally:
        temporary.unlink(missing_ok=True)


def atomic_json(path, value):
    atomic_file(path, lambda file: file.write(json_bytes(value)))


def head(node):
    block = node.rpc("eth_getBlockByNumber", "latest", False)
    return {"number": int(block["number"], 16), "hash": block["hash"], "timestamp": int(block["timestamp"], 16)}


def verify_market(node, identity):
    if int(node.rpc("eth_chainId"), 16) != identity["chainId"]:
        raise ValueError("Unexpected chain ID")
    anchor = node.rpc("eth_getBlockByNumber", hex(identity["deploymentBlock"]), False)
    if not anchor or anchor["hash"] != identity["deploymentBlockHash"]:
        raise ValueError("Deployment block does not belong to this instance")
    if set(node.rpc("eth_accounts")) != set(identity["roles"].values()):
        raise ValueError("The local signer addresses differ from the instance")
    for name, address in identity["contracts"].items():
        code = bytes.fromhex(node.rpc("eth_getCode", address, "latest")[2:])
        if not code or digest(code) != identity["runtimeSha256"][name]:
            raise ValueError(f"Runtime code differs: {name}")
    for tx in identity["deploymentTransactions"]:
        receipt = node.rpc("eth_getTransactionReceipt", tx)
        if not receipt or int(receipt["status"], 16) != 1:
            raise ValueError(f"Missing confirmed deployment receipt: {tx}")


def capture(node, identity, target, replace=True):
    verify_market(node, identity)
    for _ in range(5):
        before = head(node)
        # true includes historical states, receipts and blocks for accounting replay.
        packed = bytes.fromhex(node.rpc("anvil_dumpState", True)[2:])
        if head(node) == before:
            break
        time.sleep(0.05)
    else:
        raise RuntimeError("Chain advanced during the backup. Pause submissions and retry.")
    saved = {"schema": FORMAT, "head": before, "stateSha256": digest(packed),
             "identitySha256": digest(json_bytes(identity))}

    def write(stream):
        with zipfile.ZipFile(stream, "w", compression=zipfile.ZIP_STORED) as archive:
            archive.writestr("instance.json", json_bytes(identity))
            archive.writestr("checkpoint.json", json_bytes(saved))
            archive.writestr("state.json.gz", packed)

    atomic_file(target, write, replace)
    return before


def unpack(archive_path, state_path, trusted_digest=None):
    if trusted_digest is not None and file_digest(archive_path) != trusted_digest.lower():
        raise ValueError("Backup SHA-256 differs from the supplied digest")
    with zipfile.ZipFile(archive_path) as archive:
        if sorted(archive.namelist()) != ["checkpoint.json", "instance.json", "state.json.gz"]:
            raise ValueError("Unexpected checkpoint contents")
        identity = json.loads(archive.read("instance.json"))
        saved = json.loads(archive.read("checkpoint.json"))
        if identity["schema"] != FORMAT or saved["schema"] != FORMAT:
            raise ValueError("Unsupported checkpoint version")
        if digest(json_bytes(identity)) != saved["identitySha256"]:
            raise ValueError("Damaged instance descriptor")
        with archive.open("state.json.gz") as packed:
            calculated = hashlib.sha256()
            for part in iter(lambda: packed.read(1024 * 1024), b""):
                calculated.update(part)
            if calculated.hexdigest() != saved["stateSha256"]:
                raise ValueError("Damaged Anvil state")
        with archive.open("state.json.gz") as packed, gzip.GzipFile(fileobj=packed) as plain, state_path.open("wb") as out:
            shutil.copyfileobj(plain, out)
    return identity, saved["head"]
