#requires -Version 7.2
# Held external UI comparison. Requires validation receipt, same executable
# and real native PMM seed from the preceding admission sibling arms.
function Invoke-DtdRepresentativeAbba {
 [CmdletBinding()]
 param(
   [Parameter(Mandatory)][string]$FixtureDirectory,
   [Parameter(Mandatory)][string]$Executable,
   [Parameter(Mandatory)][string]$PinnedPeSha256,
   [Parameter(Mandatory)][string]$PrivateOutput,
   [Parameter(Mandatory)][string]$AdmissionCase,
   [switch]$RunNativeTiming
 )
 $ErrorActionPreference='Stop'
 if(!$RunNativeTiming -or !$IsWindows -or
    ![Environment]::Is64BitProcess -or $env:GITHUB_ACTIONS -cne 'true' -or
    $env:RUNNER_OS -cne 'Windows' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted' -or
    !$env:RUNNER_TEMP -or $PinnedPeSha256 -cnotmatch '^[a-f0-9]{64}$') {
    throw 'representative_native_hold'
 }
 $root=[IO.Path]::GetFullPath($env:RUNNER_TEMP).TrimEnd('\')+'\'
 $case=[IO.Path]::GetFullPath($PrivateOutput)
 $admission=[IO.Path]::GetFullPath($AdmissionCase).TrimEnd('\')
 $f=[IO.Path]::GetFullPath($FixtureDirectory)
 $pmx=Join-Path $f 'owned-sections.pmx'
 $timedVmd=Join-Path $f 'owned-representative-ui-motion.vmd'
 $exe=[IO.Path]::GetFullPath($Executable)
 $pins=@{
  'pmx'='a0986a1ad0666d5fcaf8aba3cf2cc7d59b83fca72b03ae25b0bc3a1cbff03411';
  'timedVmd'='dac9059affd2eea8f47a1fa3308adf015aec568193d798c0299a76e0b0a5abae';
  'exe'=$PinnedPeSha256
 }
 $size=@{pmx=1235;timedVmd=2726474}
 $files=@{pmx=$pmx;timedVmd=$timedVmd;exe=$exe}
 $holds=@{};$envSaved=@{};$generation=[Collections.Generic.HashSet[string]]::new()
 $neutral=@(
 'DTD_VMD_REIMPORT_TAPE','DTD_VMD_REIMPORT_OUTPUT','DTD_VMD_MULTI_TAPE','DTD_VMD_MULTI_VMD',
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
 function JsonHeld([IO.FileStream]$h) {
   if($h.Length -lt 2 -or $h.Length -gt 32768){throw 'admission_metadata_size'}
   $h.Position=0
   $reader=[IO.StreamReader]::new($h,[Text.UTF8Encoding]::new($false,$true),$true,1024,$true)
   try {return ($reader.ReadToEnd() | ConvertFrom-Json -AsHashtable -Depth 16 -ErrorAction Stop)}
   finally {$reader.Dispose();$h.Position=0}
 }
 function ClearNeutral {
   foreach($key in $neutral){[Environment]::SetEnvironmentVariable($key,$null,'Process')}
 }
 try {
   foreach($label in @('pmx','timedVmd','exe')){
      Pin $label $files[$label]
      if(($size.ContainsKey($label) -and $holds[$label].Length -ne $size[$label]) -or
         (DigestHeld $holds[$label]) -cne $pins[$label]){throw 'representative_input_pin'}
   }
   $case=Scoped $case $false
   $admission=Scoped $admission $true
   $fixtureDir=Scoped $f $true
   $parent=[IO.Path]::GetDirectoryName($case)
   if((Get-Item -LiteralPath $admission) -isnot [IO.DirectoryInfo] -or
      ![string]::Equals([IO.Path]::GetDirectoryName($admission),$parent,[StringComparison]::OrdinalIgnoreCase) -or
      ![string]::Equals([IO.Path]::GetDirectoryName($fixtureDir),$parent,[StringComparison]::OrdinalIgnoreCase)){
       throw 'admission_scope_not_same_job_siblings'
   }
   $seed=Join-Path (Join-Path $admission 'seed') 'owned-ui-representative-seed.pmm'
   Pin 'seed' $seed
   Pin 'admission_manifest' (Join-Path $admission 'representative-admission.private.json')
   Pin 'admission_validated' (Join-Path $admission 'representative-admission-validated.private.json')
   $magic=[byte[]]::new(30)
   if($holds.seed.Length -lt 1024 -or $holds.seed.Length -gt 8000000 -or $holds.seed.Read($magic,0,30) -ne 30 -or
      ![Text.Encoding]::ASCII.GetString($magic).StartsWith("Polygon Movie maker 0002"+[char]0,[StringComparison]::Ordinal)){
       throw 'representative_seed_not_native_v2'
   }
   $seedSha=DigestHeld $holds.seed
   $rawSha=DigestHeld $holds.admission_manifest
   $validatedSha=DigestHeld $holds.admission_validated
   $raw=JsonHeld $holds.admission_manifest
   $qualified=JsonHeld $holds.admission_validated
   $expectedFields=@('status','exe_sha','fixture_sha','seed_sha','admission_manifest_sha','stock_rows',
                     'snapshot_rows','visible_early_and_late_match','elapsed_comparison')
   if($qualified -isnot [Collections.IDictionary] -or $qualified.Count -ne $expectedFields.Count -or
      @($expectedFields | Where-Object {!$qualified.Contains($_)}).Count -ne 0 -or
      $qualified.status -cne 'representative_admission_qualified' -or
      $qualified.exe_sha -cne $pins.exe -or $qualified.fixture_sha -cne $pins.timedVmd -or
      $qualified.seed_sha -cne $seedSha -or $qualified.admission_manifest_sha -cne $rawSha -or
      ($qualified.stock_rows -isnot [long] -and $qualified.stock_rows -isnot [int]) -or $qualified.stock_rows -ne 0 -or
      ($qualified.snapshot_rows -isnot [long] -and $qualified.snapshot_rows -isnot [int]) -or $qualified.snapshot_rows -ne 24000 -or
      $qualified.visible_early_and_late_match -isnot [bool] -or !$qualified.visible_early_and_late_match -or
      $qualified.elapsed_comparison -isnot [bool] -or $qualified.elapsed_comparison){
       throw 'representative_admission_receipt_not_bound'
   }
   if($raw.scope -cne 'representative_admission_only' -or $raw.exe_sha -cne $pins.exe -or
      $raw.fixture_sha -cne $pins.timedVmd -or $raw.seed_sha -cne $seedSha -or
      $raw.arms -isnot [Collections.IDictionary] -or $raw.arms.Count -ne 2 -or
      !$raw.arms.Contains('off') -or !$raw.arms.Contains('on') -or
      $raw.seed_probe -isnot [Collections.IDictionary] -or $raw.seed_probe.exit_end -ge $raw.arms.off.action.begin -or
      $raw.clock_frequency -ne [Diagnostics.Stopwatch]::Frequency -or
      $raw.arms.off.exit_end -le 0 -or $raw.arms.on.exit_end -le $raw.arms.off.exit_end){
       throw 'representative_admission_wrong_case'
   }
   $admissionIdentities=@(
      (([string]$raw.seed_probe.pid)+':'+([string]$raw.seed_probe.birth)),
      (([string]$raw.arms.off.pid)+':'+([string]$raw.arms.off.birth)),
      (([string]$raw.arms.on.pid)+':'+([string]$raw.arms.on.birth))
   )
   $null=New-Item -ItemType Directory -Path $case
   $rows=[Collections.Generic.List[object]]::new()
   $previous=$raw.arms.on.exit_end;$hz=$raw.clock_frequency
   $modes=@(0,1,1,0)
   for($i=0;$i -lt $modes.Count;$i++){
      ClearNeutral
      $mode=$modes[$i]
      $env:DTD_VMD_LEGACY_GENERIC_SNAPSHOT=[string]$mode
      if($mode){$env:DTD_VMD_LEGACY_GENERIC_SNAPSHOT_OWNED_SHA256=$pins.timedVmd}
      $d=Join-Path $case ('arm-'+($i+1))
      $null=New-Item -ItemType Directory -Path $d
      $r=Invoke-DtdRepresentativeEditor -Context @{
         directory=$d;seed=$seed;pmx=$pmx;vmd=$timedVmd;exe=$exe;mode=$mode
      }
      if($r -isnot [Collections.IDictionary] -or $r.reopened_frame -ne 37 -or $r.timing.actual_frame -ne 41 -or
         $r.initial_undo -ne $false -or $r.initial_redo -ne $false -or $r.undo_redo_followup -ne $true -or
         $r.timing.begin -le $previous -or $r.timing.ready -le $r.timing.begin -or $r.exit_end -le $r.timing.ready -or
         $admissionIdentities -ccontains (([string]$r.pid)+':'+([string]$r.birth)) -or
         !$generation.Add(([string]$r.pid)+':'+([string]$r.birth))){throw 'representative_qualified_arm_missing'}
      if($hz -le 0 -or $r.frequency -ne $hz){throw 'representative_clock_domain'}
      foreach($label in $pins.Keys) {
         if((DigestHeld $holds[$label]) -cne $pins[$label]){throw 'representative_input_changed'}
      }
      if((DigestHeld $holds.seed) -cne $seedSha -or (DigestHeld $holds.admission_manifest) -cne $rawSha -or
         (DigestHeld $holds.admission_validated) -cne $validatedSha){throw 'representative_admission_inputs_changed'}
      $r.mode=$mode;$r.arm=$i+1
      $r.milliseconds=1000.0*($r.timing.ready-$r.timing.begin)/$hz
      $previous=$r.exit_end
      $rows.Add($r)
   }
   # Reject drift/direction ambiguity; show latencies without deriving a pass
   # unless the preregistered decision function is separately applied.
   $m=@{order=@('A','B','B','A');exe_sha=$pins.exe;fixture_sha=$pins.timedVmd;
        seed_sha=$seedSha;clock_frequency=$hz;arms=$rows;admission_prequalified=$true;
        admission_manifest_sha=$rawSha;admission_validated_sha=$validatedSha;
        route_corroboration='same_job_same_pe_sibling_arms'}
   $d=[IO.File]::Open((Join-Path $case 'representative-timing.private.json'),[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
   try {
      $bytes=[Text.Encoding]::UTF8.GetBytes(($m|ConvertTo-Json -Depth 9 -Compress))
      $d.Write($bytes,0,$bytes.Length)
   } finally {$d.Dispose()}
 } finally {
   foreach($h in $holds.Values){$h.Dispose()}
   foreach($key in $neutral){[Environment]::SetEnvironmentVariable($key,$envSaved[$key],'Process')}
 }
}
