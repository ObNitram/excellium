using System.Text.Json;

namespace Excellium.Relay;

public enum PeerRole
{
    Host,
    Guest,
}

/// The peers editing one workbook together. The room never reads what they send each other: it only knows which peer is the host, the one whose copy of the workbook is the reference and that orders the edits.
///
/// Everything a peer receives (messages, arrivals, departures, a new host) is queued under one lock, so that every peer sees the events of the room in the same order: a guest that receives "the host changed" has received everything the former host sent before leaving.
public sealed class Room(string id)
{
    private readonly Lock gate = new();
    private readonly List<Peer> peersInJoinOrder = [];
    private Peer? host;
    private int lastPeerNumber;

    public string Id { get; } = id;

    public bool IsEmpty
    {
        get
        {
            lock (gate) return peersInJoinOrder.Count == 0;
        }
    }

    /// A room is created by its host, so [asHost] is only true for its first peer.
    public void Add(Peer peer, bool asHost)
    {
        lock (gate)
        {
            peer.Id = $"p{++lastPeerNumber}";
            if (asHost) host = peer;
            peer.Enqueue(RelayMessages.Welcome(
                peer.Id,
                host!.Id,
                [.. peersInJoinOrder.Select(other => other.Id)]));
            var joined = RelayMessages.Joined(peer.Id);
            foreach (var other in peersInJoinOrder) other.Enqueue(joined);
            peersInJoinOrder.Add(peer);
        }
    }

    /// When the host leaves, the peer that joined first among those left becomes the host: its copy of the workbook has every edit the former host ordered, since they all went through this room before the departure.
    public void Remove(Peer peer)
    {
        lock (gate)
        {
            if (!peersInJoinOrder.Remove(peer)) return;
            var left = RelayMessages.Left(peer.Id);
            foreach (var other in peersInJoinOrder) other.Enqueue(left);
            if (host != peer) return;
            host = peersInJoinOrder.FirstOrDefault();
            if (host is null) return;
            var hostChanged = RelayMessages.HostChanged(host.Id);
            foreach (var other in peersInJoinOrder) other.Enqueue(hostChanged);
        }
    }

    /// [recipient] is "host", "all" (every peer but the sender) or the identifier of one peer. A message to a peer that is not there, or to the host while the sender is the host, goes nowhere.
    public void Relay(Peer sender, string recipient, JsonElement data)
    {
        var message = RelayMessages.FromPeer(sender.Id, data);
        lock (gate)
        {
            if (!peersInJoinOrder.Contains(sender)) return;
            foreach (var target in RecipientsOf(sender, recipient)) target.Enqueue(message);
        }
    }

    private IEnumerable<Peer> RecipientsOf(Peer sender, string recipient) => recipient switch
    {
        "host" => host is null || host == sender ? [] : [host],
        "all" => peersInJoinOrder.Where(peer => peer != sender),
        _ => peersInJoinOrder.Where(peer => peer.Id == recipient && peer != sender),
    };
}
