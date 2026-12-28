#pragma once

#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif

#include <flutter/event_channel.h>
#include <flutter/method_channel.h>
#include <flutter/plugin_registrar_windows.h>
#include <flutter/standard_method_codec.h>

#include <atomic>
#include <filesystem>
#include <memory>
#include <mutex>
#include <optional>
#include <queue>
#include <string>
#include <vector>

#include "background_worker.h"
#include "cli_process.h"
#include "client_chain.h"
#include "physical_net.h"
#include "runner/platform_api.g.h"
#include "switch_guard.h"
#include "ui_thread_dispatcher.h"

namespace vpn_plugin {

class VpnEventStreamHandler
    : public flutter::StreamHandler<flutter::EncodableValue> {
public:
    explicit VpnEventStreamHandler(bool queue_when_unsubscribed = true)
        : m_queue_when_unsubscribed(queue_when_unsubscribed) {}
    virtual ~VpnEventStreamHandler() = default;

    /**
     * Send an event to the Flutter side via the event channel.
     * If no listener is active, the event is queued and delivered on the next listen.
     * @param event The event value to send.
     */
    void SendEvent(const flutter::EncodableValue& event);

protected:
    std::unique_ptr<flutter::StreamHandlerError<flutter::EncodableValue>>
    OnListenInternal(
            const flutter::EncodableValue* arguments,
            std::unique_ptr<flutter::EventSink<flutter::EncodableValue>>&& events)
            override;

    std::unique_ptr<flutter::StreamHandlerError<flutter::EncodableValue>>
    OnCancelInternal(const flutter::EncodableValue* arguments) override;

private:
    bool m_queue_when_unsubscribed = true;
    std::mutex m_mutex;
    std::unique_ptr<flutter::EventSink<flutter::EncodableValue>> m_sink;
    std::queue<flutter::EncodableValue> m_event_queue;
};

/**
 * Windows VPN: runs the public TrustTunnel CLI client (trusttunnel_client.exe
 * next to the app, version from ENGINE_VERSION) with the config the Dart
 * side encodes - the same TOML the CLI reads. See CliProcess.
 *
 * The CLI needs administrator rights (wintun), so CatTunnel.exe asks for
 * them in its manifest.
 */
class VpnPlugin : public flutter::Plugin, public IVpnManager {
public:
    static void RegisterWithRegistrar(
            flutter::PluginRegistrarWindows* registrar);

    VpnPlugin(flutter::PluginRegistrarWindows* registrar);
    ~VpnPlugin() override;

    VpnPlugin(const VpnPlugin&) = delete;
    VpnPlugin& operator=(const VpnPlugin&) = delete;

    /** Writes [config] to a private file and (re)starts the CLI with it. */
    std::optional<FlutterError> Start(const std::string& config) override;

    /** Starts a two-hop chain of two CLI processes using ClientChain. */
    std::optional<FlutterError> StartChain(
            const std::string& first_config,
            const std::string& config,
            const flutter::EncodableList& first_hop_addresses) override;

    /** Stops the CLI (Ctrl+C, then terminate). */
    std::optional<FlutterError> Stop() override;

    /** No-op on Windows: configuration is passed via Start(). */
    std::optional<FlutterError> UpdateConfiguration(
            const std::string* config) override;

    ErrorOr<VpnManagerState> GetCurrentState() override;

    /** Copies the CLI log files into a new temp directory, returns their paths. */
    ErrorOr<flutter::EncodableList> ExportLogs() override;

    std::optional<FlutterError> ClearLogs() override;

    ErrorOr<std::optional<AppProxyInfo>> GetAppProxyInfo() override;

private:
    /** Any thread: forwards a CLI state to Dart on the UI thread. */
    void NotifyStateChanged(VpnManagerState state);

    /** Any thread: forwards an engine failure tag to Dart on the UI thread. */
    void NotifyFailure(std::string failure);

    /** Any thread: forwards the engine's verdict to Dart on the UI thread. */
    void NotifyNetDiagnostic(std::string diagnostic);

    /** Any thread: forwards the verified address of the server to Dart on the UI thread. */
    void NotifyEndpointAddress(std::string address);

    /** Any thread: forwards the home P2P address to Dart on the UI thread (never logged). */
    void NotifyP2pAddress(std::string address);

    /** Any thread: forwards a per-hop state change to Dart on the UI thread. */
    void NotifyHopState(int hop, VpnManagerState state);

    /** Any thread: forwards a per-hop failure tag to Dart on the UI thread. */
    void NotifyHopFailure(int hop, std::string failure);

    /** Worker thread: constructs CliProcess callbacks bound to [hop]. */
    CliProcess::Callbacks MakeCallbacks(int hop);

    /** Worker thread: writes [config] to a private file and starts [hop]'s CLI. */
    std::optional<std::string> StartHopProcess(int hop, const std::string& config, const std::string& log_level);

    /** Worker thread: stops any active chain and both CLI processes. */
    void StopAllLocked();

    CliProcess& HopProcess(int hop);

    flutter::PluginRegistrarWindows* m_registrar;
    UIThreadDispatcher m_dispatcher;
    BackgroundWorker m_worker;

    std::unique_ptr<flutter::EventChannel<flutter::EncodableValue>>
            m_state_channel;
    // The CLI has no per-connection query log; the channel exists because
    // the Dart side subscribes to it on every platform.
    std::unique_ptr<flutter::EventChannel<flutter::EncodableValue>>
            m_query_log_channel;
    // Why the server couldn't be reached (`[failure=...]`).
    std::unique_ptr<flutter::EventChannel<flutter::EncodableValue>>
            m_failure_channel;
    // What the engine saw in the last session to the endpoint.
    std::unique_ptr<flutter::EventChannel<flutter::EncodableValue>>
            m_diagnostic_channel;
    // Where the server given by name was reached with the right certificate.
    std::unique_ptr<flutter::EventChannel<flutter::EncodableValue>>
            m_address_channel;
    // Where the home server (P2P) answered; never logged.
    std::unique_ptr<flutter::EventChannel<flutter::EncodableValue>>
            m_p2p_address_channel;
    // Per-hop states and failures of a two-hop chain.
    std::unique_ptr<flutter::EventChannel<flutter::EncodableValue>>
            m_hop_channel;

    VpnEventStreamHandler* m_state_handler = nullptr;
    VpnEventStreamHandler* m_failure_handler = nullptr;
    VpnEventStreamHandler* m_diagnostic_handler = nullptr;
    VpnEventStreamHandler* m_address_handler = nullptr;
    VpnEventStreamHandler* m_p2p_address_handler = nullptr;
    VpnEventStreamHandler* m_hop_handler = nullptr;

    std::filesystem::path m_data_dir;
    // Declared before m_cli/m_first_cli: the CLI reader threads use it until joined.
    SwitchGuard m_switch_guard;
    std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> m_switch_guard_channel;
    void HandleSwitchGuard(const flutter::MethodCall<flutter::EncodableValue>& call,
                           std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result);

    std::atomic<uint64_t> m_session_generation{0};
    std::unique_ptr<CliProcess> m_cli;        // single client or hop 2 (with TUN)
    std::unique_ptr<CliProcess> m_first_cli;  // hop 1 of a chain (no TUN)
    std::unique_ptr<ClientChain> m_chain;

    // cattunnel/physical_net: diagnostics and latency tests over the physical
    // adapter while the tunnel is up (see PhysicalNet).
    PhysicalNet m_physical_net;
    std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> m_physical_net_channel;
    void HandlePhysicalNet(const flutter::MethodCall<flutter::EncodableValue>& call,
                           std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result);

    VpnManagerState m_current_state = VpnManagerState::kDisconnected;
};

}  // namespace vpn_plugin
