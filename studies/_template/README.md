# TODO authorYEAR_keyword

Replace every TODO. Delete this line.

Trace-101 conversion of: TODO full reference of the original study with DOI. If unpublished: authors, year, and a title.

## Record

- **Zenodo DOI**: TODO the DOI reserved for your record, for example 10.5281/zenodo.1234567.
- **Community**: [Trace-101](https://zenodo.org/communities/trace-101)
- **Converted by**: TODO name, affiliation, GitHub user name.
- **Data collected by**: TODO the authors of the original study.

## Study

- **Method**: TODO, for example eye-tracking (EyeLink 1000, 500 Hz).
- **Task**: TODO two or three sentences: what participants saw and what they decided.
- **Sample**: TODO number of participants, trials per participant, experiments.

## Source and licences

- **Raw data from**: TODO URL of the original repository, or "own data".
- **Obtained on**: TODO date on which the raw files were downloaded or received.
- **Agreement of the authors**: TODO "not needed" (the licence allows the use), "own data", or who agreed, to what, and when. The written agreement is in `permission.txt` or `permission.pdf`. A source without a licence needs the agreement.

| Files | Licence |
|---|---|
| `original_data.zip` | TODO the licence of the original data, for example CC BY 4.0 |
| `processed_data.zip` | CC BY-NC-SA 4.0 |
| `preprocess_data`, `test_reproduction` | MIT |

## Raw files

What each file in `original_data/` contains.

| File | Content |
|---|---|
| TODO `fixations.csv` | TODO one row per fixation |

## Conversion

How the raw data map to the Trace-101 format.

| Trace-101 field | Raw variable | Notes |
|---|---|---|
| TODO `trial.choice.option_id` | TODO `resp` | TODO 1 = left, 2 = right |

- **Time**: TODO unit and zero point of the raw time stamps.
- **Coordinates**: TODO origin, unit, screen size. Delete if there are none.
- **Areas**: TODO how the areas of interest were defined, and by whom.
- **Exclusions**: TODO which participants or trials the original study excluded, and how they are flagged.
- **Joining files**: TODO how response data and process data were matched, if they come from different files. Delete if there is one file.
- **Names**: TODO source names that were replaced, with the new name. Write "None" if all names are those of the source.
- **Left out**: TODO columns of the source that are exact recodings of other columns and were not converted. Write "None" if this does not apply.
- **Inferred by the converter**: TODO everything that is not stated in the source data or the article, for example time zero or the meaning of a code. Write "Nothing" if this does not apply.

## Not converted or unknown

TODO experiments, files, or variables that are not converted, and values that are set to `null`, each with the reason. Write "Nothing" if this does not apply.

## Reproduction

`test_reproduction` compares the raw data, the converted data, and the article.

| Result | Location in article | Published | Raw data | Converted data |
|---|---|---|---|---|
| TODO number of participants | TODO p. 4 | TODO 48 | TODO 48 | TODO 48 |
| TODO number of trials | | | | |
| TODO proportion of risky choices | TODO Table 1 | | | |
| TODO mean dwell time per area (ms) | TODO Table 2 | | | |

**Deviations from the article**: TODO each value that differs from the article, with the likely reason. Write "None" if all values agree.

## How to run

Unpack `original_data.zip` and `processed_data.zip` next to the scripts. Then:

```bash
TODO python3 preprocess_data.py
TODO python3 test_reproduction.py
```

- **Software**: TODO language version and packages with versions, for example Python 3.11, pandas 2.2.
- **Run time**: TODO approximate.
