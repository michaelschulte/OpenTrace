#!/usr/bin/env python3
"""Check a study before or after it is published on Zenodo.

Before publishing, on your own computer:

    python3 tools/check_study.py path/to/smith2020_gambles --pack

The folder contains

    README.md                   documentation (from studies/_template)
    original_data/              raw files      (or sources.csv, see the guide)
    processed_data/study.json   converted data
    preprocess_data.py          conversion script  (or .R)
    test_reproduction.py        reproduction test  (or .R)

The tool checks the folder, validates study.json against the schema, and
checks rules of the standard that the schema cannot express (for example
that every event refers to an area of the display). Problems must be solved;
notes point to conventions of the standard that the file does not follow.
With --pack it writes the files for the Zenodo record into upload/:
README.md, the two scripts, original_data.zip and processed_data.zip
(and permission.txt or .pdf, the agreement of the original authors, if present).

After publishing (this is what the automatic check on pull requests runs):

    python3 tools/check_study.py studies/smith2020_gambles --record

The tool reads the Zenodo DOI from the README, asks Zenodo for the files of
the record, downloads processed_data.zip, and validates study.json.

Requires the jsonschema package:  pip install jsonschema
"""
import argparse
import collections
import csv
import hashlib
import json
import os
import pathlib
import re
import shutil
import subprocess
import sys
import tempfile
import urllib.error
import urllib.request
import zipfile

REPO = pathlib.Path(__file__).resolve().parent.parent
SCHEMA = REPO / "site" / "schema" / "study.schema.json"
API = os.environ.get("TRACE101_ZENODO_API", "https://zenodo.org/api").rstrip("/")
# Above these sizes the automatic check does not download or load the data.
MAX_ZIP_BYTES = int(os.environ.get("TRACE101_MAX_ZIP_BYTES", 2_000_000_000))
MAX_JSON_BYTES = int(os.environ.get("TRACE101_MAX_JSON_BYTES", 400_000_000))
SCHEMA_VERSION = "0.4.1"
NAME = re.compile(r"^[a-z][a-z0-9]*[0-9]{4}[a-z]?_[a-z0-9]+$")
DOI = re.compile(r"10\.5281/zenodo\.(\d+)")
COLUMNS = ["file", "url", "sha256", "bytes"]
COMMITTED = {"README.md", "sample.json"}
JUNK = {".DS_Store", "Thumbs.db", "__MACOSX"}
AGENT = {"User-Agent": "trace-101-check"}


def validator():
    try:
        from jsonschema import Draft202012Validator
    except ImportError:
        sys.exit("The jsonschema package is missing. Install it with: pip install jsonschema")
    return Draft202012Validator(json.loads(SCHEMA.read_text(encoding="utf-8")))


def schema_errors(check, document, limit=20):
    errors = []
    for error in check.iter_errors(document):
        where = "/".join(str(p) for p in error.absolute_path) or "(top level)"
        errors.append(f"{where}: {error.message[:200]}")
        if len(errors) == limit:
            errors.append(f"... stopped after {limit} errors")
            break
    return errors


REVEALING = re.compile(r"(^|[_.])(target|competitor|correct|incorrect|chosen|unchosen|foil)([_.]|$)")
SNAKE = re.compile(r"^[a-z0-9]+([_.][a-z0-9]+)*$")


def consistency(study):
    """Rules of the standard that the schema cannot express. Returns (problems, notes)."""
    problems, notes = collections.Counter(), collections.Counter()
    info = study.get("study_info") or {}
    layouts = {l.get("layout_id"): l for l in study.get("layouts") or []}
    participants = study.get("participants") or []
    n_trials = has_rt = 0
    id_lengths = set()

    ids = [p.get("participant_id") for p in participants]
    if len(set(ids)) != len(ids):
        problems["participant_id is not unique"] += 1
    if any(not re.fullmatch(r"P\d{3,}", str(i)) for i in ids):
        notes["participant_id does not follow P001, P002, ..."] += 1

    for participant in participants:
        seen = set()
        for session in participant.get("sessions") or []:
            for trial in session.get("trials") or []:
                n_trials += 1
                tid = trial.get("trial_id")
                if tid in seen:
                    problems["trial_id is not unique within a participant"] += 1
                seen.add(tid)
                if not re.fullmatch(r"T\d{3,}", str(tid)):
                    notes["trial_id does not follow T001, T002, ..."] += 1
                id_lengths.add(len(str(tid)))

                display = trial.get("display") or {}
                layout = layouts.get(display.get("layout_id")) or {}
                if display.get("layout_id") and display["layout_id"] not in layouts:
                    problems["display.layout_id names a layout that does not exist"] += 1
                known = {}
                for kind, key in (("areas", "area_id"), ("options", "option_id"), ("attributes", "attribute_id")):
                    known[key] = {x.get(key) for src in (layout, display) for x in src.get(kind) or []}
                for key in ("area_id", "option_id", "attribute_id"):
                    for i in known[key]:
                        if not SNAKE.match(str(i)):
                            notes[f"{key} is not in lower_snake_case"] += 1
                            break
                if any(REVEALING.search(str(i)) for i in known["option_id"]):
                    problems["an option_id reveals the correct answer or the response (target, competitor, correct, chosen, ...)"] += 1
                if any(REVEALING.search(str(i)) for i in known["area_id"]):
                    notes["an area_id may reveal the correct answer or the response (target, competitor, correct, chosen, ...)"] += 1
                for src in (layout, display):
                    for area in src.get("areas") or []:
                        if area.get("option_id") and area["option_id"] not in known["option_id"]:
                            problems["an area refers to an option_id that is not in display.options"] += 1
                        if area.get("attribute_id") and area["attribute_id"] not in known["attribute_id"]:
                            problems["an area refers to an attribute_id that is not in display.attributes"] += 1

                trace = trial.get("trace") or []
                if [e.get("event_index") for e in trace] != list(range(1, len(trace) + 1)):
                    problems["event_index does not run 1, 2, 3, ... without gaps"] += 1
                n_choice = 0
                last = None
                for event in trace:
                    n_choice += event.get("event_type") == "choice"
                    if event.get("area_id") and event["area_id"] not in known["area_id"]:
                        problems["an event refers to an area_id that is not in the display"] += 1
                    if event.get("option_id") and event["option_id"] not in known["option_id"]:
                        problems["an event refers to an option_id that is not in display.options"] += 1
                    onset = event.get("onset_ms")
                    if isinstance(onset, (int, float)):
                        if last is not None and onset < last:
                            notes["onsets are not in ascending order within a trial"] += 1
                        last = onset

                choice = trial.get("choice") or {}
                for key in ("option_id", "correct_option_id"):
                    if choice.get(key) and choice[key] not in known["option_id"]:
                        problems[f"choice.{key} is not in display.options"] += 1
                if "response_type" not in choice:
                    notes["choice.response_type is not set"] += 1
                responded = choice.get("response_type") not in ("none", "unknown", None)
                if responded and n_choice != 1:
                    problems["a trial with a response does not have exactly one choice event"] += 1
                if not responded and n_choice:
                    problems["a trial without a response has a choice event"] += 1
                has_rt += isinstance(choice.get("rt_ms"), (int, float))

                for measure in (trial.get("process_summary") or {}).get("area_measures") or []:
                    if measure.get("area_id") not in known["area_id"]:
                        problems["an area measure refers to an area_id that is not in the display"] += 1
                if "is_invalid_trial" not in trial:
                    notes["is_invalid_trial is not written in every trial"] += 1

                for stream in trial.get("samples") or []:
                    if any(REVEALING.search(str(c)) for c in stream.get("columns") or []):
                        problems["a sample column name reveals the correct answer or the response"] += 1
                    columns = stream.get("columns") or []
                    rows = stream.get("rows") or []
                    if any(len(row) != len(columns) for row in rows[:50]):
                        problems["a sample row does not have one value per column"] += 1
                    for channel in stream.get("channels") or []:
                        if channel.get("column") not in columns:
                            problems["a sample channel names a column that does not exist"] += 1
                        if channel.get("area_id") and channel["area_id"] not in known["area_id"]:
                            problems["a sample channel refers to an area_id that is not in the display"] += 1

    if len(id_lengths) > 1:
        notes["trial_id does not have the same length in all trials (use T0001 if there are more than 999)"] += 1
    if any("is_excluded" not in p for p in participants):
        notes["is_excluded is not written for every participant"] += 1
    if isinstance(info.get("n_participants"), int) and info["n_participants"] != len(participants):
        problems[f"study_info.n_participants is {info['n_participants']}, the document has {len(participants)}"] += 1
    if isinstance(info.get("n_trials"), int) and info["n_trials"] != n_trials:
        problems[f"study_info.n_trials is {info['n_trials']}, the document has {n_trials}"] += 1
    if has_rt and "response_time" not in (info.get("methods") or []):
        notes["trials have response times, but methods does not list response_time"] += 1
    if "time_zero_basis" not in info:
        notes["study_info.time_zero_basis is not set"] += 1
    if study.get("schema_version") != SCHEMA_VERSION:
        notes[f"schema_version is {study.get('schema_version')}, the current schema is {SCHEMA_VERSION}"] += 1

    def lines(counter):
        return [f"{text}" + (f" ({n} times)" if n > 1 else "") for text, n in counter.items()]
    return lines(problems), lines(notes)


def study_problems(check, study, name, label):
    problems = [f"{label}: {message}" for message in schema_errors(check, study)]
    study_id = (study.get("study_info") or {}).get("study_id") if isinstance(study, dict) else None
    if study_id != name:
        problems.append(f"{label}: study_info.study_id is '{study_id}', expected '{name}'")
    notes = []
    if not problems:  # the consistency rules assume a document that fits the schema
        more, notes = consistency(study)
        problems += [f"{label}: {message}" for message in more]
        notes = [f"{label}: {message}" for message in notes]
    return problems, notes


def record_id(readme_text):
    """The Zenodo record named in a README, or None if there is not exactly one."""
    ids = set(DOI.findall(readme_text))
    return ids.pop() if len(ids) == 1 else None


def script(folder, stem):
    for ext in (".py", ".R"):
        if (folder / f"{stem}{ext}").is_file():
            return folder / f"{stem}{ext}"
    return None


def tracked_files(folder):
    """Files of the folder that Git tracks or would add; None outside the repository."""
    try:
        out = subprocess.run(
            ["git", "ls-files", "--cached", "--others", "--exclude-standard", "--", str(folder)],
            cwd=REPO, capture_output=True, text=True, check=True).stdout
    except (OSError, subprocess.CalledProcessError):
        return None
    return [REPO / line for line in out.splitlines() if line]


def sources_problems(sources):
    problems = []
    with open(sources, newline="", encoding="utf-8") as f:
        reader = csv.DictReader(f)
        if reader.fieldnames != COLUMNS:
            return [f"sources.csv: the header must be {','.join(COLUMNS)}"]
        rows = list(reader)
    if not rows:
        problems.append("sources.csv lists no files")
    for n, row in enumerate(rows, start=2):
        if not row["file"] or not re.match(r"^https?://", row["url"] or ""):
            problems.append(f"sources.csv line {n}: file and an http(s) url are required")
        if not re.fullmatch(r"[0-9a-f]{64}", (row["sha256"] or "").strip().lower()):
            problems.append(f"sources.csv line {n}: sha256 is missing (run tools/fetch_data.py --update)")
    return problems


def zip_folder(source, target):
    with zipfile.ZipFile(target, "w", zipfile.ZIP_DEFLATED, allowZip64=True) as archive:
        for path in sorted(source.rglob("*")):
            if path.is_file() and not (JUNK & set(path.parts)) and not path.name.endswith(".part"):
                archive.write(path, path.relative_to(source.parent))


def pack(folder):
    """Write the files of the Zenodo record into upload/."""
    upload = folder / "upload"
    if upload.exists():
        shutil.rmtree(upload)
    upload.mkdir()
    for path in (folder / "README.md", script(folder, "preprocess_data"), script(folder, "test_reproduction")):
        shutil.copy2(path, upload / path.name)
    for name in ("permission.txt", "permission.pdf"):  # written agreement of the original authors
        if (folder / name).is_file():
            shutil.copy2(folder / name, upload / name)
    zip_folder(folder / "processed_data", upload / "processed_data.zip")
    if (folder / "sources.csv").is_file():
        shutil.copy2(folder / "sources.csv", upload / "sources.csv")
    else:
        zip_folder(folder / "original_data", upload / "original_data.zip")
    print(f"  wrote {folder.name}/upload/ for the Zenodo record:")
    for path in sorted(upload.iterdir()):
        print(f"    {path.name}  ({path.stat().st_size / 1e6:.1f} MB)")


def check_local(folder, check_schema, write_pack):
    """A complete study folder on the contributor's computer."""
    problems, notes = [], []
    for stem, part in (("preprocess_data", "conversion script"), ("test_reproduction", "reproduction test")):
        if script(folder, stem) is None:
            problems.append(f"{part} is missing ({stem}.py or {stem}.R)")
    raw = folder / "original_data"
    if (folder / "sources.csv").is_file():
        problems += sources_problems(folder / "sources.csv")
    elif not (raw.is_dir() and any(p.is_file() for p in raw.rglob("*"))):
        problems.append("original_data/ is empty")
    try:
        study = json.loads((folder / "processed_data" / "study.json").read_text(encoding="utf-8"))
    except ValueError as error:
        problems.append(f"processed_data/study.json is not valid JSON: {error}")
    else:
        more, notes = study_problems(check_schema, study, folder.name, "processed_data/study.json")
        problems += more
    return problems, notes


def check_record(rid, folder, check_schema):
    """The published Zenodo record: list of files, and study.json if it is not too large."""
    problems, notes = [], []
    try:
        with urllib.request.urlopen(urllib.request.Request(f"{API}/records/{rid}", headers=AGENT), timeout=60) as r:
            record = json.load(r)
    except urllib.error.HTTPError as error:
        return [f"Zenodo record {rid} was not found (HTTP {error.code}). Is it published?"], notes
    except OSError as error:
        return [f"Zenodo could not be reached: {error}"], notes
    files = {f["key"]: f for f in record.get("files") or []}
    if not files:
        return [f"Zenodo record {rid} lists no public files"], notes

    for name in ("README.md", "processed_data.zip"):
        if name not in files:
            problems.append(f"Zenodo record {rid}: {name} is missing")
    for stem in ("preprocess_data", "test_reproduction"):
        if not {f"{stem}.py", f"{stem}.R"} & set(files):
            problems.append(f"Zenodo record {rid}: {stem}.py or {stem}.R is missing")
    if not {"original_data.zip", "sources.csv"} & set(files):
        problems.append(f"Zenodo record {rid}: original_data.zip is missing (or sources.csv, if raw data may not be copied)")

    readme = folder / "README.md"
    if "README.md" in files and readme.is_file():
        if hashlib.md5(readme.read_bytes()).hexdigest() != files["README.md"]["checksum"].split(":")[-1]:
            notes.append("README.md here differs from README.md in the Zenodo record")

    entry = files.get("processed_data.zip")
    if entry is None:
        return problems, notes
    if entry["size"] > MAX_ZIP_BYTES:
        notes.append(f"processed_data.zip has {entry['size'] / 1e9:.1f} GB: too large for the automatic check, "
                     "a maintainer validates it")
        return problems, notes
    with tempfile.TemporaryDirectory() as tmp:
        target = pathlib.Path(tmp) / "processed_data.zip"
        try:
            with urllib.request.urlopen(urllib.request.Request(entry["links"]["self"], headers=AGENT),
                                        timeout=60) as response, open(target, "wb") as out:
                shutil.copyfileobj(response, out, 1 << 20)
        except OSError as error:
            return problems + [f"processed_data.zip could not be downloaded: {error}"], notes
        try:
            with zipfile.ZipFile(target) as archive:
                members = [m for m in archive.infolist() if pathlib.PurePosixPath(m.filename).name == "study.json"]
                if len(members) != 1:
                    return problems + ["processed_data.zip must contain exactly one study.json"], notes
                if members[0].file_size > MAX_JSON_BYTES:
                    notes.append(f"study.json has {members[0].file_size / 1e9:.1f} GB: too large for the automatic "
                                 "check, a maintainer validates it")
                    return problems, notes
                with archive.open(members[0]) as f:
                    study = json.load(f)
        except zipfile.BadZipFile:
            return problems + ["processed_data.zip is not a valid zip file"], notes
        except ValueError as error:
            return problems + [f"study.json is not valid JSON: {error}"], notes
    more, more_notes = study_problems(check_schema, study, folder.name, "study.json in the record")
    problems += more
    notes += more_notes
    if not problems:
        notes.append(f"study.json validates against the schema ({members[0].file_size / 1e6:.1f} MB)")
    return problems, notes


def check(folder, check_schema, write_pack=False, with_record=False):
    problems, notes = [], []
    folder = folder.resolve()
    local = (folder / "processed_data" / "study.json").is_file()

    if not NAME.match(folder.name):
        problems.append(f"folder name '{folder.name}' is not of the form authorYEAR_keyword "
                        "(lower case, the keyword one word without underscores)")

    readme = folder / "README.md"
    rid = None
    if not readme.is_file():
        problems.append("README.md is missing")
    else:
        text = readme.read_text(encoding="utf-8", errors="replace")
        if "TODO" in text:
            problems.append("README.md still contains TODO entries from the template")
        rid = record_id(text)
        if rid is None:
            problems.append("README.md must name exactly one Zenodo DOI (10.5281/zenodo.<number>)")

    for path in tracked_files(folder) or []:
        relative = path.relative_to(folder)
        if str(relative) not in COMMITTED:
            problems.append(f"{relative} must not be in the repository: only README.md belongs here, "
                            "all other files go into the Zenodo record")

    if local:
        local_problems, local_notes = check_local(folder, check_schema, write_pack)
        problems += local_problems
        notes += local_notes
        if write_pack:
            if problems:
                print("  upload/ was not written: solve the problems below first")
            else:
                pack(folder)
    elif write_pack:
        problems.append("--pack needs processed_data/study.json: run the conversion script first")
    elif not with_record:
        notes.append("no data in this folder: only README.md was checked (use --record to check the Zenodo record)")

    if with_record and rid is not None:
        record_problems, record_notes = check_record(rid, folder, check_schema)
        problems += record_problems
        notes += record_notes

    return problems, notes


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("study", nargs="+", type=pathlib.Path, help="study folder(s)")
    parser.add_argument("--pack", action="store_true", help="write the files for the Zenodo record into upload/")
    parser.add_argument("--record", action="store_true", help="check the published Zenodo record")
    args = parser.parse_args()

    check_schema = validator()
    lines, failed = [], 0
    for folder in args.study:
        if folder.name.startswith(("_", ".")):
            continue
        if not folder.is_dir():
            lines.append(f"{folder}: FAILED\n  - not a folder (a study is a folder with a README.md)")
            failed += 1
            continue
        problems, notes = check(folder, check_schema, args.pack, args.record)
        lines.append(f"{folder.name}: {'FAILED' if problems else 'ok'}")
        lines += [f"  - {problem}" for problem in problems] + [f"  note: {note}" for note in notes]
        failed += bool(problems)

    report = "\n".join(lines) if lines else "No study folders to check."
    print(report)
    summary = os.environ.get("GITHUB_STEP_SUMMARY")
    if summary:
        with open(summary, "a", encoding="utf-8") as f:
            f.write("## Trace-101 study check\n\n```text\n" + report + "\n```\n")
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()
