#!/bin/bash
# Roda isso na raiz do projeto GameBridge, no seu Mac.
# Builda, empacota num .app, zipa e mostra o sha256 pra colar no cask.

set -e

VERSION="1.0.1"
APP_NAME="GameBridge"

echo "==> Buildando..."
swift build -c release

echo "==> Montando o .app..."
rm -rf "${APP_NAME}.app"
mkdir -p "${APP_NAME}.app/Contents/MacOS"
mkdir -p "${APP_NAME}.app/Contents/Resources"

cp ".build/release/${APP_NAME}" "${APP_NAME}.app/Contents/MacOS/${APP_NAME}"

cat > "${APP_NAME}.app/Contents/Info.plist" << EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key>
    <string>${APP_NAME}</string>
    <key>CFBundleIdentifier</key>
    <string>com.ahlansantos.gamebridge</string>
    <key>CFBundleName</key>
    <string>${APP_NAME}</string>
    <key>CFBundleVersion</key>
    <string>${VERSION}</string>
    <key>CFBundleShortVersionString</key>
    <string>${VERSION}</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
EOF

if [ -d "Sources/${APP_NAME}/Resources" ]; then
    cp -R "Sources/${APP_NAME}/Resources/" "${APP_NAME}.app/Contents/Resources/"
fi

echo "==> Zipando..."
ZIP_NAME="${APP_NAME}-${VERSION}.zip"
rm -f "${ZIP_NAME}"
zip -r "${ZIP_NAME}" "${APP_NAME}.app" > /dev/null

echo "==> Pronto!"
echo ""
echo "Arquivo: ${ZIP_NAME}"
echo "Suba ele em: github.com/ahlansantos/GameBridge/releases/new (tag v${VERSION})"
echo ""
echo "sha256:"
shasum -a 256 "${ZIP_NAME}"