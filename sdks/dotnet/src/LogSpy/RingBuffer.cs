using System.Collections.Generic;

namespace LogSpy;

/// <summary>Keeps the last messages (as JSON text) for a debugger that joins later.</summary>
internal sealed class LogSpyRingBuffer
{
    private readonly struct Entry
    {
        public Entry(string id, string json, int bytes)
        {
            Id = id;
            Json = json;
            Bytes = bytes;
        }

        public string Id { get; }
        public string Json { get; }
        public int Bytes { get; }
    }

    private readonly LinkedList<Entry> _entries = new();
    private readonly int _maxItems;
    private readonly long _maxBytes;
    private long _bytes;

    public LogSpyRingBuffer(int maxItems = 5000, long maxBytes = 24L * 1024 * 1024)
    {
        _maxItems = maxItems < 0 ? 0 : maxItems;
        _maxBytes = maxBytes;
    }

    public int Count => _entries.Count;

    public void Append(string id, string json)
    {
        if (_maxItems == 0) return;
        var bytes = json.Length * 2;
        _entries.AddLast(new Entry(id, json, bytes));
        _bytes += bytes;
        while (_entries.Count > _maxItems || (_bytes > _maxBytes && _entries.Count > 1))
        {
            _bytes -= _entries.First!.Value.Bytes;
            _entries.RemoveFirst();
        }
    }

    /// <summary>Everything after the newest entry with <paramref name="latestId"/>; all when empty or unknown.</summary>
    public List<string> Since(string? latestId)
    {
        var all = new List<Entry>(_entries);
        var start = 0;
        if (!string.IsNullOrEmpty(latestId))
        {
            for (var i = all.Count - 1; i >= 0; i--)
            {
                if (all[i].Id == latestId)
                {
                    start = i + 1;
                    break;
                }
            }
        }

        var result = new List<string>(all.Count - start);
        for (var i = start; i < all.Count; i++) result.Add(all[i].Json);
        return result;
    }

    public void Clear()
    {
        _entries.Clear();
        _bytes = 0;
    }
}
