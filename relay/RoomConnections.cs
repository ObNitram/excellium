using System.Buffers;
using System.Net.WebSockets;
using System.Text.Json;
using System.Text.RegularExpressions;
using Microsoft.Extensions.Options;

namespace Excellium.Relay;

/// Serves the WebSocket of one peer: `/rooms/{roomId}?role=host` opens a room, `/rooms/{roomId}` joins it as a guest.
///
/// A peer sends `{"to": "host" | "all" | "<peer>", "data": …}`. The relay reads `to` and nothing else: the data, edits of the workbook or positions of the cursors, goes to its recipients as it came.
public sealed partial class RoomConnections(
    RoomRegistry rooms,
    IOptions<RelayOptions> options,
    ILogger<RoomConnections> logger)
{
    private const int receiveChunkBytes = 16 * 1024;

    /// Past this size, the buffer of a connection is dropped after its message rather than kept for the next one.
    private const int retainedBufferBytes = 1024 * 1024;

    [GeneratedRegex("^[A-Za-z0-9_-]{4,64}$")]
    private static partial Regex RoomIdPattern();

    public async Task ServeAsync(HttpContext context, string roomId)
    {
        if (!context.WebSockets.IsWebSocketRequest)
        {
            context.Response.StatusCode = StatusCodes.Status426UpgradeRequired;
            return;
        }
        if (!RoomIdPattern().IsMatch(roomId))
        {
            context.Response.StatusCode = StatusCodes.Status400BadRequest;
            return;
        }
        var role = context.Request.Query["role"] == "host" ? PeerRole.Host : PeerRole.Guest;
        var cancellation = context.RequestAborted;

        using var socket = await context.WebSockets.AcceptWebSocketAsync();
        var peer = new Peer(socket);
        var outcome = rooms.Join(roomId, peer, role);
        if (outcome.Refusal is { } refusal)
        {
            // Accepted then closed, rather than refused: a browser only tells the page the code of a close frame.
            await CloseQuietlyAsync(socket, (WebSocketCloseStatus)refusal.CloseStatus, refusal.Description, cancellation);
            return;
        }
        var room = outcome.Room!;
        logger.LogInformation("Peer {PeerId} joined room {RoomId} as {Role}", peer.Id, room.Id, role);

        var sending = peer.SendQueuedMessagesAsync(cancellation);
        var closeStatus = WebSocketCloseStatus.NormalClosure;
        try
        {
            closeStatus = await RelayIncomingMessagesAsync(peer, room, cancellation);
        }
        catch (Exception exception) when (exception is WebSocketException or OperationCanceledException)
        {
            // Gone without a close frame.
        }
        finally
        {
            rooms.Leave(room, peer);
            peer.StopSending();
            await sending;
            await CloseQuietlyAsync(socket, closeStatus, null, CancellationToken.None);
            logger.LogInformation("Peer {PeerId} left room {RoomId}", peer.Id, room.Id);
        }
    }

    /// Returns the status to close the connection with.
    private async Task<WebSocketCloseStatus> RelayIncomingMessagesAsync(
        Peer peer,
        Room room,
        CancellationToken cancellation)
    {
        var maximumMessageBytes = options.Value.MaximumMessageBytes;
        var chunk = new byte[receiveChunkBytes];
        var message = new ArrayBufferWriter<byte>(receiveChunkBytes);
        while (true)
        {
            var received = await peer.Socket.ReceiveAsync(chunk.AsMemory(), cancellation);
            if (received.MessageType == WebSocketMessageType.Close) return WebSocketCloseStatus.NormalClosure;
            if (message.WrittenCount + received.Count > maximumMessageBytes)
            {
                logger.LogWarning("Peer {PeerId} of room {RoomId} sent a message over {Bytes} bytes", peer.Id, room.Id, maximumMessageBytes);
                return WebSocketCloseStatus.MessageTooBig;
            }
            message.Write(chunk.AsSpan(0, received.Count));
            if (!received.EndOfMessage) continue;

            RelayOne(peer, room, message.WrittenMemory);
            if (message.Capacity > retainedBufferBytes)
            {
                message = new ArrayBufferWriter<byte>(receiveChunkBytes);
            }
            else
            {
                message.ResetWrittenCount();
            }
        }
    }

    private void RelayOne(Peer peer, Room room, ReadOnlyMemory<byte> message)
    {
        try
        {
            using var document = JsonDocument.Parse(message);
            var envelope = document.RootElement;
            if (envelope.ValueKind == JsonValueKind.Object
                && envelope.TryGetProperty("to", out var recipient)
                && recipient.ValueKind == JsonValueKind.String
                && envelope.TryGetProperty("data", out var data))
            {
                room.Relay(peer, recipient.GetString()!, data);
                return;
            }
        }
        catch (JsonException)
        {
        }
        logger.LogDebug("Peer {PeerId} of room {RoomId} sent a message without recipient or data", peer.Id, room.Id);
    }

    private static async Task CloseQuietlyAsync(
        WebSocket socket,
        WebSocketCloseStatus status,
        string? description,
        CancellationToken cancellation)
    {
        if (socket.State is not (WebSocketState.Open or WebSocketState.CloseReceived)) return;
        try
        {
            await socket.CloseAsync(status, description, cancellation);
        }
        catch (Exception exception) when (exception is WebSocketException or OperationCanceledException)
        {
        }
    }
}
