param(
    [string]$WhiteLabelPath = (Resolve-Path (Join-Path $PSScriptRoot "..\..\Frappe-White-Label")).Path,
    [string]$Tag = "bizsmith:local-review",
    [bool]$IncludeAgencyCore = $true,
    [switch]$NoBuild
)

$ErrorActionPreference = "Stop"

if (-not (Test-Path (Join-Path $WhiteLabelPath "white_label\hooks.py"))) {
    throw "white_label/hooks.py not found under $WhiteLabelPath"
}

$stage = Join-Path ([System.IO.Path]::GetTempPath()) ("bizsmith-local-ctx-" + [guid]::NewGuid().ToString("N"))
New-Item -ItemType Directory -Path $stage -Force | Out-Null

try {
    Copy-Item -Path (Join-Path $PSScriptRoot "..\Dockerfile.local") -Destination (Join-Path $stage "Dockerfile")
    $destSrc = Join-Path $stage "white_label_src"
    New-Item -ItemType Directory -Path $destSrc -Force | Out-Null

    # Copy working tree (including uncommitted local edits), excluding node_modules/.pytest_cache/__pycache__
    robocopy $WhiteLabelPath $destSrc /E /XD node_modules __pycache__ .pytest_cache /XF *.pyc *.pyo /NFL /NDL /NJH /NJS /NC /NS | Out-Null
    if ($LASTEXITCODE -ge 8) {
        throw "robocopy failed with exit code $LASTEXITCODE"
    }

    $wlHead = git -C $WhiteLabelPath rev-parse HEAD
    $wlDirty = (git -C $WhiteLabelPath status --porcelain) -ne $null
    Write-Host "Prepared local build context at: $stage"
    Write-Host "white_label source: $WhiteLabelPath (HEAD=$wlHead, dirty=$wlDirty)"
    Write-Host "INCLUDE_AGENCY_CORE: $IncludeAgencyCore"
    Write-Host "Target tag: $Tag (local only; never pushed)"

    if ($NoBuild) {
        Write-Host "NoBuild specified — staging context verified and left at $stage"
        exit 0
    }

    $includeArg = if ($IncludeAgencyCore) { "true" } else { "false" }
    docker build --build-arg "INCLUDE_AGENCY_CORE=$includeArg" -t $Tag $stage
    if ($LASTEXITCODE -ne 0) {
        throw "docker build failed with exit code $LASTEXITCODE"
    }

    Write-Host "Verifying BUILD_VERSIONS.txt and assets.json inside $Tag..."
    docker run --rm --entrypoint bash $Tag -lc 'cat /home/frappe/frappe-bench/BUILD_VERSIONS.txt && ls -la /home/frappe/frappe-bench/assets/assets.json && grep -o "white_label[^\" ]*" /home/frappe/frappe-bench/assets/assets.json'
} finally {
    if (-not $NoBuild -and (Test-Path $stage)) {
        Remove-Item -Recurse -Force $stage
    }
}
