# A packaging guard. These checks do not sandbox the PowerShell interpreter.
$ErrorActionPreference = 'Stop'
$root = Join-Path (Split-Path $PSScriptRoot) 'skills'
$packages = @{
    'windows-pc-diagnostics' = @(
        'SKILL.md','references/evidence.md','references/symptoms.md',
        'scripts/Collect.ps1','scripts/Contract.ps1','scripts/Evidence.ps1','scripts/Findings.ps1',
        'scripts/Inventory.ps1','scripts/Probes.ps1','scripts/Read-Report.ps1','scripts/Runner.ps1',
        'scripts/Sampling.ps1','scripts/Worker.ps1'
    )
    'quick-start-optimize' = @(
        'SKILL.md','agents/openai.yaml','references/agent-guide.md','scripts/Check.ps1','scripts/Guide.ps1',
        'scripts/Result.ps1','scripts/Offer.ps1','scripts/SessionFix.ps1','scripts/Windows.ps1'
    )
}
foreach ($shortcut in 'pc-apps','pc-crashes','pc-startup','pc-gaming','pc-compare','pc-fix','pc-undo') {
    $packages[$shortcut] = @('SKILL.md','agents/openai.yaml')
}
$commands = @()
$defined = @()
foreach ($name in $packages.Keys) {
    $dir = (Get-Item -LiteralPath (Join-Path $root $name)).FullName
    $files = @(Get-ChildItem -LiteralPath $dir -Force -File -Recurse)
    $paths = @($files | ForEach-Object { $_.FullName.Substring($dir.Length + 1).Replace('\','/') })
    if (Compare-Object -ReferenceObject $packages[$name] -DifferenceObject $paths -CaseSensitive) {
        throw "Review unexpected or missing files before distributing $name"
    }
    $entry = Get-Content -LiteralPath (Join-Path $dir 'SKILL.md') -Raw -Encoding UTF8
    if ($entry -cnotmatch "\A---\r?\nname: $name\r?\ndescription: [^\r\n]{1,1024}\r?\n---\r?\n") {
        throw "Invalid skill metadata for $name"
    }
    foreach ($file in $files) {
        if ($file.Extension -eq '.yaml') {
            $metadata = Get-Content -LiteralPath $file.FullName -Raw -Encoding UTF8
            if (!$metadata.Contains('$' + $name + ' ') -or !$entry.Contains("./$name") -or
                $metadata -notmatch 'short_description: "[^"]{25,64}"') { throw "Review chat metadata for $name" }
            continue
        }
        if ($file.Extension -eq '.md') {
            $text = Get-Content -LiteralPath $file.FullName -Raw -Encoding UTF8
            foreach ($link in [regex]::Matches($text,'\]\(([^)#]+)(?:#[^)]*)?\)')) {
                $path = $link.Groups[1].Value
                if ($path -match '^https?://') { continue }
                $full = [IO.Path]::GetFullPath((Join-Path $file.DirectoryName $path))
                if ($full -cnotin $files.FullName) { throw "Unbundled reference in $($file.Name): $path" }
            }
            continue
        }
        $tokens = $null
        $errors = $null
        $ast = [Management.Automation.Language.Parser]::ParseFile($file.FullName,[ref]$tokens,[ref]$errors)
        if ($errors.Count) { throw "Syntax error in $($file.Name)" }
        if ($name -eq 'quick-start-optimize') {
            $ops = $ast.FindAll({param($n) $n -is [Management.Automation.Language.CommandAst]}, $true)
            foreach ($op in $ops) {
                if ($op.GetCommandName() -in 'Read-Host','Start-Process','Invoke-Expression','Invoke-WebRequest','Set-ItemProperty') {
                    throw "Unexpected prompt, execution, network or write command in $($file.Name)"
                }
                if ($file.Name -ne 'SessionFix.ps1' -and ($op.GetCommandName() -eq 'Set-ActivePreference' -or
                    $op.Extent.Text -match '(-Approved\b|-Operation\s+(Apply|Undo)\b)')) {
                    throw 'Only the separate action helper may perform a change'
                }
            }
        }
        if ($name -eq 'windows-pc-diagnostics') {
            $commands += $ast.FindAll({param($n) $n -is [Management.Automation.Language.CommandAst]}, $true)
            $defined += $ast.FindAll({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst]}, $true).Name
        }
    }
}
$reviewed = 'Add-Type','ConvertFrom-Json','ConvertTo-Json','ForEach-Object','Get-CimInstance','Get-Date',
    'Get-ItemPropertyValue','Get-Process','Get-WinEvent','Join-Path','Measure-Object','Select-Object',
    'Sort-Object','Start-Sleep','Where-Object'
foreach ($command in $commands) {
    $verb = $command.GetCommandName()
    if ($verb -and ($verb -in $defined -or $verb -in $reviewed)) { continue }
    $line = $command.Extent.Text
    if ($line -in '& $Match $i','& $Read',"& (Join-Path ([Environment]::SystemDirectory) 'powercfg.exe') /getactivescheme 2>`$null") { continue }
    if ($line -cmatch '^\.\s+"\$PSScriptRoot/[a-zA-Z]+\.ps1"$') { continue }
    throw "Review the new diagnostic command: $line"
}
$manifestPath = Join-Path (Split-Path $PSScriptRoot) 'packaging/antigravity-chat/plugin.json'
$manifest = Get-Content -LiteralPath $manifestPath -Raw -Encoding UTF8 | ConvertFrom-Json
if ($manifest.name -cne 'windows-pc-chat' -or !$manifest.description -or
    $manifest.version -notmatch '^\d+\.\d+\.\d+$' -or
    (Compare-Object @('name','version','description') @($manifest.PSObject.Properties.Name))) {
    throw 'Review unexpected Antigravity plugin metadata'
}
Write-Output 'Chat skill layouts, plugin metadata, local links, syntax and diagnostic commands passed.'
