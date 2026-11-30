#!/usr/bin/env python3
"""Trial-level LLM examples (event_sequence) for Schulte-Mecklenbeck et al. 2017."""

import csv
import json
import zipfile
from pathlib import Path

DATASET_DIR = Path(__file__).resolve().parent
PROCESSED_DIR = DATASET_DIR / "processed_data"
PROMPTS_PATH = DATASET_DIR / "prompts.jsonl"
PROMPTS_ZIP_PATH = DATASET_DIR / "prompts.jsonl.zip"

DATASET_ID = "schultemecklenbeck2017_inducing"
STANDARD_VERSION = "0.4.0-draft"
GENERATOR_VERSION = "schultemecklenbeck2017 generate_prompts.py 1.0.0"

INSTRUCTIONS = {
    "FREE": "free choice (no strategy instruction)",
    "EV": "instructed to choose by maximizing expected value",
    "PH": "instructed to choose by the priority heuristic",
}


def read_csv(path):
    with path.open(newline="", encoding="utf-8") as handle:
        return list(csv.DictReader(handle))


def num(value):
    if value in ("", None):
        return None
    try:
        x = float(value)
    except ValueError:
        return value
    return int(x) if x.is_integer() else x


def main():
    trials = read_csv(PROCESSED_DIR / "trials.csv")
    options = {}
    for row in read_csv(PROCESSED_DIR / "alternatives.csv"):
        options.setdefault(row["trial_id"], {})[row["option_id"]] = {
            "outcomes": [num(row["outcome_1"]), num(row["outcome_2"])],
            "probabilities": [num(row["probability_1"]), num(row["probability_2"])],
        }
    fixations = {}
    for row in read_csv(PROCESSED_DIR / "process_events.csv"):
        if row["event_type"] == "aoi_fixation":
            fixations.setdefault(row["trial_id"], []).append(row)

    trials.sort(key=lambda r: (r["participant_id"], int(r["trial_order"])))
    n = 0
    with PROMPTS_PATH.open("w", encoding="utf-8") as out:
        for trial in trials:
            evs = sorted(fixations.get(trial["trial_id"], []), key=lambda r: int(r["event_index"]))
            example = {
                "dataset_id": DATASET_ID,
                "experiment": "inducing_thought_processes",
                "participant_id": trial["participant_id"],
                "session_id": trial["session_id"],
                "trial_id": trial["trial_id"],
                "representation": "event_sequence",
                "task": {
                    "domain": trial["task_domain"],
                    "trial_type": trial["trial_type"],
                    "condition": trial["condition"],
                    "instruction": INSTRUCTIONS.get(trial["condition"], trial["condition"]),
                    "alternatives": ["A", "B"],
                    "attributes": ["outcome", "probability"],
                    "options": options.get(trial["trial_id"], {}),
                    "layout": trial["layout_orientation"],
                    "problem_id": trial["problem_id"],
                },
                "events": [
                    {
                        "t": num(e["onset_ms"]),
                        "type": e["event_type"],
                        "aoi": e["aoi_id"],
                        "option": e["option_id"],
                        "attribute": e["attribute_id"],
                        "cell_index": num(e["cell_index"]),
                        "duration_ms": num(e["duration_ms"]),
                        "value": num(e["value_numeric"]),
                    }
                    for e in evs
                ],
                "target": {"choice": trial["choice_option_id"], "rt_ms": None},
                "metadata": {
                    "standard_version": STANDARD_VERSION,
                    "generator_version": GENERATOR_VERSION,
                    "time_note": "t = cumulative AOI fixation time (no timestamps in source)",
                },
            }
            out.write(json.dumps(example, ensure_ascii=True, separators=(",", ":")) + "\n")
            n += 1

    with zipfile.ZipFile(PROMPTS_ZIP_PATH, "w", compression=zipfile.ZIP_DEFLATED) as archive:
        archive.write(PROMPTS_PATH, arcname="prompts.jsonl")
    print(f"Wrote {n} prompt examples to {PROMPTS_PATH}")


if __name__ == "__main__":
    main()
