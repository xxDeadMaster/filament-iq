"""Prints the id of an iPhone Pro simulator on the newest installed iOS.

Add a number such as 18 to stay on that iOS version. Reads `xcrun simctl list devices available --json` from standard input.
"""
import json
import re
import sys

wanted = int(sys.argv[1]) if len(sys.argv) > 1 else None
best = None
for runtime, devices in json.load(sys.stdin)["devices"].items():
    # Device-specific runtimes such as "iOS-27-0-iPhone19" are skipped.
    match = re.search(r"\.iOS-(\d+(?:-\d+)*)$", runtime)
    if match is None:
        continue
    version = tuple(int(part) for part in match.group(1).split("-"))
    if wanted is not None and version[0] != wanted:
        continue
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
