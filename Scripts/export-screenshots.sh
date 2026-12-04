#!/usr/bin/env bash
# Exports the README screenshots from a UI test result bundle.
#
#   Scripts/export-screenshots.sh <result bundle .xcresult> <output folder>
#
# Takes the screenshots `testWalkthroughSample` attaches (sample scenario only) and writes them
# as overview.png, reviews.png, product.png, sources.png, mcp.png and palette.png. Fails if one
# is missing.
#
# Each image is converted to sRGB and its metadata is dropped (display ICC profile, XMP, the EXIF
# "Screenshot" comment) by a round trip through BMP with `sips`, which ships with macOS. What is left
# is a plain `sRGB` chunk, the pixel density and a resolution-only EXIF block that ImageIO always writes.
set -euo pipefail

if [ $# -ne 2 ]; then
    echo "usage: $0 <result bundle .xcresult> <output folder>" >&2
    exit 64
fi
bundle=$1
out=$2
if ! command -v jq >/dev/null 2>&1; then
    echo "export-screenshots: jq is required (brew install jq)" >&2
    exit 69
fi
names="overview reviews product sources mcp palette"

raw="$(mktemp -d)"
trap 'rm -rf "$raw"' EXIT
xcrun xcresulttool export attachments --path "$bundle" --output-path "$raw"
mkdir -p "$out"

# manifest.json lists each test's attachments: the exported file and the name the test gave it
# (with a suffix such as "_0_<UUID>.png").
jq -r '.[] | select((.testIdentifier // "") | test("testWalkthroughSample"))
    | .attachments[]? | [.exportedFileName, .suggestedHumanReadableName] | @tsv' \
    "$raw/manifest.json" |
    while IFS="$(printf '\t')" read -r file suggested; do
        base=${suggested%.*}
        base=${base%%_*}
        for name in $names; do
            if [ "$base" = "$name" ]; then
                cp "$raw/$file" "$out/$name.png"
            fi
        done
    done

missing=0
for name in $names; do
    if [ ! -f "$out/$name.png" ]; then
        echo "missing screenshot: $name" >&2
        missing=1
    fi
done
[ "$missing" -eq 0 ] || exit 1

srgb="/System/Library/ColorSync/Profiles/sRGB Profile.icc"
for name in $names; do
    sips -m "$srgb" -s format bmp "$out/$name.png" --out "$raw/strip.bmp" >/dev/null
    sips -s format png "$raw/strip.bmp" --out "$out/$name.png" >/dev/null
done
echo "Wrote $(echo "$names" | wc -w | tr -d ' ') screenshots to $out"
