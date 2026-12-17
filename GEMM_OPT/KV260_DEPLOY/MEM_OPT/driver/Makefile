ifneq ($(KERNELRELEASE),)
obj-m += gemm_mem_opt.o
ccflags-y += -I$(src)
else
KDIR ?= /lib/modules/$(shell uname -r)/build
.PHONY: all module clean
all: module
module:
	$(MAKE) -C "$(KDIR)" M="$(CURDIR)" modules
clean:
	$(MAKE) -C "$(KDIR)" M="$(CURDIR)" clean
endif
