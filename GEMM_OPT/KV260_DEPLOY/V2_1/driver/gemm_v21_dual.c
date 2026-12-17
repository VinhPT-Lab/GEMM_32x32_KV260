// SPDX-License-Identifier: GPL-2.0-only
// Standalone KV260 GEMM V2.1 simple-mode DMA owner. No userspace MMIO.
#include <linux/device.h>
#include <linux/dma-mapping.h>
#include <linux/pid.h>
#include <linux/fs.h>
#include <linux/io.h>
#include <linux/iopoll.h>
#include <linux/miscdevice.h>
#include <linux/mm.h>
#include <linux/sizes.h>
#include <linux/sched/signal.h>
#include <linux/platform_device.h>
#include <linux/module.h>
#include <linux/mutex.h>
#include <linux/of_platform.h>
#include <linux/uaccess.h>
#include "fpga-uapi.h"

#define CHUNKS 0
#define CONTROL 4
#define STATUS 8
#define TILE 12
#define BUSY 1
#define DONE 2
#define ERROR_BIT 4

#define CR 0
#define SR 4
#define ADDR 0x18
#define BTT 0x28
#define RESET 4
#define HALTED 1
#define IDLE 2
#define SG 8
#define IOC 0x1000
#define IRQ_MASK 0x7000
#define BAD (0x770 | 0x4000 | SG)

static DEFINE_MUTEX(gate);
static struct platform_device *pdev;
static const resource_size_t base[] = {0xa0000000, 0xa0010000, 0xa0020000, 0xa0030000};
static void __iomem *regs[4];
static struct gemm_region {
    void *cpu;
    dma_addr_t address;
    size_t size;
} buf[3];

static struct {
    bool leased, armed, started, poisoned;
    u32 tile, chunks, sent[2];
    struct pid *owner;
} job;

static void __iomem *channel(unsigned int ch)
{
    return regs[ch + 1] + (ch == 2 ? 0x30 : 0);
}

static bool dim(u32 x)
{
    return x >= 32 && x <= 128 && !(x & 31);
}

static bool gemm_complete(u32 sr)
{
    return (sr & (HALTED | IDLE | BAD | IOC)) == (IDLE | IOC);
}

static bool idle(void)
{
    int i;
    u32 sr;

    if (job.armed || (readl(regs[0] + STATUS) & (BUSY | ERROR_BIT)))
        return false;
    for (i = 0; i < 3; i++) {
        sr = readl(channel(i) + SR);
        if ((readl(channel(i) + CR) & RESET) || (sr & BAD) || !(sr & (HALTED | IDLE)))
            return false;
    }
    return true;
}

// A soft DMA reset cannot flush the accelerator. No shared reset is wired to software.
// Keep the module and its allocations pinned if an in-flight job is lost.
static void quarantine(void)
{
    int i;
    u32 cr;

    if (job.poisoned)
        return;
    job.poisoned = true;
    __module_get(THIS_MODULE);
    for (i = 0; i < 3; i++)
        writel(RESET, channel(i) + CR);
    for (i = 0; i < 3; i++)
        if (readl_poll_timeout(channel(i) + CR, cr, !(cr & RESET), 10, 100000))
            pr_err("gemm_v21: DMA%d reset timeout\n", i);
    pr_err("gemm_v21: incomplete job, quarantined until board reset and reboot\n");
}

static int launch(unsigned int ch, u32 len)
{
    void __iomem *dma;
    u32 sr, expected, m = job.tile & 255, n = job.tile >> 8;

    if (ch >= 3 || !dim(m) || !dim(n) || !job.chunks || job.chunks > 128)
        return -EINVAL;
    expected = ch == 2 ? 4*m*n : 64*(ch ? n : m);
    if (len != expected || len > buf[ch].size)
        return -EINVAL;
    dma = channel(ch);
    sr = readl(dma + SR);
    if ((sr & BAD) || !(sr & (IDLE | HALTED)))
        return -EIO;
    if (ch == 2) {
        if (!idle() || readl(regs[0] + TILE) != job.tile ||
            readl(regs[0] + CHUNKS) != job.chunks)
            return -EBUSY;
        job.armed = true;
        job.sent[0] = job.sent[1] = 0;
    } else {
        if (!job.started || job.sent[ch] >= job.chunks ||
            (job.sent[ch] && !gemm_complete(sr)) || (readl(regs[0] + STATUS) & ERROR_BIT))
            return -EIO;
        job.sent[ch]++;
    }
    writel(IRQ_MASK, dma + SR);
    if (readl(dma + SR) & (IOC | BAD))
        return -EIO;
    if (!(readl(dma + CR) & 1)) {
        writel(1, dma + CR);
        if (readl_poll_timeout(dma + SR, sr, !(sr & HALTED), 1, 10000))
            return -ETIMEDOUT;
    }
    writel(lower_32_bits(buf[ch].address), dma + ADDR);
    dma_wmb();
    writel(len, dma + BTT);
    return readl(dma + SR) & BAD ? -EIO : 0;
}

static int request(struct gemm_request *r)
{
    u32 off = r->index, v = r->value;
    int i;

    if (job.poisoned)
        return -EIO;
    switch (r->command) {
    case GEMM_IDLE:
        return idle() ? 0 : -EBUSY;
    case GEMM_WRITE:
        if (off == CONTROL) {
            if (v != 1 || !job.armed || job.started ||
                (readl(regs[0] + STATUS) & (ERROR_BIT | BUSY)) ||
                (readl(channel(2) + SR) & (BAD | HALTED)))
                return -EINVAL;
            writel(1, regs[0] + CONTROL);
            if ((readl(regs[0] + STATUS) & 7) != BUSY)
                return -EIO;
            job.started = true;
            return 0;
        }
        if (job.armed || (readl(regs[0] + STATUS) & BUSY))
            return -EBUSY;
        if (off == TILE && dim(v & 255) && dim(v >> 8))
            job.tile = v;
        else if (off == CHUNKS && v && v <= 128)
            job.chunks = v;
        else
            return -EINVAL;
        writel(v, regs[0] + off);
        return readl(regs[0] + off) == v ? 0 : -EIO;
    case GEMM_READ:
        if (off != STATUS && off != TILE && off != CHUNKS)
            return -EINVAL;
        r->value = readl(regs[0] + off);
        if (off == STATUS) {
            for (i = 0; i < 3; i++)
                r->dma_status[i] = readl(channel(i) + SR);
            if (gemm_complete(r->dma_status[2]))
                r->received = readl(channel(2) + BTT);
        }
        return 0;
    case GEMM_LAUNCH:
        return launch(off, v);
    case GEMM_FINISH:
        if (!job.started || job.sent[0] != job.chunks || job.sent[1] != job.chunks ||
            readl(regs[0] + STATUS) != DONE ||
            readl(channel(2) + BTT) != 4*(job.tile & 255)*(job.tile >> 8))
            return -EIO;
        for (i = 0; i < 3; i++)
            if (!gemm_complete(readl(channel(i) + SR)))
                return -EIO;
        dma_rmb();
        job.armed = job.started = false;
        job.tile = job.chunks = 0;
        return 0;
    case GEMM_ABORT:
        if (job.armed)
            quarantine();
        return -EIO;
    default:
        return -ENOTTY;
    }
}

static long gemm_ioctl(struct file *f, unsigned int cmd, unsigned long arg)
{
    struct gemm_info_ex ex = {};
    struct gemm_info_old old = {};
    struct gemm_request r;
    void __user *p = (void __user *)arg;
    int i, ret;

    if (task_tgid(current) != job.owner)
        return -EPERM;
    if (cmd == GEMM_GET_ABI)
        return put_user(GEMM_V21_ABI, (u32 __user *)p);
    if (cmd == GEMM_GET_EX || cmd == GEMM_GET_OLD) {
        old.size = buf[0].size;
        for (i = 0; i < 3; i++) {
            old.address[i] = ex.address[i] = buf[i].address;
            ex.size[i] = buf[i].size;
            old.size = min_t(u32, old.size, buf[i].size);
        }
        if (cmd == GEMM_GET_EX)
            return copy_to_user(p, &ex, sizeof(ex)) ? -EFAULT : 0;
        return copy_to_user(p, &old, sizeof(old)) ? -EFAULT : 0;
    }
    if (cmd != GEMM_REQUEST)
        return -ENOTTY;
    if (copy_from_user(&r, p, sizeof(r)))
        return -EFAULT;
    mutex_lock(&gate);
    ret = request(&r);
    mutex_unlock(&gate);
    if (!ret && r.command == GEMM_READ && copy_to_user(p, &r, sizeof(r)))
        return -EFAULT;
    return ret;
}

static int gemm_mmap(struct file *f, struct vm_area_struct *vma)
{
    unsigned long i = vma->vm_pgoff;
    if (task_tgid(current) != job.owner || i >= 3 ||
        !(vma->vm_flags & VM_SHARED) || (vma->vm_flags & VM_EXEC) ||
        vma->vm_end - vma->vm_start > buf[i].size)
        return -EINVAL;
    vma->vm_pgoff = 0;
    return dma_mmap_coherent(&pdev->dev, vma, buf[i].cpu, buf[i].address, buf[i].size);
}

static int gemm_open(struct inode *inode, struct file *file)
{
    int ret = 0;
    mutex_lock(&gate);
    if (job.leased || job.poisoned || !idle()) {
        ret = -EBUSY;
    } else {
        job.leased = true;
        job.owner = get_pid(task_tgid(current));
    }
    mutex_unlock(&gate);
    return ret;
}

static int gemm_release(struct inode *inode, struct file *file)
{
    int i;
    mutex_lock(&gate);
    if (job.armed)
        quarantine();
    if (!job.poisoned)
        for (i = 0; i < 3; i++)
            memset(buf[i].cpu, 0, buf[i].size);
    put_pid(job.owner);
    job.owner = NULL;
    job.leased = false;
    job.tile = job.chunks = 0;
    mutex_unlock(&gate);
    return 0;
}

static const struct file_operations ops = {
    .owner = THIS_MODULE, .open = gemm_open, .release = gemm_release,
    .unlocked_ioctl = gemm_ioctl, .mmap = gemm_mmap,
};
static struct miscdevice misc = {
    .minor = MISC_DYNAMIC_MINOR, .name = GEMM_V21_DEVICE, .fops = &ops, .mode = 0600,
};

static void cleanup(void)
{
    int i;
    for (i = 0; i < 3; i++)
        if (buf[i].cpu)
            dma_free_coherent(&pdev->dev, buf[i].size, buf[i].cpu, buf[i].address);
    for (i = 0; i < 4; i++)
        if (regs[i]) {
            iounmap(regs[i]);
            release_mem_region(base[i], SZ_64K);
        }
    put_device(&pdev->dev);
}

static int __init gemm_init(void)
{
    struct device_node *np;
    struct resource *res;
    int i, ret;
    u32 saved;

    BUILD_BUG_ON(sizeof(struct gemm_info_old) != 32);
    BUILD_BUG_ON(sizeof(struct gemm_info_ex) != 48);
    np = of_find_compatible_node(NULL, NULL, "vinhpt,kv260-gemm-v2-1");
    if (!np)
        return -ENODEV;
    pdev = of_find_device_by_node(np);
    of_node_put(np);
    if (!pdev)
        return -ENODEV;
    ret = -ENODEV;
    if (pdev->dev.driver || device_iommu_mapped(&pdev->dev))
        goto fail;
    for (i = 0; i < 4; i++) {
        res = platform_get_resource(pdev, IORESOURCE_MEM, i);
        if (!res || res->start != base[i] || resource_size(res) != SZ_64K)
            goto fail;
        if (!request_mem_region(base[i], SZ_64K, GEMM_V21_DEVICE)) {
            ret = -EBUSY;
            goto fail;
        }
        regs[i] = ioremap(base[i], SZ_64K);
        if (!regs[i]) {
            release_mem_region(base[i], SZ_64K);
            ret = -ENOMEM;
            goto fail;
        }
    }
    if (!idle())
        goto fail;
    saved = readl(regs[0] + TILE);
    if (!dim(saved & 255) || !dim(saved >> 8))
        goto fail;
    ret = dma_set_mask_and_coherent(&pdev->dev, DMA_BIT_MASK(32));
    if (ret)
        goto fail;
    for (i = 0; i < 3; i++) {
        buf[i].size = PAGE_ALIGN(i == 2 ? SZ_64K : SZ_8K);
        buf[i].cpu = dma_alloc_coherent(&pdev->dev, buf[i].size, &buf[i].address, GFP_KERNEL);
        if (!buf[i].cpu || !IS_ALIGNED(buf[i].address, 32) ||
            (u64)buf[i].address + buf[i].size > (1ULL << 32)) {
            ret = -ENOMEM;
            goto fail;
        }
    }
    ret = misc_register(&misc);
    if (!ret)
        return 0;
fail:
    cleanup();
    return ret;
}

static void __exit gemm_exit(void)
{
    misc_deregister(&misc);
    cleanup();
}
module_init(gemm_init);
module_exit(gemm_exit);
MODULE_LICENSE("GPL");
MODULE_DESCRIPTION("KV260 GEMM V2.1 exclusive coherent DMA staging");
