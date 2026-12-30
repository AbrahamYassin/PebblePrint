#!/bin/zsh
# Test d'interface avec données isolées. Usage : selftest.sh <dossier de sortie> [captures]
O="${1:A}"; cd "${0:A:h}/.."; rm -rf "$O/home"; mkdir -p "$O/home"
scripts/swiftw.sh --product NFCCardStudio -Xswiftc -DSELFTEST 2>&1 | grep -E 'error:|complete'
A="$O/SelfTest.app"; rm -rf "$A"; mkdir -p "$A/Contents/MacOS"; cp .build/release/NFCCardStudio "$A/Contents/MacOS/SelfTest"
mkdir -p "$A/Contents/Resources"; cp Resources/* "$A/Contents/Resources/"
plutil -create xml1 "$A/Contents/Info.plist"
for k v in CFBundleIdentifier local.nfccardstudio.selftest CFBundleExecutable SelfTest CFBundlePackageType APPL CFBundleIconFile AppIcon CFBundleShortVersionString "$(<VERSION)" CFBundleDevelopmentRegion fr; do plutil -insert $k -string $v "$A/Contents/Info.plist"; done
codesign --force --sign - "$A" 2>/dev/null
extra=(); [[ "${2:-}" == captures ]] && extra=(--env SELFTEST_CAPTURES=1)
rm -f "$O/log.txt"; touch "$O/log.txt"
open -n -W --env CFFIXED_USER_HOME="$O/home" --env SELFTEST_DIR="$O" "${extra[@]}" --stdout "$O/log.txt" "$A" & P=$!
for i in {1..35}; do sleep 1; kill -0 $P 2>/dev/null || break; done
kill -0 $P 2>/dev/null && { echo "ÉCHEC : arrêté après 35 s"; pkill -f "$A/Contents/MacOS/SelfTest"; }
cat "$O/log.txt"; defaults delete local.nfccardstudio.selftest 2>/dev/null; true
