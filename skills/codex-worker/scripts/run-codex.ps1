#Requires -Version 7.0
<#
.SYNOPSIS
    Context-firewall wrapper around local OpenAI Codex CLI (`codex exec` / `codex exec resume`).
.DESCRIPTION
    Feeds a structured task prompt via UTF-8 stdin, captures raw JSONL/stderr logs to temp files,
    extracts session_id, and prints only a compact structured summary to stdout.
#>
[CmdletBinding()]
param(
    [string]$WorkDir = (Get-Location).Path,
    [string]$TaskFile,
    [string]$Prompt,
    [ValidateSet("read-only", "workspace-write", "danger-full-access")]
    [string]$Sandbox = "read-only",
    [ValidateSet("code", "computer-use")]
    [string]$Mode = "code",
    [string]$ResumeSessionId,
    [switch]$Ephemeral,
    [switch]$Worktree,
    [switch]$ReadMemories,
    [string]$Model = $(if ($env:CODEX_WORKER_MODEL) { $env:CODEX_WORKER_MODEL } else { "" }),
    [string]$ReasoningEffort = $(if ($env:CODEX_WORKER_REASONING_EFFORT) { $env:CODEX_WORKER_REASONING_EFFORT } else { "medium" }),
    [string]$OutputDir = $(if ($env:CODEX_WORKER_OUTPUT_DIR) { $env:CODEX_WORKER_OUTPUT_DIR } else { Join-Path ([System.IO.Path]::GetTempPath()) "codex-worker-runs" }),
    [string]$RunName = "task",
    [ValidateRange(0, 86400)]
    [int]$TimeoutSeconds = 600
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

# Force UTF-8 (no BOM) across console and streams
$utf8NoBom = [System.Text.UTF8Encoding]::new($false)
[Console]::InputEncoding = $utf8NoBom
[Console]::OutputEncoding = $utf8NoBom
$OutputEncoding = $utf8NoBom

function Resolve-CodexExecutable {
    $cmdInfo = Get-Command "codex" -ErrorAction SilentlyContinue
    if (-not $cmdInfo) {
        $cmdInfo = Get-Command "codex.cmd" -ErrorAction SilentlyContinue
    }
    if (-not $cmdInfo) {
        throw "Codex CLI ('codex' / 'codex.cmd') not found in PATH."
    }

    $cmdDir = Split-Path -Parent $cmdInfo.Source
    $codexJs = Join-Path $cmdDir "node_modules\@openai\codex\bin\codex.js"
    $nodeCmd = Get-Command "node" -ErrorAction SilentlyContinue

    if ((Test-Path -LiteralPath $codexJs) -and $nodeCmd) {
        return [PSCustomObject]@{
            FilePath   = $nodeCmd.Source
            PrefixArgs = @($codexJs)
        }
    }

    $localCodexExe = Join-Path $cmdDir "codex.exe"
    if (Test-Path -LiteralPath $localCodexExe) {
        return [PSCustomObject]@{
            FilePath   = $localCodexExe
            PrefixArgs = @()
        }
    }

    return [PSCustomObject]@{
        FilePath   = $cmdInfo.Source
        PrefixArgs = @()
    }
}

function Extract-SessionId {
    param(
        [string]$JsonlPath,
        [string]$StderrPath
    )

    if (Test-Path -LiteralPath $JsonlPath) {
        foreach ($line in [System.IO.File]::ReadLines($JsonlPath, $utf8NoBom)) {
            if ([string]::IsNullOrWhiteSpace($line)) { continue }
            $obj = $line | ConvertFrom-Json -ErrorAction SilentlyContinue
            if ($null -ne $obj) {
                foreach ($propName in @("thread_id", "session_id")) {
                    $prop = $obj.PSObject.Properties[$propName]
                    if ($null -ne $prop -and -not [string]::IsNullOrWhiteSpace([string]$prop.Value)) {
                        return [string]$prop.Value
                    }
                }
                if ($null -ne $obj.PSObject.Properties["thread"] -and $null -ne $obj.thread -and
                    $null -ne $obj.thread.PSObject.Properties["id"] -and -not [string]::IsNullOrWhiteSpace([string]$obj.thread.id)) {
                    return [string]$obj.thread.id
                }
                if ($null -ne $obj.PSObject.Properties["session"] -and $null -ne $obj.session -and
                    $null -ne $obj.session.PSObject.Properties["id"] -and -not [string]::IsNullOrWhiteSpace([string]$obj.session.id)) {
                    return [string]$obj.session.id
                }
            }
        }
    }

    $uuidRegex = [regex]'[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}'
    foreach ($path in @($JsonlPath, $StderrPath)) {
        if (Test-Path -LiteralPath $path) {
            $raw = [System.IO.File]::ReadAllText($path, $utf8NoBom)
            $m = $uuidRegex.Match($raw)
            if ($m.Success) {
                return $m.Value
            }
        }
    }
    return ""
}

# 1. Validate WorkDir and task input
if (-not (Test-Path -LiteralPath $WorkDir -PathType Container)) {
    throw "WorkDir does not exist or is not a directory: $WorkDir"
}
$resolvedWorkDir = (Resolve-Path -LiteralPath $WorkDir).Path

$promptText = $null
if (-not [string]::IsNullOrWhiteSpace($TaskFile)) {
    if (-not (Test-Path -LiteralPath $TaskFile -PathType Leaf)) {
        throw "TaskFile not found: $TaskFile"
    }
    $promptText = [System.IO.File]::ReadAllText((Resolve-Path -LiteralPath $TaskFile).Path, $utf8NoBom)
}
elseif (-not [string]::IsNullOrWhiteSpace($Prompt)) {
    $promptText = $Prompt
}
else {
    throw "Either -TaskFile or -Prompt must be provided."
}

if ([string]::IsNullOrWhiteSpace($promptText)) {
    throw "Resolved prompt text is empty."
}

$isResume = -not [string]::IsNullOrWhiteSpace($ResumeSessionId)
if ($IsWindows -and (-not $isResume) -and ($Mode -eq "code")) {
    $forwardWorkDir = $resolvedWorkDir -replace '\\', '/'
    $runtimeNote = (
        "`n---`n" +
        "[Windows Sandbox Runtime Note]`n" +
        '- The default working directory is already set to `{0}`. When invoking `exec`/shell tools, omit `workdir` or use forward-slash paths only (e.g., `{0}`). Never use unescaped single backslashes `\` in JS string literals (they trigger Windows `CreateProcessWithLogonW failed: 267` / `ERROR_DIRECTORY`).'
    ) -f $forwardWorkDir
    $promptText = $promptText.TrimEnd() + "`n" + $runtimeNote
}

# 2. Prepare run output directory and log files
if (-not (Test-Path -LiteralPath $OutputDir)) {
    [void](New-Item -ItemType Directory -Path $OutputDir -Force)
}
$resolvedOutputDir = (Resolve-Path -LiteralPath $OutputDir).Path
$safeRunName = ($RunName -replace '[^a-zA-Z0-9_-]', '-').Trim('-')
if ([string]::IsNullOrWhiteSpace($safeRunName)) { $safeRunName = "task" }
$prefix = "{0}-{1}-{2}" -f (Get-Date -Format "yyyyMMdd-HHmmss"), $safeRunName, ([guid]::NewGuid().ToString("N").Substring(0, 6))

$promptFile  = Join-Path $resolvedOutputDir "$prefix.prompt.md"
$jsonlFile   = Join-Path $resolvedOutputDir "$prefix.jsonl"
$stderrFile  = Join-Path $resolvedOutputDir "$prefix.stderr.log"
$summaryFile = Join-Path $resolvedOutputDir "$prefix.summary.md"

[System.IO.File]::WriteAllText($promptFile, $promptText, $utf8NoBom)

# 3. Resolve CODEX_HOME, executable and build Codex CLI arguments
if ([string]::IsNullOrWhiteSpace($env:CODEX_HOME) -and $IsWindows) {
    $userCodexHome = [Environment]::GetEnvironmentVariable("CODEX_HOME", "User")
    if (-not [string]::IsNullOrWhiteSpace($userCodexHome)) {
        $env:CODEX_HOME = $userCodexHome
    }
}
$userHome = if (-not [string]::IsNullOrWhiteSpace($env:USERPROFILE)) { $env:USERPROFILE } else { $HOME }
$effectiveCodexHome = if (-not [string]::IsNullOrWhiteSpace($env:CODEX_HOME)) { $env:CODEX_HOME } else { Join-Path $userHome ".codex" }

$execInfo = Resolve-CodexExecutable
$codexArgs = [System.Collections.Generic.List[string]]::new()
foreach ($a in $execInfo.PrefixArgs) { $codexArgs.Add($a) }

$codexArgs.Add("exec")
if ($isResume) {
    $codexArgs.Add("resume")
}
$codexArgs.Add("-c")
$codexArgs.Add('approval_policy="never"')
if ($isResume) {
    $codexArgs.Add("-c")
    $codexArgs.Add("sandbox_mode=`"$Sandbox`"")
}
if ($Mode -eq "code") {
    $codexArgs.Add("-c")
    $codexArgs.Add("mcp_servers.node_repl.enabled=false")
    if ($IsWindows) {
        $codexArgs.Add("-c")
        $codexArgs.Add('shell_environment_policy.set.GIT_CONFIG_GLOBAL="NUL"')
        $codexArgs.Add("-c")
        $codexArgs.Add('shell_environment_policy.set.GIT_CONFIG_COUNT="3"')
        $codexArgs.Add("-c")
        $codexArgs.Add('shell_environment_policy.set.GIT_CONFIG_KEY_0="safe.directory"')
        $codexArgs.Add("-c")
        $codexArgs.Add('shell_environment_policy.set.GIT_CONFIG_VALUE_0="*"')
        $codexArgs.Add("-c")
        $codexArgs.Add('shell_environment_policy.set.GIT_CONFIG_KEY_1="core.quotepath"')
        $codexArgs.Add("-c")
        $codexArgs.Add('shell_environment_policy.set.GIT_CONFIG_VALUE_1="false"')
        $codexArgs.Add("-c")
        $codexArgs.Add('shell_environment_policy.set.GIT_CONFIG_KEY_2="core.excludesFile"')
        $codexArgs.Add("-c")
        $codexArgs.Add('shell_environment_policy.set.GIT_CONFIG_VALUE_2=""')
    }
}
if ((-not $isResume) -and (-not $ReadMemories)) {
    $codexArgs.Add("--no-read-memories")
}
if (-not [string]::IsNullOrWhiteSpace($Model)) {
    $codexArgs.Add("-m")
    $codexArgs.Add($Model)
}
if (-not [string]::IsNullOrWhiteSpace($ReasoningEffort)) {
    $codexArgs.Add("--effort")
    $codexArgs.Add($ReasoningEffort)
}
if (-not $isResume) {
    $codexArgs.Add("-s")
    $codexArgs.Add($Sandbox)
    $codexArgs.Add("-C")
    $codexArgs.Add($resolvedWorkDir)
}
if ($Ephemeral) { $codexArgs.Add("--ephemeral") }
if ($Worktree) { $codexArgs.Add("--worktree") }
$codexArgs.Add("--skip-git-repo-check")
$codexArgs.Add("--json")
$codexArgs.Add("-o")
$codexArgs.Add($summaryFile)
if ($isResume) {
    if ($ResumeSessionId -eq "last") {
        $codexArgs.Add("--last")
    }
    else {
        $codexArgs.Add($ResumeSessionId)
    }
}
$codexArgs.Add("-")

# 4. Run Codex child process with UTF-8 pipes and real-time file streaming
if (-not ("CodexStreamPump" -as [type])) {
    Add-Type -TypeDefinition @"
using System.IO;
using System.Threading.Tasks;

public static class CodexStreamPump {
    public static Task PumpAsync(Stream source, string destPath) {
        return Task.Run(() => {
            using (var fs = new FileStream(destPath, FileMode.Create, FileAccess.Write, FileShare.ReadWrite)) {
                var buf = new byte[4096];
                int n;
                while ((n = source.Read(buf, 0, buf.Length)) > 0) {
                    fs.Write(buf, 0, n);
                    fs.Flush();
                }
            }
        });
    }
}
"@
}

$psi = [System.Diagnostics.ProcessStartInfo]::new()
$psi.FileName = $execInfo.FilePath
$psi.WorkingDirectory = $resolvedWorkDir
$psi.UseShellExecute = $false
$psi.CreateNoWindow = $true
$psi.RedirectStandardInput = $true
$psi.RedirectStandardOutput = $true
$psi.RedirectStandardError = $true
$psi.StandardOutputEncoding = $utf8NoBom
$psi.StandardErrorEncoding = $utf8NoBom

foreach ($arg in $codexArgs) {
    $psi.ArgumentList.Add($arg)
}

$proc = [System.Diagnostics.Process]::new()
$proc.StartInfo = $psi

$exitCode = 1
$timedOut = $false
$stdoutTask = $null
$stderrTask = $null
try {
    if (-not $proc.Start()) {
        throw "Failed to start Codex process: $($psi.FileName)"
    }

    # Stream stdout & stderr directly to disk in real time (prevents pipe deadlocks & silent 0B logs)
    $stdoutTask = [CodexStreamPump]::PumpAsync($proc.StandardOutput.BaseStream, $jsonlFile)
    $stderrTask = [CodexStreamPump]::PumpAsync($proc.StandardError.BaseStream, $stderrFile)

    $stdinWriter = [System.IO.StreamWriter]::new($proc.StandardInput.BaseStream, $utf8NoBom)
    $stdinWriter.Write($promptText)
    $stdinWriter.Flush()
    $stdinWriter.Close()

    if ($TimeoutSeconds -gt 0) {
        $exited = $proc.WaitForExit($TimeoutSeconds * 1000)
        if (-not $exited) {
            $timedOut = $true
            try { $proc.Kill($true) } catch { try { $proc.Kill() } catch {} }
            try { [void]$proc.WaitForExit(5000) } catch {}
        }
    }

    if ($timedOut) {
        if ($null -ne $stdoutTask) { try { [void]$stdoutTask.Wait(5000) } catch {} }
        if ($null -ne $stderrTask) { try { [void]$stderrTask.Wait(5000) } catch {} }
        $exitCode = 124
    }
    else {
        # Parameterless WaitForExit ensures redirected output/error streams flush completely
        $proc.WaitForExit()
        if ($null -ne $stdoutTask) { try { [void]$stdoutTask.Wait(10000) } catch {} }
        if ($null -ne $stderrTask) { try { [void]$stderrTask.Wait(10000) } catch {} }
        $exitCode = $proc.ExitCode
    }
}
finally {
    $proc.Dispose()
}

# 5. Extract session_id and emit compact context-firewall output
$sessionId = Extract-SessionId -JsonlPath $jsonlFile -StderrPath $stderrFile

$effectiveModel = if (-not [string]::IsNullOrWhiteSpace($Model)) { $Model } else { "(from config.toml)" }
Write-Output "=== CODEX RUN RESULT ==="
Write-Output "exit_code: $exitCode"
Write-Output "mode: $Mode"
Write-Output "model: $effectiveModel"
if (-not [string]::IsNullOrWhiteSpace($ReasoningEffort)) {
    Write-Output "reasoning_effort: $ReasoningEffort"
}
Write-Output "timeout_seconds: $TimeoutSeconds"
if ($timedOut) {
    Write-Output "timed_out: true"
}
Write-Output "sandbox: $Sandbox"
Write-Output "work_dir: $resolvedWorkDir"
Write-Output "codex_home: $effectiveCodexHome"
Write-Output "session_id: $sessionId"
Write-Output "summary_file: $summaryFile"
Write-Output "jsonl_log: $jsonlFile"
Write-Output "stderr_log: $stderrFile"
Write-Output ""
Write-Output "=== SUMMARY ==="

$hasSummary = $false
if (Test-Path -LiteralPath $summaryFile) {
    $summaryContent = [System.IO.File]::ReadAllText($summaryFile, $utf8NoBom).Trim()
    if (-not [string]::IsNullOrWhiteSpace($summaryContent)) {
        $hasSummary = $true
        if ($summaryContent.Length -gt 6000) {
            Write-Output ($summaryContent.Substring(0, 6000))
            Write-Output ""
            Write-Output "... [truncated to 6000 chars; full summary at $summaryFile]"
        }
        else {
            Write-Output $summaryContent
        }
    }
}

if (-not $hasSummary) {
    Write-Output "(empty summary file)"
}

if ($timedOut) {
    Write-Output ""
    Write-Output "=== TIMEOUT ==="
    Write-Output "Execution exceeded $TimeoutSeconds seconds; the Codex process tree was terminated (exit_code: 124)."
    Write-Output "Partial edits may already exist in $resolvedWorkDir. Inspect 'git status --short' / 'git diff --stat' before retrying or continuing with a scoped brief."
    try {
        $gitCmd = Get-Command "git" -ErrorAction SilentlyContinue
        if ($gitCmd) {
            $insideGit = & $gitCmd.Source -C $resolvedWorkDir rev-parse --is-inside-work-tree 2>$null
            if ($LASTEXITCODE -eq 0 -and "$insideGit".Trim() -eq "true") {
                $gitChanges = @(& $gitCmd.Source -C $resolvedWorkDir status --short 2>$null)
                if ($LASTEXITCODE -eq 0) {
                    if ($gitChanges.Count -gt 0) {
                        Write-Output "--- Detected partial git changes (up to 30 lines) ---"
                        $gitChanges | Select-Object -First 30 | ForEach-Object { Write-Output $_ }
                    }
                    else {
                        Write-Output "(no uncommitted git changes detected)"
                    }
                }
            }
        }
    }
    catch {
        # Best-effort inspection only; never fail output formatting
    }
}

if (($exitCode -ne 0) -or (-not $hasSummary)) {
    Write-Output ""
    Write-Output "=== DIAGNOSTICS (failure or empty summary) ==="
    $count267 = 0
    $agentMessages = [System.Collections.Generic.List[string]]::new()
    if (Test-Path -LiteralPath $jsonlFile) {
        $errorEvents = [System.Collections.Generic.List[string]]::new()
        foreach ($line in [System.IO.File]::ReadLines($jsonlFile, $utf8NoBom)) {
            if ([string]::IsNullOrWhiteSpace($line)) { continue }
            if ($line -match 'CreateProcessWithLogonW failed: 267') { $count267++ }
            $ev = $line | ConvertFrom-Json -ErrorAction SilentlyContinue
            if ($null -ne $ev) {
                $typeProp = $ev.PSObject.Properties["type"]
                $evType = if ($null -ne $typeProp) { [string]$typeProp.Value } else { "" }
                if ($evType -in @("error", "turn.failed", "response.failed")) {
                    $errorEvents.Add($line)
                }
                elseif ($evType -eq "item.completed" -and $null -ne $ev.PSObject.Properties["item"] -and $null -ne $ev.item) {
                    $itemTypeProp = $ev.item.PSObject.Properties["type"]
                    $itemTextProp = $ev.item.PSObject.Properties["text"]
                    if ($null -ne $itemTypeProp -and [string]$itemTypeProp.Value -eq "agent_message" -and $null -ne $itemTextProp) {
                        $msg = ([string]$itemTextProp.Value).Trim()
                        if (-not [string]::IsNullOrWhiteSpace($msg)) {
                            if ($msg.Length -gt 500) { $msg = $msg.Substring(0, 500) + "..." }
                            $agentMessages.Add($msg)
                        }
                    }
                }
            }
        }
        if ($errorEvents.Count -gt 0) {
            Write-Output "--- JSONL Error Events ---"
            $errorEvents | Select-Object -Last 10 | ForEach-Object { Write-Output $_ }
        }
    }

    if (Test-Path -LiteralPath $stderrFile) {
        $stderrLines = [System.IO.File]::ReadAllLines($stderrFile, $utf8NoBom)
        foreach ($sl in $stderrLines) {
            if ($sl -match 'CreateProcessWithLogonW failed: 267') { $count267++ }
        }
        if ($stderrLines.Count -gt 0) {
            Write-Output "--- Stderr (last 30 lines) ---"
            $stderrLines | Select-Object -Last 30 | ForEach-Object { Write-Output $_ }
        }
    }

    if ($count267 -gt 0) {
        Write-Output "--- Windows Sandbox Error 267 Detected ($count267 hits) ---"
        Write-Output "Hint: Detected CreateProcessWithLogonW failed: 267 (ERROR_DIRECTORY). Usually caused by an unescaped single backslash path in the JS exec tool's workdir or an invalid target directory; omit workdir or use forward-slash paths."
    }

    if ($agentMessages.Count -gt 0) {
        Write-Output "--- Last Agent Commentary (up to 2) ---"
        $agentMessages | Select-Object -Last 2 | ForEach-Object { Write-Output $_ }
    }
}

exit $exitCode
