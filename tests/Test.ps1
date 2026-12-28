#requires -Version 7.0
# Offline. No D3DConfig writes, launcher execution or desktop changes.
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '..\src\Launcher.ps1')
. (Join-Path $PSScriptRoot '..\src\Setup.ps1')

function Assert-Arc([bool]$Ok, [string]$Name) {
    if (!$Ok) { throw $Name }
    "PASS $Name"
}

$source = [IO.File]::ReadAllText((Join-Path $PSScriptRoot '..\src\Profile.cs'))
$tests = [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'ProfileTests.cs'))
Add-Type -TypeDefinition ($source + [Environment]::NewLine + $tests)
$testDir = Join-Path ([IO.Path]::GetTempPath()) ("Arc 测试 " + [Guid]::NewGuid().ToString('N'))
$null = [IO.Directory]::CreateDirectory($testDir)
try {
    $game = Join-Path $testDir 'ffxiv_dx11.exe'
    $launcher = Join-Path $testDir 'XIVLauncherCN.exe'
    $link = Join-Path $testDir 'FFXIV ArcFix.lnk'
    [IO.File]::WriteAllText($game, '')
    [IO.File]::WriteAllText($launcher, '')
    [ArcFix.ProfileTests]::Run($game, (Join-Path $testDir 'marker.txt'))
    $running = Get-Process -Id $PID
    Assert-Arc ((Get-ArcProcessId $running.ProcessName @($running.Path)) -gt 0) 'real image path'
    Assert-Arc ((Get-ArcProcessId $running.ProcessName @($game)) -eq 0) 'different path ignored'
    $paths = Get-ArcLauncherPaths $launcher
    Assert-Arc ((Get-ArcLauncherPaths $paths[1])[0] -eq $launcher) 'updater stub and current directory'
    $rejected = $false
    try { Get-ArcPath $launcher @('ffxiv_dx11.exe') } catch { $rejected = $true }
    Assert-Arc $rejected 'wrong file refused'

    foreach ($zh in @($true, $false)) {
        $w = New-ArcWindow $zh
        $w.Content.Measure([Windows.Size]::new(544,[double]::PositiveInfinity))
        $w.Content.Arrange([Windows.Rect]::new(0,0,544,$w.Content.DesiredSize.Height))
        $w.Content.UpdateLayout()
        foreach ($field in 'Game','Launcher','PickGame','PickLauncher','Create','Recover') {
            $control = $w.FindName($field)
            if (!$control.IsEnabled -or $control.ActualWidth -lt 50 -or $control.ActualHeight -lt 30) {
                throw "Check $field"
            }
        }
        $w.Close()
        "PASS setup controls (Chinese = $zh)"
    }

    New-ArcShortcut $game $launcher $testDir
    $item = (New-Object -ComObject WScript.Shell).CreateShortcut($link)
    Assert-Arc ($item.Arguments.Contains('"' + $game + '"') -and $item.Arguments.Contains('"' + $launcher + '"')) 'quoted paths'
    $rejected = $false
    try { New-ArcShortcut $game $launcher $testDir } catch { $rejected = $true }
    Assert-Arc $rejected 'existing shortcut protected'
} finally {
    if ([IO.Path]::GetDirectoryName($testDir) -eq [IO.Path]::GetTempPath().TrimEnd('\') -and
        [IO.Path]::GetFileName($testDir) -match '^Arc 测试 [0-9a-f]{32}$') {
        Remove-Item -LiteralPath $testDir -Recurse -Force
    }
}

function Write-ArcEvent([string]$Text) {}
function Get-ArcProcessId([string]$Name, [string[]]$Paths) {
    if ($Name -eq 'ffxiv_dx11') {
        if ($frame -eq $unreadable) { return -1 }
        if ($frame -ge $enter -and $frame -lt $leave) { return 145 }
    } elseif ($frame -ge $begin -and $frame -lt $end) { return 38 }
    return 0
}
function Start-Sleep([int]$Seconds) {
    $script:frame += $Seconds
    if ($script:frame -gt 4200) { throw 'Infinite wait' }
}
foreach ($case in @(
    @(5,36,40,300,-1,301,'stub gap and game exit'),
    @(4,4000,3601,3900,-1,3901,'long login'),
    @(1,7,5000,5000,-1,16,'login cancelled'),
    @(0,0,5000,5000,-1,39,'launcher failed'),
    @(1,5,4,500,-1,501,'launcher closed while playing'),
    @(1,5,4,500,501,503,'unreadable process delays restore')
)) {
    $script:frame = 0
    $begin,$end,$enter,$leave,$unreadable,$expected,$title = $case
    $result = Wait-ArcSession $game 'XIVLauncherCN' $paths
    Assert-Arc ($frame -eq $expected) $title
}
