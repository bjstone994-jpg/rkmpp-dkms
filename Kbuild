# SPDX-License-Identifier: (GPL-2.0+ OR MIT)
#
# Out-of-tree (DKMS) build for the Rockchip MPP media driver.
#
# The in-tree Kconfig is intentionally not used: DKMS installs cannot change
# the kernel .config, so every supported SoC/device block is compiled in and
# selected at runtime through the device tree compatible strings.

obj-m += rk_vcodec.o
obj-m += mpp_osal.o

rk_vcodec-y := \
	src/mpp_service.o \
	src/mpp_common.o \
	src/mpp_iommu.o \
	src/mpp_rkvdec.o \
	src/mpp_rkvdec2.o \
	src/mpp_rkvdec2_link.o \
	src/mpp_rkvenc.o \
	src/mpp_rkvenc2.o \
	src/mpp_vdpu1.o \
	src/mpp_vepu1.o \
	src/mpp_vdpu2.o \
	src/mpp_vepu2.o \
	src/mpp_iep2.o \
	src/mpp_jpgdec.o \
	src/mpp_jpgenc.o \
	src/mpp_av1dec.o \
	src/mpp_vdpp.o \
	src/hack/mpp_hack_px30.o \
	src/hack/mpp_hack_rk3576.o

mpp_osal-y := src/osal/mpp_osal.o

# The rk3568 workarounds are #included by mpp_rkvdec2*.c, not built directly.

# With O=, Kbuild changes to $(objtree) before running the compiler, so the
# module path must be absolute.  KBUILD_EXTMOD is set to the M= argument.
mpp_dir := $(if $(KBUILD_EXTMOD),$(KBUILD_EXTMOD),$(CURDIR))

ccflags-y += -I$(mpp_dir)/src -I$(mpp_dir)/compat -I$(mpp_dir)

# Kconfig equivalents.  All SoC blocks are built; the per-SoC Kconfig symbols
# only gate which sub-driver objects are compiled in the in-tree build.
mpp_configs := \
	ROCKCHIP_MPP_SERVICE \
	ROCKCHIP_MPP_RKVDEC \
	ROCKCHIP_MPP_RKVDEC2 \
	ROCKCHIP_MPP_RKVENC \
	ROCKCHIP_MPP_RKVENC2 \
	ROCKCHIP_MPP_VDPU1 \
	ROCKCHIP_MPP_VEPU1 \
	ROCKCHIP_MPP_VDPU2 \
	ROCKCHIP_MPP_VEPU2 \
	ROCKCHIP_MPP_IEP2 \
	ROCKCHIP_MPP_JPGDEC \
	ROCKCHIP_MPP_JPGENC \
	ROCKCHIP_MPP_AV1DEC \
	ROCKCHIP_MPP_VDPP

mpp_socs := \
	CPU_PX30 \
	CPU_RK3528 \
	CPU_RK3562 \
	CPU_RK3576 \
	CPU_RK3588 \
	CPU_RV1126 \
	CPU_RV1126B

ccflags-y += $(addprefix -DCONFIG_,$(mpp_configs) $(mpp_socs))

ifneq ($(CONFIG_PROC_FS),)
ccflags-y += -DCONFIG_ROCKCHIP_MPP_PROC_FS
endif

# Use the in-tree Rockchip private helpers when the running kernel exports
# them; otherwise compat/mpp_kernel_compat.h provides generic fallbacks.
mpp_have_rockchip_iommu := $(shell \
	test -f $(srctree)/include/soc/rockchip/rockchip_iommu.h && \
	grep -qs rockchip_iommu_enable \
		$(srctree)/include/soc/rockchip/rockchip_iommu.h && echo y)
mpp_have_rockchip_pm_domain := $(shell \
	test -f $(srctree)/include/soc/rockchip/pm_domains.h && \
	grep -qs rockchip_pmu_pd_on \
		$(srctree)/include/soc/rockchip/pm_domains.h && echo y)

ifeq ($(mpp_have_rockchip_iommu),y)
ccflags-y += -DMPP_HAVE_ROCKCHIP_IOMMU
endif
ifeq ($(mpp_have_rockchip_pm_domain),y)
ccflags-y += -DMPP_HAVE_ROCKCHIP_PM_DOMAIN
endif

MPP_VERSION ?= 1.0.0-venc-hold
ccflags-y += -DMPP_VERSION='"$(MPP_VERSION)"'
