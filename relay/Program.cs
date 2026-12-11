using Excellium.Relay;

var builder = WebApplication.CreateBuilder(args);
builder.Services.Configure<RelayOptions>(builder.Configuration.GetSection("Relay"));
builder.Services.AddSingleton<RoomRegistry>();
builder.Services.AddSingleton<RoomConnections>();

var app = builder.Build();

// The pings find the connections that died without closing (a laptop put to
// sleep, a lost network): their peers leave, and a host is replaced.
app.UseWebSockets(new WebSocketOptions
{
    KeepAliveInterval = TimeSpan.FromSeconds(15),
    KeepAliveTimeout = TimeSpan.FromSeconds(30),
});

app.MapGet("/", (RoomRegistry rooms) => Results.Ok(new { service = "excellium-relay", rooms = rooms.Count }));

app.Map("/rooms/{roomId}", (HttpContext context, string roomId, RoomConnections connections) =>
    connections.ServeAsync(context, roomId));

app.Run();
