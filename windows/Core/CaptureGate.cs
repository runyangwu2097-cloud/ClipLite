namespace ClipLite;

public sealed class CaptureGate(uint baseline)
{
    uint previous = baseline;
    public bool Paused { get; private set; }
    public bool Locked { get; private set; }
    public void Pause(bool paused, uint sequence) { Paused = paused; previous = sequence; }
    public void Lock(bool locked, uint sequence) { Locked = locked; previous = sequence; }
    bool sleeping;
    public bool Enabled => !Paused && !Locked && !sleeping;
    public void Sleep(bool value, uint sequence) { sleeping = value; previous = sequence; }
    public bool Pending(uint sequence) => Enabled && sequence != previous;
    public void Skip(uint sequence) => previous = sequence;
}
