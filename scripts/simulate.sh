#!/usr/bin/env bash
# Runs the built app in an iPhone simulator: opens the UI, plays test/clip.mkv, leaves the app and comes back.
# Screenshots and the log go to build/simulator.
set -uo pipefail
cd "$(dirname "$0")/.."
app="$1"; id=io.betterstremio.ios; out=build/simulator; mkdir -p "$out"
device="$(xcrun simctl list devices available -j | python3 -c 'import json,sys; d=json.load(sys.stdin)["devices"]; print([x["udid"] for k in sorted(d) if "iOS" in k for x in d[k] if x["name"].startswith("iPhone") and "SE" not in x["name"]][-1])')"
xcrun simctl boot "$device"; xcrun simctl bootstatus "$device" -b >/dev/null
node test/serve.js & server=$!
trap 'kill $server' EXIT
shot() { xcrun simctl io "$device" screenshot "$out/$1.png" >/dev/null 2>&1; }
xcrun simctl install "$device" "$app"
SIMCTL_CHILD_LUMIERE_TEST="$(cat test/steps.js)" xcrun simctl launch "$device" $id
log="$(xcrun simctl get_app_container "$device" $id data)/Library/Application Support/lumiere.log"
waitfor() { for _ in $(seq "$2"); do grep -q "$1" "$log" 2>/dev/null && return 0; sleep 1; done; echo "MISSING: $1"; failed=1; }
failed=0
waitfor "Web UI loaded" 60
waitfor "step home" 40; sleep 2; shot 1-home
waitfor "server.js loaded" 60
waitfor "step settings" 40; sleep 2; shot 2-settings
waitfor "Playback started" 60; sleep 3; shot 3-player
waitfor "step styled" 30; sleep 2; shot 4-styled-subtitles
waitfor "step result" 40
waitfor "step after-player" 40; sleep 2; shot 5-back
code() { curl -s -m 5 -o /dev/null -w '%{http_code}' "$1"; }
echo "servers before: $(code http://127.0.0.1:11480/) $(code http://127.0.0.1:11470/settings)"
xcrun simctl launch "$device" com.apple.Preferences >/dev/null; sleep 20
xcrun simctl launch "$device" $id >/dev/null; sleep 6; shot 6-returned
after="$(code http://127.0.0.1:11480/) $(code http://127.0.0.1:11470/settings)"
echo "servers after: $after"; [ "$after" = "200 200" ] || failed=1
xcrun simctl spawn "$device" launchctl list | grep -q "$id" || { echo "MISSING: running app"; failed=1; }
cp "$log" "$out/lumiere.log"; cp ~/Library/Logs/DiagnosticReports/Lumiere* "$out/" 2>/dev/null
grep "step" "$out/lumiere.log"
exit $failed
