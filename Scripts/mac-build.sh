#!/bin/bash
# Pass 89: PodSkipper for the Mac — Mac Catalyst with the Mac idiom ("Optimize for Mac"), as Apple Podcasts for Mac is
# (ApplePodcastsReference/macos27.3/DISTILLED). Its generated project is separate from the simulator/test project and the
# device project. Signed to run locally (ad-hoc), never distributed.
#
#   ./Scripts/mac-build.sh            build build/mac-project → <derived data>/Build/Products/Debug-maccatalyst/PodSkipper.app
#   ./Scripts/mac-build.sh --run      build, then open it
#   ./Scripts/mac-build.sh --project  only generate the project
#
# Left out of the Mac build, as in the simulator's: the llama.cpp CPU reader (its xcframework has no Mac Catalyst slice)
# and the Lock Screen card extension (a phone Live Activity).
set -euo pipefail
cd "$(dirname "$0")/.."
SSD="/Volumes/Samsung PSSD T9 Media"
if [ -d "$SSD/PodSkipper" ]; then DD="$SSD/PodSkipper/MacDerivedData"; else DD="build/MacDerivedData"; fi
./Scripts/prepare-build.sh --local >/dev/null
mkdir -p build/mac-project
xcodegen dump --spec project.yml --type json --file build/mac-project.json
python3 - <<'PY'
import json
from pathlib import Path
root = Path.cwd()
p = root / 'build/mac-project.json'
spec = json.loads(p.read_text())
spec['targets'].pop('PodSkipperNowPlaying', None)
spec.get('packages', {}).pop('LlamaCPU', None)
for name, target in spec['targets'].items():
    if target.get('info', {}).get('path'):
        target['info']['path'] = str((root / target['info']['path']).resolve())
    target['dependencies'] = [d for d in target.get('dependencies', [])
                              if d.get('package') != 'LlamaCPU' and d.get('target') != 'PodSkipperNowPlaying']
    s = target.setdefault('settings', {}).setdefault('base', {})
    s['SUPPORTS_MACCATALYST'] = 'YES'
    s['IPHONEOS_DEPLOYMENT_TARGET'] = '27.3'          # Mac Catalyst 27.3: Apple Podcasts for Mac's floor; ActivityKit is 27.3+ there
    s['SUPPORTS_MAC_DESIGNED_FOR_IPHONE_IPAD'] = 'NO'
    s['DERIVE_MACCATALYST_PRODUCT_BUNDLE_IDENTIFIER'] = 'NO'
    s['TARGETED_DEVICE_FAMILY'] = '1,2,6'          # 6: the Mac idiom, not a scaled iPad
    if name == 'PodSkipper':
        # The phone's entitlements (CarPlay, iCloud, app group, continued processing) need a provisioning profile.
        # The Mac's own: App Sandbox, network, chosen files — its data stays in its container (no profile needed).
        s['CODE_SIGN_ENTITLEMENTS'] = str(root / 'Support/PodSkipper-Mac.entitlements')
        s['CODE_SIGNING_ALLOWED'] = 'YES'
        s['CODE_SIGN_IDENTITY'] = '-'
        s['CODE_SIGN_STYLE'] = 'Manual'
        s['PRODUCT_BUNDLE_IDENTIFIER'] = 'com.yourname.podskipper'
        # Pass 93: the app's pink for the Mac's own sliders and progress bars, which ignore SwiftUI's tint and were blue.
        # Only when the Mac's accent colour is Multicolour; a colour the person chose wins. Theme.accentHot's values.
        colors = root / 'build/mac-project/MacColors.xcassets'
        accent = colors / 'AccentColor.colorset'
        accent.mkdir(parents=True, exist_ok=True)
        about = {'author': 'xcode', 'version': 1}
        (colors / 'Contents.json').write_text(json.dumps({'info': about}))
        (accent / 'Contents.json').write_text(json.dumps({'info': about, 'colors': [{'idiom': 'universal', 'color': {
            'color-space': 'srgb',
            'components': {'red': '1.000', 'green': '0.190', 'blue': '0.500', 'alpha': '1.000'}}}]}))
        target['sources'] = list(target['sources']) + [{'path': 'build/mac-project/MacColors.xcassets'}]
        s['ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME'] = 'AccentColor'
        # Several windows, as Apple Podcasts for Mac (UIApplicationSupportsMultipleScenes true there, false on iOS),
        # and no CarPlay scene. Written to the Mac project's own Info.plist: Support/Info.plist is the phone's.
        info = target['info']
        info['path'] = str(root / 'build/mac-project/Info.plist')
        manifest = info['properties']['UIApplicationSceneManifest']
        manifest['UIApplicationSupportsMultipleScenes'] = True
        manifest.get('UISceneConfigurations', {}).pop('CPTemplateApplicationSceneSessionRoleApplication', None)
        if not manifest.get('UISceneConfigurations'):
            manifest.pop('UISceneConfigurations', None)
        # A backup as a document type made the Mac's File menu a document app's (Open…, Open Recent, Duplicate, Move,
        # Rename…, Export As…); Apple Podcasts for Mac has none. Backups restore from Settings › Backup & Restore.
        info['properties'].pop('CFBundleDocumentTypes', None)
        info['properties'].pop('LSSupportsOpeningDocumentsInPlace', None)
        # The Mac asks with its own name.
        if 'NSMicrophoneUsageDescription' in info['properties']:
            info['properties']['NSMicrophoneUsageDescription'] = info['properties']['NSMicrophoneUsageDescription'] \
                .replace('iOS asks', 'macOS asks')
p.write_text(json.dumps(spec, indent=2))
PY
xcodegen generate --spec build/mac-project.json --project build/mac-project --project-root . --quiet
[ "${1:-}" = "--project" ] && { echo "generated build/mac-project/PodSkipper.xcodeproj"; exit 0; }
xcodebuild IPHONEOS_DEPLOYMENT_TARGET=27.3 -project build/mac-project/PodSkipper.xcodeproj -scheme PodSkipper \
  -configuration Debug -destination 'platform=macOS,variant=Mac Catalyst' \
  -derivedDataPath "$DD" \
  -clonedSourcePackagesDirPath build/DerivedData/SourcePackages \
  build > build/mac-build.log 2>&1 || { grep -E "error:" build/mac-build.log | sort -u | head -60; tail -8 build/mac-build.log; exit 1; }
grep -E 'BUILD SUCCEEDED' build/mac-build.log | tail -2
APP="$DD/Build/Products/Debug-maccatalyst/PodSkipper.app"
echo "app: $APP"
[ "${1:-}" = "--run" ] && open "$APP"
exit 0
