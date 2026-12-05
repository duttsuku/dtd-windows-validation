param([Parameter(Mandatory)][string]$Workspace)
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$true
if (!$IsWindows -or $env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_OS -cne 'Windows' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted') {
    throw 'Owned hosted Windows CPU-only observation required.'
}
$root=(Resolve-Path -LiteralPath $Workspace).Path
$sink=Get-Item -LiteralPath (Join-Path $root 'source/out/ci/build/Release/dtd_pmx_cpu_sink.exe')
if ($sink -isnot [IO.FileInfo] -or $sink.LinkType -or $sink.Length -le 0) { throw 'Owned observer binary missing.' }
$output=Join-Path $env:RUNNER_TEMP ('dtd-sink-'+[guid]::NewGuid().ToString('N')+'.jsonl')
$original=[Environment]::GetEnvironmentVariable('OMP_NUM_THREADS','Process')
try {
    [Environment]::SetEnvironmentVariable('OMP_NUM_THREADS',$null,'Process')
    & $sink.FullName --sdef-pair | Set-Content -LiteralPath $output -Encoding utf8
    python (Join-Path $PSScriptRoot 'qualify_owned_sdef_pair.py') $output
} finally {
    [Environment]::SetEnvironmentVariable('OMP_NUM_THREADS',$original,'Process')
    Remove-Item -LiteralPath $output -Force -ErrorAction SilentlyContinue
}
