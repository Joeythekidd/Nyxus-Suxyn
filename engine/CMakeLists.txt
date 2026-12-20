cmake_minimum_required(VERSION 3.24)
project(nyxus_media_engine VERSION 1.1.0 LANGUAGES CXX)
set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_AUTOMOC ON)
if(NOT CMAKE_BUILD_TYPE)
    set(CMAKE_BUILD_TYPE Release)
endif()
find_package(Qt6 6.5 REQUIRED COMPONENTS Core Gui Quick Qml Sql Multimedia Network DBus ShaderTools)
find_package(PkgConfig REQUIRED)
pkg_check_modules(TAGLIB REQUIRED IMPORTED_TARGET taglib)
# Sound engine v2: libmpv (gapless, ReplayGain, crossfade decks, device list).
pkg_check_modules(MPV REQUIRED IMPORTED_TARGET mpv)
# The library scan installs a cancellable busy handler on the QSQLITE
# connection's own sqlite3* (QSqlDriver::handle), so a close mid-scan stops at
# once instead of aborting the app (12-09 core dump). Qt's QSQLITE plugin links
# this same system libsqlite3.
pkg_check_modules(SQLITE3 REQUIRED IMPORTED_TARGET sqlite3)
qt_standard_project_setup(REQUIRES 6.5)
include(GNUInstallDirs)

# ---------------------------------------------------------------------------
# Build ID. Shown by `nyxus-media-app --version` and in the startup log, and
# used as the versioned install directory name. Defaults to date + commit so
# two builds are never confused; pass -DNYXUS_MEDIA_BUILD=... to override.
# ---------------------------------------------------------------------------
if(NOT NYXUS_MEDIA_BUILD)
    execute_process(COMMAND git -C ${CMAKE_CURRENT_SOURCE_DIR} rev-parse --short=8 HEAD
                    OUTPUT_VARIABLE _sha OUTPUT_STRIP_TRAILING_WHITESPACE ERROR_QUIET)
    execute_process(COMMAND git -C ${CMAKE_CURRENT_SOURCE_DIR} status --porcelain -- .
                    OUTPUT_VARIABLE _dirty OUTPUT_STRIP_TRAILING_WHITESPACE ERROR_QUIET)
    string(TIMESTAMP _day "%Y.%m.%d")
    if(NOT _sha)
        set(_sha "nogit")
    endif()
    if(_dirty)
        set(_sha "${_sha}-dirty")
    endif()
    set(NYXUS_MEDIA_BUILD "${_day}-${_sha}")
endif()
message(STATUS "Nyxus Media build id: ${NYXUS_MEDIA_BUILD}")

# ---------------------------------------------------------------------------
# Engine: the C++ library (SQLite, TagLib scanner, playback, MPRIS) as a
# STATIC QML module. It is linked into the player, so there is no plugin .so
# to find at run time and nothing to drift.
# ---------------------------------------------------------------------------
qt_add_qml_module(nyxusmedia
    URI Nyxus.Media
    VERSION 1.0
    STATIC
    OUTPUT_DIRECTORY ${CMAKE_BINARY_DIR}/qml/Nyxus/Media
    SOURCES src/probe.h src/probe.cpp src/library.h src/library.cpp src/mediaengine.h src/mediaengine.cpp src/analyzer.h src/analyzer.cpp src/eq.h src/eq.cpp src/mpris.h src/mpris.cpp src/sysspectrum.h src/sysspectrum.cpp src/playback.h src/playback.cpp src/mprisserver.h src/mprisserver.cpp src/coverprovider.h src/coverprovider.cpp src/mpvdeck.h src/mpvdeck.cpp src/loudness.h src/loudness.cpp
)
target_include_directories(nyxusmedia PUBLIC ${CMAKE_CURRENT_SOURCE_DIR}/src)
target_link_libraries(nyxusmedia PRIVATE Qt6::Core Qt6::Gui Qt6::Quick Qt6::Qml Qt6::Sql Qt6::Multimedia Qt6::Network Qt6::DBus PkgConfig::TAGLIB PkgConfig::MPV PkgConfig::SQLITE3)

# ---------------------------------------------------------------------------
# Nyxus.UI: the app's own copy of the theme shim, Beat, MediaArt and MediaViz.
#
# These used to be symlinks into the live shell tree (quickshell/MediaArt.qml),
# so a shell edit changed the player with no rebuild -- the 11-27 "crisp text"
# change arrived here as 480 warnings a session. They are owned here now and
# compiled into the binary like the rest.
# ---------------------------------------------------------------------------
set(_ui standalone/qml/Nyxus/UI)
set_source_files_properties(${_ui}/Theme.qml ${_ui}/Beat.qml PROPERTIES QT_QML_SINGLETON_TYPE TRUE)
foreach(_f Theme Beat MediaArt MediaViz)
    set_source_files_properties(${_ui}/${_f}.qml PROPERTIES QT_RESOURCE_ALIAS ${_f}.qml)
endforeach()
qt_add_qml_module(nyxusui
    URI Nyxus.UI
    VERSION 1.0
    STATIC
    OUTPUT_DIRECTORY ${CMAKE_BINARY_DIR}/qml/Nyxus/UI
    QML_FILES ${_ui}/Theme.qml ${_ui}/Beat.qml ${_ui}/MediaArt.qml ${_ui}/MediaViz.qml
)
# One draw call per cover, no offscreen layer: rounded corners are cut by a
# fragment shader straight from the image texture (see MediaArt.qml).
qt_add_shaders(nyxusui "nyxusui_shaders"
    PREFIX "/qt/qml/Nyxus/UI"
    BASE standalone/qml/Nyxus/UI
    FILES ${_ui}/shaders/roundedcover.frag
)

# ---------------------------------------------------------------------------
# The player. Its QML is compiled into the executable (qmlcachegen), so the
# installed binary never reads the source tree. That runtime read is what
# broke Media on 11-19: a checkout changed under a binary built months before.
# ---------------------------------------------------------------------------
qt_add_executable(nyxus-media-app standalone/main.cpp standalone/devhooks.cpp standalone/devhooks.h)
set(_app standalone/qml)
foreach(_f main NowPlaying EqPage VinylDisc)
    set_source_files_properties(${_app}/${_f}.qml PROPERTIES QT_RESOURCE_ALIAS ${_f}.qml)
endforeach()
qt_add_qml_module(nyxus-media-app
    URI Nyxus.MediaApp
    VERSION 1.0
    OUTPUT_DIRECTORY ${CMAKE_BINARY_DIR}/qml/Nyxus/MediaApp
    QML_FILES ${_app}/main.qml ${_app}/NowPlaying.qml ${_app}/EqPage.qml ${_app}/VinylDisc.qml
)
target_compile_definitions(nyxus-media-app PRIVATE NYXUS_MEDIA_BUILD="${NYXUS_MEDIA_BUILD}")
target_link_libraries(nyxus-media-app PRIVATE
    Qt6::Core Qt6::Gui Qt6::Quick Qt6::Qml Qt6::DBus
    nyxusmedia nyxusmediaplugin nyxusui nyxusuiplugin)

# ---------------------------------------------------------------------------
# Install into a versioned prefix (see packaging/install-user.sh):
#   <prefix>/bin/nyxus-media-app
#   <prefix>/share/applications/nyxus-media.desktop
#   <prefix>/share/dbus-1/services/org.mpris.MediaPlayer2.nyxus_media.service
#   <prefix>/share/nyxus-media/BUILD
# ---------------------------------------------------------------------------
install(TARGETS nyxus-media-app RUNTIME DESTINATION ${CMAKE_INSTALL_BINDIR})
install(FILES packaging/nyxus-media.desktop DESTINATION ${CMAKE_INSTALL_DATADIR}/applications)
configure_file(packaging/org.mpris.MediaPlayer2.nyxus_media.service.in
               ${CMAKE_BINARY_DIR}/org.mpris.MediaPlayer2.nyxus_media.service @ONLY)
install(FILES ${CMAKE_BINARY_DIR}/org.mpris.MediaPlayer2.nyxus_media.service
        DESTINATION ${CMAKE_INSTALL_DATADIR}/dbus-1/services)
file(WRITE ${CMAKE_BINARY_DIR}/BUILD "${NYXUS_MEDIA_BUILD}\n")
install(FILES ${CMAKE_BINARY_DIR}/BUILD DESTINATION ${CMAKE_INSTALL_DATADIR}/nyxus-media)

# ---------------------------------------------------------------------------
# Sound-engine test driver (not installed): plays files through the real
# Playback core headless, for the gapless / crossfade / ReplayGain / device
# measurements. Run it only against a private PipeWire (see docs in the file).
# ---------------------------------------------------------------------------
option(NYXUS_MEDIA_SOUNDTEST "Build the headless sound-engine test driver" OFF)
if(NYXUS_MEDIA_SOUNDTEST)
    qt_add_executable(nyxus-media-soundtest standalone/soundtest.cpp)
    target_link_libraries(nyxus-media-soundtest PRIVATE Qt6::Core Qt6::Gui Qt6::Qml Qt6::Sql Qt6::DBus nyxusmedia)
endif()

# Logic tests (no Qt): cmake -DNYXUS_MEDIA_TESTS=ON, then run nyxus-media-eqtest
option(NYXUS_MEDIA_TESTS "Build the unit tests" OFF)
if(NYXUS_MEDIA_TESTS)
    add_executable(nyxus-media-eqtest tests/eqpresets_test.cpp)
    target_compile_features(nyxus-media-eqtest PRIVATE cxx_std_17)
    add_executable(nyxus-media-smarttest tests/smartrules_test.cpp)
    target_link_libraries(nyxus-media-smarttest PRIVATE Qt6::Core Qt6::Sql)
    target_compile_features(nyxus-media-smarttest PRIVATE cxx_std_17)
    # Close-while-scanning regression (the 12-09 SIGABRT): real engine, real
    # library.db in a throw-away HOME, write lock held by a second connection.
    qt_add_executable(nyxus-media-scanstoptest tests/scanstop_test.cpp)
    target_link_libraries(nyxus-media-scanstoptest PRIVATE Qt6::Core Qt6::Gui Qt6::Qml Qt6::Sql Qt6::DBus nyxusmedia)
    # Round-2 scan defects: failed writes must be reported + retried; unreadable folders must not lose rows.
    qt_add_executable(nyxus-media-scanfailtest tests/scanfail_test.cpp)
    target_compile_definitions(nyxus-media-scanfailtest PRIVATE HAVE_SCANFAILED)
    target_link_libraries(nyxus-media-scanfailtest PRIVATE Qt6::Core Qt6::Gui Qt6::Qml Qt6::Sql Qt6::DBus nyxusmedia)
endif()

# Test builds only: drive the window through the platform layer (needed for drag proofs).
option(NYXUS_MEDIA_QPA_INPUT "Dev hooks inject input through QWindowSystemInterface (private Qt API)" OFF)
if(NYXUS_MEDIA_QPA_INPUT)
    find_package(Qt6 REQUIRED COMPONENTS GuiPrivate)
    target_compile_definitions(nyxus-media-app PRIVATE NYXUS_MEDIA_QPA_INPUT)
    target_link_libraries(nyxus-media-app PRIVATE Qt6::GuiPrivate)
endif()
