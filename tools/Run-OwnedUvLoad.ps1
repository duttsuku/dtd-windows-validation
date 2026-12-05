param([Parameter(Mandatory)][string]$Workspace)
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$true
if (!$IsWindows -or $env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_OS -cne 'Windows' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted') {
    throw 'Owned hosted Windows UV work only.'
}
$work=(Resolve-Path -LiteralPath $Workspace).Path
$parent=(Resolve-Path -LiteralPath $env:RUNNER_TEMP).Path
$root=Join-Path $parent ('dtd-owned-uv-'+[guid]::NewGuid().ToString('N'))
$null=New-Item -ItemType Directory -Path $root
$fixture=Join-Path $root 'fixture'
$exe=Join-Path $work 'source/out/ci/build/Release/MikuDanceStudio.exe'
$tapeKeys=@('DTD_PMX_UV_TAPE','DTD_PMX_UV_TAPE_NONCE','DTD_PMX_UV_TAPE_FIXTURE','DTD_PMX_UV_TAPE_OUTPUT','DTD_PMX_UV_FIRST_MORPH','DTD_DIRECT_THREAD_PROBE')
$saved=@{}
foreach ($k in $tapeKeys) { $saved[$k]=[Environment]::GetEnvironmentVariable($k,'Process') }
function Read-Sha([string]$Path) {
    $f=Get-Item -LiteralPath $Path
    if ($f -isnot [IO.FileInfo] -or $f.LinkType -or $f.Length -le 0) { throw 'Missing or unsafe owned file.' }
    return (Get-FileHash -LiteralPath $f.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
}
try {
    $null=& python (Join-Path $PSScriptRoot 'make_pinned_uv_fixtures.py') $fixture
    $motion=Join-Path $fixture 'shared-loop.vmd'
    $env:DTD_DIRECT_THREAD_PROBE='0'
    $env:DTD_PMX_UV_TAPE='1'
    $cases=[ordered]@{
       'dense-a1'='dense';'dense-b'='dense';'dense-a2'='dense'
       'tiny-a'='tiny';'tiny-b'='tiny';'disjoint-a'='disjoint';'disjoint-b'='disjoint'
    }
    $expected=@{
       dense='7772fd1f9697e6f007d52c26e5b17d5182bf24f3840e113b3e77ce7c39cd972d'
       tiny='0773fa52679a4ad33e5fd3d30c38ab82c252f0cccf1c3c3994744761c0df2c5c'
       disjoint='f65251f0f03021d3d0ecfe09a7d62cfe6e723a5f2fd2d9e9b3fa5d1b01ee3dae'
    }
    $out=@{}
    $pe=Read-Sha $exe
    $vmd=Read-Sha $motion
    foreach ($tag in $cases.Keys) {
        $label=$cases[$tag]
        $model=Join-Path $fixture ("uv-$label.pmx")
        $case=Join-Path $root $tag
        $null=New-Item -ItemType Directory -Path $case
        $nonce=[guid]::NewGuid().ToString('N')
        $before=Read-Sha $model
        if ($before -cne $expected[$label] -or (Read-Sha $exe) -cne $pe -or (Read-Sha $motion) -cne $vmd) {
            throw 'UV EXE/fixture preflight mismatch.'
        }
        $env:DTD_PMX_UV_TAPE_NONCE=$nonce
        $env:DTD_PMX_UV_TAPE_FIXTURE=$model
        $env:DTD_PMX_UV_TAPE_OUTPUT=Join-Path $case 'uv-load.bin'
        $env:DTD_PMX_UV_FIRST_MORPH=if ($tag.EndsWith('-b',[StringComparison]::Ordinal)) {'1'} else {'0'}
        Write-Host "Owned additional-UV case: $tag"
        & "$PSScriptRoot/Smoke-PublicDTD.ps1" -Workspace $work -PoseDirectory $case -ResidualScout -PmxCpuOnly -CpuGrid $model -CpuMotion $motion
        $out[$tag]=@{nonce=$nonce;fixture=$before;fixture_after=(Read-Sha $model);pe=$pe;pe_after=(Read-Sha $exe);vmd=$vmd;vmd_after=(Read-Sha $motion)}
        if (!(Test-Path -LiteralPath $env:DTD_PMX_UV_TAPE_OUTPUT -PathType Leaf)) { throw 'No owned native UV witness.' }
    }
    $out | ConvertTo-Json -Depth 5 -Compress | Set-Content -LiteralPath (Join-Path $root 'manifest.json') -Encoding utf8
    python (Join-Path $PSScriptRoot 'qualify_uv_load.py') $root
} finally {
    foreach ($k in $tapeKeys) { [Environment]::SetEnvironmentVariable($k,$saved[$k],'Process') }
    Remove-Item -LiteralPath $root -Force -Recurse -ErrorAction SilentlyContinue
}
