#!/bin/sh
# Builds FreePhoneWisprFlow and installs it on your iPhone. Run it again to renew.
set -e
cd "$(dirname "$0")"
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
build="${TMPDIR:-/tmp}/freephonewisprflow-build"
mkdir -p "$build"

# First run: work out which Apple team to sign with, and make bundle IDs from it.
if [ ! -f Local.xcconfig ]; then
  if [ -z "$TEAM" ]; then
    defaults export com.apple.dt.Xcode "$build/xcode.plist"
    TEAM=$(/usr/bin/python3 -I -c '
import plistlib, sys
prefs = plistlib.load(open(sys.argv[1], "rb"))
teams = {t["teamID"]: t for a in prefs.get("IDEProvisioningTeamByIdentifier", {}).values() for t in a}
if len(teams) > 1:
    for t in teams.values():
        print(t["teamID"], t.get("teamName", ""), file=sys.stderr)
    sys.exit("You have more than one team. Pick one: TEAM=ABCDE12345 ./install.sh")
print("".join(teams))
' "$build/xcode.plist")
    rm -f "$build/xcode.plist"
  fi
  if [ -z "$TEAM" ]; then
    echo "Sign in to Xcode first: Xcode > Settings > Accounts." >&2
    exit 1
  fi
  {
    echo "DEVELOPMENT_TEAM = $TEAM"
    echo "BUNDLE_ID_PREFIX = app.freephonewisprflow.$(echo "$TEAM" | tr '[:upper:]' '[:lower:]')"
  } > Local.xcconfig
fi
id=$(sed -n 's/^BUNDLE_ID_PREFIX = //p' Local.xcconfig)

xcrun devicectl list devices --json-output "$build/devices.json" >/dev/null
phone=$(/usr/bin/python3 -I -c '
import json, sys
for d in json.load(open(sys.argv[1]))["result"]["devices"]:
    link = d["connectionProperties"]
    if d["hardwareProperties"].get("deviceType") == "iPhone" and link.get("pairingState") == "paired" and link.get("tunnelState") != "unavailable":
        print(d["identifier"]); break
' "$build/devices.json")
if [ -z "$phone" ]; then
  echo "No iPhone found. Plug it in, unlock it and tap Trust, then try again." >&2
  exit 1
fi

# Drop this app's old signing profiles so Apple issues new ones with a full 7 days.
for f in "$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"/*.mobileprovision; do
  [ -f "$f" ] || continue
  security cms -D -i "$f" > "$build/profile.plist" 2>/dev/null || continue
  case "$(plutil -extract Entitlements.application-identifier raw "$build/profile.plist" 2>/dev/null)" in
    *."$id" | *."$id".keyboard) rm "$f" ;;
  esac
done

echo "Building. The first time takes a few minutes."
# -target instead of -scheme, so Xcode doesn't ask for its iOS platform download.
if ! xcodebuild -project FreePhoneWisprFlow.xcodeproj -target FreePhoneWisprFlow -configuration Release -sdk iphoneos \
  -clonedSourcePackagesDirPath "$build/packages" SYMROOT="$build/products" OBJROOT="$build/objects" \
  -allowProvisioningUpdates build > "$build/log.txt" 2>&1; then
  grep "error:" "$build/log.txt" | sort -u >&2
  echo "Build failed. Full log: $build/log.txt" >&2
  exit 1
fi

echo "Installing."
app="$build/products/Release-iphoneos/FreePhoneWisprFlow.app"
xcrun devicectl device install app --device "$phone" "$app" > "$build/install.txt" 2>&1 || {
  cat "$build/install.txt" >&2
  exit 1
}
security cms -D -i "$app/embedded.mobileprovision" > "$build/profile.plist" 2>/dev/null
echo "Done. Works until $(plutil -extract ExpirationDate raw "$build/profile.plist")."
