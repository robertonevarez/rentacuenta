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
#    .weight(...)): the role sets the weight. Inside Typography.swift every Lora role is medium, and
#    screens apply Lora roles with .serifFont(...), which pins medium even inside a container that
#    bolds its title.
# 5. Button labels are Allo Medium. Screens use primaryActionStyle() / secondaryActionStyle() from
#    DesignSystem/Buttons.swift instead of setting .glassProminent or .glass directly, so the label
#    face can't be forgotten.
# 6. One input per screen. A screen in Views/ holds at most one input control (TextField,
#    SecureField, Picker, DatePicker, Toggle, ...). Flows with several questions are a
#    QuestionFlow of QuestionStep screens (DesignSystem/QuestionStep.swift), one input per step:
#    inside a view that uses QuestionStep, every input must sit in a QuestionStep and no step may
#    hold two.
# 7. Every empty state is EmptyState (DesignSystem/EmptyState.swift): a left-aligned serif title,
#    one line and ChoiceButton rows on the canvas. ContentUnavailableView is flagged in screens; it
#    centers the layout and draws its title in bold system type over any font set on it.
# 8. Icons are sketchyicons (DesignSystem/Icon.swift, synced by scripts/sync-icons.sh). SF Symbols
#    (systemImage:, systemName:) are flagged everywhere, so every icon has the same hand.
# 9. Shared states come from DesignSystem/: screens in Views/ show loading with LoadingState (not
#    ProgressView) and close sheets with CloseButton (not Button(role: .close)).
# 10. Primary buttons are within thumb reach. In a screen, `.primaryActionStyle()` must sit inside a
#    `.bottomAction { }` or `.tabBottomAction { }` closure (DesignSystem/Surfaces.swift), never inline
#    in scrolling content. A helper (`func` or `var ...: some View`) that holds one is allowed when
#    every use of its name in the file is inside such a closure (PaymentSheet's `actions(phase)`).
#    QuestionStep pins its own button in DesignSystem/. The one exception is WelcomeView, whose
#    buttons sit at the bottom of a fixed, non-scrolling screen (see INLINE_PRIMARY_TYPES).
# 11. Haptics come from the Haptic vocabulary (DesignSystem/Haptics.swift: money, selection,
#    confirm, failure), played with .haptic(...) or submitHaptics(...). .sensoryFeedback is flagged
#    everywhere except Haptics.swift, so no screen invents its own feedback.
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
HAPTIC_FILES = {"Haptics.swift"}
SENSORY_FEEDBACK_RULE = re.compile(r"(?<![\w])sensoryFeedback\s*\(")
RAW_TYPE_RULES = [
    ("custom font", re.compile(r"\b(?:Font\.custom|\.custom|UIFont)\(\s*(?:name:\s*)?\"")),
    ("system text style", re.compile(r"\.font\(\s*(?:Font)?\.(?:largeTitle|title|title2|title3|headline|subheadline|body|callout|footnote|caption|caption2|system)\b")),
    ("font design", re.compile(r"\.fontDesign\(")),
    ("font weight override", re.compile(r"\.(?:fontWeight\(|bold\(\)|weight\()")),
    ("Lora role set with .font(); use .serifFont() so a container can't bold it",
     re.compile(r"\.font\(\s*Typography\.(?:display|title|hero)\b")),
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
INPUT = re.compile(
    r"(?<![\w.])(?:TextField|SecureField|Picker|DatePicker|MultiDatePicker|Toggle|Stepper|Slider|TextEditor|ColorPicker)\s*\(")
QUESTION_STEP = re.compile(r"(?<![\w.])QuestionStep\s*\(")
TOP_LEVEL_TYPE = re.compile(r"^(?:(?:private|fileprivate|public|internal)\s+)?(?:struct|extension|enum|class)\s", re.M)

def strip_code(text):
    text = re.sub(r"/\*.*?\*/", lambda m: re.sub(r"[^\n]", " ", m.group(0)), text, flags=re.S)
    text = re.sub(r"//[^\n]*", "", text)
    return re.sub(r'"(?:\\.|[^"\\\n])*"', '""', text)

def input_violations(path, text):
    """Screens with more than one input, per top-level type in the file."""
    code = strip_code(text)
    starts = [m.start() for m in TOP_LEVEL_TYPE.finditer(code)] + [len(code)]
    found = []
    for begin, end in zip(starts, starts[1:]):
        chunk = code[begin:end]
        steps = [m.start() for m in QUESTION_STEP.finditer(chunk)]
        inputs = [m.start() for m in INPUT.finditer(chunk)]
        line = lambda offset: code.count("\n", 0, begin + offset) + 1
        if not steps:
            for offset in inputs[1:]:
                found.append((line(offset), "second input on one screen; split it into QuestionStep screens"))
            continue
        bounds = steps + [len(chunk)]
        for offset in inputs:
            if offset < steps[0]:
                found.append((line(offset), "input outside a QuestionStep"))
        for s, e in zip(bounds, bounds[1:]):
            for offset in [o for o in inputs if s <= o < e][1:]:
                found.append((line(offset), "second input in one QuestionStep"))
    return [f"{path}:{n}: error: {msg} (docs/design-system.md, One input per screen)" for n, msg in found]

EMPTY_STATE_RULE = re.compile(r"(?<![\w.])ContentUnavailableView\b")

def empty_state_violations(path, text):
    """Empty states built any other way than EmptyState."""
    code = strip_code(text)
    return [
        f"{path}:{code.count(chr(10), 0, m.start()) + 1}: error: ContentUnavailableView in a screen; empty states "
        "use EmptyState (left-aligned title, one line, ChoiceButton rows) (docs/design-system.md, Empty states)"
        for m in EMPTY_STATE_RULE.finditer(code)
    ]

PRIMARY_STYLE = re.compile(r"\.primaryActionStyle\(\)")
BOTTOM_BAR = re.compile(r"\.(?:bottomAction|tabBottomAction)\s*\{")
HELPER_FUNC = re.compile(r"\bfunc\s+(\w+)")
HELPER_VAR = re.compile(r"\bvar\s+(\w+)\s*:\s*some\s+View\s*\{")
TYPE_DECL = re.compile(r"\b(?:struct|extension|enum|class)\s+(\w+)[^{]*\{")
# Screens allowed to place a primary button outside the bottom bar, by file and type. WelcomeView is
# a fixed screen (no scrolling) whose button stack Spacers already push to the bottom edge.
INLINE_PRIMARY_TYPES = {"AuthViews.swift": {"WelcomeView"}}

def closing_brace(code, open_index):
    """The index of the brace that closes the one at open_index (code is comment- and string-free)."""
    depth = 0
    for i in range(open_index, len(code)):
        if code[i] == "{":
            depth += 1
        elif code[i] == "}":
            depth -= 1
            if depth == 0:
                return i
    return len(code)

def primary_placement_violations(path, text):
    """Primary buttons outside a bottomAction / tabBottomAction closure."""
    code = strip_code(text)
    if not PRIMARY_STYLE.search(code):
        return []
    bars = []
    for m in BOTTOM_BAR.finditer(code):
        bars.append((m.end() - 1, closing_brace(code, m.end() - 1)))
    in_bar = lambda offset: any(s < offset < e for s, e in bars)
    helpers = []  # (name, declaration start, body open, body close)
    for m in HELPER_FUNC.finditer(code):
        # The body opens at the first brace after the parameter list's closing paren.
        paren = code.find("(", m.end())
        if paren < 0:
            continue
        depth, i = 0, paren
        while i < len(code):
            depth += code[i] == "("
            depth -= code[i] == ")"
            if depth == 0:
                break
            i += 1
        body = code.find("{", i)
        if body >= 0:
            helpers.append((m.group(1), m.start(), body, closing_brace(code, body)))
    for m in HELPER_VAR.finditer(code):
        helpers.append((m.group(1), m.start(), m.end() - 1, closing_brace(code, m.end() - 1)))
    types = [(m.group(1), m.end() - 1, closing_brace(code, m.end() - 1)) for m in TYPE_DECL.finditer(code)]
    allowed_types = INLINE_PRIMARY_TYPES.get(os.path.basename(path), set())

    def helper_used_only_in_bars(offset):
        enclosing = [h for h in helpers if h[2] < offset < h[3]]
        if not enclosing:
            return False
        name, decl, body, end = max(enclosing, key=lambda h: h[2])
        uses = [u.start() for u in re.finditer(r"(?<![\w])" + name + r"\b", code) if not decl <= u.start() < body]
        return bool(uses) and all(in_bar(u) for u in uses)

    found = []
    for m in PRIMARY_STYLE.finditer(code):
        offset = m.start()
        if in_bar(offset) or helper_used_only_in_bars(offset):
            continue
        if any(name in allowed_types and s < offset < e for name, s, e in types):
            continue
        found.append(code.count("\n", 0, offset) + 1)
    return [
        f"{path}:{n}: error: primary button outside the bottom bar; put it in .bottomAction {{ }} (sheets, flows) "
        "or .tabBottomAction { } (screens with the tab bar) so it is within thumb reach "
        "(docs/design-system.md, Primary action placement)"
        for n in found
    ]

SHARED_STATE_RULES = [
    ("ProgressView in a screen; use LoadingState", re.compile(r"(?<![\w.])ProgressView\s*\(")),
    ("close button built in a screen; use CloseButton", re.compile(r"role:\s*\.close\b")),
]

SF_SYMBOL_RULE = re.compile(r"\b(?:systemImage|systemName):")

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
            if not in_design_system:
                with open(path, encoding="utf-8") as f:
                    source = f.read()
                    violations.extend(input_violations(path, source))
                    violations.extend(empty_state_violations(path, source))
                    violations.extend(primary_placement_violations(path, source))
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
                    if not (in_design_system and name in HAPTIC_FILES) and SENSORY_FEEDBACK_RULE.search(code):
                        violations.append(
                            f"{path}:{lineno}: error: .sensoryFeedback outside Haptics.swift; play a Haptic "
                            "(money, selection, confirm, failure) with .haptic(...) (docs/design-system.md, Haptics)"
                        )
                    if SF_SYMBOL_RULE.search(code):
                        violations.append(
                            f"{path}:{lineno}: error: SF Symbol; use an IconName from DesignSystem/Icon.swift "
                            "(add glyphs with scripts/sync-icons.sh) (docs/design-system.md, Icons)"
                        )
                    if in_design_system:
                        continue
                    for label, rule in SHARED_STATE_RULES:
                        if rule.search(code):
                            violations.append(
                                f"{path}:{lineno}: error: {label} (docs/design-system.md, Components)"
                            )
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
print("Design rules OK: custom views use tokens, screens leave layout to system containers, colors come from the palette, type comes from Typography, one input per screen, icons are sketchyicons, primary buttons sit in the bottom bar, haptics come from Haptics.swift.")
PY
