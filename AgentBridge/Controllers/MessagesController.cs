using AgentBridge.Models;
using AgentBridge.Services;
using Microsoft.AspNetCore.Mvc;

namespace AgentBridge.Controllers;

[ApiController]
[Route("messages")]
public class MessagesController : ControllerBase
{
    private readonly IMessageStore _store;
    private readonly ILogger<MessagesController> _logger;

    public MessagesController(IMessageStore store, ILogger<MessagesController> logger)
    {
        _store = store;
        _logger = logger;
    }

    // GET /messages?from=&to=&status=
    [HttpGet]
    public IActionResult GetMessages(
        [FromQuery] string? from = null,
        [FromQuery] string? to = null,
        [FromQuery] string? status = null)
    {
        var messages = _store.GetAll(from, to, status);
        return Ok(messages);
    }

    // GET /messages/unread?from=&to=
    [HttpGet("unread")]
    public IActionResult GetUnread(
        [FromQuery] string? from = null,
        [FromQuery] string? to = null)
    {
        var messages = _store.GetUnread(from, to);
        return Ok(messages);
    }

    // GET /messages/{id}
    [HttpGet("{id:int}")]
    public IActionResult GetById(int id)
    {
        var message = _store.GetById(id);
        if (message == null)
            return NotFound(new { error = $"Message {id} not found" });

        return Ok(message);
    }

    // POST /messages
    [HttpPost]
    public IActionResult Send([FromBody] SendMessageRequest request)
    {
        if (string.IsNullOrWhiteSpace(request.From))
            return BadRequest(new { error = "from is required" });
        if (string.IsNullOrWhiteSpace(request.To))
            return BadRequest(new { error = "to is required" });
        if (string.IsNullOrWhiteSpace(request.Content))
            return BadRequest(new { error = "content is required" });

        var sourceIp = HttpContext.Connection.RemoteIpAddress?.ToString();
        var message = _store.Add(request.From, request.To, request.Content, request.Type ?? "text", sourceIp);

        _logger.LogInformation("Message {Id} received from {From} to {To}", message.Id, message.From, message.To);

        return CreatedAtAction(nameof(GetById), new { id = message.Id }, message);
    }

    // POST /messages/{id}/read
    [HttpPost("{id:int}/read")]
    public IActionResult MarkAsRead(int id)
    {
        var success = _store.MarkAsRead(id);
        if (!success)
            return NotFound(new { error = $"Message {id} not found" });

        var message = _store.GetById(id);
        return Ok(new { success = true, message });
    }

    // POST /messages/read-all
    [HttpPost("read-all")]
    public IActionResult MarkAllAsRead()
    {
        var count = _store.MarkAllAsRead();
        return Ok(new { success = true, markedRead = count });
    }

    // DELETE /messages/{id}
    [HttpDelete("{id:int}")]
    public IActionResult Delete(int id)
    {
        var success = _store.Delete(id);
        if (!success)
            return NotFound(new { error = $"Message {id} not found" });

        return Ok(new { success = true, deleted = id });
    }

    // DELETE /messages
    [HttpDelete]
    public IActionResult Clear()
    {
        var count = _store.Clear();
        return Ok(new { success = true, cleared = count });
    }
}

public class SendMessageRequest
{
    public string? From { get; set; }
    public string? To { get; set; }
    public string? Content { get; set; }
    public string? Type { get; set; }
}
