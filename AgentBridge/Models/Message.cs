namespace AgentBridge.Models;

public class Message
{
    public int Id { get; set; }
    public string From { get; set; } = string.Empty;
    public string To { get; set; } = string.Empty;
    public string Content { get; set; } = string.Empty;
    public string Type { get; set; } = "text";
    public string Status { get; set; } = "unread";  // unread | read
    public DateTimeOffset Timestamp { get; set; }
    public string? ReadAt { get; set; }
    public string? SourceIp { get; set; }
}
