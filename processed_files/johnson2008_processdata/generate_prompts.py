#!/usr/bin/env python3

import csv
import json
import zipfile
from pathlib import Path


DATASET_DIR = Path(__file__).resolve().parent
PROCESSED_DIR = DATASET_DIR / "processed_data"
PROMPTS_PATH = DATASET_DIR / "prompts.jsonl"
PROMPTS_ZIP_PATH = DATASET_DIR / "prompts.jsonl.zip"

STANDARD_VERSION = "0.3.0-draft"
GENERATOR_VERSION = "johnson2008 generate_prompts.py 1.1.0"


def read_csv(path):
    with path.open(newline="", encoding="utf-8") as handle:
        return list(csv.DictReader(handle))


def parse_number(value):
    if value in ("", None):
        return None
    try:
        number = float(value)
    except ValueError:
        return value
    if number.is_integer():
        return int(number)
    return number


def main():
    trials = read_csv(PROCESSED_DIR / "trials.csv")
    events = read_csv(PROCESSED_DIR / "process_events.csv")

    visits_by_trial = {}
    for event in events:
        if event["event_type"] != "aoi_visit":
            continue
        visits_by_trial.setdefault(event["trial_id"], []).append(event)

    for trial_events in visits_by_trial.values():
        trial_events.sort(key=lambda row: int(row["event_index"]))

    trials.sort(key=lambda row: (row["participant_id"], int(row["trial_order"])))

    n_written = 0
    with PROMPTS_PATH.open("w", encoding="utf-8") as out:
        for trial in trials:
            trial_events = visits_by_trial.get(trial["trial_id"], [])
            prompt_events = []
            for event in trial_events:
                prompt_events.append(
                    {
                        "t": parse_number(event["onset_ms"]),
                        "type": event["event_type"],
                        "aoi": event["aoi_id"],
                        "source_aoi": event["source_aoi_id"],
                        "option": event["option_id"],
                        "attribute": event["attribute_id"],
                        "cell_index": parse_number(event["cell_index"]),
                        "duration_ms": parse_number(event["duration_ms"]),
                        "value": parse_number(event["value_raw"]),
                    }
                )

            example = {
                "dataset_id": "johnson2008_processdata",
                "experiment": "johnson2008_processdata",
                "participant_id": trial["participant_id"],
                "session_id": trial["session_id"],
                "trial_id": trial["trial_id"],
                "representation": "event_sequence",
                "task": {
                    "domain": trial["task_domain"],
                    "trial_type": trial["trial_type"],
                    "alternatives": ["A", "B"],
                    "attributes": ["outcome", "probability"],
                    "display_order_code": trial["display_order_code"],
                    "row_order": trial["row_order"],
                    "column_order": trial["column_order"],
                },
                "events": prompt_events,
                "target": {
                    "choice": trial["choice_option_id"],
                    "rt_ms": parse_number(trial["rt"]),
                },
                "metadata": {
                    "standard_version": STANDARD_VERSION,
                    "generator_version": GENERATOR_VERSION,
                },
            }
            out.write(json.dumps(example, ensure_ascii=True, separators=(",", ":")) + "\n")
            n_written += 1

    with zipfile.ZipFile(PROMPTS_ZIP_PATH, "w", compression=zipfile.ZIP_DEFLATED) as archive:
        archive.write(PROMPTS_PATH, arcname="prompts.jsonl")

    print(f"Wrote {n_written} prompt examples to {PROMPTS_PATH}")
    print(f"Wrote compressed prompts to {PROMPTS_ZIP_PATH}")


if __name__ == "__main__":
    main()

