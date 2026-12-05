using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;
public sealed class UvColorNative {
 delegate bool Scan(IntPtr h,IntPtr u);
 [DllImport("user32.dll")] static extern bool EnumWindows(Scan cb,IntPtr u);
 [DllImport("user32.dll")] static extern bool EnumChildWindows(IntPtr h,Scan cb,IntPtr u);
 [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h,out uint p);
 [DllImport("user32.dll")] static extern bool IsWindowEnabled(IntPtr h);
 [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
 [DllImport("user32.dll")] static extern IntPtr GetWindow(IntPtr h,uint what);
 [DllImport("user32.dll")] static extern IntPtr GetParent(IntPtr h);
 [DllImport("user32.dll")] static extern IntPtr GetDlgItem(IntPtr h,int id);
 [DllImport("user32.dll")] static extern int GetDlgCtrlID(IntPtr h);
 [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
 [DllImport("user32.dll")] static extern IntPtr GetMenu(IntPtr h);
 [DllImport("user32.dll")] static extern uint GetMenuState(IntPtr h,uint id,uint flags);
 [DllImport("user32.dll",CharSet=CharSet.Unicode)] static extern int GetClassName(IntPtr h,StringBuilder s,int cap);
 [DllImport("user32.dll",CharSet=CharSet.Unicode)] static extern int GetWindowText(IntPtr h,StringBuilder s,int cap);
 [DllImport("user32.dll")] static extern bool PostMessage(IntPtr h,uint m,IntPtr w,IntPtr l);
 [DllImport("user32.dll",EntryPoint="SendMessageTimeoutW")] static extern IntPtr Call(IntPtr h,uint m,IntPtr w,IntPtr l,uint f,uint ms,out IntPtr r);
 [DllImport("user32.dll",EntryPoint="SendMessageTimeoutW",CharSet=CharSet.Unicode)] static extern IntPtr ReadText(IntPtr h,uint m,IntPtr w,[Out] StringBuilder l,uint f,uint ms,out IntPtr r);
 [DllImport("user32.dll",EntryPoint="SendMessageTimeoutW",CharSet=CharSet.Unicode)] static extern IntPtr WriteText(IntPtr h,uint m,IntPtr w,string l,uint f,uint ms,out IntPtr r);
 readonly IntPtr editor; readonly uint pid,tid;
 static void Need(bool ok,string why){if(!ok)throw new InvalidOperationException(why);}
 static string Kind(IntPtr h){var s=new StringBuilder(96);GetClassName(h,s,s.Capacity);return s.ToString();}
 static string Caption(IntPtr h){var s=new StringBuilder(256);GetWindowText(h,s,s.Capacity);return s.ToString();}
 bool Own(IntPtr h){uint p; return h!=IntPtr.Zero && GetWindowThreadProcessId(h,out p)==tid && p==pid;}
 IntPtr GuardedChild(IntPtr parent,int id,string type) {
   IntPtr h=GetDlgItem(parent,id);
   Need(Own(parent)&&Own(h)&&Kind(h)==type&&IsWindowVisible(h),"Owned control missing");
   return h;
 }
 public UvColorNative(IntPtr h,uint p){
   uint q;editor=h;pid=p;tid=GetWindowThreadProcessId(h,out q);
   Need(tid!=0&&q==pid&&Kind(h)=="Polygon Movie Maker","Not the owned editor");
   Ready();
 }
 int Send(IntPtr h,uint msg,int w,IntPtr l) {
   IntPtr r=IntPtr.Zero;
   Need(Own(h)&&Call(h,msg,new IntPtr(w),l,0x22,1500,out r)!=IntPtr.Zero,"Owned message failed");
   return r.ToInt32();
 }
 string Text(IntPtr h,uint msg,int w,int cap) {
   var b=new StringBuilder(cap);IntPtr r=IntPtr.Zero;
   Need(Own(h)&&ReadText(h,msg,new IntPtr(w),b,0x22,1500,out r)!=IntPtr.Zero,"Control text unavailable");
   return b.ToString();
 }
 void Post(IntPtr h,uint msg,int w,IntPtr l) {
   Need(Own(h)&&PostMessage(h,msg,new IntPtr(w),l),"Owned command failed");
 }
 void Ready() {
   Need(Own(editor)&&IsWindowEnabled(editor)&&IsWindowVisible(editor)&&
        GetForegroundWindow()==editor,"Owned editor not foreground");
   var menu=GetMenu(editor);
   uint mme=GetMenuState(menu,40006,0);
   if(mme==uint.MaxValue)mme=GetMenuState(menu,40020,0);
   Need(mme!=uint.MaxValue&&(mme&8)!=0,"Need normal editor with MME enabled");
   var stopped=GuardedChild(editor,408,"Button");
   Need(Send(stopped,0xf0,0,IntPtr.Zero)==0,"Playback is on");
 }
 IntPtr WaitOne(IntPtr owner,Predicate<IntPtr> check){
   for(int i=0;i<100;++i) {
      var matches=new List<IntPtr>();
      EnumWindows((h,u)=>{if(Own(h)&&IsWindowVisible(h)&&GetWindow(h,4)==owner&&Kind(h)=="#32770"&&check(h))matches.Add(h);return true;},IntPtr.Zero);
      Need(matches.Count<=1,"Ambiguous owned dialog");
      if(matches.Count==1) {Need(GetForegroundWindow()==matches[0],"Owned dialog not foreground");return matches[0];}
      Thread.Sleep(100);
   }
   throw new InvalidOperationException("Expected owned dialog missing");
 }
 void Gone(IntPtr h) {
   for(int i=0;i<100;++i){if(!Own(h)||!IsWindowVisible(h))return;Thread.Sleep(100);}
   throw new InvalidOperationException("Owned dialog remained open");
 }
 [StructLayout(LayoutKind.Sequential)] struct CRect { public int L,T,R,B; }
 [StructLayout(LayoutKind.Sequential)] struct Cbi {
   public int Size; public CRect Item,Button; public uint Flags;
   public IntPtr Combo,Edit,List;
 }
 [DllImport("user32.dll")] static extern bool GetComboBoxInfo(IntPtr h,ref Cbi info);
 bool PickerChild(IntPtr h,IntPtr picker) {
   uint p;
   if(h==IntPtr.Zero || GetWindowThreadProcessId(h,out p)==0 || p!=pid) return false;
   for(var a=GetParent(h);a!=IntPtr.Zero;a=GetParent(a)) if(a==picker)return true;
   return false;
 }
 bool InFileCombo(IntPtr h,IntPtr picker) {
   for(var a=h;a!=IntPtr.Zero&&a!=picker;a=GetParent(a))
       if(GetDlgCtrlID(a)==0x47c)return true;
   return false;
 }
 bool ValidEdit(IntPtr h,IntPtr picker) {
   return PickerChild(h,picker)&&IsWindowVisible(h)&&IsWindowEnabled(h)&&
          String.Equals(Kind(h),"Edit",StringComparison.OrdinalIgnoreCase);
 }
 void CheckPicker(IntPtr picker,IntPtr owner,string title) {
   Need(Own(owner)&&Own(picker)&&IsWindowVisible(picker)&&GetForegroundWindow()==picker&&
        GetWindow(picker,4)==owner&&Kind(picker)=="#32770"&&Caption(picker)==title,
        "Owned picker identity changed");
 }
 IntPtr ReadUniqueFilenameEdit(IntPtr picker,out string inventory) {
   var comboEdits=new HashSet<IntPtr>();
   var edt1=new List<IntPtr>(); var inCmb13=new List<IntPtr>(); var all=new List<IntPtr>();
   var seen=new StringBuilder();
   EnumChildWindows(picker,(h,u)=>{
       if(!PickerChild(h,picker)||!IsWindowVisible(h)||!IsWindowEnabled(h))return true;
       string k=Kind(h); int id=GetDlgCtrlID(h);
       if(seen.Length<350&&k.Length>0)
           seen.AppendFormat("{0}:{1:x} ",k,id);
       if((k=="ComboBox"||k=="ComboBoxEx32")&&InFileCombo(h,picker)) {
           var info=new Cbi{Size=Marshal.SizeOf(typeof(Cbi))};
           if(GetComboBoxInfo(h,ref info)&&ValidEdit(info.Edit,picker)&&InFileCombo(info.Edit,picker))
               comboEdits.Add(info.Edit);
       }
       if(ValidEdit(h,picker)) {
           all.Add(h);
           if(id==0x480)edt1.Add(h);
           if(InFileCombo(h,picker))inCmb13.Add(h);
       }
       return true;
   },IntPtr.Zero);
   IntPtr edit=IntPtr.Zero;
   if(comboEdits.Count==1)foreach(var h in comboEdits)edit=h;
   else if(comboEdits.Count==0) {
       var named=new HashSet<IntPtr>(edt1); named.UnionWith(inCmb13);
       if(named.Count==1)foreach(var h in named)edit=h;
       else if(named.Count==0&&all.Count==1)edit=all[0];
   }
   inventory=seen.ToString();
   return ValidEdit(edit,picker)?edit:IntPtr.Zero;
 }
 IntPtr WaitOwnedExportFilename(IntPtr picker,IntPtr owner,string title) {
   const long deadlineMs=1800;
   var clock=System.Diagnostics.Stopwatch.StartNew();
   IntPtr previous=IntPtr.Zero;
   string inventory="";
   while(clock.ElapsedMilliseconds<deadlineMs) {
       CheckPicker(picker,owner,title);
       var current=ReadUniqueFilenameEdit(picker,out inventory);
       CheckPicker(picker,owner,title);
       long left=deadlineMs-clock.ElapsedMilliseconds;
       if(left<=0) break;
       if(current!=IntPtr.Zero&&current==previous&&ValidEdit(current,picker))
           return current;
       previous=current;
       Thread.Sleep((int)Math.Min(25L,left));
   }
   throw new InvalidOperationException("Owned export filename not uniquely stable within 1800 ms. "+inventory);
 }
 void PickFile(IntPtr owner,int command,string title,string path) {
   Post(owner,0x111,command,IntPtr.Zero);
   var picker=WaitOne(owner,h=>Caption(h)==title);
   CheckPicker(picker,owner,title);
   IntPtr edit;
   if(owner==editor&&command==276&&title=="render to picture file")
       edit=WaitOwnedExportFilename(picker,owner,title);
   else {
       string inventory;
       edit=ReadUniqueFilenameEdit(picker,out inventory);
       Need(edit!=IntPtr.Zero,"Owned filename structure did not identify one control. "+inventory);
   }
   Need(ValidEdit(edit,picker),"Owned filename edit changed before writing");
   CheckPicker(picker,owner,title);
   IntPtr z;
   Need(WriteText(edit,12,IntPtr.Zero,path,0x22,1500,out z)!=IntPtr.Zero&&z!=IntPtr.Zero,
        "Expected filename text write rejected");
   var echoed=new StringBuilder(path.Length+2);
   Need(ReadText(edit,13,new IntPtr(echoed.Capacity),echoed,0x22,1500,out z)!=IntPtr.Zero&&
        z.ToInt64()==path.Length&&String.Equals(echoed.ToString(),path,StringComparison.Ordinal),
        "Expected path not echoed");
   CheckPicker(picker,owner,title);
   var ok=GetDlgItem(picker,1);
   Need(PickerChild(ok,picker)&&Kind(ok)=="Button"&&IsWindowVisible(ok)&&IsWindowEnabled(ok),
        "Expected owned file confirmation absent");
   Post(picker,0x111,1,ok);Gone(picker);
 }
 public void Map(string path,bool remove) {
   Ready();Post(editor,0x111,40005,IntPtr.Zero);
   var d=WaitOne(editor,h=>Kind(GetDlgItem(h,1002))=="SysTabControl32"&&
       Kind(GetDlgItem(h,1003))=="SysListView32"&&Kind(GetDlgItem(h,1007))=="Button");
   var tabs=GuardedChild(d,1002,"SysTabControl32");
   var list=GuardedChild(d,1003,"SysListView32");
   Need(Send(tabs,0x1304,0,IntPtr.Zero)==1&&Send(list,0x1004,0,IntPtr.Zero)==2,"Not exactly default and one owned model");
   // Select known whole-model row by native focus/keys, then prove single selection.
   IntPtr focusResult=IntPtr.Zero;
   Need(Own(list)&&Call(d,0x28,list,new IntPtr(1),0x22,1500,out focusResult)!=IntPtr.Zero,"Could not focus effect list");
   Send(list,0x100,0x24,new IntPtr(1));Send(list,0x101,0x24,new IntPtr(1));
   Send(list,0x100,0x28,new IntPtr(1));Send(list,0x101,0x28,new IntPtr(1));
   Need(Send(list,0x100c,-1,new IntPtr(2))==1&&Send(list,0x1032,0,IntPtr.Zero)==1,"Wrong effect row");
   if(remove) Send(d,0x111,40012,IntPtr.Zero);
   else PickFile(d,40007,"Open",path);
   Need(Own(d)&&GetForegroundWindow()==d,"Effect dialog lost ownership after edit");
   Post(d,0x111,1,IntPtr.Zero);Gone(d);
 }
 void Select(int id,string name) {
   var c=GuardedChild(editor,id,"ComboBox");int pick=-1,n=Send(c,0x146,0,IntPtr.Zero);
   Need(n>0&&n<=32&&(id!=436||n==2),"Selector size mismatch");
   for(int j=0;j<n;++j) {
      int l=Send(c,0x149,j,IntPtr.Zero);
      Need(l>=0&&l<=160,"Selector text size mismatch");
      if(Text(c,0x148,j,l+1)==name){Need(pick<0,"Ambiguous selector");pick=j;}
   }
   Need(pick>=0&&(id!=436||pick==1)&&Send(c,0x14e,pick,IntPtr.Zero)==pick,"Owned selector mismatch");
   Send(editor,0x111,(1<<16)|id,c);
   Need(Send(c,0x147,0,IntPtr.Zero)==pick,"Owned selector drift");
 }
 public void FrameZero() { Ready(); Need(Text(GuardedChild(editor,417,"Edit"),13,32,32)=="0","Held frame must be zero"); }
 public void Model() {FrameZero();Select(436,"DTD Owned UV Color");}
 public void Morph(string name,int pos) {
   FrameZero();Need((name=="UVCase2"||name=="UVCase1")&&(pos==0||pos==50),"Unexpected morph request");
   Select(519,name);var slider=GuardedChild(editor,520,"msctls_trackbar32");
   Send(slider,0x405,1,new IntPtr(pos));Send(editor,0x114,8,slider);
   string echo=Text(GuardedChild(editor,521,"Edit"),13,32,32);
   double weight;
   Need(Send(slider,0x400,0,IntPtr.Zero)==pos&&double.TryParse(echo,System.Globalization.NumberStyles.AllowDecimalPoint,
      System.Globalization.CultureInfo.InvariantCulture,out weight)&&weight==pos/100.0,"UV edit not acknowledged");
 }
 public void Export(string path) {FrameZero();PickFile(editor,276,"render to picture file",path);}
}
