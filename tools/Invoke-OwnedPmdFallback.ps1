#requires -Version 7.2
# Dot-source after Invoke-DtdOwnedPmdEditor.ps1. Held; no implicit launch.
function Invoke-DtdOwnedPmdControl {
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
 $known=@{'owned-pmd-control.pmd'='8bd8e4826e82f01a5d2a4d5ef244cf1c2981864fbbe9e2604c25d70cf4676ac2';'owned-pmd-control.vmd'='f13f04c3cba7f1efd2d2a316c064b10b5da2e8a65afa1ed083cd30882a5d0746'}
 $cases=@(@{name='off';mode=0},@{name='on';mode=1})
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
 $new+=@('DTD_VMD_OWNED_PMD_GRAPH_OUT')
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
       $exactSize=if($asset -ceq 'owned-pmd-control.pmd'){2003}else{518}
       if($holds[$asset].Length -ne $exactSize -or (Hash-Held $holds[$asset]) -cne $known[$asset]){
          throw 'generic_authored_fixture_pin'
       }
    }
    $out=Check-Path $out $false
    $null=New-Item -ItemType Directory -Path $out
    $manifest=[ordered]@{}
    foreach($c in $cases){
      Clear-DiagnosticVars
      $d=Join-Path $out $c.name
      $null=New-Item -ItemType Directory -Path $d
      $nonce=[guid]::NewGuid().ToString('N')
      $actual=$known['owned-pmd-control.vmd']
      $motion=$files['owned-pmd-control.vmd']
      $route=Join-Path $d 'vmd-generic-route.bin'
      $env:DTD_VMD_LEGACY_GENERIC_SNAPSHOT=[string]$c.mode
      $env:DTD_VMD_LEGACY_GENERIC_SNAPSHOT_OWNED_SHA256=$actual
      $env:DTD_VMD_GENERIC_RECEIPT_OUTPUT=$route
      $env:DTD_VMD_GENERIC_RECEIPT_VMD=$motion
      $env:DTD_VMD_GENERIC_RECEIPT_CASE_SHA256=$actual
      $env:DTD_VMD_GENERIC_RECEIPT_NONCE=$nonce
      $env:DTD_VMD_OWNED_PMD_GRAPH_OUT=Join-Path $d 'pmd-graph.bin'
      $ctx=@{directory=$d;pmd=$files['owned-pmd-control.pmd'];vmd=$motion;exe=$files.exe;frame=37;nonce=$nonce;mode=$c.mode}
      $r=Invoke-DtdOwnedPmdEditor -Context $ctx
      if($r -isnot [Collections.IDictionary] -or !$births.Add(([string]$r.pid)+':'+([string]$r.birth))) {
          throw 'pmd_duplicate_native_actor'
      }
      $bind=@{case=$c.name;mode=$c.mode;frame=37;nonce=$nonce;pmd=$known['owned-pmd-control.pmd'];
              vmd=$actual;authorized_sha=$actual;pe=$PinnedPeSha256}
      foreach($k in $bind.Keys) {
         if($r.Contains($k)){throw 'generic_child_overrode_pin'}
         $r[$k]=$bind[$k]
      }
      $readbacks=@{pmd='owned-pmd-control.pmd';vmd='owned-pmd-control.vmd';pe='exe'}
      foreach($k in $readbacks.Keys) {
         $after=Hash-Held $holds[$readbacks[$k]]
         if($after -cne $bind[$k]){throw 'generic_pinned_input_changed'}
         $r[$k+'_after']=$after
      }
      Get-SealShape $route 192 192
      Get-SealShape (Join-Path $d 'pmd-graph.bin') 164 164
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
