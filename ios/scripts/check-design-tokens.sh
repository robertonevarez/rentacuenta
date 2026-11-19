#!/usr/bin/env bash
# Checks the iOS design rules from docs/design-system.md ("Platform rules").
#
#   ios/scripts/check-design-tokens.sh            check ios/Rentacuenta
#   ios/scripts/check-design-tokens.sh <dir>...   check other directories
#
# 1. Custom views (everything we draw ourselves: DesignSystem/ components and custom rows or
#    layouts in Views/) use tokens: no raw numbers for padding, stack spacing, corner radii,
#    frame sizes or font sizes. DesignSystem/Spacing.swift is exempt: it defines the numbers.
#    A literal 0 is allowed.
# 2. Screens in Views/ are built from system containers (List, Form, NavigationStack, sheets,
#    toolbars), which own margins, insets, corner radii and section spacing. Overriding them
#    there is flagged: explicit padding, corner radii or rounded shapes, list row insets,
#    content margins, section spacing, and hand-drawn cell backgrounds. Bare `.padding()` and
#    `.scenePadding()` use system values and are allowed. Draw custom shapes in a DesignSystem/
#    component instead.
# 3. Colors come from the asset catalog (Palette, StatusColor, the AccentColor tint), which has a
#    dark variant for each. Raw colors (hex, RGB, or fixed system colors such as .white or .red)
#    are flagged everywhere except DesignSystem/Colors.swift.
# 4. Type comes from Typography roles (Allo and Lora, scaled with Dynamic Type). Custom font
#    names, system text styles passed to .font(...) and .fontDesign(...) are flagged everywhere
#    except DesignSystem/Typography.swift. So are weight overrides (.fontWeight, .bold(),
#    .weight(...)): the role sets the weight. Inside Typography.swift every Lora role is medium.
# 5. Button labels are Allo Medium. Screens use primaryActionStyle() / secondaryActionStyle() from
#    DesignSystem/Buttons.swift instead of setting .glassProminent or .glass directly, so the label
#    face can't be forgotten.
#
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

TOKEN_FILES = {"Spacing.swift"}
COLOR_FILES = {"Colors.swift"}
TYPE_FILES = {"Typography.swift"}
RAW_TYPE_RULES = [
    ("custom font", re.compile(r"\b(?:Font\.custom|\.custom|UIFont)\(\s*(?:name:\s*)?\"")),
    ("system text style", re.compile(r"\.font\(\s*(?:Font)?\.(?:largeTitle|title|title2|title3|headline|subheadline|body|callout|footnote|caption|caption2|system)\b")),
    ("font design", re.compile(r"\.fontDesign\(")),
    ("font weight override", re.compile(r"\.(?:fontWeight\(|bold\(\)|weight\()")),
]
LORA_LINE = re.compile(r"\bFontFamily\.lora\b|\blora\(\s*\d")
LORA_MEDIUM = re.compile(r"\.weight\(\.medium\)|weight:\s*\.medium\b")
NUMBER = r"-?\d+(?:\.\d+)?"
# A literal that is not part of an identifier or member access (so `space4` and `.p2` don't count).
LITERAL = re.compile(r"(?<![\w.])" + NUMBER + r"(?![\w.])")
RAW_VALUE_RULES = [
    ("padding", re.compile(r"\.padding\(([^()]*)\)")),
    ("spacing", re.compile(r"\bspacing:\s*(" + NUMBER + r")")),
    ("corner radius", re.compile(r"cornerRadius(?::|\()\s*(" + NUMBER + r")")),
    ("frame size", re.compile(r"\b(?:min|max|ideal)?(?:[Hh]eight|[Ww]idth):\s*(" + NUMBER + r")")),
    ("spacer length", re.compile(r"\bminLength:\s*(" + NUMBER + r")")),
    ("font size", re.compile(r"\.system\(size:\s*(" + NUMBER + r")")),
]
SYSTEM_OVERRIDE_RULES = [
    ("explicit padding", re.compile(r"\.padding\(\s*[^)\s]")),
    ("corner radius", re.compile(r"cornerRadius")),
    ("rounded shape", re.compile(r"\b(?:RoundedRectangle|UnevenRoundedRectangle)\(")),
    ("list row insets", re.compile(r"\.listRowInsets\(")),
    ("content margins", re.compile(r"\.contentMargins\(")),
    ("list section spacing", re.compile(r"\.listSectionSpacing\(")),
    ("hand-drawn cell background", re.compile(r"secondarySystemGroupedBackground")),
]
BUTTON_STYLE_RULE = re.compile(r"\.buttonStyle\(\s*\.(?:glassProminent|glass)\b")

FIXED_COLORS = r"(?:white|black|red|green|blue|orange|yellow|pink|purple|indigo|teal|cyan|mint|brown|gray)"
RAW_COLOR_RULES = [
    ("raw color", re.compile(r"\b(?:Color|UIColor)\(\s*(?:hex:|red:|white:|hue:|\.sRGB)")),
    ("fixed system color", re.compile(
        r"\.(?:foregroundStyle|foregroundColor|background|tint|fill|listRowBackground)\(\s*(?:Color)?\." + FIXED_COLORS + r"\b")),
]

def nonzero_literals(text):
    return [m.group(0) for m in LITERAL.finditer(text) if float(m.group(0)) != 0]

violations = []
for root_arg in sys.argv[1:]:
    for root, dirs, files in os.walk(root_arg):
        in_design_system = "DesignSystem" in root.split(os.sep)
        for name in sorted(files):
            if not name.endswith(".swift") or (in_design_system and name in TOKEN_FILES):
                continue
            path = os.path.join(root, name)
            with open(path, encoding="utf-8") as f:
                for lineno, line in enumerate(f, 1):
                    code = line.split("//", 1)[0]
                    code = re.sub(r'"(?:\\.|[^"\\])*"', '""', code)
                    for label, rule in RAW_VALUE_RULES:
                        for match in rule.finditer(code):
                            found = nonzero_literals(match.group(1))
                            if found:
                                violations.append(
                                    f"{path}:{lineno}: error: raw {label} value {', '.join(found)}; "
                                    "use a Spacing token (docs/design-system.md)"
                                )
                    if not (in_design_system and name in COLOR_FILES):
                        for label, rule in RAW_COLOR_RULES:
                            if rule.search(code):
                                violations.append(
                                    f"{path}:{lineno}: error: {label}; use Palette or StatusColor, which "
                                    "come from the asset catalog with dark variants (docs/design-system.md)"
                                )
                    if in_design_system and name in TYPE_FILES and LORA_LINE.search(code) \
                            and not code.lstrip().startswith(("static let lora", "private static func", ".family")) \
                            and not LORA_MEDIUM.search(code):
                        violations.append(
                            f"{path}:{lineno}: error: Lora role not set to medium (500); every heading "
                            "is Lora 500 (docs/design-system.md, Type)"
                        )
                    if not (in_design_system and name in TYPE_FILES):
                        for label, rule in RAW_TYPE_RULES:
                            if rule.search(line.split("//", 1)[0]):
                                violations.append(
                                    f"{path}:{lineno}: error: {label}; use a Typography role "
                                    "(docs/design-system.md, Type)"
                                )
                    if in_design_system:
                        continue
                    if BUTTON_STYLE_RULE.search(code):
                        violations.append(
                            f"{path}:{lineno}: error: glass button style set in a screen; use "
                            "primaryActionStyle() or secondaryActionStyle() so the label is Allo Medium "
                            "(docs/design-system.md, Type)"
                        )
                    for label, rule in SYSTEM_OVERRIDE_RULES:
                        if rule.search(code):
                            violations.append(
                                f"{path}:{lineno}: error: {label} in a screen; system containers own "
                                "margins, insets and radii. Move custom drawing into a DesignSystem/ "
                                "component (docs/design-system.md, Platform rules)"
                            )

for v in violations:
    print(v)
if violations:
    print(f"{len(violations)} design rule violation(s).", file=sys.stderr)
    sys.exit(1)
print("Design rules OK: custom views use tokens, screens leave layout to system containers, colors come from the palette, type comes from Typography.")
PY
