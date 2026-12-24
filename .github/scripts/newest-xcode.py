"""Prints the path of the newest finished Xcode on this Mac. Betas are a last resort."""
import glob
import plistlib
import sys

choices = []
for app in glob.glob("/Applications/Xcode*.app"):
    with open(f"{app}/Contents/Info.plist", "rb") as file:
        version = plistlib.load(file)["CFBundleShortVersionString"]
    is_finished = not any(word in app.lower() for word in ("beta", "_rc", "candidate"))
    choices.append((is_finished, tuple(int(part) for part in version.split(".")), app))

if not choices:
    sys.exit("No Xcode is installed on this machine.")
print(sorted(set(f"{'.'.join(map(str, v))}{'' if ok else ' (beta)'}" for ok, v, _ in choices)), file=sys.stderr)
print(max(choices)[2])
