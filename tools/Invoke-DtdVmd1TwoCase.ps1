#requires -Version 7.2
# Dot-source only; no implicit launch. Use with generated V1 adapter.
function Invoke-DtdVmd1TwoCase {
 [CmdletBinding()]
 param([Parameter(Mandatory)][string]$FixtureDirectory,[Parameter(Mandatory)][string]$Executable,
       [Parameter(Mandatory)][string]$PinnedPeSha256,[Parameter(Mandatory)][string]$PrivateOutput,
       [switch]$RunNativeDiagnostic)
 $ErrorActionPreference='Stop'
 if(!$RunNativeDiagnostic -or !$IsWindows -or ![Environment]::Is64BitProcess -or
    $env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_OS -cne 'Windows' -or
    $env:RUNNER_ENVIRONMENT -cne 'github-hosted' -or !$env:RUNNER_TEMP -or
    $PinnedPeSha256 -cnotmatch '^[a-f0-9]{64}$'){throw 'owned_vmd1_opt_in_required'}
 $homeTemp=[IO.Path]::GetFullPath($env:RUNNER_TEMP).TrimEnd('\')+'\'
 $pins=@{
    pmx='8df3229c05540a326d41fdb77026d88a6b1f0a8e87c5c6ca317f479878543d44'
    vmd='c70a60a3a5a04a1d575f63fc3d1d17492559ba5aad03e5b1dea7c0362f136849'
    pe=$PinnedPeSha256
 }
 $holds=@{}
 $bak=@{}
 $ctl=@('DTD_VMD_LEGACY_GENERIC_SNAPSHOT','DTD_VMD_LEGACY_GENERIC_SNAPSHOT_OWNED_SHA256',
        'DTD_VMD1_WITNESS_INPUT','DTD_VMD1_WITNESS_OUTPUT','DTD_VMD1_WITNESS_NONCE')
 function Check-Node([string]$Path,[bool]$Exists){
    $f=[IO.Path]::GetFullPath($Path)
    if(!$f.StartsWith($homeTemp,[StringComparison]::OrdinalIgnoreCase) -or
       (Test-Path -LiteralPath $f) -ne $Exists -or $f.Length -ge 230){throw 'owned_vmd1_node_scope'}
    $p=if($Exists){$f}else{[IO.Path]::GetDirectoryName($f)}
    while(!$p.Equals($homeTemp.TrimEnd('\'),[StringComparison]::OrdinalIgnoreCase)){
        $item=Get-Item -LiteralPath $p
        if($item.LinkType -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)){
            throw 'owned_vmd1_link'
        }
        $p=[IO.Path]::GetDirectoryName($p)
        if(!$p){throw 'owned_vmd1_parent'}
    }
    return $f
 }
 function Digest([IO.FileStream]$F) {
    $F.Position=0
    $h=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($F)).ToLowerInvariant()
    $F.Position=0
    return $h
 }
 function Hold([string]$Kind,[string]$P) {
    $f=Check-Node $P $true
    $holds[$Kind]=[IO.File]::Open($f,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)
    if($Kind -ne 'seed' -and (Digest $holds[$Kind]) -cne $pins[$Kind]){throw 'owned_vmd1_input_pin'}
    return $f
 }
 function Clear-Modes {
    foreach($item in @(Get-ChildItem Env:)){
        if($item.Name -clike 'DTD_VMD_*' -or $item.Name -clike 'DTD_VMD1_*'){
            [Environment]::SetEnvironmentVariable($item.Name,$null,'Process')
        }
    }
 }
 foreach($item in @(Get-ChildItem Env:)){
    if($item.Name -clike 'DTD_VMD_*' -or $item.Name -clike 'DTD_VMD1_*'){$bak[$item.Name]=$item.Value}
 }
 foreach($key in $ctl){if(!$bak.ContainsKey($key)){$bak[$key]=$null}}
 try {
    Clear-Modes
    $out=Check-Node $PrivateOutput $false
    $fixture=Check-Node $FixtureDirectory $true
    $null=New-Item -ItemType Directory -Path $out
    $pmx=Hold 'pmx' (Join-Path $fixture 'owned-v1.pmx')
    $motion=Hold 'vmd' (Join-Path $fixture 'owned-v1.vmd')
    $exe=Hold 'pe' $Executable
    if($holds.pmx.Length -ne 1211 -or $holds.vmd.Length -ne 523){throw 'owned_vmd1_input_width'}
    $seedPath=Check-Node (Join-Path $out 'owned-v1-frame37.pmm') $false
    $seedInfo=@{directory=$out;seed=$seedPath;pmx=$pmx;vmd=$motion;exe=$exe;seedFrame=37;frame=37}
    Invoke-DtdVmd1OwnedEditor -Context $seedInfo -CreateSeed
    $seed=Hold 'seed' $seedPath
    $h=$holds.seed
    $prefix=[byte[]]::new(30)
    if($h.Length -lt 1024 -or $h.Length -gt 8000000 -or $h.Read($prefix,0,30) -ne 30 -or
       ![Text.Encoding]::ASCII.GetString($prefix).StartsWith("Polygon Movie maker 0002"+[char]0,[StringComparison]::Ordinal)){
        throw 'owned_vmd1_native_seed_v2'
    }
    $pins.seed=Digest $h
    $manifest=[ordered]@{}
    foreach($m in 0,1){
        Clear-Modes
        $name=if($m){'on'}else{'off'}
        $d=Join-Path $out $name
        $null=New-Item -ItemType Directory -Path $d
        $nonce=[guid]::NewGuid().ToString('N')
        $env:DTD_VMD_LEGACY_GENERIC_SNAPSHOT=[string]$m
        # ON deliberately supplies correct V1 digest so lack of authorization is not the cause.
        if($m){$env:DTD_VMD_LEGACY_GENERIC_SNAPSHOT_OWNED_SHA256=$pins.vmd}
        $env:DTD_VMD1_WITNESS_INPUT=$motion
        $env:DTD_VMD1_WITNESS_OUTPUT=Join-Path $d 'vmd1-route.bin'
        $env:DTD_VMD1_WITNESS_NONCE=$nonce
        $ctx=@{directory=$d;seed=$seed;pmx=$pmx;vmd=$motion;exe=$exe;frame=37;seedFrame=37;mode=$m;nonce=$nonce}
        $r=Invoke-DtdVmd1OwnedEditor -Context $ctx
        if($r -isnot [Collections.IDictionary] -or $r.actions.Count -ne 1 -or !(Test-Path -LiteralPath $env:DTD_VMD1_WITNESS_OUTPUT)){
            throw 'owned_vmd1_route_or_action_missing'
        }
        foreach($k in 'pmx','vmd','pe','seed'){
            $after=Digest $holds[$k]
            if($after -cne $pins[$k] -or $r.Contains($k) -or $r.Contains($k+'_after')){throw 'owned_vmd1_pin_changed'}
            $r[$k]=$pins[$k];$r[$k+'_after']=$after
        }
        $r['nonce']=$nonce;$r['mode']=$m
        $manifest[$name]=$r
    }
    $path=Join-Path $out 'manifest.json'
    $m=[IO.File]::Open($path,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
    try {
        $data=[Text.UTF8Encoding]::new($false).GetBytes(($manifest | ConvertTo-Json -Depth 12 -Compress))
        $m.Write($data,0,$data.Length);$m.Flush($true)
    } finally {$m.Dispose()}
 } finally {
    foreach($handle in $holds.Values){$handle.Dispose()}
    Clear-Modes
    foreach($key in $bak.Keys){[Environment]::SetEnvironmentVariable($key,$bak[$key],'Process')}
 }
}
