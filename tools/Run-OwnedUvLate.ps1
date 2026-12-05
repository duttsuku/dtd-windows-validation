param([Parameter(Mandatory)][string]$Workspace)
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$true
if (!$IsWindows -or $env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_OS -cne 'Windows' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted') {
  throw 'Owned hosted Windows late-UV lane required.'
}
$work=(Resolve-Path -LiteralPath $Workspace).Path
$base=(Resolve-Path -LiteralPath $env:RUNNER_TEMP).Path
$root=Join-Path $base ('dtd-uv-late-'+[guid]::NewGuid().ToString('N'))
$null=New-Item -ItemType Directory -Path $root
$fixture=Join-Path $root 'fixture'
$exe=Join-Path $work 'source/out/ci/build/Release/MikuDanceStudio.exe'
$keys=@('DTD_PMX_UV_TAPE','DTD_PMX_UV_TAPE_FIXTURE','DTD_PMX_UV_TAPE_NONCE','DTD_PMX_UV_TAPE_OUTPUT','DTD_PMX_UV_TAPE_LATE_FIXTURE','DTD_PMX_UV_FIRST_MORPH','DTD_PMX_UV_LATE_ADMISSION','DTD_DIRECT_THREAD_PROBE')
$saved=@{}
foreach ($k in $keys) { $saved[$k]=[Environment]::GetEnvironmentVariable($k,'Process') }
function Read-LateSha([string]$Path) {
    $f=Get-Item -LiteralPath $Path
    if ($f -isnot [IO.FileInfo] -or $f.LinkType -or $f.Length -le 0) { throw 'Missing or nonregular owned file.' }
    return (Get-FileHash -LiteralPath $f.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
}
try {
    $null=& python (Join-Path $PSScriptRoot 'make_uv_late_owned.py') $PSScriptRoot --output $fixture
    $motion=Join-Path $fixture 'shared-loop.vmd'
    $vmd='da87b54443479c5b560a3df26c8e29deaf3fdade9f1321ffb5dba5c59fb5f92d'
    $expected=Get-Content -LiteralPath (Join-Path $PSScriptRoot 'owned_uv_late_manifest.json') -Raw | ConvertFrom-Json
    $pe=Read-LateSha $exe
    $env:DTD_PMX_UV_TAPE='1'
    $env:DTD_PMX_UV_TAPE_LATE_FIXTURE='1'
    $env:DTD_DIRECT_THREAD_PROBE='0'
    $witness=@{}
    foreach ($modelTag in 'moderate','high-disjoint','single') {
      $name="uv-late-$modelTag.pmx"
      $model=Join-Path $fixture $name
      $pin=$expected | Where-Object { $_.filename -ceq $name }
      if (@($pin).Count -ne 1) { throw 'Unknown exact late UV fixture.' }
      foreach ($mode in 'a1','b','a2') {
        $tag="$modelTag-$mode"
        $dir=Join-Path $root $tag
        $null=New-Item -ItemType Directory -Path $dir
        $nonce=[guid]::NewGuid().ToString('N')
        if ((Read-LateSha $model) -cne $pin.sha256 -or (Get-Item -LiteralPath $model).Length -ne $pin.bytes -or
            (Read-LateSha $exe) -cne $pe -or (Read-LateSha $motion) -cne $vmd) { throw 'Owned UV identity mismatch.' }
        $env:DTD_PMX_UV_TAPE_FIXTURE=$model
        $env:DTD_PMX_UV_TAPE_NONCE=$nonce
        $env:DTD_PMX_UV_TAPE_OUTPUT=Join-Path $dir 'uv-load.bin'
        $env:DTD_PMX_UV_FIRST_MORPH=if ($mode -ceq 'b') {'1'} else {'0'}
        $env:DTD_PMX_UV_LATE_ADMISSION=$env:DTD_PMX_UV_FIRST_MORPH
        $begin=[Diagnostics.Stopwatch]::GetTimestamp()
        Write-Host "Owned late UV load: $tag"
        & "$PSScriptRoot/Smoke-PublicDTD.ps1" -Workspace $work -PoseDirectory $dir -ResidualScout -PmxCpuOnly -CpuGrid $model -CpuMotion $motion
        $end=[Diagnostics.Stopwatch]::GetTimestamp()
        $witness[$tag]=@{nonce=$nonce;pmx=$pin.sha256;pmx_after=(Read-LateSha $model);pe=$pe;pe_after=(Read-LateSha $exe);
            vmd=$vmd;vmd_after=(Read-LateSha $motion);begin=$begin;end=$end}
      }
    }
    $witness | ConvertTo-Json -Depth 6 -Compress | Set-Content -LiteralPath (Join-Path $root 'manifest.json') -Encoding utf8
    python (Join-Path $PSScriptRoot 'qualify_owned_uv_late.py') $root
} finally {
    foreach ($k in $keys) { [Environment]::SetEnvironmentVariable($k,$saved[$k],'Process') }
    Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
}
