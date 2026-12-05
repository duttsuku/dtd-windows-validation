param([Parameter(Mandatory)][string]$Workspace)
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$true
$tag=[guid]::NewGuid().ToString('N')
$work=(Resolve-Path -LiteralPath $Workspace).Path
$samples=Join-Path $env:RUNNER_TEMP ("dtd-pose-samples-"+$tag)
# Run against the same diagnostic executable for both independent cases.
$null=New-Item -ItemType Directory -Path $samples
$empty=Join-Path $samples 'zero'
$one=Join-Path $samples 'one'
$null=New-Item -ItemType Directory -Path $empty,$one
try {
    .\tools\Smoke-PublicDTD.ps1 -Workspace $work -EmptyTrace -PmxCpuOnly -PoseDirectory $empty
    .\tools\Smoke-PublicDTD.ps1 -Workspace $work -VisualOnly -PmxCpuOnly -PoseDirectory $one
    $zPath=Join-Path $empty 'pose.csv'
    $oPath=Join-Path $one 'pose.csv'
    $zr=Get-Content -LiteralPath (Join-Path $empty 'window.json') -Raw | ConvertFrom-Json
    $or=Get-Content -LiteralPath (Join-Path $one 'window.json') -Raw | ConvertFrom-Json
    foreach ($case in @(@{path=$zPath;row=$zr},@{path=$oPath;row=$or})) {
        $hdr=(Get-Content -LiteralPath $case.path -TotalCount 1).Split(',')
        if ($hdr.Count -ne 7 -or $hdr[3] -cne [string]$case.row.frequency) {
            throw 'QPC frequency different from independent Stopwatch.'
        }
    }
    python .\tools\pose_parse.py --zero $zPath $zr.pid $zr.window_tid $zr.inner_begin $zr.inner_end --one $oPath $or.pid $or.window_tid $or.inner_begin $or.inner_end
} finally {
    # Keep runner-local CSVs private; print synthetic/sanitized summaries only.
    Remove-Item -LiteralPath $samples -Recurse -Force -ErrorAction SilentlyContinue
}
