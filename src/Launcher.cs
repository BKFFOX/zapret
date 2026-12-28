using System;
using System.IO;
using System.Windows.Forms;
using System.Diagnostics;
using System.Threading;
using System.Reflection;
[assembly:AssemblyTitle("Запрет")]
[assembly:AssemblyVersion("4.0.1.0")]
class Launcher {
 [STAThread] static void Main(string[] args) {
  bool tray = args.Length==1 && args[0]=="--tray";
  try {
   EventWaitHandle ev;
   if(EventWaitHandle.TryOpenExisting(@"Local\Zapret33Show",out ev)){
    if(!tray)ev.Set();
    ev.Dispose();return;
   }
   string root=AppDomain.CurrentDomain.BaseDirectory;
   var info=new ProcessStartInfo(Path.Combine(Environment.SystemDirectory,@"WindowsPowerShell\v1.0\powershell.exe"),
   "-NoProfile -STA -ExecutionPolicy RemoteSigned -File \""+Path.Combine(root,"App.ps1")+"\""+(tray?" -Tray":""));
   info.UseShellExecute=false; info.CreateNoWindow=true; info.WorkingDirectory=root;
   info.RedirectStandardError=true;
   using(var p=Process.Start(info)){
    string error=p.StandardError.ReadToEnd(); p.WaitForExit();
    if(p.ExitCode!=0 && !tray)MessageBox.Show("Не удалось открыть меню.\n"+error.Substring(0,Math.Min(500,error.Length)),"Запрет");
   }
  } catch(Exception e){if(!tray)MessageBox.Show(e.Message,"Запрет");}
 }
}
