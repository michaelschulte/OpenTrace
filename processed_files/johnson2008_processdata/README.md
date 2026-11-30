# Johnson et al. 2008 Process Data

Pilot dataset for OpenProcess. **Level 2** under the OpenProcess Trace
Standard **0.3.0-draft** (TRACE_STANDARD_DRAFT.md): full rich schema plus the
Level 1 core tables (`processed_data/trace_events_core.csv`,
`processed_data/trials_core.csv`), the acquisition-only compatibility view
`processed_data/events_core.csv` (standard Section 8.3), and Level 3 prompts.
Dataset metadata, including `standard_version` and the required MouselabWEB
acquisition metadata: `dataset.json`.

## Source

Johnson, Schulte-Mecklenbeck, and Willemsen (2008), "Process Models Deserve
Process Data."

Local private source file:

```text
../rawdata/Johnson2008/2options_base.csv
```

The raw file contains IP addresses and exact submission timestamps. Those fields
are excluded from processed public outputs.

## Scope

This pilot converts event-level MouselabWEB data into the OpenProcess process
standard. The source data contain two-option risky-choice trials with mouseover,
mouseout, click, submit, and ordering events.

## Current Field Decisions

- `Wa/Wb` are outcomes.
- `Pa/Pb` are probabilities.
- `a/b` identify options A/B.
- `1/2` are cell enumerations.
- `condnum` is ignored.
- `WPorder` is preserved as the display-order code.
- `ip`, exact `submitted`, and raw `subject` IDs are not written to processed
  outputs.

## Rebuild

From the project root:

```sh
Rscript johnson2008_processdata/preprocess_data.R
```

Outputs are written to:

```text
johnson2008_processdata/processed_data/
```

Then generate trial-level LLM examples:

```sh
python3 johnson2008_processdata/generate_prompts.py
```

This writes:

```text
johnson2008_processdata/prompts.jsonl
johnson2008_processdata/prompts.jsonl.zip
```
