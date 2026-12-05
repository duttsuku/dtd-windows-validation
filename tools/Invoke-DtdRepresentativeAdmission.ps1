#requires -Version 7.2
# Separate two-arm GUI admission proof; no latency numbers or native history tape.
function Invoke-DtdRepresentativeAdmission {
 [CmdletBinding()]
 param(
   [Parameter(Mandatory)][string]$FixtureDirectory,
   [Parameter(Mandatory)][string]$Executable,
   [Parameter(Mandatory)][string]$PinnedPeSha256,
   [Parameter(Mandatory)][string]$PrivateOutput,
   [switch]$RunNativeAdmission,
   [switch]$RunRootWitness
 )
 $ErrorActionPreference='Stop'
 if(!$RunNativeAdmission -or !$IsWindows -or
    ![Environment]::Is64BitProcess -or $env:GITHUB_ACTIONS -cne 'true' -or
    $env:RUNNER_OS -cne 'Windows' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted' -or
    !$env:RUNNER_TEMP -or $PinnedPeSha256 -cnotmatch '^[a-f0-9]{64}$') {
    throw 'representative_native_hold'
 }
 $root=[IO.Path]::GetFullPath($env:RUNNER_TEMP).TrimEnd('\')+'\'
 $case=[IO.Path]::GetFullPath($PrivateOutput)
 $f=[IO.Path]::GetFullPath($FixtureDirectory)
 $pmx=Join-Path $f 'owned-sections.pmx'
 $seedVmd=Join-Path $f 'owned-sections.vmd'
 $timedVmd=Join-Path $f 'owned-diverse-18k-motion.vmd'
 $exe=[IO.Path]::GetFullPath($Executable)
 $pins=@{
  'pmx'='a0986a1ad0666d5fcaf8aba3cf2cc7d59b83fca72b03ae25b0bc3a1cbff03411';
  'seedVmd'='d549052e45cb35ad0ef4003b946625c8494de7953a7178fc203fd98a051ea358';
  'timedVmd'='734e5c865f782b29fd0c0ec09136cfbd64fcd95223d7d910c714a7317457af61';
  'exe'=$PinnedPeSha256
 }
 $size=@{pmx=1235;seedVmd=1285;timedVmd=2060474}
 $files=@{pmx=$pmx;seedVmd=$seedVmd;timedVmd=$timedVmd;exe=$exe}
 $holds=@{};$envSaved=@{};$generation=[Collections.Generic.HashSet[string]]::new()
 $neutral=@(
 'DTD_VMD_REP_ROOT_WITNESS','DTD_VMD_REIMPORT_TAPE','DTD_VMD_REIMPORT_OUTPUT','DTD_VMD_MULTI_TAPE','DTD_VMD_MULTI_VMD',
 'DTD_VMD_MULTI_NONCE','DTD_VMD_MULTI_OUTPUT','DTD_VMD_PACKED_BONES','DTD_VMD_PACKED_FIXTURE',
 'DTD_VMD_FRAME41_SNAPSHOT','DTD_VMD_TAIL_HINT','DTD_VMD_TAPE','DTD_VMD_PACKED_TAPE',
 'DTD_VMD_PACKED_BOUNDARY_TAPE','DTD_VMD_BONE_SNAPSHOT','DTD_VMD_BONE_SNAPSHOT_FIXTURE_SHA256',
 'DTD_VMD_GENERIC_RECEIPT_OUTPUT','DTD_VMD_GENERIC_RECEIPT_VMD','DTD_VMD_GENERIC_RECEIPT_CASE_SHA256',
 'DTD_VMD_GENERIC_RECEIPT_NONCE','DTD_VMD_GENERIC_HISTORY_TAPE','DTD_VMD_GENERIC_HISTORY_OUTPUT',
 'DTD_VMD_GENERIC_HISTORY_VMD','DTD_VMD_GENERIC_HISTORY_CASE_SHA256','DTD_VMD_GENERIC_HISTORY_NONCE',
 'DTD_VMD_GENERIC_HISTORY_PROFILE','DTD_VMD_LEGACY_GENERIC_SNAPSHOT','DTD_VMD_LEGACY_GENERIC_SNAPSHOT_OWNED_SHA256'
 )
 foreach($key in $neutral){$envSaved[$key]=[Environment]::GetEnvironmentVariable($key,'Process')}
 function Scoped([string]$path,[bool]$existing) {
   $p=[IO.Path]::GetFullPath($path)
   if(!$p.StartsWith($root,[StringComparison]::OrdinalIgnoreCase) -or $existing -ne (Test-Path -LiteralPath $p)) {
      throw 'representative_scope'
   }
   $d=if($existing){$p}else{[IO.Path]::GetDirectoryName($p)}
   while(!$d.Equals($root.TrimEnd('\'),[StringComparison]::OrdinalIgnoreCase)) {
      $i=Get-Item -LiteralPath $d
      if($i.LinkType -or (0 -ne ($i.Attributes -band [IO.FileAttributes]::ReparsePoint))){throw 'representative_link'}
      $d=[IO.Path]::GetDirectoryName($d)
      if(!$d){throw 'representative_scope'}
   }
   return $p
 }
 function DigestHeld([IO.FileStream]$h) {
   $h.Position=0
   $v=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($h)).ToLowerInvariant()
   $h.Position=0
   return $v
 }
 function Pin([string]$label,[string]$path) {
   $p=Scoped $path $true
   if((Get-Item -LiteralPath $p) -isnot [IO.FileInfo]){throw 'representative_file'}
   $holds[$label]=[IO.File]::Open($p,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)
 }
 function ClearNeutral {
   foreach($key in $neutral){[Environment]::SetEnvironmentVariable($key,$null,'Process')}
 }
 try {
   foreach($label in @('pmx','seedVmd','timedVmd','exe')){
      Pin $label $files[$label]
      if(($size.ContainsKey($label) -and $holds[$label].Length -ne $size[$label]) -or
         (DigestHeld $holds[$label]) -cne $pins[$label]){throw 'representative_input_pin'}
   }
   $case=Scoped $case $false
   $null=New-Item -ItemType Directory -Path $case
   $seedRoot=Join-Path $case 'seed';$null=New-Item -ItemType Directory -Path $seedRoot
   $seed=Join-Path $seedRoot 'owned-ui-representative-seed.pmm'
   ClearNeutral
   $null=Invoke-DtdRepresentativeAdmissionEditor -CreateSeed -Context @{
      directory=$seedRoot;seed=$seed;pmx=$pmx;vmd=$seedVmd;exe=$exe
   }
   Pin 'seed' $seed
   $magic=[byte[]]::new(30)
   if($holds.seed.Length -lt 1024 -or $holds.seed.Length -gt 8000000 -or $holds.seed.Read($magic,0,30) -ne 30 -or
      ![Text.Encoding]::ASCII.GetString($magic).StartsWith("Polygon Movie maker 0002"+[char]0,[StringComparison]::Ordinal)){
       throw 'representative_seed_not_native_v2'
   }
   $seedSha=DigestHeld $holds.seed
   ClearNeutral
   $probeDir=Join-Path $case 'seed-probe'
   $null=New-Item -ItemType Directory -Path $probeDir
   $probe=Invoke-DtdRepresentativeAdmissionEditor -ProbeSeed -Context @{
      directory=$probeDir;seed=$seed;pmx=$pmx;vmd=$seedVmd;exe=$exe
   }
   if($probe -isnot [Collections.IDictionary] -or $probe.reopened_frame -ne 37 -or
      $probe.initial_undo -ne $false -or $probe.initial_redo -ne $false -or
      $probe.begin -le 0 -or $probe.end -le $probe.begin -or $probe.exit_end -le $probe.end -or
      $probe.exit_kind -cnotin @('clean_exit','owned_dirty_discard') -or
      (DigestHeld $holds.seed) -cne $seedSha -or
      !$generation.Add(([string]$probe.pid)+':'+([string]$probe.birth))){throw 'representative_seed_readback_scope'}
   $rows=[ordered]@{}
   $previous=$probe.exit_end;$hz=$probe.frequency
   $modes=@(0,1)
   for($i=0;$i -lt $modes.Count;$i++){
      ClearNeutral
      $mode=$modes[$i]
      $env:DTD_VMD_LEGACY_GENERIC_SNAPSHOT=[string]$mode
      if($mode){$env:DTD_VMD_LEGACY_GENERIC_SNAPSHOT_OWNED_SHA256=$pins.timedVmd}
      $tag=if($mode){'on'}else{'off'}
      $d=Join-Path $case $tag
      $null=New-Item -ItemType Directory -Path $d
      $nonce=[guid]::NewGuid().ToString('N')
      $route=Join-Path $d 'vmd-representative-route.bin'
      $env:DTD_VMD_GENERIC_RECEIPT_OUTPUT=$route
      $env:DTD_VMD_GENERIC_RECEIPT_VMD=$timedVmd
      $env:DTD_VMD_GENERIC_RECEIPT_CASE_SHA256=$pins.timedVmd
      $env:DTD_VMD_GENERIC_RECEIPT_NONCE=$nonce
      if($RunRootWitness){$env:DTD_VMD_REP_ROOT_WITNESS=Join-Path $d 'vmd-root-witness.bin'}
      $r=Invoke-DtdRepresentativeAdmissionEditor -Context @{
         directory=$d;seed=$seed;pmx=$pmx;vmd=$timedVmd;exe=$exe;mode=$mode;nonce=$nonce
      }
      $route=Scoped $route $true
      $sealed=Get-Item -LiteralPath $route
      if($sealed -isnot [IO.FileInfo] -or $sealed.Length -ne 192){throw 'representative_native_route_missing'}
      if($RunRootWitness){
         $witness=Get-Item -LiteralPath (Scoped $env:DTD_VMD_REP_ROOT_WITNESS $true)
         if($witness -isnot [IO.FileInfo] -or $witness.Length -ne 468){throw 'native_root_witness_missing'}
      }
      if($r -isnot [Collections.IDictionary] -or $r.reopened_frame -ne 37 -or $r.action.actual_frame -ne 41 -or
         $r.initial_undo -ne $false -or $r.initial_redo -ne $false -or $r.undo_redo_followup -ne $true -or
         $r.action.begin -le $previous -or $r.action.ready -le $r.action.begin -or $r.exit_end -le $r.action.ready -or
         !$generation.Add(([string]$r.pid)+':'+([string]$r.birth))){throw 'representative_qualified_arm_missing'}
      if($hz -le 0 -or $r.frequency -ne $hz){throw 'representative_clock_domain'}
      foreach($label in $pins.Keys) {
         if((DigestHeld $holds[$label]) -cne $pins[$label]){throw 'representative_input_changed'}
      }
      if((DigestHeld $holds.seed) -cne $seedSha){throw 'representative_seed_changed'}
      $r.mode=$mode;$r.nonce=$nonce
      $previous=$r.exit_end
      $rows[$tag]=$r
   }
   $m=@{scope='representative_admission_only';exe_sha=$pins.exe;fixture_sha=$pins.timedVmd;
        seed_sha=$seedSha;clock_frequency=$hz;arms=$rows;seed_probe=$probe}
   $d=[IO.File]::Open((Join-Path $case 'representative-admission.private.json'),[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
   try {
      $bytes=[Text.Encoding]::UTF8.GetBytes(($m|ConvertTo-Json -Depth 9 -Compress))
      $d.Write($bytes,0,$bytes.Length)
   } finally {$d.Dispose()}
 } finally {
   foreach($h in $holds.Values){$h.Dispose()}
   foreach($key in $neutral){[Environment]::SetEnvironmentVariable($key,$envSaved[$key],'Process')}
 }
}
