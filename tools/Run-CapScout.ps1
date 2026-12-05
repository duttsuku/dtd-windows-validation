param([Parameter(Mandatory)][string]$Workspace)
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$true
if (!$IsWindows -or $env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted' -or !$env:RUNNER_TEMP) {
    throw 'Requires the hosted disposable Windows validation job.'
}
$work=(Resolve-Path -LiteralPath $Workspace).Path
$prefix=[IO.Path]::GetFullPath($env:RUNNER_TEMP).TrimEnd([IO.Path]::DirectorySeparatorChar) + [IO.Path]::DirectorySeparatorChar
if (!$work.StartsWith($prefix,[StringComparison]::OrdinalIgnoreCase)) { throw 'Expected disposable build path.' }
$release=Join-Path $work 'source/out/ci/build/Release'
$exe=Join-Path $release 'MikuDanceStudio.exe'
$config=Join-Path $release 'Data/mmconfig.ini'
if (Test-Path -LiteralPath $config) { throw 'Expected a newly built editor without mmconfig.ini.' }
$root=Join-Path $env:RUNNER_TEMP ('dtd-cap-'+[guid]::NewGuid().ToString('N'))
$null=New-Item -ItemType Directory -Path $root
$names=@('DTD_DIRECT_THREAD_PROBE','MIKUDANCESTUDIO_AB_STABLE_CAPTURE','MIKUDANCESTUDIO_VB_DUMP_DIR','MIKUDANCESTUDIO_AB_FREEZE_PHYSICS','DTD_PARKED_MODE','DTD_PARKED_FIXTURE','DTD_PARKED_MARKER','DTD_OWNED_FIXED_CAP_WAIT')
$saved=@{}
try {
    foreach ($n in $names) {
        $saved[$n]=[Environment]::GetEnvironmentVariable($n,'Process')
        [Environment]::SetEnvironmentVariable($n,$null,'Process')
    }
    $fixture=Join-Path $work 'public-cpu-fixture'
    python "$PSScriptRoot/make_public_cpu_fixture.py" $fixture
    $model=Join-Path $fixture 'grid-24576.pmx'; $motion=Join-Path $fixture 'shared-loop.vmd'
    function Get-Hash([string]$path) { return (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash.ToLowerInvariant() }
    $sha=[Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes('baseline: no Data/mmconfig.ini; no project; fresh process'))
    $baseline=@{exe=(Get-Hash $exe);pmx=(Get-Hash $model);vmd=(Get-Hash $motion);config=[Convert]::ToHexString($sha).ToLowerInvariant()}
    $cases=@()
    foreach ($policy in 0,1,0) {
        $cap=60
        $env:DTD_OWNED_FIXED_CAP_WAIT=[string]$policy
        if ((Get-Hash $exe) -cne $baseline.exe -or (Get-Hash $model) -cne $baseline.pmx -or (Get-Hash $motion) -cne $baseline.vmd) {
            throw 'Owned inputs changed between launches.'
        }
        if (Test-Path -LiteralPath $config) { throw 'Shared mutable config present before fresh launch.' }
        $case=Join-Path $root ('case-'+($cases.Count+1))
        $null=New-Item -ItemType Directory -Path $case
        & "$PSScriptRoot/Smoke-PublicDTD.ps1" -Workspace $work -PoseDirectory $case -ResidualScout -PmxCpuOnly -CpuGrid $model -CpuMotion $motion -PlaybackCap $cap
        $window=Get-Content -LiteralPath (Join-Path $case 'window.json') -Raw | ConvertFrom-Json -AsHashtable
        if (Test-Path -LiteralPath $config) {
            $reset=Get-Item -LiteralPath $config -Force
            if ($reset -isnot [IO.FileInfo] -or $reset.LinkType) { throw 'Invalid disposable editor config.' }
            Remove-Item -LiteralPath $config -Force
        }
        $identity=$baseline.Clone()
        $identity['process_created_100ns']=$window.process_created_100ns
        @{
            window=$window; identity=$identity; child_exit_ok=$true;
            control=@{cap=$cap;wait_policy=[int]$policy;before_checked=$window.observed_cap_menu_before;after_checked=$window.observed_cap_menu_after;normal=$true;mme=$false;recording=$false;capture_fence=$false};
            sealed_tape_sha256=(Get-Hash (Join-Path $case 'pipeline.csv'));
            sealed_pump_sha256=(Get-Hash (Join-Path $case 'pump.csv'));
            sealed_cap_sha256=(Get-Hash (Join-Path $case 'cap.csv'))
        } | ConvertTo-Json -Compress -Depth 10 | Set-Content -LiteralPath (Join-Path $case 'pacing.json') -Encoding utf8
        $cases+=$case
    }
    python "$PSScriptRoot/cap_replay_aba.py" @cases
    if ($LASTEXITCODE -ne 0) { throw 'Cap telemetry or matched replay comparison did not validate.' }
} finally {
    foreach ($n in $saved.Keys) { [Environment]::SetEnvironmentVariable($n,$saved[$n],'Process') }
    Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
}
