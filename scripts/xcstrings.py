#!/usr/bin/env python3
"""String catalog upkeep, run by scripts/sim.sh build after `xcstringstool sync`.

    fill-source CATALOG...   gives every key an explicit Russian (source language) value. The compiler emits a
                             language only for values in the "translated" state, so without it a module bundle has
                             no ru.lproj, and iOS shows Russian users the fallback language (English) instead.
    check CATALOG...         lists keys that miss a translation into one of the app languages.

The output format matches Xcode's, so a catalog that didn't change stays byte for byte the same.
"""

import json
import re
import sys

SOURCE = "ru"
# The same list as `Constants.localizations` in the Tuist manifest, without the source language.
LANGUAGES = ["en", "es", "de", "fr", "zh-Hans"]


def load(path):
    with open(path, encoding="utf-8") as file:
        return json.load(file)


def dump(catalog):
    text = json.dumps(catalog, indent=2, ensure_ascii=False, separators=(",", " : "), sort_keys=True)
    # Xcode writes an empty entry as "{", a blank line and "}".
    return re.sub(r'(\n( {4,})"(?:[^"\\]|\\.)*" : )\{\}', lambda m: f"{m.group(1)}{{\n\n{m.group(2)}}}", text)


def save(path, catalog):
    with open(path, "w", encoding="utf-8") as file:
        file.write(dump(catalog))


def translatable(entry):
    return entry.get("shouldTranslate", True) and entry.get("extractionState") != "stale"


def mark_translated(localization):
    """Returns True if something changed."""
    changed = False
    if "stringUnit" in localization:
        if localization["stringUnit"].get("state") != "translated":
            localization["stringUnit"]["state"] = "translated"
            changed = True
    for variations in localization.get("variations", {}).values():
        for variant in variations.values():
            changed |= mark_translated(variant)
    for substitution in localization.get("substitutions", {}).values():
        changed |= mark_translated(substitution)
    return changed


def fill_source(paths):
    for path in paths:
        catalog = load(path)
        if catalog.get("sourceLanguage") != SOURCE or not catalog.get("strings"):
            continue
        changed = False
        for key, entry in catalog["strings"].items():
            if not translatable(entry):
                continue
            localizations = entry.setdefault("localizations", {})
            if SOURCE in localizations:
                changed |= mark_translated(localizations[SOURCE])
            else:
                localizations[SOURCE] = {"stringUnit": {"state": "translated", "value": key}}
                changed = True
        if changed:
            save(path, catalog)


def is_translated(localization):
    if localization is None:
        return False
    if "stringUnit" in localization:
        return localization["stringUnit"].get("state") == "translated"
    variations = localization.get("variations", {})
    return bool(variations) and all(
        is_translated(variant) for forms in variations.values() for variant in forms.values()
    )


def check(paths):
    missing = []
    for path in paths:
        for key, entry in load(path).get("strings", {}).items():
            if not translatable(entry):
                continue
            localizations = entry.get("localizations", {})
            languages = [lang for lang in LANGUAGES if not is_translated(localizations.get(lang))]
            if languages:
                missing.append((path, key, languages))
    if missing:
        print(f"Нет перевода у {len(missing)} строк (добавьте в каталог):")
        for path, key, languages in missing:
            print(f"  {path}: {key!r} — {', '.join(languages)}")


def main():
    if len(sys.argv) < 2 or sys.argv[1] not in ("fill-source", "check"):
        sys.exit(__doc__)
    command, paths = sys.argv[1], sys.argv[2:]
    {"fill-source": fill_source, "check": check}[command](paths)


if __name__ == "__main__":
    main()
