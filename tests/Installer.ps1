# Run after Build.ps1 in a fresh Windows PowerShell process.
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms
$root = Split-Path $PSScriptRoot
[void][Reflection.Assembly]::LoadFile((Join-Path $root 'dist\WindowsDiagnosticSkills.exe'))
$form = [SkillSetup]::CreateWindow()
try {
    $options = @($form.Controls | Where-Object { $_ -is [Windows.Forms.CheckBox] })
    $button = $form.Controls | Where-Object Text -eq Install
    if ($options.Count -ne 3 -or !$button -or $button.Enabled) { throw 'Invalid initial selection' }
    foreach ($option in $options) {
        $option.Checked = $true
        if (!$button.Enabled -or $option.Right -gt $form.ClientSize.Width) { throw "Check option layout: $($option.Text)" }
        $option.Checked = $false
    }
} finally { $form.Dispose() }

$tempRoot = [IO.Path]::GetFullPath([IO.Path]::GetTempPath())
$profileDir = Join-Path $tempRoot ("skills test " + [guid]::NewGuid())
$all = [bool[]]@($true,$true,$true)
try {
    if ([SkillSetup]::Install($profileDir,@($false,$false,$true)) -ne 9) { throw 'Single target' }
    $existing = Join-Path $profileDir '.cursor\skills\pc-apps\SKILL.md'
    $original = [IO.File]::ReadAllBytes($existing)
    [IO.File]::WriteAllText($existing,'custom')
    try {
        [SkillSetup]::Install($profileDir,$all)
        throw 'Expected conflict'
    } catch { if ($_.Exception.Message -notlike '*Existing skill differs*') { throw } }
    if ((Get-Content $existing) -ne 'custom' -or (Test-Path "$profileDir\.agents")) { throw 'Conflict changed files' }
    [IO.File]::WriteAllBytes($existing,$original)
    if ([SkillSetup]::Install($profileDir,$all) -ne 18) { throw 'Multiple targets' }
    if ([SkillSetup]::Install($profileDir,$all) -ne 0) { throw 'Repeat install' }
    foreach ($agent in '.agents','.claude','.cursor') {
        $base = Join-Path $profileDir "$agent\skills"
        $files = @(Get-ChildItem $base -Recurse -File)
        if ($files.Count -ne 28) { throw 'Unexpected file count' }
        foreach ($file in $files) {
            $source = Join-Path "$root\skills" $file.FullName.Substring($base.Length + 1)
            if ((Get-FileHash $source).Hash -ne (Get-FileHash $file.FullName).Hash) { throw $source }
        }
    }
    Write-Output 'Installer controls, selections, conflict protection, repeat install and 84 file checks passed.'
} finally {
    $resolved = [IO.Path]::GetFullPath($profileDir)
    if ($resolved.StartsWith($tempRoot) -and (Split-Path $resolved -Leaf) -match '^skills test [a-f0-9-]{36}$' -and (Test-Path $resolved)) {
        Remove-Item -LiteralPath $resolved -Recurse -Force
    }
}
