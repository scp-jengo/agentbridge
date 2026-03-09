using AgentBridge.Models;

namespace AgentBridge.Services;

public interface IMessageStore
{
    IEnumerable<Message> GetAll(string? from = null, string? to = null, string? status = null);
    IEnumerable<Message> GetUnread(string? from = null, string? to = null);
    Message? GetById(int id);
    Message Add(string from, string to, string content, string type, string? sourceIp);
    bool MarkAsRead(int id);
    int MarkAllAsRead();
    bool Delete(int id);
    int Clear();
    int Count { get; }
    int UnreadCount { get; }
}
