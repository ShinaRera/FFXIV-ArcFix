#requires -Version 7.0
[CmdletBinding(DefaultParameterSetName='Setup')]
param(
    [Parameter(Mandatory, ParameterSetName='Play')][string]$GamePath,
    [Parameter(Mandatory, ParameterSetName='Play')][string]$LauncherPath,
    [Parameter(Mandatory, ParameterSetName='Status')][switch]$Status,
    [Parameter(Mandatory, ParameterSetName='Restore')][switch]$Restore
)
$ErrorActionPreference = 'Stop'
if (!$IsWindows -or ![Environment]::Is64BitProcess) { throw 'Requires Windows and x64 PowerShell 7.' }
try {
    . (Join-Path $PSScriptRoot 'src\Launcher.ps1')
    switch ($PSCmdlet.ParameterSetName) {
        'Status' {
            Import-ArcCore
            [ArcFix.ShortcutSession]::Status()
            "ArcFix pending = $([IO.File]::Exists($ArcMarker))"
            "D3DConfig available = $([IO.File]::Exists((Join-Path ([Environment]::SystemDirectory) 'd3dconfig.exe')))"
        }
        'Restore' {
            Invoke-ArcSession -RestoreOnly
            'No pending ArcFix session.'
        }
        'Play' {
            Invoke-ArcSession $GamePath $LauncherPath
        }
        'Setup' {
            . (Join-Path $PSScriptRoot 'src\Setup.ps1')
            Show-ArcSetup
        }
    }
} catch {
    $msg = $_.Exception.GetBaseException().Message
    if ($PSCmdlet.ParameterSetName -eq 'Play') {
        Add-Type -AssemblyName PresentationFramework
        $null = [Windows.MessageBox]::Show($msg + [Environment]::NewLine +
            '检查配置或还原 / Check settings or restore via Setup.cmd', 'FFXIV ArcFix', 'OK', 'Warning')
    }
    throw
}
