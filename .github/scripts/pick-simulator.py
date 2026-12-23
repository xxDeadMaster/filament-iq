"""Prints the id of an iPhone Pro simulator on the newest installed iOS.

Reads `xcrun simctl list devices available --json` from standard input.
"""
import json
import sys

best = None
for runtime, devices in json.load(sys.stdin)["devices"].items():
    if ".iOS-" not in runtime:
        continue
    version = tuple(int(part) for part in runtime.split(".iOS-")[1].split("-"))
    for device in devices:
        name = device["name"]
        if not name.startswith("iPhone"):
            continue
        key = (version, "Pro" in name and "Max" not in name, name)
        if best is None or key > best[0]:
            best = (key, device["udid"])

if best is None:
    sys.exit("No iPhone simulator is installed on this machine.")

print("Simulator:", best[0][2], "iOS", ".".join(map(str, best[0][0])), file=sys.stderr)
print(best[1])
