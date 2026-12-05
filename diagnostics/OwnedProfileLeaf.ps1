# Private input only, publishes no raw capture data.
function Measure-DtdOwnedProfileLeaf {
 [CmdletBinding()]
 param([Parameter(Mandatory)][hashtable]$Trace,[Parameter(Mandatory)]$Stopped,
  [Parameter(Mandatory)]$Window,[Parameter(Mandatory)]$ClockProof,
  [Parameter(Mandatory)][string]$Helper,[Parameter(Mandatory)][string]$HelperSha,
  [Parameter(Mandatory)][uint32[]]$CandidateTids,[hashtable]$ExactWitness,
  [hashtable]$StableNameWitness,[switch]$BothSdkLossVerified,[switch]$NoKnownXperfLoss)
 try {
  if (!$BothSdkLossVerified -or !$NoKnownXperfLoss -or $Trace.Active -or
      $ClockProof.status -cne 'raw_qpc_anchors_verified' -or $Window.label -cne 'ray-off-stopped' -or
      $Window.frequency -ne [Diagnostics.Stopwatch]::Frequency -or
      $Window.inner_begin -le $Stopped.trace_begin_qpc -or $Window.inner_end -ge $Stopped.trace_stop_qpc -or
      $Stopped.merge.session_token -cne $Trace.Token -or $Stopped.merge.output_absent_before -ne $true -or
      $Stopped.raw.file.file_id -ceq $Stopped.merged.file.file_id -or $Stopped.raw.file.sha256 -ceq $Stopped.merged.file.sha256 -or
      $CandidateTids.Count -lt 1 -or $CandidateTids.Count -gt 16 -or
      @($CandidateTids | Sort-Object -Unique).Count -ne $CandidateTids.Count) { return @{status='leaf_scope_unverified'} }
  $path=Resolve-TracePinnedTool $Helper $HelperSha
  $labels=@{'d3d10warp.dll'=0;'d3d12warp.dll'=0;'d3d9.dll'=1;'d3d9on12.dll'=1;'ntdll.dll'=2;
            'vcomp140.dll'=3;'mikudancestudio.exe'=4;'dxgi.dll'=5;'d3d11.dll'=6;'d3d12.dll'=6;
            'kernelbase.dll'=6;'kernel32.dll'=6}
  $mod=[Collections.Generic.List[object]]::new();$seen=@{}
  if ($ExactWitness -and $ExactWitness.Pid -eq $Window.pid -and
      $ExactWitness.Birth -eq $Window.process_created_100ns) {
   foreach ($m in $ExactWitness.Modules) {
    if (!$labels.ContainsKey($m.image) -or $seen.ContainsKey($m.image) -or
        $m.before.Count -ne 3 -or $m.after.Count -ne 3 -or
        ($m.before -join '|') -cne ($m.after -join '|') -or
        $m.before[2] -cnotmatch '^[0-9a-f]{64}$' -or
        ($m.image -ceq 'mikudancestudio.exe' -and $m.attestation -cne 'pinned_dtd') -or
        ($m.image -cne 'mikudancestudio.exe' -and $m.attestation -cne 'microsoft_signed')) { continue }
    $seen[$m.image]=$true
    $mod.Add(@([long]$m.before[0],[long]$m.before[1],$labels[$m.image],2))
   }
  }
  if ($StableNameWitness -and $StableNameWitness.Pid -eq $Window.pid -and
      $StableNameWitness.Birth -eq $Window.process_created_100ns) {
   # Weak but explicit: caller must provide same-process, before/after owned snapshots.
   foreach ($m in $StableNameWitness.Modules) {
    if (!$labels.ContainsKey($m.image) -or $seen.ContainsKey($m.image) -or
        $m.before.Count -ne 2 -or $m.after.Count -ne 2 -or
        ($m.before -join '|') -cne ($m.after -join '|')) { continue }
    $seen[$m.image]=$true
    $mod.Add(@([long]$m.before[0],[long]$m.before[1],$labels[$m.image],1))
   }
  }
  $raw0=Get-TraceOwnedFileSnapshot -Trace $Trace -Role kernel
  $merge0=Get-TraceOwnedFileSnapshot -Trace $Trace -Role merged
  Assert-TraceSnapshotMatch -Observed $raw0.file -Pinned $Stopped.raw.file
  Assert-TraceSnapshotMatch -Observed $merge0.file -Pinned $Stopped.merged.file
  $a=@($Trace.Leaf,[string]$Window.pid,[string]$Window.frequency,[string]$Stopped.trace_begin_qpc,
       [string]$Stopped.trace_stop_qpc,[string]$Window.inner_begin,[string]$Window.inner_end,[string]$CandidateTids.Count)
  $a+=@($CandidateTids | ForEach-Object {[string]$_})
  $a+=@([string]$mod.Count)
  foreach ($m in $mod) { foreach ($item in $m) { $a+=@([string]$item) } }
  $r=Invoke-TraceNativeBounded -Exe $path -Arguments $a -TimeoutMs 50000
  $raw1=Get-TraceOwnedFileSnapshot -Trace $Trace -Role kernel
  $merge1=Get-TraceOwnedFileSnapshot -Trace $Trace -Role merged
  Assert-TraceSnapshotMatch -Observed $raw1.file -Pinned $Stopped.raw.file
  Assert-TraceSnapshotMatch -Observed $merge1.file -Pinned $Stopped.merged.file
  $result=$r.Out | ConvertFrom-Json -ErrorAction Stop
  if ($r.Code -eq 0 -and $result.status -ceq 'owned_profile_leaf_counts') {
   $names=@('warp','dx9','ntdll','vcomp','dtd','dxgi','other','unknown')
   $trusted=[ordered]@{};$candidate=[ordered]@{}
   foreach ($n in $names) { $trusted[$n]=[long]$result.trusted_leaf.$n;$candidate[$n]=[long]$result.candidate_leaf.$n }
   return @{status='owned_profile_leaf_counts';profile_rows=[long]$result.profile_rows
      unverified_generation_rows=[long]$result.unverified_generation_rows;unknown_image_rows=[long]$result.unknown_image_rows
      verified_generations=[int]$result.verified_generations;verified_modules=[int]$result.verified_modules
      candidate_modules=[int]$result.candidate_modules;trusted_leaf=$trusted;candidate_leaf=$candidate}
  }
  if ($r.Code -eq 2 -and $result.reason -cin @('arguments','bounds','owned_path','open_trace','header_clock_or_loss',
        'consume_or_bound','event_layout','no_profile_rows') -and $result.first_layout -cin @('none','profile','thread','image')) {
   return @{status='owned_profile_leaf_unverified';reason=$result.reason;first_layout=$result.first_layout;
      layout_rejects=[int]$result.layout_rejects}
  }
 } catch {}
 return @{status='owned_profile_leaf_unverified';reason='proof_transport'}
}

function Get-DtdStableModuleNameSnapshot([Diagnostics.Process]$Editor,[string]$PinnedEditorSha,[string]$SignedSliceSource) {
    try {
        $Editor.Refresh()
        if (!$IsWindows -or $env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted' -or
            $Editor.HasExited -or (Get-FileHash -LiteralPath $Editor.MainModule.FileName).Hash -ine $PinnedEditorSha) { return $null }
        $born=$Editor.StartTime.ToFileTimeUtc()
        $allowed=@('d3d10warp.dll','d3d12warp.dll','d3d9.dll','d3d9on12.dll','ntdll.dll','vcomp140.dll',
                   'mikudancestudio.exe','dxgi.dll','d3d11.dll','d3d12.dll','kernelbase.dll','kernel32.dll')
        $signed=@{}
        $checks=@{}
        $native=$false
        try {
            if (!(('DtdSignedMappedSlice' -as [type]))) { Add-Type -Path $SignedSliceSource -ErrorAction Stop }
            $native=$null -ne ('DtdSignedMappedSlice' -as [type])
        } catch {}
        $system32=[IO.Path]::GetFullPath((Join-Path $env:SystemRoot 'System32'))
        $map=@{}
        foreach ($m in $Editor.Modules) {
            $nm=$m.ModuleName.ToLowerInvariant()
            if ($nm -cin $allowed -and $m.BaseAddress.ToInt64() -gt 0 -and $m.ModuleMemorySize -gt 0) {
                if ($map.ContainsKey($nm)) { return $null }
                $map[$nm]=@{Range=@($m.BaseAddress.ToInt64(),[long]$m.ModuleMemorySize);Path=[IO.Path]::GetFullPath($m.FileName)}
                if ($nm -cin @('d3d10warp.dll','d3d12warp.dll','d3d9.dll','d3d9on12.dll','ntdll.dll')) {
                    $checks[$nm]='native_not_available'
                    if (!$native) { continue }
                    $path=$map[$nm].Path
                    $expected=[IO.Path]::GetFullPath((Join-Path $system32 $nm))
                    if ($path -ine $expected -or ([IO.File]::GetAttributes($path) -band [IO.FileAttributes]::ReparsePoint)) {
                        $checks[$nm]='not_regular_system_image';continue
                    }
                    $held=$null
                    try {
                        $held=[IO.File]::Open($path,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)
                        $s=Get-AuthenticodeSignature -LiteralPath $path
                        if ($s.Status -ne 'Valid' -or !$s.SignerCertificate -or
                            $s.SignerCertificate.GetNameInfo([Security.Cryptography.X509Certificates.X509NameType]::SimpleName,$false) -notin @('Microsoft Windows Publisher','Microsoft Windows','Microsoft Corporation')) {
                            $checks[$nm]='microsoft_signature_unverified';continue
                        }
                        $checks[$nm]=[DtdSignedMappedSlice]::Check([uint32]$Editor.Id,$m.BaseAddress.ToInt64(),[int]$m.ModuleMemorySize,$held)
                        if ($checks[$nm] -ceq 'signed_image_slices_match') {
                          $held.Position=0
                          $hash=(Get-FileHash -InputStream $held -Algorithm SHA256).Hash.ToLowerInvariant()
                          if($hash -cmatch '^[a-f0-9]{64}
            }
        }
        if (!$map.ContainsKey('mikudancestudio.exe') -or $Editor.HasExited -or $Editor.StartTime.ToFileTimeUtc() -ne $born) { return $null }
        return @{Pid=$Editor.Id;Birth=$born;NameMap=$map;Checks=$checks;Signed=$signed}
    } catch { return $null }
}
function Confirm-DtdStableModuleNameSnapshot($Before,$After) {
    if (!$Before -or !$After -or $Before.Pid -ne $After.Pid -or $Before.Birth -ne $After.Birth) { return $null }
    $stable=@(foreach ($k in $Before.NameMap.Keys) {
        $a=$Before.NameMap[$k];$b=$After.NameMap[$k]
        if ($b -and $a.Path -ieq $b.Path -and ($a.Range -join '|') -ceq ($b.Range -join '|')) {
            @{image=$k;before=$a.Range;after=$b.Range}
        }
    })
    $exact=@(foreach ($m in $stable) {
        $k=$m.image
        if ($Before.Signed[$k] -and $Before.Signed[$k] -ceq $After.Signed[$k]) {
            $a=@([long]$m.before[0],[long]$m.before[1],$Before.Signed[$k])
            @{image=$k;attestation='microsoft_signed';before=$a;after=$a}
        }
    })
    return @{Pid=$Before.Pid;Birth=$Before.Birth;Modules=$stable;Signed=$exact;
             Proof=@{before=$Before.Checks;after=$After.Checks;signed_mapped_images=$exact.Count}}
}
) {$signed[$nm]=$hash}
                        }
                    } catch { $checks[$nm]='proof_failed' }
                    finally { if ($held) { $held.Dispose() } }
                }
            }
        }
        if (!$map.ContainsKey('mikudancestudio.exe') -or $Editor.HasExited -or $Editor.StartTime.ToFileTimeUtc() -ne $born) { return $null }
        return @{Pid=$Editor.Id;Birth=$born;NameMap=$map}
    } catch { return $null }
}
function Confirm-DtdStableModuleNameSnapshot($Before,$After) {
    if (!$Before -or !$After -or $Before.Pid -ne $After.Pid -or $Before.Birth -ne $After.Birth) { return $null }
    $stable=@(foreach ($k in $Before.NameMap.Keys) {
        $a=$Before.NameMap[$k];$b=$After.NameMap[$k]
        if ($b -and $a.Path -ieq $b.Path -and ($a.Range -join '|') -ceq ($b.Range -join '|')) {
            @{image=$k;before=$a.Range;after=$b.Range}
        }
    })
    return @{Pid=$Before.Pid;Birth=$Before.Birth;Modules=$stable}
}
