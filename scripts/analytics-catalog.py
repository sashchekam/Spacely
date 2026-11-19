#!/usr/bin/env python3
import argparse
import json
import re
from pathlib import Path

catalog = Path(__file__).resolve().parents[1] / "docs" / "analytics"
parser = argparse.ArgumentParser(description="Build the analytics reference from its event schema.")
parser.add_argument("--check", action="store_true")
args = parser.parse_args()
schema = json.loads((catalog / "events.json").read_text())
factories = catalog.parents[1] / "Modules/Core/SpacelyCore/Sources/Analytics"
declared = set()
for source in factories.glob("AnalyticsEvent+*.swift"):
    declared.update(re.findall(r'Self\(\s*"([a-z0-9_]+)"', source.read_text()))
mismatch = declared.symmetric_difference(schema["events"])
if mismatch:
    raise SystemExit("Каталог и фабрики расходятся: " + ", ".join(sorted(mismatch)))

lines = [
    "# События аналитики Spacely", "",
    "Каталог задаёт смысл событий для всех версий приложения. Изменения вносятся в "
    "[events.json](events.json). Справочник обновляется командой `python3 scripts/analytics-catalog.py`.", "",
    "Для воронки считайте пользователей. Успешная попытка сжатия имеет `completed_count > 0`. "
    "Разница размеров показывает уменьшение копий. Удаление оригиналов учитывается отдельно.", "",
    "## События", "",
]
for name, event in schema["events"].items():
    lines.extend([f"### `{name}`", "", event["trigger"], "", f"Модуль или метод — `{event['owner']}`.", ""])
    for key, label in [("required", "Обязательные"), ("optional", "Необязательные")]:
        fields = event.get(key, [])
        if fields:
            for field in fields:
                if field not in schema["parameters"]:
                    raise SystemExit(f"{name}: unknown parameter {field}")
            lines.extend([label + " параметры — " + ", ".join(f"`{field}`" for field in fields) + ".", ""])

lines.extend(["## Параметры", "", "| Имя | Тип | Значение |", "| --- | --- | --- |"])
for name, (kind, meaning) in schema["parameters"].items():
    lines.append(f"| `{name}` | {kind} | {meaning} |")

output = catalog / "README.md"
content = "\n".join(lines) + "\n"
if args.check:
    if not output.exists() or output.read_text() != content:
        raise SystemExit("Обновите справочник: python3 scripts/analytics-catalog.py")
else:
    output.write_text(content)
