#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
# Builds the results page (GitHub Pages) from the CSV files in docs/results/.
#
# usage: results_site.py <results dir> <output dir> [--repo-url <https://github.com/owner/repo>]
#
# One chart per metric, commits in date order along the x axis. Hovering a point shows the
# value, the commit, its date and subject; clicking it opens the commit (with --repo-url).
# Results for different synthesis constraints are separate series.
import argparse
import csv
import html
import json
import os

# (key, title, unit, reference lines)
SYN_METRICS = [
    ("fmax_mhz", "Fmax", "MHz", [(100, "required 100"), (150, "target 150"), (200, "stretch 200")]),
    ("lut", "LUTs", "", []),
    ("ff", "Flip-flops", "", []),
    ("dsp", "DSPs", "", []),
    ("bram", "Block RAM tiles", "", []),
]

PAGE = """<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Overisc results</title>
<style>
  :root {{ --bg: #ffffff; --fg: #1f2328; --muted: #656d76; --grid: #d0d7de; --card: #f6f8fa; }}
  @media (prefers-color-scheme: dark) {{
    :root {{ --bg: #0d1117; --fg: #e6edf3; --muted: #8d96a0; --grid: #30363d; --card: #161b22; }}
  }}
  body {{ margin: 0; background: var(--bg); color: var(--fg);
         font: 14px/1.5 -apple-system, BlinkMacSystemFont, "Segoe UI", Helvetica, Arial, sans-serif; }}
  main {{ max-width: 1100px; margin: 0 auto; padding: 24px 16px; }}
  h1 {{ font-size: 24px; margin: 0 0 4px; }}
  p.note {{ color: var(--muted); margin: 0 0 24px; }}
  h2 {{ font-size: 18px; margin: 32px 0 8px; }}
  .grid {{ display: grid; grid-template-columns: repeat(auto-fit, minmax(320px, 1fr)); gap: 16px; }}
  .card {{ background: var(--card); border: 1px solid var(--grid); border-radius: 8px; padding: 12px; }}
  .card h3 {{ font-size: 14px; margin: 0 0 8px; }}
  .chart {{ position: relative; height: 260px; }}
  .empty {{ color: var(--muted); }}
</style>
</head>
<body>
<main>
<h1>Overisc results</h1>
<p class="note">{note}</p>
<h2>Out-of-context synthesis of the core</h2>
<p class="note">{syn_note}</p>
<div class="grid" id="syn"></div>
</main>
<script src="https://cdn.jsdelivr.net/npm/chart.js@4.4.1/dist/chart.umd.min.js"></script>
<script>
const DATA = {data};
const REPO = {repo};
const css = (name) => getComputedStyle(document.documentElement).getPropertyValue(name).trim();
const COLORS = ["#2f81f7", "#d29922", "#3fb950", "#db61a2", "#a371f7"];

function chart(container, metric, commits, series) {{
  const card = document.createElement("div");
  card.className = "card";
  card.innerHTML = "<h3></h3><div class='chart'><canvas></canvas></div>";
  card.querySelector("h3").textContent = metric.title + (metric.unit ? " [" + metric.unit + "]" : "");
  container.appendChild(card);

  const datasets = series.map((s, i) => ({{
    label: s.label,
    data: commits.map((c) => (c.commit in s.values ? s.values[c.commit] : null)),
    borderColor: COLORS[i % COLORS.length],
    backgroundColor: COLORS[i % COLORS.length],
    pointRadius: 4,
    pointHoverRadius: 6,
    spanGaps: true,
    tension: 0,
  }}));
  for (const [value, label] of metric.refs) {{
    datasets.push({{
      label: label,
      data: commits.map(() => value),
      borderColor: css("--muted"),
      borderDash: [4, 4],
      borderWidth: 1,
      pointRadius: 0,
      pointHoverRadius: 0,
    }});
  }}

  new Chart(card.querySelector("canvas"), {{
    type: "line",
    data: {{ labels: commits.map((c) => c.commit.slice(0, 7)), datasets }},
    options: {{
      maintainAspectRatio: false,
      interaction: {{ mode: "nearest", intersect: true }},
      scales: {{
        x: {{ ticks: {{ color: css("--muted") }}, grid: {{ color: css("--grid") }} }},
        // All metrics are non-negative; start every axis at 0 so changes are not exaggerated.
        y: {{ min: 0, ticks: {{ color: css("--muted") }}, grid: {{ color: css("--grid") }} }},
      }},
      plugins: {{
        legend: {{ labels: {{ color: css("--fg") }} }},
        tooltip: {{
          filter: (item) => item.datasetIndex < series.length,
          callbacks: {{
            title: (items) => {{
              const c = commits[items[0].dataIndex];
              return c.commit + "  " + c.date.slice(0, 10);
            }},
            label: (item) => item.dataset.label + ": " + item.formattedValue,
            afterBody: (items) => commits[items[0].dataIndex].subject,
          }},
        }},
      }},
      onClick: (event, elements) => {{
        if (!REPO || !elements.length || elements[0].datasetIndex >= series.length) return;
        window.open(REPO + "/commit/" + commits[elements[0].index].commit, "_blank");
      }},
    }},
  }});
}}

function render(id, block) {{
  const container = document.getElementById(id);
  if (!block.commits.length) {{
    container.innerHTML = "<p class='empty'>No results yet.</p>";
    return;
  }}
  for (const metric of block.metrics) {{
    chart(container, metric, block.commits, block.series[metric.key]);
  }}
}}

render("syn", DATA.syn);
</script>
</body>
</html>
"""


def read_csv(path):
    try:
        with open(path, newline="") as f:
            return list(csv.DictReader(f))
    except FileNotFoundError:
        return []


def syn_block(rows):
    rows = sorted(rows, key=lambda r: r["date"])
    commits, seen = [], set()
    for r in rows:
        if r["commit"] not in seen:
            seen.add(r["commit"])
            commits.append({"commit": r["commit"], "date": r["date"], "subject": r["subject"]})
    # one series per (part, period) constraint
    groups = {}
    for r in rows:
        groups.setdefault((r["part"], r["period_ns"]), []).append(r)
    series = {}
    for key, _, _, _ in SYN_METRICS:
        series[key] = []
        for (part, period), rs in sorted(groups.items()):
            series[key].append({
                "label": f"{part}, {period} ns",
                "values": {r["commit"]: float(r[key]) for r in rs},
            })
    metrics = [{"key": k, "title": t, "unit": u, "refs": refs} for k, t, u, refs in SYN_METRICS]
    return {"commits": commits, "series": series, "metrics": metrics}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("results")
    ap.add_argument("out")
    ap.add_argument("--repo-url", default="")
    a = ap.parse_args()

    syn = syn_block(read_csv(os.path.join(a.results, "syn.csv")))
    data = {"syn": syn}
    page = PAGE.format(
        note=html.escape("One point per recorded commit. Hover for details; click to open the commit."),
        syn_note=html.escape("xc7a100t-1, core only, after place and route. "
                             "Fmax = 1000 / (period - WNS) over register-to-register paths."),
        data=json.dumps(data).replace("</", "<\\/"),
        repo=json.dumps(a.repo_url),
    )
    os.makedirs(a.out, exist_ok=True)
    with open(os.path.join(a.out, "index.html"), "w") as f:
        f.write(page)
    print(f"results page: {os.path.join(a.out, 'index.html')} "
          f"({len(syn['commits'])} synthesis results)")


if __name__ == "__main__":
    main()
