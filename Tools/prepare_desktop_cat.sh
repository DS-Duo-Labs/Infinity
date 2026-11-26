#!/bin/zsh

set -euo pipefail

if [[ $# -ne 3 ]]; then
    print -u2 "usage: $0 source.usdz destination.usdz clips.json"
    exit 64
fi

source_asset=$1
destination_asset=${2:A}
clips_file=${3:A}

if [[ ! -f $source_asset ]]; then
    print -u2 "source asset not found: $source_asset"
    exit 66
fi

variant_count=$(/usr/bin/usdcat "$source_asset" | /usr/bin/grep -c 'rel skel:animationSource =')
if [[ $variant_count -ne 10 ]]; then
    print -u2 "expected 10 animation variants, found $variant_count"
    exit 65
fi

work_directory=$(/usr/bin/mktemp -d "${TMPDIR:-/tmp}/infinity-cat.XXXXXX")
trap '/bin/rm -rf -- "$work_directory"' EXIT

/usr/bin/ditto -x -k "$source_asset" "$work_directory/source"
/usr/bin/usdcat "$source_asset" -o "$work_directory/source/output_pbr.usda"

/usr/bin/python3 - "$work_directory/source/output_pbr.usda" "$clips_file" <<'PY'
import json
import re
import sys
from pathlib import Path


source_path = Path(sys.argv[1])
clips_path = Path(sys.argv[2])
text = source_path.read_text()


def matching_brace(source: str, opening: int) -> int:
    depth = 0
    in_string = False
    escaped = False
    for index in range(opening, len(source)):
        character = source[index]
        if in_string:
            if escaped:
                escaped = False
            elif character == "\\":
                escaped = True
            elif character == '"':
                in_string = False
            continue
        if character == '"':
            in_string = True
        elif character == "{":
            depth += 1
        elif character == "}":
            depth -= 1
            if depth == 0:
                return index
    raise ValueError(f"unmatched brace at byte {opening}")


animation_header = re.compile(r'def SkelAnimation "([^"]+)"[^\{]*\{')
animations = []
for match in animation_header.finditer(text):
    opening = text.find("{", match.start())
    closing = matching_brace(text, opening)
    animations.append((match.group(1), opening, closing + 1, text[opening:closing + 1]))

if len(animations) != 10:
    raise SystemExit(f"expected 10 SkelAnimation definitions, found {len(animations)}")

default_match = re.search(r'variants\s*=\s*\{\s*string animation = "([^"]+)"', text)
if not default_match:
    raise SystemExit("default animation variant not found")
default_name = default_match.group(1)

property_names = ("rotations", "scales", "translations")
sample_pattern = re.compile(r'^\s*([-+]?\d+(?:\.\d+)?)\s*:\s*(.*?)\s*,?$', re.MULTILINE)


def property_samples(block: str, property_name: str):
    header = re.search(rf'\b{property_name}\.timeSamples\s*=\s*\{{', block)
    if not header:
        raise ValueError(f"missing {property_name}.timeSamples")
    opening = block.find("{", header.start())
    closing = matching_brace(block, opening)
    body = block[opening + 1:closing]
    samples = [(float(item.group(1)), item.group(2)) for item in sample_pattern.finditer(body)]
    if not samples:
        raise ValueError(f"empty {property_name}.timeSamples")
    return opening, closing, samples


parsed = []
for name, _, _, block in animations:
    properties = {key: property_samples(block, key) for key in property_names}
    all_times = [time for _, _, samples in properties.values() for time, _ in samples]
    start = min(all_times)
    end = max(all_times)
    if any(min(time for time, _ in value[2]) != start or max(time for time, _ in value[2]) != end
           for value in properties.values()):
        raise SystemExit(f"animation {name} properties have mismatched frame bounds")
    parsed.append((name, block, properties, start, end))

merged = {key: [] for key in property_names}
clips = []
cursor = 0
for name, _, properties, source_start, source_end in parsed:
    duration_frames = int(round(source_end - source_start))
    output_start = cursor
    output_end = cursor + duration_frames
    for property_name in property_names:
        for source_time, value in properties[property_name][2]:
            output_time = cursor + int(round(source_time - source_start))
            merged[property_name].append((output_time, value))
    clips.append({
        "id": name,
        "startFrame": output_start,
        "endFrame": output_end,
        "duration": duration_frames / 30.0,
    })
    cursor = output_end + 1

for previous, current in zip(clips, clips[1:]):
    if current["startFrame"] != previous["endFrame"] + 1:
        raise SystemExit("generated clip ranges are not contiguous")
if any(clip["endFrame"] <= clip["startFrame"] for clip in clips):
    raise SystemExit("generated clip has no duration")

target = next((item for item in parsed if item[0] == default_name), None)
if target is None:
    raise SystemExit(f"default animation {default_name} has no definition")
_, target_block, target_properties, _, _ = target

replacements = []
for property_name in property_names:
    opening, closing, _ = target_properties[property_name]
    indent_match = re.search(rf'^(\s*)\w+\[\]\s+{property_name}\.timeSamples', target_block, re.MULTILINE)
    indent = (indent_match.group(1) if indent_match else "                    ") + "    "
    lines = [f"{indent}{frame}: {value}," for frame, value in merged[property_name]]
    replacement = "{\n" + "\n".join(lines) + "\n" + indent[:-4] + "}"
    replacements.append((opening, closing + 1, replacement))
for start, end, replacement in sorted(replacements, reverse=True):
    target_block = target_block[:start] + replacement + target_block[end:]

target_definition = next(item for item in animations if item[0] == default_name)
text = text[:target_definition[1]] + target_block + text[target_definition[2]:]
text = re.sub(r'\bendTimeCode\s*=\s*[-+]?\d+(?:\.\d+)?', f'endTimeCode = {clips[-1]["endFrame"]}', text, count=1)
source_path.write_text(text)

clips_path.parent.mkdir(parents=True, exist_ok=True)
clips_path.write_text(json.dumps(clips, indent=2) + "\n")
PY

/usr/bin/usdcat "$work_directory/source/output_pbr.usda" -o "$work_directory/source/output_pbr.usdc"

(
    cd "$work_directory/source"
    texture_files=(textures/*)
    /usr/bin/usdzip -c "$destination_asset" output_pbr.usdc "${texture_files[@]}"
)

/usr/bin/usdchecker "$destination_asset"

/usr/bin/python3 - "$clips_file" <<'PY'
import json
import sys

clips = json.load(open(sys.argv[1]))
if len(clips) != 10:
    raise SystemExit(f"expected 10 clip records, found {len(clips)}")
for previous, current in zip(clips, clips[1:]):
    if current["startFrame"] != previous["endFrame"] + 1:
        raise SystemExit("clip records are not contiguous and non-overlapping")
if any(clip["endFrame"] <= clip["startFrame"] for clip in clips):
    raise SystemExit("clip record has no duration")
PY
