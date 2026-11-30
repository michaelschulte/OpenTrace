#!/usr/bin/env python3
"""Trial-level LLM examples (event_sequence) for Pachur et al. 2018.

Writes prompts.jsonl.gz (gzipped: the plain file would be too large for git).
"""

import csv
import gzip
import json
from pathlib import Path

DATASET_DIR = Path(__file__).resolve().parent
PROCESSED_DIR = DATASET_DIR / "processed_data"
PROMPTS_PATH = DATASET_DIR / "prompts.jsonl.gz"

DATASET_ID = "pachur2018_prospectattention"
STANDARD_VERSION = "0.4.0-draft"
GENERATOR_VERSION = "pachur2018 generate_prompts.py 1.0.0"

CONDITION_TEXT = {
    "control": "boxes close automatically after 300 ms",
    "loss_attention": "loss-outcome boxes stay open 900 ms, all other boxes (incl. zero outcomes) 300 ms",
    "gain_attention": "gain-outcome boxes stay open 900 ms, all other boxes (incl. zero outcomes) 300 ms",
}


def read_csv(name):
    path = PROCESSED_DIR / name
    opener = gzip.open if name.endswith(".gz") else open
    with opener(path, "rt", newline="", encoding="utf-8") as handle:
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
    trials = read_csv("trials.csv")
    options = {}
    for row in read_csv("alternatives.csv"):
        options.setdefault(row["trial_id"], {})[row["option_id"]] = {
            "outcomes": [num(row["outcome_1"]), num(row["outcome_2"])],
            "probabilities": [num(row["probability_1"]), num(row["probability_2"])],
        }
    visits = {}
    for row in read_csv("process_events.csv.gz"):
        if row["event_type"] == "aoi_visit":
            visits.setdefault(row["trial_id"], []).append(row)

    trials.sort(key=lambda r: (r["experiment_id"], r["participant_id"], r["session_id"], int(r["trial_order"])))
    n = 0
    with gzip.open(PROMPTS_PATH, "wt", encoding="utf-8") as out:
        for trial in trials:
            evs = sorted(visits.get(trial["trial_id"], []), key=lambda r: int(r["event_index"]))
            task = {
                "domain": trial["task_domain"],
                "trial_type": trial["trial_type"],
                "alternatives": ["A", "B"],
                "attributes": ["outcome", "probability"],
                "options": options.get(trial["trial_id"], {}),
                "layout": trial["layout_orientation"],
                "problem_id": trial["problem_id"],
                "gamble_domain": trial["gamble_domain"],
                "reveal_mode": "mouse-over",
            }
            if trial["condition"]:
                task["condition"] = trial["condition"]
                task["box_timing"] = CONDITION_TEXT.get(trial["condition"])
            example = {
                "dataset_id": DATASET_ID,
                "experiment": trial["experiment_id"],
                "participant_id": trial["participant_id"],
                "session_id": trial["session_id"],
                "trial_id": trial["trial_id"],
                "representation": "event_sequence",
                "task": task,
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
                "target": {"choice": trial["choice_option_id"] or None, "rt_ms": num(trial["rt"])},
                "metadata": {"standard_version": STANDARD_VERSION, "generator_version": GENERATOR_VERSION},
            }
            out.write(json.dumps(example, ensure_ascii=True, separators=(",", ":")) + "\n")
            n += 1
    print(f"Wrote {n} prompt examples to {PROMPTS_PATH}")


if __name__ == "__main__":
    main()
