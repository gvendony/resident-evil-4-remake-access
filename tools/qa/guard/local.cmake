add_executable(re4access_guard "${CMAKE_CURRENT_LIST_DIR}/guard.cpp")
target_link_libraries(re4access_guard PRIVATE user32)
target_compile_definitions(re4access_guard PRIVATE UNICODE _UNICODE _CRT_SECURE_NO_WARNINGS)
