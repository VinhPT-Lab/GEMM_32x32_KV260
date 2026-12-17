ggml_add_backend_library(ggml-fpga
    ggml-fpga.cpp
    fpga-internal.h
    fpga-uapi.h
    fpga-pack.cpp
    fpga-mem-opt.cpp
    fpga-cache.cpp
    fpga-linux.cpp
    ../../include/ggml-fpga.h)

target_compile_features(ggml-fpga PRIVATE cxx_std_17)
find_package(Threads REQUIRED)
target_link_libraries(ggml-fpga PRIVATE Threads::Threads)

set(GGML_FPGA_DRIVER "" CACHE FILEPATH "Optional verified V2.1 adapter implementing fpga::probe_linux")
if (GGML_FPGA_DRIVER)
    if (NOT CMAKE_SYSTEM_NAME STREQUAL "Linux")
        message(FATAL_ERROR "The V2.1 driver requires Linux")
    endif()
    target_sources(ggml-fpga PRIVATE "${GGML_FPGA_DRIVER}")
    target_include_directories(ggml-fpga PRIVATE "${CMAKE_CURRENT_SOURCE_DIR}")
    target_compile_definitions(ggml-fpga PRIVATE GGML_FPGA_DRIVER)
endif()
