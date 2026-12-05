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
    $zeroOk=$false
    $oneOk=$false
    try { .\tools\Smoke-PublicDTD.ps1 -Workspace $work -EmptyTrace -PmxCpuOnly -PoseDirectory $empty; $zeroOk=$true }
    catch { Write-Host ("Pose empty control unavailable: "+$_.Exception.Message) }
    try { .\tools\Smoke-PublicDTD.ps1 -Workspace $work -VisualOnly -PmxCpuOnly -PoseDirectory $one; $oneOk=$true }
    catch { Write-Host ("Pose one-model control unavailable: "+$_.Exception.Message) }
    if (!$oneOk) { throw 'One-model pose control unavailable; no paired result.' }
    $cases=@()
    foreach ($caseName in @('one','zero')) {
        if ($caseName -ceq 'zero' -and !$zeroOk) { continue }
        $caseDir=if ($caseName -ceq 'one') { $one } else { $empty }
        $csv=Join-Path $caseDir 'pose.csv'
        $window=Get-Content -LiteralPath (Join-Path $caseDir 'window.json') -Raw | ConvertFrom-Json
        $header=(Get-Content -LiteralPath $csv -TotalCount 1).Split(',')
        if ($header.Count -ne 7 -or $header[3] -cne [string]$window.frequency) {
            throw 'QPC frequency different from independent Stopwatch.'
        }
        $cases+=@("--$caseName",$csv,[string]$window.pid,[string]$window.window_tid,
                  [string]$window.inner_begin,[string]$window.inner_end)
    }
    python .\tools\pose_parse.py @cases
    if (!$zeroOk) { throw 'One-model pose observations reported; matched empty control unavailable.' }

} finally {
    # Keep runner-local CSVs private; print synthetic/sanitized summaries only.
    Remove-Item -LiteralPath $samples -Recurse -Force -ErrorAction SilentlyContinue
}
