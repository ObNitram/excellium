using System.Buffers;
using System.Runtime.InteropServices;
using System.Text.Json;

namespace Excellium.Relay;

/// The JSON the relay sends to the peers. Everything but "message" comes from the relay itself; "message" carries, untouched, the data a peer sent.
public static class RelayMessages
{
    public static byte[] Welcome(string you, string host, IReadOnlyList<string> peers) => Write(writer =>
    {
        writer.WriteString("type", "welcome");
        writer.WriteString("you", you);
        writer.WriteString("host", host);
        writer.WriteStartArray("peers");
        foreach (var peer in peers) writer.WriteStringValue(peer);
        writer.WriteEndArray();
    });

    public static byte[] Joined(string peer) => Write(writer =>
    {
        writer.WriteString("type", "joined");
        writer.WriteString("peer", peer);
    });

    public static byte[] Left(string peer) => Write(writer =>
    {
        writer.WriteString("type", "left");
        writer.WriteString("peer", peer);
    });

    public static byte[] HostChanged(string host) => Write(writer =>
    {
        writer.WriteString("type", "host");
        writer.WriteString("peer", host);
    });

    /// The data is copied byte for byte, not parsed and written again: a whole workbook can be in it.
    public static byte[] FromPeer(string sender, JsonElement data) => Write(writer =>
    {
        writer.WriteString("type", "message");
        writer.WriteString("from", sender);
        writer.WritePropertyName("data");
        writer.WriteRawValue(JsonMarshal.GetRawUtf8Value(data), skipInputValidation: true);
    });

    private static byte[] Write(Action<Utf8JsonWriter> writeProperties)
    {
        var buffer = new ArrayBufferWriter<byte>();
        using (var writer = new Utf8JsonWriter(buffer))
        {
            writer.WriteStartObject();
            writeProperties(writer);
            writer.WriteEndObject();
        }
        return buffer.WrittenSpan.ToArray();
    }
}
