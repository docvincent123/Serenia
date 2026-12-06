cmake_minimum_required(VERSION 3.24)
project(Solvia VERSION 3.14.2 LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)

find_package(nlohmann_json CONFIG REQUIRED)
# vcpkg supplies httplibConfig.cmake; Ubuntu/Mint's libcpp-httplib-dev
# currently ships a header + shared library without the CMake config.
find_package(httplib CONFIG QUIET)
if(NOT TARGET httplib::httplib)
  find_path(HTTPLIB_INCLUDE_DIR NAMES httplib.h REQUIRED)
  find_library(HTTPLIB_LIBRARY NAMES cpp-httplib REQUIRED)
  add_library(httplib::httplib UNKNOWN IMPORTED)
  set_target_properties(httplib::httplib PROPERTIES
    IMPORTED_LOCATION "${HTTPLIB_LIBRARY}"
    INTERFACE_INCLUDE_DIRECTORIES "${HTTPLIB_INCLUDE_DIR}"
  )
endif()
find_package(PostgreSQL REQUIRED)
find_package(OpenSSL REQUIRED)

set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS "${CMAKE_CURRENT_SOURCE_DIR}/src/server/schema.sql")
file(READ "${CMAKE_CURRENT_SOURCE_DIR}/src/server/schema.sql" SOLVIA_SCHEMA)
# Keep each raw literal below MSVC C2026 limits as the schema grows.
string(REPLACE "\n" "\n)SOLVIA\"\nR\"SOLVIA(" SOLVIA_SCHEMA "${SOLVIA_SCHEMA}")
configure_file(src/server/schema.h.in generated/schema.h @ONLY)

set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS
  src/server/kiosk/index.html src/server/kiosk/style.css src/server/kiosk/app.js)
file(READ src/server/kiosk/index.html LEMVORI_KIOSK_HTML)
file(READ src/server/kiosk/style.css LEMVORI_KIOSK_CSS)
file(READ src/server/kiosk/app.js LEMVORI_KIOSK_SCRIPT)
configure_file(src/server/kiosk_assets.h.in generated/kiosk_assets.h @ONLY)

add_executable(SolviaServer src/server/main.cpp)
target_include_directories(SolviaServer PRIVATE "${CMAKE_CURRENT_BINARY_DIR}/generated")
target_link_libraries(SolviaServer PRIVATE
  nlohmann_json::nlohmann_json
  httplib::httplib
  PostgreSQL::PostgreSQL
  OpenSSL::Crypto
  OpenSSL::SSL
)
target_compile_definitions(SolviaServer PRIVATE CPPHTTPLIB_OPENSSL_SUPPORT SOLVIA_VERSION="${PROJECT_VERSION}")

if(WIN32)
  find_package(unofficial-webview2 CONFIG REQUIRED)
  find_program(SOLVIA_NODE_EXECUTABLE node REQUIRED)
  execute_process(
    COMMAND "${SOLVIA_NODE_EXECUTABLE}" "${CMAKE_CURRENT_SOURCE_DIR}/tools/materialize-brand.cjs"
    WORKING_DIRECTORY "${CMAKE_CURRENT_SOURCE_DIR}"
    RESULT_VARIABLE SOLVIA_BRAND_RESULT
  )
  if(NOT SOLVIA_BRAND_RESULT EQUAL 0)
    message(FATAL_ERROR "Failed to materialize SOLVIA brand assets")
  endif()
  set(SOLVIA_ICON_PATH "${CMAKE_CURRENT_SOURCE_DIR}/assets/solvia.ico")
  configure_file(src/desktop/solvia.rc.in generated/solvia.rc @ONLY)

  add_executable(Solvia WIN32 src/desktop/main.cpp "${CMAKE_CURRENT_BINARY_DIR}/generated/solvia.rc")
  target_compile_definitions(Solvia PRIVATE
    UNICODE _UNICODE NOMINMAX WIN32_LEAN_AND_MEAN _WIN32_WINNT=0x0A00
  )
  target_link_libraries(Solvia PRIVATE
    unofficial::webview2::webview2
    ole32
    user32
    shell32
  )

  add_executable(SolviaServerConsole WIN32 src/desktop/main.cpp "${CMAKE_CURRENT_BINARY_DIR}/generated/solvia.rc")
  target_compile_definitions(SolviaServerConsole PRIVATE
    UNICODE _UNICODE NOMINMAX WIN32_LEAN_AND_MEAN _WIN32_WINNT=0x0A00 SOLVIA_SERVER_CONSOLE=1
  )
  target_link_libraries(SolviaServerConsole PRIVATE
    unofficial::webview2::webview2
    ole32
    user32
    shell32
  )

  if(MSVC)
    target_link_options(Solvia PRIVATE
      "/MANIFEST:EMBED"
      "/MANIFESTINPUT:${CMAKE_CURRENT_SOURCE_DIR}/src/desktop/app.manifest"
    )
    target_link_options(SolviaServerConsole PRIVATE
      "/MANIFEST:EMBED"
      "/MANIFESTINPUT:${CMAKE_CURRENT_SOURCE_DIR}/src/desktop/app.manifest"
    )
  endif()
endif()

if(MSVC)
  target_compile_options(SolviaServer PRIVATE /utf-8 /W4)
  if(TARGET Solvia)
    target_compile_options(Solvia PRIVATE /utf-8 /W4)
  endif()
  if(TARGET SolviaServerConsole)
    target_compile_options(SolviaServerConsole PRIVATE /utf-8 /W4)
  endif()
else()
  target_compile_options(SolviaServer PRIVATE -Wall -Wextra -Wpedantic)
endif()

include(CTest)
if(BUILD_TESTING)
  find_package(Python3 COMPONENTS Interpreter REQUIRED)
  add_test(
    NAME integration
    COMMAND ${Python3_EXECUTABLE} ${CMAKE_CURRENT_SOURCE_DIR}/tests/integration.py $<TARGET_FILE:SolviaServer>
  )
endif()



if(BUILD_TESTING)
  add_executable(SolviaLicenseTests tests/center-license.cpp)
  target_link_libraries(SolviaLicenseTests PRIVATE nlohmann_json::nlohmann_json OpenSSL::Crypto)
  if(MSVC)
    target_compile_options(SolviaLicenseTests PRIVATE /utf-8)
  endif()
  add_test(NAME center_license COMMAND ${Python3_EXECUTABLE} ${CMAKE_CURRENT_SOURCE_DIR}/tests/center-license.py $<TARGET_FILE:SolviaLicenseTests>)
endif()

if(BUILD_TESTING)
  add_test(NAME continuity COMMAND ${Python3_EXECUTABLE} ${CMAKE_CURRENT_SOURCE_DIR}/tests/continuity.py)
endif()
