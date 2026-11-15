using System;
using System.IO;
using System.Text;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Threading;

// No process is restarted or terminated here, except the exact dump helper we
// create when its time budget expires. The target handle pins process identity.
public static class EacHangObserver {
    const long DumpLimit = 32L * 1024 * 1024;
    const uint Access = 0x00100410; // SYNCHRONIZE | QUERY_INFORMATION | VM_READ
    [DllImport("kernel32.dll", SetLastError=true)] static extern IntPtr OpenProcess(uint a, bool i, int p);
    [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr h);
    [DllImport("kernel32.dll")] static extern uint WaitForSingleObject(IntPtr h, uint ms);
    [DllImport("kernel32.dll")] static extern bool GetProcessTimes(IntPtr h, out long c, out long e, out long k, out long u);
    [DllImport("kernel32.dll")] static extern ulong GetTickCount64();
    [DllImport("kernel32.dll", CharSet=CharSet.Unicode)] static extern IntPtr OpenFileMapping(uint a, bool i, string n);
    [DllImport("kernel32.dll")] static extern IntPtr MapViewOfFile(IntPtr h,uint a,uint hi,uint lo,UIntPtr n);
    [DllImport("kernel32.dll")] static extern bool UnmapViewOfFile(IntPtr h);
    [DllImport("kernel32.dll", CharSet=CharSet.Unicode)] static extern IntPtr LoadLibrary(string p);
    [DllImport("kernel32.dll", CharSet=CharSet.Unicode)] static extern IntPtr CreateJobObject(IntPtr a,string n);
    [DllImport("kernel32.dll")] static extern bool SetInformationJobObject(IntPtr j,int c,IntPtr b,uint n);
    [DllImport("kernel32.dll")] static extern bool AssignProcessToJobObject(IntPtr j,IntPtr p);
    [DllImport("user32.dll")] static extern bool GetGUIThreadInfo(uint t,IntPtr b);
    [UnmanagedFunctionPointer(CallingConvention.Winapi)] delegate bool DumpCallback(IntPtr p,IntPtr input,IntPtr output);
    [StructLayout(LayoutKind.Sequential, Pack=4)] struct CallbackInfo { public DumpCallback Callback; public IntPtr Param; }
    [DllImport("dbghelp.dll",SetLastError=true)] static extern bool MiniDumpWriteDump(IntPtr p,uint id,IntPtr f,uint type,IntPtr ex,IntPtr streams,ref CallbackInfo cb);

    static IntPtr Target(int pid,long expected) {
        IntPtr h=OpenProcess(Access,false,pid);
        long c,e,k,u;
        if(h==IntPtr.Zero) throw new InvalidOperationException("open");
        if(!GetProcessTimes(h,out c,out e,out k,out u)||c!=expected||WaitForSingleObject(h,0)!=258) {
            CloseHandle(h); throw new InvalidOperationException("identity");
        }
        return h;
    }
    static string Identity(int pid,long created) { return "target_pid="+pid+" creation_filetime="+created; }
    static void Record(string dir,string value) {
        try {
            string path=Path.Combine(dir,"watchdog.log");
            if(File.Exists(path)&&new FileInfo(path).Length>=131072) {
                string old=path+".1";
                if(File.Exists(old)) File.Delete(old);
                File.Move(path,old);
            }
            File.AppendAllText(path,DateTime.UtcNow.ToString("o")+" "+value+Environment.NewLine,Encoding.UTF8);
        } catch {} // observing must never affect the target
    }
    static bool MenuActive(int thread) {
        if(thread==0) return false;
        IntPtr info=Marshal.AllocHGlobal(72);
        try {
            for(int i=0;i<72;i+=4) Marshal.WriteInt32(info,i,0);
            Marshal.WriteInt32(info,72);
            return GetGUIThreadInfo((uint)thread,info)&&(Marshal.ReadInt32(info,4)&0x1e)!=0;
        } finally { Marshal.FreeHGlobal(info); }
    }
    static string Snapshot(IntPtr view) {
        // These fields contain numbers only; never target text or window titles.
        return "heartbeat_tick="+Marshal.ReadInt64(view,16)+Environment.NewLine
            +"trace_category="+Marshal.ReadInt32(view,28)+Environment.NewLine
            +"trace_stage="+Marshal.ReadInt32(view,32)+Environment.NewLine
            +"trace_detail="+Marshal.ReadInt32(view,36)+Environment.NewLine
            +"trace_tick="+Marshal.ReadInt64(view,40)+Environment.NewLine;
    }
    public static int Watch(int pid,long created,string name,string dir,int threshold,string script) {
        IntPtr target=IntPtr.Zero,map=IntPtr.Zero,view=IntPtr.Zero;
        string id=Identity(pid,created);
        Directory.CreateDirectory(dir);
        try {
            if(IntPtr.Size!=8||threshold<500||threshold>300000) throw new InvalidOperationException("parameters");
            target=Target(pid,created);
            map=OpenFileMapping(6,false,name);
            if(map==IntPtr.Zero) throw new InvalidOperationException("mapping");
            view=MapViewOfFile(map,6,0,0,(UIntPtr)64);
            if(view==IntPtr.Zero||Marshal.ReadInt32(view)!=0x45414332||Marshal.ReadInt32(view,4)!=pid
                ||Marshal.ReadInt64(view,8)!=created) throw new InvalidOperationException("mapping-identity");
            Record(dir,id+" event=watching observer_pid="+Process.GetCurrentProcess().Id);
            Marshal.WriteInt32(view,52,1);
            bool attempted=false;
            ulong menuReleasedAt=0;
            ulong previousPoll=GetTickCount64(),resumeGraceUntil=0;
            while(WaitForSingleObject(target,250)==258) {
                if(Marshal.ReadInt32(view,24)!=0) { Record(dir,id+" event=normal-stop"); return 0; }
                ulong now=GetTickCount64(),beat=(ulong)Marshal.ReadInt64(view,16);
                if(now-previousPoll>3000) resumeGraceUntil=now+(ulong)threshold;
                previousPoll=now;
                bool menu=MenuActive(Marshal.ReadInt32(view,48));
                if(menu) { menuReleasedAt=now; continue; }
                if(!attempted&&now>=resumeGraceUntil&&now>=beat&&now-beat>=(ulong)threshold&&now-menuReleasedAt>=(ulong)threshold) {
                    attempted=true; // one attempt per target lifetime, even on failure
                    Record(dir,id+" event=heartbeat-stalled age_ms="+(now-beat));
                    Capture(target,pid,created,dir,Snapshot(view),script);
                }
            }
            uint code;
            GetExitCodeProcess(target,out code);
            Record(dir,id+" event=target-exited exit_code="+code+" "+Snapshot(view).Replace(Environment.NewLine," "));
            return 0;
        } catch {
            Record(dir,id+" event=observer-failed win32="+Marshal.GetLastWin32Error());
            return 1;
        } finally {
            if(view!=IntPtr.Zero) UnmapViewOfFile(view);
            if(map!=IntPtr.Zero) CloseHandle(map);
            if(target!=IntPtr.Zero) CloseHandle(target);
        }
    }
    [DllImport("kernel32.dll")] static extern bool GetExitCodeProcess(IntPtr h,out uint c);
    static void Capture(IntPtr target,int pid,long created,string dir,string snapshot,string script) {
        // An exclusive archive lock coordinates quick reloads. Fixed slots bound
        // storage to two 32MiB dumps plus at most one 32MiB temporary file.
        try {
            using(FileStream archiveLock=new FileStream(Path.Combine(dir,"archive.lock"),FileMode.OpenOrCreate,FileAccess.ReadWrite,FileShare.None)) {
                string one=Path.Combine(dir,"hang-1.dmp"),two=Path.Combine(dir,"hang-2.dmp");
                string path=!File.Exists(one)?one:!File.Exists(two)?two:
                    File.GetLastWriteTimeUtc(one)<=File.GetLastWriteTimeUtc(two)?one:two;
                string partial=path+".partial",report=Path.ChangeExtension(path,"txt");
                if(File.Exists(path)) File.Delete(path);
                if(File.Exists(partial)) File.Delete(partial);
                string header="utc="+DateTime.UtcNow.ToString("o")+Environment.NewLine
                    +Identity(pid,created)+Environment.NewLine+snapshot;
                File.WriteAllText(report,header+"status=capturing"+Environment.NewLine,Encoding.UTF8);
                int result;
                try {result=DumpChild(target,pid,created,partial,dir,script);}
                catch {if(File.Exists(partial)) File.Delete(partial);throw;}
                if(result==0&&File.Exists(partial)&&new FileInfo(partial).Length<=DumpLimit) {
                    if(File.Exists(path)) File.Delete(path);
                    File.Move(partial,path);
                    File.WriteAllText(report,header+"status=captured"+Environment.NewLine+"bytes="+new FileInfo(path).Length+Environment.NewLine,Encoding.UTF8);
                    Record(dir,Identity(pid,created)+" event=dump-saved slot="+Path.GetFileName(path));
                } else {
                    if(File.Exists(partial)) File.Delete(partial);
                    File.WriteAllText(report,header+"status=capture-failed"+Environment.NewLine+"helper_exit="+result+Environment.NewLine,Encoding.UTF8);
                    Record(dir,Identity(pid,created)+" event=dump-failed helper_exit="+result);
                }
            }
        } catch { Record(dir,Identity(pid,created)+" event=archive-failed win32="+Marshal.GetLastWin32Error()); }
    }
    static int DumpChild(IntPtr target,int pid,long created,string partial,string dir,string script) {
        IntPtr job=CreateJobObject(IntPtr.Zero,null);
        Process child=null;
        IntPtr limits=Marshal.AllocHGlobal(144);
        try {
            for(int i=0;i<144;i+=4) Marshal.WriteInt32(limits,i,0);
            Marshal.WriteInt32(limits,16,0x2000); // KILL_ON_JOB_CLOSE: no orphan dumper
            if(job==IntPtr.Zero||!SetInformationJobObject(job,9,limits,144)) return 70;
            ProcessStartInfo start=new ProcessStartInfo(Path.Combine(Environment.SystemDirectory,@"WindowsPowerShell\v1.0\powershell.exe"));
            start.UseShellExecute=false;start.CreateNoWindow=true;start.WindowStyle=ProcessWindowStyle.Hidden;
            start.Arguments="-NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -File \""+script
                +"\" -Dump -TargetPid "+pid+" -Creation "+created+" -OutputDirectory \""+dir+"\" -DumpPath \""+partial+"\"";
            child=Process.Start(start);
            if(!AssignProcessToJobObject(job,child.Handle)) return 71;
            Stopwatch budget=Stopwatch.StartNew();
            while(!child.WaitForExit(100)) {
                if(WaitForSingleObject(target,0)!=258) return 72;
                if(budget.ElapsedMilliseconds>=15000) return 73;
            }
            return child.ExitCode;
        } finally {
            if(child!=null) { if(!child.HasExited) { child.Kill();child.WaitForExit(3000); } child.Dispose(); }
            if(job!=IntPtr.Zero) CloseHandle(job);
            Marshal.FreeHGlobal(limits);
        }
    }
    public static int Dump(int pid,long created,string path,long maxBytes) {
        IntPtr target=IntPtr.Zero;
        try {
            if(maxBytes<1||maxBytes>DumpLimit) return 10;
            target=Target(pid,created); // refuse PID reuse again in this helper
            if(LoadLibrary(Path.Combine(Environment.SystemDirectory,"dbghelp.dll"))==IntPtr.Zero) return 11;
            using(FileStream file=new FileStream(path,FileMode.Create,FileAccess.ReadWrite,FileShare.Read)) {
                bool ioSeen=false;
                Stopwatch budget=Stopwatch.StartNew();
                DumpCallback callback=delegate(IntPtr parameter,IntPtr input,IntPtr output) {
                    try {
                        int kind=Marshal.ReadInt32(input,4+IntPtr.Size),union=8+IntPtr.Size;
                        if(kind==11) {ioSeen=true;Marshal.WriteInt32(output,1);return true;} // S_FALSE: our IO
                        if(kind==12) {
                            long offset=Marshal.ReadInt64(input,union+IntPtr.Size);
                            IntPtr buffer=Marshal.ReadIntPtr(input,union+IntPtr.Size+8);
                            uint length=(uint)Marshal.ReadInt32(input,union+2*IntPtr.Size+8);
                            if(offset<0||offset>maxBytes||length>maxBytes-offset||budget.ElapsedMilliseconds>10000) {
                                Marshal.WriteInt32(output,unchecked((int)0x80070070)); return true;
                            }
                            file.Position=offset;
                            byte[] bytes=new byte[Math.Min(65536,(int)length)];
                            uint done=0;
                            while(done<length) {int count=(int)Math.Min((uint)bytes.Length,length-done);Marshal.Copy(IntPtr.Add(buffer,(int)done),bytes,0,count);file.Write(bytes,0,count);done+=(uint)count;}
                            Marshal.WriteInt32(output,0);return true;
                        }
                        if(kind==13) {Marshal.WriteInt32(output,0);return true;}
                        if(kind==6) {Marshal.WriteInt32(output,1);Marshal.WriteInt32(output,4,budget.ElapsedMilliseconds>10000?1:0);return true;}
                        return true;
                    } catch {Marshal.WriteInt32(output,unchecked((int)0x80004005));return false;}
                };
                CallbackInfo info=new CallbackInfo {Callback=callback,Param=IntPtr.Zero};
                bool ok=MiniDumpWriteDump(target,(uint)pid,file.SafeFileHandle.DangerousGetHandle(),0x1120,IntPtr.Zero,IntPtr.Zero,ref info);
                GC.KeepAlive(callback);
                file.Flush();
                return ok&&ioSeen&&file.Length>32&&file.Length<=maxBytes?0:12;
            }
        } catch {return 13;}
        finally {if(target!=IntPtr.Zero) CloseHandle(target);}
    }
}
