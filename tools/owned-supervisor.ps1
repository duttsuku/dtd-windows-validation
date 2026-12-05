# Source this private supervisor on a disposable Windows hosted runner only.
# The Observe scriptblock must drive normal owned editor UI, write fresh receipts, close the editor.
function Invoke-DtdMultiOwnedSupervisor {
    param(
      [Parameter(Mandatory)][string]$FixtureDirectory,
      [Parameter(Mandatory)][string]$Executable,
      [Parameter(Mandatory)][string]$PrivateRoot,
      [Parameter(Mandatory)][scriptblock]$Observe,
      [switch]$RunNativeDiagnostic
    )
    $ErrorActionPreference='Stop'
    if (!$RunNativeDiagnostic -or !$IsWindows -or ![Environment]::Is64BitProcess -or
        $env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted') {
        throw 'Requires opt-in on the disposable hosted Windows x64 runner.'
    }
    $runner=[IO.Path]::GetFullPath($env:RUNNER_TEMP).TrimEnd('\')+'\'
    $inside={param($p) $p.StartsWith($runner,[StringComparison]::OrdinalIgnoreCase)}
    $root=[IO.Path]::GetFullPath($PrivateRoot)
    if (!(& $inside $root) -or (Test-Path -LiteralPath $root)) {throw 'Unsafe or reused output root.'}
    $pmx=Get-Item -LiteralPath (Join-Path $FixtureDirectory 'owned-sections.pmx')
    $vmd=Get-Item -LiteralPath (Join-Path $FixtureDirectory 'owned-sections.vmd')
    $pe=Get-Item -LiteralPath $Executable
    foreach ($f in @($pmx,$vmd,$pe)) {
        if ($f -isnot [IO.FileInfo] -or $f.LinkType -or !(& $inside $f.FullName)) {
            throw 'Input must be a runner-local regular file.'
        }
    }
    $sha=@('a0986a1ad0666d5fcaf8aba3cf2cc7d59b83fca72b03ae25b0bc3a1cbff03411',
           'd549052e45cb35ad0ef4003b946625c8494de7953a7178fc203fd98a051ea358')
    $keys=@('DTD_VMD_MULTI_TAPE','DTD_VMD_MULTI_VMD','DTD_VMD_MULTI_OUTPUT','DTD_VMD_MULTI_NONCE',
            'DTD_VMD_PACKED_BONES','DTD_VMD_PACKED_FIXTURE','DTD_VMD_TAIL_HINT',
            'DTD_VMD_PACKED_TAPE','DTD_VMD_PACKED_BOUNDARY_TAPE','DTD_VMD_TAPE')
    $saved=@{}
    foreach ($k in $keys) {$saved[$k]=[Environment]::GetEnvironmentVariable($k,'Process')}
    $pins=[Collections.Generic.List[IO.FileStream]]::new()
    try {
        foreach ($f in @($pmx,$vmd)) {
            # Open before hashing; FileShare.Read omits both Write and Delete (runs throughout both children).
            $pins.Add([IO.File]::Open($f.FullName,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read))
        }
        $hash={param([IO.FileStream]$content)
            $content.Position=0
            $digest=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($content)).ToLowerInvariant()
            $content.Position=0
            return $digest
        }
        $pre=@((& $hash $pins[0]),(& $hash $pins[1]))
        if ($pins[0].Length -ne 1235 -or $pins[1].Length -ne 1285 -or
            $pre[0] -cne $sha[0] -or $pre[1] -cne $sha[1]) {throw 'Fixture SHA or size mismatch.'}
        $prefix=(Get-FileHash -LiteralPath $pe.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
        $null=New-Item -ItemType Directory -Path $root
        $manifest=@{}
        foreach($mode in 0,1) {
            $name=if($mode) {'on'} else {'off'}
            $d=Join-Path $root $name
            $null=New-Item -ItemType Directory -Path $d
            $env:DTD_VMD_MULTI_TAPE='1'
            $env:DTD_VMD_MULTI_VMD=$vmd.FullName
            $env:DTD_VMD_MULTI_OUTPUT=Join-Path $d 'vmd-multisection.bin'
            $env:DTD_VMD_MULTI_NONCE=[guid]::NewGuid().ToString('N')
            $env:DTD_VMD_PACKED_BONES=if($mode) {'1'} else {$null}
            $env:DTD_VMD_PACKED_FIXTURE=$null
            $env:DTD_VMD_TAIL_HINT=$null
            $env:DTD_VMD_PACKED_TAPE=$null
            $env:DTD_VMD_PACKED_BOUNDARY_TAPE=$null
            $env:DTD_VMD_TAPE=$null
            $context=@{mode=$mode; directory=$d; pmx=$pmx.FullName; vmd=$vmd.FullName; exe=$pe.FullName;
                       nonce=$env:DTD_VMD_MULTI_NONCE}
            $result=& $Observe $context
            if ($result -isnot [Collections.IDictionary]) {throw 'Expected one private UI receipt from the owned runner.'}
            $claimed=@{'mode'=$mode;'nonce'=$context.nonce;'pmx'=$pre[0];'vmd'=$pre[1];'pe'=$prefix}
            foreach($k in $claimed.Keys) {
                if($result.Contains($k)) {throw 'UI observer tried to replace supervisor identity.'}
                $result[$k]=$claimed[$k]
            }
            $actualFile=Get-Item -LiteralPath $env:DTD_VMD_MULTI_OUTPUT
            if($actualFile -isnot [IO.FileInfo] -or $actualFile.LinkType -or $actualFile.Length -ne 388) {
                throw 'Expected sealed native multi-section tape.'
            }
            $result.pmx_after=& $hash $pins[0]
            $result.vmd_after=& $hash $pins[1]
            $result.pe_after=(Get-FileHash -LiteralPath $pe.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
            if($result.pmx_after -cne $pre[0] -or $result.vmd_after -cne $pre[1] -or $result.pe_after -cne $prefix){
                throw 'Case executable or fixture identity changed.'
            }
            $manifest[$name]=$result
        }
        $manifest | ConvertTo-Json -Depth 12 -Compress |
            Set-Content -LiteralPath (Join-Path $root 'manifest.json') -Encoding utf8NoBOM
    } finally {
        foreach($f in $pins) {$f.Dispose()}
        foreach($k in $keys) {[Environment]::SetEnvironmentVariable($k,$saved[$k],'Process')}
    }
}
