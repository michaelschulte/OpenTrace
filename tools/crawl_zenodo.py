#!/usr/bin/env python3
"""Copy the Zenodo records of all studies into one folder.

    python3 tools/crawl_zenodo.py /path/to/joint_folder
    python3 tools/crawl_zenodo.py /path/to/joint_folder --list

For every folder in studies/, the script reads the Zenodo DOI from the
README, asks Zenodo for the files of that record, and downloads them to

    <joint_folder>/<study_id>/<file>

Files that are already present with the right checksum are skipped, so the
script can be run regularly. It writes <joint_folder>/manifest.csv with one
row per file, and it reports records that are missing or incomplete.

For every study it also writes studies/<study_id>/sample.json: the study
information and the first trials of the first participant, taken from
processed_data.zip. Commit these files after a run.

Finally it compares the studies with the records of the Trace-101 community
on Zenodo and names those that are in one list but not in the other.

--list  shows what would be downloaded, without downloading.

Run by the maintainers. Uses the Python standard library only.
"""
import argparse
import csv
import hashlib
import json
import os
import pathlib
import re
import sys
import urllib.error
import urllib.request
import zipfile

REPO = pathlib.Path(__file__).resolve().parent.parent
API = os.environ.get("TRACE101_ZENODO_API", "https://zenodo.org/api").rstrip("/")
DOI = re.compile(r"10\.5281/zenodo\.(\d+)")
AGENT = {"User-Agent": "trace-101-crawler"}
COMMUNITY = "trace-101"
SAMPLE_TRIALS = 3
SAMPLE_MAX_JSON_BYTES = 4_000_000_000


def md5(path):
    h = hashlib.md5()
    with open(path, "rb") as f:
        for block in iter(lambda: f.read(1 << 20), b""):
            h.update(block)
    return h.hexdigest()


def get_record(rid):
    request = urllib.request.Request(f"{API}/records/{rid}", headers=AGENT)
    with urllib.request.urlopen(request, timeout=60) as response:
        return json.load(response)


def community_records():
    """Published records of the community: record ID to title (latest versions only)."""
    found, url = {}, f"{API}/communities/{COMMUNITY}/records?size=25"
    while url:
        with urllib.request.urlopen(urllib.request.Request(url, headers=AGENT), timeout=60) as response:
            page = json.load(response)
        for hit in page.get("hits", {}).get("hits", []):
            found[str(hit["id"])] = (hit.get("metadata") or {}).get("title", "")
        url = (page.get("links") or {}).get("next")
    return found


def make_sample(study):
    """Study information, layouts, and the first trials of the first participant."""
    sample = {k: v for k, v in study.items() if k != "participants"}
    participants = study.get("participants") or []
    if participants:
        first = dict(participants[0])
        sessions = first.get("sessions") or []
        if sessions:
            session = dict(sessions[0])
            session["trials"] = (session.get("trials") or [])[:SAMPLE_TRIALS]
            first["sessions"] = [session]
        sample["participants"] = [first]
    else:
        sample["participants"] = []
    return sample


def write_sample(archive_path, study_folder):
    """Write sample.json from processed_data.zip. Returns a message, or None if nothing changed."""
    try:
        with zipfile.ZipFile(archive_path) as archive:
            members = [m for m in archive.infolist() if pathlib.PurePosixPath(m.filename).name == "study.json"]
            if len(members) != 1:
                return "FAILED  processed_data.zip must contain exactly one study.json"
            if members[0].file_size > SAMPLE_MAX_JSON_BYTES:
                return "note: study.json is too large to load; sample.json was not written"
            with archive.open(members[0]) as f:
                study = json.load(f)
        text = json.dumps(make_sample(study), indent=1, ensure_ascii=False) + "\n"
    except (zipfile.BadZipFile, ValueError, AttributeError) as error:
        return f"FAILED  sample.json could not be written: {error}"
    target = study_folder / "sample.json"
    if target.is_file() and target.read_text(encoding="utf-8") == text:
        return None
    target.write_text(text, encoding="utf-8")
    return "wrote sample.json"


def download(url, target):
    part = target.with_name(target.name + ".part")
    with urllib.request.urlopen(urllib.request.Request(url, headers=AGENT), timeout=60) as response, \
            open(part, "wb") as out:
        for block in iter(lambda: response.read(1 << 20), b""):
            out.write(block)
    part.replace(target)


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("destination", type=pathlib.Path, help="joint folder for all studies")
    parser.add_argument("--list", action="store_true", help="show what would be downloaded")
    parser.add_argument("--studies", type=pathlib.Path, default=REPO / "studies",
                        help="folder with the study folders (default: studies/ of this repository)")
    args = parser.parse_args()

    studies = args.studies
    folders = sorted(p for p in studies.iterdir() if p.is_dir() and not p.name.startswith(("_", "."))) \
        if studies.is_dir() else []
    if not folders:
        print("No study folders found.")

    manifest, failed, named = [], 0, {}
    for folder in folders:
        readme = folder / "README.md"
        ids = set(DOI.findall(readme.read_text(encoding="utf-8", errors="replace"))) if readme.is_file() else set()
        if len(ids) != 1:
            print(f"{folder.name}: FAILED  README.md does not name exactly one Zenodo DOI")
            failed += 1
            continue
        rid = ids.pop()
        named[rid] = folder.name
        try:
            record = get_record(rid)
        except urllib.error.HTTPError as error:
            print(f"{folder.name}: FAILED  record {rid} not found (HTTP {error.code})")
            failed += 1
            continue
        except OSError as error:
            print(f"{folder.name}: FAILED  Zenodo could not be reached: {error}")
            failed += 1
            continue
        files = record.get("files") or []
        if not files:
            print(f"{folder.name}: FAILED  record {rid} lists no public files")
            failed += 1
            continue

        target_folder = args.destination / folder.name
        fetched = kept = 0
        for entry in files:
            name = pathlib.PurePosixPath(entry["key"]).name  # never write outside the study folder
            checksum = entry["checksum"].split(":")[-1]
            target = target_folder / name
            status = "present" if target.is_file() and md5(target) == checksum else "missing"
            if status == "missing" and not args.list:
                target_folder.mkdir(parents=True, exist_ok=True)
                try:
                    download(entry["links"]["self"], target)
                    status = "present" if md5(target) == checksum else "checksum differs"
                except OSError as error:
                    status = f"download failed: {error}"
                fetched += status == "present"
            else:
                kept += status == "present"
            if status not in ("present", "missing"):
                print(f"{folder.name}: FAILED  {name}: {status}")
                failed += 1
            manifest.append({"study_id": folder.name, "record": rid, "file": name,
                             "bytes": entry["size"], "md5": checksum, "status": status})
        size = sum(e["size"] for e in files) / 1e6
        if args.list:
            print(f"{folder.name}: record {rid}, {len(files)} files, {size:.1f} MB, {len(files) - kept} to download")
        else:
            print(f"{folder.name}: record {rid}, {fetched} downloaded, {kept} already present")
            if (target_folder / "processed_data.zip").is_file():
                message = write_sample(target_folder / "processed_data.zip", folder)
                if message:
                    print(f"{folder.name}: {message}")
                    failed += message.startswith("FAILED")

    try:
        in_community = community_records()
    except OSError as error:
        print(f"The community could not be read: {error}")
        in_community = None
    if in_community is not None:
        for rid, name in named.items():
            if rid not in in_community:
                print(f"note: {name} (record {rid}) is not among the current records of the community")
        for rid, title in in_community.items():
            if rid not in named:
                print(f"note: community record {rid} ({title}) has no folder in studies/")

    if not args.list:
        args.destination.mkdir(parents=True, exist_ok=True)
        with open(args.destination / "manifest.csv", "w", newline="", encoding="utf-8") as f:
            writer = csv.DictWriter(f, fieldnames=["study_id", "record", "file", "bytes", "md5", "status"],
                                    lineterminator="\n")
            writer.writeheader()
            writer.writerows(manifest)
        print(f"wrote {args.destination / 'manifest.csv'}")
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()
