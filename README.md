# rkmpp-dkms

DKMS packaging of the Rockchip MPP media driver (`rk_vcodec`) and its OS
abstraction helper (`mpp_osal`), ported from the Rockchip BSP/ACK kernel tree
(`drivers/media/platform/rockchip/{mpp,mpp_osal}`).

The driver exposes `/dev/mpp_service`, which is what the Rockchip MPP
userspace stack (and FFmpeg/libavcodec's `rkmpp` wrappers) uses for hardware
decoding/encoding on RK3588 and the other MPP SoCs.

## NanoPi NEO3 rev02 on RK3328

This branch holds one enable reference on `sclk_venc_core` from MPP
service probe through subdriver removal. The rate stays under the board's
clock configuration. The reference remains active during runtime idle.
Leave the standalone `sbc_venc_clock` helper unloaded.

On RK3328 the service requires an enabled `rockchip,vpu-encoder-v2`
node linked to it by `rockchip,srv`. Probe fails if that node or the
named core clock is missing. This branch assumes an encoder is present
even if the application only wants decoding.

On the existing rev02 MPP board DTS, use these properties on
`vepu@ff340000`. Keep the IOMMU clocks unchanged.

```dts
clocks = <&cru ACLK_H264>, <&cru HCLK_H264>, <&cru SCLK_VENC_CORE>;
clock-names = "aclk_vcodec", "hclk_vcodec", "sclk_venc_core";
```

Manual testing on Armbian `6.18.64-current-rockchip64` covered four
640x480 H.264 runs with 480 decoded frames on one boot. Idle enable
counts returned to 1/0/0 for core, ACLK and HCLK. Automatic loading
and DKMS installation still need testing on a spare image.

## Requirements

- Linux 6.12 or newer kernel headers/build tree.
- `dkms`, `make`, and the kernel's compiler.
- Device tree nodes compatible with the driver.  **The module cannot create
  devices by itself.**  Mainline RK3588 DTS files describe the V4L2 stateless
  `rockchip,rk3588-vdec` devices, not the MPP service.  The MPP nodes
  (`rockchip,mpp-service`, `rockchip,rkv-decoder-v2`, `rockchip,rkvenc-core`,
  ...) must come from the Rockchip BSP DTS or an equivalent overlay; the
  `mekotronics` board tree provides them in `rk3588-rockchip-media.dtsi`.
  The driver binds to the `rockchip,mpp-service` / `rockchip,rkv-decoder-v2` /
  `rockchip,rkvenc-*` compatible strings only.

## Verified build targets

- Linux 7.2 with mainline Rockchip IOMMU/PM-domain interfaces (generic
  fallbacks active).
- Linux 7.1 ACK with the Rockchip BSP helper exports (in-tree helpers used).

## Build and install

DKMS:

```sh
sudo dkms install .
```

or via the wrapper:

```sh
make install
```

Build against a specific kernel tree without DKMS:

```sh
make KDIR=/path/to/kernel/build
```

Standalone build script (works for in-tree and O= kernel builds):

```sh
./scripts/build.sh -o /path/to/kernel/build /path/to/kernel/source
```

The script reads the target architecture from `.config`, auto-detects the
cross compiler (`ARCH`/`CROSS_COMPILE` can be overridden), builds the kernel's
`vmlinux` and modules if `Module.symvers` is missing, then produces
`rk_vcodec.ko` and `mpp_osal.ko` in this directory.  Use `--no-prepare` to
refuse building the kernel and require it to be built already.

It refuses a kernel whose `.config` already enables
`CONFIG_ROCKCHIP_MPP_SERVICE`/`CONFIG_ROCKCHIP_MPP_OSAL` (`y` or `m`): the
in-tree driver exports the same symbols, so modpost rejects the external
module with "exported twice".  Use the in-tree driver on such kernels, or
rebuild the kernel without those options.

Remove:

```sh
sudo dkms remove rkmpp/1.0.0-venc-hold --all
```

## Kernel interface compatibility

The in-tree build depends on private helpers exported by the Rockchip BSP
IOMMU and PM-domain drivers:

- `rockchip_iommu_enable/disable/is_enabled/mask_irq/unmask_irq/force_reset`
- `rockchip_pmu_pd_on/off/is_on`, `rockchip_pmu_idle_request`,
  `rockchip_save_qos`, `rockchip_restore_qos`

Mainline kernels do not export these.  `compat/mpp_kernel_compat.h` uses them
when the target kernel headers provide them, and otherwise supplies generic
fallbacks:

- IOMMU enable/disable is already handled by the in-tree Rockchip IOMMU
  driver through `->attach_dev()` and the runtime-PM device link created from
  the `iommus` phandle; the fallbacks are no-ops.
- Power-domain on/off is handled by genpd through the consumer's runtime PM;
  the fallbacks report the domain as on and do not touch it directly.
- QoS save/restore and idle requests are performance hints and become no-ops.
- A forced MMU reset is unavailable; the affected rkvdec2 recovery paths fall
  back to a full codec reset.

This keeps the module from poking at hardware registers owned by the in-tree
IOMMU/PM-domain drivers, which would corrupt their state.

## Notes

- The in-tree Kconfig is not used: out-of-tree builds cannot enable new
  `CONFIG_` symbols.  All supported SoC and codec blocks are compiled in and
  selected at runtime by the device tree.
- Do not load this module on a kernel that already has `rk_vcodec` built in
  (for example a Rockchip BSP kernel).  Use one or the other.
- The module is dual-licensed MIT/GPL, matching the source files.
