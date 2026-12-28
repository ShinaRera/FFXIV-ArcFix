Add-Type -AssemblyName PresentationFramework

function New-ArcShortcut([string]$Game, [string]$Launcher, [string]$Desktop) {
    $Game = Get-ArcPath $Game @('ffxiv_dx11.exe')
    $Launcher = Get-ArcPath $Launcher @('XIVLauncherCN.exe', 'XIVLauncher.exe')
    $dir = [IO.Path]::GetDirectoryName($PSScriptRoot)
    $scriptFile = Join-Path $dir 'ArcFix.ps1'
    $hostExe = Join-Path $PSHOME 'pwsh.exe'
    $aliasPath = Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'Microsoft\WindowsApps\pwsh.exe'
    if ($PSHOME -like '*\WindowsApps\Microsoft.PowerShell*' -and [IO.File]::Exists($aliasPath)) {
        $hostExe = $aliasPath
    }
    $link = Join-Path $Desktop 'FFXIV ArcFix.lnk'
    if (Test-Path -LiteralPath $link) {
        throw '桌面已存在 FFXIV ArcFix，请先改名或移走旧快捷方式。 / Move the existing FFXIV ArcFix shortcut first.'
    }
    $argsText = '-NoLogo -NoProfile -STA -NonInteractive -WindowStyle Hidden -File "{0}" -GamePath "{1}" -LauncherPath "{2}"' -f $scriptFile,$Game,$Launcher
    $shell = New-Object -ComObject WScript.Shell
    $shortcut = $shell.CreateShortcut($link)
    $shortcut.TargetPath = $hostExe
    $shortcut.Arguments = $argsText
    $shortcut.WorkingDirectory = $dir
    $shortcut.IconLocation = "$Game,0"
    $shortcut.Description = 'FFXIV via D3D11On12'
    $shortcut.Save()
    $check = $shell.CreateShortcut($link)
    if ($check.Arguments -cne $argsText -or $check.TargetPath -ne $hostExe) {
        throw '快捷方式核对失败，请勿使用此入口。 / Shortcut verification failed. Do not use this shortcut.'
    }
}

function Select-ArcFile($Window, [string]$Field, [string]$Filter) {
    $picker = [Microsoft.Win32.OpenFileDialog]::new()
    $picker.Filter = $Filter
    if ($picker.ShowDialog($Window)) { $Window.FindName($Field).Text = $picker.FileName }
}

function New-ArcWindow([bool]$Chinese) {
    $xaml = [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'Setup.xaml'))
    $w = [Windows.Markup.XamlReader]::Parse($xaml)
    $w.FindName('Hint').Text = $Chinese ?
        '通过卫月启动游戏，临时启用 D3D11On12。游戏退出后自动还原。' :
        'Launch via XIVLauncher with D3D11On12. Settings are restored on game exit.'
    $w.FindName('GameTitle').Text = $Chinese ? '游戏程序   ·   ffxiv_dx11.exe' : 'Game   ·   ffxiv_dx11.exe'
    $w.FindName('LauncherTitle').Text = $Chinese ? '卫月启动器   ·   XIVLauncherCN.exe 或 XIVLauncher.exe' : 'Launcher   ·   XIVLauncherCN.exe or XIVLauncher.exe'
    $w.FindName('Notice').Text = $Chinese ?
        '实验性方案，可能降低帧率。仅新建桌面快捷方式，原入口保持不变。请将本文件夹保留在当前位置。' :
        'Experimental. Frame rates may drop. Your existing shortcuts stay intact. Keep this folder in place for the new shortcut to work.'
    $w.FindName('PickGame').Content = $w.FindName('PickLauncher').Content = $Chinese ? '浏览…' : 'Browse…'
    $w.FindName('Recover').Content = $Chinese ? '还原上次设置' : 'Recover settings'
    $w.FindName('Create').Content = $Chinese ? '创建桌面快捷方式' : 'Create desktop shortcut'
    return $w
}

function Show-ArcSetup {
    $zh = [Globalization.CultureInfo]::CurrentUICulture.TwoLetterISOLanguageName -eq 'zh'
    $w = New-ArcWindow $zh
    $w.FindName('PickGame').Add_Click({ Select-ArcFile $w Game 'FFXIV|ffxiv_dx11.exe' })
    $w.FindName('PickLauncher').Add_Click({ Select-ArcFile $w Launcher 'XIVLauncher|XIVLauncherCN.exe;XIVLauncher.exe' })
    $w.FindName('Recover').Add_Click({
        try {
            Invoke-ArcSession -RestoreOnly
            $msg = $zh ? '没有待还原的 ArcFix 设置。' : 'No pending ArcFix settings remain.'
            $null = [Windows.MessageBox]::Show($w, $msg, $w.Title)
        } catch { $null = [Windows.MessageBox]::Show($w, $_.Exception.GetBaseException().Message, $w.Title, 'OK', 'Warning') }
    })
    $w.FindName('Create').Add_Click({
        try {
            if (![IO.File]::Exists((Join-Path ([Environment]::SystemDirectory) 'd3dconfig.exe'))) {
                throw '缺少 Windows 图形工具，请参阅 README。 / Install Windows Graphics Tools. See README.'
            }
            New-ArcShortcut $w.FindName('Game').Text $w.FindName('Launcher').Text ([Environment]::GetFolderPath('DesktopDirectory'))
            $msg = $zh ? '已创建「FFXIV ArcFix」。请从桌面新入口启动游戏。' : 'Launch the game from the new FFXIV ArcFix desktop shortcut.'
            $null = [Windows.MessageBox]::Show($w, $msg, $w.Title)
            $w.Close()
        } catch { $null = [Windows.MessageBox]::Show($w, $_.Exception.GetBaseException().Message, $w.Title, 'OK', 'Warning') }
    })
    $null = $w.ShowDialog()
}
