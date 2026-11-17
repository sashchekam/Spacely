#!/usr/bin/env bash
# Иконка приложения: SVG из макета («Spacely — иконка и сплэш-экран», доска «Иконка 1024 × 1024»)
# → три PNG 1024×1024 в AppIcon.appiconset (светлая, тёмная, тонированная),
# и знак экрана запуска (доска «Сплэш · фирменный») → LaunchMark.imageset: 132 pt, @2x и @3x, прозрачный фон.
# Перерисовать после правки макета: поменяйте геометрию или цвета ниже и запустите скрипт. Та же геометрия
# нарисована в SwiftUI — `SpacelyMark` (DesignSystem): поменяли здесь — поменяйте и там.
# Нужен rsvg-convert (brew install librsvg).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/App/Resources/Assets.xcassets/AppIcon.appiconset"
LAUNCH_OUT="$ROOT/App/Resources/Assets.xcassets/LaunchMark.imageset"

command -v rsvg-convert >/dev/null || { echo "Нужен rsvg-convert: brew install librsvg" >&2; exit 1; }

# Фото на фоне силуэта исходного размера, к нему сходятся стрелки.
# $1 — фон, $2 — силуэт и фото, $3 — «вырезы» в фото (солнце и горы), $4 — стрелки.
icon_svg() {
    cat <<SVG
<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">
  <rect width="1024" height="1024" fill="$1"/>
  <rect x="176" y="176" width="672" height="672" rx="132" fill="$2" fill-opacity="0.18"/>
  <rect x="292" y="292" width="440" height="440" rx="80" fill="$2"/>
  <circle cx="604" cy="404" r="46" fill="$3"/>
  <path d="M292 604 L432 476 L540 584 L612 524 L732 636 L732 652 Q732 732 652 732 L372 732 Q292 732 292 652 Z" fill="$3"/>
  <g stroke="$4" stroke-width="46" stroke-linecap="round" stroke-linejoin="round" fill="none">
    <path d="M196 196 L256 256 M256 186 L256 256 L186 256"/>
    <path d="M196 196 L256 256 M256 186 L256 256 L186 256" transform="rotate(90 512 512)"/>
    <path d="M196 196 L256 256 M256 186 L256 256 L186 256" transform="rotate(180 512 512)"/>
    <path d="M196 196 L256 256 M256 186 L256 256 L186 256" transform="rotate(270 512 512)"/>
  </g>
</svg>
SVG
}

# Знак экрана запуска: видимая область иконки 120…904 без фона; солнце и горы вырезаны насквозь,
# чтобы под ними был виден фон экрана запуска (LaunchBackground) — и светлый, и тёмный.
mark_svg() {
    cat <<SVG
<svg xmlns="http://www.w3.org/2000/svg" width="784" height="784" viewBox="120 120 784 784">
  <mask id="cut">
    <rect width="1024" height="1024" fill="#FFFFFF"/>
    <circle cx="604" cy="404" r="46" fill="#000000"/>
    <path d="M292 604 L432 476 L540 584 L612 524 L732 636 L732 652 Q732 732 652 732 L372 732 Q292 732 292 652 Z" fill="#000000"/>
  </mask>
  <g mask="url(#cut)">
    <rect x="176" y="176" width="672" height="672" rx="132" fill="#FFFFFF" fill-opacity="0.18"/>
    <rect x="292" y="292" width="440" height="440" rx="80" fill="#FFFFFF"/>
  </g>
  <g stroke="#FFFFFF" stroke-width="46" stroke-linecap="round" stroke-linejoin="round" fill="none">
    <path d="M196 196 L256 256 M256 186 L256 256 L186 256"/>
    <path d="M196 196 L256 256 M256 186 L256 256 L186 256" transform="rotate(90 512 512)"/>
    <path d="M196 196 L256 256 M256 186 L256 256 L186 256" transform="rotate(180 512 512)"/>
    <path d="M196 196 L256 256 M256 186 L256 256 L186 256" transform="rotate(270 512 512)"/>
  </g>
</svg>
SVG
}

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

# Знак экрана запуска — 132 pt, как у сплэша (`LaunchSplash`).
mark_svg > "$TMP/LaunchMark.svg"
mkdir -p "$LAUNCH_OUT"
for scale in 2 3; do
    rsvg-convert -w $((132 * scale)) -h $((132 * scale)) -o "$LAUNCH_OUT/LaunchMark@${scale}x.png" "$TMP/LaunchMark.svg"
    echo "${LAUNCH_OUT#"$ROOT/"}/LaunchMark@${scale}x.png"
done

render() { # имя фон силуэт вырезы стрелки
    icon_svg "$2" "$3" "$4" "$5" > "$TMP/$1.svg"
    rsvg-convert -w 1024 -h 1024 -o "$TMP/$1.png" "$TMP/$1.svg"
}

render AppIcon        '#0F9B87' '#FFFFFF' '#0F9B87' '#FFFFFF'
render AppIcon-Dark   '#000000' '#2CC4AE' '#000000' '#2CC4AE'
render AppIcon-Tinted '#1C1C1E' '#D1D1D6' '#1C1C1E' '#D1D1D6'

# App Store не принимает иконку с альфа-каналом — перерисовываем в RGB без прозрачности.
swift - "$TMP" "$OUT" <<'SWIFT'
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
