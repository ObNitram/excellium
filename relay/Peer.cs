using System.Net.WebSockets;
using System.Threading.Channels;

namespace Excellium.Relay;

/// One connection to a room. What is sent to it waits in its outbox, so that the room hands out a message to every peer without waiting for the slowest, and a socket never has two sends at once.
public sealed class Peer(WebSocket socket)
{
    private readonly Channel<ReadOnlyMemory<byte>> outbox = Channel.CreateUnbounded<ReadOnlyMemory<byte>>(
        new UnboundedChannelOptions { SingleReader = true });

    public WebSocket Socket { get; } = socket;

    /// Given by the room when the peer joins it: "p1" for the first one, "p2" for the next…
    public string Id { get; set; } = "";

    public void Enqueue(ReadOnlyMemory<byte> message) => outbox.Writer.TryWrite(message);

    public void StopSending() => outbox.Writer.TryComplete();

    public async Task SendQueuedMessagesAsync(CancellationToken cancellation)
    {
        try
        {
            await foreach (var message in outbox.Reader.ReadAllAsync(cancellation))
            {
                if (Socket.State != WebSocketState.Open) return;
                await Socket.SendAsync(message, WebSocketMessageType.Text, endOfMessage: true, cancellation);
            }
        }
        catch (Exception exception) when (exception is WebSocketException or OperationCanceledException)
        {
            // The peer is gone: its receiving loop ends too, and makes it leave the room.
        }
    }
}
