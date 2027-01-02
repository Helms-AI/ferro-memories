#!/bin/sh
# Deterministic cross-platform verification for FerroMemories.
# Invoked by plugin/vendor.json ("sh ../scripts/verify-crossplatform-ci.sh") from plugin/
# or directly from the repository root.
if [ -n "${BASH_VERSION:-}" ]; then
  set -euo pipefail
else
  set -eu
fi

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
OS_NAME="$(uname -s)"
ARCH_NAME="$(uname -m)"

echo "==> [1/6] Checking SemVer & multi-manifest lockstep..."
VER="$(tr -d '[:space:]' < "$ROOT/VERSION")"
printf '%s\n' "$VER" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+$'
grep -Fq "pub fn ferro_memories_version() -> str { \"$VER\" }" "$ROOT/src/core/version.ferro"
grep -Fq "public static let version: String = \"$VER\"" "$ROOT/hosts/macos-swiftui/Sources/FerroMemoriesKit/Contracts.swift"
grep -Fq "## [$VER]" "$ROOT/CHANGELOG.md"

python3 - "$ROOT" "$VER" <<'PY'
import json
import pathlib
import sys

root = pathlib.Path(sys.argv[1])
ver = sys.argv[2]
plugin_dir = root / "plugin"
json_files = sorted(plugin_dir.rglob("*.json"))
for p in json_files:
    json.loads(p.read_text(encoding="utf-8"))

manifests = [
    plugin_dir / "plugin.json",
    plugin_dir / ".claude-plugin" / "plugin.json",
    plugin_dir / ".codex-plugin" / "plugin.json",
    plugin_dir / ".antigravity-plugin" / "plugin.json",
    plugin_dir / ".cursor-plugin" / "plugin.json",
]
for m in manifests:
    data = json.loads(m.read_text(encoding="utf-8"))
    assert data.get("version") == ver, f"{m}: expected version {ver}, got {data.get('version')}"
    assert data.get("name") == "ferro-memories", f"{m}: expected name ferro-memories, got {data.get('name')}"
print(f"    Validated {len(json_files)} plugin JSON files ({len(manifests)}/{len(manifests)} manifests at {ver}).")
PY

echo "==> [2/6] Checking ferro-memories plugin runtime..."
RUNTIME_WRAPPER="$ROOT/plugin/runtime/ferro-memories"
HAS_COMPILED_RUNTIME=0
if [ "$OS_NAME" = "Darwin" ] && [ "$ARCH_NAME" = "arm64" ] && [ -x "$ROOT/plugin/runtime/ferro-memories-macos-arm64" ]; then
  HAS_COMPILED_RUNTIME=1
elif [ "$OS_NAME" = "Linux" ] && [ "$ARCH_NAME" = "aarch64" ] && [ -x "$ROOT/plugin/runtime/ferro-memories-linux-aarch64" ]; then
  HAS_COMPILED_RUNTIME=1
elif [ -x "$ROOT/hosts/macos-swiftui/.build/release/ferro-memories" ]; then
  HAS_COMPILED_RUNTIME=1
fi

if [ -x "$RUNTIME_WRAPPER" ] && [ "$HAS_COMPILED_RUNTIME" -eq 1 ]; then
  "$RUNTIME_WRAPPER" --version
  LLMS_BYTES="$("$RUNTIME_WRAPPER" help --llms | wc -c | tr -d ' ')"
  echo "    help --llms bytes: $LLMS_BYTES"
  if [ "$LLMS_BYTES" -le 0 ] || [ "$LLMS_BYTES" -ge 2048 ]; then
    echo "ERROR: ferro-memories help --llms size ($LLMS_BYTES) must be between 1 and 2047 bytes" >&2
    exit 1
  fi
  "$RUNTIME_WRAPPER" help --json | python3 -c '
import json, sys
data = json.load(sys.stdin)
sv = data.get("schema_version")
assert sv == 1, f"expected schema_version 1, got {sv}"
print(f"    help --json OK (schema_version={sv})")
'
  printf '%s\n%s\n' \
    '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2024-11-05","capabilities":{},"clientInfo":{"name":"verify-ci","version":"0.1.0"}}}' \
    '{"jsonrpc":"2.0","id":2,"method":"tools/list","params":{}}' \
    | "$RUNTIME_WRAPPER" mcp \
    | python3 -c '
import json, sys
lines = [json.loads(line) for line in sys.stdin if line.strip()]
by_id = {m.get("id"): m for m in lines if isinstance(m, dict)}
assert 1 in by_id and "error" not in by_id[1], f"MCP initialize failed: {by_id.get(1)}"
assert 2 in by_id and "error" not in by_id[2], f"MCP tools/list failed: {by_id.get(2)}"
tools = by_id[2].get("result", {}).get("tools", [])
assert len(tools) >= 20, f"expected >= 20 MCP tools, got {len(tools)}"
print(f"    MCP initialize + tools/list OK ({len(tools)} tools).")
'
else
  echo "    Skipped runtime smoke check (compiled binary not present yet; built by scripts/bundle-macos.sh in CI)."
fi

echo "==> [3/6] Running macOS SwiftUI host tests (swift test)..."
if [ "$OS_NAME" = "Darwin" ] || command -v swift >/dev/null 2>&1; then
  # Swift Build nests resources in each test bundle. Resolve them beside the built executables.
  PACKAGE_RESOURCE_BUNDLE_PATH="$ROOT/hosts/macos-swiftui/.build/debug" \
    swift test -j 2 --package-path "$ROOT/hosts/macos-swiftui"
else
  echo "    Skipped swift test (swift toolchain not available on $OS_NAME)."
fi

echo "==> [4/6] Validating Linux GTK4/Wayland host (py_compile + unittest)..."
python3 -m py_compile "$ROOT"/hosts/linux-gtk4-wayland/*.py "$ROOT"/hosts/linux-gtk4-wayland/tests/*.py
python3 -m unittest discover -s "$ROOT/hosts/linux-gtk4-wayland/tests"
python3 "$ROOT/hosts/linux-gtk4-wayland/ferro_memories_cli.py" help --json >/dev/null
echo "    Linux GTK4/Wayland host validation OK."

echo "==> [5/6] Validating Windows WinUI 3 host..."
WIN_DIR="$ROOT/hosts/windows-winui3"
case "$OS_NAME" in
  MINGW*|MSYS*|CYGWIN*|Windows_NT)
    if command -v dotnet >/dev/null 2>&1; then
      dotnet build "$WIN_DIR/FerroMemories.csproj" --nologo
    else
      echo "    dotnet not installed; running XML and C# delimiter/string validation only."
    fi
    ;;
  *)
    echo "    Skipping dotnet build on $OS_NAME (WinUI 3 requires Windows); running XML and C# validation."
    ;;
esac

python3 - "$WIN_DIR" <<'PY'
import glob
import os
import sys
import xml.etree.ElementTree as ET

win_dir = sys.argv[1]

xml_files = sorted(
    glob.glob(os.path.join(win_dir, "*.csproj"))
    + glob.glob(os.path.join(win_dir, "*.xaml"))
)
if not xml_files:
    sys.exit(f"ERROR: No .csproj or .xaml files found in {win_dir}")

for path in xml_files:
    try:
        ET.parse(path)
    except ET.ParseError as exc:
        sys.exit(f"ERROR: Malformed XML in {path}: {exc}")

cs_files = sorted(glob.glob(os.path.join(win_dir, "*.cs")))
if not cs_files:
    sys.exit(f"ERROR: No .cs files found in {win_dir}")

MATCH = {"}": "{", ")": "(", "]": "["}


def line_col(text: str, pos: int) -> tuple[int, int]:
    line = text.count("\n", 0, pos) + 1
    last_nl = text.rfind("\n", 0, pos)
    col = pos - last_nl
    return line, col


def check_cs(path: str) -> None:
    with open(path, "r", encoding="utf-8") as f:
        src = f.read()
    n = len(src)
    i = 0
    stack: list[tuple[str, int]] = []
    interp_stack: list[tuple[bool, int]] = []

    while i < n:
        ch = src[i]
        nxt = src[i + 1] if i + 1 < n else ""

        if ch == "/" and nxt == "/":
            i += 2
            while i < n and src[i] != "\n":
                i += 1
            continue
        if ch == "/" and nxt == "*":
            start = i
            end = src.find("*/", i + 2)
            if end == -1:
                ln, cl = line_col(src, start)
                sys.exit(f"ERROR: Unclosed block comment in {path}:{ln}:{cl}")
            i = end + 2
            continue

        if (ch == '"' and src.startswith('"""', i)) or (ch == "$" and src.startswith('"""', i + 1)):
            start = i
            if ch == "$":
                i += 1
            ticks = 0
            while i < n and src[i] == '"':
                ticks += 1
                i += 1
            delim = '"' * ticks
            end = src.find(delim, i)
            if end == -1:
                ln, cl = line_col(src, start)
                sys.exit(f"ERROR: Unclosed raw string in {path}:{ln}:{cl}")
            i = end + ticks
            continue

        if src.startswith('$@"', i) or src.startswith('@$"', i):
            start = i
            i += 3
            while i < n:
                if src[i] == '"':
                    if i + 1 < n and src[i + 1] == '"':
                        i += 2
                        continue
                    i += 1
                    break
                if src[i] == "{":
                    if i + 1 < n and src[i + 1] == "{":
                        i += 2
                        continue
                    interp_stack.append((True, len(stack)))
                    stack.append(("{", i))
                    i += 1
                    break
                i += 1
            else:
                ln, cl = line_col(src, start)
                sys.exit(f"ERROR: Unclosed verbatim interpolated string in {path}:{ln}:{cl}")
            continue

        if ch == "@" and nxt == '"':
            start = i
            i += 2
            while i < n:
                if src[i] == '"':
                    if i + 1 < n and src[i + 1] == '"':
                        i += 2
                        continue
                    i += 1
                    break
                i += 1
            else:
                ln, cl = line_col(src, start)
                sys.exit(f"ERROR: Unclosed verbatim string in {path}:{ln}:{cl}")
            continue

        if ch == "$" and nxt == '"':
            start = i
            i += 2
            while i < n:
                if src[i] == "\\":
                    i += 2
                    continue
                if src[i] == '"':
                    i += 1
                    break
                if src[i] == "{":
                    if i + 1 < n and src[i + 1] == "{":
                        i += 2
                        continue
                    interp_stack.append((False, len(stack)))
                    stack.append(("{", i))
                    i += 1
                    break
                if src[i] == "\n":
                    ln, cl = line_col(src, start)
                    sys.exit(f"ERROR: Unterminated interpolated string in {path}:{ln}:{cl}")
                i += 1
            else:
                ln, cl = line_col(src, start)
                sys.exit(f"ERROR: Unclosed interpolated string in {path}:{ln}:{cl}")
            continue

        if ch == '"':
            start = i
            i += 1
            while i < n:
                if src[i] == "\\":
                    i += 2
                    continue
                if src[i] == '"':
                    i += 1
                    break
                if src[i] == "\n":
                    ln, cl = line_col(src, start)
                    sys.exit(f"ERROR: Unterminated string literal in {path}:{ln}:{cl}")
                i += 1
            else:
                ln, cl = line_col(src, start)
                sys.exit(f"ERROR: Unclosed string literal in {path}:{ln}:{cl}")
            continue

        if ch == "'":
            start = i
            i += 1
            if i < n and src[i] == "\\":
                i += 2
            else:
                i += 1
            if i >= n or src[i] != "'":
                end_sq = src.find("'", start + 1)
                if end_sq == -1 or "\n" in src[start:end_sq]:
                    ln, cl = line_col(src, start)
                    sys.exit(f"ERROR: Unclosed char literal in {path}:{ln}:{cl}")
                i = end_sq + 1
            else:
                i += 1
            continue

        if ch == "}" and interp_stack and len(stack) - 1 == interp_stack[-1][1] and stack[-1][0] == "{":
            verbatim, _ = interp_stack.pop()
            stack.pop()
            start = i
            i += 1
            while i < n:
                if verbatim:
                    if src[i] == '"':
                        if i + 1 < n and src[i + 1] == '"':
                            i += 2
                            continue
                        i += 1
                        break
                    if src[i] == "{":
                        if i + 1 < n and src[i + 1] == "{":
                            i += 2
                            continue
                        interp_stack.append((True, len(stack)))
                        stack.append(("{", i))
                        i += 1
                        break
                    i += 1
                else:
                    if src[i] == "\\":
                        i += 2
                        continue
                    if src[i] == '"':
                        i += 1
                        break
                    if src[i] == "{":
                        if i + 1 < n and src[i + 1] == "{":
                            i += 2
                            continue
                        interp_stack.append((False, len(stack)))
                        stack.append(("{", i))
                        i += 1
                        break
                    if src[i] == "\n":
                        ln, cl = line_col(src, start)
                        sys.exit(f"ERROR: Unterminated interpolated string continuation in {path}:{ln}:{cl}")
                    i += 1
            else:
                ln, cl = line_col(src, start)
                sys.exit(f"ERROR: Unclosed interpolated string continuation in {path}:{ln}:{cl}")
            continue

        if ch in "{([":
            stack.append((ch, i))
        elif ch in "})]":
            if not stack or stack[-1][0] != MATCH[ch]:
                ln, cl = line_col(src, i)
                expected = stack[-1][0] if stack else "none"
                sys.exit(f"ERROR: Unmatched '{ch}' (top='{expected}') in {path}:{ln}:{cl}")
            stack.pop()

        i += 1

    if stack:
        ch, pos = stack[-1]
        ln, cl = line_col(src, pos)
        sys.exit(f"ERROR: Unclosed '{ch}' in {path}:{ln}:{cl}")


for cs_path in cs_files:
    check_cs(cs_path)

print(f"    Validated {len(xml_files)} XML files and {len(cs_files)} C# files.")
PY

echo "==> [6/6] Checking pure-Ferro cross-target builds..."
FERRO_COMPILER="${FERRO_BIN:-/Users/ryan/GitHub/helms-ai/ferro/ferro/target/release/ferro}"
if [ -x "$FERRO_COMPILER" ] && [ -f "$ROOT/plugger.lock" ]; then
  mkdir -p "$ROOT/.build"
  LINUX_OUT="$ROOT/.build/ferro-memories-core-linux-aarch64"
  WIN_OUT="$ROOT/.build/ferro-memories-core-windows-x86_64.obj"
  "$FERRO_COMPILER" build --plugger "$ROOT/plugger.lock" --target linux-aarch64 "$ROOT/src/app/main.ferro" -o "$LINUX_OUT"
  "$FERRO_COMPILER" build --plugger "$ROOT/plugger.lock" --target windows-x86_64 "$ROOT/src/app/main.ferro" -o "$WIN_OUT"
  test -s "$LINUX_OUT"
  test -s "$WIN_OUT"
  echo "    Cross-target outputs OK: $(ls -lh "$LINUX_OUT" "$WIN_OUT" | awk '{print $9"="$5}' | tr '\n' ' ')"
else
  echo "    Skipped cross-target build (FERRO_BIN or plugger.lock not present)."
fi

echo "Cross-platform CI verification PASSED."
