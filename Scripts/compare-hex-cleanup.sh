#!/bin/bash
set -euo pipefail
if [[ $# != 3 ]]; then
    echo "Usage: $0 /path/to/hex /path/to/cleanup-v3 /path/to/Tinycast.app" >&2
    exit 2
fi
hex="$1"
model="$2"
library="$3/Contents/Frameworks/TinycastHexCleanup.dylib"
root="$(cd "$(dirname "$0")/.." && pwd)"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
bundle="$work/Parity.app/Contents"
mkdir -p "$bundle/MacOS" "$bundle/Frameworks"
cp "$library" "$bundle/Frameworks/"
/usr/libexec/PlistBuddy -c 'Add CFBundleExecutable string parity' \
    -c 'Add CFBundleIdentifier string org.local.tinycast-hex-parity' \
    -c 'Add CFBundlePackageType string APPL' "$bundle/Info.plist" >/dev/null

python3 - "$root/docs/benchmarks/dictation-cleanup-m5-pro.csv" > "$work/input" <<'PY'
import csv, itertools, json, sys
with open(sys.argv[1]) as file:
    texts = list(dict.fromkeys(row["input"] for row in csv.DictReader(file)))
texts += ["please send an email to Kit at example dot com", "Please open Tiny Cast.",
          "The report is ready.\n\nUm, call Ana.", "Use --dry-run and open src/main.rs.",
          "at fourteen thirty, actually fifteen thirty"]
for i, (text, asr, casual) in enumerate(itertools.product(texts, ("apple", "qwen3", "parakeet"), (True, False))):
    print(json.dumps(dict(id=i, text=text, asr=asr, casual=casual, protected_terms=["TinyCast", "Kit"])))
PY
nice -n 15 "$hex" dev cleanup-eval --model-dir "$model" < "$work/input" > "$work/output"
python3 - "$work" <<'PY'
import json, pathlib, sys
work = pathlib.Path(sys.argv[1])
inputs = [json.loads(line) for line in (work / "input").read_text().splitlines()]
answers = [json.loads(line) for line in (work / "output").read_text().splitlines()]
if not inputs or len(inputs) != len(answers):
    sys.exit("The reference evaluator did not return all cases.")
cases = []
for request, answer in zip(inputs, answers):
    if request["id"] != answer["id"] or answer["trace"]:
        sys.exit("The reference evaluator did not finish a case.")
    cases.append(dict(request, terms=request["protected_terms"], rendered=answer["rendered"]))
(work / "cases.json").write_text(json.dumps(cases))
PY
nice -n 15 xcrun swiftc -O -swift-version 6 -parse-as-library \
    "$root"/Tinycast/Features/Dictation/Service/HexCleanup/*.swift "$root/Tests/dictation-hex-test.swift" \
    -o "$bundle/MacOS/parity"
nice -n 15 "$bundle/MacOS/parity" "$model" "$work/cases.json"
