#!/bin/bash
# Build a universal app and a system-wide installer. Does not install locally.
set -euo pipefail
cd "$(dirname "$0")"

BUILD="$PWD/build/installer"
APP_NAME=KeeneticPolicySwitcherMac
mkdir -p "$BUILD"
STAGING=$(mktemp -d "$BUILD/staging.XXXXXX")
trap 'rm -rf "$STAGING"' EXIT

# Preserve the project's signing identity for local sharing. For distribution,
# supply Developer ID Application and Developer ID Installer identities.
SIGNING=()
if [[ -n "${APP_SIGN_IDENTITY:-}" ]]; then
  SIGNING+=(CODE_SIGN_STYLE=Manual "CODE_SIGN_IDENTITY=$APP_SIGN_IDENTITY")
fi
xcodebuild -project "$APP_NAME.xcodeproj" -scheme "$APP_NAME" \
  -configuration Release -destination 'generic/platform=macOS' \
  -derivedDataPath "$BUILD/DerivedData" \
  'ARCHS=arm64 x86_64' ONLY_ACTIVE_ARCH=NO ${SIGNING[@]+"${SIGNING[@]}"} build

APP="$BUILD/DerivedData/Build/Products/Release/$APP_NAME.app"
codesign --verify --deep --strict "$APP"
lipo "$APP/Contents/MacOS/$APP_NAME" -verify_arch arm64 x86_64
VERSION=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist")
mkdir -p "$STAGING/root/Applications" "$STAGING/root/Library/LaunchAgents"
ditto "$APP" "$STAGING/root/Applications/$APP_NAME.app"
install -m 644 packaging/com.keeneticpolicyswitcher.macos.login.plist \
  "$STAGING/root/Library/LaunchAgents/com.keeneticpolicyswitcher.macos.login.plist"

# Never relocate the app to a different existing copy: the login item uses
# the fixed /Applications path. An upgrade replaces the installed bundle.
pkgbuild --analyze --root "$STAGING/root" "$STAGING/components.plist"
/usr/libexec/PlistBuddy -c 'Set :0:BundleIsRelocatable false' "$STAGING/components.plist"
PKG_SIGNING=()
if [[ -n "${INSTALLER_SIGN_IDENTITY:-}" ]]; then
  PKG_SIGNING+=(--sign "$INSTALLER_SIGN_IDENTITY")
fi
PKG="$BUILD/PolicySwitcher-$VERSION.pkg"
pkgbuild --root "$STAGING/root" --component-plist "$STAGING/components.plist" \
  --identifier com.keeneticpolicyswitcher.macos.installer --version "$VERSION" \
  --install-location / --ownership recommended ${PKG_SIGNING[@]+"${PKG_SIGNING[@]}"} "$STAGING/component.pkg"
productbuild --distribution packaging/Distribution.xml --resources packaging/resources \
  --package-path "$STAGING" "$STAGING/product.pkg"
if [[ ${#PKG_SIGNING[@]} -gt 0 ]]; then
  productsign --sign "$INSTALLER_SIGN_IDENTITY" "$STAGING/product.pkg" "$PKG"
else
  cp "$STAGING/product.pkg" "$PKG"
fi

if [[ -n "${NOTARY_PROFILE:-}" ]]; then
  xcrun notarytool submit "$PKG" --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple "$PKG"
  spctl --assess --type install --verbose "$PKG"
else
  echo 'Not notarized: macOS may require approval in Privacy & Security.'
fi
echo "Installer: $PKG"
