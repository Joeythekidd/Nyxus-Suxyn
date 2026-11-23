cmake_minimum_required(VERSION 3.24)
project(nyxus_media_engine LANGUAGES CXX)
set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_AUTOMOC ON)
find_package(Qt6 6.5 REQUIRED COMPONENTS Core Gui Quick Qml Sql Multimedia Network DBus)
find_package(PkgConfig REQUIRED)
pkg_check_modules(TAGLIB REQUIRED IMPORTED_TARGET taglib)
qt_standard_project_setup(REQUIRES 6.5)
qt_add_qml_module(nyxusmedia
    URI Nyxus.Media
    VERSION 1.0
    SHARED
    SOURCES src/probe.h src/probe.cpp src/library.h src/library.cpp src/mediaengine.h src/mediaengine.cpp src/analyzer.h src/analyzer.cpp src/eq.h src/eq.cpp src/mpris.h src/mpris.cpp src/sysspectrum.h src/sysspectrum.cpp src/playback.h src/playback.cpp src/mprisserver.h src/mprisserver.cpp
    OUTPUT_DIRECTORY ${CMAKE_BINARY_DIR}/qml/Nyxus/Media
)
target_include_directories(nyxusmedia PUBLIC ${CMAKE_CURRENT_SOURCE_DIR}/src)
target_link_libraries(nyxusmedia PRIVATE Qt6::Core Qt6::Quick Qt6::Qml Qt6::Sql Qt6::Multimedia Qt6::Network Qt6::DBus PkgConfig::TAGLIB)

# ---------------------------------------------------------------------------
# Standalone host.
#
# Same engine, same MediaArt/MediaViz (symlinked from quickshell/), no shell
# runtime. Doubles as a regression guard: if the media UI ever takes a hard
# dependency on Quickshell, this target is where it surfaces.
# ---------------------------------------------------------------------------
qt_add_executable(nyxus-media-app standalone/main.cpp)

target_compile_definitions(nyxus-media-app PRIVATE
    NYXUS_ENGINE_QML="${CMAKE_BINARY_DIR}/qml"
    NYXUS_STANDALONE_QML="${CMAKE_CURRENT_SOURCE_DIR}/standalone/qml"
)

target_link_libraries(nyxus-media-app PRIVATE Qt6::Core Qt6::Gui Qt6::Quick Qt6::Qml Qt6::DBus)
add_dependencies(nyxus-media-app nyxusmedia)
