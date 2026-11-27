#!/bin/sh
# Compiles an AppIcon.xcassets (ports/ios/make_icon.py writes it) into the app: Assets.car and the
# AppIcon PNGs that Info.plist's CFBundleIcons names. Xcode sets PLATFORM_NAME while it builds.
#   compile_icon.sh <xcassets> <app bundle>
set -e
platform="${PLATFORM_NAME:-iphoneos}"
plist="$(mktemp -t appicon).plist"
xcrun actool --compile "$2" --platform "$platform" --minimum-deployment-target 17.0 --app-icon AppIcon \
  --target-device iphone --target-device ipad --output-partial-info-plist "$plist" --errors --warnings "$1" > /dev/null
rm -f "$plist"
