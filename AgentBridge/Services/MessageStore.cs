using System.Collections.Concurrent;
using AgentBridge.Models;

namespace AgentBridge.Services;

public class MessageStore : IMessageStore
{
    private readonly ConcurrentDictionary<int, Message> _messages = new();
    private int _nextId = 1;

    public IEnumerable<Message> GetAll(string? from = null, string? to = null, string? status = null)
    {
        var query = _messages.Values.AsEnumerable();

        if (!string.IsNullOrEmpty(from))
            query = query.Where(m => m.From.Equals(from, StringComparison.OrdinalIgnoreCase));

        if (!string.IsNullOrEmpty(to))
            query = query.Where(m => m.To.Equals(to, StringComparison.OrdinalIgnoreCase));

        if (!string.IsNullOrEmpty(status))
            query = query.Where(m => m.Status.Equals(status, StringComparison.OrdinalIgnoreCase));

        return query.OrderByDescending(m => m.Timestamp).ToList();
    }

    public IEnumerable<Message> GetUnread(string? from = null, string? to = null)
    {
        return GetAll(from, to, "unread");
    }

    public Message? GetById(int id)
    {
        _messages.TryGetValue(id, out var message);
        return message;
    }

    public Message Add(string from, string to, string content, string type, string? sourceIp)
    {
        var id = Interlocked.Increment(ref _nextId) - 1;
        var message = new Message
        {
            Id = id,
            From = from,
            To = to,
            Content = content,
            Type = type,
            Status = "unread",
            Timestamp = DateTimeOffset.UtcNow,
            SourceIp = sourceIp
        };
        _messages[id] = message;
        return message;
    }

    public bool MarkAsRead(int id)
    {
        if (!_messages.TryGetValue(id, out var message))
            return false;

        message.Status = "read";
        message.ReadAt = DateTimeOffset.UtcNow.ToString("o");
        return true;
    }

    public int MarkAllAsRead()
    {
        var unread = _messages.Values.Where(m => m.Status == "unread").ToList();
        var now = DateTimeOffset.UtcNow.ToString("o");
        foreach (var m in unread)
        {
            m.Status = "read";
            m.ReadAt = now;
        }
        return unread.Count;
    }

    public bool Delete(int id)
    {
        return _messages.TryRemove(id, out _);
    }

    public int Clear()
    {
        var count = _messages.Count;
        _messages.Clear();
        return count;
    }

    public int Count => _messages.Count;
    public int UnreadCount => _messages.Values.Count(m => m.Status == "unread");
}
