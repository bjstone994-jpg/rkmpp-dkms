#!/usr/bin/env bash
# SPDX-License-Identifier: (GPL-2.0+ OR MIT)
#
# Build rk_vcodec.ko and mpp_osal.ko against a given kernel tree.
#
# Usage: scripts/build.sh [options] <kernel-source-dir>
#
# Options:
#   -a ARCH             target arch (default: detected from kernel .config)
#   -c CROSS_COMPILE    toolchain prefix (default: auto-detected)
#   -o KBUILD_OUTPUT    kernel build output directory for O= builds
#   -j JOBS             parallel jobs (default: nproc)
#       --no-prepare    fail instead of building the kernel when Module.symvers
#                       is missing
#   -h, --help          show this help
#
# Environment: ARCH, CROSS_COMPILE, KBUILD_OUTPUT, JOBS, MPP_VERSION.
#
# The kernel must be configured (.config).  If it has not been built yet, the
# script builds its modules first so that Module.symvers exists; otherwise the
# resulting .ko cannot be resolved against the kernel's exported symbols.
# On success every built .ko is copied to out/ in the source tree.

set -u -o pipefail

die() {
	printf 'error: %s\n' "$*" >&2
	exit 1
}

note() {
	printf '==> %s\n' "$*"
}

usage() {
	sed -n '3,22p' "$0" | sed 's/^# \{0,1\}//'
}

KERNEL_DIR=
ARCH_ARG=${ARCH:-}
CROSS_ARG=${CROSS_COMPILE:-}
OUT_DIR=${KBUILD_OUTPUT:-${O:-}}
JOBS=${JOBS:-$(nproc)}
AUTO_PREPARE=1

while [ $# -gt 0 ]; do
	case "$1" in
	-a)
		[ $# -ge 2 ] || die "-a needs an argument"
		ARCH_ARG=$2
		shift 2
		;;
	-a*)
		ARCH_ARG=${1#-a}
		shift
		;;
	-c)
		[ $# -ge 2 ] || die "-c needs an argument"
		CROSS_ARG=$2
		shift 2
		;;
	-c*)
		CROSS_ARG=${1#-c}
		shift
		;;
	-o)
		[ $# -ge 2 ] || die "-o needs an argument"
		OUT_DIR=$2
		shift 2
		;;
	-o*)
		OUT_DIR=${1#-o}
		shift
		;;
	-j)
		[ $# -ge 2 ] || die "-j needs an argument"
		JOBS=$2
		shift 2
		;;
	-j*)
		JOBS=${1#-j}
		shift
		;;
	--no-prepare)
		AUTO_PREPARE=0
		shift
		;;
	-h | --help)
		usage
		exit 0
		;;
	-*)
		die "unknown option: $1"
		;;
	*)
		[ -z "$KERNEL_DIR" ] || die "only one kernel source directory is accepted"
		KERNEL_DIR=$1
		shift
		;;
	esac
done

[ -n "$KERNEL_DIR" ] || {
	usage >&2
	exit 2
}

case "$JOBS" in
'' | *[!0-9]*) die "invalid job count: $JOBS" ;;
esac

KERNEL_DIR=$(realpath "$KERNEL_DIR") || die "cannot resolve $KERNEL_DIR"
[ -f "$KERNEL_DIR/Makefile" ] || die "not a kernel tree: $KERNEL_DIR"

if [ -n "$OUT_DIR" ]; then
	OUT_DIR=$(realpath "$OUT_DIR") || die "cannot resolve $OUT_DIR"
fi
OBJ_DIR=${OUT_DIR:-$KERNEL_DIR}

[ -f "$OBJ_DIR/.config" ] ||
	die "kernel is not configured: $OBJ_DIR/.config not found (run 'make defconfig' first)"

# An out-of-tree copy cannot coexist with the in-tree driver: both export the
# same symbols, and modpost rejects the module with "exported twice".
mpp_conflicts=$(grep -E '^CONFIG_ROCKCHIP_MPP_(SERVICE|OSAL)=[ym]' "$OBJ_DIR/.config" || true)
if [ -n "$mpp_conflicts" ]; then
	printf 'error: target kernel already provides the Rockchip MPP driver:\n' >&2
	printf '%s\n' "$mpp_conflicts" | sed 's/^/  /' >&2
	die "refusing to build a duplicate; use the in-tree driver or rebuild the kernel without CONFIG_ROCKCHIP_MPP_SERVICE/CONFIG_ROCKCHIP_MPP_OSAL"
fi

detect_arch() {
	local cfg="$OBJ_DIR/.config" arch sym

	for arch in arm64 arm x86 riscv powerpc s390 mips loongarch; do
		case "$arch" in
		arm64) sym=ARM64 ;;
		arm) sym=ARM ;;
		x86) sym=X86_64 ;;
		riscv) sym=RISCV ;;
		powerpc) sym=PPC64 ;;
		s390) sym=S390 ;;
		mips) sym=MIPS ;;
		loongarch) sym=LOONGARCH ;;
		esac
		if grep -q "^CONFIG_${sym}=y" "$cfg"; then
			# 32-bit x86 also sets CONFIG_X86_64=n; ARCH is still x86.
			printf '%s\n' "$arch"
			return 0
		fi
	done

	# CONFIG_X86_64=n with CONFIG_X86_32=y
	grep -q '^CONFIG_X86_32=y' "$cfg" && {
		printf 'x86\n'
		return 0
	}

	return 1
}

if [ -n "$ARCH_ARG" ]; then
	ARCH_TARGET=$ARCH_ARG
else
	ARCH_TARGET=$(detect_arch) ||
		die "cannot detect target arch from $OBJ_DIR/.config; pass -a ARCH"
fi

pick_cross() {
	local candidate
	for candidate in "$@"; do
		if command -v "${candidate}gcc" >/dev/null 2>&1; then
			printf '%s\n' "$candidate"
			return 0
		fi
	done
	return 1
}

host_arch=$(uname -m)
case "$ARCH_TARGET" in
arm64) native_arches="aarch64 arm64" ;;
arm) native_arches="arm armv7l armv6l" ;;
x86) native_arches="x86_64 amd64 i686 i386" ;;
riscv) native_arches="riscv64 riscv32" ;;
*) native_arches="$ARCH_TARGET" ;;
esac

if [ -n "$CROSS_ARG" ]; then
	CROSS_COMPILE_ARG=$CROSS_ARG
else
	is_native=0
	for a in $native_arches; do
		[ "$host_arch" = "$a" ] && is_native=1
	done

	if [ "$is_native" -eq 1 ]; then
		CROSS_COMPILE_ARG=
	else
		case "$ARCH_TARGET" in
		arm64)
			CROSS_COMPILE_ARG=$(pick_cross aarch64-linux-gnu- \
				aarch64-none-linux-gnu- aarch64-linux-android-) ||
				die "no aarch64 cross compiler found; pass -c CROSS_COMPILE"
			;;
		arm)
			CROSS_COMPILE_ARG=$(pick_cross arm-linux-gnueabihf- \
				arm-none-linux-gnueabihf- arm-linux-gnueabi-) ||
				die "no arm cross compiler found; pass -c CROSS_COMPILE"
			;;
		x86)
			CROSS_COMPILE_ARG=$(pick_cross i686-linux-gnu-) ||
				die "no i686 cross compiler found; pass -c CROSS_COMPILE"
			;;
		*)
			die "set CROSS_COMPILE for arch $ARCH_TARGET"
			;;
		esac
	fi
fi

MAKE_ARGS=(-C "$KERNEL_DIR" ARCH="$ARCH_TARGET")
[ -n "$CROSS_COMPILE_ARG" ] && MAKE_ARGS+=(CROSS_COMPILE="$CROSS_COMPILE_ARG")
[ "$OBJ_DIR" != "$KERNEL_DIR" ] && MAKE_ARGS+=(O="$OBJ_DIR")

if [ ! -f "$OBJ_DIR/Module.symvers" ]; then
	if [ "$AUTO_PREPARE" -eq 0 ]; then
		die "Module.symvers missing in $OBJ_DIR; build that kernel first"
	fi
	note "Module.symvers missing; building kernel (this can take a while)"
	make "${MAKE_ARGS[@]}" -j"$JOBS" vmlinux modules ||
		die "kernel build failed"
	[ -f "$OBJ_DIR/Module.symvers" ] ||
		die "kernel build did not produce $OBJ_DIR/Module.symvers"
fi

MPP_DIR=$(cd "$(dirname "$0")/.." && pwd)
[ -f "$MPP_DIR/Kbuild" ] || die "Kbuild not found in $MPP_DIR"

note "kernel:  $KERNEL_DIR${OUT_DIR:+ (O=$OBJ_DIR)}"
note "arch:    $ARCH_TARGET${CROSS_COMPILE_ARG:+ ($CROSS_COMPILE_ARG)}"
note "output:  $MPP_DIR"

make "${MAKE_ARGS[@]}" M="$MPP_DIR" clean >/dev/null 2>&1 || true
make "${MAKE_ARGS[@]}" M="$MPP_DIR" MPP_VERSION="${MPP_VERSION:-1.0.0-venc-hold}" \
	-j"$JOBS" modules || die "module build failed"

for mod in rk_vcodec mpp_osal; do
	[ -f "$MPP_DIR/$mod.ko" ] || die "$mod.ko was not produced"
done

KO_OUT_DIR=$MPP_DIR/out
rm -f "${KO_OUT_DIR:?}"/*.ko
mkdir -p "$KO_OUT_DIR" || die "cannot create $KO_OUT_DIR"
find "$MPP_DIR" -path "$KO_OUT_DIR" -prune -o -type f -name '*.ko' \
	-exec cp -f {} "$KO_OUT_DIR/" \;
[ -f "$KO_OUT_DIR/rk_vcodec.ko" ] && [ -f "$KO_OUT_DIR/mpp_osal.ko" ] ||
	die "failed to copy modules to $KO_OUT_DIR"

note "built:"
for mod in rk_vcodec mpp_osal; do
	vermagic=
	if command -v modinfo >/dev/null 2>&1; then
		vermagic=$(modinfo -F vermagic "$MPP_DIR/$mod.ko" 2>/dev/null)
	fi
	printf '  %s/%s.ko%s\n' "$MPP_DIR" "$mod" "${vermagic:+ ($vermagic)}"
done
note "copied:  $KO_OUT_DIR"
