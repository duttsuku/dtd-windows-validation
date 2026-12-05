function Submit-OwnedCore01ShareSaveAs {
 param([Diagnostics.Process]$App,[IntPtr]$Editor,[uint32]$Thread,[string]$OwnedRoot,[string]$Project)
 $ErrorActionPreference='Stop'
 $root=Assert-Core01LockRoot $OwnedRoot
 $full=[IO.Path]::GetFullPath($Project)
 $allowed=@((Join-Path $root 'seed/unmapped.pmm'),(Join-Path $root 'locked/save-as.pmm'),(Join-Path $root 'unlocked/save-as.pmm'))
 if($full -cnotin $allowed){throw 'core01_share_saveas_path'}
 $Context=@{seed=$full}
 $hwnd=$Editor;$id=[uint32]$App.Id;$tid=$Thread;$birth=$App.StartTime.ToFileTimeUtc()
 function Assert-Editor {
    $App.Refresh()
    if($App.HasExited -or $App.StartTime.ToFileTimeUtc() -ne $birth -or
       [Core01OwnedNative]::Thread($hwnd,$id) -ne $tid -or
       ![DtdMultiVmdUiFrame41]::NoOwnedModal($hwnd,$id) -or
       ![DtdMultiVmdUiFrame41]::EditorForeground($hwnd) -or
       [DtdCpuWindow]::PlayState($hwnd)){throw 'core01_share_saveas_owner'}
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
          return [pscustomobject]@{Chooser=$p;Caption=$caption}
        }

 Invoke-OwnedScenePicker $true
}
