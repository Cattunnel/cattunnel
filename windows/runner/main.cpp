#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>
#include <shellapi.h>
#include <shlwapi.h>

#include <algorithm>
#include <cstddef>
#include <cwchar>
#include <string>
#include <vector>

#include "flutter_window.h"
#include "utils.h"

namespace {

constexpr const wchar_t kWindowTitle[] = L"CatTunnel";
constexpr const wchar_t kSingleInstanceMutexName[] =
    L"Local\\CatTunnel.SingleInstance";
// Must match APPLINK_MSG_ID in app_links 7.0.0 (windows/app_links_plugin.h).
// Send WM_COPYDATA directly instead of SendAppLink(hwnd) because app_links
// rejects Windows drive paths (e.g. C:\...\key.cattunnel) and its SendAppLink
// computes cbData with sizeof(wchar_t) for a UTF-8 std::string.
constexpr ULONG_PTR kAppLinksMsgId = WM_USER + 2;
constexpr std::size_t kMaxForwardedLinkBytes = 64 * 1024;

bool HasPrefixIgnoreCase(const std::wstring& value, const wchar_t* prefix) {
  const std::size_t prefix_len = std::wcslen(prefix);
  return value.size() >= prefix_len &&
         _wcsnicmp(value.c_str(), prefix, prefix_len) == 0;
}

bool HasSuffixIgnoreCase(const std::wstring& value, const wchar_t* suffix) {
  const std::size_t suffix_len = std::wcslen(suffix);
  return value.size() >= suffix_len &&
         _wcsicmp(value.c_str() + (value.size() - suffix_len), suffix) == 0;
}

std::wstring FilePathToFileUri(const std::wstring& path) {
  const DWORD full_len = ::GetFullPathNameW(path.c_str(), 0, nullptr, nullptr);
  if (full_len == 0) {
    return std::wstring();
  }
  std::wstring full_path(full_len, L'\0');
  const DWORD written =
      ::GetFullPathNameW(path.c_str(), full_len, full_path.data(), nullptr);
  if (written == 0 || written >= full_len) {
    return std::wstring();
  }
  full_path.resize(written);

  DWORD url_len = static_cast<DWORD>(
      (std::max)(static_cast<std::size_t>(2084), full_path.size() * 3 + 32));
  std::wstring url(url_len, L'\0');
  HRESULT hr = ::UrlCreateFromPathW(full_path.c_str(), url.data(), &url_len, 0);
  if (hr == E_POINTER) {
    url.resize(url_len + 1);
    hr = ::UrlCreateFromPathW(full_path.c_str(), url.data(), &url_len, 0);
  }
  if (FAILED(hr)) {
    return std::wstring();
  }
  url.resize(url_len);
  return url;
}

std::string BuildForwardableLinkFromCommandLine() {
  int argc = 0;
  wchar_t** argv = ::CommandLineToArgvW(::GetCommandLineW(), &argc);
  if (argv == nullptr) {
    return std::string();
  }
  std::wstring arg;
  if (argc == 2 && argv[1] != nullptr) {
    arg = argv[1];
  }
  ::LocalFree(argv);

  if (arg.empty()) {
    return std::string();
  }
  if (HasPrefixIgnoreCase(arg, L"cattunnel://") ||
      HasPrefixIgnoreCase(arg, L"tt://") ||
      HasPrefixIgnoreCase(arg, L"file://")) {
    return Utf8FromUtf16(arg.c_str());
  }
  if (HasSuffixIgnoreCase(arg, L".cattunnel")) {
    const std::wstring file_uri = FilePathToFileUri(arg);
    if (!file_uri.empty()) {
      return Utf8FromUtf16(file_uri.c_str());
    }
  }
  return std::string();
}

void ForwardToExistingInstance() {
  HWND existing_hwnd = nullptr;
  for (int attempt = 0; attempt < 20; ++attempt) {
    existing_hwnd =
        ::FindWindowW(Win32Window::kWindowClassName, kWindowTitle);
    if (existing_hwnd != nullptr) {
      break;
    }
    ::Sleep(100);
  }
  if (existing_hwnd == nullptr) {
    return;
  }

  DWORD target_pid = 0;
  ::GetWindowThreadProcessId(existing_hwnd, &target_pid);
  if (target_pid != 0) {
    ::AllowSetForegroundWindow(target_pid);
  }
  if (::IsIconic(existing_hwnd)) {
    ::ShowWindow(existing_hwnd, SW_RESTORE);
  } else {
    ::ShowWindow(existing_hwnd, SW_SHOW);
  }
  ::SetForegroundWindow(existing_hwnd);

  const std::string utf8_link = BuildForwardableLinkFromCommandLine();
  if (!utf8_link.empty() && utf8_link.size() < kMaxForwardedLinkBytes) {
    COPYDATASTRUCT cds{};
    cds.dwData = kAppLinksMsgId;
    cds.cbData = static_cast<DWORD>(utf8_link.size() + 1);
    cds.lpData = const_cast<char*>(utf8_link.c_str());
    DWORD_PTR result = 0;
    ::SendMessageTimeoutW(existing_hwnd, WM_COPYDATA,
                          reinterpret_cast<WPARAM>(existing_hwnd),
                          reinterpret_cast<LPARAM>(&cds),
                          SMTO_ABORTIFHUNG, 5000, &result);
  }
}

}  // namespace

// `cattunnel.exe --send-ctrl-c <pid>`: used by vpn_plugin (CliProcess) to stop
// trusttunnel_client cleanly. Sending Ctrl+C means attaching to the client's
// console, and whoever is attached receives the event too - so a throwaway
// process does it instead of the app, which would be closed by it.
static bool RunSendCtrlCHelper(int* exit_code) {
  int argc = 0;
  wchar_t** argv = ::CommandLineToArgvW(::GetCommandLineW(), &argc);
  if (argv == nullptr) {
    return false;
  }
  const bool is_helper = argc == 3 && wcscmp(argv[1], L"--send-ctrl-c") == 0;
  if (is_helper) {
    const DWORD pid = static_cast<DWORD>(wcstoul(argv[2], nullptr, 10));
    *exit_code = 1;
    ::FreeConsole();
    if (pid != 0 && ::AttachConsole(pid)) {
      ::SetConsoleCtrlHandler(nullptr, TRUE);
      *exit_code = ::GenerateConsoleCtrlEvent(CTRL_C_EVENT, 0) ? 0 : 1;
      ::FreeConsole();
    }
  }
  ::LocalFree(argv);
  return is_helper;
}

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  int helper_exit_code = 0;
  if (RunSendCtrlCHelper(&helper_exit_code)) {
    return helper_exit_code;
  }

  HANDLE single_instance_mutex =
      ::CreateMutexW(nullptr, FALSE, kSingleInstanceMutexName);
  if (single_instance_mutex != nullptr &&
      ::GetLastError() == ERROR_ALREADY_EXISTS) {
    ForwardToExistingInstance();
    ::CloseHandle(single_instance_mutex);
    return EXIT_SUCCESS;
  }

  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  flutter::DartProject project(L"data");

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project);
  // 16:10, centered in the primary work area (logical px, like Create()).
  Win32Window::Size size(1120, 700);
  RECT work = {};
  SystemParametersInfoW(SPI_GETWORKAREA, 0, &work, 0);
  const double scale = GetDpiForSystem() / 96.0;
  const int work_width = static_cast<int>((work.right - work.left) / scale);
  const int work_height = static_cast<int>((work.bottom - work.top) / scale);
  if (work_width > 0 && work_height > 0) {
    size = Win32Window::Size((std::min)(size.width, static_cast<unsigned int>(work_width * 9 / 10)),
                             (std::min)(size.height, static_cast<unsigned int>(work_height * 9 / 10)));
  }
  Win32Window::Point origin(
      static_cast<unsigned int>((std::max)(0, static_cast<int>(work.left / scale) + (work_width - static_cast<int>(size.width)) / 2)),
      static_cast<unsigned int>((std::max)(0, static_cast<int>(work.top / scale) + (work_height - static_cast<int>(size.height)) / 2)));
  if (!window.Create(kWindowTitle, origin, size)) {
    if (single_instance_mutex != nullptr) {
      ::CloseHandle(single_instance_mutex);
    }
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  ::CoUninitialize();
  if (single_instance_mutex != nullptr) {
    ::CloseHandle(single_instance_mutex);
  }
  return EXIT_SUCCESS;
}
