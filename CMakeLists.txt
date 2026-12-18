cmake_minimum_required(VERSION 3.20)
project(InputSequence VERSION 1.0.0 LANGUAGES CXX OBJCXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_OBJCXX_STANDARD 17)
set(CMAKE_CXX_VISIBILITY_PRESET hidden)
set(CMAKE_OSX_DEPLOYMENT_TARGET "11.0")
set(CMAKE_OSX_ARCHITECTURES "arm64;x86_64")
if(NOT CMAKE_BUILD_TYPE)
    set(CMAKE_BUILD_TYPE Release CACHE STRING "" FORCE)
endif()

# Host plugin interface + Scintilla headers (read-only; NO host changes).
set(NPP_MACOS_DIR      "${CMAKE_SOURCE_DIR}/../../notepad-plus-plus-macos")
set(NPP_PLUGIN_INCLUDE "${NPP_MACOS_DIR}/src")
set(SCINTILLA_INCLUDE  "${NPP_MACOS_DIR}/scintilla/include")

add_library(InputSequence SHARED src/InputSequence.mm src/SequenceSpec.cpp)
target_include_directories(InputSequence PRIVATE ${NPP_PLUGIN_INCLUDE} ${SCINTILLA_INCLUDE})
target_link_libraries(InputSequence PRIVATE "-framework Cocoa")
target_compile_options(InputSequence PRIVATE
    -Wall -Wno-unused-parameter -fvisibility=hidden
    $<$<COMPILE_LANGUAGE:OBJCXX>:-fobjc-arc>)
set_target_properties(InputSequence PROPERTIES PREFIX "" SUFFIX ".dylib")
target_link_options(InputSequence PRIVATE "-Wl,-current_version,${PROJECT_VERSION}")
target_compile_definitions(InputSequence PRIVATE ISQ_VERSION_STR="${PROJECT_VERSION}")

# Install layout (loader rule: <folder>/<folder>.dylib).
set(PLUGIN_INSTALL_DIR "$ENV{HOME}/Library/Application Support/Nextpad++/plugins/InputSequence"
    CACHE PATH "Install folder of the plugin")
install(TARGETS InputSequence DESTINATION "${PLUGIN_INSTALL_DIR}")
install(FILES "${CMAKE_SOURCE_DIR}/LICENSE" DESTINATION "${PLUGIN_INSTALL_DIR}")
