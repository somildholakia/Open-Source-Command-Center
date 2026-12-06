"""Check the stamped debug APK and emit a receipt for its exact bytes."""

import hashlib
import os
import re
import stat
import sys
from pathlib import Path
from zipfile import BadZipFile, ZipFile
from zlib import error as ZipPayloadError


MIB = 1024 * 1024
MAX_APK = 256 * MIB
MAX_KERNEL = 128 * MIB
CHUNK_BYTES = MIB
KERNEL = "assets/flutter_assets/kernel_blob.bin"


def file_identity(info: os.stat_result) -> tuple[int, ...]:
    return (info.st_dev, info.st_ino, info.st_size, info.st_mtime_ns, info.st_ctime_ns)


def kernel_has_stamp(archive: ZipFile, stamp: bytes) -> bool:
    entries = [member for member in archive.infolist() if member.filename == KERNEL]
    if (len(entries) != 1 or entries[0].orig_filename != KERNEL
            or stat.S_ISLNK(entries[0].external_attr >> 16)
            or not 0 < entries[0].file_size <= MAX_KERNEL):
        raise ValueError("Expected one bounded Flutter debug kernel in the APK.")
    overlap = b""
    found = False
    read = 0
    # Read through EOF so the ZIP reader also checks the entire kernel CRC.
    with archive.open(entries[0]) as kernel:
        for chunk in iter(lambda: kernel.read(CHUNK_BYTES), b""):
            read += len(chunk)
            if read > MAX_KERNEL:
                raise ValueError("The Flutter debug kernel is too large.")
            if not found:
                window = overlap + chunk
                found = stamp in window
                overlap = window[-(len(stamp) - 1):]
    if read != entries[0].file_size:
        raise ValueError("The Flutter debug kernel length does not match the APK.")
    return found


def verify(apk_path: Path, revision: str, version: str) -> str:
    if not re.fullmatch(r"[0-9a-f]{40}", revision):
        raise ValueError("Expected a full Git revision.")
    if len(version) > 64 or not re.fullmatch(
        r"[0-9]+\.[0-9]+\.[0-9]+(?:-[A-Za-z0-9.-]+)?\+[1-9][0-9]*", version
    ):
        raise ValueError("Expected an app version and positive build number.")

    stamp = f"OSCC_REVIEW_V1|{revision}|{version}|END".encode("ascii")
    digest = hashlib.sha256()
    read = 0
    # Keep one file open for both the Dart stamp and the hash. A replacement
    # at the selected path must not pair one build's stamp with another hash.
    with apk_path.open("rb") as apk:
        before = os.fstat(apk.fileno())
        if not stat.S_ISREG(before.st_mode) or not 0 < before.st_size <= MAX_APK:
            raise ValueError("Expected a regular review APK within the size limit.")
        with ZipFile(apk) as archive:
            if not kernel_has_stamp(archive, stamp):
                raise ValueError("Review source stamp was not found in the debug APK.")
        apk.seek(0)
        for chunk in iter(lambda: apk.read(CHUNK_BYTES), b""):
            read += len(chunk)
            if read > before.st_size:
                raise ValueError("The selected APK changed during verification.")
            digest.update(chunk)
        if (read != before.st_size
                or file_identity(before) != file_identity(os.fstat(apk.fileno()))
                or file_identity(before) != file_identity(apk_path.stat())):
            raise ValueError("The selected APK changed during verification.")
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
    except (OSError, ValueError, KeyError, BadZipFile, RuntimeError, ZipPayloadError) as exc:
        print(f"Review APK verification failed: {exc}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
