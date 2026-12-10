# ANI local chat

A small AI model that runs on your own computer and keeps working with the internet unplugged.
 one double-click installs it and opens a chat, one double-click removes it.

It uses [Podman](https://podman.io) to run the official [llama.cpp](https://github.com/ggml-org/llama.cpp)
container with Google's **Gemma 3n E2B** model (or **Gemma 3 1B** on small boards). The chat container has no
network access at all.

## Four steps

1. **Download**: on this page click the green **Code** button, then **Download ZIP**. Unzip it.
2. **Install and run**: in the unzipped folder, double-click **ANI Chat** for your system. The first time it installs
   everything, then opens the chat; after that it just opens the chat.
   - **Linux / Raspberry Pi OS**: `ANI Chat (Linux).sh`, then choose **Run in Terminal**.
     It asks for your password only if Podman has to be installed.
   - **macOS**: `ANI Chat (Mac).command`. The first time, macOS may refuse a file from the internet:
     right-click it, choose **Open**, then **Open** again. Needs [Homebrew](https://brew.sh).
   - **Windows 11** (Pro, Enterprise or Education): `ANI Chat (Windows).cmd`, then **Yes** when Windows asks for
     administrator permission. If Hyper-V was off, it turns it on and asks you to restart; double-click again afterwards.
     Uses Podman's Hyper-V virtual machine, not WSL.

   The first install downloads about 4 GB and can take a while. It ends with a short offline self-test.
   To install without opening the chat, use `Install (Linux).sh`, `Install (Mac).command` or `Install (Windows).cmd`.
3. **Chat**: type a message and press Enter; Ctrl+C quits. Next time, double-click **ANI Chat** again, or the
   **ANI Chat** icon the installer put on your desktop (it only opens the chat), or type `ani-chat` in a terminal.
4. **Delete**: double-click `Uninstall (Linux).sh`, `Uninstall (Mac).command` or `Uninstall (Windows).cmd`.
   It removes the chat, the model and the container image. Podman itself stays.

### From a terminal instead

```sh
curl -fsSL https://raw.githubusercontent.com/phillipabell/ani-local-chat/main/install.sh | sh     # install
ani-chat                                                                                           # run
curl -fsSL https://raw.githubusercontent.com/phillipabell/ani-local-chat/main/uninstall.sh | sh   # delete
```

Options: `install.sh --small` (Gemma 3 1B, for 4 GB boards), `uninstall.sh --purge` (also removes Podman).
Windows: `install.ps1 -Small`, `uninstall.ps1 -Purge`.

## What it installs

| Thing | Where | Removed by uninstall |
|---|---|---|
| Podman | system package manager (Homebrew on macOS, winget on Windows) | only with `--purge` / `-Purge` |
| llama.cpp image `ghcr.io/ggml-org/llama.cpp:light-b12921` (about 0.8 GB) | Podman | yes |
| Model file, checked against its SHA-256 (3 GB, or 0.8 GB small) | Podman volume `ani-thalamus-models` | yes |
| `ani-chat` launcher and desktop icon | `~/.local/bin`, desktop (Windows: `%LOCALAPPDATA%\ani-thalamus`) | yes |
| macOS / Windows: a Podman VM with 6 GB RAM | Podman | only with `--purge` / `-Purge` |

Running the installer again resumes an interrupted download.

## Needs

- About 4 GB free RAM and 5 GB disk (small model: 2 GB RAM, 2 GB disk).
- CPU only; no GPU is used. Speed measured with the default model: about 3 tokens/s on a 4-core Intel N150,
  about 30 tokens/s on an 8-core Ryzen 7. Small model: about 3 tokens/s on a 4 GB RK3399 ARM board.
- Tested on Linux Mint (x86-64) and Manjaro ARM (arm64). Raspberry Pi 4 not yet tested; Raspberry Pi 5 recommended.

## Licences

The scripts are MIT licensed (see `LICENSE`). The model is downloaded from Hugging Face at install time and is
not part of this repository. Gemma is provided under and subject to the
[Gemma Terms of Use](https://ai.google.dev/gemma/terms).
