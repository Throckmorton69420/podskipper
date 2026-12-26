#!/bin/zsh
# The second reader's row on the iPhone simulator: on → removed → offered, at both text sizes. The real reader is copied into the app's storage first (its files are deleted by the test).
cd /Users/shashankpandya/Developer/podskipper || exit 1
R="/Volumes/Samsung PSSD T9 Media/PodSkipper/p91/readers"; I=4244A908-1D13-466F-98A0-ECD414C93650
put() { D=$(xcrun simctl get_app_container $I "$B" data)/Library/Application\ Support/Readers; [ -f "$D/ReaderT400.ready" ] || { echo "== no larger reader in $D"; exit 1; }
  cp -R "$R/ReaderT400B.mlmodelc" "$R/ReaderT400B.bin" "$D/"; printf CPU > "$D/ReaderT400B.ready"; }
B=$(plutil -extract CFBundleIdentifier raw build/DerivedData/Build/Products/Debug-iphonesimulator/PodSkipper.app/Info.plist); echo "app $B"
put; build/p93/ui.sh p95b testSecondReaderRow -; put; NOBUILD=1 build/p93/ui.sh p95c testAccessibleSecondReaderRow -
D=$(xcrun simctl get_app_container $I "$B" data)/Library/Application\ Support/Readers; ls "$D"; echo "== ui-second complete"
