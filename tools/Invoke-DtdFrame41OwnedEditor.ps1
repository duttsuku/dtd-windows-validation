# Dot-source only; exact disposable hosted runner.
function Invoke-DtdFrame41OwnedEditor {
 param([Parameter(Mandatory)][Collections.IDictionary]$Context,[switch]$CreateSeed)
 Set-StrictMode -Off
 $ErrorActionPreference='Stop'
 if(!$IsWindows -or ![Environment]::Is64BitProcess -or $env:GITHUB_ACTIONS -cne 'true' -or
    $env:RUNNER_ENVIRONMENT -cne 'github-hosted' -or !$env:RUNNER_TEMP){throw 'Disposable hosted Windows only.'}
 $root=[IO.Path]::GetFullPath($env:RUNNER_TEMP).TrimEnd('\')+'\'
 foreach($k in 'directory','seed','pmx','vmd','exe'){
   if(![IO.Path]::GetFullPath($Context[$k]).StartsWith($root,[StringComparison]::OrdinalIgnoreCase)){throw 'Path escaped owned runner temp.'}
 }
 if([IO.Path]::GetFileName($Context.seed) -cne 'owned-sections-frame37.pmm' -or $Context.seed.Length -ge 240){throw 'Wrong owned seed name/path.'}
 if(!$CreateSeed -and ($env:DTD_VMD_REIMPORT_TAPE -cne '1' -or $Context.nonce -cne $env:DTD_VMD_MULTI_NONCE -or
    $Context.vmd -cne $env:DTD_VMD_MULTI_VMD -or (Join-Path $Context.directory 'vmd-reimport.bin') -cne $env:DTD_VMD_REIMPORT_OUTPUT)){throw 'Wrong child scope.'}
 if(!('Core01OwnedNative' -as [type])){. (Join-Path $PSScriptRoot 'dtd-core01-owned-save-route.ps1');Set-StrictMode -Off}
 if(!('DtdCpuWindow' -as [type])){$null=Add-Type -Path (Join-Path $PSScriptRoot 'DtdCpuWindow.owned-vmd.cs')}
 if(!('DtdPublicWindow' -as [type])){$null=Add-Type -Path (Join-Path $PSScriptRoot 'DtdPublicWindow.multi.cs')}
 if(!('DtdMultiVmdUiFrame41' -as [type])){$null=Add-Type -Path (Join-Path $PSScriptRoot 'DtdMultiVmdUi.Frame41.cs')}
    $app=$null;$success=$false
    try {
        $app=Start-Process -FilePath $Context.exe -WorkingDirectory (Split-Path $Context.exe -Parent) -PassThru
        $id=[uint32]$app.Id
        $birth=$app.StartTime.ToFileTimeUtc()
        $hz=[Diagnostics.Stopwatch]::Frequency
        $wait=[Diagnostics.Stopwatch]::StartNew()
        $audioNotice=$false;$tid=0;$fixtureInfo=@{confirmed=$false}
        do {
            Start-Sleep -Milliseconds 30
            $app.Refresh()
            if ($app.HasExited) {throw 'Editor exited before owned UI.'}
            if(!$audioNotice){$audioNotice=[DtdPublicWindow]::AcknowledgeNoAudio($id)}
            $hwnd=[DtdPublicWindow]::FindEditor($id)
            if($hwnd -ne [IntPtr]::Zero){$tid=[DtdPublicWindow]::EditorThread($hwnd,$id)}
        } until ($tid -ne 0 -or $wait.ElapsedMilliseconds -ge 7000)
        if($hwnd -eq [IntPtr]::Zero -or !$app.MainModule.FileName.Equals($Context.exe,[StringComparison]::OrdinalIgnoreCase)){
            throw 'Could not bind owned editor executable and window.'
        }
        $tid=[DtdPublicWindow]::EditorThread($hwnd,$id)
        if (!$tid) {throw 'Owned HWND did not become ready.'}
        $null=[DtdPublicWindow]::ShowWindowAsync($hwnd,9)
        $null=[DtdPublicWindow]::SetForegroundWindow($hwnd)
        function Wait-OwnedForeground {
            $clock=[Diagnostics.Stopwatch]::StartNew()
            do {
               $app.Refresh()
               if($app.HasExited -or $app.StartTime.ToFileTimeUtc() -ne $birth) {throw 'Editor generation changed.'}
               if([DtdMultiVmdUiFrame41]::EditorForeground($hwnd) -and [DtdMultiVmdUiFrame41]::NoOwnedModal($hwnd,$id)){return}
               Start-Sleep -Milliseconds 20
            } until($clock.ElapsedMilliseconds -ge 2500)
            throw 'No modal-free exported editor foreground.'
        }
        function Assert-Editor {
            $app.Refresh()
            if ($app.HasExited -or $app.StartTime.ToFileTimeUtc() -ne $birth -or
                [DtdPublicWindow]::FindEditor($id) -ne $hwnd) {throw 'Editor generation changed.'}
            [DtdMultiVmdUiFrame41]::Verify($hwnd,$id,$tid)
            if (![DtdMultiVmdUiFrame41]::NoOwnedModal($hwnd,$id) -or [DtdCpuWindow]::PlayState($hwnd)) {
                throw 'Owned editor is not stopped and modal-free.'
            }
        }
        function Wait-Picker([bool]$model) {
            $clock=[Diagnostics.Stopwatch]::StartNew()
            do {
                $app.Refresh(); if($app.HasExited){throw 'Editor closed before picker.'}
                $p=if($model){[DtdPublicWindow]::FindModelPicker($hwnd,$id)}
                   else {[DtdCpuWindow]::FindMotionPicker($hwnd,$id)}
                if($p -ne [IntPtr]::Zero) {
                    if (![DtdMultiVmdUiFrame41]::PickerForeground($p,$hwnd,$id)) {throw 'Owned picker lost foreground.'}
                    return $p
                }
                Start-Sleep -Milliseconds 20
            } until($clock.ElapsedMilliseconds -ge 3500)
            throw 'Expected owned picker missing.'
        }
        function Wait-PickerClose([bool]$model,[IntPtr]$expected) {
            $clock=[Diagnostics.Stopwatch]::StartNew()
            do {
                $app.Refresh(); if($app.HasExited){throw 'Editor closed during import.'}
                $p=if($model){[DtdPublicWindow]::FindModelPicker($hwnd,$id)}
                   else {[DtdCpuWindow]::FindMotionPicker($hwnd,$id)}
                if($p -ne [IntPtr]::Zero -and $p -ne $expected){throw 'Owned picker replaced.'}
                if($p -eq [IntPtr]::Zero) {
                    if($model -and !$fixtureInfo.confirmed -and
                       ([DtdPublicWindow]::ConfirmFixtureDialog($id,'DTD-owned geometry and handoff fixture') -or [DtdPublicWindow]::ConfirmFixtureDialog($id,'DTD-owned diagnostic'))) {
                        $fixtureInfo.confirmed=$true
                        Start-Sleep -Milliseconds 30
                        continue
                    }
                    if($model -and !$fixtureInfo.confirmed){Start-Sleep -Milliseconds 30;continue}
                    if(![DtdMultiVmdUiFrame41]::NoOwnedModal($hwnd,$id)){throw 'Unexpected import modal.'}
                    if((!$model -or $fixtureInfo.confirmed) -and [DtdMultiVmdUiFrame41]::EditorForeground($hwnd)){Assert-Editor;return}
                }
                Start-Sleep -Milliseconds 20
            } until($clock.ElapsedMilliseconds -ge 10000)
            throw 'Owned editor did not complete picker action.'
        }
        function Assert-Model {
            Assert-Editor
            [DtdMultiVmdUiFrame41]::VerifySelectedGrid($hwnd,$id,$tid)
            if([DtdPublicWindow]::PoseMenuState($hwnd,$id) -cne 'ready'){throw 'Normal mode or MME-off changed.'}
        }
        function Read-Frame {
            Assert-Model
            return [DtdMultiVmdUiFrame41]::EngineFrameEcho($hwnd,$id,$tid)
        }
        function Seek([int]$k){
            Assert-Model
            [DtdMultiVmdUiFrame41]::Seek($hwnd,$id,$tid,$k)
            if((Read-Frame) -ne $k -or [DtdMultiVmdUiFrame41]::CurrentFrame($hwnd) -ne $k){
                throw 'Actual engine and GUI frame differ.'
            }
        }

        function Invoke-OwnedScenePicker([bool]$save) {
          Assert-Editor
          $command=if($save){208}else{205}
          $captions=if($save){@('save file','ファイルを保存する')}else{@('open file data','ファイルを読込')}
          if($save -eq (Test-Path -LiteralPath $Context.seed)){throw 'Unexpected PMM existence.'}
          if(![Core01OwnedNative]::Command($hwnd,$id,$tid,$command)){throw 'Ordinary PMM menu command unavailable.'}
          $clock=[Diagnostics.Stopwatch]::StartNew()
          $observed=$false
          $usable=$false
          $caption=$null
          $p=[IntPtr]::Zero
          do {
             $app.Refresh(); if($app.HasExited -or $app.StartTime.ToFileTimeUtc() -ne $birth){throw 'Editor generation changed.'}
             $found=@(foreach($label in $captions) {
                 $candidate=[Core01OwnedNative]::Dialog($hwnd,$hwnd,$id,$tid,$label)
                 if($candidate -ne [IntPtr]::Zero) {@{window=$candidate;label=$label}}
             })
             if($found.Count -gt 1){throw 'Ambiguous owned PMM chooser.'}
             if($found.Count -eq 1){
                 $observed=$true;$p=$found[0].window;$caption=$found[0].label
                 if([DtdMultiVmdUiFrame41]::PickerForeground($p,$hwnd,$id) -and [Core01OwnedNative]::HasFilename($p,$id,$tid)) {
                     $usable=$true;break
                 }
             }
             Start-Sleep -Milliseconds 25
          } while($clock.ElapsedMilliseconds -lt 6000)
          $step=if($save){'save'}else{'open'}
          if(!$observed){throw ('Exact owned PMM '+$step+' picker not observed.')}
          if(!$usable -or ![DtdMultiVmdUiFrame41]::PickerForeground($p,$hwnd,$id)){throw ('Owned PMM '+$step+' picker had no unique filename control: '+[Core01OwnedNative]::FilenameCounts($p,$id,$tid))}
          if(![Core01OwnedNative]::Filename($hwnd,$p,$id,$tid,$caption,$Context.seed)){throw ('Owned PMM '+$step+' path echo failed.')}
          if(![Core01OwnedNative]::Press($hwnd,$hwnd,$p,$id,$tid,$caption,1)){throw ('Owned PMM '+$step+' IDOK was not available.')}
          $clock.Restart()
          $want='MikuDanceStudio ['+$Context.seed+']'
          do {
             $app.Refresh(); if($app.HasExited -or $app.StartTime.ToFileTimeUtc() -ne $birth){throw 'Editor generation changed.'}
             $q=[Core01OwnedNative]::Dialog($hwnd,$hwnd,$id,$tid,$caption)
             if($q -ne [IntPtr]::Zero -and $q -ne $p){throw 'Unexpected owned PMM modal.'}
             if($q -eq [IntPtr]::Zero -and [DtdMultiVmdUiFrame41]::NoOwnedModal($hwnd,$id) -and
                [DtdMultiVmdUiFrame41]::EditorForeground($hwnd) -and [Core01OwnedNative]::Caption($hwnd) -ceq $want){Assert-Editor;return}
             Start-Sleep -Milliseconds 20
          } while($clock.ElapsedMilliseconds -lt 12000)
          throw 'Normal PMM picker did not complete with exact caption.'
        }
        function Check-History([bool]$undo,[bool]$redo){
           Assert-Model
           if([DtdMultiVmdUiFrame41]::ButtonEnabled($hwnd,400) -ne $undo -or [DtdMultiVmdUiFrame41]::ButtonEnabled($hwnd,401) -ne $redo){throw 'Wrong actual history availability.'}
        }
        function Read-Outcome([int]$tag,[long]$begin,[int]$before,[int]$want,[bool]$undo,[bool]$redo){
           $actual=Read-Frame
           Check-History $undo $redo
           if($actual -ne $want){throw 'Wrong actual post-action frame.'}
           $end=[Diagnostics.Stopwatch]::GetTimestamp()
           return @{tag=$tag;begin=$begin;end=$end;before_frame=$before;after_frame=$actual;
                    undo_enabled=$undo;redo_enabled=$redo;owned_editor=$true;modal_free=$true}
        }
        function Import-OwnedMotion {
           Assert-Model
           [DtdCpuWindow]::OpenMotionPicker($hwnd)
           $p=Wait-Picker $false
           $begin=[Diagnostics.Stopwatch]::GetTimestamp()
           [DtdCpuWindow]::SubmitMotionPicker($hwnd,$id,$p,$Context.vmd)
           Wait-PickerClose $false $p
           return $begin
        }

        Wait-OwnedForeground
        Assert-Editor
        if(![DtdPublicWindow]::EmptyModeValid($hwnd,$id,$true)){throw 'No known normal/MME-off configuration.'}
        $wait.Restart()
        while([DtdPublicWindow]::PoseMenuState($hwnd,$id) -cne 'ready' -and $wait.ElapsedMilliseconds -lt 2500){Start-Sleep -Milliseconds 25}
        if([DtdPublicWindow]::PoseMenuState($hwnd,$id) -cne 'ready'){throw 'Normal/MME state did not settle.'}
        if($CreateSeed){
           if(![DtdPublicWindow]::OpenModelPicker($hwnd,$id)){throw 'Native Model picker unavailable.'}
           $p=Wait-Picker $true
           [DtdPublicWindow]::SubmitModelPicker($hwnd,$id,$p,$Context.pmx)
           Wait-PickerClose $true $p
           [DtdMultiVmdUiFrame41]::SelectOwnedGrid($hwnd,$id,$tid)
           if((Read-Frame) -ne 0){throw 'Seed editor not at frame zero.'}
           Check-History $false $false
           Seek 37
           $null=Import-OwnedMotion
           if((Read-Frame) -ne 37){throw 'Seed import changed frame.'}
           Check-History $true $false
           Invoke-OwnedScenePicker $true
           if((Read-Frame) -ne 37){throw 'Save As changed seed frame.'}
        } else {
           if([Core01OwnedNative]::Caption($hwnd).Contains('[')){throw 'Fresh editor already has project identity.'}
           Invoke-OwnedScenePicker $false
           [DtdMultiVmdUiFrame41]::SelectOwnedGrid($hwnd,$id,$tid)
           $reopened=Read-Frame
           if($reopened -ne 37){throw 'Native reopened PMM did not remember frame 37.'}
           Check-History $false $false
           $u0=[DtdMultiVmdUiFrame41]::ButtonEnabled($hwnd,400)
           $r0=[DtdMultiVmdUiFrame41]::ButtonEnabled($hwnd,401)
           Seek 41
           $before=Read-Frame
           $begin=Import-OwnedMotion
           $actions=@(Read-Outcome 1 $begin $before 41 $true $false)
           Seek 46
           $before=Read-Frame
           $begin=[Diagnostics.Stopwatch]::GetTimestamp()
           [DtdMultiVmdUiFrame41]::InvokeFrame41History($hwnd,$id,$tid,400)
           $actions+=@(Read-Outcome 2 $begin $before 41 $false $true)
           $before=Read-Frame
           $begin=[Diagnostics.Stopwatch]::GetTimestamp()
           [DtdMultiVmdUiFrame41]::InvokeFrame41History($hwnd,$id,$tid,401)
           $actions+=@(Read-Outcome 3 $begin $before 41 $true $false)
        }
        Assert-Model
        if(![DtdPublicWindow]::PostPoseClose($hwnd,$id)){throw 'Owned graceful close unavailable.'}
        $wait.Restart()
        $confirmed=$false
        while(!$app.WaitForExit(70)){
          if($wait.ElapsedMilliseconds -gt 8500){throw 'Owned graceful close did not finish.'}
          if(!$CreateSeed -and !$confirmed){$confirmed=[DtdPublicWindow]::ConfirmOwnedPoseQuit($hwnd,$id)}
        }
        $exit=[Diagnostics.Stopwatch]::GetTimestamp()
        if($app.ExitCode -ne 0 -or (!$CreateSeed -and !$confirmed)){throw 'Normal appropriate dirty/clean exit not observed.'}
        $success=$true
        if(!$CreateSeed){return @{pid=$id;tid=$tid;birth=$birth;frequency=$hz;reopened_frame=$reopened;initial_undo=$u0;
                                 initial_redo=$r0;actions=$actions;exit_end=$exit}}
    } finally {
        if(!$success -and $app -and !$app.HasExited) {$app.Kill();$null=$app.WaitForExit(3000)}
    }
}

function Invoke-DtdFrame41SeedAndReimport {
 param([Parameter(Mandatory)][string]$FixtureDirectory,
       [Parameter(Mandatory)][string]$Executable,
       [Parameter(Mandatory)][string]$PrivateOutput,
       [switch]$RunNativeDiagnostic)
 Set-StrictMode -Off
 $ErrorActionPreference='Stop'
 if(!$RunNativeDiagnostic -or !$IsWindows -or ![Environment]::Is64BitProcess -or
    $env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted' -or !$env:RUNNER_TEMP){
   throw 'Requires explicit hosted Windows x64 opt-in.'
 }
 $root=[IO.Path]::GetFullPath($env:RUNNER_TEMP).TrimEnd('\')+'\'
 $audition=[IO.Path]::GetFullPath($PrivateOutput)
 function Assert-PrivatePath([string]$path,[bool]$exists) {
   $full=[IO.Path]::GetFullPath($path)
   if(!$full.StartsWith($root,[StringComparison]::OrdinalIgnoreCase) -or ($exists -ne (Test-Path -LiteralPath $full))){
      throw 'Owned path escaped runner or has wrong existence.'
   }
   $p=if($exists){$full}else{[IO.Path]::GetDirectoryName($full)}
   while(!$p.Equals($root.TrimEnd('\'),[StringComparison]::OrdinalIgnoreCase)){
     $i=Get-Item -LiteralPath $p
     if($i.LinkType -or ($i.Attributes -band [IO.FileAttributes]::ReparsePoint)){throw 'Linked owned path.'}
     $p=[IO.Path]::GetDirectoryName($p)
     if(!$p){throw 'Owned path hierarchy escaped runner.'}
   }
   return $full
 }
 $audition=Assert-PrivatePath $audition $false
 $pmx=Assert-PrivatePath (Join-Path $FixtureDirectory 'owned-sections.pmx') $true
 $vmd=Assert-PrivatePath (Join-Path $FixtureDirectory 'owned-sections.vmd') $true
 $exe=Assert-PrivatePath $Executable $true
 $keys=@('DTD_VMD_REIMPORT_TAPE','DTD_VMD_REIMPORT_OUTPUT','DTD_VMD_MULTI_TAPE','DTD_VMD_MULTI_VMD',
          'DTD_VMD_MULTI_NONCE','DTD_VMD_MULTI_OUTPUT','DTD_VMD_PACKED_BONES','DTD_VMD_PACKED_FIXTURE','DTD_VMD_FRAME41_SNAPSHOT',
          'DTD_VMD_TAIL_HINT','DTD_VMD_TAPE','DTD_VMD_PACKED_TAPE','DTD_VMD_PACKED_BOUNDARY_TAPE')
 $saved=@{};foreach($key in $keys){$saved[$key]=[Environment]::GetEnvironmentVariable($key,'Process')}
 $holds=[Collections.Generic.List[IO.FileStream]]::new()
 try {
   foreach($path in $pmx,$vmd,$exe){$holds.Add([IO.File]::Open($path,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read))}
   $pmxHash=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($holds[0])).ToLowerInvariant()
   $vmdHash=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($holds[1])).ToLowerInvariant()
   if($holds[0].Length -ne 1235 -or $holds[1].Length -ne 1285 -or
      $pmxHash -cne 'a0986a1ad0666d5fcaf8aba3cf2cc7d59b83fca72b03ae25b0bc3a1cbff03411' -or
      $vmdHash -cne 'd549052e45cb35ad0ef4003b946625c8494de7953a7178fc203fd98a051ea358'){throw 'Seed fixture identity mismatch.'}
   foreach($key in $keys){[Environment]::SetEnvironmentVariable($key,$null,'Process')}
   $null=New-Item -ItemType Directory -Path $audition
   $seed=Join-Path $audition 'owned-sections-frame37.pmm'
   $ctx=@{directory=$audition;seed=$seed;pmx=$pmx;vmd=$vmd;exe=$exe}
   Invoke-DtdFrame41OwnedEditor $ctx -CreateSeed
   $seed=Assert-PrivatePath $seed $true
   $holds.Add([IO.File]::Open($seed,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read))
   Invoke-DtdHeldFrame41Reimport -Seed $seed -FixtureDirectory (Split-Path $pmx -Parent) -Executable $exe -PrivateOutput (Join-Path $audition 'comparison') -RunNativeDiagnostic -Exercise {
      param($ChildContext)
      Invoke-DtdFrame41OwnedEditor $ChildContext
   }
 } finally {
   foreach($handle in $holds){$handle.Dispose()}
   foreach($key in $keys){[Environment]::SetEnvironmentVariable($key,$saved[$key],'Process')}
 }
}
