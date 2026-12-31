# Keep the native archive runtime private to this build. Flutter generates its
# own CMake invocation, so no machine-wide toolchain integration is required.
find_program(COMIC_VCPKG vcpkg HINTS "$ENV{VCPKG_ROOT}" "${CMAKE_VS_INSTALLATION_PATH}/VC/vcpkg")
if(NOT COMIC_VCPKG)
  message(FATAL_ERROR "Install vcpkg (Visual Studio Installer), or set VCPKG_ROOT for libarchive.")
endif()
if(CMAKE_GENERATOR_PLATFORM MATCHES "^[Aa][Rr][Mm]64")
  set(COMIC_TRIPLET arm64-windows)
else()
  set(COMIC_TRIPLET x64-windows)
endif()
set(COMIC_PACKAGES "${CMAKE_BINARY_DIR}/comic-vcpkg")
set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS "${CMAKE_CURRENT_SOURCE_DIR}/vcpkg.json")
execute_process(
  COMMAND "${COMIC_VCPKG}" install "--triplet=${COMIC_TRIPLET}" "--x-install-root=${COMIC_PACKAGES}"
  WORKING_DIRECTORY "${CMAKE_CURRENT_SOURCE_DIR}"
  RESULT_VARIABLE COMIC_VCPKG_RESULT)
set(COMIC_RUNTIME "${COMIC_PACKAGES}/${COMIC_TRIPLET}")
if(NOT COMIC_VCPKG_RESULT EQUAL 0 OR NOT EXISTS "${COMIC_RUNTIME}/bin/archive.dll")
  message(FATAL_ERROR "Could not build libarchive for ${COMIC_TRIPLET}")
endif()
install(DIRECTORY "${COMIC_RUNTIME}/bin/" DESTINATION "${INSTALL_BUNDLE_LIB_DIR}"
  COMPONENT Runtime FILES_MATCHING PATTERN "*.dll")
install(DIRECTORY "${COMIC_RUNTIME}/share/" DESTINATION "${INSTALL_BUNDLE_DATA_DIR}/licenses"
  COMPONENT Runtime FILES_MATCHING PATTERN "copyright")
