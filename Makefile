# SPDX-License-Identifier: (GPL-2.0+ OR MIT)
#
# Convenience wrapper.  The kernel build itself reads Kbuild.
#
#   make                build against the running kernel's headers
#   make KDIR=...       build against another kernel's build directory
#   make install        register and build/install with DKMS
#   make uninstall      remove the DKMS module

KDIR ?= /lib/modules/$(shell uname -r)/build
PWD  := $(shell pwd)
DKMS_PACKAGE := rkmpp
DKMS_VERSION := 1.0.0-venc-hold

.PHONY: all modules install uninstall clean

all: modules

modules:
	$(MAKE) -C $(KDIR) M=$(PWD) MPP_VERSION=$(DKMS_VERSION) modules

install:
	dkms install . --force

uninstall:
	-dkms remove $(DKMS_PACKAGE)/$(DKMS_VERSION) --all

clean:
	$(MAKE) -C $(KDIR) M=$(PWD) clean
