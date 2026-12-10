#Requires -Version 7.0
<#
.SYNOPSIS
    Installs or links the codex-orchestrator plugin into Antigravity's plugins directory.
.DESCRIPTION
    Without -Link, copies runtime plugin files (plugin.json, LICENSE, README.md, rules/, skills/)
    into TargetDir. With -Link, creates a directory junction (Windows) or symlink (macOS/Linux)
    pointing to the repository root for local development.
#>
[CmdletBinding()]
param(
    [string]$TargetDir = (Join-Path $HOME ".gemini\config\plugins\codex-orchestrator"),
    [switch]$Link,
    [switch]$Force
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$repoRoot = (Resolve-Path -LiteralPath (Split-Path -Parent $PSScriptRoot)).Path

if (-not (Test-Path -LiteralPath (Join-Path $repoRoot "skills") -PathType Container)) {
    throw "Invalid plugin repository root (missing skills/ directory): $repoRoot"
}

$targetExists = Test-Path -LiteralPath $TargetDir
if (-not $targetExists) {
    $parentCheck = Split-Path -Parent $TargetDir
    if ($parentCheck -and (Test-Path -LiteralPath $parentCheck)) {
        $existingItem = Get-Item -LiteralPath $TargetDir -Force -ErrorAction SilentlyContinue
        if ($null -ne $existingItem) {
            $targetExists = $true
        }
    }
}

if ($targetExists) {
    if (-not $Force) {
        throw "Target directory already exists: $TargetDir. Re-run with -Force to overwrite."
    }
    $existing = Get-Item -LiteralPath $TargetDir -Force
    if ($existing.Attributes -band [System.IO.FileAttributes]::ReparsePoint) {
        $existing.Delete()
    }
    else {
        Remove-Item -LiteralPath $TargetDir -Recurse -Force
    }
}

$targetParent = Split-Path -Parent $TargetDir
if ($targetParent -and -not (Test-Path -LiteralPath $targetParent)) {
    [void](New-Item -ItemType Directory -Path $targetParent -Force)
}

if ($Link) {
    if ($IsWindows) {
        [void](New-Item -ItemType Junction -Path $TargetDir -Target $repoRoot)
    }
    else {
        [void](New-Item -ItemType SymbolicLink -Path $TargetDir -Target $repoRoot)
    }
    Write-Output "Linked codex-orchestrator plugin: $TargetDir -> $repoRoot"
}
else {
    [void](New-Item -ItemType Directory -Path $TargetDir -Force)
    $runtimeItems = @("plugin.json", "LICENSE", "README.md", "rules", "skills")
    foreach ($item in $runtimeItems) {
        $src = Join-Path $repoRoot $item
        if (Test-Path -LiteralPath $src) {
            Copy-Item -LiteralPath $src -Destination (Join-Path $TargetDir $item) -Recurse -Force
        }
    }
    Write-Output "Installed codex-orchestrator plugin to: $TargetDir"
}
