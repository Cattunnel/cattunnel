cmake_minimum_required(VERSION 3.14)
project(runner LANGUAGES CXX)

# Define the application target. To change its name, change BINARY_NAME in the
# top-level CMakeLists.txt, not the value here, or `flutter run` will no longer
# work.
#
# Any new source files that you add to the application should be added here.
add_executable(${BINARY_NAME} WIN32
  "flutter_window.cpp"
  "main.cpp"
  "utils.cpp"
  "win32_window.cpp"
  "${FLUTTER_MANAGED_DIR}/generated_plugin_registrant.cc"
  "Runner.rc"
  "runner.exe.manifest"
)

# Apply the standard set of build settings. This can be removed for applications
# that need different build settings.
apply_standard_settings(${BINARY_NAME})

# Add preprocessor definitions for the build version.
# Flutter's Windows tool parses only x.y.z[+build] and falls back to 1.0.0 for a four-part
# version such as 1.5.9.5. The app reads its version and build from ProductVersion
# ("version+build", see the update check), so the release script passes both here.
if(DEFINED ENV{CATTUNNEL_VERSION} AND DEFINED ENV{CATTUNNEL_BUILD})
  set(FLUTTER_VERSION "$ENV{CATTUNNEL_VERSION}+$ENV{CATTUNNEL_BUILD}")
  string(REPLACE "." ";" CATTUNNEL_VERSION_PARTS "$ENV{CATTUNNEL_VERSION}")
  list(GET CATTUNNEL_VERSION_PARTS 0 FLUTTER_VERSION_MAJOR)
  list(GET CATTUNNEL_VERSION_PARTS 1 FLUTTER_VERSION_MINOR)
  list(GET CATTUNNEL_VERSION_PARTS 2 FLUTTER_VERSION_PATCH)
  set(FLUTTER_VERSION_BUILD "$ENV{CATTUNNEL_BUILD}")
endif()
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION=\"${FLUTTER_VERSION}\"")
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION_MAJOR=${FLUTTER_VERSION_MAJOR}")
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION_MINOR=${FLUTTER_VERSION_MINOR}")
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION_PATCH=${FLUTTER_VERSION_PATCH}")
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION_BUILD=${FLUTTER_VERSION_BUILD}")

# Disable Windows macros that collide with C++ standard library functions.
target_compile_definitions(${BINARY_NAME} PRIVATE "NOMINMAX")

# Add dependency libraries and include directories. Add any application-specific
# dependencies here.
target_link_libraries(${BINARY_NAME} PRIVATE flutter flutter_wrapper_app)
target_link_libraries(${BINARY_NAME} PRIVATE "dwmapi.lib" "shlwapi.lib")

# The VPN engine (trusttunnel_client.exe + wintun) needs administrator rights
# and runs as a child of CatTunnel, so UAC asks when CatTunnel starts. Set
# through the linker, not runner.exe.manifest: the linker adds its own
# asInvoker entry, and the two would clash when the manifests are merged.
target_link_options(${BINARY_NAME} PRIVATE "/MANIFESTUAC:level='requireAdministrator' uiAccess='false'")
target_include_directories(${BINARY_NAME} PRIVATE "${CMAKE_SOURCE_DIR}")

# Run the Flutter tool portions of the build. This must not be removed.
add_dependencies(${BINARY_NAME} flutter_assemble)
