"""Rebuild the table on site/datasets.html from the screening list.

Usage: python3 tools/build_datasets.py path/to/final_include.csv
"""
import csv, html, pathlib, re, sys
from urllib.parse import urlencode

NEW_ISSUE = "https://github.com/michaelschulte/OpenTrace/issues/new?"

METHODS = [("eye_tracking", "Eye-tracking"), ("mouse_tracking", "Mouse-tracking"),
           ("information_board", "Information boards"), ("verbal_protocol", "Verbal protocols"),
           ("physiological", "Physiological measures"), ("response_time", "Response times")]
TASKS = {"preferential": "Preferential choice", "judgment_estimation": "Judgment",
         "social_strategic": "Social and strategic", "perceptual": "Perceptual",
         "categorisation": "Categorisation", "memory": "Memory",
         "linguistic": "Language", "other": "Other"}
ORDER = [m for m, _ in METHODS]
LABEL = dict(METHODS)

rows = []
for r in csv.DictReader(open(sys.argv[1], encoding="utf-8-sig")):
    methods = sorted({m.strip() for m in r["screen_methods"].split(",")}, key=ORDER.index)
    ready = r["licence_action"].startswith("ok")
    rows.append((ORDER.index(methods[0]), not ready, r["title"].strip().lower(), r, methods, ready))
rows.sort(key=lambda x: x[:3])

out = []
for _, _, _, r, methods, ready in rows:
    out.append(
        '          <tr data-method="%s" data-task="%s" data-licence="%s">'
        '<td><a href="%s">%s</a></td><td>%s</td><td>%s</td><td>%s</td>'
        '<td class="claim"><a href="%s">Claim</a></td></tr>' % (
            " ".join(methods), r["decision_type"], "ready" if ready else "ask",
            html.escape(r["url"]), html.escape(" ".join(r["title"].split())),
            ", ".join(LABEL[m] for m in methods).capitalize(),
            TASKS[r["decision_type"]], "Compatible" if ready else "Ask authors",
            html.escape(NEW_ISSUE + urlencode({
                "template": "claim.yml", "title": "Claim: " + " ".join(r["title"].split()),
                "dataset": " ".join(r["title"].split()), "link": r["url"]}))))

page = pathlib.Path(__file__).resolve().parent.parent / "site" / "datasets.html"
text = page.read_text(encoding="utf-8")
text, n = re.subn(r"(<!-- datasets:start -->).*?(\s*<!-- datasets:end -->)",
                  lambda m: m.group(1) + "\n" + "\n".join(out) + m.group(2), text, flags=re.S)
assert n == 1, "markers not found"
text = re.sub(r'(<span id="shown">)\d+', r"\g<1>%d" % len(rows), text)
page.write_text(text, encoding="utf-8")
print(len(rows), "rows written")
