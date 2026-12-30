#!/bin/zsh
# Compile et teste le pilote, puis crée dist/PebbleDriver.pkg. N'installe et n'imprime rien.
set -euo pipefail
cd "${0:A:h}/.."
V="$(<driver/VERSION)"; W="$PWD/dist/driver-work"; F=usr/libexec/cups/filter; R=Library/Printers/PPDs/Contents/Resources
rm -rf "$W"; mkdir -p "$W/root/$F" "$W/root/$R" "$W/raw" "$W/new"
make -s -C driver clean all test
cupstestppd -q -W all driver/cups/ppd/Evolis-Pebble-Monochrome.ppd
install -m 755 driver/build/rastertopebble "$W/root/$F/"
install -m 644 driver/cups/ppd/Evolis-Pebble-Monochrome.ppd "$W/root/$R/"
pkgbuild --quiet --root "$W/root" --scripts driver/packaging/scripts --identifier org.evolis-pebble.driver --version "$V" --ownership recommended --install-location / "$W/raw.pkg"
# Retire les fichiers « ._ » (métadonnées du Finder) que pkgbuild ajoute au contenu.
xar -xf "$W/raw.pkg" -C "$W/raw"
driver/build/clean-package-payload "$W/raw/Payload" "$W/new/Payload"
lsbom "$W/raw/Bom" | awk -F '\t' 'index($1, "/._") == 0' > "$W/bom.txt"; mkbom -i "$W/bom.txt" "$W/new/Bom"
N="$(gzip -dc "$W/new/Payload" | cpio -it 2>/dev/null | wc -l | tr -d ' ')"
sed -E "s/numberOfFiles=\"[0-9]+\"/numberOfFiles=\"$N\"/" "$W/raw/PackageInfo" > "$W/new/PackageInfo"
cp -X "$W/raw/Scripts" "$W/new/Scripts"
rm -f dist/PebbleDriver.pkg; (cd "$W/new" && xar --compression=none -cf ../../PebbleDriver.pkg Bom Payload Scripts PackageInfo)
rm -rf "$W"; echo "Créé : dist/PebbleDriver.pkg ($V)"
