using System;
using System.Runtime.InteropServices;

namespace ClipLite;

internal static class Native
{
    [DllImport("user32")] internal static extern uint GetClipboardSequenceNumber();
    [DllImport("user32")] internal static extern bool RegisterHotKey(nint hwnd, int id, uint modifiers, uint key);
    [DllImport("user32")] internal static extern bool UnregisterHotKey(nint hwnd, int id);
    [DllImport("user32")] internal static extern nint GetForegroundWindow();
    [DllImport("user32")] internal static extern bool SetForegroundWindow(nint hwnd);
    [DllImport("user32")] internal static extern uint GetWindowThreadProcessId(nint hwnd, out uint pid);
    [DllImport("wtsapi32")] internal static extern bool WTSRegisterSessionNotification(nint hwnd, int flags);
    [DllImport("wtsapi32")] internal static extern bool WTSUnRegisterSessionNotification(nint hwnd);
    [DllImport("user32")] static extern short GetAsyncKeyState(int key);
    [DllImport("user32")] static extern uint SendInput(uint count, Input[] inputs, int size);

    // INPUT on Windows x64. Its union starts at byte 8 and occupies 32 bytes.
    [StructLayout(LayoutKind.Explicit, Size = 40)]
    struct Input
    {
        [FieldOffset(0)] public uint Type;
        [FieldOffset(8)] public ushort Key;
        [FieldOffset(12)] public uint Flags;
    }

    internal static bool Paste(nint target, uint process)
    {
        if (IntPtr.Size != 8 || target == 0 || process == 0 || GetForegroundWindow() != target ||
            GetWindowThreadProcessId(target, out var current) == 0 || current != process) return false;
        foreach (int key in new[] { 16, 17, 18, 91, 92, 86 })
            if (GetAsyncKeyState(key) < 0) return false;
        static Input Key(ushort code, bool up = false) => new() { Type = 1, Key = code, Flags = up ? 2u : 0u };
        return SendInput(4, [Key(17), Key(86), Key(86, true), Key(17, true)], 40) == 4;
    }
}
