#!/bin/bash
# Smoke test in a disposable GitHub runner's iOS simulator.
set -euo pipefail
device=$(xcrun simctl list devices available -j | python3 -c '
import json,sys
devices=json.load(sys.stdin)["devices"]
print(next(d["udid"] for r in sorted(devices,reverse=True) if ".iOS-26-" in r
           for d in devices[r] if d["name"].startswith("iPhone")))
')
xcrun simctl boot "$device"
trap 'xcrun simctl shutdown "$device" || true' EXIT
app="$RUNNER_TEMP/SimBuild/Build/Products/Debug-iphonesimulator/VolvoMonitor.app"
bundle=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app/Info.plist")
xcrun simctl bootstatus "$device" -b
xcrun simctl install "$device" "$app"
xcrun simctl launch "$device" "$bundle" -MonitorDemoSmoke
container=$(xcrun simctl get_app_container "$device" "$bundle" data)
python3 - "$container" <<'PY'
from pathlib import Path
import json, sqlite3, sys, time
directory = Path(sys.argv[1]) / "Library/Application Support"
last = "no simulation store"
for _ in range(110):
    time.sleep(2)
    for store in directory.rglob("*.store"):
        try:
            db = sqlite3.connect(store.as_uri() + "?mode=ro", uri=True, timeout=1)
            try:
                trips = [json.loads(row[0]) for row in db.execute("SELECT ZPAYLOAD FROM ZSUMMARY")]
                samples = [json.loads(row[0]) for row in db.execute("SELECT ZPAYLOAD FROM ZDETAIL")]
            finally:
                db.close()
        except sqlite3.Error as error:
            last = str(error)
            continue
        burns = {b["result"] for t in trips for b in t["burns"]}
        codes = {f["code"] for t in trips for f in t["faults"]}
        last = f"{store.name}, {len(trips)} sessions, {len(samples)} samples, {burns}, {codes}"
        if len(trips) == 2 and all(t["demo"] and t["closed"] for t in trips):
            assert {"finished", "interrupted"} <= burns, last
            assert "P0401" in codes and any(s["gap"] for s in samples), last
            scans = [s for trip in trips for s in trip.get("scans", [])]
            assert len(scans) == 4 and all(s["demo"] for s in scans), last
            assert any(s.get("freezeCode") == "P0401" and "rpm" in s["freeze"] for s in scans), last
            assert any(s["responses"].get("03") == "noDataPID" for s in scans), last
            last += f", {len(scans)} DTC scans"
            cycles = [b for trip in trips for b in trip["burns"]]
            assert all(b["observedStart"] and b["kind"] == "regenActive" for b in cycles), last
            assert all(b["peakPressure"] > 0 and b["peak"] > 0 for b in cycles), last
            assert all(any(b["start"] <= s["time"] <= b["end"] and not s["gap"] for s in samples)
                       for b in cycles), last
            assert len(samples) >= 10, last
            logs = [trip["events"] for trip in trips]
            alarms = [e for log in logs for e in log["episodes"]]
            assert len(alarms) == 1 and alarms[0]["metric"] == "volts", last
            assert alarms[0]["samples"] == 5 and alarms[0]["extreme"] == 11.4, last
            assert alarms[0]["end"] == "backInRange" and alarms[0]["normalValue"] == 14.2, last
            assert any(log["gaps"] for log in logs), last
            fuel = [trip["fuelObservation"] for trip in trips]
            assert all(f["pairedSeconds"] > 0 for f in fuel), last
            assert all(0 < t["covered"] <= t["distance"] and t["liters"] > 0 for t in trips), last
            assert any(f["stationaryLiters"] > 0 and 0 < f["stationaryFuelSeconds"] <= f["stationarySeconds"]
                       for f in fuel), last
            assert all("vehicleReport" not in trip for trip in trips), last
            metrics = {k for sample in samples for k in sample["values"] if isinstance(k,str)}
            assert {"boostActual","boostTarget","boostDeviation","egt1","egt4","intervalMinutes"} <= metrics, metrics
            print(f"::notice::iOS 26 simulator confirmed event journal, OBD check, live history, fuel coverage, stationary fuel, gap reset and SwiftData: {last}")
            sys.exit(0)
raise SystemExit("Simulator error: " + last)
PY
