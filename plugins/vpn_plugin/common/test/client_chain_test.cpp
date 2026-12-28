#include "client_chain.h"

#include <gtest/gtest.h>

#include <map>

namespace vpn_plugin {
namespace {

using State = ClientChain::State;

constexpr const char* kFirst = R"(killswitch_enabled = true
vpn_mode = "general"
exclusions = []

[endpoint]
hostname = "one.example"
addresses = ["one.example:443", "192.0.2.1:443", "[2001:db8::1]:443"]

[[endpoint.rotation]]
address = "192.0.2.2:443"
)";
constexpr const char* kLast = "killswitch_enabled = true\n\n[endpoint]\nhostname = \"two.example\"\n";

struct Chain {
    std::vector<std::string> log;
    std::map<int, std::string> configs;
    std::string failing;  // "start 2", "guard starts"

    ClientChain chain{ClientChain::Host{
            [this](int hop, const std::string& config) {
                configs[hop] = config;
                return Do("start " + std::to_string(hop));
            },
            [this](int hop) { Do("stop " + std::to_string(hop)); },
            [this](ClientChain::Guard guard, const std::vector<std::string>&) {
                static constexpr const char* kNames[] = {"starts", "died", "connected", "over"};
                return Do(std::string("guard ") + kNames[static_cast<int>(guard)]);
            },
            [this](int hop, State state) { Do("hop " + std::to_string(hop) + " " + Name(state)); },
            [this](State state) { Do("vpn " + Name(state)); },
    }};

    std::optional<std::string> Do(const std::string& what) {
        log.push_back(what);
        return what == failing ? std::optional<std::string>("failed") : std::nullopt;
    }

    static std::string Name(State state) {
        static constexpr const char* kNames[] = {
                "disconnected", "connecting", "connected", "waiting", "recovering", "no network"};
        return kNames[static_cast<int>(state)];
    }

    std::optional<std::string> Start(const std::vector<std::string>& addresses = {}) {
        return chain.Start(kFirst, kLast, addresses, LoopbackProxy::Create(29999));
    }

    void ConnectBoth() {
        ASSERT_FALSE(Start());
        chain.OnState(1, State::kConnected);
        chain.OnState(2, State::kConnected);
        log.clear();
    }

    std::vector<std::string> Take() { return std::exchange(log, {}); }
};

using Log = std::vector<std::string>;

TEST(ClientChain, LastClientStartsAfterTheFirstIsConnected) {
    Chain c;
    ASSERT_FALSE(c.Start());
    c.chain.OnState(1, State::kConnecting);
    EXPECT_EQ(c.Take(), (Log{"start 1", "hop 1 connecting", "vpn connecting"}));
    c.chain.OnState(1, State::kConnected);
    // Not connected yet: the VPN of the user is the last client.
    EXPECT_EQ(c.Take(), (Log{"hop 1 connected", "guard starts", "start 2"}));
    c.chain.OnState(2, State::kConnecting);
    c.chain.OnState(2, State::kConnected);
    EXPECT_EQ(c.Take(),
            (Log{"hop 2 connecting", "vpn connecting", "hop 2 connected", "guard connected", "vpn connected"}));
}

TEST(ClientChain, StopGoesInTheReverseOrder) {
    Chain c;
    c.ConnectBoth();
    c.chain.Stop();
    EXPECT_EQ(c.Take(), (Log{"stop 2", "hop 2 disconnected", "stop 1", "hop 1 disconnected", "guard over",
                                "vpn disconnected"}));
    c.chain.OnState(1, State::kConnected);
    c.chain.OnExit(2);
    c.chain.Stop();
    EXPECT_TRUE(c.log.empty());
}

TEST(ClientChain, StopWhileTheFirstClientConnects) {
    Chain c;
    ASSERT_FALSE(c.Start());
    c.Take();
    c.chain.Stop();
    EXPECT_EQ(c.Take(), (Log{"stop 1", "hop 1 disconnected", "guard over", "vpn disconnected"}));
}

TEST(ClientChain, DeathOfTheFirstClientLeavesTheTunUp) {
    Chain c;
    c.ConnectBoth();
    c.chain.OnFirstHopAddress("192.0.2.1:443");
    for (int i = 0; i < ClientChain::kMaxRestarts; ++i) {
        c.chain.OnExit(1);
        EXPECT_EQ(c.Take(), (Log{"hop 1 recovering", "start 1"}));
        EXPECT_NE(c.configs[1].find("[endpoint]\nlast_known_address = \"192.0.2.1:443\"\n"), std::string::npos);
        c.chain.OnState(1, State::kConnected);
        EXPECT_EQ(c.Take(), (Log{"hop 1 connected"}));
    }
    c.chain.OnExit(1);
    EXPECT_EQ(c.Take(), (Log{"hop 1 disconnected"}));
    EXPECT_TRUE(c.chain.active());
}

TEST(ClientChain, FirstClientThatGaveUpLeavesTheTunUp) {
    Chain c;
    c.ConnectBoth();
    c.chain.OnState(1, State::kWaitingRecovery);
    c.chain.OnState(1, State::kDisconnected);
    c.chain.OnExit(1);
    EXPECT_EQ(c.Take(), (Log{"hop 1 waiting", "hop 1 disconnected"}));
}

TEST(ClientChain, DeathOfTheLastClientIsGuardedAndRepaired) {
    Chain c;
    c.ConnectBoth();
    c.chain.OnExit(2);
    EXPECT_EQ(c.Take(), (Log{"guard died", "hop 2 recovering", "vpn recovering", "start 2"}));
    c.chain.OnState(2, State::kConnected);
    EXPECT_EQ(c.Take(), (Log{"hop 2 connected", "guard connected", "vpn connected"}));
}

TEST(ClientChain, ProcessThatNeverConnectedIsNotStartedAgain) {
    Chain c;
    ASSERT_FALSE(c.Start());
    c.Take();
    c.chain.OnExit(1);
    EXPECT_EQ(c.Take(), (Log{"hop 1 disconnected", "stop 1", "guard over", "vpn disconnected"}));

    Chain d;
    ASSERT_FALSE(d.Start());
    d.chain.OnState(1, State::kConnected);
    d.Take();
    d.chain.OnExit(2);
    EXPECT_EQ(d.Take(), (Log{"guard died", "stop 2", "hop 2 disconnected", "stop 1", "hop 1 disconnected",
                                "guard over", "vpn disconnected"}));
}

TEST(ClientChain, EndOfTheLastClientEndsTheChain) {
    Chain c;
    c.ConnectBoth();
    c.chain.OnState(2, State::kDisconnected);
    EXPECT_EQ(c.Take(), (Log{"hop 2 disconnected", "stop 2", "stop 1", "hop 1 disconnected", "guard over",
                                "vpn disconnected"}));
}

TEST(ClientChain, FailedStartIsNeverShownAsStarted) {
    Chain c;
    c.failing = "start 1";
    EXPECT_TRUE(c.Start());
    EXPECT_FALSE(c.chain.active());
    EXPECT_EQ(c.Take(), (Log{"start 1"}));

    for (const char* failing : {"start 2", "guard starts"}) {
        Chain d;
        d.failing = failing;
        ASSERT_FALSE(d.Start());
        d.chain.OnState(1, State::kConnected);
        EXPECT_FALSE(d.chain.active()) << failing;
        EXPECT_EQ(d.log.back(), "vpn disconnected") << failing;
        EXPECT_NE(std::find(d.log.begin(), d.log.end(), "stop 1"), d.log.end()) << failing;
    }
}

TEST(ClientChain, LastClientKnowsEveryAddressOfTheFirst) {
    Chain c;
    ASSERT_FALSE(c.Start({"192.0.2.3", "192.0.2.1:443", "name.example:443"}));
    c.chain.OnFirstHopAddress("192.0.2.4:443");
    c.chain.OnState(1, State::kConnected);
    EXPECT_NE(c.configs[2].find("first_hop_addresses = [\"192.0.2.1\", \"2001:db8::1\", \"192.0.2.2\", "
                                "\"192.0.2.3\", \"192.0.2.4\"]\n"),
            std::string::npos) << c.configs[2];
}

TEST(ClientChain, ProxyIsNewAtEveryStart) {
    Chain a;
    Chain b;
    ASSERT_FALSE(a.Start());
    ASSERT_FALSE(b.Start());
    EXPECT_NE(a.configs[1], b.configs[1]);
    a.chain.OnState(1, State::kConnected);
    const auto section = [](const std::string& config, const std::string& name) {
        const size_t from = config.find("[" + name + "]\n") + name.size() + 3;
        return config.substr(from, config.find("\"\n", config.find("password", from)) - from);
    };
    EXPECT_EQ(section(a.configs[1], "listener.socks"), section(a.configs[2], "outbound_socks5"));
}

TEST(ChainConfig, FirstHopThatCouldConnectDirectlyIsRefused) {
    using chain_config::IsSafeFirstHop;
    EXPECT_TRUE(IsSafeFirstHop(kFirst));
    EXPECT_TRUE(IsSafeFirstHop("killswitch_enabled = true\n[endpoint]\n"));
    EXPECT_FALSE(IsSafeFirstHop("[endpoint]\nkillswitch_enabled = true\n"));
    EXPECT_FALSE(IsSafeFirstHop("killswitch_enabled = false\n"));
    EXPECT_FALSE(IsSafeFirstHop("killswitch_enabled = true\nvpn_mode = \"selective\"\n"));
    EXPECT_FALSE(IsSafeFirstHop("killswitch_enabled = true\nexclusions = [\"two.example\"]\n"));
    EXPECT_FALSE(IsSafeFirstHop("killswitch_enabled = true\nexclusions = [\n  \"two.example\"]\n"));
    EXPECT_FALSE(IsSafeFirstHop("killswitch_enabled = true\n[listener.tun]\n"));
    EXPECT_FALSE(IsSafeFirstHop("killswitch_enabled = true\n[outbound_socks5]\n"));
}

TEST(ChainConfig, AddressesOfAHome) {
    EXPECT_EQ(chain_config::AddressesOf("[endpoint.p2p]\nrendezvous = [\n \"192.0.2.9:3000\",\n \"a.example:1\"\n]\n"
                                        "known_addresses = [\"[2001:db8::2]:5\"]\nkey = \"1.2.3.4\"\n"),
            (std::vector<std::string>{"192.0.2.9", "2001:db8::2"}));
}

TEST(ChainConfig, LastAddressOfTheUserIsKept) {
    const std::string own = "[endpoint]\nlast_known_address = \"192.0.2.7:443\"\n";
    EXPECT_EQ(chain_config::WithLastAddress(own, "192.0.2.8:443"), own);
    EXPECT_EQ(chain_config::WithLastAddress("[endpoint]\n", ""), "[endpoint]\n");
}

}  // namespace
}  // namespace vpn_plugin
