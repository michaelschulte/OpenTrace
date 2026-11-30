# Pachur et al. 2018: Prospect Theory Reflects Selective Allocation of Attention

MouselabWEB risky-choice dataset with two experiments, converted to the
OpenProcess Trace Standard **0.4.0-draft** at **Level 2**. That covers the
Level 1 core tables, the acquisition-only `events_core` view, the rich Level 2
tables, and Level 3 prompts. Metadata are in `dataset.json` and columns in
`CODEBOOK.csv`.

## Source

Pachur, T., Schulte-Mecklenbeck, M., Murphy, R. O., & Hertwig, R. (2018).
Prospect theory reflects selective allocation of attention. *Journal of
Experimental Psychology: General, 147*(2), 147–169.
https://doi.org/10.1037/xge0000406

The raw data are on OSF at https://osf.io/5semf/ (`Data/`). The OSF project
has no license set.

## Design

| | Experiment 1 | Experiment 2 |
|---|---|---|
| Participants | 90 | 120 (control 39, loss attention 40, gain attention 41) |
| Problems | 91 (25 loss, 35 gain, 31 mixed), Table A1 | 51 mixed problems |
| Sessions | 2, about three weeks apart | 1 |
| Trials | 16,378 | 6,119 |
| Box openings | 431,974 | 126,997 |
| Box behaviour | open while hovered (mouse-over) | closes automatically after 300 ms; in the loss- or gain-attention conditions, loss or gain outcomes stay open 900 ms (zero outcomes 300 ms) |

## Conversion decisions and caveats

- **Privacy.** The source files contain subject codes, submission timestamps
  and, in Experiment 2, **IP addresses**. None of these are written. A scan of
  all outputs found none of the 210 subject codes, the 8 IP addresses or the
  6,776 timestamps. Participant IDs are newly generated (`E1P…`, `E2P…`).
- **Gamble values.** The event files do not contain the values shown. For
  Experiment 1 they come from Table A1 of the paper, transcribed into
  `gamble_problems_exp1.csv`. For Experiment 2 they come from the OSF file
  *Experiment 2_gamble problem IDs*, whose IDs differ from Table A3 in the
  paper, as the OSF README warns. Both tables were checked against the
  outcome-sign column in the data. The only mismatches are zero outcomes in
  loss problems, which the data code as negative.
- **Box mapping.** `a1/a3` are outcomes x and y of option A, and `a2/a4` their
  probabilities; the same holds for `b`. This is confirmed by the source `type`
  and `cell` columns. The choice test also behaves as expected: in Holt–Laury
  problem 91 (a sure 40 vs. a sure 77), 4% choose A.
- **Timing.** Onsets are the source `boxin` (ms from screen load) and durations
  are `boxtime`. RT is the onset of the last click on a choice button; it is
  empty in the 25 trials with no recorded click. The choice itself comes from
  the trial-level `choice` column, so it is present in every trial.
- **Trial order.** Experiment 2 uses `task_position`. Experiment 1 has no
  position column, so the order follows the MouselabWEB database id (insertion
  order).
- **Rare events kept.** A few rare raw events in Experiment 2 (274 `submit`
  rows and 12 `mouseover` rows logged on cells) are kept and flagged; they
  aren't dropped.
- **Exp 1 demographics.** Age, sex and Berlin Numeracy Test score are matched
  to participants through the session-1 `SubjectNo` order, as described in the
  OSF README.
- **File format.** The three event tables and the prompts are gzipped
  (`.csv.gz`, `.jsonl.gz`), because the plain files exceed GitHub's file-size
  limit. R and pandas read them directly.
- The license is still **TBD**.

## Rebuild

From the project root (base R and Python standard library only):

```sh
Rscript processed_files/pachur2018_prospectattention/preprocess_data.R
python3 processed_files/pachur2018_prospectattention/generate_prompts.py
```

The R script reads `rawdata/Pachur2018/data/`. To use a different copy of the
OSF `Data/` folder, set `PACHUR2018_RAW=/path/to/Data`.
