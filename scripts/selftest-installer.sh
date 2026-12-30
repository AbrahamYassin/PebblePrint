#!/bin/zsh
# Test de l'installeur : pilote simulé, dossier Applications temporaire. À lancer après build-app.sh.
# Usage : selftest-installer.sh <dossier de sortie>
cd "${0:A:h}/.."; O="${1:A}"; mkdir -p "$O"
scripts/swiftw.sh --product PebbleInstaller -Xswiftc -DSELFTEST 2>&1 | grep -E 'error:|complete'
A="$O/InstallerTest.app"; rm -rf "$A" "$O/Applications"; ditto "dist/Installer PebblePrint.app" "$A"
cp .build/release/PebbleInstaller "$A/Contents/MacOS/"; plutil -replace CFBundleIdentifier -string local.pebbleprint.installer.selftest "$A/Contents/Info.plist"
codesign --force --sign - "$A" 2>/dev/null; : > "$O/installer.txt"
open -n -W --env SELFTEST_DIR="$O" --stdout "$O/installer.txt" "$A" & P=$!
for i in {1..30}; do sleep 1; kill -0 $P 2>/dev/null || break; done
kill -0 $P 2>/dev/null && { echo "ÉCHEC : arrêté après 30 s"; pkill -f "$A/Contents/MacOS/PebbleInstaller"; }
cat "$O/installer.txt"
