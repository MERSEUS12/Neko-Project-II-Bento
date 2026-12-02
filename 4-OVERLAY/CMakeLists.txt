cmake_minimum_required(VERSION 3.20)

project(GamingOverlayHost VERSION 1.0.0 LANGUAGES CXX)

if(NOT WIN32)
    message(FATAL_ERROR "GamingOverlayHost es un proyecto Windows (Win32 + WebView2).")
endif()

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)

# Paquete NuGet que ya esta en la cache local. No se descarga nada durante el build.
set(WEBVIEW2_VERSION "1.0.2478.35" CACHE STRING
    "Version del paquete NuGet Microsoft.Web.WebView2")
set(WEBVIEW2_ROOT "$ENV{USERPROFILE}/.nuget/packages/microsoft.web.webview2/${WEBVIEW2_VERSION}"
    CACHE PATH "Raiz del paquete Microsoft.Web.WebView2")

set(WEBVIEW2_INCLUDE_DIR "${WEBVIEW2_ROOT}/build/native/include")
set(WEBVIEW2_LOADER_LIB "${WEBVIEW2_ROOT}/build/native/x64/WebView2LoaderStatic.lib")

if(NOT EXISTS "${WEBVIEW2_INCLUDE_DIR}/WebView2.h")
    message(FATAL_ERROR
        "No se encontro WebView2.h en:\n  ${WEBVIEW2_INCLUDE_DIR}\n"
        "Ajusta WEBVIEW2_ROOT o instala el paquete NuGet Microsoft.Web.WebView2 ${WEBVIEW2_VERSION}.")
endif()

if(NOT EXISTS "${WEBVIEW2_LOADER_LIB}")
    message(FATAL_ERROR
        "No se encontro WebView2LoaderStatic.lib en:\n  ${WEBVIEW2_LOADER_LIB}")
endif()

add_executable(GamingOverlayHost WIN32
    src/main.cpp
    src/crt_layer.cpp
)

target_include_directories(GamingOverlayHost PRIVATE
    "${WEBVIEW2_INCLUDE_DIR}"
)

target_compile_definitions(GamingOverlayHost PRIVATE
    UNICODE
    _UNICODE
    WIN32_LEAN_AND_MEAN
    NOMINMAX
)

if(MSVC)
    target_compile_options(GamingOverlayHost PRIVATE
        /W4
        /permissive-
        /utf-8
    )
endif()

target_link_libraries(GamingOverlayHost PRIVATE
    "${WEBVIEW2_LOADER_LIB}"
    ole32
    oleaut32
    user32
    gdi32
    dwmapi
    uxtheme
    dcomp
    d3d11
    dxgi
    d3dcompiler
    psapi
    winhttp
    winmm
    shlwapi
    version
    shell32
    advapi32
    runtimeobject
)

add_custom_command(TARGET GamingOverlayHost POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_directory
        "${CMAKE_SOURCE_DIR}/pc98-overlay-prototype"
        "$<TARGET_FILE_DIR:GamingOverlayHost>/overlay"
    COMMENT "Copying local WebView2 overlay assets"
)

set_target_properties(GamingOverlayHost PROPERTIES
    OUTPUT_NAME "GamingOverlayHost"
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}/bin"
    RUNTIME_OUTPUT_DIRECTORY_DEBUG "${CMAKE_BINARY_DIR}/bin/Debug"
    RUNTIME_OUTPUT_DIRECTORY_RELEASE "${CMAKE_BINARY_DIR}/bin/Release"
    RUNTIME_OUTPUT_DIRECTORY_RELWITHDEBINFO "${CMAKE_BINARY_DIR}/bin/RelWithDebInfo"
    RUNTIME_OUTPUT_DIRECTORY_MINSIZEREL "${CMAKE_BINARY_DIR}/bin/MinSizeRel"
)
