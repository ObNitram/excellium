namespace Excellium.Relay;

/// Why a connection was not let into a room. The codes are those of the WebSocket close frame, in the range left to applications.
public sealed record JoinRefusal(int CloseStatus, string Description)
{
    public static readonly JoinRefusal RoomNotFound = new(4404, "room not found");

    public static readonly JoinRefusal RoomAlreadyHosted = new(4409, "room already has a host");
}

public sealed record JoinOutcome(Room? Room, JoinRefusal? Refusal);

/// The rooms in progress, kept in memory only: a room exists from the moment its host opens it until its last peer leaves.
public sealed class RoomRegistry
{
    private readonly Lock gate = new();
    private readonly Dictionary<string, Room> roomsById = new(StringComparer.Ordinal);

    public int Count
    {
        get
        {
            lock (gate) return roomsById.Count;
        }
    }

    /// A host opens a room that does not exist yet; a guest joins one that does.
    public JoinOutcome Join(string roomId, Peer peer, PeerRole role)
    {
        lock (gate)
        {
            var exists = roomsById.TryGetValue(roomId, out var room);
            switch (role)
            {
                case PeerRole.Host when exists:
                    return new JoinOutcome(null, JoinRefusal.RoomAlreadyHosted);
                case PeerRole.Host:
                    room = new Room(roomId);
                    roomsById[roomId] = room;
                    room.Add(peer, asHost: true);
                    return new JoinOutcome(room, null);
                case PeerRole.Guest when !exists:
                    return new JoinOutcome(null, JoinRefusal.RoomNotFound);
                default:
                    room!.Add(peer, asHost: false);
                    return new JoinOutcome(room, null);
            }
        }
    }

    public void Leave(Room room, Peer peer)
    {
        lock (gate)
        {
            room.Remove(peer);
            if (room.IsEmpty) roomsById.Remove(room.Id);
        }
    }
}
