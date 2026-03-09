namespace AgentBridge.Middleware;

public class AuthMiddleware
{
    private readonly RequestDelegate _next;
    private readonly string _authToken;
    private readonly ILogger<AuthMiddleware> _logger;

    // Paths allowed without auth (GET only)
    private static readonly HashSet<string> PublicPaths = new(StringComparer.OrdinalIgnoreCase)
    {
        "/health",
        "/identity"
    };

    public AuthMiddleware(RequestDelegate next, IConfiguration configuration, ILogger<AuthMiddleware> logger)
    {
        _next = next;
        _logger = logger;

        var tokenFile = configuration["Bridge:AuthTokenFile"] ?? "C:\\scripts\\_machine\\bridge-auth.token";
        if (File.Exists(tokenFile))
        {
            _authToken = File.ReadAllText(tokenFile).Trim();
            _logger.LogInformation("Auth token loaded from {File}", tokenFile);
        }
        else
        {
            _authToken = string.Empty;
            _logger.LogWarning("Auth token file not found at {File} - all auth will fail", tokenFile);
        }
    }

    public async Task InvokeAsync(HttpContext context)
    {
        var path = context.Request.Path.Value ?? string.Empty;
        var method = context.Request.Method;

        // Allow public GET endpoints without auth
        var isPublicPath = PublicPaths.Contains(path);
        var isGetRequest = method.Equals("GET", StringComparison.OrdinalIgnoreCase);

        if (isPublicPath && isGetRequest)
        {
            await _next(context);
            return;
        }

        // All other requests (POST, DELETE, and non-public GETs) require auth
        if (!isGetRequest || !isPublicPath)
        {
            var token = context.Request.Headers["X-Auth-Token"].FirstOrDefault();

            if (string.IsNullOrEmpty(_authToken))
            {
                context.Response.StatusCode = StatusCodes.Status503ServiceUnavailable;
                await context.Response.WriteAsJsonAsync(new { error = "Auth token not configured on server" });
                return;
            }

            if (string.IsNullOrEmpty(token) || !token.Equals(_authToken, StringComparison.Ordinal))
            {
                _logger.LogWarning("Unauthorized request from {IP} to {Method} {Path}",
                    context.Connection.RemoteIpAddress, method, path);
                context.Response.StatusCode = StatusCodes.Status401Unauthorized;
                await context.Response.WriteAsJsonAsync(new { error = "Unauthorized - invalid or missing X-Auth-Token" });
                return;
            }
        }

        await _next(context);
    }
}

public static class AuthMiddlewareExtensions
{
    public static IApplicationBuilder UseAuthMiddleware(this IApplicationBuilder builder)
    {
        return builder.UseMiddleware<AuthMiddleware>();
    }
}
