"""Check the stamped debug APK and emit a receipt for its exact bytes."""

import hashlib
import re
import sys
from pathlib import Path
from zipfile import BadZipFile, ZipFile


def verify(apk_path: Path, revision: str, version: str) -> str:
    if not re.fullmatch(r"[0-9a-f]{40}", revision):
        raise ValueError("Expected a full Git revision.")
    if len(version) > 64 or not re.fullmatch(
        r"[0-9]+\.[0-9]+\.[0-9]+(?:-[A-Za-z0-9.-]+)?\+[1-9][0-9]*", version
    ):
        raise ValueError("Expected an app version and positive build number.")

    # Flutter debug mode stores the Dart kernel in the app's asset bundle.
    # Check the shipped archive rather than merely trusting the build command.
    with ZipFile(apk_path) as archive:
        kernel = archive.read("assets/flutter_assets/kernel_blob.bin")
    # Delimit the entire record so e.g. build 42 cannot match build 420.
    stamp = f"OSCC_REVIEW_V1|{revision}|{version}|END".encode("ascii")
    if stamp not in kernel:
        raise ValueError("Review source stamp was not found in the debug APK.")

    digest = hashlib.sha256()
    with apk_path.open("rb") as apk:
        for chunk in iter(lambda: apk.read(1024 * 1024), b""):
            digest.update(chunk)
    return (
        f"Source revision: {revision}\n"
        f"App version: {version}\n"
        f"APK SHA-256: {digest.hexdigest()}"
    )


def main() -> int:
    if len(sys.argv) != 4:
        print("Usage: verify_review_apk.py APK SOURCE_REVISION APP_VERSION", file=sys.stderr)
        return 2
    try:
        print(verify(Path(sys.argv[1]), sys.argv[2], sys.argv[3]))
    except (OSError, ValueError, KeyError, BadZipFile) as exc:
        print(f"Review APK verification failed: {exc}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
