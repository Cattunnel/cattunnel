#pragma once

#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#include <windows.h>

#include <atomic>
#include <filesystem>
#include <mutex>
#include <optional>
#include <string>

namespace vpn_plugin {

/**
 * The kill switch of the CLI lives in its process, and a server switch stops
 * that process before starting the next one. This guard keeps traffic
 * blocked in between.
 *
 * The filters belong to a dynamic WFP session: Windows removes them when the
 * app exits or crashes. They are also removed after the timeout.
 *
 * Allowed while held: the CLI itself, loopback, the local network, DHCP. DNS
 * (port 53) is blocked even to the router, unless [allow_dns].
 */
class SwitchGuard {
public:
    SwitchGuard();
    ~SwitchGuard();

    SwitchGuard(const SwitchGuard&) = delete;
    SwitchGuard& operator=(const SwitchGuard&) = delete;

    /**
     * Blocks traffic until Release or [timeout_ms]. While held, only the
     * timeout starts over.
     * @return Empty on success, otherwise a message for the log.
     */
    std::optional<std::string> Hold(const std::filesystem::path& engine_exe, bool allow_dns, DWORD timeout_ms);

    void Release();

    /** The next CLI is about to start: its states may release the guard. */
    void OnEngineStarting() { m_engine_started = true; }

    /** Any thread: the CLI is connected (its own block is up) or has exited. */
    void OnEngineConnectedOrGone();

private:
    static void CALLBACK OnTimer(PTP_CALLBACK_INSTANCE, void* context, PTP_TIMER);

    std::mutex m_mutex;
    HANDLE m_engine = nullptr;
    PTP_TIMER m_timer = nullptr;
    std::atomic<bool> m_engine_started{false};
};

}  // namespace vpn_plugin
