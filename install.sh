#!/bin/sh
# ANI thalamus, stage 1: one-command install of a local Gemma 3n chat in Podman (Linux, Raspberry Pi OS, macOS).
#
#   sh install.sh            # Gemma 3n E2B (about 3 GB download, needs about 4 GB free RAM)
#   sh install.sh --small    # Gemma 3 1B instead, for 4 GB boards such as a Raspberry Pi 4 (4 GB)
#
# After install, open a chat with `ani-chat` (or the "ANI Chat" desktop icon). The chat runs with --network none,
# so it works with the network unplugged.
set -eu

IMAGE="ghcr.io/ggml-org/llama.cpp:light-b12921"   # official llama.cpp CLI image, amd64 + arm64
HELPER="docker.io/library/alpine:3.20"            # only used to download + checksum the model into the volume
VOLUME="ani-thalamus-models"

if [ "${1:-}" = "--small" ]; then
  REPO="unsloth/gemma-3-1b-it-GGUF"; REV="f0b45be0aac41bd6a100a4b5734cad5f67255bfb"
  FILE="gemma-3-1b-it-Q4_K_M.gguf"; SHA="8270790f3ab69fdfe860b7b64008d9a19986d8df7e407bb018184caa08798ebd"
  NAME="Gemma 3 1B (small)"
else
  REPO="unsloth/gemma-3n-E2B-it-GGUF"; REV="d7bd20d510eff26f3f95260c50f032fee8931a35"
  FILE="gemma-3n-E2B-it-Q4_K_M.gguf"; SHA="189d42b4303cb1078ea8d00963f437cd6d884069b7ba2ba80b38cd09585dc415"
  NAME="Gemma 3n E2B"
fi
URL="https://huggingface.co/$REPO/resolve/$REV/$FILE"

say() { printf '\n== %s\n' "$*"; }
OS=$(uname -s)

# 1. Podman ------------------------------------------------------------------------------------------------------
if ! command -v podman >/dev/null 2>&1; then
  say "Installing Podman"
  if [ "$OS" = "Darwin" ]; then
    command -v brew >/dev/null 2>&1 || { echo "Homebrew is needed first: https://brew.sh"; exit 1; }
    brew install podman
  elif command -v apt-get >/dev/null 2>&1; then sudo apt-get update && sudo apt-get install -y podman
  elif command -v dnf >/dev/null 2>&1; then sudo dnf install -y podman
  elif command -v pacman >/dev/null 2>&1; then sudo pacman -S --noconfirm podman
  else echo "Install Podman with your package manager, then run this again."; exit 1
  fi
fi

# Rootless Podman needs a subordinate UID/GID range for this user. Debian/Ubuntu/Fedora add one when the user is
# created; Arch-based distros (Manjaro) do not, and Podman then fails with "no subuid ranges found".
if [ "$OS" = "Linux" ] && ! grep -q "^$(id -un):" /etc/subuid 2>/dev/null; then
  say "Adding a subordinate UID/GID range for $(id -un) (rootless Podman needs it)"
  START=$(awk -F: 'BEGIN{m=100000} {e=$2+$3; if (e>m) m=e} END{print m}' /etc/subuid /etc/subgid 2>/dev/null)
  sudo usermod --add-subuids "$START-$((START + 65535))" --add-subgids "$START-$((START + 65535))" "$(id -un)"
  podman system migrate
fi

# Rootless overlay storage needs Linux 5.13+; older kernels (e.g. vendor ARM boards) need fuse-overlayfs instead.
if [ "$OS" = "Linux" ] && ! command -v fuse-overlayfs >/dev/null 2>&1; then
  KMAJ=$(uname -r | cut -d. -f1); KMIN=$(uname -r | cut -d. -f2)
  if [ "$KMAJ" -lt 5 ] || { [ "$KMAJ" -eq 5 ] && [ "$KMIN" -lt 13 ]; }; then
    say "Installing fuse-overlayfs (kernel $(uname -r) is older than 5.13)"
    if command -v apt-get >/dev/null 2>&1; then sudo apt-get install -y fuse-overlayfs
    elif command -v dnf >/dev/null 2>&1; then sudo dnf install -y fuse-overlayfs
    elif command -v pacman >/dev/null 2>&1; then sudo pacman -S --noconfirm --needed fuse-overlayfs
    fi
    # Storage created before fuse-overlayfs existed is unusable; reset only if Podman cannot start at all.
    podman info >/dev/null 2>&1 || podman system reset -f >/dev/null 2>&1 || true
  fi
fi

# macOS runs containers in a small Linux VM; the default VM is too small for the model.
if [ "$OS" = "Darwin" ]; then
  if ! podman machine inspect >/dev/null 2>&1; then
    say "Creating the Podman VM (6 GB RAM)"
    podman machine init --memory 6144 --cpus "$(sysctl -n hw.ncpu)"
  fi
  podman machine start >/dev/null 2>&1 || true
fi

# 2. Image + model -----------------------------------------------------------------------------------------------
say "Pulling $IMAGE"
podman pull -q "$IMAGE" >/dev/null

say "Downloading $NAME into Podman volume $VOLUME (resumable)"
echo "Gemma is provided under and subject to the Gemma Terms of Use: https://ai.google.dev/gemma/terms"
podman volume create "$VOLUME" >/dev/null 2>&1 || true
podman run --rm -v "$VOLUME:/models" "$HELPER" sh -c "
  cd /models
  [ -f '$FILE' ] && { echo 'model already present'; exit 0; }
  # -T: busybox wget otherwise waits forever on a stalled connection. Resume (-c) on each retry.
  n=0; until wget -c -T 60 -O '$FILE.part' '$URL'; do
    n=\$((n+1)); [ \$n -ge 30 ] && { echo 'download failed after 30 tries; rerun to resume'; exit 1; }
    echo \"download stalled, resuming (try \$n)\"; sleep \$((n < 12 ? n * 5 : 60))
  done
  if [ -n '$SHA' ]; then echo '$SHA  $FILE.part' | sha256sum -c - || { rm -f '$FILE.part'; exit 1; }; fi
  mv '$FILE.part' '$FILE'"

# 3. Launcher + desktop icon -------------------------------------------------------------------------------------
BIN="$HOME/.local/bin"; mkdir -p "$BIN"
cat > "$BIN/ani-chat" <<EOF
#!/bin/sh
# Opens a console chat with the local model. No network inside the container.
[ "\$(uname -s)" = "Darwin" ] && podman machine start >/dev/null 2>&1
echo "ANI local chat: $NAME. Type your message; Ctrl+C to quit."
exec podman run -it --rm --network none -v "$VOLUME:/models:ro" "$IMAGE" \\
  -m "/models/$FILE" -c 4096 --temp 0.7 "\$@"
EOF
chmod +x "$BIN/ani-chat"

if [ "$OS" = "Darwin" ]; then
  printf '#!/bin/sh\nexec "%s"\n' "$BIN/ani-chat" > "$HOME/Desktop/ANI Chat.command"
  chmod +x "$HOME/Desktop/ANI Chat.command"
elif [ -d "$HOME/.local/share" ]; then
  mkdir -p "$HOME/.local/share/applications"
  cat > "$HOME/.local/share/applications/ani-chat.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=ANI Chat
Comment=Local Gemma chat (works offline)
Exec=$BIN/ani-chat
Terminal=true
Icon=utilities-terminal
Categories=Utility;
EOF
  if [ -d "$HOME/Desktop" ]; then
    cp "$HOME/.local/share/applications/ani-chat.desktop" "$HOME/Desktop/"
    chmod +x "$HOME/Desktop/ani-chat.desktop"
    command -v gio >/dev/null 2>&1 && gio set "$HOME/Desktop/ani-chat.desktop" metadata::trusted true 2>/dev/null || true
  fi
fi

# 4. Offline self-test -------------------------------------------------------------------------------------------
say "Self-test (container has no network)"
podman run --rm --network none -v "$VOLUME:/models:ro" "$IMAGE" -m "/models/$FILE" -c 2048 \
  -p "Reply with the single word: ready" -st -n 8 --temp 0 2>/dev/null | grep -v "^[[:space:]]*$" | tail -n 3

say "Done. Open a chat with: ani-chat   (or the ANI Chat icon on the desktop)"
case ":$PATH:" in *":$BIN:"*) ;; *) echo "Note: add $BIN to your PATH, or run $BIN/ani-chat";; esac
