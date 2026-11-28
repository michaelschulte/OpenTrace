# Trace-101

A community database of process-tracing data in decision research.

Trace-101 collects existing process-tracing datasets (eye-tracking, mouse-tracking, Mouselab and other information boards, verbal protocols, physiological measures, response times) and converts them to one open, standardised format. The common format allows data to be reused and compared across studies and methods, and to be used for developing and testing computational models of decision processes, including large language models. Decision research is understood broadly: every response is a decision, whether it expresses a preference, a judgment, or a perceptual, memory, or language response. Everyone who adds a dataset, whether claimed from the list of open datasets or their own, is a co-author of the article describing the database.

- Project website: https://michaelschulte.github.io/OpenTrace/
- Data standard: [`site/schema/study.schema.json`](site/schema/study.schema.json)
- Contribution guide: https://michaelschulte.github.io/OpenTrace/contribute.html

Contributions are accepted until 30 April 2027.

## Repository

- `studies/`: one folder per study with its documentation (`README.md`). All other files of a study (raw data, converted data, conversion script, reproduction test) are in the Zenodo record named in its README; the records are collected in the [Trace-101 community](https://zenodo.org/communities/trace-101) on Zenodo. `sample.json` shows the first trials of the converted data. The template is in `studies/_template`.
- `tools/`: `check_study.py` checks a study folder or its Zenodo record and validates the converted data; it also runs on every pull request that adds a study. `crawl_zenodo.py` copies the Zenodo records of all studies into one folder and writes the `sample.json` files. `fetch_data.py` downloads raw data that may not be copied to Zenodo.
- `site/`: the project website and the schema.

Contributed data are licensed under CC BY-NC-SA 4.0. Code is licensed under the MIT License.

The project is led by Michael Schulte-Mecklenbeck (University of Bern; Max Planck Institute for Human Development) and Dirk U. Wulff (Vienna University of Economics and Business; Max Planck Institute for Human Development).
