#!/bin/bash
#
# Copyright 2026 John Go
#
# SPDX-License-Identifier: AGPL-3.0-only
#
# Billie Chat X for Mac: rebuild the native engines with Mac Catalyst slices.
#
# Element X ships MatrixSDKFFI, WysiwygComposerFFI and YbridOpus as iOS-only (or, for opus,
# empty-Catalyst) binary packages. This script reads the versions the iPhone app uses from
# Package.resolved, builds the Mac Catalyst slices from the matching source, merges them with
# the official iOS / simulator slices, and writes local Swift packages to $WORK/pkgs that the
# Mac build points at (project.yml `packages:` with `path:`).
#
# Usage:  Tools/Billie/MacCatalyst/build-mac-engines.sh [path/to/Package.resolved]
#   WORK=<dir>   where sources, caches and the packages go (default: ../mac-engine-test next to
#                the BillieChatX checkout)
#   ONLY=sdk|composer|opus   build one engine only
#
# After an Element X update: merge upstream, run this, then build the Mac app.
# Takes ~10 min for the SDK on an M-series Mac (more on the first run: clones + cargo cache).

set -euo pipefail
trap 'echo "error: stopped at line $LINENO" >&2' ERR

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "$HERE/../../.." && pwd)"
RESOLVED="${1:-$REPO/ElementX.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved}"
WORK="${WORK:-$(cd "$REPO/.." && pwd)/mac-engine-test}"
ONLY="${ONLY:-all}"
export PATH="$HOME/.cargo/bin:$PATH"
CATALYST_TARGETS=(aarch64-apple-ios-macabi x86_64-apple-ios-macabi)

mkdir -p "$WORK/pkgs" "$WORK/upstream"
log() { printf '\n== %s\n' "$*"; }
die() { echo "error: $*" >&2; exit 1; }

pin() { # pin <identity> <field>
    python3 - "$RESOLVED" "$1" "$2" <<'EOF'
import json, sys
d = json.load(open(sys.argv[1]))
for p in d["pins"]:
    if p["identity"] == sys.argv[2]:
        print(p["state"][sys.argv[3]]); break
else:
    sys.exit(f"{sys.argv[2]} not in Package.resolved")
EOF
}

# clone_at <url> <dir> <ref>: shallow-ish clone or fetch, then check out ref.
clone_at() {
    local url=$1 dir=$2 ref=$3
    if [ ! -d "$dir/.git" ]; then
        git clone -q --filter=blob:none "$url" "$dir"
    fi
    git -C "$dir" fetch -q --tags origin
    git -C "$dir" checkout -q --force "$ref"
}

# swift_package <url> <version> <dir>: the Swift package release, and the source commit it was
# built from (from its "Bump to version X (repo/branch <sha>)" commit message).
swift_package() {
    local url=$1 version=$2 dir=$3
    clone_at "$url" "$dir" "$version"
    git -C "$dir" log -1 --format=%s | grep -oE '[0-9a-f]{40}' | head -1
}

# upstream_xcframework <package dir> <name>: download the official iOS xcframework zip named in
# Package.swift, verify its checksum, unzip to $WORK/upstream/<name>-<version>.
upstream_xcframework() {
    local pkg=$1 name=$2 version url checksum zip dest
    version=$(sed -nE 's/^let version = "([^"]+)".*/\1/p' "$pkg/Package.swift")
    checksum=$(sed -nE 's/^let checksum = "([0-9a-f]+)".*/\1/p' "$pkg/Package.swift")
    url=$(sed -nE 's/^let url = "([^"]+)".*/\1/p' "$pkg/Package.swift" | sed "s/\\\\(version)/$version/")
    [ -n "$version" ] && [ -n "$checksum" ] && [ -n "$url" ] || die "can't read url/checksum in $pkg/Package.swift"
    dest="$WORK/upstream/$name-$version"
    if [ ! -d "$dest/$name.xcframework" ]; then
        zip="$WORK/upstream/$name-$version.zip"
        curl -sSfL "$url" -o "$zip"
        [ "$(shasum -a 256 "$zip" | cut -d' ' -f1)" = "$checksum" ] || die "checksum mismatch for $url"
        rm -rf "$dest"; mkdir -p "$dest"; unzip -q "$zip" -d "$dest"; rm "$zip"
    fi
    echo "$dest/$name.xcframework"
}

# local_package <src package dir> <dest> <xcframework> <name>: copy the package, point its binary
# target at the merged xcframework.
local_package() {
    local src=$1 dest=$2 xcf=$3 name=$4
    rm -rf "$dest"; mkdir -p "$dest"
    rsync -a --exclude .git "$src/" "$dest/"
    chmod -R u+w "$dest"
    cp -R "$xcf" "$dest/$name.xcframework"
    python3 - "$dest/Package.swift" "$name" <<'EOF'
import re, sys
p, name = sys.argv[1], sys.argv[2]
s = open(p).read()
s2 = re.sub(r'\.binaryTarget\(\s*name:\s*"%s",\s*url:\s*url,\s*checksum:\s*checksum\s*\)' % name,
            '.binaryTarget(name: "%s", path: "%s.xcframework")' % (name, name), s)
if s2 == s: sys.exit("binary target not found in " + p)
open(p, "w").write(s2)
EOF
}

rustup target add "${CATALYST_TARGETS[@]}" >/dev/null

# ---------------------------------------------------------------- MatrixSDKFFI
build_sdk() {
    local version sdk_commit up out
    version=$(pin matrix-rust-components-swift version)
    log "MatrixSDKFFI: matrix-rust-components-swift $version"
    sdk_commit=$(swift_package https://github.com/element-hq/matrix-rust-components-swift "$version" "$WORK/src/matrix-rust-components-swift")
    [ -n "$sdk_commit" ] || die "no matrix-rust-sdk commit in the $version commit message"
    echo "matrix-rust-sdk $sdk_commit"
    clone_at https://github.com/matrix-org/matrix-rust-sdk.git "$WORK/matrix-rust-sdk" "$sdk_commit"
    git -C "$WORK/matrix-rust-sdk" apply "$HERE/matrix-rust-sdk-catalyst.patch" \
        || die "the Catalyst xtask patch no longer applies: update matrix-rust-sdk-catalyst.patch"
    (cd "$WORK/matrix-rust-sdk" && cargo xtask swift build-framework --release \
        --target "${CATALYST_TARGETS[0]}" --target "${CATALYST_TARGETS[1]}") > "$WORK/log-sdk.txt" 2>&1 \
        || die "SDK build failed: see $WORK/log-sdk.txt"
    git -C "$WORK/matrix-rust-sdk" checkout -q -- xtask/src/swift.rs

    local gen="$WORK/matrix-rust-sdk/bindings/apple/generated/MatrixSDKFFI.xcframework/ios-arm64_x86_64-maccatalyst"
    up=$(upstream_xcframework "$WORK/src/matrix-rust-components-swift" MatrixSDKFFI)
    diff -rq "$up/ios-arm64/Headers" "$gen/Headers" >/dev/null \
        || die "Catalyst headers differ from the official iOS ones: wrong SDK commit?"
    out="$WORK/out/MatrixSDKFFI.xcframework"; rm -rf "$out"; mkdir -p "$WORK/out"
    xcodebuild -create-xcframework \
        -library "$up/ios-arm64/libmatrix_sdk_ffi.a" -headers "$up/ios-arm64/Headers" \
        -library "$up/ios-arm64-simulator/libmatrix_sdk_ffi.a" -headers "$up/ios-arm64-simulator/Headers" \
        -library "$gen/libmatrix_sdk_ffi.a" -headers "$gen/Headers" \
        -output "$out" >/dev/null
    local_package "$WORK/src/matrix-rust-components-swift" "$WORK/pkgs/matrix-rust-components-swift" "$out" MatrixSDKFFI
    echo "$version" > "$WORK/pkgs/matrix-rust-components-swift/.billie-version"
}

# ---------------------------------------------------------------- WysiwygComposerFFI
build_composer() {
    local version src_commit up out lib=libuniffi_wysiwyg_composer.a
    version=$(pin matrix-rich-text-editor-swift version)
    log "WysiwygComposerFFI: matrix-rich-text-editor-swift $version"
    src_commit=$(swift_package https://github.com/element-hq/matrix-rich-text-editor-swift "$version" "$WORK/src/matrix-rich-text-editor-swift")
    [ -n "$src_commit" ] || die "no matrix-rich-text-editor commit in the $version commit message"
    echo "matrix-rich-text-editor $src_commit"
    local src="$WORK/matrix-rich-text-editor"
    clone_at https://github.com/matrix-org/matrix-rich-text-editor.git "$src" "$src_commit"
    (cd "$src" && cargo build -p uniffi-wysiwyg-composer --release \
        --target "${CATALYST_TARGETS[0]}" --target "${CATALYST_TARGETS[1]}") > "$WORK/log-composer.txt" 2>&1 \
        || die "composer build failed: see $WORK/log-composer.txt"
    mkdir -p "$src/target/ios-maccatalyst"
    lipo -create "$src/target/${CATALYST_TARGETS[0]}/release/$lib" "$src/target/${CATALYST_TARGETS[1]}/release/$lib" \
        -output "$src/target/ios-maccatalyst/$lib"

    up=$(upstream_xcframework "$WORK/src/matrix-rich-text-editor-swift" WysiwygComposerFFI)
    # The headers come from the same commit, so the official ones are reused (checked once by
    # uniffi-bindgen output in the engine test, identical).
    local sim; sim=$(cd "$up" && ls -d ios-*-simulator | head -1)
    out="$WORK/out/WysiwygComposerFFI.xcframework"; rm -rf "$out"; mkdir -p "$WORK/out"
    xcodebuild -create-xcframework \
        -library "$up/ios-arm64/$lib" -headers "$up/ios-arm64/Headers" \
        -library "$up/$sim/$lib" -headers "$up/$sim/Headers" \
        -library "$src/target/ios-maccatalyst/$lib" -headers "$up/ios-arm64/Headers" \
        -output "$out" >/dev/null
    local_package "$WORK/src/matrix-rich-text-editor-swift" "$WORK/pkgs/matrix-rich-text-editor-swift" "$out" WysiwygComposerFFI
    echo "$version" > "$WORK/pkgs/matrix-rich-text-editor-swift/.billie-version"
    python3 "$HERE/patch-rich-text-font.py" "$WORK/pkgs/matrix-rich-text-editor-swift" || die "composer font patch failed"
}

# ---------------------------------------------------------------- YbridOpus
# opus-swift's Catalyst slice is an empty dylib. Rebuild it from libopus (1.3.1 = the version in
# the official iOS slice) and drop it into the official xcframework.
build_opus() {
    local version opus=1.3.1 dl="$WORK/opus-dl" sdk up dest
    version=$(pin opus-swift version)
    log "YbridOpus: opus-swift $version (libopus $opus)"
    if [ "$(cat "$WORK/pkgs/opus-swift/.billie-version" 2>/dev/null)" = "$version" ]; then
        echo "already built"; return
    fi
    clone_at https://github.com/vector-im/opus-swift "$WORK/src/opus-swift" "$version"
    mkdir -p "$dl"
    if [ ! -d "$dl/opus-$opus" ]; then
        curl -sSfL "https://downloads.xiph.org/releases/opus/opus-$opus.tar.gz" -o "$dl/opus-$opus.tar.gz"
        tar xzf "$dl/opus-$opus.tar.gz" -C "$dl"
    fi
    sdk=$(xcrun --sdk macosx --show-sdk-path)
    for a in arm64 x86_64; do
        local host; host=$([ $a = arm64 ] && echo aarch64-apple-darwin || echo x86_64-apple-darwin)
        (cd "$dl/opus-$opus" && make distclean >/dev/null 2>&1 || true
         CFLAGS="-target $a-apple-ios15.0-macabi -isysroot $sdk -O2 -fPIC -iframework $sdk/System/iOSSupport/System/Library/Frameworks" \
         LDFLAGS="-target $a-apple-ios15.0-macabi -isysroot $sdk" \
         ./configure --host=$host --disable-shared --enable-static --disable-doc --disable-extra-programs \
             --prefix="$dl/inst-$a" > "$dl/configure-$a.log" 2>&1 && make -j10 > "$dl/make-$a.log" 2>&1 && make install >/dev/null 2>&1) \
            || die "libopus build failed for $a: see $dl"
        clang -target $a-apple-ios15.0-macabi -isysroot "$sdk" -dynamiclib -Wl,-all_load "$dl/inst-$a/lib/libopus.a" \
            -install_name @rpath/YbridOpus.framework/Versions/A/YbridOpus -o "$dl/YbridOpus-$a"
    done
    lipo -create "$dl/YbridOpus-arm64" "$dl/YbridOpus-x86_64" -output "$dl/YbridOpus"

    # opus-swift writes the url inline in .binaryTarget (no `let url`), so no upstream_xcframework.
    local url checksum
    (
        url=$(grep -oE 'https://[^"]+YbridOpus\.xcframework\.zip' "$WORK/src/opus-swift/Package.swift")
        checksum=$(grep -oE 'checksum: "[0-9a-f]+"' "$WORK/src/opus-swift/Package.swift" | grep -oE '[0-9a-f]{64}')
        up="$WORK/upstream/YbridOpus-$version"
        if [ ! -d "$up/YbridOpus.xcframework" ]; then
            curl -sSfL "$url" -o "$up.zip"
            [ "$(shasum -a 256 "$up.zip" | cut -d' ' -f1)" = "$checksum" ] || die "checksum mismatch for $url"
            rm -rf "$up"; mkdir -p "$up"; unzip -q "$up.zip" -d "$up"; rm "$up.zip"
        fi
    )
    up="$WORK/upstream/YbridOpus-$version/YbridOpus.xcframework"
    dest="$WORK/pkgs/opus-swift"
    rm -rf "$dest"; mkdir -p "$dest"
    rsync -a --exclude .git "$WORK/src/opus-swift/" "$dest/"; chmod -R u+w "$dest"
    cp -R "$up" "$dest/YbridOpus.xcframework"; chmod -R u+w "$dest/YbridOpus.xcframework"
    local fw="$dest/YbridOpus.xcframework/ios-arm64_x86_64-maccatalyst/YbridOpus.framework/Versions/A"
    cp "$dl/YbridOpus" "$fw/YbridOpus"; rm -rf "$fw/_CodeSignature"
    python3 - "$dest/Package.swift" <<'EOF'
import re, sys
p = sys.argv[1]; s = open(p).read()
s2 = re.sub(r'name:\s*"YbridOpus",\s*url:\s*"[^"]+",\s*checksum:\s*"[0-9a-f]+"', 'name: "YbridOpus",\n            path: "YbridOpus.xcframework"', s)
if s2 == s: sys.exit("YbridOpus binary target not found")
open(p, "w").write(s2)
EOF
    echo "$version" > "$dest/.billie-version"
}

case "$ONLY" in
    all) build_sdk; build_composer; build_opus ;;
    sdk) build_sdk ;;
    composer) build_composer ;;
    opus) build_opus ;;
    *) die "ONLY must be sdk, composer or opus" ;;
esac
log "Done. Local packages in $WORK/pkgs"
