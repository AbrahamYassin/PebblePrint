#!/bin/zsh
# Crée dans dist/ : l'application, le pilote, l'installeur commun et PebblePrint.dmg.
set -euo pipefail
cd "${0:A:h}/.."
VERSION="$(<VERSION)"; BUILD=5; COPYRIGHT="Copyright © 2026 Yassin BRAHIM"
bundle() { # chemin, exécutable, identifiant, nom, catégorie
  rm -rf "$1"; mkdir -p "$1/Contents/MacOS" "$1/Contents/Resources"
  cp ".build/release/$2" "$1/Contents/MacOS/$2"
  cp Resources/* "$1/Contents/Resources/"
  local P="$1/Contents/Info.plist"; plutil -create xml1 "$P"
  local k v
  for k v in CFBundleIdentifier "$3" CFBundleName "$4" CFBundleExecutable "$2" CFBundleIconFile AppIcon \
    CFBundlePackageType APPL CFBundleShortVersionString "$VERSION" CFBundleVersion $BUILD \
    NSHumanReadableCopyright "$COPYRIGHT" CFBundleDevelopmentRegion fr LSMinimumSystemVersion 14.0 \
    LSApplicationCategoryType "$5" NSPrincipalClass NSApplication; do plutil -insert "$k" -string "$v" "$P"; done
  plutil -insert NSHighResolutionCapable -bool true "$P"
  plutil -insert CFBundleLocalizations -json '["fr"]' "$P"
}
scripts/build-driver-pkg.sh
scripts/swiftw.sh --product NFCCardStudio
scripts/swiftw.sh --product PebbleInstaller
APP=dist/PebblePrint.app; INST="dist/Installer PebblePrint.app"
bundle "$APP" NFCCardStudio local.nfccardstudio PebblePrint public.app-category.graphics-design
codesign --force --sign - "$APP"; codesign --verify --strict "$APP"
bundle "$INST" PebbleInstaller local.pebbleprint.installer "Installer PebblePrint" public.app-category.utilities
plutil -insert PebbleDriverVersion -string "$(<driver/VERSION)" "$INST/Contents/Info.plist"
cp dist/PebbleDriver.pkg "$INST/Contents/Resources/"; ditto "$APP" "$INST/Contents/Resources/PebblePrint.app"
codesign --force --sign - "$INST"; codesign --verify --strict --deep "$INST"
rm -rf dist/stage; mkdir dist/stage; ditto "$INST" "dist/stage/Installer PebblePrint.app"
cp driver/evolis-pebble-calibration-card.pdf "dist/stage/Carte de calibration.pdf"; cp LICENSE dist/stage/LICENSE.txt
hdiutil create -quiet -ov -volname "PebblePrint $VERSION" -srcfolder dist/stage -format UDZO dist/PebblePrint.dmg
rm -rf dist/stage; (cd dist && shasum -a 256 PebblePrint.dmg > PebblePrint.dmg.sha256)
echo "Créé : dist/PebblePrint.dmg ($VERSION)"
