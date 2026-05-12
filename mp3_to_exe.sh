#!/usr/bin/env bash
# ============================================================
#  mp3_to_exe.sh  —  Bundle an MP3 into a Windows .exe
#
#  Usage:
#    chmod +x mp3_to_exe.sh
#    ./mp3_to_exe.sh "/path/to/audio.mp3"
#
#  Requirements (install once):
#    pip install pyinstaller
#    pip install pygame          # used by the generated player
#
#  Output:
#    dist/<name>.exe   (on Windows)
#    dist/<name>       (on macOS/Linux — run on Windows for .exe)
#
#  NOTE: To produce a true Windows .exe from macOS you have two options:
#    1) Copy this script + your MP3 to a Windows machine and run it there.
#    2) Use the --docker flag (requires Docker Desktop):
#         ./mp3_to_exe.sh "audio.mp3" --docker
# ============================================================

set -euo pipefail

# ── helpers ──────────────────────────────────────────────────
die()  { echo "❌  ERROR: $*" >&2; exit 1; }
info() { echo "ℹ️   $*"; }
ok()   { echo "✅  $*"; }

# ── args ─────────────────────────────────────────────────────
MP3="${1:-}"
USE_DOCKER=false
[[ "${2:-}" == "--docker" ]] && USE_DOCKER=true

[[ -z "$MP3" ]]       && die "No MP3 path provided.\n  Usage: $0 \"/path/to/file.mp3\""
[[ ! -f "$MP3" ]]     && die "File not found: $MP3"
[[ "$MP3" != *.mp3 ]] && die "File does not appear to be an MP3: $MP3"

# ── derived names ─────────────────────────────────────────────
BASENAME="$(basename "$MP3" .mp3)"
# Strip characters that are invalid in Python identifiers / filenames
SAFE_NAME="$(echo "$BASENAME" | tr -cs '[:alnum:]_' '_' | sed 's/^_*//')"
WORK_DIR="$(pwd)/mp3_exe_build_${SAFE_NAME}"
PLAYER_PY="${WORK_DIR}/player.py"

mkdir -p "$WORK_DIR"
info "Working directory: $WORK_DIR"

# ── base64-encode the MP3 ─────────────────────────────────────
info "Encoding MP3 → base64 …"
if command -v base64 &>/dev/null; then
    B64="$(base64 < "$MP3")"
else
    die "base64 utility not found. Install coreutils."
fi
ok "Encoded ${#B64} chars"

# ── generate the self-contained Python player ─────────────────
info "Generating player.py …"
cat > "$PLAYER_PY" << PYEOF
"""
Auto-generated player for: ${BASENAME}.mp3
Built by mp3_to_exe.sh
"""
import base64, os, sys, tempfile

# Embedded MP3 (base64)
_AUDIO_B64 = """${B64}"""

def _extract_and_play():
    data = base64.b64decode(_AUDIO_B64.replace("\\n", ""))
    tmp = tempfile.NamedTemporaryFile(suffix=".mp3", delete=False)
    try:
        tmp.write(data)
        tmp.flush()
        tmp.close()

        # Try pygame first (cross-platform, no extra window)
        try:
            import pygame
            pygame.mixer.init()
            pygame.mixer.music.load(tmp.name)
            pygame.mixer.music.play()
            print(f"Playing: ${BASENAME}.mp3")
            print("Press Ctrl-C to stop.")
            clock = pygame.time.Clock()
            while pygame.mixer.music.get_busy():
                clock.tick(10)
        except ImportError:
            # Fallback: OS default player
            import subprocess, platform
            plat = platform.system()
            if plat == "Windows":
                os.startfile(tmp.name)
                input("Press Enter to exit (file will be removed) …")
            elif plat == "Darwin":
                subprocess.run(["afplay", tmp.name])
            else:
                subprocess.run(["xdg-open", tmp.name])
    finally:
        try:
            os.unlink(tmp.name)
        except OSError:
            pass

if __name__ == "__main__":
    _extract_and_play()
PYEOF
ok "player.py written"

# ── Docker cross-compile path (macOS → Windows .exe) ──────────
if $USE_DOCKER; then
    info "Docker mode: cross-compiling for Windows …"
    command -v docker &>/dev/null || die "Docker not found. Install Docker Desktop."

    docker run --rm \
        -v "${WORK_DIR}:/src" \
        -w /src \
        cdrx/pyinstaller-windows \
        bash -c "pip install pygame pyinstaller && \
                 pyinstaller --onefile --noconsole --name '${SAFE_NAME}' player.py"

    EXE_PATH="${WORK_DIR}/dist/${SAFE_NAME}.exe"
    [[ -f "$EXE_PATH" ]] || die "Build finished but .exe not found at $EXE_PATH"
    ok "Windows .exe created: $EXE_PATH"
    exit 0
fi

# ── Native PyInstaller path ────────────────────────────────────
info "Checking for PyInstaller …"
if ! command -v pyinstaller &>/dev/null; then
    echo ""
    echo "  PyInstaller not found. Install it with:"
    echo "    pip install pyinstaller pygame"
    echo ""
    echo "  Or rerun with --docker to cross-compile for Windows:"
    echo "    $0 \"$MP3\" --docker"
    echo ""
    info "player.py is ready at: $PLAYER_PY"
    info "Run manually once PyInstaller is installed:"
    echo "    cd \"$WORK_DIR\""
    echo "    pyinstaller --onefile --noconsole --name \"${SAFE_NAME}\" player.py"
    exit 1
fi

info "Running PyInstaller …"
cd "$WORK_DIR"
pyinstaller \
    --onefile \
    --noconsole \
    --name "${SAFE_NAME}" \
    player.py

# ── results ───────────────────────────────────────────────────
UNAME="$(uname -s)"
if [[ "$UNAME" == "Darwin" || "$UNAME" == "Linux" ]]; then
    BINARY="${WORK_DIR}/dist/${SAFE_NAME}"
    ok "Binary created (native): $BINARY"
    echo ""
    echo "  ⚠️  This is a macOS/Linux binary, NOT a Windows .exe."
    echo "  To build a real .exe, either:"
    echo "    a) Run this script on a Windows machine, or"
    echo "    b) Rerun with --docker:  $0 \"$MP3\" --docker"
else
    ok "Windows .exe: ${WORK_DIR}/dist/${SAFE_NAME}.exe"
fi
