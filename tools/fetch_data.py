#!/usr/bin/env python3
"""Download the raw data of a study into its original_data/ folder.

Raw data are not stored in the Git repository. Each study folder lists its
raw files in sources.csv with the columns

    file,url,sha256,bytes

where `file` is the path below original_data/ and `url` is a direct download
link. This script downloads every listed file and compares it with the
recorded checksum.

    python3 tools/fetch_data.py studies/smith2020_gambles
    python3 tools/fetch_data.py studies/smith2020_gambles --update

--update writes the checksum and size of each downloaded file into
sources.csv. Use it once, when you prepare a submission. Files that are
already present with the right checksum are not downloaded again.

Uses the Python standard library only.
"""
import argparse
import csv
import hashlib
import pathlib
import sys
import urllib.request

COLUMNS = ["file", "url", "sha256", "bytes"]


def sha256(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for block in iter(lambda: f.read(1 << 20), b""):
            h.update(block)
    return h.hexdigest()


def download(url, target):
    target.parent.mkdir(parents=True, exist_ok=True)
    part = target.with_name(target.name + ".part")
    request = urllib.request.Request(url, headers={"User-Agent": "trace-101-fetch"})
    with urllib.request.urlopen(request) as response, open(part, "wb") as out:
        for block in iter(lambda: response.read(1 << 20), b""):
            out.write(block)
    part.replace(target)


def read_sources(path):
    with open(path, newline="", encoding="utf-8") as f:
        reader = csv.DictReader(f)
        if reader.fieldnames != COLUMNS:
            sys.exit(f"{path}: the header must be {','.join(COLUMNS)}")
        return list(reader)


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("study", type=pathlib.Path, help="study folder, e.g. studies/smith2020_gambles")
    parser.add_argument("--update", action="store_true", help="write checksums and sizes into sources.csv")
    args = parser.parse_args()

    sources = args.study / "sources.csv"
    if not sources.is_file():
        sys.exit(f"{sources} not found")
    rows = read_sources(sources)
    if not rows:
        sys.exit(f"{sources} lists no files")

    root = (args.study / "original_data").resolve()
    failed = 0
    for row in rows:
        target = (root / row["file"]).resolve()
        if root not in target.parents:
            sys.exit(f"{row['file']}: the path must stay inside original_data/")
        known = row["sha256"].strip().lower()
        if not (target.is_file() and known and sha256(target) == known):
            print(f"download  {row['file']}")
            try:
                download(row["url"], target)
            except Exception as error:  # report and continue with the next file
                print(f"FAILED    {row['file']}: {error}")
                failed += 1
                continue
        found = sha256(target)
        if args.update:
            row["sha256"], row["bytes"] = found, str(target.stat().st_size)
        elif not known:
            print(f"FAILED    {row['file']}: no checksum in sources.csv (run with --update)")
            failed += 1
            continue
        elif found != known:
            print(f"FAILED    {row['file']}: checksum differs from sources.csv")
            failed += 1
            continue
        print(f"ok        {row['file']}")

    if args.update:
        with open(sources, "w", newline="", encoding="utf-8") as f:
            writer = csv.DictWriter(f, fieldnames=COLUMNS, lineterminator="\n")
            writer.writeheader()
            writer.writerows(rows)
        print(f"updated   {sources}")
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()
