# FFXIV ArcFix

[简体中文](README.md) · [Test notes](docs/testing.md) · [Report a problem](https://github.com/ShinaRera/FFXIV-ArcFix/issues)

For Intel Arc owners who run local AI models and play Final Fantasy XIV on the same PC.

Seeing stretched geometry or white flashes after respawning in crowded fights? ArcFix asks Windows to run the selected DX11 client through D3D11On12 before starting XIVLauncher. It restores the graphics settings after the game exits. Your original launcher shortcut stays available.

> **Frame rates may drop.** One Arc Pro B65 player saw no recurrence over two evenings using this approach. FPS felt slightly lower but playable. There was no controlled FPS measurement or test with a concurrent AI workload. Results on other hardware and drivers are unknown.

<img src="docs/arcfix-en.png" width="548" alt="Select the game and launcher paths, then create a desktop shortcut. A separate button recovers interrupted sessions.">

## Requirements

- Your game should already launch normally. This workaround targets intermittent rendering glitches. A startup crash or black desktop needs separate investigation.
- Windows x64, [PowerShell 7 x64](https://learn.microsoft.com/en-us/powershell/scripting/install/install-powershell-on-windows) (`pwsh.exe`) and [Windows Graphics Tools](https://devblogs.microsoft.com/directx/d3dconfig-a-new-tool-to-manage-directx-control-panel-settings/) (`d3dconfig.exe`). If the last component is missing, search Windows Settings for **Optional features** and add **Graphics Tools**.
- Gameplay was observed on Windows 11 with an Intel Arc Pro B65, driver `32.0.101.9175` and the Chinese DX11 client through XIVLauncherCN. No driver downgrade is required by ArcFix. The global `XIVLauncher.exe` option is untested.
- Close the game, launcher and Direct3D configuration tools first. Run everything as the same ordinary Windows user. Check the rules for third-party tools on your service before use.

## Setup

1. Use **Code → Download ZIP** on GitHub and extract the source to a permanent folder, or run `git clone https://github.com/ShinaRera/FFXIV-ArcFix.git`. No separate build step is needed.
2. Double-click **`Setup.cmd`**. Select **`game\ffxiv_dx11.exe`** and the **`XIVLauncherCN.exe`** or **`XIVLauncher.exe`** you normally use. Check that your launcher points to the selected installation.
3. Choose **Create desktop shortcut**. Start each session from **FFXIV ArcFix** and sign in as usual. Keep the background PowerShell process running. If you cancel login, fully quit XIVLauncher to trigger cleanup.

To play without the workaround, wait for restoration and use your original shortcut. To change paths, first move the old ArcFix shortcut, then run setup again. Setup refuses to overwrite an existing shortcut.

## Verify and recover

Check `%LOCALAPPDATA%\FFXIV-ArcFix\session.log`. A normal session records `D3D11On12 enabled`, `Game detected`, `Game exited` and `Settings restored`. This confirms configuration and process tracking. It cannot establish graphics correctness for every frame.

If Windows or the helper stops unexpectedly, close the game and launcher, run `Setup.cmd` and choose **Recover settings**. The shortcut also attempts recovery before starting a new session. Keep `pending.txt` until recovery completes. It contains the local game path. If another tool changed the profile, check Direct3D Control Panel before proceeding. Avoid global resets.

To uninstall, confirm restoration, then remove the new shortcut, source folder and optionally `%LOCALAPPDATA%\FFXIV-ArcFix`. You can also check or recover from the repository in PowerShell 7.

```powershell
pwsh -NoProfile -File .\ArcFix.ps1 -Status
pwsh -NoProfile -File .\ArcFix.ps1 -Restore
```

## Troubleshooting

- **No launch** — Run `Setup.cmd` again and check PowerShell availability, script policy and paths. Keep your system security policies intact.
- **Existing settings** — D3DConfig shares flags across registered applications. ArcFix requires an empty list and default relevant flags. Do not edit the list while playing.
- **Conflicting DLL** — ArcFix stops when it finds `winhttp.dll`, `dxgi.dll` or `d3d11.dll` next to the game. Identify the owner and follow its documentation before changing anything.
- **Glitches or poor performance** — Restore, relaunch from your usual shortcut and compare in the same scene. [Reports](https://github.com/ShinaRera/FFXIV-ArcFix/issues) with GPU, driver, client, scene and approximate FPS are welcome. Remove account details, character names, chat and local paths.

## How it works

ArcFix registers one full path with `d3dconfig.exe` and verifies [Microsoft’s D3D11On12 setting](https://learn.microsoft.com/en-us/windows/pix/gpu-captures/capture-d3d11-apps) before launching. It tracks the game even if the launcher exits first. See [IGCIT #1440](https://github.com/IGCIT/Intel-GPU-Community-Issue-Tracker-IGCIT/issues/1440) for related reports.

ArcFix does not inject DLLs, edit game files or graphics presets, change drivers, read credentials or upload logs. This independent experiment has no affiliation with the game, graphics or launcher vendors.

[Testing and limitations](docs/testing.md) · [MIT License](LICENSE)
