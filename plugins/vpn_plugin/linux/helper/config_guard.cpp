#include "config_guard.h"

#include <algorithm>
#include <map>

#define TOML_EXCEPTIONS 1
#include "third_party/toml.hpp"

namespace cattunnel_helper {

namespace {

// Exactly what the encoder writes, with the node type of each key; anything
// else - a log file, a certificate path, an option added upstream later, an
// array of tables where a table belongs ([[listener.socks]]) - is refused
// until it's reviewed here.
enum class Kind { kString, kBool, kInt, kStrings, kInts, kTable, kArrayOfTables };
using Schema = std::map<std::string_view, Kind>;

const Schema kTopKeys = {
        {"loglevel", Kind::kString}, {"vpn_mode", Kind::kString}, {"killswitch_enabled", Kind::kBool},
        {"post_quantum_group_enabled", Kind::kBool}, {"app_proxy_enabled", Kind::kBool},
        {"exclusions", Kind::kStrings}, {"endpoint", Kind::kTable}, {"listener", Kind::kTable},
        {"outbound_socks5", Kind::kTable},
};
const Schema kEndpointKeys = {
        {"hostname", Kind::kString}, {"addresses", Kind::kStrings}, {"has_ipv6", Kind::kBool},
        {"last_known_address", Kind::kString},
        {"username", Kind::kString}, {"password", Kind::kString}, {"client_random", Kind::kString},
        {"custom_sni", Kind::kString}, {"sni_pool", Kind::kStrings}, {"skip_verification", Kind::kBool},
        {"certificate", Kind::kString}, {"upstream_protocol", Kind::kString},
        {"upstream_fallback_protocol", Kind::kString},
        {"anti_dpi", Kind::kBool}, {"anti_dpi_mode", Kind::kInt}, {"tls_profile", Kind::kString},
        {"client_random_auth_key", Kind::kString}, {"anti_dpi_desync", Kind::kString},
        {"h2_padding_frames", Kind::kInt}, {"block_quic", Kind::kBool}, {"dns_upstreams", Kind::kStrings},
        {"name", Kind::kString},
        // The expert settings ("For experts" in the app): the traffic shaper,
        // the keepalive, NineLives (XHTTP), timed rotation and CatTail.
        {"h2_padding_frames_min", Kind::kInt}, {"h2_padding_per_stream", Kind::kBool},
        {"h2_padding_min_bytes", Kind::kInt}, {"h2_padding_max_bytes", Kind::kInt},
        {"h2_padding_stream_bytes", Kind::kInt}, {"h2_padding_session_bytes", Kind::kInt},
        {"keepalive_interval_secs", Kind::kInt}, {"keepalive_signal", Kind::kString},
        {"session_lifetime_secs", Kind::kInt},
        {"transport_mode", Kind::kString}, {"xhttp_enable", Kind::kBool}, {"xhttp_path", Kind::kString},
        {"xhttp_server_key", Kind::kString}, {"xhttp_body_encryption", Kind::kBool},
        {"xhttp_supported_versions", Kind::kInts},
        {"xhttp_pad_frames", Kind::kInt}, {"xhttp_pad_min_bytes", Kind::kInt},
        {"xhttp_pad_max_bytes", Kind::kInt}, {"xhttp_pad_budget", Kind::kInt},
        {"connect_upload_frame", Kind::kInt}, {"xhttp_upload_frame", Kind::kInt},
        {"connect_xmux_conns_min", Kind::kInt}, {"connect_xmux_conns_max", Kind::kInt},
        {"connect_xmux_streams_min", Kind::kInt}, {"connect_xmux_streams_max", Kind::kInt},
        {"connect_xmux_pause_min_ms", Kind::kInt}, {"connect_xmux_pause_max_ms", Kind::kInt},
        {"connect_xmux_handshakes_per_min", Kind::kInt},
        {"connect_xmux_lifetime_min_secs", Kind::kInt}, {"connect_xmux_lifetime_max_secs", Kind::kInt},
        {"xhttp_xmux_conns_min", Kind::kInt}, {"xhttp_xmux_conns_max", Kind::kInt},
        {"xhttp_xmux_streams_min", Kind::kInt}, {"xhttp_xmux_streams_max", Kind::kInt},
        {"xhttp_xmux_pause_min_ms", Kind::kInt}, {"xhttp_xmux_pause_max_ms", Kind::kInt},
        {"xhttp_xmux_handshakes_per_min", Kind::kInt},
        {"xhttp_xmux_lifetime_min_secs", Kind::kInt}, {"xhttp_xmux_lifetime_max_secs", Kind::kInt},
        {"pad_mode", Kind::kString}, {"pad_scheme", Kind::kString}, {"xhttp_tls_pad", Kind::kBool},
        {"rotation_addresses", Kind::kStrings}, {"rotation_min_secs", Kind::kInt},
        {"rotation_max_secs", Kind::kInt}, {"rotation", Kind::kArrayOfTables},
        {"cattail", Kind::kTable}, {"p2p", Kind::kTable},
};
const Schema kRotationKeys = {
        {"address", Kind::kString}, {"sni_pool", Kind::kStrings},
};
const Schema kCattailKeys = {
        {"enabled", Kind::kBool}, {"ports", Kind::kString}, {"key", Kind::kString},
        {"pattern", Kind::kString}, {"max_burst_bytes", Kind::kInt},
};

// "rendezvous" is a string or a list, see CheckP2p.
const Schema kP2pKeys = {
        {"enabled", Kind::kBool}, {"key", Kind::kString}, {"mask", Kind::kBool},
        {"known_addresses", Kind::kStrings},
};

// The engine clamps the numbers to the same limits (see the app's
// ConfigurationCodecKeys); a value outside them is a hand-written config, not
// something the app produced.
constexpr int64_t kPaddingFramesMax = 64;
constexpr int64_t kPaddingBytesMax = 256;
constexpr int64_t kPaddingBudgetMax = 1048576;
constexpr int64_t kKeepaliveIntervalMax = 3600;
constexpr int64_t kSessionLifetimeMax = 86400;
constexpr int64_t kXhttpPadFramesMax = 64;
constexpr int64_t kXhttpPadBytesMax = 1024;
constexpr int64_t kXhttpPadBudgetMax = 65536;
constexpr int64_t kCatTailMaxBurstMin = 512;
constexpr int64_t kCatTailMaxBurstMax = 16384;

// The keepalive signal the engine knows.
constexpr const char* kKeepaliveSignalCheck = "check";
constexpr const char* kKeepaliveSignalPing = "ping";
const Schema kListenerKeys = {{"tun", Kind::kTable}, {"socks", Kind::kTable}};
const Schema kTunKeys = {
        {"included_routes", Kind::kStrings}, {"excluded_routes", Kind::kStrings}, {"mtu_size", Kind::kInt},
        {"excluded_apps", Kind::kStrings}, {"included_apps", Kind::kStrings},
};
const Schema kSocksKeys = {{"address", Kind::kString}, {"username", Kind::kString}, {"password", Kind::kString}};
const Schema kOutboundSocksKeys = {
        {"address", Kind::kString}, {"username", Kind::kString}, {"password", Kind::kString},
        {"first_hop_addresses", Kind::kStrings},
};

/** The engine takes no more services and known addresses than this. */
constexpr size_t kMaxP2pList = 4;

bool HasKind(const toml::node& node, Kind kind) {
    switch (kind) {
        case Kind::kString: return node.is_string();
        case Kind::kBool: return node.is_boolean();
        case Kind::kInt: return node.is_integer();
        case Kind::kTable: return node.is_table();
        case Kind::kStrings: {
            const auto* array = node.as_array();
            return array != nullptr && array->size() <= kMaxListItems &&
                   std::all_of(array->begin(), array->end(), [](const toml::node& item) { return item.is_string(); });
        }
        case Kind::kInts: {
            const auto* array = node.as_array();
            return array != nullptr && array->size() <= kMaxListItems &&
                   std::all_of(array->begin(), array->end(), [](const toml::node& item) { return item.is_integer(); });
        }
        case Kind::kArrayOfTables: {
            const auto* array = node.as_array();
            return array != nullptr && array->size() <= kMaxListItems &&
                   std::all_of(array->begin(), array->end(), [](const toml::node& item) { return item.is_table(); });
        }
    }
    return false;
}

std::optional<std::string> CheckKeys(const toml::table& table, const Schema& allowed, std::string_view where) {
    for (const auto& [key, value] : table) {
        auto it = allowed.find(key.str());
        if (it == allowed.end()) {
            return std::string("key not allowed: ") + std::string(where) + std::string(key.str());
        }
        if (!HasKind(value, it->second)) {
            return std::string("wrong type or list too long: ") + std::string(where) + std::string(key.str());
        }
    }
    return std::nullopt;
}

/** A SOCKS listener as root must not be reachable from the network. */
bool IsLoopbackListen(std::string_view address) {
    return address.rfind("127.0.0.1:", 0) == 0 || address.rfind("[::1]:", 0) == 0 ||
           address.rfind("localhost:", 0) == 0;
}

std::optional<std::string> CheckP2p(const toml::table& p2p) {
    toml::table rest = p2p;
    if (const toml::node* services = p2p.get("rendezvous")) {
        const bool is_list = HasKind(*services, Kind::kStrings) && services->as_array()->size() <= kMaxP2pList;
        if (!services->is_string() && !is_list) return "wrong type or list too long: endpoint.p2p.rendezvous";
        rest.erase("rendezvous");
    }
    if (const auto* known = p2p["known_addresses"].as_array(); known != nullptr && known->size() > kMaxP2pList) {
        return "wrong type or list too long: endpoint.p2p.known_addresses";
    }
    return CheckKeys(rest, kP2pKeys, "endpoint.p2p.");
}

/** Whether the number [key] of [table] is within [min]..[max]. */
std::optional<std::string> CheckRange(const toml::table& table, std::string_view key, int64_t min, int64_t max) {
    const auto it = table.find(std::string(key));
    if (it == table.end()) return std::nullopt;
    const auto value = it->second.value<int64_t>();
    if (!value) return std::string("not a number: ") + std::string(key);
    if (*value < min || *value > max) {
        return std::string("value out of range: ") + std::string(key);
    }
    return std::nullopt;
}

/** The keepalive signal is one the engine knows. */
std::optional<std::string> CheckKeepaliveSignal(const toml::table& table) {
    const auto it = table.find("keepalive_signal");
    if (it == table.end()) return std::nullopt;
    const auto signal = it->second.value<std::string>();
    if (!signal) return "keepalive_signal: not a string";
    if (*signal != kKeepaliveSignalCheck && *signal != kKeepaliveSignalPing) {
        return "keepalive_signal: unknown signal";
    }
    return std::nullopt;
}

/**
 * The XHTTP path prefix goes into an HTTP request line as it is: it has to
 * look like a path, with no spaces and nothing that would split the line.
 */
std::optional<std::string> CheckXhttpPath(const toml::table& table) {
    const auto it = table.find("xhttp_path");
    if (it == table.end()) return std::nullopt;
    const auto path = it->second.value<std::string>();
    if (!path) return "xhttp_path: not a string";
    if (path->empty() || path->front() != '/' || path->size() > kMaxXhttpPathLength) {
        return "xhttp_path: not a path prefix";
    }
    for (const char c : *path) {
        if (c <= ' ' || c == 0x7f) return "xhttp_path: not a path prefix";
    }
    return std::nullopt;
}

}  // namespace

std::optional<std::string> CheckConfig(std::string_view text) {
    if (text.size() > kMaxConfigBytes) return "config too large";

    toml::table config;
    try {
        config = toml::parse(text);
    } catch (const toml::parse_error& e) {
        return std::string("not valid TOML: ") + std::string(e.description());
    }

    if (auto error = CheckKeys(config, kTopKeys, "")) return error;

    const auto* endpoint = config["endpoint"].as_table();
    if (endpoint == nullptr) return "no [endpoint]";
    if (auto error = CheckKeys(*endpoint, kEndpointKeys, "endpoint.")) return error;

    // The numbers of the expert settings, and the two strings with a fixed
    // set of values.
    if (auto error = CheckRange(*endpoint, "h2_padding_frames", 0, kPaddingFramesMax)) return error;
    if (auto error = CheckRange(*endpoint, "h2_padding_frames_min", 0, kPaddingFramesMax)) return error;
    if (auto error = CheckRange(*endpoint, "h2_padding_min_bytes", 0, kPaddingBytesMax)) return error;
    if (auto error = CheckRange(*endpoint, "h2_padding_max_bytes", 0, kPaddingBytesMax)) return error;
    if (auto error = CheckRange(*endpoint, "h2_padding_stream_bytes", 0, kPaddingBudgetMax)) return error;
    if (auto error = CheckRange(*endpoint, "h2_padding_session_bytes", 0, kPaddingBudgetMax)) return error;
    if (auto error = CheckRange(*endpoint, "keepalive_interval_secs", 0, kKeepaliveIntervalMax)) return error;
    if (auto error = CheckRange(*endpoint, "session_lifetime_secs", 0, kSessionLifetimeMax)) return error;
    if (auto error = CheckKeepaliveSignal(*endpoint)) return error;
    if (auto error = CheckXhttpPath(*endpoint)) return error;
    if (const auto it = endpoint->find("transport_mode"); it != endpoint->end()) {
        const auto mode = it->second.value<std::string>();
        if (!mode || (*mode != "connect" && *mode != "xhttp")) {
            return "transport_mode: unknown mode";
        }
    }
    if (auto error = CheckRange(*endpoint, "xhttp_pad_frames", 0, kXhttpPadFramesMax)) return error;
    if (auto error = CheckRange(*endpoint, "xhttp_pad_min_bytes", 0, kXhttpPadBytesMax)) return error;
    if (auto error = CheckRange(*endpoint, "xhttp_pad_max_bytes", 0, kXhttpPadBytesMax)) return error;
    if (auto error = CheckRange(*endpoint, "xhttp_pad_budget", 0, kXhttpPadBudgetMax)) return error;
    if (auto error = CheckRange(*endpoint, "connect_upload_frame", 1024, 16375)) return error;
    if (auto error = CheckRange(*endpoint, "xhttp_upload_frame", 1024, 16375)) return error;
    for (const char* prefix : {"connect_xmux_", "xhttp_xmux_"}) {
        const std::string p(prefix);
        if (auto error = CheckRange(*endpoint, p + "conns_min", 1, 16)) return error;
        if (auto error = CheckRange(*endpoint, p + "conns_max", 1, 16)) return error;
        if (auto error = CheckRange(*endpoint, p + "streams_min", 0, 256)) return error;
        if (auto error = CheckRange(*endpoint, p + "streams_max", 0, 256)) return error;
        if (auto error = CheckRange(*endpoint, p + "pause_min_ms", 100, 60000)) return error;
        if (auto error = CheckRange(*endpoint, p + "pause_max_ms", 100, 60000)) return error;
        if (auto error = CheckRange(*endpoint, p + "handshakes_per_min", 1, 30)) return error;
        if (auto error = CheckRange(*endpoint, p + "lifetime_min_secs", 0, 86400)) return error;
        if (auto error = CheckRange(*endpoint, p + "lifetime_max_secs", 0, 86400)) return error;
    }
    {
        const auto pad_min = (*endpoint)["xhttp_pad_min_bytes"].value<int64_t>().value_or(16);
        const auto pad_max = (*endpoint)["xhttp_pad_max_bytes"].value<int64_t>().value_or(128);
        if (pad_min > pad_max) return "xhttp_pad_min_bytes exceeds xhttp_pad_max_bytes";
    }
    if (auto error = CheckRange(*endpoint, "rotation_min_secs", 0, kSessionLifetimeMax)) return error;
    if (auto error = CheckRange(*endpoint, "rotation_max_secs", 0, kSessionLifetimeMax)) return error;
    if (const auto* rotation = (*endpoint)["rotation"].as_array()) {
        for (const auto& item : *rotation) {
            const auto* tbl = item.as_table();
            if (tbl == nullptr) return "endpoint.rotation entry is not a table";
            if (auto error = CheckKeys(*tbl, kRotationKeys, "endpoint.rotation.")) return error;
        }
    }
    if (const auto* cattail = (*endpoint)["cattail"].as_table()) {
        if (auto error = CheckKeys(*cattail, kCattailKeys, "endpoint.cattail.")) return error;
        if (auto error = CheckRange(*cattail, "max_burst_bytes", kCatTailMaxBurstMin, kCatTailMaxBurstMax)) {
            return error;
        }
    }

    if (const auto* p2p = (*endpoint)["p2p"].as_table()) {
        if (auto error = CheckP2p(*p2p)) return error;
    }

    if (const auto* outbound = config["outbound_socks5"].as_table()) {
        if (auto error = CheckKeys(*outbound, kOutboundSocksKeys, "outbound_socks5.")) return error;
        auto address = (*outbound)["address"].value<std::string_view>();
        if (!address || !IsLoopbackListen(*address)) return "outbound_socks5.address must be loopback";
    }

    if (const auto* listener = config["listener"].as_table()) {
        if (auto error = CheckKeys(*listener, kListenerKeys, "listener.")) return error;
        if (const auto* tun = (*listener)["tun"].as_table()) {
            if (auto error = CheckKeys(*tun, kTunKeys, "listener.tun.")) return error;
        }
        if (const auto* socks = (*listener)["socks"].as_table()) {
            if (auto error = CheckKeys(*socks, kSocksKeys, "listener.socks.")) return error;
            auto address = (*socks)["address"].value<std::string_view>();
            if (!address || !IsLoopbackListen(*address)) return "listener.socks.address must be loopback";
        }
    }
    return std::nullopt;
}

std::vector<std::string> ListenerRoutes(std::string_view text, std::string_view key) {
    std::vector<std::string> routes;
    try {
        const toml::table config = toml::parse(text);
        if (const auto* array = config["listener"]["tun"][key].as_array()) {
            for (const auto& item : *array) routes.push_back(item.value_or(std::string()));
        }
    } catch (const toml::parse_error&) {
        routes.clear();
    }
    return routes;
}

}  // namespace cattunnel_helper
