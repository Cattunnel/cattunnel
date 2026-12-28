#include "config_guard.h"

#include <gtest/gtest.h>

namespace cattunnel_helper {
namespace {

// Shape of what lib/domain/configuration_codec.dart writes.
constexpr const char* kGood = R"(loglevel = "error"
vpn_mode = "general"
killswitch_enabled = false
post_quantum_group_enabled = true
exclusions = ["ya.ru", "*.ru", "10.0.0.0/8"]

[endpoint]
hostname = "www.example.org"
addresses = ["1.2.3.4:8443"]
has_ipv6 = false
username = "u"
password = "p"
client_random = "abcd"
custom_sni = ""
skip_verification = false
certificate = """
-----BEGIN CERTIFICATE-----
MIIB
-----END CERTIFICATE-----
"""
upstream_protocol = "http2"
upstream_fallback_protocol = ""
anti_dpi = true
anti_dpi_mode = 3
dns_upstreams = []
name = "Germany"

[listener]

[listener.tun]
included_routes = ["0.0.0.0/0"]
excluded_routes = ["10.0.0.0/8"]
mtu_size = 1280
)";

TEST(CheckConfig, AcceptsWhatTheAppWrites) { EXPECT_EQ(CheckConfig(kGood), std::nullopt); }

// Where the server given by name was last reached, written from the second connection on.
TEST(CheckConfig, AcceptsTheLastKnownAddress) {
    std::string config = kGood;
    config.insert(config.find("has_ipv6"), "last_known_address = \"1.2.3.4:8443\"\n");
    EXPECT_EQ(CheckConfig(config), std::nullopt);
    config.replace(config.find("\"1.2.3.4:8443\"\n"), 14, "5");
    EXPECT_NE(CheckConfig(config), std::nullopt);
}

// The expert settings ("For experts" in the app): the traffic shaper, the
// keepalive and the XHTTP transport.
constexpr const char* kExpert = R"(
h2_padding_frames = 8
h2_padding_frames_min = 2
h2_padding_per_stream = true
h2_padding_min_bytes = 1
h2_padding_max_bytes = 64
h2_padding_stream_bytes = 2048
h2_padding_session_bytes = 4096
keepalive_interval_secs = 30
keepalive_signal = "check"
session_lifetime_secs = 3600
xhttp_enable = true
xhttp_path = "/api/v2/"
)";

/** [kGood] with [extra] added to its [endpoint] section. */
std::string WithEndpointExtra(const std::string& extra) {
    std::string config = kGood;
    config.insert(config.find("\n[listener]"), "\n" + extra);

    return config;
}

TEST(CheckConfig, AcceptsTheExpertSettings) { EXPECT_EQ(CheckConfig(WithEndpointExtra(kExpert)), std::nullopt); }

TEST(CheckConfig, RefusesExpertNumbersOutOfRange) {
    EXPECT_NE(CheckConfig(WithEndpointExtra("h2_padding_frames = 65\n")), std::nullopt);
    EXPECT_NE(CheckConfig(WithEndpointExtra("h2_padding_frames_min = 65\n")), std::nullopt);
    EXPECT_NE(CheckConfig(WithEndpointExtra("h2_padding_min_bytes = 257\n")), std::nullopt);
    EXPECT_NE(CheckConfig(WithEndpointExtra("h2_padding_max_bytes = 257\n")), std::nullopt);
    EXPECT_NE(CheckConfig(WithEndpointExtra("h2_padding_stream_bytes = 1048577\n")), std::nullopt);
    EXPECT_NE(CheckConfig(WithEndpointExtra("h2_padding_session_bytes = 1048577\n")), std::nullopt);
    EXPECT_NE(CheckConfig(WithEndpointExtra("keepalive_interval_secs = 3601\n")), std::nullopt);
    EXPECT_NE(CheckConfig(WithEndpointExtra("session_lifetime_secs = 86401\n")), std::nullopt);
    // Negative numbers are out of range too.
    EXPECT_NE(CheckConfig(WithEndpointExtra("h2_padding_min_bytes = -1\n")), std::nullopt);
}

TEST(CheckConfig, RefusesAnUnknownKeepaliveSignal) {
    EXPECT_NE(CheckConfig(WithEndpointExtra("keepalive_signal = \"pong\"\n")), std::nullopt);
    EXPECT_EQ(CheckConfig(WithEndpointExtra("keepalive_signal = \"ping\"\n")), std::nullopt);
}

TEST(CheckConfig, RefusesAnXhttpPathThatIsNotAPath) {
    EXPECT_NE(CheckConfig(WithEndpointExtra("xhttp_path = \"api/v2/\"\n")), std::nullopt);
    EXPECT_NE(CheckConfig(WithEndpointExtra("xhttp_path = \"/api\\r\\nX-Injected: 1\"\n")), std::nullopt);
    EXPECT_NE(CheckConfig(WithEndpointExtra("xhttp_path = \"/" + std::string(300, 'a') + "\"\n")), std::nullopt);
}

TEST(CheckConfig, RefusesUnknownKeysAnywhere) {
    EXPECT_NE(CheckConfig(std::string(kGood) + "logfile = \"/etc/shadow\"\n"), std::nullopt);  // in [listener.tun]
    EXPECT_NE(CheckConfig(std::string("certificate_path = \"/root/x\"\n") + kGood), std::nullopt);
    std::string endpoint_path = kGood;
    endpoint_path.insert(endpoint_path.find("name = "), "ca_file = \"/etc/shadow\"\n");
    EXPECT_NE(CheckConfig(endpoint_path), std::nullopt);
}

TEST(CheckConfig, SocksOnlyOnLoopback) {
    EXPECT_EQ(CheckConfig(std::string(kGood) + "\n[listener.socks]\naddress = \"127.0.0.1:1080\"\n"), std::nullopt);
    EXPECT_NE(CheckConfig(std::string(kGood) + "\n[listener.socks]\naddress = \"0.0.0.0:1080\"\n"), std::nullopt);
}

TEST(CheckConfig, RefusesOtherShapesAndTypes) {
    // Arrays of tables, arrays where a string belongs, a table where a list belongs: all refused.
    EXPECT_NE(CheckConfig(std::string(kGood) + "\n[[listener.socks]]\naddress = \"0.0.0.0:1080\"\n"), std::nullopt);
    EXPECT_NE(CheckConfig(std::string(kGood) + "\n[listener.socks]\naddress = [\"0.0.0.0:1080\"]\n"), std::nullopt);
    EXPECT_NE(CheckConfig(std::string(kGood) + "\n[listener.socks]\nusername = \"u\"\n"), std::nullopt);  // no address
    std::string wrong = kGood;
    wrong.replace(wrong.find("anti_dpi = true"), 15, "anti_dpi = \"yes\"");
    EXPECT_NE(CheckConfig(wrong), std::nullopt);
    std::string nested = kGood;
    nested.replace(nested.find("dns_upstreams = []"), 18, "dns_upstreams = [[\"a\"]]");
    EXPECT_NE(CheckConfig(nested), std::nullopt);
    // Escaped strings (what the app writes for a password with quotes) are fine.
    std::string escaped = kGood;
    escaped.replace(escaped.find("password = \"p\""), 14, "password = \"p\\\"w\\nx\"");
    EXPECT_EQ(CheckConfig(escaped), std::nullopt);
}

TEST(CheckConfig, RefusesGarbageAndHugeInput) {
    EXPECT_NE(CheckConfig("not = [toml"), std::nullopt);
    EXPECT_NE(CheckConfig("loglevel = \"error\"\n"), std::nullopt);  // no [endpoint]
    EXPECT_NE(CheckConfig(std::string(kMaxConfigBytes + 1, ' ')), std::nullopt);
}

TEST(CheckConfig, AcceptsNineLivesKeyPadSniPoolRotationAndCatTail) {
    const std::string nl = WithEndpointExtra(R"(
transport_mode = "xhttp"
xhttp_enable = true
xhttp_path = "/api/v2/"
xhttp_server_key = "AQIDBAUGBwgJCgsMDQ4PEBESExQVFhcYGRobHB0eHyA="
xhttp_body_encryption = true
xhttp_supported_versions = [1]
xhttp_pad_frames = 4
xhttp_pad_min_bytes = 16
xhttp_pad_max_bytes = 128
xhttp_pad_budget = 4096
sni_pool = ["a.example.org", "b.example.org"]
)");
    EXPECT_EQ(CheckConfig("app_proxy_enabled = true\n" + nl), std::nullopt);

    const std::string rot = WithEndpointExtra(R"(
rotation_min_secs = 300
rotation_max_secs = 900
[[endpoint.rotation]]
address = "198.51.100.1:443"
sni_pool = ["r1.example.org"]
[[endpoint.rotation]]
address = "198.51.100.2:443"
)");
    EXPECT_EQ(CheckConfig(rot), std::nullopt);

    const std::string ct = WithEndpointExtra(R"(
[endpoint.cattail]
enabled = true
ports = "20000-20099"
key = "AQIDBAUGBwgJCgsMDQ4PEBESExQVFhcYGRobHB0eHyA="
pattern = "stop=1\n0=500\n"
max_burst_bytes = 4096
)");
    EXPECT_EQ(CheckConfig(ct), std::nullopt);

    // Relational / bounds checks
    EXPECT_NE(CheckConfig(WithEndpointExtra("xhttp_pad_min_bytes = 200\nxhttp_pad_max_bytes = 100\n")), std::nullopt);
    EXPECT_NE(CheckConfig(WithEndpointExtra("[endpoint.cattail]\nenabled = true\nmax_burst_bytes = 256\n")), std::nullopt);
    EXPECT_NE(CheckConfig(WithEndpointExtra("[[endpoint.rotation]]\naddress = \"1.2.3.4:443\"\nunknown_key = 1\n")), std::nullopt);
}

TEST(CheckConfig, AcceptsBothClientsOfAChain) {
    const std::string first = WithEndpointExtra("") + R"(
[listener.socks]
address = "127.0.0.1:29999"
username = "u"
password = "p"
)";
    EXPECT_EQ(CheckConfig(first), std::nullopt);

    const auto last = [](const std::string& address) {
        return WithEndpointExtra("") + "\n[outbound_socks5]\naddress = \"" + address +
               "\"\nusername = \"u\"\npassword = \"p\"\nfirst_hop_addresses = [\"192.0.2.1\"]\n";
    };
    EXPECT_EQ(CheckConfig(last("127.0.0.1:29999")), std::nullopt);
    // Root must not be sent to a proxy of the network.
    EXPECT_NE(CheckConfig(last("192.0.2.5:1080")), std::nullopt);
    EXPECT_NE(CheckConfig(last("127.0.0.1:29999") + "log_file = \"/etc/passwd\"\n"), std::nullopt);
}

TEST(CheckConfig, AcceptsAHome) {
    const auto home = [](const std::string& extra) {
        return WithEndpointExtra("[endpoint.p2p]\nenabled = true\nmask = true\nkey = \"AQID\"\n" + extra);
    };
    EXPECT_EQ(CheckConfig(home("rendezvous = \"192.0.2.9:3000\"\n")), std::nullopt);
    EXPECT_EQ(CheckConfig(home("rendezvous = [\"192.0.2.9:3000\"]\nknown_addresses = [\"192.0.2.7:1\"]\n")),
              std::nullopt);
    EXPECT_NE(CheckConfig(home("rendezvous = 1\n")), std::nullopt);
    EXPECT_NE(CheckConfig(home("rendezvous = [\"a\", \"b\", \"c\", \"d\", \"e\"]\n")), std::nullopt);
    EXPECT_NE(CheckConfig(home("key_file = \"/etc/shadow\"\n")), std::nullopt);
}

}  // namespace
}  // namespace cattunnel_helper
