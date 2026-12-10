# ANI thalamus, stage 1: one-command install of a local Gemma 3n chat in Podman on Windows 11.
# Uses Podman's Hyper-V machine (NO WSL). Run once in an ELEVATED PowerShell:
#
#   powershell -ExecutionPolicy Bypass -File install.ps1            # Gemma 3n E2B (~3 GB)
#   powershell -ExecutionPolicy Bypass -File install.ps1 -Small     # Gemma 3 1B (~0.8 GB)
#
# Afterwards double-click "ANI Chat" on the desktop (no elevation needed).
param([switch]$Small)
$ErrorActionPreference = "Stop"

$Image  = "ghcr.io/ggml-org/llama.cpp:light-b12921"
$Helper = "docker.io/library/alpine:3.20"
$Volume = "ani-thalamus-models"
if ($Small) {
  $Repo = "unsloth/gemma-3-1b-it-GGUF"; $Rev = "f0b45be0aac41bd6a100a4b5734cad5f67255bfb"
  $File = "gemma-3-1b-it-Q4_K_M.gguf"; $Sha = "8270790f3ab69fdfe860b7b64008d9a19986d8df7e407bb018184caa08798ebd"
  $Name = "Gemma 3 1B (small)"
} else {
  $Repo = "unsloth/gemma-3n-E2B-it-GGUF"; $Rev = "d7bd20d510eff26f3f95260c50f032fee8931a35"
  $File = "gemma-3n-E2B-it-Q4_K_M.gguf"; $Sha = "189d42b4303cb1078ea8d00963f437cd6d884069b7ba2ba80b38cd09585dc415"
  $Name = "Gemma 3n E2B"
}
$Url = "https://huggingface.co/$Repo/resolve/$Rev/$File"
function Say($m) { Write-Host "`n== $m" -ForegroundColor Cyan }

$admin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
  [Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $admin) {
  # Double-clicked without elevation: relaunch this script as Administrator (one UAC prompt) and keep its window open.
  $a = "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`""; if ($Small) { $a += " -Small" }
  $p = Start-Process powershell -Verb RunAs -ArgumentList $a -Wait -PassThru; exit $p.ExitCode
}
# Keep the window open on any error so it can be read.
trap { Write-Host "`nInstall failed: $_" -ForegroundColor Red; Read-Host "Press Enter to close"; exit 1 }

# 1. Hyper-V (Podman's machine runs as a Hyper-V VM; WSL is not used) ---------------------------------------------
$hv = Get-WindowsOptionalFeature -Online -FeatureName Microsoft-Hyper-V-All
if ($hv.State -ne "Enabled") {
  Say "Enabling Hyper-V (needs Windows 11 Pro/Enterprise/Education and a reboot)"
  Enable-WindowsOptionalFeature -Online -FeatureName Microsoft-Hyper-V-All -All -NoRestart | Out-Null
  Write-Host "Reboot, then run this installer again."; exit 2
}
# Let the desktop user start the VM later without elevation.
$me = [Security.Principal.WindowsIdentity]::GetCurrent().Name
$hvAdmins = (New-Object Security.Principal.SecurityIdentifier("S-1-5-32-578")).Translate([Security.Principal.NTAccount]).Value
try { Add-LocalGroupMember -Group ($hvAdmins -split '\\')[-1] -Member $me -ErrorAction Stop } catch { }

# 2. Podman -------------------------------------------------------------------------------------------------------
if (-not (Get-Command podman -ErrorAction SilentlyContinue)) {
  Say "Installing Podman"
  winget install -e --id RedHat.Podman --accept-source-agreements --accept-package-agreements --silent
  $env:Path = [Environment]::GetEnvironmentVariable("Path", "Machine") + ";" + [Environment]::GetEnvironmentVariable("Path", "User")
}
[Environment]::SetEnvironmentVariable("CONTAINERS_MACHINE_PROVIDER", "hyperv", "User")
$env:CONTAINERS_MACHINE_PROVIDER = "hyperv"

podman machine inspect *> $null
if ($LASTEXITCODE -ne 0) {
  Say "Creating the Podman Hyper-V VM (6 GB RAM)"
  podman machine init --memory 6144 --cpus $env:NUMBER_OF_PROCESSORS
}
podman machine start *> $null

# 3. Image + model ------------------------------------------------------------------------------------------------
Say "Pulling $Image"
podman pull -q $Image | Out-Null
Say "Downloading $Name into Podman volume $Volume (resumable)"
Write-Host "Gemma is provided under and subject to the Gemma Terms of Use: https://ai.google.dev/gemma/terms"
podman volume create $Volume *> $null
$sh = "cd /models; [ -f '$File' ] && { echo 'model already present'; exit 0; }; " +
      "n=0; until wget -c -T 60 -O '$File.part' '$Url'; do n=`$((n+1)); [ `$n -ge 30 ] && exit 1; sleep `$((n < 12 ? n * 5 : 60)); done && echo '$Sha  $File.part' | sha256sum -c - && mv '$File.part' '$File'"
podman run --rm -v "${Volume}:/models" $Helper sh -c $sh
if ($LASTEXITCODE -ne 0) { throw "Model download or checksum failed; run the installer again to resume." }

# 4. Launcher + desktop shortcut ----------------------------------------------------------------------------------
$dir = Join-Path $env:LOCALAPPDATA "ani-thalamus"; New-Item -ItemType Directory -Force $dir | Out-Null
$cmd = Join-Path $dir "ani-chat.cmd"
@"
@echo off
set CONTAINERS_MACHINE_PROVIDER=hyperv
podman machine start >nul 2>&1
echo ANI local chat: $Name. Type your message; Ctrl+C to quit.
podman run -it --rm --network none -v ${Volume}:/models:ro $Image -m /models/$File -c 4096 --temp 0.7 %*
"@ | Set-Content -Encoding ASCII $cmd
$lnk = (New-Object -ComObject WScript.Shell).CreateShortcut((Join-Path ([Environment]::GetFolderPath("Desktop")) "ANI Chat.lnk"))
$lnk.TargetPath = $cmd; $lnk.WorkingDirectory = $dir; $lnk.Save()

# 5. Offline self-test --------------------------------------------------------------------------------------------
Say "Self-test (container has no network)"
podman run --rm --network none -v "${Volume}:/models:ro" $Image -m "/models/$File" -c 2048 `
  -p "Reply with the single word: ready" -st -n 8 --temp 0 2>$null | Where-Object { $_.Trim() } | Select-Object -Last 3
Say "Done. Double-click 'ANI Chat' on the desktop, or run $cmd"
