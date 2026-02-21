#!/usr/bin/env python3
from __future__ import annotations

import argparse
import shutil
import signal
import sys
import time
from pathlib import Path

EXTENSION_MAP = {
    "pdf": ".pdf",
    "images": {
        ".jpg",
        ".jpeg",
        ".png",
        ".gif",
        ".bmp",
        ".tiff",
        ".tif",
        ".webp",
        ".heic",
        ".heif",
        ".svg",
        ".raw",
    },
    "videos": {
        ".mp4",
        ".mkv",
        ".avi",
        ".mov",
        ".wmv",
        ".flv",
        ".webm",
        ".m4v",
        ".3gp",
    },
    "audio": {
        ".mp3",
        ".wav",
        ".flac",
        ".aac",
        ".ogg",
        ".m4a",
    },
    "archives": {
        ".zip",
        ".rar",
        ".7z",
        ".tar",
        ".gz",
        ".bz2",
        ".xz",
    },
    "documents": {
        ".doc",
        ".docx",
        ".txt",
        ".rtf",
        ".md",
    },
    "spreadsheets": {
        ".xls",
        ".xlsx",
        ".csv",
        ".ods",
    },
    "presentations": {
        ".ppt",
        ".pptx",
        ".key",
        ".odp",
    },
    "code": {
        ".py",
        ".js",
        ".ts",
        ".java",
        ".c",
        ".cpp",
        ".h",
        ".cs",
        ".go",
        ".rs",
        ".html",
        ".css",
        ".json",
        ".xml",
        ".yaml",
        ".yml",
    },
    "installers": {
        ".dmg",
        ".pkg",
        ".exe",
        ".msi",
        ".deb",
        ".rpm",
    },
}

# Files with these suffixes are often still downloading.
TEMP_SUFFIXES = {
    ".crdownload",
    ".download",
    ".part",
    ".tmp",
}

SKIP_NAMES = {
    ".ds_store",
}


def destination_folder(file_path: Path) -> str:
    ext = file_path.suffix.lower()
    if ext == EXTENSION_MAP["pdf"]:
        return "PDFs"

    buckets = {
        "Images": EXTENSION_MAP["images"],
        "Videos": EXTENSION_MAP["videos"],
        "Audio": EXTENSION_MAP["audio"],
        "Archives": EXTENSION_MAP["archives"],
        "Documents": EXTENSION_MAP["documents"],
        "Spreadsheets": EXTENSION_MAP["spreadsheets"],
        "Presentations": EXTENSION_MAP["presentations"],
        "Code": EXTENSION_MAP["code"],
        "Installers": EXTENSION_MAP["installers"],
    }

    for name, exts in buckets.items():
        if ext in exts:
            return name

    return "Others"


def should_skip(path: Path, managed_folders: set[str]) -> bool:
    if path.name.lower() in SKIP_NAMES:
        return True

    if path.parent.name in managed_folders:
        return True

    if path.is_file() and path.suffix.lower() in TEMP_SUFFIXES:
        return True

    return False


def unique_target_path(target: Path) -> Path:
    if not target.exists():
        return target

    stem = target.stem
    suffix = target.suffix
    parent = target.parent
    count = 1

    while True:
        candidate = parent / f"{stem} ({count}){suffix}"
        if not candidate.exists():
            return candidate
        count += 1


def move_file(file_path: Path, dry_run: bool = False) -> bool:
    folder_name = destination_folder(file_path)
    target_dir = file_path.parent / folder_name
    destination = unique_target_path(target_dir / file_path.name)

    if dry_run:
        print(f"[DRY-RUN] {file_path.name} -> {destination.parent.name}/{destination.name}")
        return True

    try:
        target_dir.mkdir(parents=True, exist_ok=True)
        shutil.move(str(file_path), str(destination))
        print(f"Moved: {file_path.name} -> {destination.parent.name}/{destination.name}")
        return True
    except PermissionError:
        print(f"Skipped (permission): {file_path}")
    except FileNotFoundError:
        # File may have been removed by another process.
        pass
    except Exception as exc:
        print(f"Error moving {file_path}: {exc}")

    return False


def move_folder(folder_path: Path, dry_run: bool = False) -> bool:
    target_dir = folder_path.parent / "Folders"
    destination = unique_target_path(target_dir / folder_path.name)

    if dry_run:
        print(f"[DRY-RUN] {folder_path.name}/ -> {destination.parent.name}/{destination.name}/")
        return True

    try:
        target_dir.mkdir(parents=True, exist_ok=True)
        shutil.move(str(folder_path), str(destination))
        print(f"Moved: {folder_path.name}/ -> {destination.parent.name}/{destination.name}/")
        return True
    except PermissionError:
        print(f"Skipped (permission): {folder_path}")
    except FileNotFoundError:
        pass
    except Exception as exc:
        print(f"Error moving {folder_path}: {exc}")

    return False


def organize_once(downloads_dir: Path, dry_run: bool = False) -> tuple[int, int]:
    managed_folders = {
        "PDFs",
        "Images",
        "Videos",
        "Audio",
        "Archives",
        "Documents",
        "Spreadsheets",
        "Presentations",
        "Code",
        "Installers",
        "Others",
        "Folders",
    }

    moved = 0
    seen = 0

    for path in downloads_dir.iterdir():
        if should_skip(path, managed_folders):
            continue

        if path.is_dir():
            if path.name in managed_folders:
                continue
            seen += 1
            if move_folder(path, dry_run=dry_run):
                moved += 1
            continue

        if not path.is_file():
            continue

        seen += 1
        if move_file(path, dry_run=dry_run):
            moved += 1

    return moved, seen


def watch(downloads_dir: Path, interval: int, dry_run: bool = False) -> None:
    print(f"Watching {downloads_dir} every {interval}s. Press Ctrl+C to stop.")
    print("Running initial organize pass...")
    moved, scanned = organize_once(downloads_dir, dry_run=dry_run)
    print(f"Initial pass complete: moved {moved} of {scanned} scanned files")

    running = True

    def stop_handler(_signum, _frame):
        nonlocal running
        running = False

    signal.signal(signal.SIGINT, stop_handler)
    signal.signal(signal.SIGTERM, stop_handler)

    cycle = 0
    while running:
        cycle += 1
        moved, scanned = organize_once(downloads_dir, dry_run=dry_run)
        if moved:
            print(f"Cycle {cycle}: moved {moved} of {scanned} scanned files")
        else:
            print(f"Cycle {cycle}: no changes (scanned {scanned})")
        time.sleep(interval)

    print("Stopped watcher.")


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Organize downloads into type-based folders."
    )
    parser.add_argument(
        "--watch",
        action="store_true",
        help="Continuously watch and organize new files",
    )
    parser.add_argument(
        "--interval",
        type=int,
        default=5,
        help="Polling interval in seconds for --watch mode (default: 5)",
    )
    parser.add_argument(
        "--dry-run",
        action="store_true",
        help="Show what would move without moving files",
    )

    return parser.parse_args()


def main() -> int:
    args = parse_args()
    downloads_dir = (Path.home() / "Downloads").resolve()

    if not downloads_dir.exists() or not downloads_dir.is_dir():
        print(f"Downloads folder not found: {downloads_dir}")
        return 1

    if args.watch:
        watch(downloads_dir, interval=args.interval, dry_run=args.dry_run)
        return 0

    moved, scanned = organize_once(downloads_dir, dry_run=args.dry_run)
    print(f"Done. Moved {moved} of {scanned} file(s).")
    return 0


if __name__ == "__main__":
    sys.exit(main())
