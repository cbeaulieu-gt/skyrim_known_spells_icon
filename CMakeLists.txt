cmake_minimum_required(VERSION 3.23)

project(inventory_injector_known_spells_skse VERSION 0.2.0 LANGUAGES CXX)

set(DIII_RELEASE_VERSION "" CACHE STRING "Override the plugin version for a tagged release")
set(DIII_PLUGIN_VERSION "${PROJECT_VERSION}")
if(NOT DIII_RELEASE_VERSION STREQUAL "")
    if(NOT DIII_RELEASE_VERSION MATCHES "^(0|[1-9][0-9]*)\\.(0|[1-9][0-9]*)\\.(0|[1-9][0-9]*)$")
        message(FATAL_ERROR "DIII_RELEASE_VERSION must be a three-component version")
    endif()
    if(CMAKE_MATCH_1 GREATER 255 OR CMAKE_MATCH_2 GREATER 255 OR CMAKE_MATCH_3 GREATER 4095)
        message(FATAL_ERROR "DIII_RELEASE_VERSION exceeds the SKSE plugin version limits")
    endif()
    set(DIII_PLUGIN_VERSION "${DIII_RELEASE_VERSION}")
endif()

set(CMAKE_CXX_STANDARD 23)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)

if(NOT DEFINED CMAKE_TOOLCHAIN_FILE AND DEFINED ENV{VCPKG_ROOT})
    set(CMAKE_TOOLCHAIN_FILE "$ENV{VCPKG_ROOT}/scripts/buildsystems/vcpkg.cmake" CACHE STRING "Vcpkg toolchain")
endif()

find_package(CommonLibSSE CONFIG REQUIRED)
find_package(spdlog CONFIG REQUIRED)
find_package(jsoncpp CONFIG REQUIRED)

set(PLUGIN_SOURCES
    src/main.cpp
)

# The legacy CommonLibSSE generator can emit an empty version component for
# its shorthand minimum version when a custom plugin version is supplied.
add_commonlibsse_plugin(${PROJECT_NAME} VERSION "${DIII_PLUGIN_VERSION}.0" MINIMUM_SKSE_VERSION "0.0.0.0" SOURCES ${PLUGIN_SOURCES})
target_compile_features(${PROJECT_NAME} PRIVATE cxx_std_23)
target_precompile_headers(${PROJECT_NAME} PRIVATE PCH.h)

target_include_directories(${PROJECT_NAME}
    PRIVATE
    ${CMAKE_SOURCE_DIR}
        ${CMAKE_SOURCE_DIR}/include
        ${CMAKE_SOURCE_DIR}/external/diii
)

target_link_libraries(${PROJECT_NAME}
    PRIVATE
    spdlog::spdlog
    JsonCpp::JsonCpp
)

# DIII_VARIANT: "original" (JerryYOJ DIII, legacy CommonLibSSE-NG) or "anpimi"
# (Anpimi fork, CommonLibSSE-NG 16.13 for Skyrim 1.7.104+). Set by the presets.
set(DIII_VARIANT "original" CACHE STRING "DIII variant to build against (original|anpimi)")
set_property(CACHE DIII_VARIANT PROPERTY STRINGS original anpimi)
message(STATUS "DIII variant: ${DIII_VARIANT}")
if(DIII_VARIANT STREQUAL "anpimi")
    target_compile_definitions(${PROJECT_NAME} PRIVATE DIII_VARIANT_ANPIMI=1)
elseif(NOT DIII_VARIANT STREQUAL "original")
    message(FATAL_ERROR "Unknown DIII variant: ${DIII_VARIANT}")
endif()
target_compile_definitions(${PROJECT_NAME} PRIVATE DIII_VARIANT_NAME="${DIII_VARIANT}")

if(EXISTS "${CMAKE_SOURCE_DIR}/external/diii/DIII_API.h")
    target_compile_definitions(${PROJECT_NAME} PRIVATE HAS_DIII_API=1)
else()
    target_compile_definitions(${PROJECT_NAME} PRIVATE HAS_DIII_API=0)
endif()

if(DEFINED ENV{SKYRIM_MODS_FOLDER} AND IS_DIRECTORY "$ENV{SKYRIM_MODS_FOLDER}")
    set(DEPLOY_ROOT "$ENV{SKYRIM_MODS_FOLDER}/${PROJECT_NAME}")
elseif(DEFINED ENV{SKYRIM_FOLDER} AND IS_DIRECTORY "$ENV{SKYRIM_FOLDER}/Data")
    set(DEPLOY_ROOT "$ENV{SKYRIM_FOLDER}/Data")
endif()

option(DIII_AUTO_DEPLOY "Copy the built plugin to the configured Skyrim folder" ON)
if(DIII_AUTO_DEPLOY AND DEFINED DEPLOY_ROOT)
    set(DLL_FOLDER "${DEPLOY_ROOT}/SKSE/Plugins")
    message(STATUS "Deploy folder: ${DLL_FOLDER}")

    add_custom_command(
        TARGET ${PROJECT_NAME}
        POST_BUILD
        COMMAND ${CMAKE_COMMAND} -E make_directory "${DLL_FOLDER}"
        COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:${PROJECT_NAME}>"
            "${DLL_FOLDER}/$<TARGET_FILE_NAME:${PROJECT_NAME}>"
        VERBATIM
    )

    if(MSVC)
        add_custom_command(
            TARGET ${PROJECT_NAME}
            POST_BUILD
            COMMAND ${CMAKE_COMMAND} -E copy_if_different
                "$<TARGET_PDB_FILE:${PROJECT_NAME}>"
                "${DLL_FOLDER}/$<TARGET_PDB_FILE_NAME:${PROJECT_NAME}>"
            COMMAND_EXPAND_LISTS
            VERBATIM
        )
    endif()
endif()
