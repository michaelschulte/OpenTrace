# Schulte-Mecklenbeck et al. 2017: Inducing Thought Processes

Eye-tracking risky-choice dataset, converted to the OpenProcess Trace Standard
**0.4.0-draft** at **Level 2**. That covers the Level 1 core tables
(`trace_events_core.csv`, `trials_core.csv`), the acquisition-only
`events_core.csv` view, the rich Level 2 tables, and Level 3 prompts
(`prompts.jsonl`). Metadata are in `dataset.json` and columns in `CODEBOOK.csv`.

## Source

Schulte-Mecklenbeck, M., Kühberger, A., Gagl, B., & Hutzler, F. (2017).
Inducing thought processes: Bringing process measures and cognitive processes
closer together. *Journal of Behavioral Decision Making, 30*(5), 1001–1013.
https://doi.org/10.1002/bdm.2007

The raw data and original R scripts are public at
https://github.com/michaelschulte/InducingCognitiveProcesses (`data/0_rawdata.csv`).
The raw file contains no direct identifiers, only lab subject numbers 1–48.

## Design

The data cover 48 participants, each with 48 trials, giving 2,304 trials and
133,005 AOI fixations. Each trial was a choice between two gambles, A and B,
each with two outcome/probability branches, shown as 8 cells. Every participant
saw the 24 problems twice: first in a **FREE** block and then in an
**instructed** block, where they either maximized expected value (**EV**, 24
people) or followed the priority heuristic (**PH**, 24 people). Problems were
in randomized order within each block. Each participant saw either a
horizontal or a vertical board layout. Gaze was recorded with an EyeLink CL
at 1000 Hz (right eye, chin rest, 52 cm viewing distance; details in
`dataset.json`).

## Conversion decisions and caveats

- **AOIs are decoded from screen position, not from the source labels.** In the
  stimulus code, pair *k* is the cell at screen position *k*, and this matches
  the source AOI label for 100% of fixations. Some stimulus versions reuse a
  label (e.g. two `c1s2` cells) or mislabel a branch, so the decode reads the
  option from the position (1–4 = A, 5–8 = B), the attribute from the
  `g`/`c` prefix, and the branch from the adjacent outcome/probability pair.
  Within each option, the two probabilities sum to 1 for every stimulus.
- **A/B mapping.** Option A is the first gamble in the stimulus code
  (positions 1–4) and B the second (5–8). This matches the paper: for every
  problem of Appendix Table A1 that could be checked, positions 1–4 hold
  Gamble A and 5–8 hold Gamble B, never the reverse. The choices fit too: in
  EV-instructed trials where the two gambles differ in EV, 63% pick the
  higher-EV gamble under this mapping, versus 37% under the reverse.
- **Some stimulus values differ from the paper.** A few counterbalancing
  versions show values that differ from Table A1: one version of problem 5
  shows −400 instead of −500, and one version of problem 9 shows −1,000
  instead of −100. The data keep what was on screen, taken from the stimulus
  code. The original cleaning script also lists −400 for this problem.
- **Block order follows the paper.** The paper says the FREE block always came
  first, but in the source file 15 participants have their instructed block
  first, so file order is not reliable across blocks. `phase_id` and
  `trial_order` follow the paper's design (FREE = trials 1–24, instructed =
  25–48) and keep file order within a block. The raw order is kept in
  `trials.source_file_order` and `participants.source_file_condition_order`.
- **There are no timestamps.** The source has fixation durations and order but
  no onset times, no saccades, and no fixations outside the 8 cells.
  `onset_ms` is therefore cumulative AOI fixation time, which is a lower bound
  on true time, and it is flagged by `is_onset_imputed` and `quality_flag`.
  Response time was not recorded, so `rt` is empty; `total_fixation_ms` is
  provided instead.
- **Some source values are wrong.** In 152 fixations the raw `RealValue` holds
  another cell's value. `value_numeric` takes the value from the stimulus
  code, and these rows are flagged `value_differs_from_stimcode`.
- **One participant's block was filed under another number.** Participant 23's
  second block was recorded as vp 25 (horizontal layout). It is reassigned,
  as the original cleaning script does.
- **Fixation detection is not reported.** The paper doesn't say how fixations
  were detected (presumably the EyeLink parser defaults), and the source
  contains only fixations already mapped to AOIs. All other tracker details
  in `dataset.json` come from the paper's Apparatus section.
- The license is still **TBD** (QUESTIONS.md).

## Rebuild

From the project root (base R and Python standard library only):

```sh
Rscript processed_files/schultemecklenbeck2017_inducing/preprocess_data.R
python3 processed_files/schultemecklenbeck2017_inducing/generate_prompts.py
```

The R script reads `rawdata/SchulteMecklenbeck2017/data/0_rawdata.csv`. To use
a different copy of the raw file, set `SM2017_RAW=/path/to/0_rawdata.csv`.
