#!/usr/bin/env bash
# Fails when SwiftUI view code uses raw numbers for spacing, padding, corner radii or sizes
# instead of the tokens in ios/Rentacuenta/DesignSystem (see docs/design-system.md).
#
#   ios/scripts/check-design-tokens.sh            check ios/Rentacuenta
#   ios/scripts/check-design-tokens.sh <dir>...   check other directories
#
# DesignSystem/ is exempt: it is where the numbers live. A literal 0 is allowed.
# Output uses the file:line: error: format so Xcode shows violations inline.
set -euo pipefail

IOS_DIR="$(cd "$(dirname "$0")/.." && pwd)"
if [[ $# -eq 0 ]]; then
  set -- "$IOS_DIR/Rentacuenta"
fi

python3 - "$@" <<'PY'
import os
import re
import sys

NUMBER = r"-?\d+(?:\.\d+)?"
# A literal that is not part of an identifier or member access (so `space4` and `.p2` don't count).
LITERAL = re.compile(r"(?<![\w.])" + NUMBER + r"(?![\w.])")
RULES = [
    ("padding", re.compile(r"\.padding\(([^()]*)\)")),
    ("spacing", re.compile(r"\bspacing:\s*(" + NUMBER + r")")),
    ("corner radius", re.compile(r"cornerRadius(?::|\()\s*(" + NUMBER + r")")),
    ("frame size", re.compile(r"\b(?:min|max|ideal)?(?:[Hh]eight|[Ww]idth):\s*(" + NUMBER + r")")),
    ("spacer length", re.compile(r"\bminLength:\s*(" + NUMBER + r")")),
    ("font size", re.compile(r"\.system\(size:\s*(" + NUMBER + r")")),
]

def nonzero_literals(text):
    return [m.group(0) for m in LITERAL.finditer(text) if float(m.group(0)) != 0]

violations = []
for root_arg in sys.argv[1:]:
    for root, dirs, files in os.walk(root_arg):
        dirs[:] = [d for d in dirs if d != "DesignSystem"]
        for name in sorted(files):
            if not name.endswith(".swift"):
                continue
            path = os.path.join(root, name)
            with open(path, encoding="utf-8") as f:
                for lineno, line in enumerate(f, 1):
                    code = line.split("//", 1)[0]
                    code = re.sub(r'"(?:\\.|[^"\\])*"', '""', code)
                    for label, rule in RULES:
                        for match in rule.finditer(code):
                            found = nonzero_literals(match.group(1))
                            if found:
                                violations.append(
                                    f"{path}:{lineno}: error: raw {label} value {', '.join(found)}; "
                                    "use a token from DesignSystem/ (docs/design-system.md)"
                                )

for v in violations:
    print(v)
if violations:
    print(f"{len(violations)} design token violation(s).", file=sys.stderr)
    sys.exit(1)
print("Design tokens OK: no raw spacing, radius or size values outside DesignSystem/.")
PY
