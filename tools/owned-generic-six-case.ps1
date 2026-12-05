#requires -Version 7.2
# Dot-source after Invoke-DtdGenericOwnedEditor.ps1. Held; no implicit launch.
function Invoke-DtdGenericSixCase {
 [CmdletBinding()]
 param([Parameter(Mandatory)][string]$FixtureDirectory,[Parameter(Mandatory)][string]$Executable,
       [Parameter(Mandatory)][string]$PinnedPeSha256,[Parameter(Mandatory)][string]$PrivateOutput,
       [switch]$RunNativeDiagnostic)
 $ErrorActionPreference='Stop'
 if(!$RunNativeDiagnostic -or !$IsWindows -or ![Environment]::Is64BitProcess -or
    $env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_OS -cne 'Windows' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted' -or
    !$env:RUNNER_TEMP -or $PinnedPeSha256 -cnotmatch '^[a-f0-9]{64}$') {
    throw 'generic_owned_runner_opt_in_required'
 }
 $temp=[IO.Path]::GetFullPath($env:RUNNER_TEMP).TrimEnd('\')+'\'
 $out=[IO.Path]::GetFullPath($PrivateOutput)
 $fixtures=[IO.Path]::GetFullPath($FixtureDirectory)
 $exe=[IO.Path]::GetFullPath($Executable)
 $known=@{
    'owned-admission.pmx'='e5c3ac29be7800bc44d906acdc32d4ba5e393c86fcdb83378f99e0fbf4d0f2a2';
    'canonical-a.vmd'='4a730aeb1fbe02e8999c8678b232a8ec885aec3853ed956c9a3792b2850b602f';
    'canonical-b.vmd'='a8ab1a5f78a28ebefa3b83cb5e7fc6936911caacb5b45bc59559d55be439fb94';
    'late-full15.vmd'='a9517274e8ef3bccb8133d55e517221b91900c36a95248b8f118e930f35760f6'
 }
 $seedSpecs=@(
    @{id='seed-for-a';asset='canonical-b.vmd';seedFrame=37},
    @{id='seed-for-b';asset='canonical-a.vmd';seedFrame=37}
 )
 $cases=@(
    @{name='a-off';profile='a';seedId='seed-for-a';asset='canonical-a.vmd';frame=37;mode=0},
    @{name='a-on';profile='a';seedId='seed-for-a';asset='canonical-a.vmd';frame=37;mode=1},
    @{name='b-off';profile='b';seedId='seed-for-b';asset='canonical-b.vmd';frame=41;mode=0},
    @{name='b-on';profile='b';seedId='seed-for-b';asset='canonical-b.vmd';frame=41;mode=1},
    @{name='full15-off';profile='full15';seedId='seed-for-a';asset='late-full15.vmd';frame=37;mode=0},
    @{name='full15-on';profile='full15';seedId='seed-for-a';asset='late-full15.vmd';frame=37;mode=1}
 )
 $new=@(
 'DTD_VMD_LEGACY_GENERIC_SNAPSHOT','DTD_VMD_LEGACY_GENERIC_SNAPSHOT_OWNED_SHA256',
 'DTD_VMD_GENERIC_RECEIPT_OUTPUT','DTD_VMD_GENERIC_RECEIPT_VMD','DTD_VMD_GENERIC_RECEIPT_CASE_SHA256','DTD_VMD_GENERIC_RECEIPT_NONCE',
 'DTD_VMD_GENERIC_HISTORY_TAPE','DTD_VMD_GENERIC_HISTORY_OUTPUT','DTD_VMD_GENERIC_HISTORY_VMD','DTD_VMD_GENERIC_HISTORY_CASE_SHA256',
 'DTD_VMD_GENERIC_HISTORY_NONCE','DTD_VMD_GENERIC_HISTORY_PROFILE'
 )
 $other=@('DTD_VMD_REIMPORT_TAPE','DTD_VMD_REIMPORT_OUTPUT','DTD_VMD_MULTI_TAPE','DTD_VMD_MULTI_VMD',
          'DTD_VMD_MULTI_NONCE','DTD_VMD_MULTI_OUTPUT','DTD_VMD_PACKED_BONES','DTD_VMD_PACKED_FIXTURE',
          'DTD_VMD_FRAME41_SNAPSHOT','DTD_VMD_TAIL_HINT','DTD_VMD_TAPE','DTD_VMD_PACKED_TAPE',
          'DTD_VMD_PACKED_BOUNDARY_TAPE','DTD_VMD_BONE_SNAPSHOT','DTD_VMD_BONE_SNAPSHOT_FIXTURE_SHA256')
 $preserve=@{}
 foreach($key in ($new+$other)){$preserve[$key]=[Environment]::GetEnvironmentVariable($key,'Process')}
 $holds=@{};$files=@{};$generated=@{};$births=[Collections.Generic.HashSet[string]]::new()
 function Check-Path([string]$Path,[bool]$Existing) {
    $f=[IO.Path]::GetFullPath($Path)
    if(!$f.StartsWith($temp,[StringComparison]::OrdinalIgnoreCase) -or $Existing -ne (Test-Path -LiteralPath $f)){
        throw 'generic_owned_path_scope'
    }
    $p=if($Existing){$f}else{[IO.Path]::GetDirectoryName($f)}
    while(!$p.Equals($temp.TrimEnd('\'),[StringComparison]::OrdinalIgnoreCase)){
       $item=Get-Item -LiteralPath $p
       if($item.LinkType -or (0 -ne ($item.Attributes -band [IO.FileAttributes]::ReparsePoint))){throw 'generic_owned_link'}
       $p=[IO.Path]::GetDirectoryName($p)
       if(!$p){throw 'generic_owned_path_scope'}
    }
    return $f
 }
 function Hash-Held([IO.FileStream]$File) {
    $File.Position=0
    $hash=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($File)).ToLowerInvariant()
    $File.Position=0
    return $hash
 }
 function Pin-File([string]$Key,[string]$Path) {
    $f=Check-Path $Path $true
    if($holds.ContainsKey($Key) -or (Get-Item -LiteralPath $f) -isnot [IO.FileInfo]){throw 'generic_owned_invalid_pin'}
    $holds[$Key]=[IO.File]::Open($f,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)
    $files[$Key]=$f
 }
 function Clear-DiagnosticVars {
    foreach($key in ($new+$other)){[Environment]::SetEnvironmentVariable($key,$null,'Process')}
 }
 function Get-SealShape([string]$Path,[int]$Minimum,[int]$Maximum) {
    $f=Check-Path $Path $true
    $item=Get-Item -LiteralPath $f
    if($item -isnot [IO.FileInfo] -or $item.Length -lt $Minimum -or $item.Length -gt $Maximum){throw 'generic_native_receipt_shape'}
 }
 try {
    Pin-File 'exe' $exe
    if((Hash-Held $holds.exe) -cne $PinnedPeSha256){throw 'generic_pe_pin'}
    foreach($asset in $known.Keys){
       Pin-File $asset (Join-Path $fixtures $asset)
       $exactSize=if($asset -ceq 'owned-admission.pmx'){1330}else{1285}
       if($holds[$asset].Length -ne $exactSize -or (Hash-Held $holds[$asset]) -cne $known[$asset]){
          throw 'generic_authored_fixture_pin'
       }
    }
    $out=Check-Path $out $false
    $null=New-Item -ItemType Directory -Path $out
    foreach($seed in $seedSpecs){
      Clear-DiagnosticVars
      $id=[string]$seed.id
      $d=Join-Path $out $id
      $null=New-Item -ItemType Directory -Path $d
      $p=Join-Path $d ('owned-'+$id+'.pmm')
      $ctx=@{directory=$d;seed=$p;pmx=$files['owned-admission.pmx'];vmd=$files[$seed.asset];
             exe=$files.exe;seedFrame=37;frame=37}
      $null=Invoke-DtdGenericOwnedEditor -Context $ctx -CreateSeed
      Pin-File $id $p
      $f=$holds[$id]
      $magic=[byte[]]::new(30)
      if($f.Length -lt 1024 -or $f.Length -gt 8000000 -or $f.Read($magic,0,30) -ne 30 -or
         ![Text.Encoding]::ASCII.GetString($magic).StartsWith("Polygon Movie maker 0002"+[char]0,[StringComparison]::Ordinal)){
         throw 'generic_pmm_seed_native_v2'
      }
      $generated[$id]=Hash-Held $f
    }
    if($generated['seed-for-a'] -ceq $generated['seed-for-b']){throw 'generic_seed_content_not_distinct'}
    $manifest=[ordered]@{}
    foreach($c in $cases){
      Clear-DiagnosticVars
      $d=Join-Path $out $c.name
      $null=New-Item -ItemType Directory -Path $d
      $nonce=[guid]::NewGuid().ToString('N')
      $actual=$known[$c.asset]
      $motion=$files[$c.asset]
      $route=Join-Path $d 'vmd-generic-route.bin'
      $history=Join-Path $d 'vmd-generic-history.bin'
      $env:DTD_VMD_LEGACY_GENERIC_SNAPSHOT=[string]$c.mode
      if($c.mode){$env:DTD_VMD_LEGACY_GENERIC_SNAPSHOT_OWNED_SHA256=$actual}
      $env:DTD_VMD_GENERIC_RECEIPT_OUTPUT=$route
      $env:DTD_VMD_GENERIC_RECEIPT_VMD=$motion
      $env:DTD_VMD_GENERIC_RECEIPT_CASE_SHA256=$actual
      $env:DTD_VMD_GENERIC_RECEIPT_NONCE=$nonce
      $env:DTD_VMD_GENERIC_HISTORY_TAPE='1'
      $env:DTD_VMD_GENERIC_HISTORY_OUTPUT=$history
      $env:DTD_VMD_GENERIC_HISTORY_VMD=$motion
      $env:DTD_VMD_GENERIC_HISTORY_CASE_SHA256=$actual
      $env:DTD_VMD_GENERIC_HISTORY_NONCE=$nonce
      $historyProfile=@{a='A';b='B';full15='F'}[$c.profile]
      $env:DTD_VMD_GENERIC_HISTORY_PROFILE=$historyProfile
      $ctx=@{profile=$c.profile;historyProfile=$historyProfile;directory=$d;seed=$files[$c.seedId];pmx=$files['owned-admission.pmx'];
             vmd=$motion;exe=$files.exe;frame=$c.frame;seedFrame=37;nonce=$nonce}
      $r=Invoke-DtdGenericOwnedEditor -Context $ctx
      if($r -isnot [Collections.IDictionary] -or $r.reopened_frame -ne 37 -or $r.actions.Count -ne 3 -or
         !$births.Add(([string]$r.pid)+':'+([string]$r.birth))) {throw 'generic_ui_history_scope'}
      $bind=@{profile=$c.profile;history_profile=$historyProfile;case=$c.name;mode=$c.mode;frame=$c.frame;nonce=$nonce;
              pmx=$known['owned-admission.pmx'];vmd=$actual;pe=$PinnedPeSha256;pmm=$generated[$c.seedId];seed_case=$c.seedId}
      foreach($k in $bind.Keys) {
         if($r.Contains($k)){throw 'generic_child_overrode_pin'}
         $r[$k]=$bind[$k]
      }
      $readbacks=@{pmx='owned-admission.pmx';vmd=$c.asset;pe='exe';pmm=$c.seedId}
      foreach($k in $readbacks.Keys) {
         $after=Hash-Held $holds[$readbacks[$k]]
         if($after -cne $bind[$k]){throw 'generic_pinned_input_changed'}
         $r[$k+'_after']=$after
      }
      Get-SealShape $route 192 192
      foreach($suffix in '','.caller','.undo','.redo'){
         $n=if($suffix){188}else{424}
         Get-SealShape ($history+$suffix) $n $n
      }
      $manifest[$c.name]=$r
    }
    $m=[IO.File]::Open((Join-Path $out 'manifest.json'),[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
    try {
       $bytes=[Text.Encoding]::UTF8.GetBytes(($manifest|ConvertTo-Json -Depth 9 -Compress))
       $m.Write($bytes,0,$bytes.Length)
    } finally {$m.Dispose()}
 } finally {
    foreach($f in $holds.Values){$f.Dispose()}
    foreach($key in ($new+$other)){[Environment]::SetEnvironmentVariable($key,$preserve[$key],'Process')}
 }
}
