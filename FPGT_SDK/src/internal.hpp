#pragma once
#include "fpgt.h"
#include <cerrno>
#include <chrono>
#include <cstddef>

using Timer = std::chrono::steady_clock;
inline uint64_t elapsed(Timer::time_point start) {
    return std::chrono::duration_cast<std::chrono::nanoseconds>(Timer::now()-start).count();
}

struct fpgt_context {
    fpgt_device_info info{0,128,8192,{}, "V2.1"};
    fpgt_stats stats{};
    int fd = -1, owner = -1;
    bool healthy = true;
    uint8_t *map[3]{};
    int8_t x[128*8192], w[128*8192];

    int connect_device();
    int run_job(unsigned m, unsigned n, unsigned chunks);
    ~fpgt_context();
};
