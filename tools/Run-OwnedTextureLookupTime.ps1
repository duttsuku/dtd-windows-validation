param([Parameter(Mandatory)][string]$Workspace,[switch]$EnableHeldStructuralTiming)
$ErrorActionPreference='Stop'
if (!$EnableHeldStructuralTiming) { throw 'Held T-only comparison: no implicit launch.' }
$PSNativeCommandUseErrorActionPreference=$true
if (!$IsWindows -or $env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_OS -cne 'Windows' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted') { throw 'Owned hosted Windows only.' }
$w=(Resolve-Path -LiteralPath $Workspace).Path
$exe=Join-Path $w 'source/out/ci/build/Release/MikuDanceStudio.exe'
$caseRoot=Join-Path $env:RUNNER_TEMP ('dtd-tex-scout-'+[guid]::NewGuid().ToString('N'))
$fixture=Join-Path $w 'public-cpu-fixture'
if (Test-Path -LiteralPath $fixture) { throw 'Fresh owned texture fixture directory required.' }
$null=New-Item -ItemType Directory -Path $caseRoot
$locks=[Collections.Generic.List[IO.FileStream]]::new()
$priorMode=[Environment]::GetEnvironmentVariable('DTD_OWNED_TEXTURE_LOOKUP_MODE','Process')
$priorOut=[Environment]::GetEnvironmentVariable('DTD_OWNED_TEXTURE_LOOKUP_OUT','Process')
function Hold-OwnedBytes($path,[string]$want) {
    $f=Get-Item -LiteralPath $path
    if ($f -isnot [IO.FileInfo] -or $f.LinkType -or $f.Length -lt 1) { throw 'Unexpected file kind.' }
    $fs=[IO.File]::Open($f.FullName,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)
    $locks.Add($fs)
    $sha=[Security.Cryptography.SHA256]::Create()
    try { $got=[Convert]::ToHexString($sha.ComputeHash($fs)).ToLowerInvariant(); $fs.Position=0 }
    finally { $sha.Dispose() }
    if ($want -and $got -cne $want) { throw 'Owned fixture byte continuity failed.' }
    return $got
}
try {
    $null=& python (Join-Path $PSScriptRoot 'make_owned_texture_lookup.py') $fixture
    $early=Join-Path $fixture 'grid-16384.pmx'
    $late=Join-Path $fixture 'grid-24576.pmx'
    [IO.File]::Move((Join-Path $fixture 'texture-early.pmx'),$early)
    [IO.File]::Move((Join-Path $fixture 'texture-late.pmx'),$late)
    $null=Hold-OwnedBytes $exe ''
    $null=Hold-OwnedBytes $early 'c35f4b1a1a61bde4bc6abc4ce5bc14127c1df7063e9944914e56716f900a6067'
    $null=Hold-OwnedBytes $late 'c779dc075fee59f1ce5fd5127bd97a429cff237fe28ba7d207d9132300c04d2c'
    for ($i=0;$i -lt 48;$i++) {
        $null=Hold-OwnedBytes (Join-Path $fixture ('tex/lookup-prefix-owned-{0:D3}-main.bmp' -f $i)) 'bd161b3340a9eeedb88cb560c7acb514f0fc6d5fa963b865fd0ebc6f90f4381d'
        $null=Hold-OwnedBytes (Join-Path $fixture ('tex/lookup-prefix-owned-{0:D3}-toon.bmp' -f $i)) 'eca13724bff410a270e364aedce6ef5b1622b337f5469f144b2fa241b203ae75'
    }
    $cycles=[ordered]@{}
    $birth=[long]0
    $seenPids=[Collections.Generic.HashSet[long]]::new()
    $matchingGreen=$null
    foreach ($phase in 'early1','late','early2') {
        $own=Join-Path $caseRoot $phase
        $null=New-Item -ItemType Directory -Path $own
        $env:DTD_OWNED_TEXTURE_LOOKUP_MODE='T'
        $env:DTD_OWNED_TEXTURE_LOOKUP_OUT=Join-Path $own 'lookup.json'
        $pmx=if($phase -ceq 'late'){$late}else{$early}
        & "$PSScriptRoot/Smoke-PublicDTD-T.ps1" -Workspace $w -PoseDirectory $own -ResidualScout -PmxCpuOnly -CpuGrid $pmx -CpuMotion 'owned-texture-scout-no-motion'
        $f=Get-Item -LiteralPath $env:DTD_OWNED_TEXTURE_LOOKUP_OUT
        if($f -isnot [IO.FileInfo] -or $f.LinkType -or $f.Length -lt 1 -or $f.Length -gt 8192){throw 'Invalid T receipt file.'}
        $nf=Get-Content -LiteralPath $f.FullName -Raw | ConvertFrom-Json
        $uif=Get-Item -LiteralPath (Join-Path $own 'texture-ui.json')
        if($uif -isnot [IO.FileInfo] -or $uif.LinkType -or $uif.Length -lt 1 -or $uif.Length -gt 8192){throw 'Invalid T UI file.'}
        $ui=Get-Content -LiteralPath $uif.FullName -Raw | ConvertFrom-Json
        if($nf.schema -ne 1 -or $nf.mode -cne 'T' -or $nf.complete -ne $true -or
          $nf.pid -ne $ui.pid -or $nf.tid -ne $ui.tid -or $ui.pid -lt 1 -or $ui.tid -lt 1 -or
          $ui.birth -le $birth -or !$seenPids.Add([long]$ui.pid) -or $ui.normal_effects_off -ne $true -or
          $ui.green -lt 120 -or $nf.warm -ne 4 -or $nf.draws -ne 16 -or $nf.errors -ne 0 -or
          ($nf.cycles -isnot [int] -and $nf.cycles -isnot [long] -and $nf.cycles -isnot [ulong]) -or
          $nf.cycles -le 0 -or $nf.cycles -gt 1000000000000 -or $nf.bins.Count -ne 20){throw 'Invalid T evidence.'}
        if($null -eq $matchingGreen){$matchingGreen=$ui.green}
        elseif($ui.green -ne $matchingGreen){throw 'Structural visibility mismatch.'}
        $birth=[long]$ui.birth
        if($nf.visits.Count -ne 1){throw 'T route coverage incomplete.'}
        $visit=$nf.visits[0]
        if($visit.Count -ne 3 -or $visit[0] -ne 0 -or $visit[1] -ne 19 -or $visit[2] -ne 16){throw 'T fixed route 0:19 not exclusive.'}
        for($i=0;$i -lt 20;++$i){
            $b=$nf.bins[$i]
            if($b.Count -ne 5 -or $b[0] -ne [Math]::Floor($i/5.0) -or $b[1] -ne ($i%5) -or
               $b[2] -ne 0 -or $b[3] -ne 0 -or $b[4] -ne 0){throw 'T must use unmodified stock lookup calls without count bins.'}
        }
        $cycles[$phase]=[long]$nf.cycles
    }
    # Exact comparisons use cycle totals because every accepted case has exactly 16 draws.
    $a1=[decimal]$cycles.early1; $b=[decimal]$cycles.late; $a2=[decimal]$cycles.early2
    $aSum=$a1+$a2
    $aGap=[Math]::Abs($a1-$a2)
    $bGap=2*$b-$aSum
    $status=if(200*$aGap -gt 3*$aSum){'unresolved-drifting-bookends'}
       elseif($b -le $a1 -or $b -le $a2 -or 100*$bGap -lt 5*$aSum -or $bGap -lt 4*$aGap){'unresolved-margin'}
       else{'rank-only-thread-cycle-difference'}
    [ordered]@{status=$status;case='structural-matched-bottleneck-scout';
      draws_per_case=16;cycles_total=$cycles;bookend_drift_percent=[Math]::Round(200*$aGap/$aSum,3);
      late_over_bookend_mean_percent=[Math]::Round(100*$bGap/$aSum,3);
      lookup_role_scope='Pinned 240 owned records per T draw; T has no per-role counters. Role live counts come from separate verified C run 47544484272.';
      command_raster_identity='not captured; equivalent authored geometry and texture bytes by role, green visibility sample is not raster identity';
      scope='Inclusive fixed-model render-thread cycle totals, not lookup-only/process CPU, producer or GPU time, displayed FPS or product speedup.'} |
      ConvertTo-Json -Compress -Depth 5 | Write-Host
} finally {
    [Environment]::SetEnvironmentVariable('DTD_OWNED_TEXTURE_LOOKUP_OUT',$priorOut,'Process')
    [Environment]::SetEnvironmentVariable('DTD_OWNED_TEXTURE_LOOKUP_MODE',$priorMode,'Process')
    foreach ($l in $locks) { $l.Dispose() }
    if (Test-Path -LiteralPath $caseRoot) { Remove-Item -LiteralPath $caseRoot -Force -Recurse -ErrorAction SilentlyContinue }
    if (Test-Path -LiteralPath $fixture) { Remove-Item -LiteralPath $fixture -Force -Recurse -ErrorAction SilentlyContinue }
}
