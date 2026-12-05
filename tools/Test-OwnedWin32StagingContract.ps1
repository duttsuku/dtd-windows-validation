param([switch]$RunNativeDiagnostic)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
try {
    if (!$RunNativeDiagnostic -or !$IsWindows -or ![Environment]::Is64BitProcess -or
        $env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted') {
        throw 'Run only as an explicit diagnostic on a disposable GitHub-hosted x64 Windows runner.'
    }
    $temp=[IO.Path]::GetFullPath($env:RUNNER_TEMP)
    if (![IO.Directory]::Exists($temp) -or !(Test-Path -LiteralPath $temp -PathType Container)) {
        throw 'Runner temp is unavailable.'
    }
    Add-Type -Language CSharp -TypeDefinition @'
using System;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;

public static class OwnedWin32StagingWitness {
    [DllImport("kernel32.dll", ExactSpelling=true, CharSet=CharSet.Unicode, SetLastError=true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool MoveFileExW(string src, string dst, uint flags);
    [DllImport("kernel32.dll", ExactSpelling=true, CharSet=CharSet.Unicode)]
    private static extern uint GetDriveTypeW(string root);
    private const uint ReplaceExisting=0x1, WriteThrough=0x8;

    private static void Need(bool ok, string gate) {
        if (!ok) throw new InvalidOperationException(gate);
    }
    private static byte[] Data(string name) { return Encoding.ASCII.GetBytes(name); }
    private static void Create(string path, byte[] bytes) {
        using (FileStream f=new FileStream(path,FileMode.CreateNew,FileAccess.Write,FileShare.None)) {
            f.Write(bytes,0,bytes.Length);
            f.Flush(true);
        }
    }
    private static bool Match(string path, byte[] bytes) {
        byte[] disk=File.ReadAllBytes(path);
        if (disk.Length!=bytes.Length) return false;
        for (int i=0;i<bytes.Length;++i) if (disk[i]!=bytes[i]) return false;
        return true;
    }
    private static bool Move(string from,string to,uint flags,out int error) {
        bool ok=MoveFileExW(from,to,flags);
        error=ok?0:Marshal.GetLastWin32Error(); // capture before any other Win32 calls
        return ok;
    }
    private static string Extended(string dos) { return @"\\?\"+dos; }

    public static void Run(string root) {
        string drive=Path.GetPathRoot(root);
        Need(drive!=null && drive.Length==3 && drive[1]==':' && GetDriveTypeW(drive)==3,"not_fixed_local_drive");
        byte[] old=Data("owned old bytes"), updated=Data("owned proposed bytes"), competing=Data("owned competing creator bytes");
        string dest=Path.Combine(root,"replace.bin");
        string stage=Path.Combine(root,"replace.tmp");
        int error;
        Create(dest,old);
        Create(stage,updated);
        Need(Match(dest,old),"before_replace");
        Need(Move(stage,dest,ReplaceExisting|WriteThrough,out error),"replace_existing");
        Need(Match(dest,updated)&&!File.Exists(stage),"replace_result");

        dest=Path.Combine(root,"locked.bin"); stage=Path.Combine(root,"locked.tmp");
        Create(dest,old);
        Create(stage,updated);
        // Read/write sharing allowed, but this live handle specifically denies deletion.
        using (FileStream held=new FileStream(dest,FileMode.Open,FileAccess.Read,FileShare.ReadWrite)) {
            Need(!Move(stage,dest,ReplaceExisting|WriteThrough,out error)&&
                 (error==5||error==32||error==33),"replace_no_delete_share");
            Need(Match(dest,old)&&Match(stage,updated),"locked_bytes_unchanged");
        }
        File.Delete(stage);
        Need(!File.Exists(stage),"locked_temp_cleanup");

        dest=Path.Combine(root,"race.bin"); stage=Path.Combine(root,"race.tmp");
        Need(!File.Exists(dest),"initially_absent");
        Create(stage,updated);
        Create(dest,competing); // deliberately after inspection and before real narrow rename
        Need(!Move(stage,dest,WriteThrough,out error)&&(error==80||error==183||error==5),"no_replace_conflict");
        Need(Match(dest,competing)&&Match(stage,updated),"competing_creator_preserved");
        File.Delete(stage);
        Need(!File.Exists(stage),"race_temp_cleanup");

        string parent=root;
        Need(parent.Length<174,"runner_temp_prefix_too_long");
        while (parent.Length<234) {
            int n=Math.Min(45,235-parent.Length-1);
            parent=Path.Combine(parent,new string('\u30df',n));
            Directory.CreateDirectory(parent);
        }
        string suffix=Char.ConvertFromUtf32(0x1f424)+".bin"; // surrogate pair is intentional
        string name=new string('\u80cc',255-parent.Length-1-suffix.Length)+suffix;
        dest=Path.Combine(parent,name);
        stage=Extended(Path.Combine(parent,new string('t',36)+".tmp"));
        Need(dest.Length==255 && stage.Length>260 && !File.Exists(dest),"unicode_test_geometry");
        Create(stage,updated);
        Need(Move(stage,dest,WriteThrough,out error),"unicode_install");
        Need(Match(dest,updated)&&!File.Exists(stage),"unicode_bytes_or_temp");
        string[] entries=Directory.GetFiles(parent);
        Need(entries.Length==1 && String.Equals(Path.GetFileName(entries[0]),name,StringComparison.Ordinal),
             "unicode_ordinal_filename");
    }
}
'@
    $sub='win32-staging-witness-'+[guid]::NewGuid().ToString('N')
    $root=Join-Path $temp $sub
    $null=New-Item -ItemType Directory -Path $root -ErrorAction Stop
    try { [OwnedWin32StagingWitness]::Run($root) }
    finally {
        Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction Stop
        if (Test-Path -LiteralPath $root) { throw 'Owned synthetic directory cleanup failed.' }
    }
    '{"status":"pass","same_directory_replacement":true,"held_target_preserved":true,"late_creator_preserved":true,"unicode_255_units":true,"owned_cleanup":true,"qualification":"Disposable Windows synthetic Win32 witness only; no product or metadata claim."}'
} catch {
    # This diagnostic emits no path, host, or fixture bytes even on failure.
    [Console]::Error.WriteLine('Owned synthetic Win32 staging witness rejected.')
    exit 2
}
