#!/usr/bin/env bash
set -euo pipefail

PROJ="/home/oscypi/.gemini/antigravity/scratch/ipad-devcheck"
TOOLCHAIN="/home/oscypi/.gemini/antigravity/scratch/ipad-ha-app/toolchain/bin"
SDK="/home/oscypi/.gemini/antigravity/scratch/ipad-ha-app/sdks/iPhoneOS9.3.sdk"
APP="$PROJ/DevCheck.app"
DIST="$PROJ/dist"
VER="1.0.0"

mkdir -p "$APP" "$DIST"
cp "$PROJ/Info.plist" "$APP/Info.plist"

echo "=== Generating Universal iPhone & iPad Icons ==="
python3 - "$APP" <<'PY'
import sys, os, zlib, struct, math

def write_png(path, w, h, rgba):
    def chunk(tag, data):
        return struct.pack("!I", len(data)) + tag + data + struct.pack("!I", zlib.crc32(tag + data) & 0xffffffff)
    raw = b"".join(b"\x00" + rgba[y*w*4:(y+1)*w*4] for y in range(h))
    png = b"\x89PNG\r\n\x1a\n"
    png += chunk(b"IHDR", struct.pack("!IIBBBBB", w, h, 8, 6, 0, 0, 0))
    png += chunk(b"IDAT", zlib.compress(raw, 9))
    png += chunk(b"IEND", b"")
    with open(path, "wb") as f:
        f.write(png)

def make_icon(size, out_path):
    buf = bytearray(size * size * 4)
    cx = cy = size / 2.0
    for y in range(size):
        for x in range(size):
            t = y / float(size)
            r, g, b = int(14 + 14 * t), int(20 + 18 * t), int(30 + 24 * t)
            dx, dy = abs(x - cx) / size, abs(y - cy) / size
            if dx < 0.28 and dy < 0.28:
                if dx > 0.23 or dy > 0.23:
                    r, g, b = 56, 189, 248
                else:
                    r, g, b = 22, 32, 46
                    nx, ny = (x - cx) / (size * 0.20), (y - cy) / (size * 0.20)
                    wave = 0.0
                    if -0.9 <= nx <= 0.9:
                        if abs(nx) < 0.18:
                            wave = -0.65 * math.cos(nx / 0.18 * math.pi / 2)
                        elif 0.18 <= nx < 0.35:
                            wave = 0.45 * math.sin((nx - 0.18) / 0.17 * math.pi)
                    if abs(ny - wave) < 0.11:
                        r, g, b = 52, 211, 153
            elif (0.28 <= dx < 0.38 and dy < 0.20 and int((y / size) * 24) % 2 == 0) or \
                 (0.28 <= dy < 0.38 and dx < 0.20 and int((x / size) * 24) % 2 == 0):
                r, g, b = 56, 189, 248
            idx = (y * size + x) * 4
            buf[idx:idx+4] = bytes((r, g, b, 255))
    write_png(out_path, size, size, bytes(buf))

out_dir = sys.argv[1]
for sz in (76, 120, 152, 180):
    make_icon(sz, os.path.join(out_dir, f"Icon-{sz}.png"))
PY

export PATH="$TOOLCHAIN:$PATH"
COMMON_FLAGS=(
    -isysroot "$SDK"
    -miphoneos-version-min=8.0
    -fobjc-arc
    -fno-threadsafe-statics
    -D_FORTIFY_SOURCE=2
    -O2
    -Wall -Wno-deprecated-declarations
    -lSystem -lresolv
    -framework UIKit -framework Foundation -framework CoreGraphics
    -framework QuartzCore -framework OpenGLES -framework CoreMotion
    -framework AVFoundation -framework CoreMedia -framework AudioToolbox
    -framework SystemConfiguration
)
SRCS=("$PROJ/main.m" "$PROJ/DCLoc.m" "$PROJ/SysProbe.m" "$PROJ/ChartsAndViews.m" "$PROJ/MainViewController.m")

echo "=== Compiling DevCheckBin (armv7 + arm64 Universal) ==="
"$TOOLCHAIN/clang" -target armv7-apple-ios8.0 -mno-thumb "${COMMON_FLAGS[@]}" "${SRCS[@]}" -o /tmp/DevCheckBin_armv7
"$TOOLCHAIN/clang" -target arm64-apple-ios9.0 -fno-exceptions -fno-objc-exceptions "${COMMON_FLAGS[@]}" -miphoneos-version-min=9.0 "${SRCS[@]}" -o /tmp/DevCheckBin_arm64
"$TOOLCHAIN/lipo" -create /tmp/DevCheckBin_armv7 /tmp/DevCheckBin_arm64 -output "$APP/DevCheckBin"

echo "=== Compiling Universal setuid-root launcher DevCheck (armv7 + arm64) ==="
"$TOOLCHAIN/clang" -target armv7-apple-ios8.0 -mno-thumb -isysroot "$SDK" -miphoneos-version-min=8.0 -O2 -lSystem "$PROJ/launcher.c" -o /tmp/DevCheck_armv7
"$TOOLCHAIN/clang" -target arm64-apple-ios8.0 -isysroot "$SDK" -miphoneos-version-min=8.0 -O2 -lSystem "$PROJ/launcher.c" -o /tmp/DevCheck_arm64
"$TOOLCHAIN/lipo" -create /tmp/DevCheck_armv7 /tmp/DevCheck_arm64 -output "$APP/DevCheck"
rm -f /tmp/DevCheckBin_armv7 /tmp/DevCheckBin_arm64 /tmp/DevCheck_armv7 /tmp/DevCheck_arm64

echo "=== Signing universal binaries with ldid ==="
"$TOOLCHAIN/ldid" -S "$APP/DevCheckBin"
"$TOOLCHAIN/ldid" -S "$APP/DevCheck"
"$TOOLCHAIN/lipo" -info "$APP/DevCheckBin" "$APP/DevCheck"

echo "=== Packaging Universal .ipa (TrollStore / Sideloadly / AppSync) ==="
IPA_TMP="/tmp/dc_ipa_stage"
rm -rf "$IPA_TMP" "$DIST/DevCheck_${VER}_universal.ipa"
mkdir -p "$IPA_TMP/Payload"
cp -R "$APP" "$IPA_TMP/Payload/DevCheck.app"
(cd "$IPA_TMP" && zip -qry "$DIST/DevCheck_${VER}_universal.ipa" Payload)
rm -rf "$IPA_TMP"

echo "=== Packaging Cydia/Sileo .deb (Rootful iphoneos-arm) ==="
DEB_TMP="/tmp/dc_deb_stage"
rm -rf "$DEB_TMP" "$DIST/pl.devcheck.ipad_${VER}_iphoneos-arm.deb"
mkdir -p "$DEB_TMP/DEBIAN" "$DEB_TMP/Applications"
cp -R "$APP" "$DEB_TMP/Applications/DevCheck.app"
chmod 755 "$DEB_TMP/Applications/DevCheck.app" "$DEB_TMP/Applications/DevCheck.app/DevCheckBin"
chmod 4755 "$DEB_TMP/Applications/DevCheck.app/DevCheck"
cat > "$DEB_TMP/DEBIAN/control" <<EOF
Package: pl.devcheck.ipad
Name: DevCheck for iOS
Version: ${VER}
Architecture: iphoneos-arm
Description: Complete hardware, system, battery, network, process, sensor, benchmark & jailbreak diagnostics (like DevCheck on Android). Universal armv7 + arm64 for iOS 8–16+.
Maintainer: DevCheck iOS
Author: DevCheck iOS
Section: Utilities
EOF
cat > "$DEB_TMP/DEBIAN/postinst" <<'EOF'
#!/bin/sh
chown -R root:wheel /Applications/DevCheck.app
chmod 755 /Applications/DevCheck.app /Applications/DevCheck.app/DevCheckBin
chmod 4755 /Applications/DevCheck.app/DevCheck
su mobile -c uicache 2>/dev/null || uicache -p /Applications/DevCheck.app 2>/dev/null || true
exit 0
EOF
chmod 755 "$DEB_TMP/DEBIAN/postinst"

echo "2.0" > "$DEB_TMP/debian-binary"
(cd "$DEB_TMP/DEBIAN" && tar -czf "$DEB_TMP/control.tar.gz" .)
(cd "$DEB_TMP" && tar -czf "$DEB_TMP/data.tar.gz" Applications)
(cd "$DEB_TMP" && ar r "$DIST/pl.devcheck.ipad_${VER}_iphoneos-arm.deb" debian-binary control.tar.gz data.tar.gz) 2>/dev/null
rm -rf "$DEB_TMP"

ls -lh "$DIST"
echo "=== Universal Release Build Complete ==="
