#!/usr/bin/env bash
# Regression tests for the v26.09b image protection and boot DTB validation.
set -euo pipefail
repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
overlay="${repo_root}/userpatches/overlay/mechaship"
tmp="$(mktemp -d)"
trap 'rm -rf "${tmp}"' EXIT

# Exercise the actual build configuration, not just the variant file.
(
	unset BSPFREEZE
	MECHASHIP_VARIANT=v26.09b
	remove_packages() { :; }
	source "${repo_root}/userpatches/lib.config"
	[[ "${BSPFREEZE}" == yes ]]
	[[ "${VENDOR}" == mechaship_v26.09b ]]
)
(
	unset BSPFREEZE
	MECHASHIP_VARIANT=v26.06a
	remove_packages() { :; }
	source "${repo_root}/userpatches/lib.config"
	[[ "${BSPFREEZE:-no}" == no ]]
)

# Exercise both the fresh-image and existing extraargs cases. Preserve
# unrelated settings and the original quoting while replacing stale quirks.
camera_args='snd_usb_audio.vid=0x046d snd_usb_audio.pid=0x08e5 snd_usb_audio.quirk_flags=8193'
bootenv="${tmp}/armbianEnv.txt"
printf '%s\n' 'verbosity=1' 'fdtfile=rockchip/rk3588s-rock-5c.dtb' >"${bootenv}"
python3 "${overlay}/scripts/camera-bootargs.py" "${bootenv}"
grep -Fx "extraargs=${camera_args}" "${bootenv}"
printf '%s\n' 'verbosity=1' 'extraargs=foo="a b" snd_usb_audio.vid=0x1111 snd_usb_audio.quirk_flags=1' '# keep comment' 'extraargs=quiet snd_usb_audio.pid=0x2222 snd_usb_audio.quirk_flags=8193' >"${bootenv}"
python3 "${overlay}/scripts/camera-bootargs.py" "${bootenv}"
grep -Fx "extraargs=foo=\"a b\" quiet ${camera_args}" "${bootenv}"
grep -Fx '# keep comment' "${bootenv}"
[[ "$(grep -c '^extraargs=' "${bootenv}")" == 1 ]]
cp "${bootenv}" "${tmp}/bootenv.expected"
python3 "${overlay}/scripts/camera-bootargs.py" "${bootenv}"
cmp "${bootenv}" "${tmp}/bootenv.expected"

source "${overlay}/files/bin/mechaship-rock5c-selftest"

(
	failures=0
	check_camera_args 'correct arguments' "quiet ${camera_args}"
	[[ "${failures}" == 0 ]]
	check_camera_args 'duplicate arguments' "${camera_args} snd_usb_audio.quirk_flags=8193"
	[[ "${failures}" == 1 ]]
	check_camera_args 'wrong arguments' 'snd_usb_audio.vid=0x046d snd_usb_audio.pid=0x08e5 snd_usb_audio.quirk_flags=1'
	[[ "${failures}" == 2 ]]
)

cat >"${tmp}/fan.dts" <<'DTS'
/dts-v1/;
/ {
	pwm15: pwm {
		#pwm-cells = <3>;
		pinctrl-0 = <&pwm15m3_pins>;
		status = "okay";
	};
	pwm15m3_pins: pwm15m3-pins {};
	pwm-fan {
		cooling-levels = <0 50 101 152 204 255>;
		pwms = <&pwm15 0 10000 0>;
	};
};
DTS
dtc -@ -I dts -O dtb -o "${tmp}/patched.dtb" "${tmp}/fan.dts"
check_fan_dtb "${tmp}/patched.dtb"
[[ "${failures}" -eq 0 ]]

cp "${tmp}/patched.dtb" "${tmp}/stock.dtb"
fdtput -t u "${tmp}/stock.dtb" /pwm-fan cooling-levels 0 64 128 192 255
check_fan_dtb "${tmp}/stock.dtb"
[[ "${failures}" -eq 1 ]]
cp "${tmp}/patched.dtb" "${tmp}/disabled.dtb"
fdtput -t s "${tmp}/disabled.dtb" /pwm status disabled
check_fan_dtb "${tmp}/disabled.dtb"
[[ "${failures}" -eq 2 ]]

# Simulate an image built with BSPFREEZE and a replaced boot target.
(
	failures=0
	uname() { echo 6.1.75-vendor-rk35xx; }
	readlink() {
		case "$2" in
			/boot/Image) echo /boot/vmlinuz-6.1.75-vendor-rk35xx ;;
			/boot/dtb) echo /boot/dtb-6.1.75-vendor-rk35xx ;;
		esac
	}
	dpkg-query() { printf installed; }
	apt-mark() {
		printf '%s\n' linux-image-vendor-rk35xx linux-dtb-vendor-rk35xx linux-headers-vendor-rk35xx linux-u-boot-rock-5c-vendor armbian-bsp-cli-rock-5c-vendor armbian-firmware base-files aic8800-usb-dkms aic8800-firmware
	}
	check_kernel
	[[ "${failures}" -eq 0 ]]
	apt-mark() {
		printf '%s\n' linux-image-vendor-rk35xx linux-headers-vendor-rk35xx linux-u-boot-rock-5c-vendor armbian-bsp-cli-rock-5c-vendor armbian-firmware base-files aic8800-usb-dkms aic8800-firmware
	}
	check_kernel
	[[ "${failures}" -eq 1 ]]
	readlink() {
		case "$2" in
			/boot/Image) echo /boot/vmlinuz-6.1.172-vendor-rk35xx ;;
			/boot/dtb) echo /boot/dtb-6.1.172-vendor-rk35xx ;;
		esac
	}
	check_kernel
	[[ "${failures}" -eq 3 ]]
)
if command -v udevadm >/dev/null && udevadm --help 2>&1 | grep -q 'verify'; then
	udevadm verify "${overlay}/files/udev/98-mechaship-v26.09b.rules"
fi
printf '\nAll v26.09b regression tests passed.\n'
