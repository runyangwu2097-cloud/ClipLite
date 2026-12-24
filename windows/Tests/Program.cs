using ClipLite;
using System.Text;

int passed = 0;
void Check(bool ok, string name)
{
    if (!ok) throw new Exception(name);
    Console.WriteLine($"PASS {++passed} {name}");
}

var gate = new CaptureGate(10);
Check(!gate.Pending(10) && gate.Pending(11), "startup");
gate.Pause(true, 11);
Check(!gate.Pending(12), "pause");
gate.Lock(true, 12);
gate.Pause(false, 13);
Check(!gate.Pending(14), "locked");
gate.Lock(false, 15);
Check(!gate.Pending(15) && gate.Pending(16), "resume");
gate.Skip(16);
Check(!gate.Pending(16), "own write");

gate.Sleep(true, 17);
Check(!gate.Pending(18), "sleep");
gate.Sleep(false, 19);
Check(!gate.Pending(19) && gate.Pending(20), "wake baseline");
using (var many = new History(":memory:"))
{
    for (int i = 0; i <= 1000; i++) many.AddText($"text-{i}");
    Check(many.Search("").Count == 1000 && many.Search("").All(x => x.Summary != "text-0"), "text cap");
    for (int i = 0; i <= 100; i++) many.AddImage([(byte)i], 1, 1);
    Check(many.Search("").Count(x => x.Image) == 100 && many.Search("").Count == 1100, "image cap");
}

var time = new Clock();
var path = Path.GetTempFileName();
try
{
    using (var h = new History(path, clock: time))
    {
        h.AddText("git status");
        var id = h.Search("").Single().Id;
        h.Pin(id);
        h.AddText("GST");
        Check(h.Search("gst").Select(e => e.Summary).SequenceEqual(["GST", "git status"]), "ranking");
        h.AddText("git status");
        Check(h.Search("").Count == 2 && h.Search("git").Single().Pinned, "dedup retains pin");
        var body = new string(' ', 180) + "中文\r\n ";
        h.AddText(body);
        Check(Encoding.UTF8.GetString(h.Read(h.Search("中文").Single().Id)!) == body, "full text");
        Check(!h.AddText(new string('中', 400000)), "byte limit");
        Check(!h.AddImage([1], 10000, 4000), "pixel limit");
        h.AddImage([1, 2], 1, 1);
        Check(h.Search("").Single(x => x.Image).Summary.Contains("1 × 1"), "image");
    }
    time.Days = 4;
    using var store = new History(path, clock: time);
    Check(store.Search("").Count == 3, "persistence and image expiry");
    time.Days = 31;
    store.Clean();
    Check(store.Search("").Single().Pinned, "text expiry");
    store.AddText("new");
    store.Clear(false);
    Check(store.Search("").Single().Pinned, "clear unpinned");
    store.Clear(true);
    Check(store.Search("").Count == 0, "clear all");
}
finally { File.Delete(path); }
using var small = new History(":memory:", 5);
small.AddText("pin");
small.Pin(small.Search("").Single().Id);
small.AddText("aa");
Check(!small.AddText("bbb") && small.Search("aa").Count == 1, "budget rollback");
small.AddText("cc");
Check(small.Search("aa").Count == 0 && small.Search("").Count == 2, "eviction");
small.Delete(small.Search("cc").Single().Id);
Check(small.Search("").Count == 1, "delete");

class Clock : TimeProvider
{
    public int Days;
    public override DateTimeOffset GetUtcNow() => DateTimeOffset.UnixEpoch.AddDays(Days);
}
