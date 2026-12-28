# FFXIV ArcFix

[English](README.en.md) · [测试记录](docs/testing.md) · [反馈问题](https://github.com/ShinaRera/FFXIV-ArcFix/issues)

给平时用 Intel Arc 跑本地 AI、也想好好打 FF14 的玩家。

如果你在战场里偶尔看到模型被拉成长刺，或复活后大片白光挡住视野，可以试试这个临时办法。ArcFix 在卫月启动前给选中的游戏启用 Windows 的 D3D11On12，退出游戏后自动还原。原来的启动入口会保留。

> **可能掉帧。** 在一台 Arc Pro B65 上，使用同一渲染方案连续玩了两晚，没再遇到原来的花屏。体感帧率略降，仍可玩。没有测量百分比，也没测试同时运行 AI 模型时的表现。其他显卡、驱动和客户端的效果待验证。

<img src="docs/arcfix-zh.png" alt="ArcFix 设置窗口。选择游戏和卫月程序后创建桌面快捷方式，也可还原上次设置。" width="548">

## 使用前

- 先确认从原入口能正常进入游戏。ArcFix 针对间歇性画面错误，无法解决所有启动崩溃或桌面黑屏。
- 需要 Windows x64、[PowerShell 7 x64](https://learn.microsoft.com/en-us/powershell/scripting/install/install-powershell-on-windows)（`pwsh.exe`）和 [Windows 图形工具](https://devblogs.microsoft.com/directx/d3dconfig-a-new-tool-to-manage-directx-control-panel-settings/)（`d3dconfig.exe`）。若缺后者，在 Windows 设置里搜索「可选功能」，添加「图形工具 / Graphics Tools」。
- 已有实战反馈的环境是 Windows 11、Intel Arc Pro B65、驱动 `32.0.101.9175`、国服 DX11 和 XIVLauncherCN。**无需为此特意回退驱动**。国际服 `XIVLauncher.exe` 可选，但尚未实测。
- 关闭游戏、卫月和正在调整 Direct3D 配置的工具。请使用同一个普通 Windows 账户。检查你所在服务器的第三方工具规则后自行决定是否使用。

## 首次设置

1. 从本仓库的 **Code → Download ZIP** 获取源码，解压到之后不会移动的文件夹。也可用 `git clone https://github.com/ShinaRera/FFXIV-ArcFix.git`。不用编译，不用往游戏目录放文件。
2. 双击 **`Setup.cmd`**。在第一栏选游戏目录下的 `game\ffxiv_dx11.exe`，第二栏选平常使用的 `XIVLauncherCN.exe`。确认卫月里的游戏目录和第一栏一致。
3. 点击 **创建桌面快捷方式**。今后从桌面 **FFXIV ArcFix** 启动，照常在卫月登录。每次游戏结束后，如需再次启用，请从这个入口重开。

只想用原来的渲染方式时，退出游戏，等设置还原，再走原来的快捷方式。若要换路径，先移走旧的 `FFXIV ArcFix` 快捷方式，再运行设置。工具不会覆盖同名入口。

## 怎么确认、还原或移除

打开 `%LOCALAPPDATA%\FFXIV-ArcFix\session.log`，正常情况下会依次看到以下事件。

| 记录 | 含义 |
| --- | --- |
| `D3D11On12 enabled` | 已核对应用范围和转换开关 |
| `Game detected` | 已匹配选中的游戏进程路径 |
| `Game exited` | 已检测到游戏退出 |
| `Settings restored` | 已关闭转换，并移除本次登记 |

日志只反映设置和进程状态，无法说明每一帧都正常。游戏运行时请保留后台 PowerShell 进程。取消登录后，完全退出卫月，稍等片刻即可自动还原。

**断电、强制结束进程后**，先退出游戏和卫月，再打开 `Setup.cmd`，点 **还原上次设置**。下次使用新入口时也会先尝试恢复。若提示其他工具改过配置，请保留 `pending.txt`，核对 Direct3D 控制面板里的应用和选项，避免全局重置。

要移除 ArcFix，确认已经还原后，删掉新快捷方式、源码文件夹和可选的 `%LOCALAPPDATA%\FFXIV-ArcFix` 记录目录即可。无需重装游戏或驱动。

## 常见问题

- **启动后没反应**　先双击 `Setup.cmd` 看是否有错误。检查 PowerShell 版本、文件夹是否移动，以及本机脚本策略是否允许执行。不要为了运行此工具关闭系统安全策略。
- **已有 Direct3D 设置**　转换开关由工具列表中的程序共享。列表非空、相关选项非默认或状态不明确时，ArcFix 会拒绝启用。请保留你原有的配置。
- **检测到 DLL 冲突**　游戏目录里有 `winhttp.dll`、`dxgi.dll` 或 `d3d11.dll` 时，工具会停止。先确认它来自哪个插件，按其维护者的说明处理，别直接删文件。
- **掉帧或花屏依旧**　还原后从原入口重开，尽量在相同地点和画质下比较。欢迎在 [Issues](https://github.com/ShinaRera/FFXIV-ArcFix/issues) 留下显卡、驱动、客户端、场景和帧率变化。请隐去账号、角色名、聊天和本机路径。

## 工作原理

ArcFix 使用 [Microsoft 说明的 D3D11On12 开关](https://learn.microsoft.com/en-us/windows/pix/gpu-captures/capture-d3d11-apps)，把选中程序的 D3D11 调用交给 D3D12 路径处理。它通过 `d3dconfig.exe` 登记完整路径、读回核验，再启动卫月。监控脚本跟踪的是目标游戏进程，卫月先退出也没关系。相关社区报告见 [IGCIT #1440](https://github.com/IGCIT/Intel-GPU-Community-Issue-Tracker-IGCIT/issues/1440)。

工具不注入 DLL，不改游戏文件、画质或驱动，不读取登录信息，不上传日志。恢复记录 `pending.txt` 含本机游戏路径。仅在启动前检测到应用列表为空且相关开关处于默认状态时继续，运行期间请勿用其他工具修改该列表。

在源码目录用 PowerShell 7 检查状态或还原，也可直接调用脚本。

```powershell
pwsh -NoProfile -File .\ArcFix.ps1 -Status
pwsh -NoProfile -File .\ArcFix.ps1 -Restore
```

[测试方法与证据边界](docs/testing.md) · [MIT 许可证](LICENSE) · 玩家维护的实验性工具，与游戏、显卡和启动器厂商无隶属关系。
