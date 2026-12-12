using System.Net.WebSockets;
using System.Text;
using System.Text.Json;
using Microsoft.AspNetCore.Mvc.Testing;

namespace Excellium.Relay.Tests;

/// One connection to the relay served in memory, as a device editing a shared workbook has.
internal sealed class TestPeer(WebSocket socket) : IDisposable
{
    /// A message that has not come by then never will.
    private static readonly TimeSpan patience = TimeSpan.FromSeconds(5);

    /// The relay accepts the connection before it puts the peer in the room: until [Welcome], another peer may still
    /// come first.
    public static async Task<TestPeer> ConnectAsync(WebApplicationFactory<Program> relay, string roomId, bool asHost)
    {
        var client = relay.Server.CreateWebSocketClient();
        var address = new Uri($"ws://localhost/rooms/{roomId}{(asHost ? "?role=host" : "")}");
        return new TestPeer(await client.ConnectAsync(address, CancellationToken.None));
    }

    /// Connected, and in the room once [Welcome] has come.
    public static async Task<TestPeer> ArriveAsync(WebApplicationFactory<Program> relay, string roomId, bool asHost)
    {
        var peer = await ConnectAsync(relay, roomId, asHost);
        try
        {
            peer.Welcome = await peer.ReceiveAsync();
        }
        catch
        {
            peer.Dispose();
            throw;
        }
        Assert.Equal("welcome", peer.Welcome.GetProperty("type").GetString());
        return peer;
    }

    /// The first message of the relay to a peer let into the room.
    public JsonElement Welcome { get; private set; }

    public Task SendTextAsync(string text, bool endOfMessage = true) => socket.SendAsync(
        Encoding.UTF8.GetBytes(text),
        WebSocketMessageType.Text,
        endOfMessage,
        CancellationToken.None);

    public Task SendAsync(string recipient, object data) =>
        SendTextAsync(JsonSerializer.Serialize(new { to = recipient, data }));

    /// The next message, as the relay wrote it.
    public async Task<string> ReceiveTextAsync()
    {
        var (type, text) = await ReceiveFrameAsync();
        Assert.True(
            type == WebSocketMessageType.Text,
            $"Message attendu, reçu : {type} {(int?)socket.CloseStatus} {socket.CloseStatusDescription}");
        return text;
    }

    public async Task<JsonElement> ReceiveAsync()
    {
        using var document = JsonDocument.Parse(await ReceiveTextAsync());
        return document.RootElement.Clone();
    }

    /// The data of the next message, which must come from [sender].
    public async Task<JsonElement> ReceiveDataFromAsync(string sender)
    {
        var message = await ReceiveAsync();
        Assert.Equal("message", message.GetProperty("type").GetString());
        Assert.Equal(sender, message.GetProperty("from").GetString());
        return message.GetProperty("data");
    }

    /// The code of the close frame that ends the connection, once answered.
    public async Task<int> ReceiveCloseAsync()
    {
        var (type, text) = await ReceiveFrameAsync();
        Assert.True(type == WebSocketMessageType.Close, $"Fermeture attendue, reçu : {text}");
        await socket.CloseOutputAsync(WebSocketCloseStatus.NormalClosure, null, CancellationToken.None);
        return (int)socket.CloseStatus!.Value;
    }

    public Task CloseAsync() =>
        socket.CloseAsync(WebSocketCloseStatus.NormalClosure, null, CancellationToken.None);

    public void Dispose()
    {
        if (socket.State is WebSocketState.Open or WebSocketState.CloseReceived or WebSocketState.CloseSent)
        {
            socket.Abort();
        }
        socket.Dispose();
    }

    private async Task<(WebSocketMessageType Type, string Text)> ReceiveFrameAsync()
    {
        using var timeout = new CancellationTokenSource(patience);
        var buffer = new byte[4096];
        using var message = new MemoryStream();
        while (true)
        {
            var received = await socket.ReceiveAsync(buffer, timeout.Token);
            message.Write(buffer, 0, received.Count);
            if (received.EndOfMessage) return (received.MessageType, Encoding.UTF8.GetString(message.ToArray()));
        }
    }
}
