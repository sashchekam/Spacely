#!/usr/bin/env python3
"""Автоисправление правил .swiftlint.yml, которые SwiftLint сам не чинит (правила-регулярки).

Читает отчёт `swiftlint lint --reporter json` (путь — первый аргумент) и правит файлы на месте;
дальше можно перечислить правила, которые исправлять (по умолчанию — все известные):

    empty_braces_spacing          {}             →  { }
    property_wrapper_on_own_line  @State var x   →  @State
                                                    var x

Запускается из scripts/lint.sh --fix. Что не удалось исправить, покажет следующий прогон линтера.
"""

import json
import re
import sys
from collections import defaultdict

# Атрибут с аргументами до трёх уровней скобок — как в правиле property_wrapper_on_own_line.
ATTRIBUTE = r"@[A-Za-z_][A-Za-z0-9_.]*(?:\((?:[^()\n]|\((?:[^()\n]|\([^()\n]*\))*\))*\))?"
ATTRIBUTES = re.compile(rf"{ATTRIBUTE}(?:[ \t]+{ATTRIBUTE})*[ \t]+")


def nearest(starts, index):
    """Ближайшее к колонке SwiftLint совпадение: колонки могут разойтись на символах вне BMP."""
    return min(starts, key=lambda start: abs(start - index)) if starts else None


def fix_empty_braces(line, index):
    start = nearest([m.start() for m in re.finditer(r"\{\}", line)], index)
    if start is None:
        return None
    return line[:start] + "{ }" + line[start + 2 :]


def fix_property_wrapper(line, index):
    matches = [m for m in (ATTRIBUTES.match(line, at.start()) for at in re.finditer("@", line)) if m]
    match = next((m for m in matches if m.start() == index), None) or (
        min(matches, key=lambda m: abs(m.start() - index)) if matches else None
    )
    if match is None:
        return None
    indent = re.match(r"[ \t]*", line).group()
    return line[: match.end()].rstrip(" \t") + "\n" + indent + line[match.end() :]


FIXES = {
    "empty_braces_spacing": fix_empty_braces,
    "property_wrapper_on_own_line": fix_property_wrapper,
}


def main():
    with open(sys.argv[1], encoding="utf-8") as report:
        violations = json.load(report)

    rules = set(sys.argv[2:]) or set(FIXES)
    by_file = defaultdict(list)
    for violation in violations:
        if violation.get("rule_id") in rules & set(FIXES) and violation.get("character"):
            by_file[violation["file"]].append(
                (violation["line"], violation["character"], violation["rule_id"])
            )

    fixed = 0
    for path, items in by_file.items():
        with open(path, encoding="utf-8", newline="") as source:
            lines = source.read().split("\n")
        # С конца файла и строки: правка не сдвигает ещё не исправленные места.
        for line_number, column, rule in sorted(set(items), reverse=True):
            result = FIXES[rule](lines[line_number - 1], column - 1)
            if result is not None:
                lines[line_number - 1] = result
                fixed += 1
        with open(path, "w", encoding="utf-8", newline="") as source:
            source.write("\n".join(lines))

    if fixed:
        print(f"Автоисправлено мест: {fixed} (файлов: {len(by_file)}).")


if __name__ == "__main__":
    main()
