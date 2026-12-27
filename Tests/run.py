import os, sys, re, time, zlib, struct, tempfile, subprocess, statistics, select, sqlite3
import signal
from pathlib import Path
from contextlib import contextmanager


def png(n, w=3840, h=2160):
    def chunk(t, d):
        return struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d))

    row = b"\0" + bytes([n % 256, n // 256, 187]) * w
    return (
        b"\x89PNG\r\n\x1a\n"
        + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0))
        + chunk(b"IDAT", zlib.compress(row * h, 1))
        + chunk(b"IEND", b"")
    )


@contextmanager
def session(folder):
    global proc, root
    root = Path(folder)
    proc = subprocess.Popen(
        [os.getenv("CLIP_RUNNER", ".build/ClipLiteTest")],
        stdin=subprocess.PIPE,
        stdout=subprocess.PIPE,
        text=True,
        env=dict(os.environ, CLIP_TEST=folder),
    )
    try:
        print(proc.stdout.readline().strip(), proc.pid)
        yield
    finally:
        if proc.poll() is None:
            proc.stdin.write("quit\n")
            proc.stdin.flush()
            proc.wait(timeout=10)


def send(line, expect=None):
    proc.stdin.write(line + "\n")
    proc.stdin.flush()
    if not select.select([proc.stdout], [], [], 120)[0]:
        raise TimeoutError(line[:12])
    result = proc.stdout.readline().strip()
    if result == "INTERRUPTED":
        raise InterruptedError("panel lost focus")
    assert result and result != "ERROR" and not result.startswith("failed:") and (expect is None or str(expect) == result), (
        line[:15],
        expect,
        result,
    )
    return result


def functional():
    send("screen")
    for name in ("hint.png", "long-hint.png"):
        (Path(".build") / name).write_bytes((root / name).read_bytes())
    Path(".build/canvas.png").write_bytes((root/"canvas.png").read_bytes())
    send("hotkey")
    send("privacy")
    send("sleep")
    send("lock")
    send("wake")
    send("text hidden", 0)
    send("unlock")

    for action, count in [
        ("unit", "OK"),
        ("secret x", 0),
        ("pause", "OK"),
        ("text skipped", 0),
        ("pause", "OK"),
        ("lock", "OK"),
        ("text hidden", 0),
        ("unlock", "OK"),
        ("burst x", 1),
        ("race test", 0),
        ("text https://example.com/docs", 1),
        ("pin", "OK"),
        ("text 上午会议记录", 2),
        ("text 上午会议记录", 2),
        ("text git_status", 3),
    ]:
        send(action, count)
    (root / "input").write_bytes(png(42))
    send("png input", 4)
    send("settings")
    send("pause")
    for language in ("zh-Hans", "en"):
        send("language " + language, language)
        time.sleep(0.25)
        send("shot")
        Path(f".build/settings-{language}.png").write_bytes((root / "shot.png").read_bytes())
        send("layout settings", "OK")
    send("closeSettings")
    send("pause")
    for language in ("zh-Hans", "en"):
        send("language " + language, language)
        for page in ("guide", "reopenGuide"):
            send(page)
            time.sleep(0.2)
            send("shot")
            Path(f".build/{page}-{language}.png").write_bytes((root / "shot.png").read_bytes())
            if page == "guide":
                send("enable")
        send("enable")
    for language in ("zh-Hans", "en"):
        send("language " + language, language)
        send("screen")
        for name in ("hint", "long-hint", "editor-long", "scroll-map"):
            Path(f".build/{name}-{language}.png").write_bytes((root / f"{name}.png").read_bytes())
        send("show")
        for style in ("light", "dark"):
            send(style)
            time.sleep(0.08)
            send("shot")
            Path(f".build/history-{language}-{style}.png").write_bytes((root / "shot.png").read_bytes())
            send("layout history", "OK")
        send("close")
    send("language system")
    send("show")
    for category, expected in [(1, 1), (2, 3), (4, 1), (3, 1), (0, 4)]:
        send(f"category {category}", expected)
        send("preview", "image" if category == 3 else "text")
    send("previewNext", "OK")
    send("category 4", 1)
    assert send("search git").split()[1] == "0"
    send("category 2", 1)
    send("close")
    for action in (5, 7):
        send("show")
        send(f"historyAction {action}", "OK")
    send("show")
    send("navigation")
    send("show")
    time.sleep(0.3)
    send("shot")
    Path(".build/shot.png").write_bytes((root / "shot.png").read_bytes())
    send("dark")
    time.sleep(0.25)
    send("shot")
    Path(".build/dark.png").write_bytes((root / "shot.png").read_bytes())
    assert send("search 上午").split()[1] == "1"
    send("paste")
    send("count", 4)
    send("ordinary")
    send("count", 1)
    send("clear")
    send("count", 0)
    assert not list((root / "Images").iterdir())
    send("multiline", 1)
    send("show")
    send("click")
    send("verifyText")
    send("png input", 2)
    send("show")
    send("click")
    send("verifyImage")
    send("clear")
    send("ocrFixture")
    send("show")
    send("historyAction 4", "OK")
    send("clear")
    for i in range(20):
        send(f"text boundary{i}", i + 1)
    assert send("show").split()[1] == "20"
    send("paging", "00")
    send("close")
    send("text extra", 21)
    assert send("show").split()[1] == "20"
    send("paging", "01")
    assert send("page 20").split()[1] == "1"
    send("paging", "10")
    assert send("search boundary").split()[1] == "20"
    send("paging", "00")
    send("close")
    send("clear")
    send("settings")
    time.sleep(0.4)
    send("shot")
    Path(".build/settings.png").write_bytes((root / "shot.png").read_bytes())
    print("functional OK")


def sample(label):
    children = subprocess.run(
        ["pgrep", "-P", str(proc.pid)], capture_output=True, text=True
    ).stdout.split()
    totals = memory(label, proc.pid)
    for child in children:
        try:
            values = memory(label + "-decoder", child)
        except subprocess.CalledProcessError:
            if subprocess.run(["ps", "-p", child], capture_output=True).returncode == 0:
                raise
            continue
        totals = [a + b for a, b in zip(totals, values)]
        print(label + "-combined current and peak upper bound", *totals)
    return totals[0]


def memory(label, pid):
    raw = subprocess.check_output(["vmmap", "-summary", str(pid)], text=True)
    values = [
        float(n) * dict(K=1 / 1024, M=1, G=1024, B=1 / 1048576)[u]
        for n, u in re.findall(r"Physical footprint.*?:\s*([.0-9]+)([BKMG])", raw)
    ]
    print(label, time.time(), *values, re.findall(r"swapped_out=(\S+)", raw))
    return values


def stable(label):
    if fast:
        return sample(label)
    time.sleep(30)
    start = time.monotonic()
    data = []
    for i in range(30):
        time.sleep(max(0, start + i - time.monotonic()))
        data.append(sample(label))
    result = statistics.median(data)
    print(label, "median", result)
    return result


def texts(n=1000, start=0):
    for i in range(n):
        text = f"测试_{i + start}_Swift"
        send("text " + text + "x" * (1024 - len(text.encode())), i + 1)
    assert (
        sqlite3.connect(root / "history.sqlite")
        .execute("select count(distinct body) from items where size=1024")
        .fetchone()[0]
        == n
    )
    print("text sent, retained", n, "deduplicated 0 skipped 0 evicted 0")


def pictures(base=0):
    for i in range(100):
        data = png(i)
        assert len(data) <= 1048576
        (root / "input").write_bytes(data)
        send("png input", base + i + 1)
    sample("capture")
    for i in (0, 49, 99):
        assert (root / "Images" / f"{base + i + 1}.original").read_bytes() == png(i)
    print("PNG sent, retained 100 deduplicated 0 skipped 0 evicted 0")
    for attempt in range(5):
        try:
            send("show")
            for i in range(0, 100, 20):
                page = send("page " + str(i)).split()
                assert page[1] == "20", (i, page[1])
                send("scroll")
            sample("browse")
            send("close")
            return
        except InterruptedError:
            print("lost focus during browse; repeating all pages", attempt)
            send("close")
            if attempt == 4:
                raise


def run(case):
    if case in ("P04", "P05", "P06", "P08"):
        sample("cold")
        send("show")
        send("close")
    b = stable("B")
    if case == "P01":

        def cpu():
            t = (
                subprocess.check_output(
                    ["ps", "-p", str(proc.pid), "-o", "time="], text=True
                )
                .strip()
                .split(":")
            )
            return int(t[-2]) * 60 + float(t[-1])

        start = cpu()
        time.sleep(600)
        print("CPU %", (cpu() - start) / 6)
    if case in ("P02", "P04", "P05"):
        texts()
    if case in ("P03", "P04", "P05"):
        pictures(0 if case == "P03" else 1000)
    if case == "P04":
        for k in range(10):
            for i in range(100):
                for attempt in range(4):
                    try:
                        assert len(send("show").split()) == 3
                        send("scroll")
                        assert len(send("search 测试").split()) == 3
                        send("close")
                        break
                    except (AssertionError, InterruptedError):
                        print("interrupted cycle", k, i, attempt)
                        send("close")
                        if attempt == 3:
                            raise
            stable("batch" + str(k + 1))
    if case == "P05":
        send("pin")
        send("clear")
        send("count", 0)
        assert not list((root / "Images").iterdir())
    if case == "P06":
        send("fixture")
        opens = []
        searches = []
        interrupted = 0
        while len(searches) < 100:
            try:
                opened = send("show").split()
                opens.append(float(opened[0]))
                q = ["中文", "test_", "fnt", "missing"][len(searches) % 4]
                result = send("search " + q).split()
            except InterruptedError:
                interrupted += 1
                print("focus interrupted", len(opens), len(searches))
                send("close")
                if interrupted >= 10:
                    raise
                continue
            elapsed, count, _ = result
            assert int(count) == (0 if q == "missing" else 20)
            searches.append(float(elapsed))
            send("close")
        send("show")
        send("rapid")
        send("close")
        for name, values in [("open", opens), ("search", searches)]:
            print(
                name,
                values,
                "p50 p95 max",
                statistics.median(values),
                sorted(values)[(95 * len(values) + 99) // 100 - 1],
                max(values),
            )
    if case == "P08":
        for data in [png(1, 8200, 4100), b"bad", bytes(21000000)]:
            (root / "input").write_bytes(data)
            send("png input", 0)
        send("burst x", 1)
        (root / "input").write_bytes(png(1))
        send("png input", 2)
        sample("stress")
        send("show")
        send("pressure", 0)
        send("close")
        send("normal")
        send("show")
        send("paste")
        print("sent 105 skipped 3 overwritten 99 retained 2")
    if case == "P07":
        hourly = []
        for hour in range(72):
            start = time.monotonic()
            for i in range(50):
                send(f"text hour{hour}_{i}")
            for i in range(5):
                (root / "input").write_bytes(png(hour * 5 + i))
                send("png input")
            for i in range(10):
                for attempt in range(5):
                    try:
                        send("show")
                        assert send("search hour").split()[1] == "20"
                        send("paste")
                        break
                    except InterruptedError:
                        print("Interrupted before paste", hour + 1, i + 1, attempt + 1)
                        send("close")
                        if attempt == 4:
                            raise
                        time.sleep(2)
            retained = min((hour + 1) * 50, 1000) + min((hour + 1) * 5, 100)
            send("count", retained)
            print(
                "hour",
                hour + 1,
                time.ctime(),
                "sent 55 retained",
                retained,
                "cumulative evictions",
                (hour + 1) * 55 - retained,
            )
            with sqlite3.connect(root / "history.sqlite") as db:
                assert (
                    db.execute(
                        "SELECT count(*) FROM items WHERE body LIKE ? ESCAPE '!'",
                        (f"hour{hour}!_%",),
                    ).fetchone()[0]
                    == 50
                )
                originals = db.execute(
                    "SELECT id FROM items WHERE kind!='text' ORDER BY id DESC LIMIT 5"
                ).fetchall()
                assert len(originals) == 5
                for i, (image_id,) in enumerate(reversed(originals)):
                    assert (
                        root / "Images" / f"{image_id}.original"
                    ).read_bytes() == png(hour * 5 + i)
            hourly.append(stable(f"hour{hour + 1}"))
            time.sleep(max(0, 3600 - time.monotonic() + start))
        print(
            "max S",
            max(hourly),
            "end minus start",
            statistics.median(hourly[-6:]) - statistics.median(hourly[:6]),
        )
    s = stable("S")
    print(case, "B S delta", b, s, s - b)


def terminate(_signal, _frame):
    raise SystemExit("Stopped by operator")


signal.signal(signal.SIGTERM, terminate)
fast = "--diagnostic" in sys.argv
for case in [v for v in sys.argv[1:] if v.startswith("P")] or ["functional"]:
    if case == "P09":
        subprocess.run(["scripts/package-check"], check=True)
        continue
    if case != "functional" and not re.fullmatch("P0[1-8]", case):
        raise SystemExit(f"Unknown scenario {case}")
    rounds = 1 if fast or case in ("functional", "P07") else 3
    resume = int(os.getenv("CLIP_RESUME_ROUND", "1"))
    assert 1 <= resume <= rounds
    for n in range(resume - 1, rounds):
        print(
            case,
            n + 1,
            time.ctime(),
            subprocess.getoutput("git rev-parse --short HEAD"),
            subprocess.getoutput("sysctl -n kern.memorystatus_vm_pressure_level"),
        )
        with tempfile.TemporaryDirectory() as folder:
            with session(folder):
                if case == "functional":
                    functional()
                else:
                    run(case)
            if case == "P05":
                with session(folder):
                    send("count", 0)
                    print("restart empty")
