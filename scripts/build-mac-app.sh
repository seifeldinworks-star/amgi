#!/bin/bash
# Builds Ranvier for the Mac: Anki itself, from the version the phone uses, with
# the phone's engine changes and the package in mac-app/ranvier. A new version of
# Anki needs no work here unless a patch no longer applies, which stops the build.
#
#   scripts/build-mac-app.sh            the app, into $BUILD_DIR/Ranvier.app
#   scripts/build-mac-app.sh test       build what the tests need, and run them
#   scripts/build-mac-app.sh sources    only prepare the sources
#
# ANKI_REF tries another version of Anki, such as a tag of a beta.
# Needs rustup, ninja and uv. Takes about 15 GB in BUILD_DIR.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
BUILD_DIR="${BUILD_DIR:-$ROOT_DIR/build/mac-app}"
ANKI="$BUILD_DIR/anki"
WHAT="${1:-app}"

UPSTREAM="https://github.com/ankitects/anki"
PINNED="$(git -C "$ROOT_DIR" ls-tree HEAD anki-upstream | awk '{print $3}')"
REF="${ANKI_REF:-$PINNED}"

echo "==> Sources of Anki $REF"
mkdir -p "$BUILD_DIR"
[ -d "$ANKI/.git" ] || git clone --quiet --filter=blob:none --no-checkout "$UPSTREAM" "$ANKI"
git -C "$ANKI" fetch --quiet --depth 1 origin "$REF"
# This folder is only ever a copy: everything of ours is in the repository.
git -C "$ANKI" -c advice.detachedHead=false checkout --quiet --force FETCH_HEAD

for patch in \
    "$ROOT_DIR"/scripts/patches/anki-{other-intervals,listed-order,optimize-suspended}.patch \
    "$ROOT_DIR"/mac-app/patches/*.patch; do
    git -C "$ANKI" apply "$patch" || { echo "ERROR: Anki changed where $(basename "$patch") applies."; exit 1; }
done

# Copied instead of linked, so that Anki's build notices when a file changes.
ENGINE="$ANKI/pylib/rsbridge/ranvier"
mkdir -p "$ENGINE/anki-bridge-rs" "$ENGINE/mac-app" "$ENGINE/mac-addon/amgi_sync"
rsync -a --delete "$ROOT_DIR/anki-bridge-rs/src" "$ENGINE/anki-bridge-rs/"
rsync -a --delete --exclude target --exclude Cargo.lock "$ROOT_DIR/memory-layers" "$ENGINE/"
rsync -a --delete "$ROOT_DIR/mac-app/rust" "$ENGINE/mac-app/"
rsync -a "$ROOT_DIR/mac-addon/amgi_sync/progress.sql" "$ENGINE/mac-addon/amgi_sync/"
rsync -a --delete --exclude __pycache__ "$ROOT_DIR/mac-app/ranvier" "$ANKI/qt/aqt/"
# The look is that of the phone, from the same files.
rsync -a "$ROOT_DIR/AmgiUI/Sources/Theme/Resources/themes/Playful.json" "$ANKI/qt/aqt/ranvier/data/"
mkdir -p "$ANKI/qt/aqt/ranvier/data/icons"
find "$ROOT_DIR/AmgiUI/Sources/UI/Resources/Icons.xcassets" -name '*.svg' -exec rsync -a {} "$ANKI/qt/aqt/ranvier/data/icons/" \;
cp "$ROOT_DIR"/mac-app/icon/anki.* "$ANKI/qt/installer/app/resources/"

cd "$ANKI"
# Our crates are in no lock file of upstream. Nothing else in it may change.
cargo metadata --format-version 1 >/dev/null
[ "$WHAT" = sources ] && exit 0

# RWKV is far too slow without optimization.
export RELEASE="${RELEASE:-1}"
if [ "$WHAT" = test ]; then
    ./ninja pylib qt
    PYTHONPATH="pylib:out/pylib:qt:out/qt" QT_QPA_PLATFORM=offscreen \
        out/pyenv/bin/python -m pytest -q "$ROOT_DIR/mac-app/tests" "${@:2}"
    exit
fi

./ninja installer:build
rm -rf "$BUILD_DIR/Ranvier.app"
cp -Rc out/installer/build/anki/macos/app/Ranvier.app "$BUILD_DIR/"
# Anki's build takes files out after signing, and only signs again for a release.
codesign --force --sign - --entitlements out/installer/build/anki/macos/app/Entitlements.plist "$BUILD_DIR/Ranvier.app"
codesign --verify --deep --strict "$BUILD_DIR/Ranvier.app"
echo "==> Done: $BUILD_DIR/Ranvier.app"
