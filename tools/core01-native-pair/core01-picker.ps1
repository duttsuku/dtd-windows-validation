
# Held, only loaded by reviewed hosted synthetic CORE01 runner; no top-level calls.
function Invoke-OwnedCore01FreshProjectPicker {
 [CmdletBinding()]
 param([Parameter(Mandatory)][Diagnostics.Process]$App,
       [Parameter(Mandatory)][IntPtr]$Editor,[Parameter(Mandatory)][uint32]$Thread,
       [Parameter(Mandatory)][string]$OwnedRoot,[Parameter(Mandatory)][string]$Project,[switch]$Save)
 $ErrorActionPreference='Stop'
 if (!$IsWindows -or $env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_OS -cne 'Windows' -or
     $env:RUNNER_ENVIRONMENT -cne 'github-hosted' -or !$env:RUNNER_TEMP) {throw 'core01_held_host'}
 $root=[IO.Path]::GetFullPath($OwnedRoot)
 $tmp=[IO.Path]::GetFullPath($env:RUNNER_TEMP).TrimEnd('\')+'\'
 if(!$root.StartsWith($tmp,[StringComparison]::OrdinalIgnoreCase) -or $root -cnotmatch '^[A-Za-z]:\\[\x20-\x7e]+$') {throw 'core01_held_root'}
 $leaf=[IO.Path]::GetFileName($Project)
 $valid=@((Join-Path $root 'project/positive.pmm'))
 if(!$Save){$valid+=(Join-Path $root 'control/positive.pmm')}
 if($leaf -cne 'positive.pmm' -or [IO.Path]::GetFullPath($Project) -cnotin $valid -or
    $Project.Length -ge 240) {throw 'core01_held_project'}
 $Context=@{seed=[IO.Path]::GetFullPath($Project)}
 for($walk=Split-Path -Parent $Context.seed;$walk.StartsWith($tmp,[StringComparison]::OrdinalIgnoreCase);$walk=Split-Path -Parent $walk) {
    $dir=Get-Item -LiteralPath $walk -Force
    if(!$dir.PSIsContainer -or ($dir.Attributes -band [IO.FileAttributes]::ReparsePoint)){throw 'core01_held_link'}
 }
 $hwnd=$Editor;$id=[uint32]$App.Id;$tid=$Thread;$birth=$App.StartTime.ToFileTimeUtc()
 function Assert-Editor {
    $App.Refresh()
    if($App.HasExited -or $App.StartTime.ToFileTimeUtc() -ne $birth -or $App.MainWindowHandle -ne $hwnd -or
       [Core01OwnedNative]::Thread($hwnd,$id) -ne $tid -or
       ![DtdMultiVmdUiFrame41]::NoOwnedModal($hwnd,$id) -or ![DtdMultiVmdUiFrame41]::EditorForeground($hwnd) -or
       [DtdCpuWindow]::PlayState($hwnd)) {throw 'core01_held_actor'}
 }
 if($Save){
   $side=[IO.Path]::ChangeExtension($Context.seed,'.emm')
   foreach($leafpath in $Context.seed,$side){
     if(Test-Path -LiteralPath $leafpath){throw 'core01_held_not_fresh'}
   }
 } else {
   $file=Get-Item -LiteralPath $Context.seed -Force
   if($file.PSIsContainer -or ($file.Attributes -band [IO.FileAttributes]::ReparsePoint)){throw 'core01_held_input_type'}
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

 Invoke-OwnedScenePicker ([bool]$Save)
}
