#include "fpga-internal.h"

#include <algorithm>
#include <cerrno>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <new>
#ifdef __linux__
#include <sys/mman.h>
#include <unistd.h>
#endif

namespace fpga {

size_t cache_limit() {
    const char * text = std::getenv("GGML_FPGA_CACHE_MIB");
    if (!text) {
        return 256*mib;
    }
    char * end = nullptr;
    errno = 0;
    const auto value = std::strtoull(text, &end, 10);
    return errno || *text < '0' || *text > '9' || *end || value > SIZE_MAX/mib ? 0 : value*mib;
}

#ifdef __linux__
static size_t read_limit(const char * path) {
    FILE * file = std::fopen(path, "r");
    if (!file) {
        return SIZE_MAX;
    }
    size_t bytes;
    const int fields = std::fscanf(file, "%zu", &bytes);
    std::fclose(file);
    return fields == 1 ? bytes : SIZE_MAX;
}
// Use the current cgroup and its ancestors when the process runs in a nested v2 slice.
static size_t cgroup_room() {
    size_t room = SIZE_MAX;
    FILE * file = std::fopen("/proc/self/cgroup", "r");
    char line[4096] = {};
    if (file) {
        while (std::fgets(line, sizeof(line), file)) {
            if (std::strncmp(line, "0::/", 4) == 0) {
                break;
            }
        }
        std::fclose(file);
    }
    if (std::strncmp(line, "0::/", 4) == 0 && !std::strstr(line, "..")) {
        char * path = line + 3;
        path[std::strcspn(path, "\n")] = 0;
        for (;;) {
            char key[4160];
            std::snprintf(key, sizeof(key), "/sys/fs/cgroup%s/memory.max", path);
            const size_t limit = read_limit(key);
            if (limit != SIZE_MAX) {
                std::snprintf(key, sizeof(key), "/sys/fs/cgroup%s/memory.current", path);
                const size_t used = read_limit(key);
                room = std::min(room, limit > used ? limit - used : 0);
            }
            char * slash = std::strrchr(path, '/');
            if (!slash) {
                break;
            }
            *slash = 0;
        }
    } else {
        const size_t limit = read_limit("/sys/fs/cgroup/memory/memory.limit_in_bytes");
        const size_t used = read_limit("/sys/fs/cgroup/memory/memory.usage_in_bytes");
        if (limit != SIZE_MAX) {
            room = limit > used ? limit - used : 0;
        }
    }
    return room;
}
#endif

size_t available() {
#ifdef __linux__
    size_t bytes = 0;
    FILE * file = std::fopen("/proc/meminfo", "r");
    if (file) {
        char line[256];
        while (std::fgets(line, sizeof(line), file)) {
            if (std::sscanf(line, "MemAvailable: %zu kB", &bytes) == 1) {
                bytes *= 1024;
                break;
            }
        }
        std::fclose(file);
    }
    bytes = std::min(bytes, cgroup_room());
    return bytes > 512*mib ? bytes - 512*mib : 0;
#else
    return 0;
#endif
}

// GGML has no buffer generation. Compare an owned byte snapshot before reuse.
static size_t source_bytes(const ggml_tensor & w, int64_t j, int nt) {
    return size_t(std::min<int64_t>(nt, w.ne[1] - j))*w.nb[1];
}
static size_t bucket(const ggml_tensor & w, int64_t j) {
    return ((reinterpret_cast<uintptr_t>(w.data) >> 6) ^ (size_t(j)/block * 2654435761u)) % cache::buckets;
}
struct cache::entry {
    entry * chain;
    size_t slot;
    entry * next;
    const ggml_tensor * tensor;
    ggml_backend_buffer_t buffer;
    const void * data;
    size_t offset;
    ggml_type type;
    int64_t ne[4];
    size_t nb[4];
    int64_t index;
    int nt, kt;
    mode variant;
    unsigned version;
    size_t bytes;
    panel packed;
};

cache::~cache() {
    trim(0);
}

void cache::trim(size_t budget) {
    while (head && profile.allocated > budget) {
        entry * old = head;
        head = old->next;
        // Both lists use newest-first insertion, so the global head also heads its bucket.
        index[old->slot] = old->chain;
        profile.allocated -= old->bytes;
        ++profile.evicted;
#ifdef __linux__
        const size_t bytes = old->bytes;
        old->~entry();
        munmap(old, bytes);
#else
        old->~entry();
        ::operator delete(old);
#endif
    }
}

panel * cache::find(const ggml_tensor & w, int64_t j, int nt, int kt) {
    if (!head) {
        ++profile.misses;
        return nullptr;
    }
    const size_t remaining = room();
    trim(std::min(limit, remaining > scratch ? remaining - scratch : 0));
    for (entry * e = index[bucket(w,j)]; e; e = e->chain) {
        if (e->tensor == &w && e->buffer == w.buffer && e->data == w.data && e->offset == w.view_offs &&
            e->type == w.type && e->index == j && e->nt == nt && e->kt == kt && e->variant == variant && e->version == 1 &&
            !std::memcmp(w.ne, e->ne, sizeof(e->ne)) && !std::memcmp(w.nb, e->nb, sizeof(e->nb)) &&
            (!persistent || !std::memcmp(e->packed.data + size_t(nt)*kt, static_cast<const char *>(w.data) + j*w.nb[1],
                         source_bytes(w, j, nt)))) {
            ++profile.hits;
            return &e->packed;
        }
    }
    ++profile.misses;
    return nullptr;
}

panel * cache::insert(const ggml_tensor & w, int64_t j, int nt, int kt) {
    // Charge metadata and round up to a page. Keep admitted panels on sequential scans.
#ifdef __linux__
    static const long system_page = sysconf(_SC_PAGESIZE);
    const size_t page = system_page > 0 ? size_t(system_page) : 65536;
#else
    constexpr size_t page = 4096;
#endif
    const size_t bytes = (sizeof(entry) + size_t(nt)*kt + (persistent ? source_bytes(w, j, nt) : 0) + page - 1)/page*page;
    if (!admit || !w.buffer || w.op != GGML_OP_NONE || ggml_backend_buffer_get_usage(w.buffer) != GGML_BACKEND_BUFFER_USAGE_WEIGHTS ||
        profile.allocated > limit || bytes > limit - profile.allocated || room() < bytes + scratch) {
        ++profile.bypass;
        return nullptr;
    }
#ifdef __linux__
    void * memory = mmap(nullptr, bytes, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (memory == MAP_FAILED) {
#else
    void * memory = ::operator new(bytes, std::nothrow);
    if (!memory) {
#endif
        ++profile.bypass;
        return nullptr;
    }
    auto * e = new (memory) entry{};
    e->next = head;
    e->tensor = &w;
    e->buffer = w.buffer;
    e->data = w.data;
    e->offset = w.view_offs;
    e->type = w.type;
    std::memcpy(e->ne, w.ne, sizeof(e->ne));
    std::memcpy(e->nb, w.nb, sizeof(e->nb));
    e->index = j;
    e->nt = nt;
    e->kt = kt;
    e->variant = variant;
    e->version = 1;
    e->bytes = bytes;
    e->packed.data = reinterpret_cast<int8_t *>(e + 1);
    if (persistent) std::memcpy(e->packed.data + size_t(nt)*kt, static_cast<const char *>(w.data) + j*w.nb[1],
                source_bytes(w, j, nt));
    e->slot = bucket(w,j);
    e->chain = index[e->slot];
    index[e->slot] = e;
    head = e;
    profile.allocated += bytes;
    profile.peak = std::max(profile.peak, profile.allocated);
    return &e->packed;
}
} // namespace fpga
