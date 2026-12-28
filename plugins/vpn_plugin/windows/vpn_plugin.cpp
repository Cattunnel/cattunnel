// Copyright 2024 TrustTunnel contributors. All rights reserved.
// Use of this source code is governed by a BSD-style license.

#include "vpn_plugin.h"

#include <ShlObj.h>
#include <winsock2.h>
#include <ws2tcpip.h>

#include <cstdarg>
#include <cstdio>
#include <fstream>

namespace vpn_plugin {

static std::string MostVerboseLogLevel(const std::string& a, const std::string& b) {
    if (a == "trace" || b == "trace") return "trace";
    if (a == "debug" || b == "debug") return "debug";
    return "info";
}

/** A free TCP port on 127.0.0.1, or 0 on error. */
static int FreeLoopbackPort() {
    WSADATA wsa = {};
    if (WSAStartup(MAKEWORD(2, 2), &wsa) != 0) return 0;
    SOCKET s = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
    int port = 0;
    if (s != INVALID_SOCKET) {
        sockaddr_in addr = {};
        addr.sin_family = AF_INET;
        addr.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
        int len = sizeof(addr);
        if (bind(s, reinterpret_cast<sockaddr*>(&addr), len) == 0 &&
                getsockname(s, reinterpret_cast<sockaddr*>(&addr), &len) == 0) {
            port = ntohs(addr.sin_port);
        }
        closesocket(s);
    }
    WSACleanup();
    return port;
}

/**
 * Minimal Windows-native logging: OutputDebugStringA (DebugView, debugger).
 * @param fmt Printf-style format string.
 */
static void LogError(const char* fmt, ...) {
    char buf[512];
    va_list args;
    va_start(args, fmt);
    int n = vsnprintf(buf, sizeof(buf), fmt, args);
    va_end(args);
    if (n > 0) {
        OutputDebugStringA(buf);
        OutputDebugStringA("\n");
    }
}

/**
 * Return the directory containing the running executable.
 * Uses dynamic allocation to avoid MAX_PATH truncation.
 * @return Parent directory of the executable, or empty path on failure.
 */
static std::filesystem::path GetExeDir() {
    std::wstring exe_path;
    DWORD buf_size = MAX_PATH;
    do {
        exe_path.resize(buf_size);
        DWORD len = GetModuleFileNameW(nullptr, exe_path.data(), buf_size);
        if (len == 0) {
            LogError("GetModuleFileNameW failed (error: %lu)", GetLastError());
            return {};
        }
        if (len < buf_size) {
            exe_path.resize(len);
            break;
        }
        buf_size *= 2;
    } while (true);
    return std::filesystem::path(exe_path).parent_path();
}

/**
 * %LOCALAPPDATA%\CatTunnel - per user, so the config with the password is
 * readable only by this user (and administrators), unlike the app folder,
 * which may be shared or read-only. Falls back to the exe folder.
 */
static std::filesystem::path GetDataDir() {
    PWSTR local = nullptr;
    std::filesystem::path dir;
    if (SUCCEEDED(SHGetKnownFolderPath(FOLDERID_LocalAppData, 0, nullptr, &local))) {
        dir = std::filesystem::path(local) / L"CatTunnel";
    } else {
        dir = GetExeDir();
    }
    CoTaskMemFree(local);
    std::error_code ec;
    std::filesystem::create_directories(dir, ec);
    return dir;
}

// ---------------------------------------------------------------------------
// VpnEventStreamHandler
// ---------------------------------------------------------------------------

void VpnEventStreamHandler::SendEvent(
        const flutter::EncodableValue& event) {
    std::lock_guard<std::mutex> lock(m_mutex);
    if (m_sink) {
        m_sink->Success(event);
    } else if (m_queue_when_unsubscribed) {
        m_event_queue.push(event);
    }
}

std::unique_ptr<flutter::StreamHandlerError<flutter::EncodableValue>>
VpnEventStreamHandler::OnListenInternal(
        const flutter::EncodableValue* /*arguments*/,
        std::unique_ptr<flutter::EventSink<flutter::EncodableValue>>&& events) {
    std::lock_guard<std::mutex> lock(m_mutex);
    m_sink = std::move(events);
    while (!m_event_queue.empty()) {
        m_sink->Success(m_event_queue.front());
        m_event_queue.pop();
    }
    return nullptr;
}

std::unique_ptr<flutter::StreamHandlerError<flutter::EncodableValue>>
VpnEventStreamHandler::OnCancelInternal(
        const flutter::EncodableValue* /*arguments*/) {
    std::lock_guard<std::mutex> lock(m_mutex);
    m_sink.reset();
    return nullptr;
}

// ---------------------------------------------------------------------------
// VpnPlugin
// ---------------------------------------------------------------------------

void VpnPlugin::RegisterWithRegistrar(
        flutter::PluginRegistrarWindows* registrar) {
    auto plugin = std::make_unique<VpnPlugin>(registrar);

    // Register IVpnManager with Pigeon generated handler
    IVpnManager::SetUp(registrar->messenger(), plugin.get());

    registrar->AddPlugin(std::move(plugin));
}

VpnPlugin::VpnPlugin(flutter::PluginRegistrarWindows* registrar)
    : m_registrar(registrar), m_data_dir(GetDataDir()) {
    auto state_handler = std::make_unique<VpnEventStreamHandler>();
    m_state_handler = state_handler.get();
    m_state_channel =
            std::make_unique<flutter::EventChannel<flutter::EncodableValue>>(
                    registrar->messenger(), "vpn_plugin_event_channel",
                    &flutter::StandardMethodCodec::GetInstance());
    m_state_channel->SetStreamHandler(std::move(state_handler));

    m_query_log_channel =
            std::make_unique<flutter::EventChannel<flutter::EncodableValue>>(
                    registrar->messenger(),
                    "vpn_plugin_event_channel_query_log",
                    &flutter::StandardMethodCodec::GetInstance());
    m_query_log_channel->SetStreamHandler(std::make_unique<VpnEventStreamHandler>());

    // Why the server couldn't be reached (`[failure=...]`).
    auto failure_handler = std::make_unique<VpnEventStreamHandler>(false);
    m_failure_handler = failure_handler.get();
    m_failure_channel =
            std::make_unique<flutter::EventChannel<flutter::EncodableValue>>(
                    registrar->messenger(),
                    "vpn_plugin_event_channel_failures",
                    &flutter::StandardMethodCodec::GetInstance());
    m_failure_channel->SetStreamHandler(std::move(failure_handler));

    // What the engine saw in the last session to the endpoint.
    auto diagnostic_handler = std::make_unique<VpnEventStreamHandler>(false);
    m_diagnostic_handler = diagnostic_handler.get();
    m_diagnostic_channel =
            std::make_unique<flutter::EventChannel<flutter::EncodableValue>>(
                    registrar->messenger(),
                    "vpn_plugin_event_channel_diagnostics",
                    &flutter::StandardMethodCodec::GetInstance());
    m_diagnostic_channel->SetStreamHandler(std::move(diagnostic_handler));

    // Where the server given by name was reached with the right certificate.
    auto address_handler = std::make_unique<VpnEventStreamHandler>(false);
    m_address_handler = address_handler.get();
    m_address_channel =
            std::make_unique<flutter::EventChannel<flutter::EncodableValue>>(
                    registrar->messenger(),
                    "vpn_plugin_event_channel_addresses",
                    &flutter::StandardMethodCodec::GetInstance());
    m_address_channel->SetStreamHandler(std::move(address_handler));

    // Where the home server (P2P) answered; never logged or buffered.
    auto p2p_address_handler = std::make_unique<VpnEventStreamHandler>(false);
    m_p2p_address_handler = p2p_address_handler.get();
    m_p2p_address_channel =
            std::make_unique<flutter::EventChannel<flutter::EncodableValue>>(
                    registrar->messenger(),
                    "vpn_plugin_event_channel_p2p_addresses",
                    &flutter::StandardMethodCodec::GetInstance());
    m_p2p_address_channel->SetStreamHandler(std::move(p2p_address_handler));

    // Per-hop states and failures for a two-hop chain.
    auto hop_handler = std::make_unique<VpnEventStreamHandler>(false);
    m_hop_handler = hop_handler.get();
    m_hop_channel =
            std::make_unique<flutter::EventChannel<flutter::EncodableValue>>(
                    registrar->messenger(),
                    "vpn_plugin_event_channel_hops",
                    &flutter::StandardMethodCodec::GetInstance());
    m_hop_channel->SetStreamHandler(std::move(hop_handler));

    m_physical_net_channel = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
            registrar->messenger(), "cattunnel/physical_net",
            &flutter::StandardMethodCodec::GetInstance());
    m_physical_net_channel->SetMethodCallHandler(
            [this](const auto& call, auto result) { HandlePhysicalNet(call, std::move(result)); });

    m_switch_guard_channel = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
            registrar->messenger(), "cattunnel/switch_guard",
            &flutter::StandardMethodCodec::GetInstance());
    m_switch_guard_channel->SetMethodCallHandler(
            [this](const auto& call, auto result) { HandleSwitchGuard(call, std::move(result)); });

    m_cli = std::make_unique<CliProcess>(m_data_dir / L"logs" / L"client.log", MakeCallbacks(ClientChain::kLastHop));
    m_first_cli = std::make_unique<CliProcess>(
            m_data_dir / L"logs" / L"first-hop.log", MakeCallbacks(ClientChain::kFirstHop));
}

CliProcess& VpnPlugin::HopProcess(int hop) {
    return hop == ClientChain::kFirstHop ? *m_first_cli : *m_cli;
}

CliProcess::Callbacks VpnPlugin::MakeCallbacks(int hop) {
    const bool is_last = hop == ClientChain::kLastHop;
    CliProcess::Callbacks cb;
    cb.on_state = [this, hop, is_last](CliProcess::State state) {
        const uint64_t gen = m_session_generation.load();
        m_worker.Post([this, hop, is_last, state, gen]() {
            if (gen != m_session_generation.load()) return;
            if (m_chain && m_chain->active()) {
                m_chain->OnState(hop, state);
                return;
            }
            if (!is_last) return;
            if (state == CliProcess::State::kConnected || state == CliProcess::State::kDisconnected) {
                m_switch_guard.OnEngineConnectedOrGone();
            }
            // Same order as VpnManagerState (cli_output.h).
            NotifyStateChanged(static_cast<VpnManagerState>(state));
        });
    };
    cb.on_failure = [this, hop, is_last](std::string failure) {
        const uint64_t gen = m_session_generation.load();
        m_worker.Post([this, hop, is_last, failure = std::move(failure), gen]() mutable {
            if (gen != m_session_generation.load()) return;
            if (m_chain && m_chain->active()) {
                NotifyHopFailure(hop, failure);
            }
            if (is_last) {
                NotifyFailure(std::move(failure));
            }
        });
    };
    cb.on_diagnostic = [this, is_last](std::string diagnostic) {
        if (!is_last) return;
        const uint64_t gen = m_session_generation.load();
        m_worker.Post([this, diagnostic = std::move(diagnostic), gen]() mutable {
            if (gen != m_session_generation.load()) return;
            NotifyNetDiagnostic(std::move(diagnostic));
        });
    };
    cb.on_address = [this, hop, is_last](std::string address) {
        const uint64_t gen = m_session_generation.load();
        m_worker.Post([this, hop, is_last, address = std::move(address), gen]() mutable {
            if (gen != m_session_generation.load()) return;
            if (m_chain && m_chain->active() && !is_last) {
                m_chain->OnFirstHopAddress(address);
            }
            NotifyEndpointAddress(std::move(address));
        });
    };
    cb.on_p2p_address = [this, hop, is_last](std::string address) {
        const uint64_t gen = m_session_generation.load();
        m_worker.Post([this, hop, is_last, address = std::move(address), gen]() mutable {
            if (gen != m_session_generation.load()) return;
            if (m_chain && m_chain->active() && !is_last) {
                m_chain->OnFirstHopAddress(address);
            }
            NotifyP2pAddress(std::move(address));
        });
    };
    cb.on_exit = [this, hop, is_last]() {
        const uint64_t gen = m_session_generation.load();
        m_worker.Post([this, hop, is_last, gen]() {
            if (gen != m_session_generation.load()) return;
            if (m_chain && m_chain->active()) {
                m_chain->OnExit(hop);
                return;
            }
            if (!is_last) return;
            m_switch_guard.OnEngineConnectedOrGone();
            NotifyStateChanged(VpnManagerState::kDisconnected);
        });
    };
    return cb;
}

/**
 * "hold" {allowDns, timeoutMs} -> true once traffic is blocked, false if the
 * block could not be set; "release". See SwitchGuard.
 */
void VpnPlugin::HandleSwitchGuard(const flutter::MethodCall<flutter::EncodableValue>& call,
                                  std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
    using flutter::EncodableMap;
    using flutter::EncodableValue;

    if (call.method_name() == "release") {
        // Behind a hold that is still queued.
        m_worker.Post([this]() { m_switch_guard.Release(); });
        result->Success();
        return;
    }

    if (call.method_name() == "hold") {
        bool allow_dns = false;
        int32_t timeout_ms = 0;
        if (const auto* args = std::get_if<EncodableMap>(call.arguments())) {
            if (auto it = args->find(EncodableValue("allowDns")); it != args->end()) {
                if (const auto* value = std::get_if<bool>(&it->second)) allow_dns = *value;
            }
            if (auto it = args->find(EncodableValue("timeoutMs")); it != args->end()) {
                if (const auto* value = std::get_if<int32_t>(&it->second)) timeout_ms = *value;
            }
        }
        if (timeout_ms <= 0) {
            result->Error("bad_args", "timeoutMs is required");
            return;
        }
        std::shared_ptr<flutter::MethodResult<EncodableValue>> shared(std::move(result));
        m_worker.Post([this, shared, allow_dns, timeout_ms]() {
            auto error = m_switch_guard.Hold(
                    GetExeDir() / L"trusttunnel_client.exe", allow_dns, static_cast<DWORD>(timeout_ms));
            if (error) LogError("Switch guard: %s", error->c_str());
            m_dispatcher.RunOnUIThread([shared, held = !error]() { shared->Success(EncodableValue(held)); });
        });
        return;
    }

    result->NotImplemented();
}

/**
 * "relay" -> {port, token}; "probeTcp" {ip, port, timeoutMs} -> "ok" /
 * "timeout" / "refused" / "failed" (off the UI thread - it blocks).
 */
void VpnPlugin::HandlePhysicalNet(const flutter::MethodCall<flutter::EncodableValue>& call,
                                  std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
    using flutter::EncodableMap;
    using flutter::EncodableValue;

    if (call.method_name() == "relay") {
        int port = m_physical_net.RelayPort();
        if (port == 0) {
            result->Success();
            return;
        }
        result->Success(EncodableValue(EncodableMap{
                {EncodableValue("port"), EncodableValue(port)},
                {EncodableValue("token"), EncodableValue(m_physical_net.Token())},
        }));
        return;
    }

    if (call.method_name() == "probeTcp") {
        const auto* args = std::get_if<EncodableMap>(call.arguments());
        auto get = [args](const char* key) -> const EncodableValue* {
            if (args == nullptr) return nullptr;
            auto it = args->find(EncodableValue(key));
            return it == args->end() ? nullptr : &it->second;
        };
        const auto* ip = get("ip") ? std::get_if<std::string>(get("ip")) : nullptr;
        const auto* port = get("port") ? std::get_if<int32_t>(get("port")) : nullptr;
        const auto* timeout = get("timeoutMs") ? std::get_if<int32_t>(get("timeoutMs")) : nullptr;
        if (ip == nullptr || port == nullptr || timeout == nullptr) {
            result->Error("bad_args", "ip, port and timeoutMs are required");
            return;
        }
        std::shared_ptr<flutter::MethodResult<EncodableValue>> shared(std::move(result));
        std::thread([this, shared, ip = *ip, port = *port, timeout = *timeout]() {
            std::string outcome = PhysicalNet::ProbeTcp(ip, port, timeout);
            m_dispatcher.RunOnUIThread([shared, outcome]() { shared->Success(EncodableValue(outcome)); });
        }).detach();
        return;
    }

    if (call.method_name() == "fingerprint") {
        const auto gateway = PhysicalNet::FingerprintGateway();
        const auto servers = PhysicalNet::FingerprintDnsServers();
        flutter::EncodableList dns;
        for (const auto& server : servers) {
            dns.push_back(EncodableValue(server));
        }
        result->Success(EncodableValue(EncodableMap{
                {EncodableValue("gateway"), EncodableValue(gateway)},
                {EncodableValue("dns"), EncodableValue(dns)},
        }));
        return;
    }

    result->NotImplemented();
}

VpnPlugin::~VpnPlugin() {
    // Disconnect cleanly when the window closes; the job object would kill
    // the CLI anyway, but without restoring routes first.
    m_worker.Sync([this]() {
        ++m_session_generation;
        StopAllLocked();
        m_cli.reset();
        m_first_cli.reset();
    });
    // Drain any stale reader-thread tasks queued before Stop() joined them.
    m_worker.Sync([]() {});
}

void VpnPlugin::StopAllLocked() {
    if (m_chain) {
        m_chain->Stop();
        m_chain.reset();
    }
    if (m_cli) m_cli->Stop();
    if (m_first_cli) m_first_cli->Stop();
}

std::optional<std::string> VpnPlugin::StartHopProcess(
        int hop, const std::string& config, const std::string& log_level) {
    // Unique per start: the previous CLI deletes its own file when it
    // exits, which may be after this one is written.
    static uint64_t start_counter = 0;
    const std::wstring prefix = hop == ClientChain::kFirstHop ? L"first-hop-" : L"client-";
    std::filesystem::path config_path = m_data_dir /
            (prefix + std::to_wstring(GetCurrentProcessId()) + L"-" + std::to_wstring(++start_counter) + L".toml");
    {
        std::ofstream file(config_path, std::ios::binary | std::ios::trunc);
        file << config;
        if (!file) {
            return "Failed to write the VPN config";
        }
    }
    if (auto error = HopProcess(hop).Start(GetExeDir() / L"trusttunnel_client.exe", config_path, log_level)) {
        std::error_code ignored;
        std::filesystem::remove(config_path, ignored);
        return error;
    }
    return std::nullopt;
}

std::optional<FlutterError> VpnPlugin::Start(const std::string& config) {
    m_worker.Post([this, config = config]() {
        ++m_session_generation;
        // The previous CLI/chain ends here, so its exit doesn't count as the new one's.
        StopAllLocked();

        NotifyStateChanged(VpnManagerState::kConnecting);
        m_switch_guard.OnEngineStarting();
        if (auto error = StartHopProcess(ClientChain::kLastHop, config, cli_output::CliLogLevel(config))) {
            LogError("Failed to start trusttunnel_client: %s", error->c_str());
            m_switch_guard.Release();
            NotifyStateChanged(VpnManagerState::kDisconnected);
        }
    });

    return std::nullopt;
}

std::optional<FlutterError> VpnPlugin::StartChain(
        const std::string& first_config,
        const std::string& config,
        const flutter::EncodableList& first_hop_addresses) {
    std::vector<std::string> addresses;
    addresses.reserve(first_hop_addresses.size());
    for (const auto& item : first_hop_addresses) {
        if (const auto* s = std::get_if<std::string>(&item)) {
            addresses.push_back(*s);
        }
    }

    m_worker.Post([this, first_config = first_config, config = config, addresses = std::move(addresses)]() {
        ++m_session_generation;
        StopAllLocked();

        const int port = FreeLoopbackPort();
        if (port == 0) {
            LogError("Failed to start VPN chain: no free loopback port");
            m_switch_guard.Release();
            NotifyStateChanged(VpnManagerState::kDisconnected);
            return;
        }
        const auto proxy = LoopbackProxy::Create(port);
        const std::string log_level = MostVerboseLogLevel(
                cli_output::CliLogLevel(first_config), cli_output::CliLogLevel(config));
        const std::filesystem::path exe = GetExeDir() / L"trusttunnel_client.exe";

        ClientChain::Host host;
        host.start = [this, log_level](int hop, const std::string& text) {
            return StartHopProcess(hop, text, log_level);
        };
        host.stop = [this](int hop) { HopProcess(hop).Stop(); };
        host.guard = [this, exe](ClientChain::Guard guard, const std::vector<std::string>&)
                -> std::optional<std::string> {
            switch (guard) {
                case ClientChain::Guard::kLastStarts:
                    m_switch_guard.OnEngineStarting();
                    break;
                case ClientChain::Guard::kLastDied: {
                    auto error = m_switch_guard.Hold(exe, false, 30000);
                    if (error) LogError("Chain switch guard: %s", error->c_str());
                    m_switch_guard.OnEngineStarting();
                    break;
                }
                case ClientChain::Guard::kLastConnected:
                    m_switch_guard.OnEngineConnectedOrGone();
                    break;
                case ClientChain::Guard::kOver:
                    m_switch_guard.Release();
                    break;
            }
            return std::nullopt;
        };
        host.on_hop_state = [this](int hop, CliProcess::State state) {
            NotifyHopState(hop, static_cast<VpnManagerState>(state));
        };
        host.on_state = [this](CliProcess::State state) {
            NotifyStateChanged(static_cast<VpnManagerState>(state));
        };

        NotifyStateChanged(VpnManagerState::kConnecting);
        m_chain = std::make_unique<ClientChain>(std::move(host));
        if (auto error = m_chain->Start(first_config, config, addresses, proxy)) {
            LogError("Failed to start VPN chain: %s", error->c_str());
            m_chain.reset();
            m_switch_guard.Release();
            NotifyStateChanged(VpnManagerState::kDisconnected);
        }
    });

    return std::nullopt;
}

std::optional<FlutterError> VpnPlugin::Stop() {
    m_worker.Post([this]() {
        ++m_session_generation;
        StopAllLocked();
        NotifyStateChanged(VpnManagerState::kDisconnected);
    });

    return std::nullopt;
}

std::optional<FlutterError> VpnPlugin::UpdateConfiguration(
        const std::string* /*config*/) {
    return std::nullopt;
}

ErrorOr<VpnManagerState> VpnPlugin::GetCurrentState() {
    return ErrorOr<VpnManagerState>(m_current_state);
}

void VpnPlugin::NotifyStateChanged(VpnManagerState state) {
    m_dispatcher.RunOnUIThread([this, state]() {
        m_current_state = state;
        if (m_state_handler) {
            m_state_handler->SendEvent(
                    flutter::EncodableValue(static_cast<int64_t>(state)));
        }
    });
}

void VpnPlugin::NotifyFailure(std::string failure) {
    m_dispatcher.RunOnUIThread([this, failure = std::move(failure)]() {
        if (m_failure_handler) {
            m_failure_handler->SendEvent(flutter::EncodableValue(failure));
        }
    });
}

void VpnPlugin::NotifyNetDiagnostic(std::string diagnostic) {
    m_dispatcher.RunOnUIThread([this, diagnostic = std::move(diagnostic)]() {
        if (m_diagnostic_handler) {
            m_diagnostic_handler->SendEvent(flutter::EncodableValue(diagnostic));
        }
    });
}

void VpnPlugin::NotifyEndpointAddress(std::string address) {
    m_dispatcher.RunOnUIThread([this, address = std::move(address)]() {
        if (m_address_handler) {
            m_address_handler->SendEvent(flutter::EncodableValue(address));
        }
    });
}

void VpnPlugin::NotifyP2pAddress(std::string address) {
    m_dispatcher.RunOnUIThread([this, address = std::move(address)]() {
        if (m_p2p_address_handler) {
            m_p2p_address_handler->SendEvent(flutter::EncodableValue(address));
        }
    });
}

void VpnPlugin::NotifyHopState(int hop, VpnManagerState state) {
    m_dispatcher.RunOnUIThread([this, hop, state]() {
        if (m_hop_handler) {
            m_hop_handler->SendEvent(flutter::EncodableValue(flutter::EncodableMap{
                    {flutter::EncodableValue("hop"), flutter::EncodableValue(static_cast<int64_t>(hop))},
                    {flutter::EncodableValue("state"), flutter::EncodableValue(static_cast<int64_t>(state))},
            }));
        }
    });
}

void VpnPlugin::NotifyHopFailure(int hop, std::string failure) {
    m_dispatcher.RunOnUIThread([this, hop, failure = std::move(failure)]() {
        if (m_hop_handler) {
            m_hop_handler->SendEvent(flutter::EncodableValue(flutter::EncodableMap{
                    {flutter::EncodableValue("hop"), flutter::EncodableValue(static_cast<int64_t>(hop))},
                    {flutter::EncodableValue("failure"), flutter::EncodableValue(failure)},
            }));
        }
    });
}

ErrorOr<flutter::EncodableList> VpnPlugin::ExportLogs() {
    // Unique temp export dir per call; the caller owns cleanup.
    std::filesystem::path export_dir =
            std::filesystem::temp_directory_path() /
            (L"cattunnel_windows_logs_" + std::to_wstring(GetTickCount64()));
    std::error_code ec;
    std::filesystem::create_directories(export_dir, ec);

    flutter::EncodableList result;
    for (CliProcess* proc : {m_first_cli.get(), m_cli.get()}) {
        if (proc == nullptr) continue;
        for (const auto& log : proc->LogFiles()) {
            std::filesystem::path target = export_dir / log.filename();
            if (!std::filesystem::copy_file(log, target, std::filesystem::copy_options::overwrite_existing, ec)) {
                continue;
            }
            // Dart strings are UTF-8; transcode the native wide path.
            std::u8string u8 = target.u8string();
            result.push_back(flutter::EncodableValue(std::string(u8.begin(), u8.end())));
        }
    }
    return ErrorOr<flutter::EncodableList>(result);
}

std::optional<FlutterError> VpnPlugin::ClearLogs() {
    if (m_cli) m_cli->ClearLogs();
    if (m_first_cli) m_first_cli->ClearLogs();
    return std::nullopt;
}

ErrorOr<std::optional<AppProxyInfo>> VpnPlugin::GetAppProxyInfo() {
    if (m_current_state != VpnManagerState::kConnected) {
        return ErrorOr<std::optional<AppProxyInfo>>(std::nullopt);
    }
    auto proxy = m_cli->GetAppProxyInfo();
    if (!proxy) {
        return ErrorOr<std::optional<AppProxyInfo>>(std::nullopt);
    }
    return ErrorOr<std::optional<AppProxyInfo>>(
            AppProxyInfo(proxy->host, static_cast<int64_t>(proxy->port), proxy->username, proxy->password));
}

}  // namespace vpn_plugin
