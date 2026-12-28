#include "cli_output.h"

#include <gtest/gtest.h>

namespace vpn_plugin::cli_output {
namespace {

constexpr const char* kNow = "2026-09-25T00:00:00.000";

// Lines as trusttunnel_client 1.1.7 prints them.
TEST(ParseState, ReadsEveryCliState) {
    EXPECT_EQ(ParseState("25.09.2026 22:45:23.887787 INFO  [22430] VPNCORE raise_state: [0] VPN_SS_CONNECTING"),
            CliState::kConnecting);
    EXPECT_EQ(ParseState("x raise_state: [0] VPN_SS_CONNECTED"), CliState::kConnected);
    EXPECT_EQ(ParseState("x raise_state: [0] VPN_SS_DISCONNECTED"), CliState::kDisconnected);
    EXPECT_EQ(ParseState("x raise_state: [0] VPN_SS_WAITING_RECOVERY"), CliState::kWaitingRecovery);
    EXPECT_EQ(ParseState("x raise_state: [0] VPN_SS_RECOVERING"), CliState::kRecovering);
    EXPECT_EQ(ParseState("x raise_state: [0] VPN_SS_WAITING_FOR_NETWORK\r"), CliState::kWaitingForNetwork);
}

TEST(ParseState, IgnoresOtherLines) {
    EXPECT_FALSE(ParseState("25.09.2026 22:45:23.887 INFO  [1] VPNCORE vpn_connect: [0] Done"));
    EXPECT_FALSE(ParseState("VPN_SS_CONNECTED without the marker"));
    EXPECT_FALSE(ParseState("x raise_state: [0] VPN_SS_SOMETHING_NEW"));
    EXPECT_FALSE(ParseState(""));
}

TEST(ParseFailure, ReadsTheEngineTag) {
    EXPECT_EQ(ParseFailure("03.10.2026 00:58:53.598868 WARN  [5405] VPNCORE pinger_handler: [0] Failed to ping location "
                           "[failure=hello_no_answer]"),
            "hello_no_answer");
    EXPECT_EQ(ParseFailure("x [failure=connect] y"), "connect");
    EXPECT_EQ(ParseFailure("x [failure=none]"), std::nullopt);
    EXPECT_EQ(ParseFailure("x [failure=hello_reset"), std::nullopt);
    EXPECT_EQ(ParseFailure("raise_state: [0] VPN_SS_CONNECTING"), std::nullopt);
}

TEST(ParseFailure, KnowsTheProxyAndTheHome) {
    for (const char* name : {"proxy_config", "proxy_unreachable", "proxy_auth", "proxy_error",
                 "proxy_server_unreachable", "proxy_server_refused", "proxy_server_timeout", "p2p_offline",
                 "p2p_no_service", "p2p_no_path", "p2p_no_answer"}) {
        EXPECT_EQ(ParseFailure("x [failure=" + std::string(name) + "]"), name);
    }
}

TEST(ParseP2pAddress, ReadsTheAddressOfTheHome) {
    EXPECT_EQ(ParseP2pAddress("P2P_ADDRESS 192.0.2.7:41000"), "192.0.2.7:41000");
    EXPECT_EQ(ParseP2pAddress("P2P_ADDRESS [2001:db8::7]:41000\r"), "[2001:db8::7]:41000");
    EXPECT_FALSE(ParseP2pAddress("P2P_ADDRESS home.example:1"));
    EXPECT_FALSE(ParseP2pAddress("x ENDPOINT_ADDRESS 192.0.2.7:443"));
    EXPECT_FALSE(ParseEndpointAddress("P2P_ADDRESS 192.0.2.7:41000"));
}

TEST(ParseNetDiag, ReadsTheEngineVerdict) {
    auto diag = ParseNetDiag("19.10.2026 21:06:15.073812 INFO  [10099] NETDIAG symptom=cut_after_bytes proto=h2 "
                             "up=8200 down=8100 dur_ms=1000 idle_ms=500 repeat=2 cut=16342");
    ASSERT_TRUE(diag.has_value());
    EXPECT_EQ(diag->symptom, "cut_after_bytes");
    EXPECT_EQ(diag->protocol, "h2");
    EXPECT_EQ(diag->bytes_up, 8200u);
    EXPECT_EQ(diag->bytes_down, 8100u);
    EXPECT_EQ(diag->duration_ms, 1000u);
    EXPECT_EQ(diag->idle_ms, 500u);
    EXPECT_EQ(diag->repeat, 2u);
    EXPECT_EQ(diag->cut_bytes, 16342u);
    EXPECT_EQ(diag->raw,
              "symptom=cut_after_bytes proto=h2 up=8200 down=8100 dur_ms=1000 idle_ms=500 repeat=2 cut=16342");
}

TEST(ParseNetDiag, IgnoresOtherLines) {
    EXPECT_FALSE(ParseNetDiag("25.09.2026 22:45:23.887787 INFO  [22430] VPNCORE raise_state: [0] VPN_SS_CONNECTING"));
    EXPECT_FALSE(ParseNetDiag("x NETDIAG up=10 down=20"));
    EXPECT_FALSE(ParseNetDiag(""));
}

TEST(ToRecord, ConvertsCliLine) {
    EXPECT_EQ(ToRecord("25.09.2026 22:45:23.887787 INFO  [22430] VPNCORE raise_state: [0] VPN_SS_CONNECTING", kNow),
            "2026-09-25T22:45:23.887787 [info] [22430] VPNCORE raise_state: [0] VPN_SS_CONNECTING");
    EXPECT_EQ(ToRecord("25.09.2026 22:45:23.887787 ERROR [1] OS_TUNNEL tun_open: failed", kNow),
            "2026-09-25T22:45:23.887787 [error] [1] OS_TUNNEL tun_open: failed");
}

TEST(ToRecord, OtherLinesGetTheCurrentTime) {
    EXPECT_EQ(ToRecord("=== CatTunnel: starting ===", kNow), "2026-09-25T00:00:00.000 [info] === CatTunnel: starting ===");
    EXPECT_EQ(ToRecord("", kNow), "2026-09-25T00:00:00.000 [info] -");
}

TEST(ToRecord, NeverEmitsInvalidUtf8OrSeparators) {
    // "Привет" in cp1251 - not UTF-8.
    EXPECT_EQ(ToRecord("\xcf\xf0\xe8\xe2\xe5\xf2", kNow), "2026-09-25T00:00:00.000 [info] ??????");
    // Real UTF-8 is kept.
    EXPECT_EQ(ToRecord("\xd0\x9f\xd1\x80\xd0\xb8", kNow), "2026-09-25T00:00:00.000 [info] \xd0\x9f\xd1\x80\xd0\xb8");
    EXPECT_EQ(ToRecord("a\x1e" "b", kNow), "2026-09-25T00:00:00.000 [info] a b");
    // A cut-off multibyte sequence at the end.
    EXPECT_EQ(ToRecord("ok \xd0", kNow), "2026-09-25T00:00:00.000 [info] ok ?");
}

TEST(CliLogLevel, RaisesToInfoKeepsDebugAndTrace) {
    EXPECT_EQ(CliLogLevel("loglevel = \"error\"\nvpn_mode = \"general\"\n"), "info");
    EXPECT_EQ(CliLogLevel("loglevel = \"warn\"\n"), "info");
    EXPECT_EQ(CliLogLevel("loglevel = \"debug\"\n"), "debug");
    EXPECT_EQ(CliLogLevel("  loglevel = \"trace\"\n"), "trace");
    EXPECT_EQ(CliLogLevel(""), "info");
    // Only the top-level key counts.
    EXPECT_EQ(CliLogLevel("loglevel = \"error\"\n[endpoint]\nname = \"debug\"\n"), "info");
    EXPECT_EQ(CliLogLevel("[endpoint]\nloglevel = \"debug\"\n"), "info");
}

TEST(ParseEndpointAddress, ReadsOnlyAnAddress) {
    EXPECT_EQ(ParseEndpointAddress("24.12.2026 21:06:15.073812 INFO  [1] TRUSTTUNNEL_CLIENT x: ENDPOINT_ADDRESS 192.0.2.1:443\r"),
            "192.0.2.1:443");
    EXPECT_EQ(ParseEndpointAddress("ENDPOINT_ADDRESS [2001:db8::1]:443"), "[2001:db8::1]:443");
    EXPECT_FALSE(ParseEndpointAddress("ENDPOINT_ADDRESS vpn.example.org:443").has_value());
    EXPECT_FALSE(ParseEndpointAddress("ENDPOINT_ADDRESS ").has_value());
    EXPECT_FALSE(ParseEndpointAddress("raise_state: [0] VPN_SS_CONNECTED").has_value());
}

TEST(ParseAppProxy, ParsesActiveAndOffLines) {
    const std::string active = "APP_PROXY host=127.0.0.1 port=43210 user=cattunnel-app pass=deadbeef01234567";
    EXPECT_TRUE(IsAppProxyLine(active));
    auto parsed = ParseAppProxy(active);
    ASSERT_TRUE(parsed.has_value());
    EXPECT_EQ(parsed->host, "127.0.0.1");
    EXPECT_EQ(parsed->port, 43210);
    EXPECT_EQ(parsed->username, "cattunnel-app");
    EXPECT_EQ(parsed->password, "deadbeef01234567");

    EXPECT_TRUE(IsAppProxyLine("APP_PROXY off"));
    EXPECT_FALSE(ParseAppProxy("APP_PROXY off").has_value());

    EXPECT_FALSE(IsAppProxyLine("25.09.2026 22:45:23 INFO raise_state: VPN_SS_CONNECTED"));
    EXPECT_FALSE(ParseAppProxy("APP_PROXY host=127.0.0.1 port=0 user=u pass=p").has_value());
    EXPECT_FALSE(ParseAppProxy("APP_PROXY host=127.0.0.1 port=70000 user=u pass=p").has_value());
    EXPECT_FALSE(ParseAppProxy("APP_PROXY host=127.0.0.1 port=1080 user=u").has_value());
}

}  // namespace
}  // namespace vpn_plugin::cli_output
