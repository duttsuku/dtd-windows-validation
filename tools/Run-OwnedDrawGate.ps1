param([Parameter(Mandatory)][string]$Workspace)
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$true
if (!$IsWindows -or $env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted') {
    throw 'Requires a disposable hosted Windows runner.'
}
$work=(Resolve-Path -LiteralPath $Workspace).Path
$tag=[guid]::NewGuid().ToString('N')
$root=Join-Path $env:RUNNER_TEMP ('dtd-draw-aba-'+$tag)
$fixture=Join-Path $work 'public-cpu-fixture'
$null=New-Item -ItemType Directory -Path $root
$prior=$env:DTD_DIRECT_THREAD_PROBE
try {
    python "$PSScriptRoot/make_public_cpu_fixture.py" $fixture
    $env:DTD_DIRECT_THREAD_PROBE='1'
    $model=Join-Path $fixture 'grid-24576.pmx'
    $motion=Join-Path $fixture 'shared-loop.vmd'
    $exe=Join-Path $work 'source/out/ci/build/Release/MikuDanceStudio.exe'
    $generatedConfig=Join-Path (Split-Path -Parent $exe) 'Data/mmconfig.ini'
    if (Test-Path -LiteralPath $generatedConfig) { throw 'Do not reset a preexisting DTD configuration.' }
    $pins=@{}
    foreach ($p in $exe,$model,$motion) { $pins[$p]=(Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash }
    if ($pins[$model].ToLowerInvariant() -cne 'b09b4e61ec3ba5f887a31b59170f664d5b1aad8e1b76419d8a4baea044c80abd' -or
        $pins[$motion].ToLowerInvariant() -cne 'da87b54443479c5b560a3df26c8e29deaf3fdade9f1321ffb5dba5c59fb5f92d') {
        throw 'Not the exact owned rigid planar PMX/VMD.'
    }
    $cases=@('dense','compact','dense')
    for ($i=0;$i -lt $cases.Count;$i++) {
        foreach ($p in $pins.Keys) {
            if ((Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash -cne $pins[$p]) { throw 'Owned EXE or fixture changed.' }
        }
        $case=Join-Path $root ("case-"+($i+1))
        $null=New-Item -ItemType Directory -Path $case
        $mode=$cases[$i]
        Write-Host "Owned planar fixed-color render case $($i+1): $mode."
        & "$PSScriptRoot/Smoke-PublicDTD.ps1" -Workspace $work -PoseDirectory $case -ResidualScout -PmxCpuOnly -CpuGrid $model -CpuMotion $motion -DrawGateMode $mode
        if (Test-Path -LiteralPath $generatedConfig -PathType Leaf) {
            if ((Get-Item -LiteralPath $generatedConfig -Force).Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'Unexpected generated config link.' }
            Remove-Item -LiteralPath $generatedConfig -Force
        }
        $sealed=@{}
        foreach ($name in 'window.json','draw-gate.csv','pipeline.csv','adapter.csv') {
            $f=Get-Item -LiteralPath (Join-Path $case $name)
            if ($f -isnot [IO.FileInfo] -or $f.LinkType -or $f.Length -le 0 -or $f.Length -gt 5000000) {
                throw 'Required owned diagnostic tape is unavailable.'
            }
            $sealed[$name]=(Get-FileHash -LiteralPath $f.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
        }
        @{child_exit_ok=$true;mode=$mode;sealed=$sealed} |
            ConvertTo-Json -Compress | Set-Content -LiteralPath (Join-Path $case 'seal.json') -Encoding utf8
    }
    python "$PSScriptRoot/owned_draw_compare.py" $root
} finally {
    if ($null -eq $prior) { Remove-Item Env:DTD_DIRECT_THREAD_PROBE -ErrorAction SilentlyContinue } else { $env:DTD_DIRECT_THREAD_PROBE=$prior }
    Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
}
