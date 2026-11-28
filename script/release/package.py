"""Package the tagged project and its pinned forge-std dependency for GitHub Releases."""

import argparse
import hashlib
import io
import json
import re
import subprocess
from pathlib import Path
from zipfile import ZIP_DEFLATED, ZipFile

ROOT = Path(__file__).resolve().parents[2]
DEPENDENCY = "lib/forge-std"


def git(directory, *args):
    return subprocess.check_output(["git", "-C", directory, "-c", "core.autocrlf=false", *args])


def archive_into(destination, directory, commit, prefix):
    contents = git(directory, "archive", "--format=zip", f"--prefix={prefix}", commit)
    with ZipFile(io.BytesIO(contents)) as source:
        for entry in source.infolist():
            if not entry.is_dir():
                destination.writestr(entry, source.read(entry))


def package(version):
    commit = git(ROOT, "rev-parse", "--verify", f"refs/tags/{version}^{{commit}}").decode().strip()
    mode, kind, forge_std, path = git(ROOT, "ls-tree", commit, DEPENDENCY).decode().split()
    if (mode, kind, path) != ("160000", "commit", DEPENDENCY):
        raise ValueError("Expected a pinned forge-std submodule")
    git(ROOT / DEPENDENCY, "cat-file", "-e", f"{forge_std}^{{commit}}")
    name = f"veyra-{version}"
    output = ROOT / "cache" / "release"
    output.mkdir(parents=True, exist_ok=True)
    target = output / f"{name}.zip"
    with ZipFile(target, "w", compression=ZIP_DEFLATED) as bundle:
        archive_into(bundle, ROOT, commit, f"{name}/")
        archive_into(bundle, ROOT / DEPENDENCY, forge_std, f"{name}/{DEPENDENCY}/")
        identity = {"version": version, "commit": commit, "forgeStdCommit": forge_std}
        bundle.writestr(f"{name}/SOURCE_VERSION.json", json.dumps(identity, indent=2) + "\n")
    digest = hashlib.sha256(target.read_bytes()).hexdigest()
    target.with_suffix(".zip.sha256").write_text(f"{digest}  {target.name}\n", encoding="ascii")
    print(target)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("version", help="Git tag in the form vMAJOR.MINOR.PATCH")
    args = parser.parse_args()
    if not re.fullmatch(r"v\d+\.\d+\.\d+", args.version):
        parser.error("expected vMAJOR.MINOR.PATCH")
    package(args.version)
