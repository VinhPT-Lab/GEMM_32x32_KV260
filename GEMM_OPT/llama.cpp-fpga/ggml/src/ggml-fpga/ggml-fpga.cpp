#include "ggml-fpga.h"
#include "ggml-backend-impl.h"
#include "fpga-internal.h"

#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <map>
#include <string>
#include <tuple>
#include <new>

namespace fpga {

bool flag(const char * name) {
    const char * value = std::getenv(name);
    return value && std::strcmp(value, "1") == 0;
}

static runtime & hardware() {
    static runtime instance;
    return instance;
}
static const bool profiling = flag("GGML_FPGA_PROFILE");

static bool metadata(ggml_op op) {
    return op == GGML_OP_NONE || op == GGML_OP_VIEW || op == GGML_OP_RESHAPE ||
           op == GGML_OP_TRANSPOSE || op == GGML_OP_PERMUTE;
}

static bool standard_buffer(ggml_backend_buffer_type_t type) {
    return type == ggml_backend_cpu_buffer_type() ||
           (ggml_backend_buft_is_host(type) && std::strcmp(ggml_backend_buft_name(type), "CPU_Mapped") == 0);
}

const char * reject(const ggml_tensor & op) {
    if (op.op != GGML_OP_MUL_MAT || !op.src[0] || !op.src[1]) {
        return "operator";
    }
    const auto & w = *op.src[0];
    const auto & x = *op.src[1];
    if (x.ne[1] < 32) {
        return "small_m";
    }
    if (w.ne[0] < 1 || w.ne[0] > 8192 || w.ne[1] < 1 || x.ne[0] != w.ne[0] ||
        op.ne[0] != w.ne[1] || op.ne[1] != x.ne[1]) {
        return "shape";
    }
    // Extra formats only for static model projections, never dynamic attention operands.
    const bool extended = selected() != mode::mem_opt && w.op == GGML_OP_NONE && w.buffer &&
        ggml_backend_buffer_get_usage(w.buffer) == GGML_BACKEND_BUFFER_USAGE_WEIGHTS &&
        (w.type == GGML_TYPE_Q5_0 || w.type == GGML_TYPE_Q5_1 || w.type == GGML_TYPE_Q4_1 ||
         w.type == GGML_TYPE_Q2_K || w.type == GGML_TYPE_Q3_K || w.type == GGML_TYPE_F16 ||
         w.type == GGML_TYPE_BF16 || w.type == GGML_TYPE_F32);
    if (x.type != GGML_TYPE_F32 || op.type != GGML_TYPE_F32 ||
        (!extended && w.type != GGML_TYPE_Q4_K && w.type != GGML_TYPE_Q6_K && w.type != GGML_TYPE_Q4_0 &&
         w.type != GGML_TYPE_Q5_K && w.type != GGML_TYPE_Q8_0) ||
        (w.type != GGML_TYPE_F32 && !ggml_get_type_traits(w.type)->to_float) || w.ne[0] % ggml_blck_size(w.type)) {
        return "dtype";
    }
    if (op.src[2] || op.src[3] || ggml_prec_get_acc(&op) != GGML_PREC_UNDEFINED ||
        ggml_prec_get_src(&op, 0) != GGML_PREC_UNDEFINED || ggml_prec_get_src(&op, 1) != GGML_PREC_UNDEFINED) {
        return "precision";
    }
    for (const auto * t : { &x, &w, &op }) {
        if (t->ne[2] != 1 || t->ne[3] != 1 || t->ne[0] > INT64_MAX/4/t->ne[1] ||
            !ggml_is_contiguous(t) || t->nb[0] != ggml_type_size(t->type) ||
            t->nb[1] != ggml_row_size(t->type, t->ne[0])) {
            return "layout";
        }
        if (t->buffer && !standard_buffer(ggml_backend_buffer_get_type(t->buffer))) {
            return "buffer";
        }
    }
    if (extended && (w.ne[0] < 64 || w.ne[1] < 32 || double(x.ne[1])*w.ne[0]*w.ne[1] < 262144))
        return "small_projection";
    return nullptr;
}

stats * phase_stats = nullptr;
struct context {
    stats p;
    cache panels{cache_limit(), p, available, true};
    std::map<std::tuple<int64_t, int64_t, int64_t>, uint64_t> shapes;
    context() { p.enabled = profiling; panels.variant = selected(); }
};

static std::map<std::string, uint64_t> rejected;
static std::mutex report_lock;
static std::map<std::string,uint64_t> details;

static void release(ggml_backend_t backend) {
    auto * ctx = static_cast<context *>(backend->context);
    const stats & p = ctx->p;
    if (p.enabled) {
        std::lock_guard<std::mutex> guard(report_lock);
        std::fprintf(stderr, "FPGA_PROFILE {\"useful\":%.0f,\"physical\":%.0f", p.useful, p.physical);
#define FPGA_FIELD(key) std::fprintf(stderr, ",\"" #key "\":%llu", (unsigned long long) p.key)
        std::fprintf(stderr, ",\"mode\":\"%s\"", selected() == mode::mem_opt ? "mem_opt" : "v21");
        FPGA_FIELD(table_hits); FPGA_FIELD(table_misses);
        FPGA_FIELD(checked); FPGA_FIELD(mismatches); FPGA_FIELD(clipped); FPGA_FIELD(shift_ns); FPGA_FIELD(verify_ns);
        FPGA_FIELD(dma_transactions); FPGA_FIELD(software_tiles); FPGA_FIELD(accumulation); FPGA_FIELD(endpoints);
        FPGA_FIELD(calls); FPGA_FIELD(jobs); FPGA_FIELD(hits); FPGA_FIELD(misses);
        FPGA_FIELD(bypass); FPGA_FIELD(evicted); FPGA_FIELD(allocated); FPGA_FIELD(peak);
        FPGA_FIELD(feature); FPGA_FIELD(weight); FPGA_FIELD(output);
        FPGA_FIELD(w_deq); FPGA_FIELD(w_quant); FPGA_FIELD(w_pack);
        FPGA_FIELD(x_quant); FPGA_FIELD(x_pack); FPGA_FIELD(lookup); FPGA_FIELD(config);
    FPGA_FIELD(unpack_deq); FPGA_FIELD(cpu_prepare); FPGA_FIELD(failed_jobs);
    FPGA_FIELD(x_panels); FPGA_FIELD(x_elements);
        FPGA_FIELD(job); FPGA_FIELD(submit); FPGA_FIELD(poll);
        FPGA_FIELD(unpack); FPGA_FIELD(deq); FPGA_FIELD(total);
        FPGA_FIELD(dma_feature); FPGA_FIELD(dma_weight); FPGA_FIELD(dma_result);
        FPGA_FIELD(dma_input_copy);
        FPGA_FIELD(dma_wall); FPGA_FIELD(dma_copy); FPGA_FIELD(dma_arm); FPGA_FIELD(dma_yield);
        FPGA_FIELD(hardware); FPGA_FIELD(worker_thread); FPGA_FIELD(lookup_thread); FPGA_FIELD(copy_thread);
#undef FPGA_FIELD
        std::fprintf(stderr, ",\"shapes_mkn\":[");
        bool comma = false;
        for (const auto & pair : ctx->shapes) {
            auto [m,k,n] = pair.first;
            std::fprintf(stderr, "%s[%lld,%lld,%lld,%llu]", comma ? "," : "", (long long) m,
                         (long long) k, (long long) n, (unsigned long long) pair.second);
            comma = true;
        }
        std::fprintf(stderr, "],\"rejected_probes\":{");
        comma = false;
        for (const auto & pair : rejected) {
            std::fprintf(stderr, "%s\"%s\":%llu", comma ? "," : "", pair.first.c_str(), (unsigned long long) pair.second);
            comma = true;
        }
        std::fprintf(stderr, "},\"reject_details\":{");
    comma = false;
    for (const auto & item : details) {
        std::fprintf(stderr,"%s\"%s\":%llu",comma?",":"",item.first.c_str(),(unsigned long long)item.second);
        comma = true;
    }
    std::fprintf(stderr, "}}\n");
    }
    if (phase_stats == &ctx->p) phase_stats = nullptr;
    delete ctx;
    delete backend;
}

static ggml_status compute(ggml_backend_t backend, ggml_cgraph * graph) {
    auto & ctx = *static_cast<context *>(backend->context);
    std::lock_guard<std::mutex> guard(hardware().lock);
    if (ctx.p.enabled) phase_stats = &ctx.p;
    timer elapsed(ctx.p.enabled, ctx.p.total);
    try {
        auto & panels = ctx.panels;
        for (int i = 0; i < ggml_graph_n_nodes(graph); ++i) {
            auto & node = *ggml_graph_node(graph, i);
            if (!(node.flags & GGML_TENSOR_FLAG_COMPUTE) || metadata(node.op)) {
                continue;
            }
            const uint64_t hits = ctx.p.hits, misses = ctx.p.misses;
            if (!hardware().healthy || reject(node) || available() < scratch || !multiply(node, hardware(), panels)) {
                panels.trim(0);
                return GGML_STATUS_FAILED;
            }
            if (ctx.p.enabled) {
                if (flag("GGML_FPGA_TRACE")) {
                    std::fprintf(stderr,"ACCEL %p %lld %lld %lld %llu %llu\n",(void *)&node,
                        (long long)node.ne[1],(long long)node.src[0]->ne[0],(long long)node.ne[0],
                        (unsigned long long)(ctx.p.hits-hits),(unsigned long long)(ctx.p.misses-misses));
                }
                ++ctx.shapes[{node.ne[1],node.src[0]->ne[0],node.ne[0]}];
            }
        }
        return GGML_STATUS_SUCCESS;
    } catch (const std::bad_alloc &) {
        ctx.panels.trim(0);
        return GGML_STATUS_ALLOC_FAILED;
    } catch (...) {
        ctx.panels.trim(0);
        return GGML_STATUS_FAILED;
    }
}

static ggml_backend_t init(ggml_backend_dev_t dev, const char *) {
    static ggml_guid guid = { 0xfa,0x2c,0x60,0x17,0x3a,0x58,0x41,0x29,0xb7,0x85,0x09,0x86,0xe4,0xc0,0xaa,0x21 };
    ggml_backend_i iface = {};
    iface.get_name = [](ggml_backend_t) { return "FPGA"; };
    iface.free = release;
    iface.graph_compute = compute;
    if (!hardware().healthy) {
        return nullptr;
    }
    auto * ctx = new (std::nothrow) context;
    auto * backend = ctx ? new (std::nothrow) ggml_backend{ &guid, iface, dev, ctx } : nullptr;
    if (!backend) {
        delete ctx;
    }
    return backend;
}

static ggml_backend_device_i device_interface() {
    ggml_backend_device_i d = {};
    d.get_name = [](ggml_backend_dev_t) { return "FPGA"; };
    d.get_description = [](ggml_backend_dev_t) { return selected() == mode::mem_opt ? "KV260 MEM_OPT INT8" : "KV260 GEMM V2.1 (approximate INT8)"; };
    d.get_memory = [](ggml_backend_dev_t, size_t * free, size_t * total) { *free = *total = 0; };
    d.get_type = [](ggml_backend_dev_t) { return GGML_BACKEND_DEVICE_TYPE_ACCEL; };
    d.get_props = [](ggml_backend_dev_t dev, ggml_backend_dev_props * props) {
        *props = {};
        props->name = dev->iface.get_name(dev);
        props->description = dev->iface.get_description(dev);
        props->type = dev->iface.get_type(dev);
    };
    d.init_backend = init;
    d.get_buffer_type = [](ggml_backend_dev_t) { return ggml_backend_cpu_buffer_type(); };
    d.supports_buft = [](ggml_backend_dev_t, ggml_backend_buffer_type_t type) {
        return standard_buffer(type);
    };
    // GGML asks higher-priority devices explicitly when the weights reside on CPU.
    d.offload_op = [](ggml_backend_dev_t, const ggml_tensor * op) {
        return selected() == mode::v21 && hardware().healthy && !reject(*op) &&
               double(op->ne[1])*op->ne[0]*op->src[0]->ne[0] >= 262144;
    };
    d.supports_op = [](ggml_backend_dev_t, const ggml_tensor * op) {
        if (metadata(op->op)) {
            return true;
        }
        const char * reason = hardware().healthy ? reject(*op) : "offline";
        if (!reason && available() < scratch) {
            reason = "memory";
        }
        if (reason && profiling && op->op == GGML_OP_MUL_MAT) {
            std::lock_guard<std::mutex> guard(report_lock);
            try {
                ++rejected[reason];
                if (op->src[0] && op->src[1]) {
                    const auto & w = *op->src[0], & x = *op->src[1];
                    char key[256];
                    std::snprintf(key,sizeof(key),"%s/%s/%s/%s/%lld/%lld/%lld/%lld/%lld",reason,
                        ggml_type_name(w.type),ggml_type_name(x.type),ggml_type_name(op->type),
                        (long long)x.ne[1],(long long)w.ne[0],(long long)w.ne[1],
                        (long long)op->ne[2],(long long)op->ne[3]);
                    ++details[key];
                }
            } catch (const std::bad_alloc &) {}
        }
        return !reason;
    };
    return d;
}

static size_t count(ggml_backend_reg_t) {
    static const bool probed = [] {
        if (selected() != mode::off) {
#ifdef GGML_FPGA_DRIVER
            if (selected() != mode::v21) return false;
#endif
            hardware().variant = selected();
            try {
                hardware().io = probe_linux();
                hardware().healthy = hardware().io && hardware().io->idle();
            } catch (...) {
                hardware().healthy = false;
            }
        }
        return hardware().healthy.load();
    }();
    return probed && hardware().healthy ? 1 : 0;
}

static ggml_backend_dev_t device(ggml_backend_reg_t reg, size_t index) {
    static ggml_backend_device dev = { device_interface(), reg, nullptr };
    return index == 0 && count(reg) ? &dev : nullptr;
}
} // namespace fpga

ggml_backend_reg_t ggml_backend_fpga_reg() {
    static ggml_backend_reg reg = { GGML_BACKEND_API_VERSION, {
        [](ggml_backend_reg_t) { return "FPGA"; }, fpga::count, fpga::device, nullptr
    }, nullptr };
    return &reg;
}

GGML_BACKEND_DL_IMPL(ggml_backend_fpga_reg)
