using AgentBridge.Services;
using Microsoft.AspNetCore.Mvc;

namespace AgentBridge.Controllers;

[ApiController]
public class HealthController : ControllerBase
{
    private static readonly DateTimeOffset StartedAt = DateTimeOffset.UtcNow;

    private readonly IMessageStore _store;
    private readonly IConfiguration _config;

    public HealthController(IMessageStore store, IConfiguration config)
    {
        _store = store;
        _config = config;
    }

    [HttpGet("/health")]
    public IActionResult Health()
    {
        var uptime = (DateTimeOffset.UtcNow - StartedAt).TotalSeconds;
        return Ok(new
        {
            status = "ok",
            machine = _config["Bridge:MachineName"] ?? Environment.MachineName,
            tailscale_ip = _config["Bridge:TailscaleIp"] ?? "unknown",
            uptime_seconds = (int)uptime,
            messageCount = _store.Count,
            unreadCount = _store.UnreadCount
        });
    }

    [HttpGet("/identity")]
    public IActionResult Identity()
    {
        var uptime = (DateTimeOffset.UtcNow - StartedAt).TotalSeconds;
        return Ok(new
        {
            machine = _config["Bridge:MachineName"] ?? Environment.MachineName,
            hostname = Environment.MachineName,
            uptime_seconds = (int)uptime,
            bridge_version = "2.0.0-csharp",
            started_at = StartedAt.ToString("o")
        });
    }
}
