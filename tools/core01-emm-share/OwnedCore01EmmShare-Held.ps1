#requires -Version 7.2
# Helper functions only. No action on import, no app start, no UI actions.
function Assert-Core01LockRoot([string]$OwnedRoot) {
  if(!$IsWindows -or ![Environment]::Is64BitProcess -or
     $env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_OS -cne 'Windows' -or
     $env:RUNNER_ENVIRONMENT -cne 'github-hosted' -or !$env:RUNNER_TEMP -or
     $env:DTD_CORE01_HELD_EMM_SHARE -cne 'approved_after_native_positive'){
    throw 'core01_share_host_scope'
  }
  $retainedTemp=Get-Item -LiteralPath $env:RUNNER_TEMP -Force -ErrorAction Stop
  if($retainedTemp -isnot [IO.DirectoryInfo] -or (($retainedTemp.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0)){
      throw 'core01_share_root_boundary'
  }
  $boundary=$retainedTemp.FullName.TrimEnd('\')
  $temp=$boundary+'\'
  $root=[IO.Path]::GetFullPath($OwnedRoot).TrimEnd('\')
  if(!$root.StartsWith($temp,[StringComparison]::OrdinalIgnoreCase) -or $root.Length -ge 193 -or
     $root -cnotmatch '^[A-Za-z]:\\[ -~]+\\core01-emm-lock-[a-f0-9]{32}$'){
    throw 'core01_share_root'
  }
  for($p=Get-Item -LiteralPath $root -Force -ErrorAction Stop;;$p=$p.Parent){
    if($p -isnot [IO.DirectoryInfo] -or (($p.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0)){
        throw 'core01_share_root_chain'
    }
    $current=$p.FullName.TrimEnd('\')
    if($current.Equals($boundary,[StringComparison]::OrdinalIgnoreCase)){break}
    if(!$current.StartsWith($temp,[StringComparison]::OrdinalIgnoreCase) -or $null -eq $p.Parent){
        throw 'core01_share_root_chain'
    }
  }
  return $root
}

function Assert-Core01SharePath([string]$Root,[string]$Relative,[bool]$Directory) {
  if($Relative -cnotin @('seed','locked','unlocked','seed/unmapped.emm','locked/save-as.emm',
      'unlocked/save-as.emm','proof/native-reopen-draw-proof.json','proof')){
    throw 'core01_share_fixed_paths_only'
  }
  $p=Join-Path $Root $Relative
  $x=Get-Item -LiteralPath $p -Force -ErrorAction Stop
  if($x.PSIsContainer -ne $Directory -or ($x.Attributes -band [IO.FileAttributes]::ReparsePoint)){
    throw 'core01_share_path_type'
  }
  if(!$Directory){
    $parent=Get-Item -LiteralPath (Split-Path $p -Parent) -Force -ErrorAction Stop
    if(!$parent.PSIsContainer -or ($parent.Attributes -band [IO.FileAttributes]::ReparsePoint)){
      throw 'core01_share_path_parent'
    }
  }
  return $p
}

function Get-Core01ShareHash([IO.Stream]$Stream) {
  if($Stream.Length -lt 20 -or $Stream.Length -gt 32768){throw 'core01_share_emm_bounds'}
  $Stream.Position=0
  $sha=[Security.Cryptography.SHA256]::Create()
  try{[Convert]::ToHexString($sha.ComputeHash($Stream)).ToLowerInvariant()}finally{$sha.Dispose()}
}

function Read-Core01SharePrerequisite([string]$Root,[string]$SameExeSha) {
  if($SameExeSha -cnotmatch '^[a-f0-9]{64}$'){throw 'core01_share_exact_pe'}
  $p=Assert-Core01SharePath $Root 'proof/native-reopen-draw-proof.json' $false
  $f=[IO.File]::Open($p,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::None)
  try {
    if($f.Length -lt 40 -or $f.Length -gt 4096){throw 'core01_share_positive_size'}
    $r=[IO.StreamReader]::new($f)
    try {$positive=$r.ReadToEnd()|ConvertFrom-Json -ErrorAction Stop}finally{$r.Dispose()}
  }finally{$f.Dispose()}
  if($positive.kind -cne 'core01-owned-normal-autosave-reopen-native-draw-v1' -or
     $positive.exeSha256 -cne $SameExeSha -or $positive.synthetic -isnot [bool] -or
     !$positive.synthetic -or $positive.nativeReopen -isnot [bool] -or !$positive.nativeReopen -or
     $positive.exactMapping -isnot [bool] -or !$positive.exactMapping -or
     $positive.authored_d3d_ok -lt 1 -or $positive.control_default_d3d_ok -lt 1){
    throw 'core01_share_no_matching_native_positive'
  }
}

function Initialize-OwnedCore01ShareArms {
  [CmdletBinding()]
  param([Parameter(Mandatory)][string]$OwnedRoot,[Parameter(Mandatory)][string]$SameExeSha,
        [Parameter(Mandatory)][string]$StockUnmappedSeedSha)
  $ErrorActionPreference='Stop'
  $root=Assert-Core01LockRoot $OwnedRoot
  $null=Assert-Core01SharePath $root 'proof' $true
  Read-Core01SharePrerequisite $root $SameExeSha
  $null=Assert-Core01SharePath $root 'seed' $true
  if($StockUnmappedSeedSha -cnotmatch '^[a-f0-9]{64}$'){throw 'core01_share_seed_pin_shape'}
  $p=Assert-Core01SharePath $root 'seed/unmapped.emm' $false
  foreach($arm in 'locked','unlocked'){
    $q=Assert-Core01SharePath $root $arm $true
    if(Get-ChildItem -LiteralPath $q -Force -ErrorAction Stop|Select-Object -First 1){
      throw 'core01_share_arms_must_start_empty'
    }
  }
  $f=[IO.File]::Open($p,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)
  try {
    if((Get-Core01ShareHash $f) -cne $StockUnmappedSeedSha){throw 'core01_share_seed_pin'}
    foreach($arm in 'locked','unlocked'){
      $q=Assert-Core01SharePath $root $arm $true
      $dst=[IO.File]::Open((Join-Path $q 'save-as.emm'),[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
      try {$f.Position=0;$f.CopyTo($dst)}finally{$dst.Dispose()}
    }
  }finally{$f.Dispose()}
}

function Test-OwnedCore01EmmWriteOpen {
  # This probes only GENERIC_WRITE sharing rights using OPEN_EXISTING. No data is written or deleted.
  [CmdletBinding()]
  param([Parameter(Mandatory)][string]$OwnedRoot,
        [Parameter(Mandatory)][ValidateSet('locked','unlocked')][string]$Arm)
  $ErrorActionPreference='Stop'
  $root=Assert-Core01LockRoot $OwnedRoot
  $null=Assert-Core01SharePath $root $Arm $true
  $p=Assert-Core01SharePath $root ($Arm+'/save-as.emm') $false
  if(!('Core01EmmWriteOpenProbeV1' -as [type])){
    Add-Type -TypeDefinition @'
using System.Runtime.InteropServices;
using Microsoft.Win32.SafeHandles;
public static class Core01EmmWriteOpenProbeV1 {
 [DllImport("kernel32",ExactSpelling=true,SetLastError=true,CharSet=CharSet.Unicode)]
 static extern SafeFileHandle CreateFileW(string path,uint access,uint share,System.IntPtr security,
     uint disposition,uint attrs,System.IntPtr template);
 public static int ExistingGenericWrite(string path) {
   // GENERIC_WRITE, all normal shares, OPEN_EXISTING, FILE_FLAG_OPEN_REPARSE_POINT.
   using(var h=CreateFileW(path,0x40000000u,7u,System.IntPtr.Zero,3u,0x00200000u,System.IntPtr.Zero)){
     int error=Marshal.GetLastWin32Error();
     return h.IsInvalid?error:0;
   }
 }
}
'@
  }
  return [Core01EmmWriteOpenProbeV1]::ExistingGenericWrite($p)
}

function Open-OwnedCore01EmmReadFence {
  [CmdletBinding()]
  param([Parameter(Mandatory)][string]$OwnedRoot,[Parameter(Mandatory)][string]$SameExeSha,
        [Parameter(Mandatory)][string]$StockUnmappedSeedSha)
  $ErrorActionPreference='Stop'
  $root=Assert-Core01LockRoot $OwnedRoot
  $null=Assert-Core01SharePath $root 'proof' $true
  Read-Core01SharePrerequisite $root $SameExeSha
  $null=Assert-Core01SharePath $root 'locked' $true
  $p=Assert-Core01SharePath $root 'locked/save-as.emm' $false
  $f=[IO.File]::Open($p,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)
  try {
    if((Get-Core01ShareHash $f) -cne $StockUnmappedSeedSha){throw 'core01_share_lock_seed'}
    if((Test-OwnedCore01EmmWriteOpen $root locked) -ne 32 -or
       (Test-OwnedCore01EmmWriteOpen $root unlocked) -ne 0){throw 'core01_share_lock_not_isolated'}
    # Caller must Dispose in finally. Return a wrapper, not an enumerable result.
    return [pscustomobject]@{ReadFence=$f;OriginalSha=$StockUnmappedSeedSha}
  } catch {$f.Dispose();throw}
}
