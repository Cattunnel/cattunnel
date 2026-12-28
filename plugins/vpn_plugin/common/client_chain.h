#pragma once

// Two CLI processes one after another: the first one has no TUN and gives a SOCKS5 proxy on the loopback, the last
// one reaches its server through that proxy and holds the TUN. Shared by the Windows plugin and the Linux helper,
// free of platform APIs. See ../linux/HELPER.md.

#include "cli_output.h"

#include <algorithm>
#include <functional>
#include <optional>
#include <random>
#include <string>
#include <string_view>
#include <utility>
#include <vector>

namespace vpn_plugin {

namespace chain_config {

inline std::string_view Trim(std::string_view text) {
    const size_t from = text.find_first_not_of(" \t\r");
    if (from == std::string_view::npos) return {};
    return text.substr(from, text.find_last_not_of(" \t\r") - from + 1);
}

/** The value of [key] when [line] is "key = value". */
inline std::optional<std::string_view> ValueOf(std::string_view line, std::string_view key) {
    line = Trim(line);
    if (line.substr(0, key.size()) != key) return std::nullopt;
    line = Trim(line.substr(key.size()));
    if (line.empty() || line.front() != '=') return std::nullopt;
    return Trim(line.substr(1));
}

/**
 * Whether the client with [config] can only connect to its own server and to what comes through its proxy after it.
 * Otherwise it could open the connections of the next client directly, past its server.
 */
inline bool IsSafeFirstHop(std::string_view config) {
    bool killswitch = false;
    bool top_level = true;
    while (!config.empty()) {
        const size_t end = config.find('\n');
        const std::string_view line = Trim(config.substr(0, end));
        config.remove_prefix(end == std::string_view::npos ? config.size() : end + 1);
        if (line.substr(0, 1) == "[") {
            top_level = false;
            if (line.substr(0, 10) == "[listener." || line.substr(0, 16) == "[outbound_socks5") return false;
        }
        if (!top_level) continue;
        if (auto value = ValueOf(line, "killswitch_enabled")) killswitch = value->substr(0, 4) == "true";
        if (auto value = ValueOf(line, "vpn_mode"); value && value->substr(0, 9) != "\"general\"") return false;
        if (auto value = ValueOf(line, "exclusions")) {
            if (value->substr(0, 1) != "[" || Trim(value->substr(1)).substr(0, 1) != "]") return false;
        }
    }
    return killswitch;
}

/** The IP of "IP", "IP:port" or "[IPv6]:port", nullopt for a name. */
inline std::optional<std::string> IpOf(std::string_view address) {
    if (address.substr(0, 1) == "[") {
        const size_t end = address.find(']');
        if (end == std::string_view::npos) return std::nullopt;
        address = address.substr(1, end - 1);
    } else if (std::count(address.begin(), address.end(), ':') == 1) {
        address = address.substr(0, address.find(':'));
    }
    if (address.empty()) return std::nullopt;
    if (address.find(':') != std::string_view::npos) {
        const bool valid = address.find_first_not_of("0123456789abcdefABCDEF:.") == std::string_view::npos;
        return valid ? std::optional(std::string(address)) : std::nullopt;
    }
    const bool valid = address.find_first_not_of("0123456789.") == std::string_view::npos
            && std::count(address.begin(), address.end(), '.') == 3;
    return valid ? std::optional(std::string(address)) : std::nullopt;
}

inline void AddIp(std::vector<std::string>& ips, std::string_view address) {
    auto ip = IpOf(address);
    if (ip && std::find(ips.begin(), ips.end(), *ip) == ips.end()) ips.push_back(std::move(*ip));
}

/** Every IP the client with [config] may connect to: its server, the servers of the rotation, the home. */
inline std::vector<std::string> AddressesOf(std::string_view config) {
    std::vector<std::string> ips;
    bool in_list = false;
    while (!config.empty()) {
        const size_t end = config.find('\n');
        std::string_view line = config.substr(0, end);
        config.remove_prefix(end == std::string_view::npos ? config.size() : end + 1);
        if (!in_list) {
            std::optional<std::string_view> value;
            for (std::string_view key : {"addresses", "address", "last_known_address", "rotation_addresses",
                         "rendezvous", "known_addresses"}) {
                if ((value = ValueOf(line, key))) break;
            }
            if (!value) continue;
            line = *value;
            in_list = line.substr(0, 1) == "[";
        }
        bool in_string = false;
        size_t start = 0;
        for (size_t i = 0; i < line.size(); ++i) {
            if (line[i] == '"') {
                if (in_string) AddIp(ips, line.substr(start, i - start));
                in_string = !in_string;
                start = i + 1;
            } else if (!in_string && line[i] == ']') {
                in_list = false;
            }
        }
    }
    return ips;
}

/** [config] with the address its server was last reached at, unless it already has one. */
inline std::string WithLastAddress(const std::string& config, const std::string& address) {
    constexpr std::string_view kSection = "[endpoint]\n";
    const size_t section = config.find(kSection);
    if (address.empty() || section == std::string::npos || (section != 0 && config[section - 1] != '\n')
            || config.find("last_known_address") != std::string::npos) {
        return config;
    }
    std::string result = config;
    result.insert(section + kSection.size(), "last_known_address = \"" + address + "\"\n");
    return result;
}

}  // namespace chain_config

/**
 * The proxy between the clients of a chain. Other programs of the computer see its port, so the port, the username
 * and the password are new at every start. They must not get into any log.
 */
struct LoopbackProxy {
    int port = 0;
    std::string username;
    std::string password;

    /** [port]: a free one on 127.0.0.1. */
    static LoopbackProxy Create(int port) { return {port, RandomHex(2), RandomHex(6)}; }

    // A table header is absolute in TOML, so a section may be added after any other one.
    std::string WithListener(const std::string& config) const { return config + Section("listener.socks"); }

    std::string WithOutbound(const std::string& config, const std::vector<std::string>& first_hop_addresses) const {
        std::string list;
        for (const std::string& ip : first_hop_addresses) list += (list.empty() ? "\"" : ", \"") + ip + "\"";
        return config + Section("outbound_socks5") + "first_hop_addresses = [" + list + "]\n";
    }

private:
    std::string Section(const std::string& name) const {
        return "\n\n[" + name + "]\naddress = \"127.0.0.1:" + std::to_string(port) + "\"\nusername = \"" + username +
                "\"\npassword = \"" + password + "\"\n";
    }

    static std::string RandomHex(int words) {
        static constexpr char kDigits[] = "0123456789abcdef";
        std::random_device random;
        std::string text;
        for (int i = 0; i < words; ++i) {
            for (unsigned value = random(), k = 0; k < 8; ++k, value >>= 4) text += kDigits[value & 0xF];
        }
        return text;
    }
};

/**
 * The order of a chain. Everything is called on one thread.
 *
 * A process that dies after it was connected is started again, up to kMaxRestarts times per chain. One that says
 * DISCONNECTED has given up itself and stays down: the first client leaves the TUN of the last one up, the end of the
 * last one ends the chain.
 */
class ClientChain {
public:
    using State = cli_output::CliState;

    static constexpr int kFirstHop = 1;
    static constexpr int kLastHop = 2;
    static constexpr int kMaxRestarts = 3;

    enum class Guard {
        kLastStarts,  // from here on nothing may leave past the TUN, even without it
        kLastDied,
        kLastConnected,
        kOver,
    };

    struct Host {
        /** @return Empty on success, otherwise a message for the log. */
        std::function<std::optional<std::string>(int hop, const std::string& config)> start;
        /** Waits for the end of the process, does nothing without one. */
        std::function<void(int hop)> stop;
        /** @return Empty on success; an error ends the chain. */
        std::function<std::optional<std::string>(Guard guard, const std::vector<std::string>& first_hop)> guard;
        std::function<void(int hop, State state)> on_hop_state;
        /** The state of the whole VPN. */
        std::function<void(State state)> on_state;
    };

    explicit ClientChain(Host host) : host_(std::move(host)) {}

    /** @return Empty on success, otherwise a message for the log and nothing is left to stop. */
    std::optional<std::string> Start(const std::string& first_config, const std::string& config,
            const std::vector<std::string>& first_hop_addresses, LoopbackProxy proxy) {
        if (!chain_config::IsSafeFirstHop(first_config)) {
            return "the first client of a chain needs killswitch_enabled = true, vpn_mode = \"general\", "
                   "no exclusions and no listener";
        }
        proxy_ = std::move(proxy);
        first_config_ = first_config;
        config_ = config;
        addresses_ = chain_config::AddressesOf(first_config);
        for (const std::string& address : first_hop_addresses) chain_config::AddIp(addresses_, address);
        if (auto error = host_.start(kFirstHop, proxy_.WithListener(first_config_))) return error;
        active_ = true;
        return std::nullopt;
    }

    bool active() const { return active_; }
    State state() const { return state_; }

    /** Where the first client has reached its server, "IP:port". */
    void OnFirstHopAddress(const std::string& address) {
        last_address_ = address;
        chain_config::AddIp(addresses_, address);
    }

    void OnState(int hop, State state) {
        if (!active_) return;
        Process& process = processes_[hop - 1];
        process.connected = process.connected || state == State::kConnected;
        process.ended = state == State::kDisconnected;
        host_.on_hop_state(hop, state);
        if (hop == kLastHop) {
            if (state == State::kDisconnected) return Finish();
            if (state == State::kConnected) host_.guard(Guard::kLastConnected, addresses_);
            return SetState(state);
        }
        if (last_started_) return;
        if (state == State::kDisconnected) return Finish();
        if (state != State::kConnected) return SetState(state);
        last_started_ = true;
        if (host_.guard(Guard::kLastStarts, addresses_) || StartLast()) Finish();
    }

    /** The process is gone. Its last states come before this. */
    void OnExit(int hop) {
        if (!active_ || processes_[hop - 1].ended) return;
        const bool was_connected = std::exchange(processes_[hop - 1], {}).connected;
        const bool restart = was_connected && last_started_ && restarts_ < kMaxRestarts;
        if (hop == kLastHop) {
            host_.guard(Guard::kLastDied, addresses_);
            if (restart) {
                ++restarts_;
                host_.on_hop_state(hop, State::kRecovering);
                SetState(State::kRecovering);
                if (!StartLast()) return;
            }
            return Finish();
        }
        if (restart) {
            ++restarts_;
            host_.on_hop_state(hop, State::kRecovering);
            // The system resolver leads into the tunnel, and the tunnel waits for this client.
            const std::string config = chain_config::WithLastAddress(first_config_, last_address_);
            if (!host_.start(kFirstHop, proxy_.WithListener(config))) return;
        }
        processes_[hop - 1].ended = true;
        host_.on_hop_state(hop, State::kDisconnected);
        if (!last_started_) Finish();
    }

    void Stop() {
        if (active_) Finish();
    }

private:
    struct Process {
        bool connected = false;
        bool ended = false;
    };

    std::optional<std::string> StartLast() {
        return host_.start(kLastHop, proxy_.WithOutbound(config_, addresses_));
    }

    void SetState(State state) {
        state_ = state;
        host_.on_state(state);
    }

    void Finish() {
        active_ = false;
        for (int hop : {kLastHop, kFirstHop}) {
            if (hop == kLastHop && !last_started_) continue;
            host_.stop(hop);
            if (!processes_[hop - 1].ended) host_.on_hop_state(hop, State::kDisconnected);
        }
        host_.guard(Guard::kOver, addresses_);
        SetState(State::kDisconnected);
    }

    Host host_;
    LoopbackProxy proxy_;
    std::string first_config_;
    std::string config_;
    std::vector<std::string> addresses_;
    std::string last_address_;
    Process processes_[2];
    State state_ = State::kDisconnected;
    bool active_ = false;
    bool last_started_ = false;
    int restarts_ = 0;
};

}  // namespace vpn_plugin
