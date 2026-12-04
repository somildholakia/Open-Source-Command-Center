"""Copy only public Gradle Maven dependency files and metadata for CI."""

import argparse
import re
import shutil
from pathlib import Path

METADATA = re.compile(r"metadata-2\.[0-9]+")


def ignore_local_state(directory: str, names: list[str]) -> list[str]:
    return [
        name for name in names
        if name.endswith(".lock") or name == "gc.properties"
        or (Path(directory) / name).is_symlink()
    ]


def stage(gradle_home: Path, destination: Path) -> bool:
    source = gradle_home / "caches" / "modules-2"
    files = source / "files-2.1"
    if files.is_symlink() or not files.is_dir() or not any(files.iterdir()):
        return False

    # No published cache depends on an existing or prefix-matched archive.
    # Leave any such directory unused; normal dependency resolution remains.
    if destination.exists() or destination.is_symlink():
        return False
    metadata = [
        child for child in sorted(source.iterdir())
        if METADATA.fullmatch(child.name) and not child.is_symlink() and child.is_dir()
    ]
    if not metadata:
        return False

    target = destination / "modules-2"
    target.mkdir(parents=True)
    for folder in [files, *metadata]:
        shutil.copytree(folder, target / folder.name, ignore=ignore_local_state)
    return True


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("gradle_home", type=Path)
    parser.add_argument("destination", type=Path)
    args = parser.parse_args()
    try:
        staged = stage(args.gradle_home, args.destination)
    except OSError:
        # Cache staging is an optimization, not a substitute for CI evidence.
        staged = False
    print("staged=" + ("true" if staged else "false"))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
