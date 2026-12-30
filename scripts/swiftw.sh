#!/bin/zsh
# Lance « swift build » en complétant, si besoin, les en-têtes absents du SDK installé.
# Ne modifie pas le SDK. Sans effet si les Command Line Tools sont complets.
set -euo pipefail
cd "${0:A:h}/.."
SDK="$(xcrun --show-sdk-path)"; F="$SDK/System/Library/Frameworks"; R="${SDK:A}/System/Library/Frameworks"
mkdir -p .build; Y="$PWD/.build/sdk-fix.yaml"; roots=()
add() { # chemin réel, chemin par lien, remplaçant
  [[ -e "$F/$1/$3" ]] && return 0
  for d in "$F/$1" "$F/$2" "$R/$1" "$R/$2"; do
    roots+=("{\"type\":\"directory\",\"name\":\"$d\",\"contents\":[{\"type\":\"file\",\"name\":\"$3\",\"external-contents\":\"$PWD/scripts/sdk-fix/$4\"}]}")
  done
}
add UniformTypeIdentifiers.framework/Versions/A/Headers UniformTypeIdentifiers.framework/Headers UTCoreTypes.h UTI.h
add CoreServices.framework/Versions/A/Frameworks/LaunchServices.framework/Versions/A/Headers CoreServices.framework/Frameworks/LaunchServices.framework/Headers UTCoreTypes.h LS.h
add ApplicationServices.framework/Versions/A/Frameworks/PrintCore.framework/Versions/A/Headers ApplicationServices.framework/Frameworks/PrintCore.framework/Headers PMCore.h PM.h
flags=(-c release -j 1)
if (( ${#roots} )); then
  new="{\"version\":0,\"case-sensitive\":\"false\",\"use-external-names\":false,\"roots\":[${(j:,:)roots}]}"
  [[ -f "$Y" && "$(<"$Y")" == "$new" ]] || print -r -- "$new" > "$Y"
  flags+=(-Xswiftc -vfsoverlay -Xswiftc "$Y" -Xswiftc -Xcc -Xswiftc -ivfsoverlay -Xswiftc -Xcc -Xswiftc "$Y")
fi
exec swift build "${flags[@]}" "$@"
