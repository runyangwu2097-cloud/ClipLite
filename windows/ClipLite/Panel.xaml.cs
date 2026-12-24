using System;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Media.Imaging;
using System.Windows.Threading;
using Forms = System.Windows.Forms;
using static ClipLite.Native;

namespace ClipLite;

public partial class Panel : Window
{
    readonly History history;
    readonly CaptureGate gate = new(GetClipboardSequenceNumber());
    readonly Forms.NotifyIcon tray = new();
    readonly DispatcherTimer timer = new() { Interval = TimeSpan.FromMilliseconds(500) };
    readonly nint handle;
    nint target;
    uint process;
    bool busy, quitting;
    DateTime cleanAt = DateTime.UtcNow.AddHours(1);

    [STAThread]
    public static void Main()
    {
        using var mutex = new Mutex(true, @"Local\ClipLite.Windows", out bool first);
        if (!first) return;
        try
        {
            var folder = Directory.CreateDirectory(Path.Combine(
                Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "ClipLite"));
            using var history = new History(Path.Combine(folder.FullName, "history.db"));
            var app = new Application { ShutdownMode = ShutdownMode.OnExplicitShutdown };
            var panel = new Panel(history);
            app.MainWindow = panel;
            app.Run();
        }
        catch (Exception ex)
        {
            MessageBox.Show($"ClipLite 无法运行（{ex.GetType().Name}）。请检查数据目录和运行环境。", "ClipLite");
        }
    }

    Panel(History history)
    {
        this.history = history;
        InitializeComponent();
        handle = new WindowInteropHelper(this).EnsureHandle();
        HwndSource.FromHwnd(handle).AddHook(Message);
        if (!WTSRegisterSessionNotification(handle, 0))
            throw new InvalidOperationException("Session notification unavailable");

        var menu = new Forms.ContextMenuStrip();
        menu.Items.Add("打开历史", null, (_, _) => Toggle(false));
        var pause = new Forms.ToolStripMenuItem("暂停采集") { CheckOnClick = true };
        pause.CheckedChanged += (_, _) =>
        {
            gate.Pause(pause.Checked, GetClipboardSequenceNumber());
            State.Text = pause.Checked ? "已暂停" : "";
            tray.Text = pause.Checked ? "ClipLite · 已暂停" : "ClipLite";
        };
        menu.Items.Add(pause);
        menu.Items.Add("清除未固定记录…", null, (_, _) => Clear(false));
        menu.Items.Add("清空全部记录…", null, (_, _) => Clear(true));
        menu.Items.Add("退出", null, (_, _) =>
        {
            quitting = true;
            timer.Stop();
            UnregisterHotKey(handle, 1);
            WTSUnRegisterSessionNotification(handle);
            tray.Dispose();
            menu.Dispose();
            Application.Current.Shutdown();
        });
        tray.Icon = System.Drawing.Icon.ExtractAssociatedIcon(Environment.ProcessPath!) ?? System.Drawing.SystemIcons.Application;
        tray.Text = "ClipLite";
        tray.ContextMenuStrip = menu;
        tray.MouseClick += (_, e) => { if (e.Button == Forms.MouseButtons.Left) Toggle(false); };
        tray.Visible = true;
        if (!RegisterHotKey(handle, 1, 0x4003, 0x56))
            Notify("Ctrl+Alt+V 已被占用，请从托盘打开。");

        timer.Tick += (_, _) => Capture();
        timer.Start();
        PreviewKeyDown += Keys;
        Query.TextChanged += (_, _) => { if (IsVisible) Guard(() => Refresh()); };
        Rows.PreviewMouseLeftButtonUp += (_, e) =>
        {
            if (ItemsControl.ContainerFromElement(Rows, e.OriginalSource as DependencyObject)
                is ListBoxItem { DataContext: Entry item }) Choose(item, true);
        };
        Closing += (_, e) => { if (!quitting) { e.Cancel = true; Hide(); } };
        Deactivated += (_, _) => { if (IsVisible) Hide(); };
    }

    nint Message(nint hwnd, int msg, nint w, nint l, ref bool handled)
    {
        // WM_POWERBROADCAST: discard changes during suspend/resume.
        if (msg == 0x218 && (w == 4 || w == 7 || w == 18))
            gate.Sleep(w == 4, GetClipboardSequenceNumber());
        if (msg == 0x312 && w == 1) Toggle(true);
        if (msg == 0x2B1 && (w == 7 || w == 8))
        {
            gate.Lock(w == 7, GetClipboardSequenceNumber());
            Hide();
        }
        return 0;
    }

    void Notify(string message) => tray.ShowBalloonTip(2500, "ClipLite", message, Forms.ToolTipIcon.Info);
    void Guard(Action work)
    {
        try { work(); }
        catch (Exception) { Notify("操作失败，请检查本地存储或剪贴板。"); }
    }

    void Clear(bool all)
    {
        if (busy || gate.Locked) return;
        busy = true;
        try
        {
            Guard(() =>
            {
                var rows = history.Search("");
                int count = all ? rows.Count : rows.FindAll(x => !x.Pinned).Count;
                string kind = all ? "全部" : "未固定";
                if (MessageBox.Show($"删除{kind} {count} 条记录？系统剪贴板会保留。", "ClipLite",
                    MessageBoxButton.YesNo, MessageBoxImage.Warning, MessageBoxResult.No) == MessageBoxResult.Yes)
                    history.Clear(all);
            });
        }
        finally { gate.Skip(GetClipboardSequenceNumber()); busy = false; }
    }

    void Capture()
    {
        if (busy || !gate.Enabled) return;
        if (DateTime.UtcNow >= cleanAt)
        {
            cleanAt = DateTime.UtcNow.AddHours(1);
            Guard(history.Clean);
        }
        var seq = GetClipboardSequenceNumber();
        if (!gate.Pending(seq)) return;
        busy = true;
        try
        {
            var data = Clipboard.GetDataObject();
            if (data == null) return;
            gate.Skip(seq);
            foreach (string format in new[] { DataFormats.FileDrop,"ExcludeClipboardContentFromMonitorProcessing",
                "CanIncludeInClipboardHistory","ClipboardViewerIgnore","DisableClipboardHistory" })
                if (data.GetDataPresent(format, false)) return;

            bool changed = false;
            bool Current() => seq == GetClipboardSequenceNumber() && gate.Enabled;
            if (data.GetDataPresent("PNG", false) || data.GetDataPresent(DataFormats.Bitmap) || data.GetDataPresent(DataFormats.Dib))
            {
                BitmapSource? bitmap;
                if (data.GetData("PNG", false) is MemoryStream png)
                {
                    if (png.Length > History.ImageLimit) return;
                    png.Position = 0;
                    bitmap = new PngBitmapDecoder(png, BitmapCreateOptions.DelayCreation, BitmapCacheOption.OnDemand).Frames[0];
                }
                else bitmap = Clipboard.GetImage();
                if (bitmap == null || (long)bitmap.PixelWidth * bitmap.PixelHeight > 33000000) return;
                var encoder = new PngBitmapEncoder();
                encoder.Frames.Add(BitmapFrame.Create(bitmap));
                using var output = new MemoryStream();
                encoder.Save(output);
                if (output.Length <= History.ImageLimit && Current())
                    changed = history.AddImage(output.ToArray(), bitmap.PixelWidth, bitmap.PixelHeight);
            }
            else if (data.GetData(DataFormats.UnicodeText) is string text && Current())
                changed = history.AddText(text);
            if (changed && IsVisible) Refresh(keep: (Rows.SelectedItem as Entry)?.Id);
        }
        catch (COMException) { /* Clipboard owner may be busy. */ }
        catch (Exception) { gate.Skip(seq); Notify("本次剪贴板内容无法保存。"); }
        finally { busy = false; }
    }

    void Toggle(bool hotkey)
    {
        if (busy || gate.Locked) return;
        if (IsVisible) { Hide(); return; }
        target = hotkey ? GetForegroundWindow() : 0;
        GetWindowThreadProcessId(target, out process);
        Query.Clear();
        Guard(() =>
        {
            Refresh();
            Show();
            Activate();
            Query.Focus();
        });
    }

    void Refresh(int index = 0, long? keep = null)
    {
        var rows = history.Search(Query.Text);
        Rows.ItemsSource = rows;
        Hint.Visibility = Query.Text.Length == 0 ? Visibility.Visible : Visibility.Hidden;
        Empty.Text = rows.Count != 0 ? "" : Query.Text.Length == 0 ? "复制文字或图片后，记录会显示在这里" : "没有匹配的记录";
        Count.Text = $"{rows.Count} 条";
        Select(keep is long id ? rows.FindIndex(x => x.Id == id) : index);
    }

    void Select(int index)
    {
        if (Rows.Items.Count == 0) return;
        Rows.SelectedIndex = Math.Clamp(index, 0, Rows.Items.Count - 1);
        Rows.ScrollIntoView(Rows.SelectedItem);
    }

    static ScrollViewer? FindScroll(DependencyObject root)
    {
        if (root is ScrollViewer viewer) return viewer;
        for (int i = 0; i < System.Windows.Media.VisualTreeHelper.GetChildrenCount(root); i++)
            if (FindScroll(System.Windows.Media.VisualTreeHelper.GetChild(root, i)) is { } child)
                return child;
        return null;
    }

    void Keys(object sender, KeyEventArgs e)
    {
        bool ctrl = Keyboard.Modifiers == ModifierKeys.Control;
        if (!ctrl && Keyboard.Modifiers != ModifierKeys.None) return;
        int i = Rows.SelectedIndex;
        if (e.Key == Key.Escape) Hide();
        else if (e.Key == Key.Up || e.Key == Key.Down) Select(i + (e.Key == Key.Up ? -1 : 1));
        else if (Rows.SelectedItem is Entry item)
        {
            if (ctrl && e.Key == Key.P) Guard(() => { history.Pin(item.Id); Refresh(keep: item.Id); });
            else if (ctrl && e.Key == Key.Delete) Guard(() => { history.Delete(item.Id); Refresh(i); });
            else if (ctrl && e.Key == Key.C && Query.SelectionLength == 0) Choose(item, false);
            else if (e.Key == Key.Enter) Choose(item, true);
            else if (ctrl && e.Key is >= Key.D1 and <= Key.D9)
            {
                int first = (int)(FindScroll(Rows)?.VerticalOffset ?? 0);
                int offset = first + (e.Key - Key.D1);
                if (offset < Rows.Items.Count) Choose((Entry)Rows.Items[offset], true);
            }
            else return;
        }
        else return;
        e.Handled = true;
    }

    async void Choose(Entry item, bool paste)
    {
        if (busy || gate.Locked) return;
        busy = true;
        try
        {
            var bytes = history.Read(item.Id);
            if (bytes == null) return;
            if (item.Image)
            {
                using var stream = new MemoryStream(bytes);
                Clipboard.SetImage(BitmapFrame.Create(stream, BitmapCreateOptions.None, BitmapCacheOption.OnLoad));
            }
            else Clipboard.SetText(Encoding.UTF8.GetString(bytes));
            var sequence = GetClipboardSequenceNumber();
            gate.Skip(sequence);
            Hide();
            if (!paste) return;
            if (target != 0) SetForegroundWindow(target);
            await Task.Delay(110);
            if (!quitting && !gate.Locked && sequence == GetClipboardSequenceNumber() && !Paste(target, process))
                Notify("已复制，请在目标窗口按 Ctrl+V。");
        }
        catch (Exception) { if (!quitting) Notify("无法完成复制或粘贴，请重试。"); }
        finally { busy = false; }
    }
}
