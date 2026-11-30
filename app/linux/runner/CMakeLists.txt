cmake_minimum_required(VERSION 3.13)
project(runner LANGUAGES CXX)

# Define the application target. To change its name, change BINARY_NAME in the
# top-level CMakeLists.txt, not the value here, or `flutter run` will no longer
# work.
#
# Any new source files that you add to the application should be added here.
add_executable(${BINARY_NAME}
  "main.cc"
  "my_application.cc"
  "fractional_scale.cc"
  "${FLUTTER_MANAGED_DIR}/generated_plugin_registrant.cc"
)

# Apply the standard set of build settings. This can be removed for applications
# that need different build settings.
apply_standard_settings(${BINARY_NAME})

# Add preprocessor definitions for the application ID.
add_definitions(-DAPPLICATION_ID="${APPLICATION_ID}")

# Add dependency libraries. Add any application-specific dependencies here.
target_link_libraries(${BINARY_NAME} PRIVATE flutter)
target_link_libraries(${BINARY_NAME} PRIVATE PkgConfig::GTK)

target_include_directories(${BINARY_NAME} PRIVATE "${CMAKE_SOURCE_DIR}")

# Fractional scale of the screen on Wayland (see fractional_scale.h).
#
# The code of the two Wayland protocols described in protocols/ is generated
# here by wayland-scanner.
enable_language(C)
find_program(WAYLAND_SCANNER wayland-scanner)
if(NOT WAYLAND_SCANNER)
  message(FATAL_ERROR
    "wayland-scanner est introuvable (paquet libwayland-bin ou wayland-devel).")
endif()
pkg_check_modules(WAYLAND_SCALE REQUIRED IMPORTED_TARGET
  wayland-client wayland-egl epoxy)

set(PROTOCOLS_DIR "${CMAKE_CURRENT_SOURCE_DIR}/protocols")
set(PROTOCOLS_OUT "${CMAKE_CURRENT_BINARY_DIR}/protocols")
file(MAKE_DIRECTORY "${PROTOCOLS_OUT}")
set(PROTOCOL_SOURCES "")
foreach(protocol viewporter fractional-scale-v1)
  add_custom_command(
    OUTPUT
      "${PROTOCOLS_OUT}/${protocol}-client-protocol.h"
      "${PROTOCOLS_OUT}/${protocol}-protocol.c"
    COMMAND "${WAYLAND_SCANNER}" client-header
      "${PROTOCOLS_DIR}/${protocol}.xml"
      "${PROTOCOLS_OUT}/${protocol}-client-protocol.h"
    COMMAND "${WAYLAND_SCANNER}" private-code
      "${PROTOCOLS_DIR}/${protocol}.xml"
      "${PROTOCOLS_OUT}/${protocol}-protocol.c"
    DEPENDS "${PROTOCOLS_DIR}/${protocol}.xml"
    VERBATIM
  )
  list(APPEND PROTOCOL_SOURCES
    "${PROTOCOLS_OUT}/${protocol}-client-protocol.h"
    "${PROTOCOLS_OUT}/${protocol}-protocol.c")
endforeach()

# A separate library: this generated code does not have to comply with the
# strict settings of the application.
add_library(wayland_scale_protocols STATIC ${PROTOCOL_SOURCES})
target_include_directories(wayland_scale_protocols PUBLIC "${PROTOCOLS_OUT}")
target_link_libraries(wayland_scale_protocols PUBLIC PkgConfig::WAYLAND_SCALE)

target_link_libraries(${BINARY_NAME} PRIVATE wayland_scale_protocols dl)
# The program replaces functions of libwayland-egl: they must be visible to the
# libraries it loads.
set_target_properties(${BINARY_NAME} PROPERTIES ENABLE_EXPORTS ON)
