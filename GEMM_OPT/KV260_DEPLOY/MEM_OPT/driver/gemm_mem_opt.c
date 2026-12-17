// SPDX-License-Identifier: GPL-2.0-only
// Standalone KV260 GEMM MEM_OPT simple-mode DMA owner. No userspace MMIO.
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

#define JOB_BUSY BIT(24)
#define JOB_DONE BIT(25)
#define JOB_IDLE BIT(26)
#define CLEAR_ERROR BIT(28)
#define JOB_MASK (JOB_BUSY | JOB_IDLE | CLEAR_ERROR)
static const resource_size_t span[] = {SZ_4K, SZ_64K, SZ_64K, SZ_64K};
/* Minimum confirmed BTT width across the three simple DMA channels. */
static unsigned int btt_bits;
module_param(btt_bits, uint, 0444);
static u32 limit;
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
    bool leased, armed, poisoned;
    u32 cfg[4], next, sent[2];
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

    if (job.armed || (readl(regs[0]) & JOB_MASK) != JOB_IDLE)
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
            pr_err("gemm_mem_opt: DMA%d reset timeout\n", i);
    pr_err("gemm_mem_opt: incomplete job, quarantined until board reset and reboot\n");
}

static int launch(unsigned int ch, u32 len)
{
    void __iomem *dma;
    u32 sr, expected, m = job.cfg[1], k = job.cfg[2]*32, n = job.cfg[3]*32;

    if (ch >= 3 || job.next != 4 || m < 2 || m > 128 || !dim(n) || !k ||
        k > 512 || m*k > limit || n*k > limit || m*n > limit)
        return -EINVAL;
    expected = ch == 2 ? m*n : k*(ch ? n : m);
    if (len != expected || len > buf[ch].size)
        return -EINVAL;
    dma = channel(ch);
    sr = readl(dma + SR);
    if ((sr & BAD) || !(sr & (IDLE | HALTED)))
        return -EIO;
    if (ch == 2) {
        int i;
        if (!idle())
            return -EBUSY;
        for (i = 0; i < 4; i++)
            writel(job.cfg[i], regs[0] + 4*i);
        for (i = 0; i < 4; i++)
            if ((readl(regs[0] + 4*i) & (i ? ~0U : 0x3ffU)) != job.cfg[i])
                return -EIO;
        if ((readl(regs[0]) & JOB_MASK) != JOB_IDLE)
            return -EBUSY;
        job.armed = true;
        job.sent[0] = job.sent[1] = 0;
    } else {
        if (!job.armed || job.sent[ch] || (ch && !job.sent[0]))
            return -EINVAL;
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
        if (job.armed || off != 4*job.next || off > 12 ||
            (!off && v > 31) || (off == 4 && (v < 2 || v > 128)) ||
            (off == 8 && (!v || v > 16)) || (off == 12 && (!v || v > 4)))
            return -EINVAL;
        job.cfg[job.next++] = v;
        return 0;
    case GEMM_READ:
        if (off || !job.armed)
            return -EINVAL;
        for (i = 0; i < 3; i++)
            r->dma_status[i] = readl(channel(i) + SR);
        r->value = readl(regs[0]);
        r->received = gemm_complete(r->dma_status[2]) ? readl(channel(2) + BTT) : 0;
        return 0;
    case GEMM_LAUNCH:
        return launch(off, v);
    case GEMM_FINISH:
        if (!job.armed || !job.sent[0] || !job.sent[1] ||
            readl(channel(2) + BTT) != job.cfg[1]*job.cfg[3]*32)
            return -EIO;
        for (i = 0; i < 3; i++)
            if (!gemm_complete(readl(channel(i) + SR)))
                return -EIO;
        if ((readl(regs[0]) & (JOB_MASK | JOB_DONE)) != (JOB_IDLE | JOB_DONE))
            return -EIO;
        dma_rmb();
        job.armed = false;
        job.next = 0;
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
    if (cmd == GEMM_MEM_LIMIT)
        return put_user(limit, (u32 __user *)p);
    if (cmd == GEMM_GET_ABI)
        return put_user(GEMM_MEM_ABI, (u32 __user *)p);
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
    job.next = 0;
    mutex_unlock(&gate);
    return 0;
}

static const struct file_operations ops = {
    .owner = THIS_MODULE, .open = gemm_open, .release = gemm_release,
    .unlocked_ioctl = gemm_ioctl, .mmap = gemm_mmap,
};
static struct miscdevice misc = {
    .minor = MISC_DYNAMIC_MINOR, .name = GEMM_MEM_DEVICE, .fops = &ops, .mode = 0600,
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
            release_mem_region(base[i], span[i]);
        }
    put_device(&pdev->dev);
}

static int __init gemm_init(void)
{
    struct device_node *np;
    struct resource *res;
    int i, ret;


    if (btt_bits < 14 || btt_bits > 26)
        return -EINVAL;
    limit = btt_bits == 14 ? SZ_16K - 32 : SZ_16K;
    BUILD_BUG_ON(sizeof(struct gemm_info_old) != 32);
    BUILD_BUG_ON(sizeof(struct gemm_info_ex) != 48);
    np = of_find_compatible_node(NULL, NULL, "vinhpt,kv260-gemm-mem-opt");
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
        if (!res || res->start != base[i] || resource_size(res) != span[i])
            goto fail;
        if (!request_mem_region(base[i], span[i], GEMM_MEM_DEVICE)) {
            ret = -EBUSY;
            goto fail;
        }
        regs[i] = ioremap(base[i], span[i]);
        if (!regs[i]) {
            release_mem_region(base[i], span[i]);
            ret = -ENOMEM;
            goto fail;
        }
    }
    if (!idle())
        goto fail;
    ret = dma_set_mask_and_coherent(&pdev->dev, DMA_BIT_MASK(32));
    if (ret)
        goto fail;
    for (i = 0; i < 3; i++) {
        buf[i].size = PAGE_ALIGN(SZ_16K);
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
MODULE_DESCRIPTION("KV260 GEMM MEM_OPT exclusive coherent DMA staging");
