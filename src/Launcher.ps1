# Loaded by ArcFix.ps1 and the offline tests. No launcher command lines or credentials.
$ArcState = Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'FFXIV-ArcFix'
$ArcMarker = Join-Path $ArcState 'pending.txt'

function Write-ArcEvent([string]$Text) {
    try {
        $log = Join-Path $ArcState 'session.log'
        if ([IO.File]::Exists($log) -and ([IO.FileInfo]$log).Length -gt 128KB) {
            [IO.File]::Move($log, "$log.previous", $true)
        }
        [IO.File]::AppendAllText($log, "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')  $Text" + [Environment]::NewLine)
    } catch { } # A log failure must not block cleanup.
}

function Import-ArcCore {
    if (!('ArcFix.ShortcutSession' -as [type])) {
        Add-Type -TypeDefinition ([IO.File]::ReadAllText((Join-Path $PSScriptRoot 'Profile.cs')))
    }
}

function Get-ArcPath([string]$Path, [string[]]$Names, [switch]$AllowMissing) {
    if (![IO.Path]::IsPathFullyQualified($Path) -or $Path -notmatch '^[a-z]:\\' -or
        $Path -match '["\x00-\x1f]' -or [IO.Path]::GetFileName($Path) -notin $Names) {
        throw "请选择完整的本地文件路径 / Select a local file ($($Names -join ', '))"
    }
    $full = [IO.Path]::GetFullPath($Path)
    if (!$AllowMissing -and ![IO.File]::Exists($full)) { throw "找不到文件 / File missing ($full)" }
    return $full
}

function Get-ArcLauncherPaths([string]$Launcher) {
    $dir = [IO.Path]::GetDirectoryName($Launcher)
    $name = [IO.Path]::GetFileName($Launcher)
    if ([IO.Path]::GetFileName($dir) -eq 'current') { $dir = [IO.Path]::GetDirectoryName($dir) }
    # Accept both the updater stub and its current version, in this installation only.
    return @((Join-Path $dir $name), (Join-Path $dir "current\$name"))
}

function Get-ArcProcessId([string]$Name, [string[]]$Paths) {
    $uncertain = $false
    foreach ($p in [Diagnostics.Process]::GetProcessesByName($Name)) {
        try {
            $full = $p.MainModule.FileName
            if ($full -and $full -in $Paths) { return $p.Id }
            if (!$full -and !$p.HasExited) { $uncertain = $true }
        } catch {
            try { if (!$p.HasExited) { $uncertain = $true } } catch { $uncertain = $true }
        } finally { $p.Dispose() }
    }
    if ($uncertain) { return -1 }
    return 0
}

function Start-ArcLauncher([string]$Launcher) {
    $info = [Diagnostics.ProcessStartInfo]::new()
    $info.FileName = $Launcher
    $info.WorkingDirectory = [IO.Path]::GetDirectoryName($Launcher)
    $info.UseShellExecute = $true
    $app = [Diagnostics.Process]::Start($info)
    if ($null -ne $app) { $app.Dispose() }
}

function Wait-ArcSession([string]$Game, [string]$LauncherName, [string[]]$LauncherPaths) {
    $seen = 0
    $miss = 0
    $grace = 40
    while ($true) {
        $current = Get-ArcProcessId 'ffxiv_dx11' @($Game)
        if ($current -gt 0) {
            if ($seen -ne $current) { Write-ArcEvent 'Game detected'; $seen = $current }
            $miss = 0
        } elseif ($current -lt 0) {
            # Access denied is not evidence that the game has exited.
            $miss = 0
        } elseif ($seen -gt 0) {
            if (++$miss -ge 2) { return 'Game exited' }
        } elseif ((Get-ArcProcessId $LauncherName $LauncherPaths) -ne 0) {
            $grace = 10
            $miss = 0
        } elseif (++$miss -ge $grace) {
            return 'Launcher closed or game not detected'
        }
        Start-Sleep -Seconds 1
    }
}

function Restore-ArcPending {
    if (![IO.File]::Exists($ArcMarker)) { return }
    $previous = Get-ArcPath ([IO.File]::ReadAllText($ArcMarker)) @('ffxiv_dx11.exe') -AllowMissing
    if ((Get-ArcProcessId 'ffxiv_dx11' @($previous)) -ne 0) {
        throw '请先退出上次的游戏 / Close the previous game first.'
    }
    [ArcFix.ShortcutSession]::new($previous, $ArcMarker).Restore()
    Write-ArcEvent 'Recovered previous session'
}

function Invoke-ArcSession([string]$Game, [string]$Launcher, [switch]$RestoreOnly) {
    Import-ArcCore
    $mutex = [Threading.Mutex]::new($false, 'Local\FFXIV-ArcFix-v1')
    $owned = $false
    try {
        try { $owned = $mutex.WaitOne(0) } catch [Threading.AbandonedMutexException] { $owned = $true }
        if (!$owned) { throw '已有联动在运行 / ArcFix is already running.' }
        Restore-ArcPending
        if ($RestoreOnly) { return }

        $Game = Get-ArcPath $Game @('ffxiv_dx11.exe')
        $Launcher = Get-ArcPath $Launcher @('XIVLauncherCN.exe', 'XIVLauncher.exe')
        $name = [IO.Path]::GetFileNameWithoutExtension($Launcher)
        $paths = Get-ArcLauncherPaths $Launcher
        if ((Get-ArcProcessId 'ffxiv_dx11' @($Game)) -ne 0 -or (Get-ArcProcessId $name $paths) -ne 0) {
            throw '请先退出游戏和卫月 / Close FFXIV and XIVLauncher first.'
        }
        $scope = [ArcFix.ShortcutSession]::new($Game, $ArcMarker)
        $scope.Enable()
        try {
            Write-ArcEvent 'D3D11On12 enabled'
            Start-ArcLauncher $Launcher
            Write-ArcEvent (Wait-ArcSession $Game $name $paths)
        } finally {
            $scope.Restore()
            Write-ArcEvent 'Settings restored'
        }
    } finally {
        if ($owned) { $mutex.ReleaseMutex() }
        $mutex.Dispose()
    }
}
