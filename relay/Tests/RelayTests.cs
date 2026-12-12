using System.Net;
using System.Net.Http.Json;
using System.Text.Json;
using Microsoft.AspNetCore.Mvc.Testing;
using Microsoft.AspNetCore.TestHost;
using Microsoft.Extensions.DependencyInjection;

namespace Excellium.Relay.Tests;

/// The relay served in memory, a new one for each test.
public sealed class RelayTests : IDisposable
{
    private const string room = "salle-de-test";

    private readonly WebApplicationFactory<Program> relay = new();
    private readonly List<TestPeer> peers = [];

    public void Dispose()
    {
        foreach (var peer in peers) peer.Dispose();
        relay.Dispose();
    }

    /// The host, once in the room it opened.
    private async Task<TestPeer> HostAsync(WebApplicationFactory<Program>? server = null) =>
        Kept(await TestPeer.ArriveAsync(server ?? relay, room, asHost: true));

    /// A guest, once in the room: the guests are numbered in the order they come.
    private async Task<TestPeer> GuestAsync(WebApplicationFactory<Program>? server = null) =>
        Kept(await TestPeer.ArriveAsync(server ?? relay, room, asHost: false));

    /// A peer the relay may not let in.
    private async Task<TestPeer> ConnectionAsync(bool asHost) =>
        Kept(await TestPeer.ConnectAsync(relay, room, asHost));

    private TestPeer Kept(TestPeer peer)
    {
        peers.Add(peer);
        return peer;
    }

    private async Task<int> RoomCountAsync()
    {
        var status = await relay.CreateClient().GetFromJsonAsync<JsonElement>("/");
        Assert.Equal("excellium-relay", status.GetProperty("service").GetString());
        return status.GetProperty("rooms").GetInt32();
    }

    /// A peer leaves the room once the relay has read its close frame, a moment after it is sent.
    private async Task WaitForRoomCountAsync(int expected)
    {
        var deadline = DateTime.UtcNow.AddSeconds(5);
        while (await RoomCountAsync() != expected)
        {
            Assert.True(DateTime.UtcNow < deadline, $"{expected} salle(s) attendue(s)");
            await Task.Delay(10);
        }
    }

    private static void AssertWelcome(JsonElement message, string you, string host, params string[] others)
    {
        Assert.Equal("welcome", message.GetProperty("type").GetString());
        Assert.Equal(you, message.GetProperty("you").GetString());
        Assert.Equal(host, message.GetProperty("host").GetString());
        Assert.Equal(others, message.GetProperty("peers").EnumerateArray().Select(peer => peer.GetString()));
    }

    private static void AssertEvent(JsonElement message, string type, string peer)
    {
        Assert.Equal(type, message.GetProperty("type").GetString());
        Assert.Equal(peer, message.GetProperty("peer").GetString());
    }

    /// The host, Bob (p2) and Claire (p3), once each has heard of the arrivals after their own.
    private async Task<(TestPeer Host, TestPeer Bob, TestPeer Claire)> ThreePeersAsync()
    {
        var host = await HostAsync();
        var bob = await GuestAsync();
        var claire = await GuestAsync();
        AssertEvent(await host.ReceiveAsync(), "joined", "p2");
        AssertEvent(await host.ReceiveAsync(), "joined", "p3");
        AssertEvent(await bob.ReceiveAsync(), "joined", "p3");
        return (host, bob, claire);
    }

    [Fact]
    public async Task L_hôte_ouvre_la_salle_et_les_invités_sont_numérotés_dans_leur_ordre_d_arrivée()
    {
        var host = await HostAsync();
        AssertWelcome(host.Welcome, you: "p1", host: "p1");
        Assert.Equal(1, await RoomCountAsync());

        var bob = await GuestAsync();
        AssertWelcome(bob.Welcome, you: "p2", host: "p1", "p1");
        AssertEvent(await host.ReceiveAsync(), "joined", "p2");

        var claire = await GuestAsync();
        AssertWelcome(claire.Welcome, you: "p3", host: "p1", "p1", "p2");
        AssertEvent(await host.ReceiveAsync(), "joined", "p3");
        AssertEvent(await bob.ReceiveAsync(), "joined", "p3");
        Assert.Equal(1, await RoomCountAsync());
    }

    [Fact]
    public async Task Un_message_va_à_l_hôte_à_tous_les_autres_ou_à_un_participant_jamais_à_son_auteur()
    {
        var (host, bob, claire) = await ThreePeersAsync();

        await host.SendAsync("all", new { kind = "ordered", sequence = 1 });
        Assert.Equal(1, (await bob.ReceiveDataFromAsync("p1")).GetProperty("sequence").GetInt32());
        Assert.Equal(1, (await claire.ReceiveDataFromAsync("p1")).GetProperty("sequence").GetInt32());

        await bob.SendAsync("host", new { kind = "edits" });
        Assert.Equal("edits", (await host.ReceiveDataFromAsync("p2")).GetProperty("kind").GetString());

        await host.SendAsync("p3", new { kind = "snapshot" });
        Assert.Equal("snapshot", (await claire.ReceiveDataFromAsync("p1")).GetProperty("kind").GetString());

        // To oneself, to the host by the host, or to a peer not in the room: nowhere. Each peer then receives the
        // next message sent to it, and nothing before.
        await host.SendAsync("host", new { kind = "perdu" });
        await claire.SendAsync("p3", new { kind = "perdu" });
        await bob.SendAsync("p9", new { kind = "perdu" });
        await bob.SendAsync("all", new { kind = "suivant" });
        Assert.Equal("suivant", (await host.ReceiveDataFromAsync("p2")).GetProperty("kind").GetString());
        Assert.Equal("suivant", (await claire.ReceiveDataFromAsync("p2")).GetProperty("kind").GetString());
        await host.SendAsync("all", new { kind = "suivant" });
        Assert.Equal("suivant", (await bob.ReceiveDataFromAsync("p1")).GetProperty("kind").GetString());
    }

    [Fact]
    public async Task Les_données_arrivent_telles_qu_elles_ont_été_écrites()
    {
        var host = await HostAsync();
        var bob = await GuestAsync();

        const string data = """{ "nombre" : 1.50, "texte" : "été", "liste" : [ ] }""";
        await host.SendTextAsync($$"""{"to":"all","data":{{data}}}""");

        Assert.Equal($$"""{"type":"message","from":"p1","data":{{data}}}""", await bob.ReceiveTextAsync());
    }

    [Fact]
    public async Task Un_message_en_plusieurs_morceaux_ou_plus_grand_que_le_tampon_arrive_entier()
    {
        var host = await HostAsync();
        var bob = await GuestAsync();
        AssertEvent(await host.ReceiveAsync(), "joined", "p2");

        await bob.SendTextAsync("""{"to":"host","data":{"kind":""", endOfMessage: false);
        await bob.SendTextAsync(""" "edits"}}""");
        Assert.Equal("edits", (await host.ReceiveDataFromAsync("p2")).GetProperty("kind").GetString());

        // A whole workbook travels in one message.
        var workbook = new string('x', 100_000);
        await host.SendAsync("p2", new { kind = "snapshot", workbook });
        Assert.Equal(workbook, (await bob.ReceiveDataFromAsync("p1")).GetProperty("workbook").GetString());
    }

    [Fact]
    public async Task Un_message_sans_destinataire_ou_sans_données_est_ignoré_sans_couper_la_connexion()
    {
        var host = await HostAsync();
        var bob = await GuestAsync();
        AssertEvent(await host.ReceiveAsync(), "joined", "p2");

        await bob.SendTextAsync("pas du JSON");
        await bob.SendTextAsync("""{"data":{"kind":"edits"}}""");
        await bob.SendTextAsync("""{"to":1,"data":{"kind":"edits"}}""");
        await bob.SendTextAsync("""{"to":"host"}""");
        await bob.SendTextAsync("""["host",{"kind":"edits"}]""");
        await bob.SendAsync("host", new { kind = "valable" });

        Assert.Equal("valable", (await host.ReceiveDataFromAsync("p2")).GetProperty("kind").GetString());
    }

    [Fact]
    public async Task Quand_l_hôte_part_le_premier_arrivé_des_autres_le_remplace()
    {
        var (host, bob, claire) = await ThreePeersAsync();

        await host.CloseAsync();

        AssertEvent(await bob.ReceiveAsync(), "left", "p1");
        AssertEvent(await bob.ReceiveAsync(), "host", "p2");
        AssertEvent(await claire.ReceiveAsync(), "left", "p1");
        AssertEvent(await claire.ReceiveAsync(), "host", "p2");

        await claire.SendAsync("host", new { kind = "edits" });
        Assert.Equal("edits", (await bob.ReceiveDataFromAsync("p3")).GetProperty("kind").GetString());

        var denis = await GuestAsync();
        AssertWelcome(denis.Welcome, you: "p4", host: "p2", "p2", "p3");
    }

    [Fact]
    public async Task Un_invité_qui_part_est_annoncé_aux_autres_sans_changer_d_hôte()
    {
        var (host, bob, claire) = await ThreePeersAsync();

        await bob.CloseAsync();

        AssertEvent(await host.ReceiveAsync(), "left", "p2");
        AssertEvent(await claire.ReceiveAsync(), "left", "p2");
        await claire.SendAsync("host", new { kind = "edits" });
        Assert.Equal("edits", (await host.ReceiveDataFromAsync("p3")).GetProperty("kind").GetString());
    }

    [Fact]
    public async Task La_salle_disparaît_avec_son_dernier_participant_et_peut_être_ouverte_de_nouveau()
    {
        var host = await HostAsync();
        await host.CloseAsync();
        await WaitForRoomCountAsync(0);

        var late = await ConnectionAsync(asHost: false);
        Assert.Equal(4404, await late.ReceiveCloseAsync());

        var newHost = await HostAsync();
        AssertWelcome(newHost.Welcome, you: "p1", host: "p1");
    }

    [Fact]
    public async Task Rejoindre_une_salle_qui_n_existe_pas_ferme_la_connexion_avec_le_code_4404()
    {
        var guest = await ConnectionAsync(asHost: false);

        Assert.Equal(4404, await guest.ReceiveCloseAsync());
        Assert.Equal(0, await RoomCountAsync());
    }

    [Fact]
    public async Task Un_second_hôte_pour_la_même_salle_est_fermé_avec_le_code_4409()
    {
        await HostAsync();

        var secondHost = await ConnectionAsync(asHost: true);

        Assert.Equal(4409, await secondHost.ReceiveCloseAsync());
        // The room and its host are untouched.
        var bob = await GuestAsync();
        AssertWelcome(bob.Welcome, you: "p2", host: "p1", "p1");
    }

    [Fact]
    public async Task Un_message_trop_grand_ferme_la_connexion_de_son_auteur_avec_le_code_1009()
    {
        using var smallRelay = relay.WithWebHostBuilder(builder => builder.ConfigureTestServices(services =>
            services.Configure<RelayOptions>(options => options.MaximumMessageBytes = 1024)));
        var host = await HostAsync(smallRelay);
        var bob = await GuestAsync(smallRelay);
        AssertEvent(await host.ReceiveAsync(), "joined", "p2");

        await bob.SendAsync("host", new { kind = "edits", operations = new string('x', 2000) });

        Assert.Equal(1009, await bob.ReceiveCloseAsync());
        AssertEvent(await host.ReceiveAsync(), "left", "p2");
    }

    [Theory]
    [InlineData("abc")]
    [InlineData("salle.de.test")]
    [InlineData("salle%20de%20test")]
    public async Task Un_nom_de_salle_invalide_est_refusé_avec_le_statut_400(string roomId)
    {
        var refusal = await Assert.ThrowsAnyAsync<Exception>(() => TestPeer.ConnectAsync(relay, roomId, asHost: true));

        Assert.Contains("400", refusal.Message);
        Assert.Equal(0, await RoomCountAsync());
    }

    [Fact]
    public async Task Une_requête_qui_n_est_pas_une_WebSocket_reçoit_le_statut_426()
    {
        var response = await relay.CreateClient().GetAsync($"/rooms/{room}?role=host");

        Assert.Equal(HttpStatusCode.UpgradeRequired, response.StatusCode);
        Assert.Equal(0, await RoomCountAsync());
    }
}
