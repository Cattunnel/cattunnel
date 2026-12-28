#!/usr/bin/env python3
"""Architectural linter for CatTunnel's Dart codebase (`lib/`).

Checks the same structural properties `deslop-please` enforces on Rust/Python:
- File-level import cycles (Tarjan strongly connected components > 1)
- Layer inversions (`data -> feature`, `common -> feature`)
- Long non-generated files (informational, or strict with --max-loc)

Exit code is 0 unless `--strict` is set and a cycle or `data -> feature`
inversion is found (or an explicit `--max-*` budget is exceeded).
"""

from __future__ import annotations

import argparse
import collections
import json
import os
import re
import sys

PKG_IMPORT_RE = re.compile(r"""import\s+['"]package:trusttunnel/([^'"]+)['"]""")
REL_IMPORT_RE = re.compile(r"""import\s+['"](\.[^'"]+)['"]""")
PART_OF_RE = re.compile(r"""^\s*part\s+of\b""", re.MULTILINE)


def collect_dart_files(lib_dir: str) -> list[str]:
    files: list[str] = []
    for dirpath, _, fnames in os.walk(lib_dir):
        for name in sorted(fnames):
            if not name.endswith(".dart"):
                continue
            if name.endswith(".g.dart") or name.endswith(".freezed.dart"):
                continue
            rel = os.path.relpath(os.path.join(dirpath, name), lib_dir).replace(os.sep, "/")
            if rel.startswith("common/localization/generated/"):
                continue
            files.append(rel)
    return sorted(files)


def build_graph(lib_dir: str, files: list[str]):
    file_set = set(files)
    graph: dict[str, set[str]] = collections.defaultdict(set)
    loc: dict[str, int] = {}

    for rel in files:
        path = os.path.join(lib_dir, rel)
        with open(path, encoding="utf-8", errors="ignore") as fh:
            text = fh.read()
        loc[rel] = text.count("\n") + 1
        if PART_OF_RE.search(text):
            continue
        for match in PKG_IMPORT_RE.finditer(text):
            tgt = match.group(1)
            if tgt != rel and tgt in file_set:
                graph[rel].add(tgt)
        for match in REL_IMPORT_RE.finditer(text):
            tgt = os.path.normpath(os.path.join(os.path.dirname(rel), match.group(1))).replace(os.sep, "/")
            if tgt != rel and tgt in file_set:
                graph[rel].add(tgt)

    return graph, loc


def tarjan_sccs(nodes: list[str], adj: dict[str, set[str]]) -> list[list[str]]:
    index = 0
    indices: dict[str, int] = {}
    lowlink: dict[str, int] = {}
    stack: list[str] = []
    on_stack: set[str] = set()
    sccs: list[list[str]] = []

    sys.setrecursionlimit(max(sys.getrecursionlimit(), len(nodes) * 4 + 1000))

    def strongconnect(node: str) -> None:
        nonlocal index
        indices[node] = lowlink[node] = index
        index += 1
        stack.append(node)
        on_stack.add(node)
        for nxt in sorted(adj.get(node, ())):
            if nxt not in indices:
                strongconnect(nxt)
                lowlink[node] = min(lowlink[node], lowlink[nxt])
            elif nxt in on_stack:
                lowlink[node] = min(lowlink[node], indices[nxt])
        if lowlink[node] == indices[node]:
            comp: list[str] = []
            while True:
                w = stack.pop()
                on_stack.remove(w)
                comp.append(w)
                if w == node:
                    break
            if len(comp) > 1:
                sccs.append(sorted(comp))

    for n in nodes:
        if n not in indices:
            strongconnect(n)
    return sorted(sccs)


def analyze(repo_root: str, long_file_threshold: int) -> dict:
    lib_dir = os.path.join(repo_root, "lib")
    files = collect_dart_files(lib_dir)
    graph, loc = build_graph(lib_dir, files)

    file_cycles = tarjan_sccs(files, graph)

    dir_graph: dict[str, set[str]] = collections.defaultdict(set)
    for u, vs in graph.items():
        du = "/".join(u.split("/")[:2]) if "/" in u else "."
        for v in vs:
            dv = "/".join(v.split("/")[:2]) if "/" in v else "."
            if du != dv:
                dir_graph[du].add(dv)
    dir_cycles = tarjan_sccs(sorted(dir_graph.keys()), dir_graph)

    data_to_feature: list[list[str]] = []
    common_to_feature: list[list[str]] = []
    common_to_di: list[list[str]] = []
    common_to_widgets: list[list[str]] = []

    for u, vs in sorted(graph.items()):
        lu = u.split("/")[0]
        for v in sorted(vs):
            lv = v.split("/")[0]
            if lu == "data" and lv == "feature":
                data_to_feature.append([u, v])
            elif lu == "common" and lv == "feature":
                common_to_feature.append([u, v])
            elif lu == "common" and lv == "di":
                common_to_di.append([u, v])
            elif lu == "common" and lv == "widgets":
                common_to_widgets.append([u, v])

    long_files = [
        {"file": f, "loc": lines}
        for f, lines in sorted(loc.items(), key=lambda kv: (-kv[1], kv[0]))
        if lines > long_file_threshold
    ]

    return {
        "files_analyzed": len(files),
        "total_loc": sum(loc.values()),
        "file_cycles": file_cycles,
        "dir_cycles": dir_cycles,
        "layer_inversions": {
            "data_to_feature": data_to_feature,
            "common_to_feature": common_to_feature,
            "common_to_di": common_to_di,
            "common_to_widgets": common_to_widgets,
        },
        "long_files": long_files,
    }


def main() -> int:
    parser = argparse.ArgumentParser(description="Check CatTunnel Dart architecture invariants.")
    parser.add_argument(
        "--root",
        default=os.path.abspath(os.path.join(os.path.dirname(__file__), "..")),
        help="Repository root containing lib/",
    )
    parser.add_argument("--json", action="store_true", help="Emit JSON report")
    parser.add_argument("--strict", action="store_true", help="Fail if any file cycle or data->feature inversion exists")
    parser.add_argument("--max-file-cycles", type=int, default=None, help="Fail if file cycles exceed N")
    parser.add_argument("--max-data-to-feature", type=int, default=None, help="Fail if data->feature edges exceed N")
    parser.add_argument("--long-file-threshold", type=int, default=800, help="LOC threshold for long-file reporting")
    args = parser.parse_args()

    report = analyze(args.root, args.long_file_threshold)

    if args.json:
        print(json.dumps(report, indent=2))
    else:
        print(f"Analyzed {report['files_analyzed']} Dart files ({report['total_loc']} LOC)")
        print(f"File-level import cycles: {len(report['file_cycles'])}")
        for cycle in report["file_cycles"]:
            print("  CYCLE:", " -> ".join(cycle))
        print(f"Module-level (depth-2) cycles: {len(report['dir_cycles'])}")
        for cycle in report["dir_cycles"]:
            print(f"  DIR CYCLE ({len(cycle)}):", ", ".join(cycle))
        inv = report["layer_inversions"]
        print(f"Layer inversions: data->feature={len(inv['data_to_feature'])}, "
              f"common->feature={len(inv['common_to_feature'])}, "
              f"common->di={len(inv['common_to_di'])}, "
              f"common->widgets={len(inv['common_to_widgets'])}")
        for u, v in inv["data_to_feature"]:
            print(f"  data->feature: {u} -> {v}")
        print(f"Long files (>{args.long_file_threshold} LOC): {len(report['long_files'])}")
        for item in report["long_files"]:
            print(f"  {item['loc']:4d} LOC  {item['file']}")

    failed = False
    n_cycles = len(report["file_cycles"])
    n_d2f = len(report["layer_inversions"]["data_to_feature"])

    if args.strict and (n_cycles > 0 or n_d2f > 0):
        failed = True
    if args.max_file_cycles is not None and n_cycles > args.max_file_cycles:
        failed = True
    if args.max_data_to_feature is not None and n_d2f > args.max_data_to_feature:
        failed = True

    return 1 if failed else 0


if __name__ == "__main__":
    raise SystemExit(main())
