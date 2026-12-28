#pragma once

#include <optional>
#include <string>
#include <vector>

#include "system_dns.h"

namespace cattunnel_helper {

/**
 * Keeps the traffic of a chain off the network when the last client dies: its TUN and its routes (table 880) go with
 * the process, and everything would leave past both servers. A table right after the one of the client answers
 * "unreachable" for the same routes, except the ones the config leaves out of the tunnel and the first server.
 */
class ChainGuard {
 public:
    /** [batch_file]: a scratch file for `ip -batch`, in a directory of root. */
    ChainGuard(std::string batch_file, CommandRunner run = RunCommand, std::string ip = "/usr/sbin/ip");

    /** @return An error, or nullopt: from here on nothing leaves past the tunnel. */
    std::optional<std::string> Set(const std::vector<std::string>& included, const std::vector<std::string>& excluded,
                                   const std::vector<std::string>& first_hop);

    /** While the TUN is down systemd-resolved asks the router of the local network, and that is a way around. */
    void BlockDns(bool block);

    /** Also what an earlier, crashed helper left behind. */
    void Remove();

 private:
    bool HasIpv6() const;

    std::string batch_file_;
    CommandRunner run_;
    std::string ip_;
    bool dns_blocked_ = false;
};

}  // namespace cattunnel_helper
