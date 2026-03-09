using AgentBridge.Middleware;
using AgentBridge.Services;

var builder = WebApplication.CreateBuilder(args);

// Load bridge config
var bridgeConfig = builder.Configuration.GetSection("Bridge");
var machineName = bridgeConfig["MachineName"] ?? Environment.MachineName;

// Kestrel port config - only used when running directly (not under IIS).
// Under IIS, the binding is controlled by the IIS site configuration.
if (!builder.Environment.IsEnvironment("IIS"))
{
    var port = bridgeConfig.GetValue<int>("Port", 9998);
    builder.WebHost.UseUrls($"http://0.0.0.0:{port}");
}

// Register services
builder.Services.AddControllers();
builder.Services.AddSingleton<IMessageStore, MessageStore>();

var app = builder.Build();

// Add X-Machine response header on every response
app.Use(async (context, next) =>
{
    context.Response.OnStarting(() =>
    {
        context.Response.Headers["X-Machine"] = machineName;
        context.Response.Headers["X-Bridge-Version"] = "2.0.0";
        return Task.CompletedTask;
    });
    await next();
});

// Auth middleware (before routing)
app.UseAuthMiddleware();

app.MapControllers();

// Startup log
var logger = app.Services.GetRequiredService<ILogger<Program>>();
var authTokenFile = bridgeConfig["AuthTokenFile"] ?? @"C:\scripts\_machine\bridge-auth.token";
logger.LogInformation("AgentBridge v2.0 starting");
logger.LogInformation("  Machine : {Machine}", machineName);
logger.LogInformation("  Auth    : {File} [{Status}]", authTokenFile, File.Exists(authTokenFile) ? "OK" : "MISSING");
logger.LogInformation("  Host    : {Host}", app.Environment.EnvironmentName);

app.Run();
