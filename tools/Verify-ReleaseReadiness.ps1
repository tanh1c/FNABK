<#
.SYNOPSIS
    Local pre-release verification gate for FNABK.
.DESCRIPTION
    Runs 7 release-readiness checks with explicit PASS/FAIL status per step
    and exits with a non-zero exit code if any required check fails.
#>

[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'

$RepoRoot = Split-Path -Parent $PSScriptRoot
Push-Location $RepoRoot

try {
    # 1. Prepend Rokit bin if present
    $RokitBin = Join-Path $env:USERPROFILE '.rokit\bin'
    if (Test-Path -LiteralPath $RokitBin -PathType Container) {
        if (-not (($env:PATH -split ';') -contains $RokitBin)) {
            $env:PATH = "$RokitBin;$env:PATH"
        }
    }

    # 2. Append GitHub Desktop git cmd path if git is not already in PATH
    if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
        $GitHubDesktopGitDirs = Get-ChildItem -Path (Join-Path $env:LOCALAPPDATA 'GitHubDesktop') -Directory -Filter 'app-*' -ErrorAction SilentlyContinue |
            Sort-Object Name -Descending |
            ForEach-Object { Join-Path $_.FullName 'resources\app\git\cmd' } |
            Where-Object { Test-Path -LiteralPath $_ -PathType Container }

        if ($GitHubDesktopGitDirs) {
            $GitCmdDir = $GitHubDesktopGitDirs | Select-Object -First 1
            $env:PATH = "$env:PATH;$GitCmdDir"
        }
    }

    # 3. Ensure build/ directory exists
    New-Item -ItemType Directory -Force -Path 'build' | Out-Null

    $FailedSteps = [System.Collections.Generic.List[string]]::new()

    function Invoke-GateStep {
        param(
            [Parameter(Mandatory = $true)]
            [int]$Number,
            [Parameter(Mandatory = $true)]
            [string]$Name,
            [Parameter(Mandatory = $true)]
            [scriptblock]$Action
        )

        Write-Host ""
        Write-Host ("=== [{0}/7] {1} ===" -f $Number, $Name) -ForegroundColor Cyan
        try {
            & $Action
            Write-Host ("[PASS] Step {0}: {1}" -f $Number, $Name) -ForegroundColor Green
        }
        catch {
            Write-Host ("[FAIL] Step {0}: {1} -> {2}" -f $Number, $Name, $_.Exception.Message) -ForegroundColor Red
            $FailedSteps.Add(("Step {0}: {1}" -f $Number, $Name))
        }
    }

    # Step 1: Required docs & JSON manifests
    Invoke-GateStep -Number 1 -Name 'Required docs, JSON manifests & design traceability' -Action {
        $RequiredFiles = @(
            'README.md',
            'AGENTS.md',
            'rokit.toml',
            'stylua.toml',
            'selene.toml',
            'default.project.json',
            'campus-tools.project.json',
            'lobby.project.json',
            'docs/GDD.md',
            'docs/ACCEPTANCE.md',
            'docs/ARCHITECTURE.md',
            'docs/RELEASE_CHECKLIST.md',
            'docs/SETUP.md',
            'docs/WORKFLOW.md',
            'src/shared/GameConfig.luau'
        )

        foreach ($File in $RequiredFiles) {
            if (-not (Test-Path -LiteralPath $File -PathType Leaf)) {
                throw "Missing required file: $File"
            }
            $Item = Get-Item -LiteralPath $File
            if ($Item.Length -le 0) {
                throw "Required file is empty: $File"
            }
        }

        $JsonFiles = @('default.project.json', 'campus-tools.project.json', 'lobby.project.json')
        foreach ($JsonFile in $JsonFiles) {
            $null = Get-Content -LiteralPath $JsonFile -Raw -Encoding UTF8 | ConvertFrom-Json
        }

        $AcceptanceText = Get-Content -LiteralPath 'docs/ACCEPTANCE.md' -Raw -Encoding UTF8
        for ($i = 1; $i -le 13; $i++) {
            $Id = ('SURV-{0:D2}' -f $i)
            if ($AcceptanceText -notmatch [regex]::Escape($Id)) {
                throw "Missing $Id in docs/ACCEPTANCE.md"
            }
        }

        $GddText = Get-Content -LiteralPath 'docs/GDD.md' -Raw -Encoding UTF8
        $AiStates = @('Disguise', 'Investigate', 'Chase', 'Attack', 'Search', 'Stunned', 'Defeated')
        foreach ($State in $AiStates) {
            if ($GddText -notmatch [regex]::Escape($State)) {
                throw "Missing AI state '$State' in docs/GDD.md"
            }
        }

        Write-Host "Verified $($RequiredFiles.Count) required files, $($JsonFiles.Count) JSON manifests, SURV-01..SURV-13, and 7 AI states."
    }

    # Step 2: External URL scan on src/
    Invoke-GateStep -Number 2 -Name 'External URL scan on src/' -Action {
        $SourceFiles = Get-ChildItem -Path 'src' -Recurse -File -ErrorAction Stop
        $UrlMatches = $SourceFiles | Select-String -Pattern 'https?://' -CaseSensitive:$false
        if ($UrlMatches) {
            $Details = ($UrlMatches | ForEach-Object { "$($_.Path):$($_.LineNumber): $($_.Line.Trim())" }) -join [Environment]::NewLine
            throw "External URL(s) found in src/:`n$Details"
        }
        Write-Host "No external URLs found in src/."
    }

    # Step 3: Rojo build & sourcemap
    Invoke-GateStep -Number 3 -Name 'Rojo build & sourcemap' -Action {
        if (-not (Get-Command rojo -ErrorAction SilentlyContinue)) {
            throw "'rojo' command not found in PATH."
        }

        & rojo build default.project.json -o build/FNABK_SourceOnly.rbxl
        if ($LASTEXITCODE -ne 0) { throw "rojo build default.project.json failed with exit code $LASTEXITCODE" }

        & rojo build campus-tools.project.json -o build/FNABK_CampusTools.rbxl
        if ($LASTEXITCODE -ne 0) { throw "rojo build campus-tools.project.json failed with exit code $LASTEXITCODE" }

        & rojo build lobby.project.json -o build/FNABK_Lobby.rbxl
        if ($LASTEXITCODE -ne 0) { throw "rojo build lobby.project.json failed with exit code $LASTEXITCODE" }

        & rojo sourcemap default.project.json -o build/sourcemap.json
        if ($LASTEXITCODE -ne 0) { throw "rojo sourcemap default.project.json failed with exit code $LASTEXITCODE" }
    }

    # Step 4: luau-lsp analyze
    Invoke-GateStep -Number 4 -Name 'luau-lsp static analysis' -Action {
        if (-not (Get-Command luau-lsp -ErrorAction SilentlyContinue)) {
            throw "'luau-lsp' command not found in PATH."
        }

        & luau-lsp analyze --platform=standard `
            src/shared/AudioCatalog.luau `
            src/shared/GameConfig.luau `
            src/shared/AnimationCurves.luau `
            src/shared/AssetSanitizerRules.luau `
            src/shared/MapFootprintCodec.luau `
            src/shared/EncounterBalance.luau `
            src/shared/LobbyRoomState.luau
        if ($LASTEXITCODE -ne 0) { throw "luau-lsp analyze failed with exit code $LASTEXITCODE" }
    }

    # Step 5: Lune pure-logic tests
    Invoke-GateStep -Number 5 -Name 'Lune pure-logic tests' -Action {
        if (-not (Get-Command lune -ErrorAction SilentlyContinue)) {
            throw "'lune' command not found in PATH."
        }

        & lune run tools/run_pure_tests.luau
        if ($LASTEXITCODE -ne 0) { throw "lune run tools/run_pure_tests.luau failed with exit code $LASTEXITCODE" }
    }

    # Step 6: Selene lint
    Invoke-GateStep -Number 6 -Name 'Selene lint (src tools)' -Action {
        if (-not (Get-Command selene -ErrorAction SilentlyContinue)) {
            throw "'selene' command not found in PATH."
        }

        & selene src tools
        if ($LASTEXITCODE -ne 0) { throw "selene src tools failed with exit code $LASTEXITCODE" }
    }

    # Step 7: Git hygiene advisory (non-destructive)
    Invoke-GateStep -Number 7 -Name 'Git hygiene check (non-destructive)' -Action {
        if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
            Write-Host "git not found in PATH; skipping git hygiene check (advisory)." -ForegroundColor Yellow
            return
        }

        $TrackedBinaryPlaces = & git ls-files '*.rbxl' '*.rbxlx'
        if ($LASTEXITCODE -ne 0) { throw "git ls-files failed with exit code $LASTEXITCODE" }
        if ($TrackedBinaryPlaces) {
            throw "Tracked .rbxl/.rbxlx files detected in git:`n$($TrackedBinaryPlaces -join [Environment]::NewLine)"
        }

        $StagedBinaryPlaces = & git diff --cached --name-only -- '*.rbxl' '*.rbxlx'
        if ($LASTEXITCODE -ne 0) { throw "git diff --cached failed with exit code $LASTEXITCODE" }
        if ($StagedBinaryPlaces) {
            throw "Staged .rbxl/.rbxlx files detected in git:`n$($StagedBinaryPlaces -join [Environment]::NewLine)"
        }

        $Untracked = & git ls-files --others --exclude-standard
        if ($LASTEXITCODE -eq 0) {
            $UntrackedCount = @($Untracked).Count
            Write-Host "No tracked or staged .rbxl/.rbxlx files. Untracked non-ignored files: $UntrackedCount"
            if ($UntrackedCount -gt 0) {
                $Untracked | Select-Object -First 20 | ForEach-Object { Write-Host "  untracked: $_" }
                if ($UntrackedCount -gt 20) {
                    Write-Host "  ... and $($UntrackedCount - 20) more."
                }
            }
        }
    }

    Write-Host ""
    Write-Host "============================================================" -ForegroundColor Cyan
    if ($FailedSteps.Count -eq 0) {
        Write-Host "RELEASE-READINESS AUTOMATED GATE: ALL 7 STEPS PASSED" -ForegroundColor Green
    }
    else {
        Write-Host "RELEASE-READINESS AUTOMATED GATE: $($FailedSteps.Count) STEP(S) FAILED" -ForegroundColor Red
        foreach ($Failure in $FailedSteps) {
            Write-Host "  - $Failure" -ForegroundColor Red
        }
    }
    Write-Host "NOTE: Manual Roblox Studio Team Test (SURV-01..SURV-13) and" -ForegroundColor Yellow
    Write-Host "      SURV-12 Intel Iris Xe FPS profiling are still required" -ForegroundColor Yellow
    Write-Host "      per docs/RELEASE_CHECKLIST.md before release sign-off." -ForegroundColor Yellow
    Write-Host "============================================================" -ForegroundColor Cyan

    if ($FailedSteps.Count -gt 0) {
        exit 1
    }
    exit 0
}
finally {
    Pop-Location
}
