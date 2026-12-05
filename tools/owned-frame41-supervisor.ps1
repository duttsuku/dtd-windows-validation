# Private frame-41 supervisor, no UI scraping or standalone launch by itself.
# Seed is created once via ordinary frame-37 PMX/VMD import and native PMM Save As.
function Invoke-DtdHeldFrame41Reimport {
 param([Parameter(Mandatory)][string]$Seed,
       [Parameter(Mandatory)][string]$FixtureDirectory,
       [Parameter(Mandatory)][string]$Executable,
       [Parameter(Mandatory)][string]$PrivateOutput,
       [Parameter(Mandatory)][scriptblock]$Exercise,
       [switch]$RunNativeDiagnostic)
 $ErrorActionPreference='Stop'
 if(!$RunNativeDiagnostic -or !$IsWindows -or ![Environment]::Is64BitProcess -or
    $env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted'){
    throw 'Requires explicitly opted-in disposable hosted x64 Windows.'
 }
 $root=[IO.Path]::GetFullPath($env:RUNNER_TEMP).TrimEnd([IO.Path]::DirectorySeparatorChar)+[IO.Path]::DirectorySeparatorChar
 $out=[IO.Path]::GetFullPath($PrivateOutput)
 if(!$out.StartsWith($root,[StringComparison]::OrdinalIgnoreCase) -or (Test-Path -LiteralPath $out)){
    throw 'Unsafe or reused output directory.'
 }
 $paths=@($Seed,(Join-Path $FixtureDirectory 'owned-sections.pmx'),
               (Join-Path $FixtureDirectory 'owned-sections.vmd'),$Executable)
 $f=@(foreach($path in $paths){Get-Item -LiteralPath $path})
 foreach($item in $f) {
    if($item -isnot [IO.FileInfo] -or $item.LinkType -or
       ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -or
       !$item.FullName.StartsWith($root,[StringComparison]::OrdinalIgnoreCase)){
          throw 'Untrusted seed, fixture, or executable.'
    }
    $dir=$item.Directory
    while($dir -and ($dir.FullName+[IO.Path]::DirectorySeparatorChar).TrimEnd('\') -cne $root.TrimEnd('\')){
       if($dir.LinkType -or ($dir.Attributes -band [IO.FileAttributes]::ReparsePoint)){
          throw 'Owned input directory is linked.'
       }
       $dir=$dir.Parent
    }
    if(!$dir){throw 'Owned input directory escaped runner temp.'}
 }
 if($f.Count -ne 4 -or $f[0].Name -cne 'owned-sections-frame37.pmm' -or
    $f[0].Length -lt 1024 -or $f[0].Length -gt 8000000){throw 'Expected owned native PMM seed only.'}
 $keys=@('DTD_VMD_REIMPORT_TAPE','DTD_VMD_REIMPORT_OUTPUT','DTD_VMD_MULTI_TAPE','DTD_VMD_MULTI_VMD',
          'DTD_VMD_MULTI_NONCE','DTD_VMD_MULTI_OUTPUT','DTD_VMD_PACKED_BONES','DTD_VMD_PACKED_FIXTURE','DTD_VMD_FRAME41_SNAPSHOT',
          'DTD_VMD_TAIL_HINT','DTD_VMD_TAPE','DTD_VMD_PACKED_TAPE','DTD_VMD_PACKED_BOUNDARY_TAPE')
 $saved=@{};foreach($k in $keys){$saved[$k]=[Environment]::GetEnvironmentVariable($k,'Process')}
 $pins=[Collections.Generic.List[IO.FileStream]]::new()
 try {
   # All held throughout complete A/B; no sharing Write or Delete.
   foreach($item in $f){$pins.Add([IO.File]::Open($item.FullName,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read))}
   $pinHash={param([IO.FileStream]$x)
       $x.Position=0;$s=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($x)).ToLowerInvariant()
       $x.Position=0;return $s
   }
   $h=@(foreach($pin in $pins){& $pinHash $pin})
   if($pins[1].Length -ne 1235 -or $pins[2].Length -ne 1285 -or
      $h[1] -cne 'a0986a1ad0666d5fcaf8aba3cf2cc7d59b83fca72b03ae25b0bc3a1cbff03411' -or
      $h[2] -cne 'd549052e45cb35ad0ef4003b946625c8494de7953a7178fc203fd98a051ea358'){
       throw 'Known PMX/VMD identity mismatch.'
   }
   $seedMagic=[byte[]]::new(30)
   if($pins[0].Read($seedMagic,0,30) -ne 30 -or
      ![Text.Encoding]::ASCII.GetString($seedMagic).StartsWith("Polygon Movie maker 0002"+[char]0,[StringComparison]::Ordinal)){
       throw 'Only the single generated native v2 seed is accepted.'
   }
   $pins[0].Position=0
   $null=New-Item -ItemType Directory -Path $out
   $manifest=@{}
   foreach($mode in 0,1) {
      $tag=if($mode){'on'}else{'off'}
      $case=Join-Path $out $tag
      $null=New-Item -ItemType Directory -Path $case
      $env:DTD_VMD_REIMPORT_TAPE='1'
      $env:DTD_VMD_REIMPORT_OUTPUT=Join-Path $case 'vmd-reimport.bin'
      $env:DTD_VMD_MULTI_TAPE='1' # exact diagnostic Reader profile gate only
      $env:DTD_VMD_MULTI_VMD=$f[2].FullName
      $env:DTD_VMD_MULTI_NONCE=[guid]::NewGuid().ToString('N')
      $env:DTD_VMD_MULTI_OUTPUT=$null # independent frame37 tape stays off
      $env:DTD_VMD_PACKED_BONES='0'
      $env:DTD_VMD_FRAME41_SNAPSHOT=[string]$mode
      $env:DTD_VMD_TAIL_HINT=$null
      $env:DTD_VMD_PACKED_FIXTURE=$null
      $env:DTD_VMD_TAPE=$null
      $env:DTD_VMD_PACKED_TAPE=$null
      $env:DTD_VMD_PACKED_BOUNDARY_TAPE=$null
      $ctx=@{mode=$mode;nonce=$env:DTD_VMD_MULTI_NONCE;seed=$f[0].FullName;pmx=$f[1].FullName;
             vmd=$f[2].FullName;exe=$f[3].FullName;directory=$case}
      $r=& $Exercise $ctx
      if($r -isnot [Collections.IDictionary]){throw 'Expected one owned UI result.'}
      $pinValues=@{mode=$mode;nonce=$ctx.nonce;pmm=$h[0];pmx=$h[1];vmd=$h[2];pe=$h[3]}
      foreach($key in $pinValues.Keys) {
          if($r.Contains($key)){throw 'UI attempted to replace held identity.'}
          $r[$key]=$pinValues[$key]
      }
      $n=0
      foreach($key in 'pmm','pmx','vmd','pe'){
         $check=& $pinHash $pins[$n]
         if($check -cne $h[$n]){throw 'A held input changed.'}
         $r[$key+'_after']=$check;$n+=1
      }
      foreach($suffix in '', '.caller','.undo','.redo','.snap'){
         $p=Get-Item -LiteralPath ($env:DTD_VMD_REIMPORT_OUTPUT+$suffix)
         $expected=if($suffix -ceq '.snap'){128}elseif($suffix){188}else{424}
         if($p -isnot [IO.FileInfo] -or $p.LinkType -or $p.Length -ne $expected){throw 'Missing exact native receipt.'}
      }
      $manifest[$tag]=$r
   }
   $manifest|ConvertTo-Json -Depth 10 -Compress|Set-Content -LiteralPath (Join-Path $out 'manifest.json') -Encoding utf8NoBOM
 } finally {
   foreach($f0 in $pins){$f0.Dispose()}
   foreach($k in $keys){[Environment]::SetEnvironmentVariable($k,$saved[$k],'Process')}
 }
}
