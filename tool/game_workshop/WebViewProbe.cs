// Disposable local test only. No account, application bridge or user files.
using System;
using System.IO;
using System.Text;
using System.Threading.Tasks;
using System.Windows.Forms;
using Microsoft.Web.WebView2.Core;
using Microsoft.Web.WebView2.WinForms;

class WebViewProbe : Form {
    readonly string root = AppDomain.CurrentDomain.BaseDirectory;
    static int status = 1;
    [STAThread] static int Main() {
        Application.Run(new WebViewProbe());
        return status;
    }
    WebViewProbe() {
        ShowInTaskbar = false;
        Opacity = 0;
        Load += async (s,e) => {
            try {
                var profile = Path.Combine(root, "temp-profile");
                var environment = await CoreWebView2Environment.CreateAsync(null, profile);
                Console.WriteLine(environment.BrowserVersionString);
                var save = Path.Combine(root,"save.json");
                var first = await Run(environment, "null");
                File.WriteAllText(save,first);
                var next = await Run(environment,File.ReadAllText(save));
                Console.WriteLine(first);
                Console.WriteLine(next);
                if (!next.Contains("\"herbs\":5") || !next.Contains("\"phase\":4")) throw new Exception("Resume mismatch");
                status=0;
            } catch(Exception ex) {
                Console.Error.WriteLine(ex);
            } finally { Close(); }
        };
    }
    async Task<string> Run(CoreWebView2Environment environment,string saved) {
        using (var view = new WebView2()) {
            var result = new TaskCompletionSource<string>();
            Controls.Add(view);
            view.Width=420;
            view.Height=340;
            await view.EnsureCoreWebView2Async(environment);
            view.CoreWebView2.Settings.AreHostObjectsAllowed=false;
            view.CoreWebView2.Settings.AreDevToolsEnabled=false;
            view.CoreWebView2.WebMessageReceived += (s,e)=>result.TrySetResult(e.TryGetWebMessageAsString());
            view.CoreWebView2.NavigateToString(File.ReadAllText(Path.Combine(root,"probe.html"),Encoding.UTF8).Replace("RESTORE_STATE",saved));
            await Task.Delay(100);
            view.Width=1080;
            view.Height=760;
            if(await Task.WhenAny(result.Task,Task.Delay(12000))!=result.Task) throw new TimeoutException();
            var message = await result.Task;
            if(message.StartsWith("error")) throw new Exception(message);
            return message;
        }
    }
}
