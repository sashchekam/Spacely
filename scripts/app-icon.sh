#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/App/Resources/Assets.xcassets/AppIcon.appiconset"
LAUNCH_OUT="$ROOT/App/Shared/Brand.xcassets/LaunchMark.imageset"

command -v rsvg-convert >/dev/null || { echo "Нужен rsvg-convert: brew install librsvg" >&2; exit 1; }

# The original concept uses a 1254 × 1254 canvas. Only the launch asset crops to the mark.
mark_svg() {
    local view_box="$1" background="$2" top="$3" fold_shadow="$4" fold_light="$5" bottom="$6"
    cat <<SVG
<svg xmlns="http://www.w3.org/2000/svg" viewBox="$view_box">
  <defs>
    <clipPath id="ribbon">
      <path d="M499 210 H1042 L880 444 H502 Q483 444 467 447
        C464 489 484 509 542 522 C629 541 735 559 803 576
        C940 609 1030 677 1030 800 C1030 934 917 1044 779 1044
        H223 L383 814 H715 C745 814 772 804 793 787
        C684 756 486 727 398 707 C272 678 216 586 216 480 C216 330 343 210 499 210 Z"/>
    </clipPath>
    <linearGradient id="fold" gradientUnits="userSpaceOnUse" x1="360" y1="511" x2="670" y2="686">
      <stop stop-color="$fold_shadow"/>
      <stop offset="0.64" stop-color="$fold_light"/>
      <stop offset="1" stop-color="$fold_light"/>
    </linearGradient>
  </defs>
  <rect width="1254" height="1254" fill="$background"/>
  <g clip-path="url(#ribbon)">
    <rect width="1254" height="1254" fill="url(#fold)"/>
    <path fill="$top" d="M0 0 H1254 V444 H502
      C404 444 300 522 300 612 C300 650 321 681 367 699 H0 Z"/>
    <path fill="$bottom" d="M750 563
      C806 573 846 628 846 683 C846 757 793 814 715 814 H0 V1254 H1254 V563 Z"/>
  </g>
</svg>
SVG
}

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

mint=('#66FAC1' '#17AA84' '#2CC99E' '#91FBD2')
mark_svg '207 207 840 840' none "${mint[@]}" > "$TMP/LaunchMark.svg"
# UILaunchScreen and LaunchSplash share the same 132 pt image.
for scale in 2 3; do
    rsvg-convert -w $((132 * scale)) -h $((132 * scale)) -o "$LAUNCH_OUT/LaunchMark@${scale}x.png" "$TMP/LaunchMark.svg"
    echo "${LAUNCH_OUT#"$ROOT/"}/LaunchMark@${scale}x.png"
done

render() {
    local name="$1"
    shift
    mark_svg '0 0 1254 1254' "$@" > "$TMP/$name.svg"
    rsvg-convert -w 1024 -h 1024 -o "$TMP/$name.png" "$TMP/$name.svg"
}

# Keep the default and dark backgrounds in sync with LaunchBackground.colorset.
render AppIcon        '#022E39' "${mint[@]}"
render AppIcon-Dark   '#011B23' "${mint[@]}"
render AppIcon-Tinted '#1C1C1E' '#E8E8E8' '#848484' '#A4A4A4' '#FAFAFA'

# App Store icons require RGB without an alpha channel.
swift -module-cache-path "$TMP/ModuleCache" - "$TMP" "$OUT" <<'SWIFT'
import Foundation
import ImageIO
import UniformTypeIdentifiers

let tmp = URL(fileURLWithPath: CommandLine.arguments[1])
let out = URL(fileURLWithPath: CommandLine.arguments[2])
for name in ["AppIcon", "AppIcon-Dark", "AppIcon-Tinted"] {
    let source = CGImageSourceCreateWithURL(tmp.appendingPathComponent("\(name).png") as CFURL, nil)!
    let image = CGImageSourceCreateImageAtIndex(source, 0, nil)!
    let context = CGContext(
        data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
    )!
    context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    let url = out.appendingPathComponent("\(name).png")
    let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, context.makeImage()!, nil)
    guard CGImageDestinationFinalize(destination) else { fatalError("Не записан \(url.path)") }
    print(url.path.replacingOccurrences(of: FileManager.default.currentDirectoryPath + "/", with: ""))
}
SWIFT
