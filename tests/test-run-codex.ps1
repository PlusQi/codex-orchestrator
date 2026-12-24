#Requires -Version 7.0
<#
.SYNOPSIS
    Offline test suite for codex-orchestrator scripts (run-codex.ps1, run-codex.sh, install.ps1, install.sh).
#>
[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$utf8NoBom = [System.Text.UTF8Encoding]::new($false)
[Console]::OutputEncoding = $utf8NoBom
$OutputEncoding = $utf8NoBom

$repoRoot = (Resolve-Path -LiteralPath (Split-Path -Parent $PSScriptRoot)).Path
$runCodexPs1 = Join-Path $repoRoot "skills\codex-worker\scripts\run-codex.ps1"
$runCodexSh = Join-Path $repoRoot "skills\codex-worker\scripts\run-codex.sh"
$installPs1 = Join-Path $repoRoot "scripts\install.ps1"

$tempRoot = Join-Path ([System.IO.Path]::GetTempPath()) ("codex-orch-test-" + [guid]::NewGuid().ToString("N").Substring(0, 8))
$mockBinDir = Join-Path $tempRoot "mock-bin"
$workDir = Join-Path $tempRoot "work"
$outBaseDir = Join-Path $tempRoot "runs"
$mockStateDir = Join-Path $tempRoot "mock-state"

[void](New-Item -ItemType Directory -Path $mockBinDir, $workDir, $outBaseDir, $mockStateDir -Force)

$script:TotalTests = 0
$script:PassedTests = 0
$script:SkippedNotes = [System.Collections.Generic.List[string]]::new()

function Assert-True {
    param(
        [bool]$Condition,
        [string]$Message
    )
    if (-not $Condition) {
        throw "Assertion failed: $Message"
    }
}

function Assert-Equal {
    param(
        $Expected,
        $Actual,
        [string]$Message
    )
    if ($Expected -ne $Actual) {
        throw "Assertion failed ($Message): expected '$Expected', got '$Actual'"
    }
}

function Assert-Contains {
    param(
        [string]$Haystack,
        [string]$Needle,
        [string]$Message
    )
    if (-not $Haystack.Contains($Needle)) {
        throw "Assertion failed ($Message): expected text to contain '$Needle'"
    }
}

function Assert-NotContains {
    param(
        [string]$Haystack,
        [string]$Needle,
        [string]$Message
    )
    if ($Haystack.Contains($Needle)) {
        throw "Assertion failed ($Message): expected text NOT to contain '$Needle'"
    }
}

function Run-TestCase {
    param(
        [string]$Name,
        [scriptblock]$Body
    )
    $script:TotalTests++
    Write-Host "[RUN ] $Name"
    & $Body
    $script:PassedTests++
    Write-Host "[PASS] $Name"
}

function Reset-MockEnv {
    $env:MOCK_CODEX_LOG_ARGS = Join-Path $mockStateDir "last-args.json"
    $env:MOCK_CODEX_LOG_STDIN = Join-Path $mockStateDir "last-stdin.txt"
    $env:MOCK_CODEX_JSONL = '{"type":"thread.started","thread_id":"11111111-2222-3333-4444-555555555555"}'
    $env:MOCK_CODEX_SUMMARY = "Mock summary complete."
    $env:MOCK_CODEX_STDERR = ""
    $env:MOCK_CODEX_EXIT_CODE = "0"
    $env:MOCK_CODEX_SLEEP_SECONDS = ""
    Remove-Item -LiteralPath $env:MOCK_CODEX_LOG_ARGS, $env:MOCK_CODEX_LOG_STDIN -Force -ErrorAction SilentlyContinue
}

function Find-BashExecutable {
    $bashExe = $null
    if ($IsWindows) {
        $gitCmd = Get-Command "git" -ErrorAction SilentlyContinue
        if ($gitCmd) {
            $gitRoot = Split-Path -Parent (Split-Path -Parent $gitCmd.Source)
            $candidate = Join-Path $gitRoot "bin\bash.exe"
            if (Test-Path -LiteralPath $candidate -PathType Leaf) {
                $bashExe = $candidate
            }
        }
    }
    if (-not $bashExe) {
        $bashCmd = Get-Command "bash" -ErrorAction SilentlyContinue
        if ($bashCmd) {
            # Verify bash is functional (guards against unconfigured WSL shim on Windows)
            & $bashCmd.Source -c "exit 0" *> $null
            if ($LASTEXITCODE -eq 0) {
                $bashExe = $bashCmd.Source
            }
        }
    }
    return $bashExe
}

function Invoke-RunCodex {
    param(
        [string[]]$Arguments
    )
    $output = & pwsh -NoProfile -File $runCodexPs1 @Arguments 2>&1
    $code = $LASTEXITCODE
    return [PSCustomObject]@{
        ExitCode = $code
        Output   = ($output | Out-String)
    }
}

try {
    # Create mock codex shim (cross-platform: codex.cmd on Windows, codex on POSIX)
    $mockPs1Path = Join-Path $mockBinDir "mock-codex.ps1"
    $mockPs1Content = @'
$utf8NoBom = [System.Text.UTF8Encoding]::new($false)
$rawArgs = [string[]]@($args)

$summaryOutPath = $null
for ($i = 0; $i -lt $rawArgs.Count; $i++) {
    if ($rawArgs[$i] -eq "-o" -and ($i + 1) -lt $rawArgs.Count) {
        $summaryOutPath = $rawArgs[$i + 1]
    }
}

$stdinStream = [Console]::OpenStandardInput()
$reader = [System.IO.StreamReader]::new($stdinStream, $utf8NoBom)
$stdinText = $reader.ReadToEnd()
$reader.Dispose()

if ($env:MOCK_CODEX_LOG_ARGS) {
    $jsonArgs = ConvertTo-Json -InputObject $rawArgs -Compress
    [System.IO.File]::WriteAllText($env:MOCK_CODEX_LOG_ARGS, $jsonArgs, $utf8NoBom)
}
if ($env:MOCK_CODEX_LOG_STDIN) {
    [System.IO.File]::WriteAllText($env:MOCK_CODEX_LOG_STDIN, $stdinText, $utf8NoBom)
}

if ($summaryOutPath -and $null -ne $env:MOCK_CODEX_SUMMARY) {
    [System.IO.File]::WriteAllText($summaryOutPath, $env:MOCK_CODEX_SUMMARY, $utf8NoBom)
}

if (-not [string]::IsNullOrEmpty($env:MOCK_CODEX_JSONL)) {
    [Console]::OutputEncoding = $utf8NoBom
    [Console]::Out.WriteLine($env:MOCK_CODEX_JSONL)
    [Console]::Out.Flush()
}

if (-not [string]::IsNullOrEmpty($env:MOCK_CODEX_SLEEP_SECONDS)) {
    Start-Sleep -Seconds ([int]$env:MOCK_CODEX_SLEEP_SECONDS)
}

if (-not [string]::IsNullOrEmpty($env:MOCK_CODEX_STDERR)) {
    [Console]::Error.WriteLine($env:MOCK_CODEX_STDERR)
}

$code = 0
if ($env:MOCK_CODEX_EXIT_CODE) {
    $code = [int]$env:MOCK_CODEX_EXIT_CODE
}
exit $code
'@
    [System.IO.File]::WriteAllText($mockPs1Path, $mockPs1Content, $utf8NoBom)

    if ($IsWindows) {
        $mockCmdPath = Join-Path $mockBinDir "codex.cmd"
        $mockCmdContent = "@echo off`r`npwsh -NoProfile -File `"%~dp0mock-codex.ps1`" %*`r`nexit /b %ERRORLEVEL%`r`n"
        [System.IO.File]::WriteAllText($mockCmdPath, $mockCmdContent, [System.Text.Encoding]::ASCII)
    }
    else {
        $mockShPath = Join-Path $mockBinDir "codex"
        $mockShContent = "#!/usr/bin/env bash`nexec pwsh -NoProfile -File `"`$(dirname `"`$0`")/mock-codex.ps1`" `"`$@`"`n"
        [System.IO.File]::WriteAllText($mockShPath, $mockShContent, $utf8NoBom)
        & chmod +x $mockShPath
    }

    $origPath = $env:PATH
    $origModel = $env:CODEX_WORKER_MODEL
    $origEffort = $env:CODEX_WORKER_REASONING_EFFORT
    $origOutDir = $env:CODEX_WORKER_OUTPUT_DIR
    $origCodexHome = $env:CODEX_HOME

    $env:PATH = "$mockBinDir$([System.IO.Path]::PathSeparator)$origPath"

    # (a) code mode arg assembly + env var defaults
    Run-TestCase "(a) code mode arg assembly and CODEX_WORKER_* env var defaults" {
        Reset-MockEnv
        $env:CODEX_WORKER_MODEL = "env-test-model"
        $env:CODEX_WORKER_REASONING_EFFORT = "medium"
        $env:CODEX_WORKER_OUTPUT_DIR = $outBaseDir
        $env:CODEX_HOME = Join-Path $tempRoot "custom-codex-home"

        $res1 = Invoke-RunCodex -Arguments @(
            "-WorkDir", $workDir,
            "-Prompt", "Inspect codebase",
            "-Sandbox", "read-only",
            "-Mode", "code",
            "-Ephemeral",
            "-Worktree",
            "-RunName", "unit_a1"
        )
        Assert-Equal 0 $res1.ExitCode "run-codex exit code"
        $logged1 = @(ConvertFrom-Json ([System.IO.File]::ReadAllText($env:MOCK_CODEX_LOG_ARGS, $utf8NoBom)))
        Assert-Equal "exec" $logged1[0] "first arg exec"
        Assert-True ($logged1 -contains "mcp_servers.node_repl.enabled=false") "code mode disables node_repl"
        Assert-True ($logged1 -contains "read-only") "read-only sandbox passed"
        Assert-True ($logged1 -contains "--ephemeral") "--ephemeral passed"
        Assert-True ($logged1 -contains "--worktree") "--worktree passed"
        Assert-True ($logged1 -contains "env-test-model") "CODEX_WORKER_MODEL default used"
        $effortIdx1 = [Array]::IndexOf($logged1, "--effort")
        Assert-True ($effortIdx1 -ge 0 -and ($effortIdx1 + 1) -lt $logged1.Count -and $logged1[$effortIdx1 + 1] -eq "medium") "CODEX_WORKER_REASONING_EFFORT passed via --effort medium"
        Assert-NotContains ($logged1 -join " ") "model_reasoning_effort" "deprecated model_reasoning_effort not passed"
        Assert-True ($logged1 -contains "--no-read-memories") "--no-read-memories passed by default on fresh exec"
        if ($IsWindows) {
            Assert-True ($logged1 -contains 'shell_environment_policy.set.GIT_CONFIG_GLOBAL="NUL"') "Windows code mode sets GIT_CONFIG_GLOBAL=NUL"
            Assert-True ($logged1 -contains 'shell_environment_policy.set.GIT_CONFIG_COUNT="3"') "Windows code mode sets GIT_CONFIG_COUNT=3"
            Assert-True ($logged1 -contains 'shell_environment_policy.set.GIT_CONFIG_KEY_0="safe.directory"') "Windows code mode sets GIT_CONFIG_KEY_0"
            Assert-True ($logged1 -contains 'shell_environment_policy.set.GIT_CONFIG_VALUE_0="*"') "Windows code mode sets GIT_CONFIG_VALUE_0"
            Assert-True ($logged1 -contains 'shell_environment_policy.set.GIT_CONFIG_KEY_1="core.quotepath"') "Windows code mode sets GIT_CONFIG_KEY_1"
            Assert-True ($logged1 -contains 'shell_environment_policy.set.GIT_CONFIG_VALUE_1="false"') "Windows code mode sets GIT_CONFIG_VALUE_1"
            Assert-True ($logged1 -contains 'shell_environment_policy.set.GIT_CONFIG_KEY_2="core.excludesFile"') "Windows code mode sets GIT_CONFIG_KEY_2"
            Assert-True ($logged1 -contains 'shell_environment_policy.set.GIT_CONFIG_VALUE_2=""') "Windows code mode sets GIT_CONFIG_VALUE_2 empty string"
        }
        Assert-Contains $res1.Output "model: env-test-model" "stdout prints model"
        Assert-Contains $res1.Output "reasoning_effort: medium" "stdout prints reasoning_effort"
        Assert-Contains $res1.Output "codex_home: $($env:CODEX_HOME)" "stdout prints codex_home"

        # Explicit overrides + workspace-write + -ReadMemories
        Reset-MockEnv
        Remove-Item Env:CODEX_WORKER_MODEL -ErrorAction SilentlyContinue
        Remove-Item Env:CODEX_WORKER_REASONING_EFFORT -ErrorAction SilentlyContinue
        $res2 = Invoke-RunCodex -Arguments @(
            "-WorkDir", $workDir,
            "-Prompt", "Write code",
            "-Sandbox", "workspace-write",
            "-Mode", "code",
            "-Model", "explicit-model",
            "-ReasoningEffort", "high",
            "-ReadMemories",
            "-RunName", "unit_a2"
        )
        Assert-Equal 0 $res2.ExitCode "explicit override exit code"
        $logged2 = @(ConvertFrom-Json ([System.IO.File]::ReadAllText($env:MOCK_CODEX_LOG_ARGS, $utf8NoBom)))
        Assert-True ($logged2 -contains "workspace-write") "workspace-write passed"
        Assert-True ($logged2 -contains "explicit-model") "explicit model passed"
        $effortIdx2 = [Array]::IndexOf($logged2, "--effort")
        Assert-True ($effortIdx2 -ge 0 -and ($effortIdx2 + 1) -lt $logged2.Count -and $logged2[$effortIdx2 + 1] -eq "high") "explicit reasoning effort passed via --effort high"
        Assert-NotContains ($logged2 -join " ") "model_reasoning_effort" "deprecated model_reasoning_effort not passed on override"
        Assert-NotContains ($logged2 -join " ") "--no-read-memories" "-ReadMemories omits --no-read-memories"
        Assert-NotContains ($logged2 -join " ") "--ephemeral" "no --ephemeral when omitted"
        Assert-NotContains ($logged2 -join " ") "--worktree" "no --worktree when omitted"

        # Empty model falls back to (from config.toml); ReasoningEffort defaults to medium
        Reset-MockEnv
        $res3 = Invoke-RunCodex -Arguments @(
            "-WorkDir", $workDir,
            "-Prompt", "Default model check",
            "-RunName", "unit_a3"
        )
        Assert-Equal 0 $res3.ExitCode "default config model exit code"
        $logged3 = @(ConvertFrom-Json ([System.IO.File]::ReadAllText($env:MOCK_CODEX_LOG_ARGS, $utf8NoBom)))
        $effortIdx3 = [Array]::IndexOf($logged3, "--effort")
        Assert-True ($effortIdx3 -ge 0 -and ($effortIdx3 + 1) -lt $logged3.Count -and $logged3[$effortIdx3 + 1] -eq "medium") "default reasoning effort is --effort medium"
        Assert-Contains $res3.Output "model: (from config.toml)" "empty model displays config.toml fallback"
        Assert-Contains $res3.Output "reasoning_effort: medium" "default reasoning effort printed"
        Assert-Contains $res3.Output "timeout_seconds: 600" "default timeout_seconds printed"

        # Explicit empty ReasoningEffort omits --effort to inherit config.toml
        Reset-MockEnv
        $res4 = Invoke-RunCodex -Arguments @(
            "-WorkDir", $workDir,
            "-Prompt", "Inherit config reasoning effort",
            "-ReasoningEffort", "",
            "-RunName", "unit_a4"
        )
        Assert-Equal 0 $res4.ExitCode "empty reasoning effort exit code"
        $logged4 = @(ConvertFrom-Json ([System.IO.File]::ReadAllText($env:MOCK_CODEX_LOG_ARGS, $utf8NoBom)))
        Assert-NotContains ($logged4 -join " ") "--effort" "empty reasoning effort omits --effort flag"
        Assert-NotContains ($logged4 -join " ") "model_reasoning_effort" "empty reasoning effort omits model_reasoning_effort flag"
        Assert-NotContains $res4.Output "reasoning_effort:" "empty reasoning effort omitted from stdout"
    }

    # (b) computer-use mode keeps node_repl and skips code-mode Git overrides/runtime note
    Run-TestCase "(b) computer-use mode preserves node_repl" {
        Reset-MockEnv
        $env:CODEX_WORKER_OUTPUT_DIR = $outBaseDir
        $res = Invoke-RunCodex -Arguments @(
            "-WorkDir", $workDir,
            "-Prompt", "Click desktop button",
            "-Sandbox", "workspace-write",
            "-Mode", "computer-use",
            "-RunName", "unit_b"
        )
        Assert-Equal 0 $res.ExitCode "computer-use exit code"
        $logged = @(ConvertFrom-Json ([System.IO.File]::ReadAllText($env:MOCK_CODEX_LOG_ARGS, $utf8NoBom)))
        $receivedCuaStdin = [System.IO.File]::ReadAllText($env:MOCK_CODEX_LOG_STDIN, $utf8NoBom)
        Assert-True (-not ($logged -contains "mcp_servers.node_repl.enabled=false")) "computer-use must NOT disable node_repl"
        Assert-NotContains ($logged -join " ") "GIT_CONFIG_GLOBAL" "computer-use must NOT inject GIT_CONFIG_GLOBAL"
        Assert-NotContains $receivedCuaStdin "[Windows Sandbox Runtime Note]" "computer-use must NOT append Windows Sandbox Runtime Note"
        Assert-Contains $res.Output "mode: computer-use" "stdout reports computer-use mode"
    }

    # (c) exec resume with UUID and with last
    Run-TestCase "(c) exec resume with UUID and last" {
        Reset-MockEnv
        $env:CODEX_WORKER_OUTPUT_DIR = $outBaseDir
        $uuid = "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee"
        $resUuid = Invoke-RunCodex -Arguments @(
            "-WorkDir", $workDir,
            "-Prompt", "Continue with UUID",
            "-Sandbox", "workspace-write",
            "-ResumeSessionId", $uuid,
            "-RunName", "unit_c1"
        )
        Assert-Equal 0 $resUuid.ExitCode "resume UUID exit code"
        $loggedUuid = @(ConvertFrom-Json ([System.IO.File]::ReadAllText($env:MOCK_CODEX_LOG_ARGS, $utf8NoBom)))
        $receivedResumeStdin = [System.IO.File]::ReadAllText($env:MOCK_CODEX_LOG_STDIN, $utf8NoBom)
        Assert-Equal "exec" $loggedUuid[0] "resume arg 0 is exec"
        Assert-Equal "resume" $loggedUuid[1] "resume arg 1 is resume"
        Assert-True ($loggedUuid -contains 'sandbox_mode="workspace-write"') "resume sets sandbox_mode"
        $resumeEffortIdx = [Array]::IndexOf($loggedUuid, "--effort")
        Assert-True ($resumeEffortIdx -ge 0 -and ($resumeEffortIdx + 1) -lt $loggedUuid.Count -and $loggedUuid[$resumeEffortIdx + 1] -eq "medium") "resume passes --effort medium"
        Assert-NotContains ($loggedUuid -join " ") "--no-read-memories" "resume must NOT pass --no-read-memories"
        Assert-NotContains $receivedResumeStdin "[Windows Sandbox Runtime Note]" "resume must NOT append Windows Sandbox Runtime Note"
        if ($IsWindows) {
            Assert-True ($loggedUuid -contains 'shell_environment_policy.set.GIT_CONFIG_GLOBAL="NUL"') "Windows resume code mode sets GIT_CONFIG_GLOBAL=NUL"
        }
        Assert-Equal $uuid $loggedUuid[$loggedUuid.Count - 2] "resume passes UUID before -"
        Assert-Equal "-" $loggedUuid[$loggedUuid.Count - 1] "resume ends with -"

        Reset-MockEnv
        $resLast = Invoke-RunCodex -Arguments @(
            "-WorkDir", $workDir,
            "-Prompt", "Continue last",
            "-ResumeSessionId", "last",
            "-RunName", "unit_c2"
        )
        Assert-Equal 0 $resLast.ExitCode "resume last exit code"
        $loggedLast = @(ConvertFrom-Json ([System.IO.File]::ReadAllText($env:MOCK_CODEX_LOG_ARGS, $utf8NoBom)))
        Assert-Equal "--last" $loggedLast[$loggedLast.Count - 2] "resume last passes --last before -"
        Assert-Equal "-" $loggedLast[$loggedLast.Count - 1] "resume last ends with -"
    }

    # (d) UTF-8 Chinese stdin prompt, session_id extraction, summary output, >6000 char truncation
    Run-TestCase "(d) UTF-8 Chinese stdin, session_id extraction, summary truncation >6000 chars" {
        Reset-MockEnv
        $env:CODEX_WORKER_OUTPUT_DIR = $outBaseDir
        $taskFile = Join-Path $tempRoot "task-cn.md"
        $cnPrompt = "## 目标与背景`n请检查中文 UTF-8 编码与日志隔离是否正常。"
        [System.IO.File]::WriteAllText($taskFile, $cnPrompt, $utf8NoBom)

        $longSummary = ("中文总结片段A-" * 800) # > 6000 chars
        $expectedSid = "99999999-8888-7777-6666-555555555555"
        $env:MOCK_CODEX_JSONL = "{`"type`":`"session.started`",`"session`":{`"id`":`"$expectedSid`"}}"
        $env:MOCK_CODEX_SUMMARY = $longSummary

        $res = Invoke-RunCodex -Arguments @(
            "-WorkDir", $workDir,
            "-TaskFile", $taskFile,
            "-RunName", "unit_d"
        )
        Assert-Equal 0 $res.ExitCode "UTF-8 run exit code"
        $receivedStdin = [System.IO.File]::ReadAllText($env:MOCK_CODEX_LOG_STDIN, $utf8NoBom)
        Assert-Contains $receivedStdin $cnPrompt "UTF-8 Chinese prompt preserved via stdin"
        if ($IsWindows) {
            $expectedForwardWorkDir = (Resolve-Path -LiteralPath $workDir).Path -replace '\\', '/'
            Assert-Contains $receivedStdin "[Windows Sandbox Runtime Note]" "Windows code mode appends runtime note"
            Assert-Contains $receivedStdin $expectedForwardWorkDir "runtime note expands forward-slash workDir"
            Assert-NotContains $receivedStdin '$forwardWorkDir' "runtime note must NOT contain literal variable name"
        }
        Assert-Contains $res.Output "session_id: $expectedSid" "nested session.id extracted"
        Assert-Contains $res.Output "... [truncated to 6000 chars; full summary at " "summary truncated at 6000 chars"
    }

    # (e) Non-zero exit code + empty summary diagnostics output (incl. 267 hit count & agent commentary)
    Run-TestCase "(e) non-zero exit code and empty summary diagnostics" {
        Reset-MockEnv
        $env:CODEX_WORKER_OUTPUT_DIR = $outBaseDir
        $env:MOCK_CODEX_EXIT_CODE = "2"
        $env:MOCK_CODEX_SUMMARY = ""
        $longMsg3 = ("LONG_MSG_3_" + ("x" * 520))
        $jsonlLines = @(
            '{"type":"item.completed","item":{"type":"agent_message","text":"FIRST_COMMENTARY_OMITTED"}}',
            '{"type":"item.completed","item":{"type":"agent_message","text":"SECOND_COMMENTARY_KEPT"}}',
            ('{"type":"item.completed","item":{"type":"agent_message","text":"' + $longMsg3 + '"}}'),
            '{"type":"error","message":"CreateProcessWithLogonW failed: 267 (ERROR_DIRECTORY)"}',
            '{"type":"turn.failed","message":"simulated failure"}'
        )
        $env:MOCK_CODEX_JSONL = ($jsonlLines -join "`n")
        $env:MOCK_CODEX_STDERR = "mock stderr line 1`nCreateProcessWithLogonW failed: 267`nmock stderr line 2"

        $res = Invoke-RunCodex -Arguments @(
            "-WorkDir", $workDir,
            "-Prompt", "Trigger failure",
            "-RunName", "unit_e"
        )
        Assert-Equal 2 $res.ExitCode "non-zero exit code propagated"
        Assert-Contains $res.Output "(empty summary file)" "empty summary marker printed"
        Assert-Contains $res.Output "=== DIAGNOSTICS (failure or empty summary) ===" "diagnostics header printed"
        Assert-Contains $res.Output "--- JSONL Error Events ---" "JSONL error events section printed"
        Assert-Contains $res.Output '"type":"turn.failed"' "error event included"
        Assert-Contains $res.Output "--- Stderr (last 30 lines) ---" "stderr section printed"
        Assert-Contains $res.Output "mock stderr line 2" "stderr line included"
        Assert-Contains $res.Output "--- Windows Sandbox Error 267 Detected (2 hits) ---" "267 hit count printed"
        Assert-Contains $res.Output "--- Last Agent Commentary (up to 2) ---" "agent commentary section printed"
        Assert-NotContains $res.Output "FIRST_COMMENTARY_OMITTED" "only last 2 agent messages printed"
        Assert-Contains $res.Output "SECOND_COMMENTARY_KEPT" "second agent message printed"
        Assert-Contains $res.Output ($longMsg3.Substring(0, 500) + "...") "long third agent message truncated to 500 chars"
    }

    # (e2) TimeoutSeconds enforcement + real-time JSONL streaming before kill
    Run-TestCase "(e2) TimeoutSeconds terminates slow process with exit code 124 and streams jsonl" {
        Reset-MockEnv
        $env:CODEX_WORKER_OUTPUT_DIR = $outBaseDir
        $env:MOCK_CODEX_JSONL = '{"type":"thread.started","thread_id":"33333333-4444-5555-6666-777777777777","marker":"STREAMED_BEFORE_TIMEOUT"}'
        $env:MOCK_CODEX_SLEEP_SECONDS = "10"
        $env:MOCK_CODEX_SUMMARY = ""

        $res = Invoke-RunCodex -Arguments @(
            "-WorkDir", $workDir,
            "-Prompt", "Slow task",
            "-TimeoutSeconds", "2",
            "-RunName", "unit_timeout"
        )
        Assert-Equal 124 $res.ExitCode "timeout returns exit code 124"
        Assert-Contains $res.Output "timeout_seconds: 2" "stdout prints timeout_seconds"
        Assert-Contains $res.Output "timed_out: true" "stdout prints timed_out flag"
        Assert-Contains $res.Output "=== TIMEOUT ===" "stdout prints TIMEOUT section"
        $jsonlMatch = [regex]::Match($res.Output, '(?m)^jsonl_log:\s*(.+)$')
        Assert-True $jsonlMatch.Success "jsonl_log path printed on timeout"
        $timeoutJsonlPath = $jsonlMatch.Groups[1].Value.Trim()
        Assert-True (Test-Path -LiteralPath $timeoutJsonlPath -PathType Leaf) "timeout jsonl log exists"
        $timeoutJsonlText = [System.IO.File]::ReadAllText($timeoutJsonlPath, $utf8NoBom)
        Assert-Contains $timeoutJsonlText "STREAMED_BEFORE_TIMEOUT" "jsonl streamed to disk before timeout kill"
    }

    # (f) scripts/install.ps1 copy mode, refuse overwrite without -Force, overwrite with -Force
    Run-TestCase "(f) install.ps1 copy mode and -Force overwrite protection" {
        $installTarget = Join-Path $tempRoot "plugin-install-target"

        # Initial copy install
        $out1 = & pwsh -NoProfile -File $installPs1 -TargetDir $installTarget 2>&1
        Assert-Equal 0 $LASTEXITCODE "initial install.ps1 exit code"
        Assert-True (Test-Path -LiteralPath (Join-Path $installTarget "skills\codex-worker\scripts\run-codex.ps1") -PathType Leaf) "run-codex.ps1 copied"
        Assert-True (Test-Path -LiteralPath (Join-Path $installTarget "skills\codex-worker\scripts\run-codex.sh") -PathType Leaf) "run-codex.sh copied"

        # Plant stale marker to verify -Force cleans and replaces target
        $staleMarker = Join-Path $installTarget "stale-marker.txt"
        [System.IO.File]::WriteAllText($staleMarker, "stale", $utf8NoBom)

        # Refuse overwrite without -Force
        $errOut = & pwsh -NoProfile -File $installPs1 -TargetDir $installTarget 2>&1
        Assert-True ($LASTEXITCODE -ne 0) "install.ps1 refuses overwrite without -Force"
        Assert-True (Test-Path -LiteralPath $staleMarker) "stale marker untouched when overwrite refused"

        # Overwrite with -Force
        $out2 = & pwsh -NoProfile -File $installPs1 -TargetDir $installTarget -Force 2>&1
        Assert-Equal 0 $LASTEXITCODE "install.ps1 -Force exit code"
        Assert-True (-not (Test-Path -LiteralPath $staleMarker)) "stale marker removed on -Force overwrite"
        Assert-True (Test-Path -LiteralPath (Join-Path $installTarget "skills\codex-worker\scripts\run-codex.ps1") -PathType Leaf) "run-codex.ps1 present after -Force"
    }

    # (g) PowerShell AST parse check, LF-only check on .sh, and bash -n syntax check
    Run-TestCase "(g) PowerShell AST parse, LF-only .sh check, and bash -n syntax check" {
        $ps1Files = Get-ChildItem -LiteralPath $repoRoot -Recurse -Filter "*.ps1" -File
        Assert-True ($ps1Files.Count -ge 3) "found .ps1 files in repo"
        foreach ($f in $ps1Files) {
            $tokens = $null
            $errors = $null
            [void][System.Management.Automation.Language.Parser]::ParseFile($f.FullName, [ref]$tokens, [ref]$errors)
            Assert-Equal 0 $errors.Count "PowerShell AST parse errors in $($f.Name)"
        }

        $shFiles = Get-ChildItem -LiteralPath $repoRoot -Recurse -Filter "*.sh" -File
        Assert-True ($shFiles.Count -ge 2) "found .sh files in repo"
        foreach ($f in $shFiles) {
            $raw = [System.IO.File]::ReadAllText($f.FullName)
            Assert-True (-not $raw.Contains("`r")) "LF-only (no CR) in $($f.Name)"
        }

        # Discover bash cleanly without hardcoded paths
        $bashExe = Find-BashExecutable

        if ($bashExe) {
            foreach ($f in $shFiles) {
                & $bashExe -n $f.FullName
                Assert-Equal 0 $LASTEXITCODE "bash -n syntax check passed for $($f.Name)"
            }
        }
        else {
            $script:SkippedNotes.Add("bash -n syntax check skipped (no functional bash executable found)")
            Write-Host "[SKIP] bash -n syntax check (no functional bash found)"
        }
    }

    # (h) run-codex.sh parity: default medium effort, empty effort inherit, BSD-safe trim, --timeout-seconds 124
    Run-TestCase "(h) run-codex.sh parity (defaults, empty effort inherit, BSD-safe trim, --timeout-seconds 124)" {
        $bashExe = Find-BashExecutable
        if (-not $bashExe) {
            $script:SkippedNotes.Add("run-codex.sh parity test skipped (no functional bash executable found)")
            Write-Host "[SKIP] run-codex.sh parity test (no functional bash found)"
            return
        }

        $mockShBinDir = Join-Path $tempRoot "mock-sh-bin"
        [void](New-Item -ItemType Directory -Path $mockShBinDir -Force)
        $mockShCodex = Join-Path $mockShBinDir "codex"
        $mockShContent = @'
#!/usr/bin/env bash
set -euo pipefail
out_path=""
prev=""
if [[ -n "${MOCK_SH_ARGS_FILE:-}" ]]; then
    : > "$MOCK_SH_ARGS_FILE"
fi
for arg in "$@"; do
    if [[ -n "${MOCK_SH_ARGS_FILE:-}" ]]; then
        printf '%s\n' "$arg" >> "$MOCK_SH_ARGS_FILE"
    fi
    if [[ "$prev" == "-o" ]]; then
        out_path="$arg"
    fi
    prev="$arg"
done
# Drain stdin
cat >/dev/null || true
if [[ -n "$out_path" && -n "${MOCK_SH_SUMMARY+x}" ]]; then
    printf '%s' "$MOCK_SH_SUMMARY" > "$out_path"
fi
if [[ -n "${MOCK_SH_SLEEP:-}" ]]; then
    sleep "$MOCK_SH_SLEEP"
fi
if [[ -n "${MOCK_SH_JSONL:-}" ]]; then
    printf '%s\n' "$MOCK_SH_JSONL"
fi
exit "${MOCK_SH_EXIT:-0}"
'@ -replace "`r`n", "`n"
        [System.IO.File]::WriteAllText($mockShCodex, $mockShContent, $utf8NoBom)
        & $bashExe -c 'chmod +x "$1"' -- $mockShCodex
        Assert-Equal 0 $LASTEXITCODE "chmod +x mock bash codex"

        $shArgsFile = Join-Path $mockStateDir "sh-last-args.txt"
        $savedMockVars = @{}
        foreach ($v in @("MOCK_SH_ARGS_FILE", "MOCK_SH_SUMMARY", "MOCK_SH_SLEEP", "MOCK_SH_JSONL", "MOCK_SH_EXIT")) {
            $savedMockVars[$v] = [Environment]::GetEnvironmentVariable($v)
        }

        function Invoke-RunCodexSh {
            param([string[]]$ShArgs)
            $runner = 'mbin="$1"; script="$2"; shift 2; if command -v cygpath >/dev/null 2>&1; then mbin="$(cygpath -u "$mbin")"; fi; export PATH="${mbin}:${PATH}"; exec bash "$script" "$@"'
            $out = & $bashExe -c $runner -- $mockShBinDir $runCodexSh @ShArgs 2>&1
            $code = $LASTEXITCODE
            return [PSCustomObject]@{
                ExitCode = $code
                Output   = ($out | Out-String)
            }
        }

        try {
            Remove-Item Env:CODEX_WORKER_MODEL -ErrorAction SilentlyContinue
            Remove-Item Env:CODEX_WORKER_REASONING_EFFORT -ErrorAction SilentlyContinue
            $env:CODEX_WORKER_OUTPUT_DIR = $outBaseDir
            $env:MOCK_SH_ARGS_FILE = $shArgsFile
            $env:MOCK_SH_JSONL = '{"type":"thread.started","thread_id":"22222222-3333-4444-5555-666666666666"}'
            $env:MOCK_SH_EXIT = "0"
            $env:MOCK_SH_SLEEP = ""

            # 1) Default reasoning_effort=medium via --effort, --no-read-memories, timeout_seconds=600, BSD-safe trim
            $env:MOCK_SH_SUMMARY = "`n   Line one`n  indented line   `n"
            $res1 = Invoke-RunCodexSh -ShArgs @("--work-dir", $workDir, "--prompt", "Bash parity default", "--run-name", "sh_h1")
            Assert-Equal 0 $res1.ExitCode "run-codex.sh default exit code"
            $args1 = [System.IO.File]::ReadAllText($shArgsFile, $utf8NoBom)
            $args1Lines = @($args1 -split "`r?`n" | Where-Object { $_ -ne "" })
            $shEffortIdx1 = [Array]::IndexOf($args1Lines, "--effort")
            Assert-True ($shEffortIdx1 -ge 0 -and ($shEffortIdx1 + 1) -lt $args1Lines.Count -and $args1Lines[$shEffortIdx1 + 1] -eq "medium") "run-codex.sh defaults reasoning effort to --effort medium"
            Assert-NotContains $args1 "model_reasoning_effort" "run-codex.sh does not pass deprecated model_reasoning_effort"
            Assert-Contains $args1 "--no-read-memories" "run-codex.sh passes --no-read-memories on fresh exec"
            Assert-Contains $res1.Output "reasoning_effort: medium" "run-codex.sh prints reasoning_effort: medium"
            Assert-Contains $res1.Output "timeout_seconds: 600" "run-codex.sh prints timeout_seconds: 600"
            Assert-Contains $res1.Output "session_id: 22222222-3333-4444-5555-666666666666" "run-codex.sh extracts session_id"
            Assert-Contains $res1.Output "Line one" "run-codex.sh trims leading whitespace"
            Assert-NotContains $res1.Output "sed:" "run-codex.sh emits no sed error"

            # 2) Explicit empty --reasoning-effort "" omits --effort; --read-memories omits --no-read-memories
            $env:MOCK_SH_SUMMARY = "Empty effort summary."
            $res2 = Invoke-RunCodexSh -ShArgs @("--work-dir", $workDir, "--prompt", "Inherit config effort", "--reasoning-effort", "", "--read-memories", "--run-name", "sh_h2")
            Assert-Equal 0 $res2.ExitCode "run-codex.sh empty effort exit code"
            $args2 = [System.IO.File]::ReadAllText($shArgsFile, $utf8NoBom)
            Assert-NotContains $args2 "--effort" "run-codex.sh omits --effort when empty"
            Assert-NotContains $args2 "model_reasoning_effort" "run-codex.sh omits model_reasoning_effort when empty"
            Assert-NotContains $args2 "--no-read-memories" "run-codex.sh --read-memories omits --no-read-memories"
            Assert-NotContains $res2.Output "reasoning_effort:" "run-codex.sh omits reasoning_effort output when empty"

            # 2b) --resume omits --no-read-memories
            $env:MOCK_SH_SUMMARY = "Resume summary."
            $res2b = Invoke-RunCodexSh -ShArgs @("--work-dir", $workDir, "--prompt", "Resume check", "--resume", "last", "--run-name", "sh_h2b")
            Assert-Equal 0 $res2b.ExitCode "run-codex.sh resume exit code"
            $args2b = [System.IO.File]::ReadAllText($shArgsFile, $utf8NoBom)
            Assert-NotContains $args2b "--no-read-memories" "run-codex.sh resume omits --no-read-memories"

            # 2c) Failure diagnostics include Last Agent Commentary (up to 2)
            $env:MOCK_SH_SUMMARY = ""
            $env:MOCK_SH_EXIT = "2"
            $env:MOCK_SH_JSONL = (@(
                '{"type":"item.completed","item":{"type":"agent_message","text":"SH_MSG_1_SKIP"}}',
                '{"type":"item.completed","item":{"type":"agent_message","text":"SH_MSG_2_KEEP"}}',
                '{"type":"item.completed","item":{"type":"agent_message","text":"SH_MSG_3_KEEP"}}',
                '{"type":"turn.failed","message":"sh simulated failure"}'
            ) -join "`n")
            $res2c = Invoke-RunCodexSh -ShArgs @("--work-dir", $workDir, "--prompt", "Fail bash task", "--run-name", "sh_h2c")
            Assert-Equal 2 $res2c.ExitCode "run-codex.sh failure exit code"
            Assert-Contains $res2c.Output "--- Last Agent Commentary (up to 2) ---" "run-codex.sh prints agent commentary section"
            Assert-NotContains $res2c.Output "SH_MSG_1_SKIP" "run-codex.sh prints only last 2 agent messages"
            Assert-Contains $res2c.Output "SH_MSG_2_KEEP" "run-codex.sh prints second agent message"
            Assert-Contains $res2c.Output "SH_MSG_3_KEEP" "run-codex.sh prints third agent message"
            $env:MOCK_SH_EXIT = "0"
            $env:MOCK_SH_JSONL = '{"type":"thread.started","thread_id":"22222222-3333-4444-5555-666666666666"}'

            # 3) --timeout-seconds 2 kills slow process with exit code 124 and returns promptly
            $env:MOCK_SH_SUMMARY = ""
            $env:MOCK_SH_SLEEP = "10"
            $sw = [System.Diagnostics.Stopwatch]::StartNew()
            $res3 = Invoke-RunCodexSh -ShArgs @("--work-dir", $workDir, "--prompt", "Slow bash task", "--timeout-seconds", "2", "--run-name", "sh_h3")
            $sw.Stop()
            Assert-Equal 124 $res3.ExitCode "run-codex.sh timeout returns exit code 124"
            Assert-Contains $res3.Output "timeout_seconds: 2" "run-codex.sh prints timeout_seconds: 2"
            Assert-Contains $res3.Output "timed_out: true" "run-codex.sh prints timed_out: true"
            Assert-Contains $res3.Output "=== TIMEOUT ===" "run-codex.sh prints TIMEOUT section"
            Assert-True ($sw.Elapsed.TotalSeconds -lt 8) "run-codex.sh timeout returned promptly (elapsed=$([math]::Round($sw.Elapsed.TotalSeconds, 2))s)"
        }
        finally {
            foreach ($k in $savedMockVars.Keys) {
                if ($null -eq $savedMockVars[$k]) {
                    Remove-Item "Env:$k" -ErrorAction SilentlyContinue
                }
                else {
                    Set-Item "Env:$k" $savedMockVars[$k]
                }
            }
        }
    }
}
finally {
    $env:PATH = $origPath
    foreach ($pair in @(
        @("CODEX_WORKER_MODEL", $origModel),
        @("CODEX_WORKER_REASONING_EFFORT", $origEffort),
        @("CODEX_WORKER_OUTPUT_DIR", $origOutDir),
        @("CODEX_HOME", $origCodexHome)
    )) {
        if ($null -eq $pair[1]) {
            Remove-Item "Env:$($pair[0])" -ErrorAction SilentlyContinue
        }
        else {
            Set-Item "Env:$($pair[0])" $pair[1]
        }
    }
    Remove-Item Env:MOCK_CODEX_LOG_ARGS, Env:MOCK_CODEX_LOG_STDIN, Env:MOCK_CODEX_JSONL, Env:MOCK_CODEX_SUMMARY, Env:MOCK_CODEX_STDERR, Env:MOCK_CODEX_EXIT_CODE, Env:MOCK_CODEX_SLEEP_SECONDS -ErrorAction SilentlyContinue

    if (Test-Path -LiteralPath $tempRoot) {
        Remove-Item -LiteralPath $tempRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
}

Write-Host ""
Write-Host "Summary: $($script:PassedTests)/$($script:TotalTests) test groups passed."
foreach ($note in $script:SkippedNotes) {
    Write-Host "Note: $note"
}
if ($script:PassedTests -ne $script:TotalTests) {
    exit 1
}
exit 0
