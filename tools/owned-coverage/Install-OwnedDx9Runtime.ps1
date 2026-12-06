param([string]$UnusedWorkspace)
$ErrorActionPreference='Stop'
if (!$IsWindows -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted') { throw 'Isolated hosted Windows required' }
$dx = Join-Path $env:RUNNER_TEMP 'directx_Jun2010_redist.exe'
$unpack = Join-Path $env:RUNNER_TEMP 'directx_Jun2010'
$null = New-Item -ItemType Directory -Path $unpack
Invoke-WebRequest -Uri 'https://download.microsoft.com/download/8/4/a/84a35bf1-dafe-4ae8-82af-ad2ae20b6b14/directx_Jun2010_redist.exe' -OutFile $dx -TimeoutSec 90
$sign = Get-AuthenticodeSignature -LiteralPath $dx
if ($sign.Status -ne 'Valid' -or $sign.SignerCertificate.Subject -notmatch 'Microsoft Corporation') {
    throw 'The legacy Microsoft runtime signature was not validated.'
}
$p = Start-Process -FilePath $dx -ArgumentList "/Q /T:$unpack" -Wait -PassThru
if ($p.ExitCode -ne 0) { throw "DirectX extraction failed ($($p.ExitCode))." }
$p = Start-Process -FilePath (Join-Path $unpack 'DXSETUP.exe') -ArgumentList '/silent' -Wait -PassThru
if ($p.ExitCode -ne 0) { throw "DirectX install failed ($($p.ExitCode))." }
