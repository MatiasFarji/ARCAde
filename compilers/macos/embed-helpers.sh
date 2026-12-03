#!/bin/sh
set -eu

source_dir="$SRCROOT/../../../compilers/macos"
destination="$TARGET_BUILD_DIR/$CONTENTS_FOLDER_PATH/Helpers"
work=$(mktemp -d "$TARGET_TEMP_DIR/arcade-helpers.XXXXXX")
trap 'rm -rf -- "$work"' EXIT

build_helper() {
  name=$1
  helper="$destination/$2.app"
  shift 2
  mkdir -p "$helper/Contents/MacOS"
  cp "$source_dir/$name.plist" "$helper/Contents/Info.plist"

  for arch in ${ARCHS:?}; do
    slice="$work/$name-$arch"
    xcrun --sdk macosx swiftc -O "$@" \
      -target "$arch-apple-macos${MACOSX_DEPLOYMENT_TARGET:?}" \
      "$source_dir/$name.swift" -o "$slice"
  done

  xcrun lipo -create "$work/$name-"* -output "$helper/Contents/MacOS/$name"
  codesign --force --sign "${EXPANDED_CODE_SIGN_IDENTITY:--}" --options runtime "$helper"
}

build_helper uninstall 'Desinstalar ARCAde'
build_helper update 'Actualizar ARCAde' -parse-as-library
