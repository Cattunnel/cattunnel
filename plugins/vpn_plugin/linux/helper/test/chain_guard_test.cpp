#include "chain_guard.h"

#include <gtest/gtest.h>
#include <unistd.h>

#include <algorithm>
#include <fstream>
#include <sstream>

namespace cattunnel_helper {
namespace {

struct FakeIp {
    std::string dir;
    std::vector<std::string> commands;
    int batch_result = 0;

    FakeIp() {
        char tmpl[] = "/tmp/ctguardXXXXXX";
        dir = mkdtemp(tmpl);
    }
    ~FakeIp() { rmdir(dir.c_str()); }

    ChainGuard Guard() {
        return ChainGuard(dir + "/routes", [this](const std::vector<std::string>& argv) {
            std::string line;
            for (size_t i = 1; i < argv.size(); ++i) line += (i > 1 ? " " : "") + argv[i];
            if (argv[2] != "-batch") {
                commands.push_back(line);
                return 0;
            }
            std::ifstream in(argv[3]);
            std::ostringstream text;
            text << in.rdbuf();
            commands.push_back(argv[1] + "\n" + text.str());
            return batch_result;
        });
    }

    bool Did(const std::string& command) const {
        return std::find(commands.begin(), commands.end(), command) != commands.end();
    }
};

TEST(ChainGuard, HoldsTheRoutesOfTheTunnelExceptTheFirstServer) {
    FakeIp ip;
    ChainGuard guard = ip.Guard();
    ASSERT_EQ(guard.Set({"0.0.0.0/0"}, {"192.168.0.0/16"}, {"192.0.2.1"}), std::nullopt);
    EXPECT_TRUE(ip.Did("-4\n"
                       "route replace unreachable 0.0.0.0/0 table 881\n"
                       "route replace throw 192.168.0.0/16 table 881\n"
                       "route replace throw 192.0.2.1 table 881\n"
                       "rule add prio 30802 lookup 881\n"));
}

TEST(ChainGuard, FailureIsReportedAndCleanedUp) {
    FakeIp ip;
    ip.batch_result = 1;
    ChainGuard guard = ip.Guard();
    EXPECT_NE(guard.Set({"0.0.0.0/0"}, {}, {}), std::nullopt);
    EXPECT_EQ(ip.commands.back(), "-6 route flush table 881");
}

TEST(ChainGuard, ConfigCannotAddCommands) {
    FakeIp ip;
    ChainGuard guard = ip.Guard();
    EXPECT_NE(guard.Set({"0.0.0.0/0\nlink del eth0"}, {}, {}), std::nullopt);
    for (const auto& command : ip.commands) EXPECT_EQ(command.find("link"), std::string::npos);
}

TEST(ChainGuard, DnsIsBlockedOnlyWhileTheTunIsDown) {
    FakeIp ip;
    ChainGuard guard = ip.Guard();
    ASSERT_EQ(guard.Set({"0.0.0.0/0"}, {}, {}), std::nullopt);
    ip.commands.clear();
    guard.BlockDns(false);
    EXPECT_TRUE(ip.commands.empty());
    guard.BlockDns(true);
    EXPECT_TRUE(ip.Did("-4 rule add prio 30799 ipproto udp dport 53 unreachable"));
    guard.BlockDns(false);
    EXPECT_TRUE(ip.Did("-6 rule del prio 30799 ipproto tcp dport 53 unreachable"));
}

}  // namespace
}  // namespace cattunnel_helper
