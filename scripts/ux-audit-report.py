#!/usr/bin/env python3
"""Builds reports/ux-audit/latest/ux-quality.json from evidence that actually exists.

Inputs (all optional; missing inputs leave criteria UNTESTED, never passed):
  --tests <file>        output of `swift test ... --filter <ux suites>` (Swift Testing ✔/✘ lines)
  --shots <dir>         reports/ux-audit/screenshots/after (PNG + JSON sidecars from scripts/ux-audit.sh)
  --review <file>       JSON list of manual-review evidence: [{"criterion": "...", "reference": "...", "passed": bool, "detail": "..."}]
The JSON schema matches FleetCore.UXLayoutQualityReport (decoded by the Quality Center).
"""
import argparse, json, pathlib, re, datetime

EXPECTED = {"1024x700": "compact", "1280x800": "laptop", "1440x900": "laptop", "1512x982": "desktop",
            "1920x1080": "desktop", "2560x1440": "ultrawide", "3440x1440": "ultrawide"}

TEST_MAP = {
    "responsive_layout": ["profilesMatchAcceptanceMatrix", "breakpointsAreInclusiveLowerBounds", "heightIsConsideredIndependently",
                          "largerTextBehavesLikeANarrowerWindow", "forcedControlRoomOnSmallWindowDoesNotDockInspector"],
    "component_overlap": ["noCollisionsAtAnySizeOrZoomLevel", "largeFanOutCollapsesIntoExpandableGroup"],
    "information_density": ["laptopKeepsInspectorClosedAndCanvasAtLeast70Percent", "compactNeverDocksTheInspector"],
    "state_consistency": ["completedExecutionWithFailedValidationIsNotSuccess", "completedOutcomeWithoutPassingValidationCannotBeAccepted",
                          "failedStageBlocksAcceptanceEvenIfVerifierPassed", "projectStateDoesNotLeakAcrossProjects"],
    "layout_persistence": ["roundTripsAndSanitizes", "corruptDataYieldsValidDefaults", "resetRestoresDefaults"],
    "navigation_efficiency": ["focusModeHidesNavigationAndInspector"],
    "interaction_responsiveness": ["layoutOf64WorkersIsFast"],
}


def test_evidence(path):
    text = pathlib.Path(path).read_text(errors="replace")
    results = {}
    for m in re.finditer(r"(✔|✘) Test (\w+)\(\)", text):
        results[m.group(2)] = m.group(1) == "✔"
    ev = {}
    for crit, names in TEST_MAP.items():
        for n in names:
            if n in results:
                ev.setdefault(crit, []).append({"kind": "automatedTest", "reference": f"FleetCoreTests/{n}",
                                                "passed": results[n], "detail": "swift test --build-system native"})
    return ev


def shot_evidence(d):
    ev = {}
    for js in sorted(pathlib.Path(d).glob("*.json")):
        info = json.loads(js.read_text())
        name = js.stem
        size = name.split("-")[-1]
        png = js.with_suffix(".png")
        if not png.exists():
            continue
        exp = EXPECTED.get(size)
        prof = info.get("profile")
        if exp and prof:
            ev.setdefault("responsive_layout", []).append({
                "kind": "screenshot", "reference": str(png.relative_to(pathlib.Path.cwd())) if png.is_absolute() else str(png),
                "passed": prof == exp, "detail": f"profile={prof} expected={exp} frame={info.get('windowFrame')}"})
        if name.startswith("flow-") and size in ("1280x800", "1440x900") and "policyCanvasFraction" in info:
            frac = info["policyCanvasFraction"]
            ev.setdefault("information_density", []).append({
                "kind": "measurement", "reference": str(png), "passed": frac >= 0.70 and not info.get("inspectorVisible", False),
                "detail": f"canvas fraction {frac:.2f} with inspectorVisible={info.get('inspectorVisible')} (target ≥ 0.70, inspector closed)"})
    return ev


def font_scan(root="Sources/Fleet"):
    small = []
    for p in pathlib.Path(root).rglob("*.swift"):
        for i, line in enumerate(p.read_text().splitlines(), 1):
            for m in re.finditer(r"\.system\(size:\s*([0-9.]+)", line):
                if float(m.group(1)) < 11:
                    small.append(f"{p}:{i} ({m.group(1)} pt)")
    return {"typography_readability": [{"kind": "measurement", "reference": "static scan: .system(size:) < 11 pt in Sources/Fleet",
                                        "passed": not small, "detail": f"{len(small)} occurrences" + (": " + "; ".join(small[:12]) if small else "")}]}


def merge(*dicts):
    out = {}
    for d in dicts:
        for k, v in d.items():
            out.setdefault(k, []).extend(v)
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--tests"); ap.add_argument("--shots"); ap.add_argument("--review")
    ap.add_argument("--out", default="reports/ux-audit/latest/ux-quality.json")
    a = ap.parse_args()
    parts = [font_scan()]
    if a.tests: parts.append(test_evidence(a.tests))
    if a.shots: parts.append(shot_evidence(a.shots))
    if a.review:
        rv = {}
        for e in json.loads(pathlib.Path(a.review).read_text()):
            rv.setdefault(e["criterion"], []).append({"kind": "manualReview", "reference": e["reference"],
                                                      "passed": bool(e["passed"]), "detail": e.get("detail", "")})
        parts.append(rv)
    ev = merge(*parts)
    ids = ["responsive_layout", "visual_hierarchy", "information_density", "typography_readability", "component_overlap",
           "navigation_efficiency", "accessibility", "state_consistency", "interaction_responsiveness", "layout_persistence"]
    report = {"generatedAt": datetime.datetime.now(datetime.timezone.utc).replace(microsecond=0).isoformat().replace("+00:00", "Z"),
              "criteria": [{"id": i, "evidence": ev.get(i, [])} for i in ids]}
    out = pathlib.Path(a.out); out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(json.dumps(report, indent=2, sort_keys=True))
    for c in report["criteria"]:
        e = c["evidence"]
        status = "UNTESTED" if not e else ("VERIFIED" if all(x["passed"] for x in e) else "FAILED")
        print(f"{status:9} {c['id']:28} {sum(x['passed'] for x in e)}/{len(e)}")
    print(f"wrote {out}")


if __name__ == "__main__":
    main()
