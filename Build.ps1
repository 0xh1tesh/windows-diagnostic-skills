#Requires -Version 5.1
[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
& "$PSScriptRoot/tests/Package.ps1"
Add-Type -AssemblyName System.IO.Compression.FileSystem
$dist = Join-Path $PSScriptRoot 'dist'
[void][IO.Directory]::CreateDirectory($dist)
$chat = 'windows-pc-diagnostics','quick-start-optimize','pc-apps','pc-crashes','pc-startup','pc-gaming','pc-compare','pc-fix','pc-undo'
$destination = Join-Path $dist 'windows-diagnostic-skills.zip'
$temporary = Join-Path $dist ("{0}.tmp" -f [guid]::NewGuid())
try {
    $archive = [IO.Compression.ZipFile]::Open($temporary, 'Create')
    try {
        foreach ($name in $chat) {
            $folder = (Get-Item -LiteralPath "$PSScriptRoot/skills/$name").FullName
            foreach ($file in Get-ChildItem -LiteralPath $folder -File -Recurse -Force | Sort-Object FullName) {
                $path = $file.FullName.Substring($folder.Length + 1).Replace('\','/')
                [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($archive, $file.FullName, "$name/$path")
            }
        }
    } finally { $archive.Dispose() }
    if ([IO.File]::Exists($destination)) {
        [IO.File]::Replace($temporary, $destination, [NullString]::Value)
    } else {
        [IO.File]::Move($temporary, $destination)
    }
    $hash = (Get-FileHash -LiteralPath $destination -Algorithm SHA256).Hash
    Write-Output "$hash  $destination"
} finally {
    if ([IO.File]::Exists($temporary)) { Remove-Item -LiteralPath $temporary }
}

# Embed the verified bundle for offline, per-user installation.
$compiler = "$env:WINDIR\Microsoft.NET\Framework64\v4.0.30319\csc.exe"
$exe = Join-Path $dist 'WindowsDiagnosticSkills.exe'
& $compiler /nologo /target:winexe /optimize+ /reference:System.IO.Compression.dll "/resource:$destination,skills.zip" "/out:$exe" "$PSScriptRoot\Installer.cs"
if ($LASTEXITCODE) { throw 'Installer compilation failed.' }
Write-Output "$((Get-FileHash $exe -Algorithm SHA256).Hash)  $exe"
