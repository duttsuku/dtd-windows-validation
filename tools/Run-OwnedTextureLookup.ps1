param([Parameter(Mandatory)][string]$Workspace)
$ErrorActionPreference='Stop'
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
    $result=@{}
    $previousBirth=0
    foreach ($mode in 'structure','early','late') {
        $own=Join-Path $caseRoot $mode
        $null=New-Item -ItemType Directory -Path $own
        $expectedMode=if($mode -ceq 'structure'){'S'}else{'C'}
        $env:DTD_OWNED_TEXTURE_LOOKUP_MODE=$expectedMode
        $env:DTD_OWNED_TEXTURE_LOOKUP_OUT=Join-Path $own 'lookup.json'
        # The recognized CPU switch requires both names; scout returns before any motion action.
        $p=if($mode -cin ('early','structure')){$early}else{$late}
        & "$PSScriptRoot/Smoke-PublicDTD.ps1" -Workspace $w -PoseDirectory $own -ResidualScout -PmxCpuOnly -CpuGrid $p -CpuMotion 'owned-texture-scout-no-motion'
        $jsonFile=Get-Item -LiteralPath $env:DTD_OWNED_TEXTURE_LOOKUP_OUT
        if ($jsonFile -isnot [IO.FileInfo] -or $jsonFile.LinkType -or $jsonFile.Length -gt 8192) { throw 'Lookup receipt shape rejected.' }
        $native=Get-Content -LiteralPath $jsonFile.FullName -Raw | ConvertFrom-Json
        $ui=Get-Content -LiteralPath (Join-Path $own 'texture-ui.json') -Raw | ConvertFrom-Json
        if ($native.schema -ne 1 -or $native.mode -cne $expectedMode -or $native.complete -ne $true -or $native.pid -ne $ui.pid -or
            $native.tid -ne $ui.tid -or $ui.pid -lt 1 -or $ui.tid -lt 1 -or $ui.birth -le $previousBirth -or
            $ui.normal_effects_off -ne $true -or $ui.green -lt 120 -or $native.warm -ne 4 -or $native.draws -ne 16 -or
            $native.errors -ne 0 -or $native.cycles -ne 0 -or $native.bins.Count -ne 20) { throw 'Native texture receipt rejected.' }
        $previousBirth=$ui.birth
        $visits=@($native.visits)
        $visitCount=0
        $fixedTrueCount=0
        $routes=@{}
        foreach($v in $visits) {
            if($v.Count -ne 3 -or $v[0] -notin 0,1,2 -or $v[1] -lt 0 -or $v[1] -gt 63 -or $v[2] -lt 1 -or $v[2] -gt 16) {
                throw 'Structural scope bin was malformed.'
            }
            $key=([string]$v[0])+':'+([string]$v[1])
            if($routes.ContainsKey($key)){throw 'Structural scope bin was duplicated.'}
            $routes[$key]=[int]$v[2]
            $visitCount+=[int]$v[2]
            if($v[0] -eq 0 -and $v[1] -eq 19){$fixedTrueCount+=[int]$v[2]}
        }
        if($visitCount -ne 16){throw 'Structural evidence did not cover the intended 16 actual draws.'}
        if($mode -ceq 'structure') {
            for($i=0;$i -lt 20;++$i) {
                $z=$native.bins[$i]
                if($z.Count -ne 5 -or $z[0] -ne [Math]::Floor($i/5.0) -or $z[1] -ne ($i%5) -or
                   $z[2] -ne 0 -or $z[3] -ne 0 -or $z[4] -ne 0) {throw 'Structure mode must not instrument lookups.'}
            }
            @{status='owned_texture_native_route_census';draws=16;route_and_native_effect_bits=$routes;fixed_host_healthy_mme_gui_off_and_no_binding=$fixedTrueCount;
              native_off_lookup_comparison_eligible=$($fixedTrueCount -eq 16);scope='Configured normal UI with MME and self shadow switched off using stock menus; no forced renderer.'} |
              ConvertTo-Json -Compress -Depth 5 | Write-Host
            if($fixedTrueCount -ne 16) {return}
            continue
        }
        if($fixedTrueCount -ne 16){throw 'Configured actual lookup route changed between owned controls.'}
        $sum=@{}
        for ($i=0; $i -lt 20; $i++) {
            $bin=$native.bins[$i]
            $role=[int][Math]::Floor($i/5.0)
            $outcome=$i%5
            if($bin.Count -ne 5 -or $bin[0] -ne $role -or $bin[1] -ne $outcome -or $bin[2] -lt 0 -or $bin[3] -lt 0 -or $bin[4] -lt 0 -or $bin[4] -gt 10000){ throw 'Texture aggregate bin rejected.' }
            if ($role -in 0,3 -and $outcome -eq 4) {
                if($bin[2] -ne 3840 -or $bin[3] -lt $bin[2] -or $bin[3] -gt ($bin[2]*$bin[4])) { throw 'Expected the complete 240 owned material live lookup stream.' }
                $sum[$role]=@{calls=$bin[2];comparisons=$bin[3];max=$bin[4]}
            } elseif($bin[2] -ne 0 -or $bin[3] -ne 0 -or $bin[4] -ne 0) { throw 'Unexpected non-live or non-owned call role.' }
        }
        $result[$mode]=$sum
    }
    $deltaMain=$result.late[0].comparisons-$result.early[0].comparisons
    $deltaToon=$result.late[3].comparisons-$result.early[3].comparisons
    if ($deltaMain -ne 288768 -or $deltaToon -ne 288768 -or $result.late[0].max -ne $result.early[0].max -or
        $result.late[3].max -ne $result.early[3].max) { throw 'Native owned insertion-rank workload was not observed.' }
    @{status='owned_material_lookup_counts';draws_per_case=16;main=$deltaMain;toon=$deltaToon;cases=$result;
      scope='Native role-separated comparison counts only. No timing, frame rate, GPU, or product improvement claim.'} | ConvertTo-Json -Compress -Depth 5 | Write-Host
} finally {
    [Environment]::SetEnvironmentVariable('DTD_OWNED_TEXTURE_LOOKUP_OUT',$priorOut,'Process')
    [Environment]::SetEnvironmentVariable('DTD_OWNED_TEXTURE_LOOKUP_MODE',$priorMode,'Process')
    foreach ($l in $locks) { $l.Dispose() }
    if (Test-Path -LiteralPath $caseRoot) { Remove-Item -LiteralPath $caseRoot -Force -Recurse -ErrorAction SilentlyContinue }
    if (Test-Path -LiteralPath $fixture) { Remove-Item -LiteralPath $fixture -Force -Recurse -ErrorAction SilentlyContinue }
}
