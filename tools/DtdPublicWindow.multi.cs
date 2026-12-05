using System;
using System.Text;
using System.Runtime.InteropServices;
public static class DtdPublicWindow {
 [StructLayout(LayoutKind.Sequential)] public struct R { public int Left,Top,Right,Bottom; }
 [StructLayout(LayoutKind.Sequential)] public struct P { public int X,Y; }
 [DllImport("user32.dll")] public static extern bool GetClientRect(IntPtr h, out R r);
 [DllImport("user32.dll")] public static extern bool ClientToScreen(IntPtr h, ref P p);
 [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
 [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr h);
 [DllImport("user32.dll")] public static extern bool ShowWindowAsync(IntPtr h, int n);
 [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
 private delegate bool EnumProc(IntPtr h, IntPtr unused);
 [DllImport("user32.dll")] private static extern bool EnumWindows(EnumProc callback, IntPtr extra);
 [DllImport("user32.dll")] private static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
 [DllImport("user32.dll", CharSet=CharSet.Unicode)] private static extern int GetClassName(IntPtr h, StringBuilder text, int size);
 [DllImport("user32.dll", CharSet=CharSet.Unicode)] private static extern int GetWindowText(IntPtr h, StringBuilder text, int size);
 [DllImport("user32.dll")] private static extern bool EnumChildWindows(IntPtr parent, EnumProc callback, IntPtr extra);
 [DllImport("user32.dll", CharSet=CharSet.Unicode)] private static extern IntPtr SendMessageTimeout(IntPtr h, uint message, UIntPtr capacity, [Out] StringBuilder text, uint flags, uint milliseconds, out UIntPtr result);
 [DllImport("user32.dll")] private static extern IntPtr GetWindow(IntPtr h, uint command);
 [DllImport("user32.dll")] private static extern IntPtr GetDlgItem(IntPtr h, int id);
 [DllImport("user32.dll")] private static extern bool PostMessage(IntPtr h, uint message, IntPtr wparam, IntPtr lparam);
 [DllImport("user32.dll")] public static extern bool IsWindowEnabled(IntPtr h);
 [DllImport("user32.dll")] private static extern int GetDlgCtrlID(IntPtr h);
 [DllImport("user32.dll")] private static extern IntPtr GetParent(IntPtr h);
 [DllImport("user32.dll", EntryPoint="SendMessageTimeoutW", CharSet=CharSet.Unicode)] private static extern IntPtr SetControlText(IntPtr h, uint msg, IntPtr w, string value, uint flags, uint ms, out IntPtr result);

 [DllImport("user32.dll")] private static extern IntPtr GetMenu(IntPtr h);
 [DllImport("user32.dll")] private static extern uint GetMenuState(IntPtr menu, uint id, uint flags);
 public static uint EditorThread(IntPtr editor, uint pid) {
   uint owner;
   uint tid=GetWindowThreadProcessId(editor,out owner);
   return (owner == pid && editor != IntPtr.Zero && IsWindowVisible(editor) && IsWindowEnabled(editor)) ? tid : 0;
 }
 public static string PoseMenuState(IntPtr editor, uint pid) {
   if (EditorThread(editor,pid) == 0 || FindEditor(pid)!=editor) return "identity-or-window-not-ready";
   IntPtr menu=GetMenu(editor);
   if (menu==IntPtr.Zero) return "menu-not-ready";
   uint mode=GetMenuState(menu,299,0);
   if (mode==UInt32.MaxValue) return "normal-command-missing";
   if ((mode&8)!=0) return "normal-command-checked";
   uint mme=GetMenuState(menu,40006,0);
   if (mme==UInt32.MaxValue) mme=GetMenuState(menu,40020,0);
   if (mme==UInt32.MaxValue) return "mme-command-missing";
   return (mme&8)==0 ? "ready" : "mme-checked";
 }
 public static bool EmptyModeValid(IntPtr editor, uint pid, bool setMmeOff) {
   if (EditorThread(editor,pid) == 0) return false;
   IntPtr menu=GetMenu(editor);
   if (menu == IntPtr.Zero) return false;
   uint mode=GetMenuState(menu,299,0);
   uint mme=GetMenuState(menu,40006,0);
   if (mme == UInt32.MaxValue) mme=GetMenuState(menu,40020,0);
   if (mode == UInt32.MaxValue || mme == UInt32.MaxValue || (mode & 8)!=0) return false;
   if ((mme & 8)==0) return true;
   return setMmeOff && PostMessage(editor,0x0111,new IntPtr(40006),IntPtr.Zero);
 }

 public static bool PostPoseClose(IntPtr editor,uint pid) {
   return EditorThread(editor,pid)!=0 && FindEditor(pid)==editor &&
          PostMessage(editor,0x0010,IntPtr.Zero,IntPtr.Zero);
 }
 public static bool ConfirmOwnedPoseQuit(IntPtr editor,uint pid) {
   if (FindEditor(pid)!=editor) return false;
   IntPtr matched=IntPtr.Zero, button=IntPtr.Zero; int matches=0;
   EnumWindows((h, unused) => {
     uint owner;
     GetWindowThreadProcessId(h,out owner);
     if (owner!=pid || GetWindow(h,4)!=editor || !IsWindowVisible(h) || ClassName(h)!="#32770") return true;
     var title=new StringBuilder(32);
     GetWindowText(h,title,title.Capacity);
     string name=title.ToString();
     if (name=="quit") {
       if (!HasStaticText(h,"There is a change point not preserved.\n\nDo you realy quit?")) return true;
     } else if (name=="\u7D42\u4E86") {
       if (!HasStaticText(h,"\u4FDD\u5B58\u3057\u3066\u3044\u306A\u3044\u5909\u66F4\u70B9\u304C\u3042\u308A\u307E\u3059\n\n\u7D42\u4E86\u3057\u3066\u3088\u308D\u3057\u3044\u3067\u3059\u304B\uFF1F")) return true;
     } else return true;
     var ok=GetDlgItem(h,1);
     if (ok==IntPtr.Zero || GetDlgItem(h,2)==IntPtr.Zero || !IsWindowEnabled(ok)) return true;
     ++matches; matched=h; button=ok; return true;
   },IntPtr.Zero);
   return matches==1 && PostMessage(matched,0x0111,new IntPtr(1),button);
 }
 public static bool OpenModelPicker(IntPtr editor, uint pid) {
   IntPtr button = GetDlgItem(editor, 435);
   uint owner = 0;
   if (button != IntPtr.Zero) GetWindowThreadProcessId(button, out owner);
   return owner == pid && IsWindowEnabled(button) && IsWindowEnabled(editor) &&
          FindEditor(pid) == editor && PostMessage(editor, 0x0111, new IntPtr(435), button);
 }
 public static IntPtr FindModelPicker(IntPtr editor, uint pid) {
   IntPtr result = IntPtr.Zero;
   EnumWindows((h, unused) => {
     uint owner;
     GetWindowThreadProcessId(h, out owner);
     if (owner != pid || !IsWindowVisible(h) || ClassName(h) != "#32770" || GetWindow(h, 4) != editor) return true;
     var title = new StringBuilder(96);
     GetWindowText(h, title, title.Capacity);
     if (title.ToString() != "load model" && title.ToString() != "\u30D5\u30A1\u30A4\u30EB\u3092\u958B\u304F") return true;
     result = h;
     return false;
   }, IntPtr.Zero);
   return result;
 }
 public static void SubmitModelPicker(IntPtr editor, uint pid, IntPtr picker, string path) {
   if (picker == IntPtr.Zero || FindModelPicker(editor, pid) != picker)
      throw new InvalidOperationException("The owned model picker changed before input.");
   IntPtr named = IntPtr.Zero, edit = IntPtr.Zero;
   int namedCount = 0, editCount = 0;
   EnumChildWindows(picker, (h, unused) => {
     uint owner;
     GetWindowThreadProcessId(h, out owner);
     if (owner != pid || !IsWindowVisible(h) || !IsWindowEnabled(h) ||
         !String.Equals(ClassName(h), "Edit", StringComparison.OrdinalIgnoreCase)) return true;
     edit = h;
     ++editCount;
     bool match = GetDlgCtrlID(h) == 0x480;
     for (IntPtr parent = GetParent(h); parent != IntPtr.Zero && parent != picker; parent = GetParent(parent)) {
       if (GetDlgCtrlID(parent) == 0x47c) { match = true; break; }
     }
     if (match) { named = h; ++namedCount; }
     return true;
   }, IntPtr.Zero);
   if (namedCount == 1) edit = named;
   else if (namedCount != 0 || editCount != 1) edit = IntPtr.Zero;
   IntPtr ok = GetDlgItem(picker, 1);
   uint okOwner = 0;
   if (ok != IntPtr.Zero) GetWindowThreadProcessId(ok, out okOwner);
   IntPtr sent;
   if (edit == IntPtr.Zero || ok == IntPtr.Zero || okOwner != pid ||
       SetControlText(edit, 12, IntPtr.Zero, path, 0x22, 1500, out sent) == IntPtr.Zero || sent == IntPtr.Zero)
     throw new InvalidOperationException("The owned model picker filename field was not set.");
   var echoed = new StringBuilder(path.Length + 2);
   UIntPtr size;
   if (SendMessageTimeout(edit, 13, new UIntPtr((uint)echoed.Capacity), echoed, 0x22, 1500, out size) == IntPtr.Zero ||
       size.ToUInt64() != (ulong)path.Length || !String.Equals(echoed.ToString(), path, StringComparison.Ordinal))
     throw new InvalidOperationException("The owned model picker did not echo the fixture path.");
   if (FindModelPicker(editor, pid) != picker || !IsWindowEnabled(ok) || !PostMessage(picker, 0x0111, new IntPtr(1), ok))
     throw new InvalidOperationException("The owned model picker could not accept the fixture.");
 }
 private static string ClassName(IntPtr h) {
   var text = new StringBuilder(128);
   GetClassName(h, text, text.Capacity);
   return text.ToString();
 }
 public static IntPtr FindEditor(uint pid) {
   IntPtr editor = IntPtr.Zero;
   EnumWindows((h, unused) => {
     uint ownerPid;
     GetWindowThreadProcessId(h, out ownerPid);
     if (ownerPid != pid || ClassName(h) != "Polygon Movie Maker") return true;
     editor = h;
     return false;
   }, IntPtr.Zero);
   return editor;
 }
 private static bool HasStaticText(IntPtr dialog, string expected) {
   bool matches = false;
   EnumChildWindows(dialog, (h, unused) => {
     if (!String.Equals(ClassName(h), "Static", StringComparison.OrdinalIgnoreCase)) return true;
     var text = new StringBuilder(128);
     UIntPtr length;
     IntPtr sent = SendMessageTimeout(h, 0x000D, new UIntPtr((uint)text.Capacity), text, 0x0022, 150, out length);
     matches = sent != IntPtr.Zero && String.Equals(text.ToString().Trim().Replace("\r\n", "\n"), expected, StringComparison.Ordinal);
     return !matches;
   }, IntPtr.Zero);
   return matches;
 }
 private static bool HasFixtureTitle(IntPtr dialog) {
   var title = new StringBuilder(128);
   GetWindowText(dialog, title, title.Capacity);
   return title.ToString() == "Model Infomation" ||
          title.ToString() == "\u30E2\u30C7\u30EB\u60C5\u5831";
 }
 public static bool ConfirmFixtureDialog(uint pid, string expectedComment) {
   IntPtr editor = FindEditor(pid);
   if (editor == IntPtr.Zero) return false;
   bool accepted = false;
   EnumWindows((h, unused) => {
     uint ownerPid;
     GetWindowThreadProcessId(h, out ownerPid);
     if (ownerPid != pid || ClassName(h) != "#32770" || !IsWindowVisible(h) ||
         GetWindow(h, 4) != editor) return true;
     if (!HasFixtureTitle(h) || !HasStaticText(h, expectedComment)) return true;
     IntPtr ok = GetDlgItem(h, 1);
     if (ok == IntPtr.Zero || GetDlgItem(h, 2) == IntPtr.Zero) return true;
     accepted = PostMessage(h, 0x0111, new IntPtr(1), ok);
     return false;
   }, IntPtr.Zero);
   return accepted;
 }
 private static bool IsNoAudioNotice(IntPtr dialog) {
   var title = new StringBuilder(128);
   GetWindowText(dialog, title, title.Capacity);
   // Match the title and exact text; button IDs are not required to close this one warning.
   if (title.Length != 0) return false;
   return HasStaticText(dialog, "Cannot make DirectSound!!") ||
          HasStaticText(dialog, "Failed cooperate DirectSound!!") ||
          HasStaticText(dialog, "DirectSound\u304c\u751f\u6210\u3067\u304d\u307e\u305b\u3093\nDirectSound\u306e\u5229\u7528\u304c\u4e0d\u53ef\u80fd\u3067\u3059");
 }
 public static bool AcknowledgeNoAudio(uint pid) {
   IntPtr editor = FindEditor(pid);
   if (editor == IntPtr.Zero) return false;
   bool accepted = false;
   EnumWindows((h, unused) => {
     uint ownerPid;
     GetWindowThreadProcessId(h, out ownerPid);
     if (ownerPid != pid || ClassName(h) != "#32770" || !IsWindowVisible(h) ||
         GetWindow(h, 4) != editor || !IsNoAudioNotice(h)) return true;
     accepted = PostMessage(h, 0x0010, IntPtr.Zero, IntPtr.Zero);
     return false;
   }, IntPtr.Zero);
   return accepted;
 }
 private static string SafeText(string value) {
   value = value.Trim().Replace('\r', ' ').Replace('\n', ' ').Replace('\t', ' ');
   if (value.Length == 0) return "<empty>";
   if (value.Length > 160 || value.Contains("\\") || value.Contains("/") || value.Contains("@") ||
       !System.Text.RegularExpressions.Regex.IsMatch(value, @"\A[\p{L}\p{N}\p{Zs}\.\-_:!,?()。！？、：]+\z"))
     return "<omitted>";
   return value;
 }
 public static void WriteStartupDialogDiagnostic(uint pid, string phase) {
   IntPtr editor = FindEditor(pid);
   if (editor == IntPtr.Zero) return;
   EnumWindows((h, unused) => {
     uint ownerPid;
     GetWindowThreadProcessId(h, out ownerPid);
     if (ownerPid != pid || ClassName(h) != "#32770" || !IsWindowVisible(h) ||
         GetWindow(h, 4) != editor) return true;
     var caption = new StringBuilder(256);
     GetWindowText(h, caption, caption.Capacity);
     Console.WriteLine("DTD {0} owned startup dialog caption: {1}", phase, SafeText(caption.ToString()));
     int reported = 0;
     EnumChildWindows(h, (child, data) => {
       if (!String.Equals(ClassName(child), "Static", StringComparison.OrdinalIgnoreCase)) return true;
       var text = new StringBuilder(256);
       UIntPtr length;
       IntPtr sent = SendMessageTimeout(child, 0x000D, new UIntPtr((uint)text.Capacity), text, 0x0022, 150, out length);
       if (sent != IntPtr.Zero && length.ToUInt64() > 0) {
         Console.WriteLine("DTD {0} owned startup dialog text: {1}", phase, SafeText(text.ToString()));
         ++reported;
       }
       return reported < 3;
     }, IntPtr.Zero);
     return false;
   }, IntPtr.Zero);
 }
 public static string DescribeEditorWindows(uint pid) {
   int editor = 0, visibleEditor = 0, dialogs = 0, other = 0;
   int visibleDialogs = 0, ownedDialogs = 0, fixtureTitles = 0, fixtureTexts = 0, okCancel = 0, noAudio = 0, direct3d = 0, hud = 0, modelOpenError = 0, otherTitle = 0;
   IntPtr main = FindEditor(pid);
   EnumWindows((h, unused) => {
     uint ownerPid;
     GetWindowThreadProcessId(h, out ownerPid);
     if (ownerPid != pid) return true;
     string cls = ClassName(h);
     if (cls == "Polygon Movie Maker") {
       ++editor;
       if (IsWindowVisible(h)) ++visibleEditor;
     } else if (cls == "#32770") {
       ++dialogs;
       if (IsWindowVisible(h)) ++visibleDialogs;
       if (main != IntPtr.Zero && GetWindow(h, 4) == main) ++ownedDialogs;
       if (HasFixtureTitle(h)) ++fixtureTitles;
       if (HasStaticText(h, "DTD-owned smoke fixture")) ++fixtureTexts;
       if (GetDlgItem(h, 1) != IntPtr.Zero && GetDlgItem(h, 2) != IntPtr.Zero) ++okCancel;
       var caption = new StringBuilder(128);
       GetWindowText(h, caption, caption.Capacity);
       if (IsNoAudioNotice(h)) ++noAudio;
       else if (caption.ToString() == "Direct3D::Init") ++direct3d;
       else if (caption.ToString() == "InitFont") ++hud;
       else if (caption.ToString() == "open file") ++modelOpenError;
       else if (!HasFixtureTitle(h)) ++otherTitle;
     } else ++other;
     return true;
   }, IntPtr.Zero);
   return String.Format("editor={0}; visibleEditor={1}; dialogs={2}; other={3}; visibleDialogs={4}; ownedDialogs={5}; fixtureTitle={6}; fixtureText={7}; okCancel={8}; noAudio={9}; direct3d={10}; hud={11}; modelOpenError={12}; otherTitle={13}", editor, visibleEditor, dialogs, other, visibleDialogs, ownedDialogs, fixtureTitles, fixtureTexts, okCancel, noAudio, direct3d, hud, modelOpenError, otherTitle);
 }
}
