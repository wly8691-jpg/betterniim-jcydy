#!/usr/bin/env python3
"""One-shot converter: niimbluelib's TypeScript model table -> printer-models.json.

Kept in the repository so the provenance of every row in the registry is
checkable, and so a future refresh against upstream is a re-run rather than a
hand-merge.  See docs/PROTOCOL.md for attribution.
"""
import json, re, sys, pathlib

src = pathlib.Path(sys.argv[1]).read_text()
tasks_src = pathlib.Path(sys.argv[2]).read_text()

LT = {
    "Invalid": 0, "WithGaps": 1, "Black": 2, "Continuous": 3, "Perforated": 4,
    "Transparent": 5, "PvcTag": 6, "BlackMarkGap": 10, "HeatShrinkTube": 11,
}
LT_NAME = {
    0: "invalid", 1: "withGaps", 2: "black", 3: "continuous", 4: "perforated",
    5: "transparent", 6: "pvcTag", 10: "blackMarkGap", 11: "heatShrinkTube",
}

block = src[src.index("export const modelsLibrary"):]
entries = re.findall(r"\{\s*model:\s*PrinterModel\.(\w+),\s*id:\s*\[([^\]]*)\],\s*dpi:\s*(\d+),\s*printDirection:\s*\"(\w+)\",\s*printheadPixels:\s*(\d+),\s*paperTypes:\s*\[([^\]]*)\],\s*densityMin:\s*(\d+),\s*densityMax:\s*(\d+),\s*densityDefault:\s*(\d+),\s*\}", block)

# --- print task families -------------------------------------------------
FAMILY = {
    "D11_V1": "d11V1", "D110": "d110", "B1": "b1", "B21_V1": "b21V1",
    "B21_L2B": "b21L2B", "D110M_V4": "d110mV4", "H1S": "h1s",
}
task_block = tasks_src[tasks_src.index("export const modelPrintTasks"):tasks_src.index("export const findPrintTask")]
by_model, by_model_version = {}, {}
for task, body in re.findall(r"(\w+):\s*\[([^\]]*)\]", task_block):
    fam = FAMILY.get(task)
    if not fam:
        continue
    for m in re.finditer(r"\{\s*m:\s*M\.(\w+),\s*v:\s*(\d+)\s*\}", body):
        by_model_version.setdefault(m.group(1), {})[int(m.group(2))] = fam
    plain = re.sub(r"\{[^}]*\}", "", body)
    for m in re.finditer(r"M\.(\w+)", plain):
        by_model.setdefault(m.group(1), fam)

# Only the B1 has been driven against real hardware in this repository.
VERIFIED = {"B1"}

models = []
for (name, ids, dpi, direction, head, papers, dmin, dmax, ddef) in entries:
    id_list = [int(x.strip()) for x in ids.split(",") if x.strip()]
    paper_list = [LT_NAME[LT[p.strip().removeprefix("LT.")]] for p in papers.split(",") if p.strip()]
    models.append({
        "model": name,
        "displayName": name.replace("_", " "),
        "ids": id_list,
        "dpi": int(dpi),
        "printDirection": direction,
        "printheadPixels": int(head),
        "paperTypes": paper_list,
        "densityMin": int(dmin),
        "densityMax": int(dmax),
        "densityDefault": int(ddef),
        "printTaskFamily": by_model.get(name, "b1"),
        "printTaskFamilyByProtocolVersion": {str(k): v for k, v in sorted(by_model_version.get(name, {}).items())},
        "supportTier": "verified" if name in VERIFIED else "untested",
    })

models.sort(key=lambda m: m["model"])
out = {
    "schemaVersion": 1,
    "note": "Adding a printer means adding one entry here. See docs/PRINTERS.md.",
    "models": models,
}
print(json.dumps(out, indent=2, ensure_ascii=False))
