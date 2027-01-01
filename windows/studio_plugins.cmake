# CMake 3.31 enforces the TARGET signature of add_custom_command (CMP0175).
# Adapt only the two affected Windows plugins in the build tree. Never edit
# Flutter's generated files, the shared Pub cache or the NuGet packages.
function(studio_replace input output before after)
  set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS "${input}")
  file(READ "${input}" original)
  string(REPLACE "${before}" "${after}" patched "${original}")
  if(patched STREQUAL original)
    message(FATAL_ERROR "Recheck the Studio Windows plugin patch for ${input}")
  endif()
  if(EXISTS "${output}")
    file(READ "${output}" previous)
    if(previous STREQUAL patched)
      return()
    endif()
  endif()
  file(WRITE "${output}" "${patched}")
endfunction()

function(studio_prepare_plugin plugin)
  set(src "${FLUTTER_MANAGED_DIR}/ephemeral/.plugin_symlinks/${plugin}/windows")
  set(dst "${CMAKE_CURRENT_BINARY_DIR}/studio/${plugin}")
  file(GLOB_RECURSE files RELATIVE "${src}" "${src}/*.h" "${src}/*.cc" "${src}/*.cpp")
  list(REMOVE_ITEM files "types/web_resource_response.cpp")
  foreach(file IN LISTS files)
    configure_file("${src}/${file}" "${dst}/${file}" COPYONLY)
  endforeach()

  if(plugin STREQUAL "flutter_inappwebview_windows")
    # 0.6.0: DEPENDS is ignored for TARGET. Order the targets explicitly below.
    studio_replace("${src}/CMakeLists.txt" "${dst}/CMakeLists.txt"
      [=[  DEPENDS ${NUGET}]=] "")
    # Flutter's optional status is int64_t. Preserve the plugin's default and
    # reject overflow as a server error instead of wrapping to a success code.
    studio_replace("${src}/types/web_resource_response.cpp" "${dst}/types/web_resource_response.cpp"
      [=[      webViewEnvironment->CreateWebResourceResponse(
        postDataStream.get(),
        statusCode.value_or(200),]=]
      [=[      const auto status = statusCode.value_or(200);
      webViewEnvironment->CreateWebResourceResponse(
        postDataStream.get(),
        status >= INT_MIN && status <= INT_MAX ? static_cast<int>(status) : 500,]=])
  else()
    # media_kit_libs_windows_video 1.0.11: retain the old implicit POST_BUILD
    # phase for both libmpv and ANGLE extraction.
    studio_replace("${src}/CMakeLists.txt" "${dst}/CMakeLists.txt"
      [=[_EXTRACT"
    COMMAND]=] [=[_EXTRACT" POST_BUILD
    COMMAND]=])
  endif()
endfunction()

# Route only these two entries through local copies. Flutter still owns the
# plugin list, linkage, bundled libraries and FFI plugins.
macro(studio_add_plugin name)
  if("${name}" STREQUAL "flutter_inappwebview_windows" OR
     "${name}" STREQUAL "media_kit_libs_windows_video")
    studio_prepare_plugin("${name}")
    add_subdirectory("${CMAKE_CURRENT_BINARY_DIR}/studio/${name}" "plugins/${name}")
  else()
    add_subdirectory("flutter/ephemeral/.plugin_symlinks/${name}/windows" "plugins/${name}")
  endif()
endmacro()

studio_replace("${FLUTTER_MANAGED_DIR}/generated_plugins.cmake"
  "${CMAKE_CURRENT_BINARY_DIR}/studio_plugins.cmake"
  [=[add_subdirectory(flutter/ephemeral/.plugin_symlinks/${plugin}/windows plugins/${plugin})]=]
  [=[studio_add_plugin(${plugin})]=])
include("${CMAKE_CURRENT_BINARY_DIR}/studio_plugins.cmake")

add_dependencies(flutter_inappwebview_windows_plugin flutter_inappwebview_windows_DEPENDENCIES_DOWNLOAD)
if(MSVC)
  target_compile_options(flutter_inappwebview_windows_plugin PRIVATE /utf-8)
  # The Microsoft header declares 'value' in generated COM accessors.
  # Keep /W4 for the plugin and use external-header diagnostics for the SDK.
  if(MSVC_VERSION GREATER_EQUAL 1929)
    target_compile_options(flutter_inappwebview_windows_plugin PRIVATE
      "/external:I${CMAKE_BINARY_DIR}/packages/Microsoft.Web.WebView2/build/native/include" /external:W3)
  endif()
endif()
