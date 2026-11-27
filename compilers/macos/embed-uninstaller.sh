#!/bin/sh
set -eu

source_dir="$SRCROOT/../../../compilers/macos"
helper="$TARGET_BUILD_DIR/$CONTENTS_FOLDER_PATH/Helpers/Desinstalar ARCAde.app"
work=$(mktemp -d "$TARGET_TEMP_DIR/arcade-uninstall.XXXXXX")
trap 'rm -rf -- "$work"' EXIT

mkdir -p "$helper/Contents/MacOS"
cp "$source_dir/uninstall.plist" "$helper/Contents/Info.plist"

set --
for arch in ${ARCHS:?}; do
  slice="$work/uninstall-$arch"
  xcrun --sdk macosx swiftc -O \
    -target "$arch-apple-macos${MACOSX_DEPLOYMENT_TARGET:?}" \
    "$source_dir/uninstall.swift" -o "$slice"
  set -- "$@" "$slice"
done

xcrun lipo -create "$@" -output "$helper/Contents/MacOS/uninstall"
codesign --force --sign "${EXPANDED_CODE_SIGN_IDENTITY:--}" --options runtime "$helper"
