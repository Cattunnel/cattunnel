#include "chain_guard.h"

#include <fcntl.h>
#include <unistd.h>

#include <fstream>
#include <initializer_list>

namespace cattunnel_helper {

namespace {

constexpr const char* kTable = "881";
constexpr const char* kPriority = "30802";     // the client has 30800 and 30801 (os_tunnel_linux.cpp)
constexpr const char* kDnsPriority = "30799";  // before the rules a dead client leaves behind

/** A route of the config goes into a command file: only an address and a prefix may be there. */
bool IsRoute(const std::string& route) {
    return !route.empty() && route.find_first_not_of("0123456789abcdefABCDEF.:/") == std::string::npos;
}

bool IsIpv6(const std::string& route) { return route.find(':') != std::string::npos; }

}  // namespace

ChainGuard::ChainGuard(std::string batch_file, CommandRunner run, std::string ip)
    : batch_file_(std::move(batch_file)), run_(std::move(run)), ip_(std::move(ip)) {}

std::optional<std::string> ChainGuard::Set(const std::vector<std::string>& included,
                                           const std::vector<std::string>& excluded,
                                           const std::vector<std::string>& first_hop) {
    Remove();
    for (const bool ipv6 : {false, true}) {
        if (ipv6 && !HasIpv6()) continue;
        std::string commands;
        // In this order: a route of both lists stays outside, as it does with the client.
        for (const auto& [list, action] :
             {std::pair{&included, "unreachable "}, std::pair{&excluded, "throw "}, std::pair{&first_hop, "throw "}}) {
            for (const std::string& route : *list) {
                if (!IsRoute(route)) return "chain guard: not a route in the config";
                if (IsIpv6(route) != ipv6) continue;
                commands += std::string("route replace ") + action + route + " table " + kTable + "\n";
            }
        }
        if (commands.empty()) continue;
        commands += std::string("rule add prio ") + kPriority + " lookup " + kTable + "\n";

        int fd = open(batch_file_.c_str(), O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC | O_NOFOLLOW, 0600);
        const bool written =
                fd >= 0 && write(fd, commands.data(), commands.size()) == static_cast<ssize_t>(commands.size());
        if (fd >= 0) close(fd);
        const bool applied = written && run_({ip_, ipv6 ? "-6" : "-4", "-batch", batch_file_}) == 0;
        unlink(batch_file_.c_str());
        if (!applied) {
            Remove();
            return "chain guard: can't set the routes";
        }
    }
    return std::nullopt;
}

void ChainGuard::BlockDns(bool block) {
    if (dns_blocked_ == block) return;
    dns_blocked_ = block;
    for (const char* family : {"-4", "-6"}) {
        for (const char* protocol : {"udp", "tcp"}) {
            run_({ip_, family, "rule", block ? "add" : "del", "prio", kDnsPriority, "ipproto", protocol, "dport", "53",
                  "unreachable"});
        }
    }
}

void ChainGuard::Remove() {
    dns_blocked_ = true;
    BlockDns(false);
    for (const char* family : {"-4", "-6"}) {
        run_({ip_, family, "rule", "del", "prio", kPriority, "lookup", kTable});
        run_({ip_, family, "route", "flush", "table", kTable});
    }
}

bool ChainGuard::HasIpv6() const {
    // Empty when it is switched off with sysctl: no routes are accepted then.
    std::ifstream interfaces("/proc/net/if_inet6");
    return interfaces && interfaces.peek() != std::ifstream::traits_type::eof();
}

}  // namespace cattunnel_helper
