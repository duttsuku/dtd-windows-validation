param([Parameter(Mandatory)][string]$Workspace)
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$true
if (!$IsWindows -or $env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted') {
    throw 'Disposable GitHub-hosted Windows runner is required.'
}
$work=(Resolve-Path -LiteralPath $Workspace).Path
$root=Join-Path $env:RUNNER_TEMP ('dtd-toon-'+[guid]::NewGuid().ToString('N'))
$fixture=Join-Path $root 'fixture'
$exe=Join-Path $work 'source/out/ci/build/Release/MikuDanceStudio.exe'
$null=New-Item -ItemType Directory -Path $root
$names=@('DTD_VALIDATION_TOON_CACHE','DTD_VALIDATION_TOON_FILE','DTD_VALIDATION_TOON_VISUAL_DIR','DTD_DIRECT_THREAD_PROBE')
$saved=@{}
foreach ($n in $names) { $saved[$n]=[Environment]::GetEnvironmentVariable($n,'Process') }
function Read-Hash([string]$Path) {
    $file=Get-Item -LiteralPath $Path
    if ($file -isnot [IO.FileInfo] -or $file.LinkType -or $file.Length -le 0) { throw 'Missing or invalid private toon runner file.' }
    return (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
}
try {
    $null=& python "$PSScriptRoot/make_public_blend_fixture.py" $fixture
    $model=Join-Path $fixture 'opaque.pmx'
    $motion=Join-Path $fixture 'shared-loop.vmd'
    $h=@{exe=(Read-Hash $exe);pmx=(Read-Hash $model);vmd=(Read-Hash $motion)}
    $hashes=$h | ConvertTo-Json -Compress
    $env:DTD_DIRECT_THREAD_PROBE='0'
    $manifest=@{}
    $shadowApproved=$false
    foreach ($tag in 'off-a1','shadow','on-b','off-a2') {
        if ($tag -ceq 'on-b' -and !$shadowApproved) { throw 'Native matrix audit must approve before ON.' }
        $case=Join-Path $root $tag
        $null=New-Item -ItemType Directory -Path $case
        if ((Read-Hash $exe) -cne $h.exe -or (Read-Hash $model) -cne $h.pmx -or (Read-Hash $motion) -cne $h.vmd) {
            throw 'Same-EXE and exact fixture precondition failed.'
        }
        $env:DTD_VALIDATION_TOON_CACHE=switch ($tag) {'shadow' {'2'} 'on-b' {'1'} default {'0'}}
        $env:DTD_VALIDATION_TOON_FILE=Join-Path $case 'toon-native.csv'
        $env:DTD_VALIDATION_TOON_VISUAL_DIR=$case
        Write-Host "Owned toon stage: $tag"
        & "$PSScriptRoot/Smoke-PublicDTD.ps1" -Workspace $work -PoseDirectory $case -ResidualScout -PmxCpuOnly -CpuGrid $model -CpuMotion $motion
        $manifest[$tag]=@{exe=(Read-Hash $exe);pmx=(Read-Hash $model);vmd=(Read-Hash $motion);
            toon=(Read-Hash (Join-Path $case 'toon-native.csv'));pipeline=(Read-Hash (Join-Path $case 'pipeline.csv'))}
        $manifest | ConvertTo-Json -Depth 5 -Compress | Set-Content -LiteralPath (Join-Path $root 'checks.json') -Encoding utf8
        if ($tag -ceq 'shadow') {
            $audit=python "$PSScriptRoot/reduce_public_toon_compare.py" --audit-only $root $hashes
            $row=$audit | ConvertFrom-Json
            if ($row.status -cne 'shadow_safe_to_enable' -or $row.shadow_byte_checks -le 0) { throw 'Native shadow equivalence not established.' }
            $shadowApproved=$true
            Write-Host ('Shadow equality gate: '+($row | ConvertTo-Json -Compress))
        }
    }
    python "$PSScriptRoot/reduce_public_toon_compare.py" $root $hashes
} finally {
    foreach ($n in $names) { [Environment]::SetEnvironmentVariable($n,$saved[$n],'Process') }
    Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
}
