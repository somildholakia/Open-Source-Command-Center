"""Verify the Command Center GitHub Actions review ZIP before installing its APK."""

import argparse
import hashlib
import re
import stat
import sys
from pathlib import Path
from tempfile import TemporaryDirectory
from zipfile import BadZipFile, ZipFile
from zlib import error as ZipPayloadError

from prepare_android_qa import REVISION, ReviewError, read_verified_receipt, render_manual_report
from smoke_review_apk_entry import parse_palette_evidence, parse_system_evidence, render_smoke_evidence

APK = "app-debug.apk"
RECEIPT = "build-evidence.txt"
SMOKE = "emulator-smoke-evidence.md"
MANUAL = "manual-android-qa.md"
MIB = 1024 * 1024
MAX_ZIP = 256 * MIB
KERNEL = "assets/flutter_assets/kernel_blob.bin"
LIMITS = {APK: 256 * MIB, RECEIPT: 2048, SMOKE: 16 * 1024, MANUAL: 16 * 1024}


def require_size(size: int, limit: int) -> None:
    if not 0 < size <= limit:
        raise ReviewError("A review ZIP member or the archive itself exceeds its allowed size.")


def verify_archive(
    archive_path: Path,
    revision: str,
    expected_digest: str | None,
    *,
    require_painted_theme: bool = False,
    require_system_restart: bool = False,
) -> str:
    if not REVISION.fullmatch(revision):
        raise ReviewError("Use the full expected Git revision from the review.")
    if expected_digest is not None:
        expected_digest = expected_digest.removeprefix("sha256:").lower()
        if not re.fullmatch(r"[0-9a-f]{64}", expected_digest):
            raise ReviewError("Use the published SHA-256 of the ZIP (not the APK).")

    try:
        with archive_path.open("rb") as source:
            source.seek(0, 2)
            require_size(source.tell(), MAX_ZIP)
            source.seek(0)
            digest = hashlib.sha256()
            for chunk in iter(lambda: source.read(MIB), b""):
                digest.update(chunk)
            archive_digest = digest.hexdigest()
            if expected_digest is not None and expected_digest != archive_digest:
                raise ReviewError("The ZIP SHA-256 does not match the published digest.")
            source.seek(0)
            with ZipFile(source) as archive, TemporaryDirectory(prefix="oscc-review-") as directory:
                members = archive.infolist()
                if len(members) != len(LIMITS) or {m.filename for m in members} != LIMITS.keys():
                    raise ReviewError("Expected exactly the four unmodified review ZIP files.")
                for member in members:
                    require_size(member.file_size, LIMITS[member.filename])
                    if member.orig_filename != member.filename or stat.S_ISLNK(
                        member.external_attr >> 16
                    ):
                        raise ReviewError("The review ZIP contains a non-regular file.")

                # Copy only the two files used by the existing stamp/receipt
                # checker, to fixed ephemeral paths. Never extract arbitrary
                # names or install anything supplied by the archive.
                root = Path(directory)
                apk = root / APK
                with archive.open(APK) as member, apk.open("xb") as output:
                    written = 0
                    for chunk in iter(lambda: member.read(MIB), b""):
                        written += len(chunk)
                        require_size(written, LIMITS[APK])
                        output.write(chunk)
                with ZipFile(apk) as embedded:
                    kernel_entries = [info for info in embedded.infolist() if info.filename == KERNEL]
                    if len(kernel_entries) != 1 or not 0 < kernel_entries[0].file_size <= 128 * MIB:
                        raise ReviewError("Expected one bounded Flutter debug kernel in the APK.")
                receipt = root / RECEIPT
                receipt.write_bytes(archive.read(RECEIPT))
                verified = read_verified_receipt(apk, receipt, revision)
                report = read_report(archive, SMOKE)
                palette = parse_palette_evidence(report)
                system = parse_system_evidence(report)
                if (system is not None and palette is None) or report != render_smoke_evidence(
                    verified, palette, system
                ):
                    raise ReviewError("Emulator evidence does not match the verified APK and CI template.")
                if (require_painted_theme or require_system_restart) and palette is None:
                    raise ReviewError("The exact APK must include painted Settings theme evidence.")
                if require_system_restart and system is None:
                    raise ReviewError("The exact APK must include System theme restart evidence.")
                if read_report(archive, MANUAL) != render_manual_report(verified):
                    raise ReviewError("The manual checklist is not blank or does not match the verified APK.")
    except (OSError, BadZipFile, EOFError, UnicodeError, RuntimeError, ZipPayloadError):
        raise ReviewError("The review ZIP or embedded APK could not be read intact.") from None

    digest_status = "matches the published digest" if expected_digest is not None else "recorded only"
    palette_status = (
        "Archived Settings scaffold samples match Dark, Light, and restarted Light."
        if palette is not None
        else "The archived emulator report only checked the saved theme selection, not its paint."
    )
    system_status = (
        "Archived System preference persisted through process restart and followed Android.\n"
        if system is not None
        else ""
    )
    return (
        "Review ZIP preflight passed.\n"
        f"{verified}\n"
        f"ZIP SHA-256: {archive_digest} ({digest_status}).\n"
        "The archived emulator report matches the APK receipt. Manual QA remains NOT RUN.\n"
        f"{palette_status}\n{system_status}"
        "No device, TalkBack, live sign-in, or release signing was verified by this command."
    )


def read_report(archive: ZipFile, name: str) -> str:
    return archive.read(name).decode("utf-8").replace("\r\n", "\n")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--archive", type=Path, required=True, help="downloaded GitHub Actions ZIP")
    parser.add_argument("--revision", required=True, help="expected full review commit")
    parser.add_argument("--archive-sha256", help="optional trusted ZIP digest from the workflow")
    parser.add_argument(
        "--require-painted-theme", action="store_true",
        help="require Settings palette evidence on newly produced review artifacts",
    )
    parser.add_argument(
        "--require-system-restart", action="store_true",
        help="also require the independent System preference restart/follow check",
    )
    args = parser.parse_args()
    try:
        result = verify_archive(
            args.archive, args.revision, args.archive_sha256,
            require_painted_theme=args.require_painted_theme,
            require_system_restart=args.require_system_restart,
        )
    except ReviewError as exc:
        print(f"Android review ZIP preflight stopped: {exc}", file=sys.stderr)
        return 1
    print(result)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
