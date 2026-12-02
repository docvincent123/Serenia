cmake_minimum_required(VERSION 3.24)
project(LemvoriCare VERSION 3.13.0 LANGUAGES CXX)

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

add_executable(lemvori-care-api src/server/main.cpp)
target_include_directories(lemvori-care-api PRIVATE "${CMAKE_CURRENT_BINARY_DIR}/generated")
target_link_libraries(lemvori-care-api PRIVATE
  nlohmann_json::nlohmann_json
  httplib::httplib
  PostgreSQL::PostgreSQL
  OpenSSL::Crypto
  OpenSSL::SSL
)
target_compile_definitions(lemvori-care-api PRIVATE CPPHTTPLIB_OPENSSL_SUPPORT SOLVIA_VERSION="${PROJECT_VERSION}")


if(MSVC)
  target_compile_options(lemvori-care-api PRIVATE /utf-8 /W4)
else()
  target_compile_options(lemvori-care-api PRIVATE -Wall -Wextra -Wpedantic)
endif()

include(CTest)
if(BUILD_TESTING)
  find_package(Python3 COMPONENTS Interpreter REQUIRED)
  add_test(
    NAME integration
    COMMAND ${Python3_EXECUTABLE} ${CMAKE_CURRENT_SOURCE_DIR}/tests/integration.py $<TARGET_FILE:lemvori-care-api>
  )
endif()



if(BUILD_TESTING)
  add_executable(lemvori-care-license-tests tests/center-license.cpp)
  target_link_libraries(lemvori-care-license-tests PRIVATE nlohmann_json::nlohmann_json OpenSSL::Crypto)
  if(MSVC)
    target_compile_options(lemvori-care-license-tests PRIVATE /utf-8)
  endif()
  add_test(NAME center_license COMMAND ${Python3_EXECUTABLE} ${CMAKE_CURRENT_SOURCE_DIR}/tests/center-license.py $<TARGET_FILE:lemvori-care-license-tests>)
endif()
