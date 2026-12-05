function Read-PublicDtdViewport {
    [CmdletBinding()]
    param([Parameter(Mandatory)][IntPtr]$Window)
    # Uses the smoke test's existing window class and same owned teal probe.
    # Calls go only to the live DTD window for the disposable runner.
    if (!$IsWindows -or $env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted') {
        throw 'Viewport observation requires a disposable GitHub-hosted Windows runner.'
    }
    $rect=[DtdPublicWindow+R]::new()
    $pt=[DtdPublicWindow+P]::new()
    if (![DtdPublicWindow]::GetClientRect($Window,[ref]$rect) -or ![DtdPublicWindow]::ClientToScreen($Window,[ref]$pt)) {
        throw 'Cannot locate owned viewport.'
    }
    $width=$rect.Right-$rect.Left; $height=$rect.Bottom-$rect.Top
    if ($width -lt 640 -or $height -lt 420) { throw 'Unexpected client size.' }
    $left=$pt.X+[int]($width*.30); $top=$pt.Y+[int]($height*.24)
    $size=[Drawing.Size]::new([int]($width*.42),[int]($height*.46))
    $image=[Drawing.Bitmap]::new($size.Width,$size.Height)
    try {
        $graphics=[Drawing.Graphics]::FromImage($image)
        try {
            $graphics.CopyFromScreen($left,$top,0,0,$size)
        } finally { $graphics.Dispose() }
        $sumX=0L; $hits=0
        for ($x=0; $x -lt $size.Width; $x+=3) {
            for ($y=0; $y -lt $size.Height; $y+=3) {
                $p=$image.GetPixel($x,$y)
                if ($p.G -gt 105 -and ($p.G-$p.R) -gt 80 -and ($p.G-$p.B) -gt 48) {
                    $sumX += $x
                    $hits++
                }
            }
        }
    } finally { $image.Dispose() }
    if ($hits -lt 120) { throw 'The owned model was not observed; reject CPU phase.' }
    [pscustomobject]@{
        CursorProxy = [double]$sumX / $hits
        Layout = "$left,$top,$($size.Width),$($size.Height)"
    }
}
