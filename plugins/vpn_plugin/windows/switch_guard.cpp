#include "switch_guard.h"

#include <initguid.h>

#include <fwpmu.h>
#include <objbase.h>

#include <vector>

namespace vpn_plugin {

namespace {

constexpr UINT8 kBlockWeight = 1;
constexpr UINT8 kLocalWeight = 8;
constexpr UINT8 kDnsWeight = 10;
constexpr UINT8 kAlwaysAllowedWeight = 15;

constexpr UINT16 kDnsPort = 53;
constexpr UINT8 kUdpProtocol = 17;

std::string ErrorText(const char* what, DWORD error) { return std::string(what) + " failed, error " + std::to_string(error); }

FWPM_FILTER_CONDITION0 PortCondition(const GUID& field, UINT16 port) {
    FWPM_FILTER_CONDITION0 condition = {};
    condition.fieldKey = field;
    condition.matchType = FWP_MATCH_EQUAL;
    condition.conditionValue.type = FWP_UINT16;
    condition.conditionValue.uint16 = port;
    return condition;
}

/** Adds one filter; conditions on the same field are alternatives. */
DWORD AddFilter(HANDLE engine, const GUID& sublayer, const GUID& layer, UINT8 weight, FWP_ACTION_TYPE action,
        std::vector<FWPM_FILTER_CONDITION0> conditions = {}) {
    std::wstring name = L"CatTunnel server switch";
    FWPM_FILTER0 filter = {};
    filter.displayData.name = name.data();
    filter.layerKey = layer;
    filter.subLayerKey = sublayer;
    filter.weight.type = FWP_UINT8;
    filter.weight.uint8 = weight;
    filter.action.type = action;
    filter.numFilterConditions = static_cast<UINT32>(conditions.size());
    filter.filterCondition = conditions.empty() ? nullptr : conditions.data();
    return FwpmFilterAdd0(engine, &filter, nullptr, nullptr);
}

DWORD AddLayer(HANDLE engine, const GUID& sublayer, const GUID& layer, bool v6, FWP_BYTE_BLOB* engine_app_id,
        bool allow_dns) {
    DWORD error = AddFilter(engine, sublayer, layer, kBlockWeight, FWP_ACTION_BLOCK);
    if (error != ERROR_SUCCESS) return error;

    FWPM_FILTER_CONDITION0 app = {};
    app.fieldKey = FWPM_CONDITION_ALE_APP_ID;
    app.matchType = FWP_MATCH_EQUAL;
    app.conditionValue.type = FWP_BYTE_BLOB_TYPE;
    app.conditionValue.byteBlob = engine_app_id;
    error = AddFilter(engine, sublayer, layer, kAlwaysAllowedWeight, FWP_ACTION_PERMIT, {app});
    if (error != ERROR_SUCCESS) return error;

    FWPM_FILTER_CONDITION0 loopback = {};
    loopback.fieldKey = FWPM_CONDITION_FLAGS;
    loopback.matchType = FWP_MATCH_FLAGS_ALL_SET;
    loopback.conditionValue.type = FWP_UINT32;
    loopback.conditionValue.uint32 = FWP_CONDITION_FLAG_IS_LOOPBACK;
    error = AddFilter(engine, sublayer, layer, kAlwaysAllowedWeight, FWP_ACTION_PERMIT, {loopback});
    if (error != ERROR_SUCCESS) return error;

    error = AddFilter(engine, sublayer, layer, kDnsWeight, allow_dns ? FWP_ACTION_PERMIT : FWP_ACTION_BLOCK,
            {PortCondition(FWPM_CONDITION_IP_REMOTE_PORT, kDnsPort)});
    if (error != ERROR_SUCCESS) return error;

    FWPM_FILTER_CONDITION0 udp = {};
    udp.fieldKey = FWPM_CONDITION_IP_PROTOCOL;
    udp.matchType = FWP_MATCH_EQUAL;
    udp.conditionValue.type = FWP_UINT8;
    udp.conditionValue.uint8 = kUdpProtocol;
    // DHCP: client and server ports, v4 and v6.
    error = AddFilter(engine, sublayer, layer, kLocalWeight, FWP_ACTION_PERMIT,
            {udp, PortCondition(FWPM_CONDITION_IP_LOCAL_PORT, v6 ? 546 : 68),
                    PortCondition(FWPM_CONDITION_IP_REMOTE_PORT, v6 ? 547 : 67)});
    if (error != ERROR_SUCCESS) return error;

    std::vector<FWPM_FILTER_CONDITION0> local;
    FWPM_FILTER_CONDITION0 remote = {};
    remote.fieldKey = FWPM_CONDITION_IP_REMOTE_ADDRESS;
    remote.matchType = FWP_MATCH_EQUAL;
    if (v6) {
        // Link-local, unique local, multicast.
        static FWP_V6_ADDR_AND_MASK ranges[] = {{{0xfe, 0x80}, 10}, {{0xfc}, 7}, {{0xff}, 8}};
        for (auto& range : ranges) {
            remote.conditionValue.type = FWP_V6_ADDR_MASK;
            remote.conditionValue.v6AddrMask = &range;
            local.push_back(remote);
        }
    } else {
        // Private, link-local, multicast, broadcast; host byte order.
        static FWP_V4_ADDR_AND_MASK ranges[] = {{0x0A000000, 0xFF000000}, {0xAC100000, 0xFFF00000},
                {0xC0A80000, 0xFFFF0000}, {0xA9FE0000, 0xFFFF0000}, {0xE0000000, 0xF0000000},
                {0xFFFFFFFF, 0xFFFFFFFF}};
        for (auto& range : ranges) {
            remote.conditionValue.type = FWP_V4_ADDR_MASK;
            remote.conditionValue.v4AddrMask = &range;
            local.push_back(remote);
        }
    }
    return AddFilter(engine, sublayer, layer, kLocalWeight, FWP_ACTION_PERMIT, std::move(local));
}

DWORD AddAll(HANDLE engine, FWP_BYTE_BLOB* engine_app_id, bool allow_dns) {
    std::wstring name = L"CatTunnel server switch";
    FWPM_SUBLAYER0 sublayer = {};
    if (FAILED(CoCreateGuid(&sublayer.subLayerKey))) return ERROR_GEN_FAILURE;
    sublayer.displayData.name = name.data();
    sublayer.weight = 0xFFFF;
    DWORD error = FwpmSubLayerAdd0(engine, &sublayer, nullptr);
    if (error != ERROR_SUCCESS) return error;

    const struct {
        const GUID& key;
        bool v6;
    } layers[] = {
            {FWPM_LAYER_ALE_AUTH_CONNECT_V4, false},
            {FWPM_LAYER_ALE_AUTH_RECV_ACCEPT_V4, false},
            {FWPM_LAYER_ALE_AUTH_CONNECT_V6, true},
            {FWPM_LAYER_ALE_AUTH_RECV_ACCEPT_V6, true},
    };
    for (const auto& layer : layers) {
        error = AddLayer(engine, sublayer.subLayerKey, layer.key, layer.v6, engine_app_id, allow_dns);
        if (error != ERROR_SUCCESS) return error;
    }
    return ERROR_SUCCESS;
}

}  // namespace

SwitchGuard::SwitchGuard() { m_timer = CreateThreadpoolTimer(&SwitchGuard::OnTimer, this, nullptr); }

SwitchGuard::~SwitchGuard() {
    if (m_timer != nullptr) {
        SetThreadpoolTimer(m_timer, nullptr, 0, 0);
        WaitForThreadpoolTimerCallbacks(m_timer, TRUE);
        CloseThreadpoolTimer(m_timer);
        m_timer = nullptr;
    }
    Release();
}

std::optional<std::string> SwitchGuard::Hold(
        const std::filesystem::path& engine_exe, bool allow_dns, DWORD timeout_ms) {
    std::lock_guard lock(m_mutex);
    // Without the timer a failed switch could leave the PC offline.
    if (m_timer == nullptr) return "no timer";

    if (m_engine == nullptr) {
        FWPM_SESSION0 session = {};
        session.flags = FWPM_SESSION_FLAG_DYNAMIC;
        session.txnWaitTimeoutInMSec = 2000;
        HANDLE engine = nullptr;
        DWORD error = FwpmEngineOpen0(nullptr, RPC_C_AUTHN_WINNT, nullptr, &session, &engine);
        if (error != ERROR_SUCCESS) return ErrorText("FwpmEngineOpen0", error);

        FWP_BYTE_BLOB* app_id = nullptr;
        error = FwpmGetAppIdFromFileName0(engine_exe.c_str(), &app_id);
        if (error == ERROR_SUCCESS) error = FwpmTransactionBegin0(engine, 0);
        if (error == ERROR_SUCCESS) {
            error = AddAll(engine, app_id, allow_dns);
            if (error == ERROR_SUCCESS) {
                error = FwpmTransactionCommit0(engine);
            } else {
                FwpmTransactionAbort0(engine);
            }
        }
        if (app_id != nullptr) FwpmFreeMemory0(reinterpret_cast<void**>(&app_id));
        if (error != ERROR_SUCCESS) {
            FwpmEngineClose0(engine);
            return ErrorText("switch guard filters", error);
        }
        m_engine = engine;
    }

    m_engine_started = false;
    ULARGE_INTEGER due;
    due.QuadPart = static_cast<ULONGLONG>(-(static_cast<LONGLONG>(timeout_ms) * 10000));
    FILETIME due_time = {due.LowPart, due.HighPart};
    SetThreadpoolTimer(m_timer, &due_time, 0, 0);
    return std::nullopt;
}

void SwitchGuard::Release() {
    std::lock_guard lock(m_mutex);
    if (m_timer != nullptr) SetThreadpoolTimer(m_timer, nullptr, 0, 0);
    if (m_engine == nullptr) return;
    // A dynamic session takes its filters with it.
    FwpmEngineClose0(m_engine);
    m_engine = nullptr;
}

void SwitchGuard::OnEngineConnectedOrGone() {
    // The previous CLI reports its exit here too, before the next one starts.
    if (m_engine_started) Release();
}

void CALLBACK SwitchGuard::OnTimer(PTP_CALLBACK_INSTANCE, void* context, PTP_TIMER) {
    static_cast<SwitchGuard*>(context)->Release();
}

}  // namespace vpn_plugin
