[CmdletBinding()]
param(
    [switch]$InstallPythonDeps,
    [switch]$InstallMcpTools,
    [switch]$InstallSkill,
    [switch]$ForceConfig
)

$ErrorActionPreference = "Stop"

$ProjectRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot "..")).Path

$dirs = @(
    "01_origin_images",
    "02_extracted_data\csv_for_origin",
    "02_extracted_data\digitized_from_plots\debug_overlays",
    "04_figures_origin\emf",
    "04_figures_origin\png",
    "04_figures_origin\reports",
    "05_visio_diagrams\json",
    "05_visio_diagrams\vsdx",
    "05_visio_diagrams\emf",
    "05_visio_diagrams\check_png",
    "05_visio_diagrams\exports",
    "visio"
)
foreach ($dir in $dirs) {
    New-Item -ItemType Directory -Force -Path (Join-Path $ProjectRoot $dir) | Out-Null
}

if ($InstallPythonDeps) {
    $requirements = Join-Path $ProjectRoot "requirements.txt"
    if (-not (Test-Path -LiteralPath $requirements)) {
        throw "requirements.txt not found: $requirements"
    }
    & python -m pip install -r $requirements
}

if ($InstallMcpTools) {
    $toolDirs = @(
        (Join-Path $ProjectRoot "originlab-mcp"),
        (Join-Path $ProjectRoot "Office-Visio-MCP-Server")
    )
    foreach ($toolDir in $toolDirs) {
        if (-not (Test-Path -LiteralPath (Join-Path $toolDir "pyproject.toml"))) {
            Write-Warning "Skipping MCP tool without pyproject.toml: $toolDir"
            continue
        }
        Push-Location $toolDir
        try {
            if (-not (Test-Path -LiteralPath ".venv\Scripts\python.exe")) {
                & python -m venv .venv
            }
            & .\.venv\Scripts\python.exe -m pip install --upgrade pip
            & .\.venv\Scripts\python.exe -m pip install -e .
        }
        finally {
            Pop-Location
        }
    }
}

$codexDir = Join-Path $ProjectRoot ".codex"
New-Item -ItemType Directory -Force -Path $codexDir | Out-Null
$configPath = Join-Path $codexDir "config.json"
$config = [ordered]@{
    mcpServers = [ordered]@{
        originlab = [ordered]@{
            command = (Join-Path $ProjectRoot "originlab-mcp\.venv\Scripts\originlab-mcp.exe")
        }
        visio_server = [ordered]@{
            command = (Join-Path $ProjectRoot "Office-Visio-MCP-Server\.venv\Scripts\visio_mcp_server.exe")
        }
    }
}
if ($ForceConfig -or -not (Test-Path -LiteralPath $configPath)) {
    $config | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $configPath -Encoding UTF8
    Write-Host "Wrote Codex MCP config: $configPath"
}
else {
    Write-Host "Codex MCP config exists; use -ForceConfig to overwrite: $configPath"
}

if ($InstallSkill) {
    $skillSource = Join-Path $ProjectRoot "skills\origin-figure-export"
    if (-not (Test-Path -LiteralPath (Join-Path $skillSource "SKILL.md"))) {
        throw "Project skill not found: $skillSource"
    }
    $codexHome = if ($env:CODEX_HOME) { $env:CODEX_HOME } else { Join-Path $HOME ".codex" }
    $skillTarget = Join-Path $codexHome "skills\origin-figure-export"
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $skillTarget) | Out-Null
    if (Test-Path -LiteralPath $skillTarget) {
        Copy-Item -Path (Join-Path $skillSource "*") -Destination $skillTarget -Recurse -Force
    }
    else {
        Copy-Item -LiteralPath $skillSource -Destination (Split-Path -Parent $skillTarget) -Recurse -Force
    }
    Write-Host "Installed project skill: $skillTarget"
}

Write-Host "Setup complete: $ProjectRoot"
