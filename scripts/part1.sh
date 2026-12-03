#!/bin/bash
#=================================================
# part1.sh
# LEDE + PassWall + OpenClash + Mihomo Meta
#=================================================
set -e

REPO_URL="${REPO_URL:-https://github.com/coolsnowwolf/lede}"
REPO_BRANCH="${REPO_BRANCH:-master}"
SRC_DIR="${SRC_DIR:-$(pwd)/openwrt}"

echo "==============================================="
echo "      LEDE Build Environment"
echo "==============================================="

#=================================================
# [1/5] 安装编译依赖
#=================================================

echo "==== [1/5] 安装编译依赖 ===="

sudo -E apt-get -qq update

sudo -E apt-get -qq install -y \
  ack \
  antlr3 \
  aria2 \
  asciidoc \
  autoconf \
  automake \
  autopoint \
  binutils \
  bison \
  build-essential \
  bzip2 \
  ccache \
  cmake \
  cpio \
  curl \
  device-tree-compiler \
  fastjar \
  flex \
  gawk \
  gettext \
  gcc-multilib \
  g++-multilib \
  git \
  gperf \
  haveged \
  help2man \
  intltool \
  libc6-dev-i386 \
  libelf-dev \
  libglib2.0-dev \
  libgmp3-dev \
  libltdl-dev \
  libmpc-dev \
  libmpfr-dev \
  libncurses5-dev \
  libncursesw5-dev \
  libreadline-dev \
  libssl-dev \
  libtool \
  lrzsz \
  mkisofs \
  msmtp \
  ninja-build \
  p7zip \
  p7zip-full \
  patch \
  pkgconf \
  python3 \
  python3-pip \
  libpython3-dev \
  python3-ply \
  python3-docutils \
  qtbase5-dev \
  rsync \
  scons \
  squashfs-tools \
  subversion \
  swig \
  texinfo \
  unzip \
  vim \
  wget \
  xmlto \
  xxd \
  zlib1g-dev

sudo timedatectl set-timezone "Asia/Shanghai" || true


#=================================================
# 安装独立 Go 环境
# 不使用 Ubuntu 自带的旧版 Go
#=================================================

echo "==== 安装 Go 编译环境 ===="

GO_VERSION="1.25.1"
GO_TARBALL="go${GO_VERSION}.linux-amd64.tar.gz"
GO_URL="https://go.dev/dl/${GO_TARBALL}"

echo ">>> Go 版本: ${GO_VERSION}"

rm -f "/tmp/${GO_TARBALL}"

wget -q \
  "${GO_URL}" \
  -O "/tmp/${GO_TARBALL}"

sudo rm -rf /usr/local/go

sudo tar \
  -C /usr/local \
  -xzf "/tmp/${GO_TARBALL}"

rm -f "/tmp/${GO_TARBALL}"

export PATH="/usr/local/go/bin:${PATH}"

echo "==== 检查 Go 环境 ===="

echo ">>> Go 路径:"
which go

echo ">>> Go 版本:"
go version

GO_BIN="$(which go)"

if [ "${GO_BIN}" != "/usr/local/go/bin/go" ]; then
    echo "ERROR: 当前使用的不是 /usr/local/go/bin/go"
    echo "当前 Go: ${GO_BIN}"
    exit 1
fi

echo ">>> Go 环境检查通过"


#=================================================
# [2/5] 克隆 LEDE仓库
#=================================================

echo "==== [2/5] 克隆源码: ${REPO_URL} ===="
echo "==== 分支: ${REPO_BRANCH} ===="

rm -rf "${SRC_DIR}"

# lede-istore 分支专用：钉住 LEDE 到已验证提交（master 当前 6.18.66 内核与 backports 不兼容）
LEDE_COMMIT="bc7f99dd449ac05543d8bbbd42b21ddb33c70cae"
echo "==== 钉住提交: ${LEDE_COMMIT} ===="
mkdir -p "${SRC_DIR}"
cd "${SRC_DIR}"
git init -q
git remote add origin "${REPO_URL}"
git fetch -q --depth 1 origin "${LEDE_COMMIT}"
git checkout -q FETCH_HEAD

echo ">>> LEDE 源码目录:"
echo "${SRC_DIR}"

#=================================================
# CMCC RAX3000Me NAND：将默认 sysupgrade.tar 改为 FIT + UBI .itb
# 仅在选择该设备时修改拉取的 LEDE 源码，不影响其他机型
# 参考 ImmortalWrt 的 cmcc_rax3000m_common 镜像布局
#=================================================
if [ "${DEVICE:-}" = "cmcc_rax3000me-nand" ]; then
  echo "==== 应用 CMCC RAX3000Me NAND FIT + UBI 镜像补丁 ===="
  IMAGE_MK="${SRC_DIR}/target/linux/mediatek/image/filogic.mk"

  if [ ! -f "${IMAGE_MK}" ]; then
    echo "ERROR: 找不到 Filogic 镜像定义文件: ${IMAGE_MK}"
    exit 1
  fi

  python3 - "${IMAGE_MK}" <<'PY'
import pathlib
import re
import sys

path = pathlib.Path(sys.argv[1])
content = path.read_text()

pattern = re.compile(
    r"define Device/cmcc_rax3000me-nand\n.*?\nendef\nTARGET_DEVICES \+= cmcc_rax3000me-nand",
    re.S,
)

replacement = """define Device/cmcc_rax3000me-nand
  DEVICE_VENDOR := CMCC
  DEVICE_MODEL := RAX3000Me (NAND version)
  DEVICE_DTS := mt7981b-cmcc-rax3000me
  DEVICE_DTS_DIR := ../dts
  DEVICE_DTS_OVERLAY := mt7981b-cmcc-rax3000me-nousb
  DEVICE_DTC_FLAGS := --pad 4096
  DEVICE_DTS_LOADADDR := 0x43f00000
  DEVICE_PACKAGES := kmod-mt7981-firmware mt7981-wo-firmware kmod-usb3
  KERNEL_LOADADDR := 0x44000000
  KERNEL := kernel-bin | gzip
  KERNEL_INITRAMFS := kernel-bin | lzma | \\
\tfit lzma $$(KDIR)/image-$$(firstword $$(DEVICE_DTS)).dtb with-initrd | pad-to 64k
  KERNEL_INITRAMFS_SUFFIX := -recovery.itb
  UBINIZE_OPTS := -E 5
  BLOCKSIZE := 128k
  PAGESIZE := 2048
  IMAGE_SIZE := 116736k
  KERNEL_IN_UBI := 1
  UBOOTENV_IN_UBI := 1
  IMAGES := sysupgrade.itb
  IMAGE/sysupgrade.itb := append-kernel | \\
\tfit gzip $$(KDIR)/image-$$(firstword $$(DEVICE_DTS)).dtb external-static-with-rootfs | \\
\tpad-rootfs | append-metadata
endef
TARGET_DEVICES += cmcc_rax3000me-nand"""

content, count = pattern.subn(lambda _: replacement, content)
if count != 1:
    raise SystemExit(
        f"ERROR: 预期只匹配到 1 个 cmcc_rax3000me-nand 定义，实际匹配 {count} 个；拒绝修改"
    )

path.write_text(content)
print("已将 cmcc_rax3000me-nand 镜像定义替换为 FIT + UBI sysupgrade.itb")
PY

  echo ">>> 检查补丁后的设备定义"
  grep -A28 -B1 'define Device/cmcc_rax3000me-nand' "${IMAGE_MK}"

  grep -q '^  IMAGES := sysupgrade.itb$' "${IMAGE_MK}" || {
    echo "ERROR: FIT + UBI .itb 补丁校验失败"
    exit 1
  }
  grep -q '^  IMAGE/sysupgrade.itb := append-kernel' "${IMAGE_MK}" || {
    echo "ERROR: sysupgrade.itb 生成规则缺失"
    exit 1
  }
  echo ">>> CMCC RAX3000Me NAND FIT + UBI 补丁应用成功"
fi

#=================================================
#=================================================
# 注入设备树与镜像定义；只在选择该设备时添加
#=================================================
if [ "${DEVICE:-}" = "ruijie_rg-x30e" ]; then
  echo "==== 准备 Ruijie RG-X30E 设备支持 ===="
  RUIJIE_DTS_SRC="${GITHUB_WORKSPACE}/patches/mt7981b-ruijie-rg-x30e.dts"
  RUIJIE_DTSI_SRC="${GITHUB_WORKSPACE}/patches/mt7981b-ruijie-rg-x30e.dtsi"
  RUIJIE_BASE_DTSI_SRC="${GITHUB_WORKSPACE}/patches/mt7981b-ruijie-rg-x30-base.dtsi"
  RUIJIE_DTS_DST_DIR="${SRC_DIR}/target/linux/mediatek/dts"
  RUIJIE_IMAGE_MK="${SRC_DIR}/target/linux/mediatek/image/filogic.mk"

  for ruijie_dts_file in "${RUIJIE_DTS_SRC}" "${RUIJIE_DTSI_SRC}" "${RUIJIE_BASE_DTSI_SRC}"; do
    if [ ! -s "${ruijie_dts_file}" ]; then
      echo "ERROR: 找不到 Ruijie RG-X30E DTS 源文件: ${ruijie_dts_file}"
      exit 1
    fi
  done
  if [ ! -f "${RUIJIE_IMAGE_MK}" ]; then
    echo "ERROR: 找不到 Filogic 镜像定义文件: ${RUIJIE_IMAGE_MK}"
    exit 1
  fi

  install -D -m 0644 "${RUIJIE_DTS_SRC}" "${RUIJIE_DTS_DST_DIR}/mt7981b-ruijie-rg-x30e.dts"
  install -D -m 0644 "${RUIJIE_DTSI_SRC}" "${RUIJIE_DTS_DST_DIR}/mt7981b-ruijie-rg-x30e.dtsi"
  install -D -m 0644 "${RUIJIE_BASE_DTSI_SRC}" "${RUIJIE_DTS_DST_DIR}/mt7981b-ruijie-rg-x30-base.dtsi"

  if ! grep -q 'define Device/ruijie_rg-x30e' "${RUIJIE_IMAGE_MK}"; then
    cat >> "${RUIJIE_IMAGE_MK}" <<'RUIJIE_DEVICE_EOF'

define Device/ruijie_rg-x30e
  DEVICE_VENDOR := Ruijie
  DEVICE_MODEL := RG-X30E
  DEVICE_DTS := mt7981b-ruijie-rg-x30e
  DEVICE_DTS_DIR := ../dts
  UBINIZE_OPTS := -E 5
  BLOCKSIZE := 128k
  PAGESIZE := 2048
  IMAGE_SIZE := 114688k
  KERNEL_IN_UBI := 1
  DEVICE_PACKAGES := kmod-mt7981-firmware mt7981-wo-firmware
  IMAGES += factory.bin
  IMAGE/factory.bin := append-ubi | check-size $$$$(IMAGE_SIZE)
  IMAGE/sysupgrade.bin := sysupgrade-tar | append-metadata
endef
TARGET_DEVICES += ruijie_rg-x30e
RUIJIE_DEVICE_EOF
  fi
  RUIJIE_NETWORK="${SRC_DIR}/target/linux/mediatek/filogic/base-files/etc/board.d/02_network"
  if [ ! -f "${RUIJIE_NETWORK}" ]; then
    echo "ERROR: 找不到 02_network: ${RUIJIE_NETWORK}"
    exit 1
  fi
  python3 - "$RUIJIE_NETWORK" <<'PY'
import pathlib
import sys

network_path = pathlib.Path(sys.argv[1])
network = network_path.read_text()
old_network = """	ruijie,rg-x60-pro)
		ucidef_set_interfaces_lan_wan "lan1 lan2 lan3 lan4" eth1
		;;"""
new_network = old_network + """
	ruijie,rg-x30e|\\
	ruijie,rg-x30e-pro)
		ucidef_set_interfaces_lan_wan "lan1 lan2 lan3" wan
		;;"""
if network.count(old_network) != 1:
    raise SystemExit("ERROR: 无法唯一定位 RG-X60 Pro 网络配置，拒绝继续")
network = network.replace(old_network, new_network, 1)

old_mac = """	ruijie,rg-x60-pro)
		label_mac=$(mtd_get_mac_ascii product_info ethaddr)
		wan_mac=$label_mac
		lan_mac=$(macaddr_add "$label_mac" 1)
		;;"""
new_mac = old_mac + """
	ruijie,rg-x30e|\\
	ruijie,rg-x30e-pro)
		label_mac=$(mtd_get_mac_ascii product_info ethaddr)
		wan_mac=$label_mac
		lan_mac=$(macaddr_add "$label_mac" 1)
		;;"""
if network.count(old_mac) != 1:
    raise SystemExit("ERROR: 无法唯一定位 RG-X60 Pro 有线 MAC 配置，拒绝继续")
network_path.write_text(network.replace(old_mac, new_mac, 1))
print("已配置 X30E / X30E Pro 的 LAN/WAN 接口（lan1 lan2 lan3 + wan）与有线 MAC 地址")
PY

  RUIJIE_WIFI_MAC="${SRC_DIR}/target/linux/mediatek/filogic/base-files/etc/hotplug.d/ieee80211/11_fix_wifi_mac"
  if [ ! -f "${RUIJIE_WIFI_MAC}" ]; then
    echo "ERROR: 找不到 11_fix_wifi_mac: ${RUIJIE_WIFI_MAC}"
    exit 1
  fi
  python3 - "$RUIJIE_WIFI_MAC" <<'PY'
import pathlib
import sys

wifi_mac_path = pathlib.Path(sys.argv[1])
wifi_mac = wifi_mac_path.read_text()
old_wifi = "\truijie,rg-x60-pro)"
new_wifi = "\truijie,rg-x60-pro|" + chr(92) + "\n\truijie,rg-x30e|" + chr(92) + "\n\truijie,rg-x30e-pro)"
if wifi_mac.count(old_wifi) != 1:
    raise SystemExit("ERROR: 无法唯一定位 RG-X60 Pro 无线 MAC 配置，拒绝继续")
wifi_mac_path.write_text(wifi_mac.replace(old_wifi, new_wifi, 1))
print("已配置 X30E / X30E Pro 的无线 MAC 地址")
PY

  echo ">>> Ruijie RG-X30E DTS 与镜像定义已准备"
fi

if [ "${DEVICE:-}" = "ruijie_rg-x30e-pro" ]; then
  echo "==== 准备 Ruijie RG-X30E Pro 设备支持 ===="
  RUIJIE_PRO_DTS_SRC="${GITHUB_WORKSPACE}/patches/mt7981b-ruijie-rg-x30e-pro.dts"
  RUIJIE_PRO_DTSI_SRC="${GITHUB_WORKSPACE}/patches/mt7981b-ruijie-rg-x30e-pro.dtsi"
  RUIJIE_PRO_BASE_DTSI_SRC="${GITHUB_WORKSPACE}/patches/mt7981b-ruijie-rg-x30-base.dtsi"
  RUIJIE_PRO_DTS_DST_DIR="${SRC_DIR}/target/linux/mediatek/dts"
  RUIJIE_PRO_IMAGE_MK="${SRC_DIR}/target/linux/mediatek/image/filogic.mk"

  for ruijie_pro_dts_file in "${RUIJIE_PRO_DTS_SRC}" "${RUIJIE_PRO_DTSI_SRC}" "${RUIJIE_PRO_BASE_DTSI_SRC}"; do
    if [ ! -s "${ruijie_pro_dts_file}" ]; then
      echo "ERROR: 找不到 Ruijie RG-X30E Pro DTS 源文件: ${ruijie_pro_dts_file}"
      exit 1
    fi
  done
  if [ ! -f "${RUIJIE_PRO_IMAGE_MK}" ]; then
    echo "ERROR: 找不到 Filogic 镜像定义文件: ${RUIJIE_PRO_IMAGE_MK}"
    exit 1
  fi

  install -D -m 0644 "${RUIJIE_PRO_DTS_SRC}" "${RUIJIE_PRO_DTS_DST_DIR}/mt7981b-ruijie-rg-x30e-pro.dts"
  install -D -m 0644 "${RUIJIE_PRO_DTSI_SRC}" "${RUIJIE_PRO_DTS_DST_DIR}/mt7981b-ruijie-rg-x30e-pro.dtsi"
  install -D -m 0644 "${RUIJIE_PRO_BASE_DTSI_SRC}" "${RUIJIE_PRO_DTS_DST_DIR}/mt7981b-ruijie-rg-x30-base.dtsi"

  if ! grep -q 'define Device/ruijie_rg-x30e-pro' "${RUIJIE_PRO_IMAGE_MK}"; then
    cat >> "${RUIJIE_PRO_IMAGE_MK}" <<'RUIJIE_PRO_DEVICE_EOF'

define Device/ruijie_rg-x30e-pro
  DEVICE_VENDOR := Ruijie
  DEVICE_MODEL := RG-X30E Pro
  DEVICE_DTS := mt7981b-ruijie-rg-x30e-pro
  DEVICE_DTS_DIR := ../dts
  UBINIZE_OPTS := -E 5
  BLOCKSIZE := 128k
  PAGESIZE := 2048
  IMAGE_SIZE := 114688k
  KERNEL_IN_UBI := 1
  DEVICE_PACKAGES := kmod-mt7981-firmware mt7981-wo-firmware
  IMAGES += factory.bin
  IMAGE/factory.bin := append-ubi | check-size $$$$(IMAGE_SIZE)
  IMAGE/sysupgrade.bin := sysupgrade-tar | append-metadata
endef
TARGET_DEVICES += ruijie_rg-x30e-pro
RUIJIE_PRO_DEVICE_EOF
  fi
  RUIJIE_PRO_NETWORK="${SRC_DIR}/target/linux/mediatek/filogic/base-files/etc/board.d/02_network"
  if [ ! -f "${RUIJIE_PRO_NETWORK}" ]; then
    echo "ERROR: 找不到 02_network: ${RUIJIE_PRO_NETWORK}"
    exit 1
  fi
  python3 - "$RUIJIE_PRO_NETWORK" <<'PY'
import pathlib
import sys

network_path = pathlib.Path(sys.argv[1])
network = network_path.read_text()
old_network = """	ruijie,rg-x60-pro)
		ucidef_set_interfaces_lan_wan "lan1 lan2 lan3 lan4" eth1
		;;"""
new_network = old_network + """
	ruijie,rg-x30e|\\
	ruijie,rg-x30e-pro)
		ucidef_set_interfaces_lan_wan "lan1 lan2 lan3" wan
		;;"""
if network.count(old_network) != 1:
    raise SystemExit("ERROR: 无法唯一定位 RG-X60 Pro 网络配置，拒绝继续")
network = network.replace(old_network, new_network, 1)

old_mac = """	ruijie,rg-x60-pro)
		label_mac=$(mtd_get_mac_ascii product_info ethaddr)
		wan_mac=$label_mac
		lan_mac=$(macaddr_add "$label_mac" 1)
		;;"""
new_mac = old_mac + """
	ruijie,rg-x30e|\\
	ruijie,rg-x30e-pro)
		label_mac=$(mtd_get_mac_ascii product_info ethaddr)
		wan_mac=$label_mac
		lan_mac=$(macaddr_add "$label_mac" 1)
		;;"""
if network.count(old_mac) != 1:
    raise SystemExit("ERROR: 无法唯一定位 RG-X60 Pro 有线 MAC 配置，拒绝继续")
network_path.write_text(network.replace(old_mac, new_mac, 1))
print("已配置 X30E / X30E Pro 的 LAN/WAN 接口（lan1 lan2 lan3 + wan）与有线 MAC 地址")
PY

  RUIJIE_PRO_WIFI_MAC="${SRC_DIR}/target/linux/mediatek/filogic/base-files/etc/hotplug.d/ieee80211/11_fix_wifi_mac"
  if [ ! -f "${RUIJIE_PRO_WIFI_MAC}" ]; then
    echo "ERROR: 找不到 11_fix_wifi_mac: ${RUIJIE_PRO_WIFI_MAC}"
    exit 1
  fi
  python3 - "$RUIJIE_PRO_WIFI_MAC" <<'PY'
import pathlib
import sys

wifi_mac_path = pathlib.Path(sys.argv[1])
wifi_mac = wifi_mac_path.read_text()
old_wifi = "\truijie,rg-x60-pro)"
new_wifi = "\truijie,rg-x60-pro|" + chr(92) + "\n\truijie,rg-x30e|" + chr(92) + "\n\truijie,rg-x30e-pro)"
if wifi_mac.count(old_wifi) != 1:
    raise SystemExit("ERROR: 无法唯一定位 RG-X60 Pro 无线 MAC 配置，拒绝继续")
wifi_mac_path.write_text(wifi_mac.replace(old_wifi, new_wifi, 1))
print("已配置 X30E / X30E Pro 的无线 MAC 地址")
PY

  echo ">>> Ruijie RG-X30E Pro DTS 与镜像定义已准备"
fi

if [ "${DEVICE:-}" = "ruijie_rg-x60-107m" ]; then
  echo "==== 准备 Ruijie RG-X60 New (107M) 设备支持 ===="
  RUIJIE_X60_DTS_SRC="${GITHUB_WORKSPACE}/patches/mt7986a-ruijie-rg-x60-107m.dts"
  RUIJIE_X60_DTSI_SRC="${GITHUB_WORKSPACE}/patches/mt7986a-ruijie-rg-x60.dtsi"
  RUIJIE_X60_BASE_DTSI_SRC="${GITHUB_WORKSPACE}/patches/mt7986a-ruijie-rg-x60-base.dtsi"
  RUIJIE_X60_UBI_DTSI_SRC="${GITHUB_WORKSPACE}/patches/mt7986a-ruijie-ubi-107m.dtsi"
  RUIJIE_X60_DTS_DST_DIR="${SRC_DIR}/target/linux/mediatek/dts"
  RUIJIE_X60_IMAGE_MK="${SRC_DIR}/target/linux/mediatek/image/filogic.mk"
  RUIJIE_X60_NETWORK="${SRC_DIR}/target/linux/mediatek/filogic/base-files/etc/board.d/02_network"
  RUIJIE_X60_WIFI_MAC="${SRC_DIR}/target/linux/mediatek/filogic/base-files/etc/hotplug.d/ieee80211/11_fix_wifi_mac"

  for required in "${RUIJIE_X60_DTS_SRC}" "${RUIJIE_X60_DTSI_SRC}" "${RUIJIE_X60_BASE_DTSI_SRC}" "${RUIJIE_X60_UBI_DTSI_SRC}" "${RUIJIE_X60_IMAGE_MK}" "${RUIJIE_X60_NETWORK}" "${RUIJIE_X60_WIFI_MAC}"; do
    if [ ! -s "${required}" ]; then
      echo "ERROR: X60 New 设备支持所需文件不存在: ${required}"
      exit 1
    fi
  done

  install -D -m 0644 "${RUIJIE_X60_DTS_SRC}" "${RUIJIE_X60_DTS_DST_DIR}/mt7986a-ruijie-rg-x60-107m.dts"
  install -D -m 0644 "${RUIJIE_X60_DTSI_SRC}" "${RUIJIE_X60_DTS_DST_DIR}/mt7986a-ruijie-rg-x60.dtsi"
  install -D -m 0644 "${RUIJIE_X60_BASE_DTSI_SRC}" "${RUIJIE_X60_DTS_DST_DIR}/mt7986a-ruijie-rg-x60-base.dtsi"
  install -D -m 0644 "${RUIJIE_X60_UBI_DTSI_SRC}" "${RUIJIE_X60_DTS_DST_DIR}/mt7986a-ruijie-ubi-107m.dtsi"

  if ! grep -q 'define Device/ruijie_rg-x60-107m' "${RUIJIE_X60_IMAGE_MK}"; then
    cat >> "${RUIJIE_X60_IMAGE_MK}" <<'RUIJIE_X60_DEVICE_EOF'

define Device/ruijie_rg-x60-107m
  DEVICE_VENDOR := Ruijie
  DEVICE_MODEL := RG-X60 New (107M)
  DEVICE_DTS := mt7986a-ruijie-rg-x60-107m
  DEVICE_DTS_DIR := ../dts
  SUPPORTED_DEVICES := ruijie,rg-x60 ruijie,rg-x60-107m
  UBINIZE_OPTS := -E 5
  BLOCKSIZE := 128k
  PAGESIZE := 2048
  IMAGE_SIZE := 109568k
  KERNEL_IN_UBI := 1
  DEVICE_PACKAGES := kmod-mt7986-firmware mt7986-wo-firmware airoha-en8811h-firmware kmod-phy-airoha-en8811h
  IMAGE/sysupgrade.bin := sysupgrade-tar | append-metadata
endef
TARGET_DEVICES += ruijie_rg-x60-107m
RUIJIE_X60_DEVICE_EOF
  fi

  python3 - "$RUIJIE_X60_NETWORK" "$RUIJIE_X60_WIFI_MAC" <<'PY'
import pathlib
import sys

network_path = pathlib.Path(sys.argv[1])
wifi_mac_path = pathlib.Path(sys.argv[2])

network = network_path.read_text()
old_network = """	ruijie,rg-x60-pro)
		ucidef_set_interfaces_lan_wan "lan1 lan2 lan3 lan4" eth1
		;;"""
new_network = old_network + """
	ruijie,rg-x60-107m)
		ucidef_set_interfaces_lan_wan "lan1 lan2 lan3" eth1
		;;"""
if network.count(old_network) != 1:
    raise SystemExit("ERROR: 无法唯一定位 RG-X60 Pro 网络配置，拒绝继续")
network = network.replace(old_network, new_network, 1)

old_mac = """	ruijie,rg-x60-pro)
		label_mac=$(mtd_get_mac_ascii product_info ethaddr)
		wan_mac=$label_mac
		lan_mac=$(macaddr_add "$label_mac" 1)
		;;"""
new_mac = """	ruijie,rg-x60-pro|ruijie,rg-x60-107m)
		label_mac=$(mtd_get_mac_ascii product_info ethaddr)
		wan_mac=$label_mac
		lan_mac=$(macaddr_add "$label_mac" 1)
		;;"""
if network.count(old_mac) != 1:
    raise SystemExit("ERROR: 无法唯一定位 RG-X60 Pro 有线 MAC 配置，拒绝继续")
network_path.write_text(network.replace(old_mac, new_mac, 1))

wifi_mac = wifi_mac_path.read_text()
old_wifi = "\truijie,rg-x60-pro)"
new_wifi = "\truijie,rg-x60-pro|" + chr(92) + "\n\truijie,rg-x60-107m)"
if wifi_mac.count(old_wifi) != 1:
    raise SystemExit("ERROR: 无法唯一定位 RG-X60 Pro 无线 MAC 配置，拒绝继续")
wifi_mac_path.write_text(wifi_mac.replace(old_wifi, new_wifi, 1))
print("已配置 X60 New 的 LAN/WAN 接口与网卡 MAC 地址")
PY

  echo ">>> Ruijie RG-X60 New DTS、镜像和网络定义已准备"
fi

if [ "${DEVICE:-}" = "ruijie_ew-6000gx-pro" ]; then
  echo "==== 准备 Ruijie EW-6000GX Pro (107M) 设备支持 ===="
  RUIJIE_EW6000_DTS_SRC="${GITHUB_WORKSPACE}/patches/mt7986a-ruijie-ew-6000gx-pro-107m.dts"
  RUIJIE_EW6000_DTSI_SRC="${GITHUB_WORKSPACE}/patches/mt7986a-ruijie-ew-6000gx-pro.dtsi"
  RUIJIE_EW6000_BASE_DTSI_SRC="${GITHUB_WORKSPACE}/patches/mt7986a-ruijie-rg-x60-base.dtsi"
  RUIJIE_EW6000_UBI_DTSI_SRC="${GITHUB_WORKSPACE}/patches/mt7986a-ruijie-ubi-107m.dtsi"
  RUIJIE_EW6000_DTS_DST_DIR="${SRC_DIR}/target/linux/mediatek/dts"
  RUIJIE_EW6000_IMAGE_MK="${SRC_DIR}/target/linux/mediatek/image/filogic.mk"
  RUIJIE_EW6000_NETWORK="${SRC_DIR}/target/linux/mediatek/filogic/base-files/etc/board.d/02_network"
  RUIJIE_EW6000_WIFI_MAC="${SRC_DIR}/target/linux/mediatek/filogic/base-files/etc/hotplug.d/ieee80211/11_fix_wifi_mac"

  for required in "${RUIJIE_EW6000_DTS_SRC}" "${RUIJIE_EW6000_DTSI_SRC}" "${RUIJIE_EW6000_BASE_DTSI_SRC}" "${RUIJIE_EW6000_UBI_DTSI_SRC}" "${RUIJIE_EW6000_IMAGE_MK}" "${RUIJIE_EW6000_NETWORK}" "${RUIJIE_EW6000_WIFI_MAC}"; do
    if [ ! -s "${required}" ]; then
      echo "ERROR: EW-6000GX Pro 设备支持所需文件不存在: ${required}"
      exit 1
    fi
  done

  install -D -m 0644 "${RUIJIE_EW6000_DTS_SRC}" "${RUIJIE_EW6000_DTS_DST_DIR}/mt7986a-ruijie-ew-6000gx-pro-107m.dts"
  install -D -m 0644 "${RUIJIE_EW6000_DTSI_SRC}" "${RUIJIE_EW6000_DTS_DST_DIR}/mt7986a-ruijie-ew-6000gx-pro.dtsi"
  install -D -m 0644 "${RUIJIE_EW6000_BASE_DTSI_SRC}" "${RUIJIE_EW6000_DTS_DST_DIR}/mt7986a-ruijie-rg-x60-base.dtsi"
  install -D -m 0644 "${RUIJIE_EW6000_UBI_DTSI_SRC}" "${RUIJIE_EW6000_DTS_DST_DIR}/mt7986a-ruijie-ubi-107m.dtsi"

  if ! grep -q 'define Device/ruijie_ew-6000gx-pro' "${RUIJIE_EW6000_IMAGE_MK}"; then
    cat >> "${RUIJIE_EW6000_IMAGE_MK}" <<'RUIJIE_EW6000_DEVICE_EOF'

define Device/ruijie_ew-6000gx-pro
  DEVICE_VENDOR := Ruijie
  DEVICE_MODEL := EW-6000GX Pro
  DEVICE_VARIANT := (107m)
  DEVICE_ALT0_VENDOR := Ruijie
  DEVICE_ALT0_MODEL := RG-X60 New
  DEVICE_ALT0_VARIANT := (107m)
  DEVICE_DTS := mt7986a-ruijie-ew-6000gx-pro-107m
  DEVICE_DTS_DIR := ../dts
  SUPPORTED_DEVICES := ruijie,ew-6000gx-pro-107m ruijie,rg-x60-new-107m
  UBINIZE_OPTS := -E 5
  BLOCKSIZE := 128k
  PAGESIZE := 2048
  IMAGE_SIZE := 109568k
  KERNEL_IN_UBI := 1
  DEVICE_PACKAGES := kmod-mt7986-firmware mt7986-wo-firmware airoha-en8811h-firmware kmod-phy-airoha-en8811h
  IMAGE/sysupgrade.bin := sysupgrade-tar | append-metadata
endef
TARGET_DEVICES += ruijie_ew-6000gx-pro
RUIJIE_EW6000_DEVICE_EOF
  fi

  python3 - "$RUIJIE_EW6000_NETWORK" "$RUIJIE_EW6000_WIFI_MAC" <<'PY'
import pathlib
import sys

network_path = pathlib.Path(sys.argv[1])
wifi_mac_path = pathlib.Path(sys.argv[2])

network = network_path.read_text()
old_network = """	ruijie,rg-x60-pro)
		ucidef_set_interfaces_lan_wan "lan1 lan2 lan3 lan4" eth1
		;;"""
new_network = old_network + """
	ruijie,ew-6000gx-pro*)
		ucidef_set_interfaces_lan_wan "lan1 lan2 lan3 lan4" eth1
		;;"""
if network.count(old_network) != 1:
    raise SystemExit("ERROR: 无法唯一定位 RG-X60 Pro 网络配置，拒绝继续")
network = network.replace(old_network, new_network, 1)

old_mac = """	ruijie,rg-x60-pro)
		label_mac=$(mtd_get_mac_ascii product_info ethaddr)
		wan_mac=$label_mac
		lan_mac=$(macaddr_add "$label_mac" 1)
		;;"""
new_mac = """	ruijie,rg-x60-pro|ruijie,ew-6000gx-pro*)
		label_mac=$(mtd_get_mac_ascii product_info ethaddr)
		wan_mac=$label_mac
		lan_mac=$(macaddr_add "$label_mac" 1)
		;;"""
if network.count(old_mac) != 1:
    raise SystemExit("ERROR: 无法唯一定位 RG-X60 Pro 有线 MAC 配置，拒绝继续")
network_path.write_text(network.replace(old_mac, new_mac, 1))

wifi_mac = wifi_mac_path.read_text()
old_wifi = "\truijie,rg-x60-pro)"
new_wifi = "\truijie,rg-x60-pro|" + chr(92) + "\n\truijie,ew-6000gx-pro*)"
if wifi_mac.count(old_wifi) != 1:
    raise SystemExit("ERROR: 无法唯一定位 RG-X60 Pro 无线 MAC 配置，拒绝继续")
wifi_mac_path.write_text(wifi_mac.replace(old_wifi, new_wifi, 1))
print("已配置 EW-6000GX Pro 的 LAN/WAN 接口与网卡 MAC 地址")
PY

  echo ">>> Ruijie EW-6000GX Pro DTS、镜像和网络定义已准备"
fi

if [ "${DEVICE:-}" = "tenda_be12-pro" ]; then
  echo "==== 准备 Tenda BE12 Pro 设备支持 ===="
  TENDA_DTS_SRC="${GITHUB_WORKSPACE}/patches/mt7987a-tenda-be12-pro.dts"
  TENDA_DTS_DST="${SRC_DIR}/target/linux/mediatek/dts/mt7987a-tenda-be12-pro.dts"
  TENDA_IMAGE_MK="${SRC_DIR}/target/linux/mediatek/image/filogic.mk"

  if [ ! -s "${TENDA_DTS_SRC}" ]; then
    echo "ERROR: 找不到 Tenda BE12 Pro DTS: ${TENDA_DTS_SRC}"
    exit 1
  fi
  if [ ! -f "${TENDA_IMAGE_MK}" ]; then
    echo "ERROR: 找不到 Filogic 镜像定义文件: ${TENDA_IMAGE_MK}"
    exit 1
  fi
  if ! grep -q 'define Build/tenda-mkdualimageheader' "${TENDA_IMAGE_MK}"; then
    echo "ERROR: 当前源码缺少 tenda-mkdualimageheader 镜像处理函数"
    exit 1
  fi

  install -D -m 0644 "${TENDA_DTS_SRC}" "${TENDA_DTS_DST}"

  if ! grep -q 'define Device/tenda_be12-pro' "${TENDA_IMAGE_MK}"; then
    cat >> "${TENDA_IMAGE_MK}" <<'TENDA_DEVICE_EOF'

define Device/tenda_be12-pro
  DEVICE_VENDOR := Tenda
  DEVICE_MODEL := BE12 Pro
  DEVICE_DTS := mt7987a-tenda-be12-pro
  DEVICE_DTS_DIR := ../dts
  DEVICE_PACKAGES := mt7987-2p5g-phy-firmware airoha-en8811h-firmware \\
	kmod-phy-airoha-en8811h kmod-phy-mediatek-2p5g kmod-mt7992-firmware
  UBINIZE_OPTS := -E 5
  BLOCKSIZE := 128k
  PAGESIZE := 2048
  KERNEL_LOADADDR := 0x40000000
  IMAGE/sysupgrade.bin := append-kernel | tenda-mkdualimageheader | sysupgrade-tar kernel=$$@ | append-metadata
endef
TARGET_DEVICES += tenda_be12-pro
TENDA_DEVICE_EOF
  fi
  echo ">>> Tenda BE12 Pro DTS 与镜像定义已准备"
fi

#=================================================
# 按机型应用 DTS 分区补丁（ubi 扩容）
# 只有 DEVICE 匹配才执行，其他机型直接跳过，互不影响
# 全部按内容检索替换，不依赖 patches/ 目录
#=================================================

echo "==== 设备专属分区补丁检查: ${DEVICE:-未指定} ===="

case "${DEVICE:-}" in

  #---------------- Ruijie RG-X60 Pro: ubi 63M -> 107M ----------------
  ruijie_rg-x60-pro)
    RUIJIE_X60_PRO_DTS="${SRC_DIR}/target/linux/mediatek/dts/mt7986a-ruijie-rg-x60-pro.dts"
    if [ ! -f "${RUIJIE_X60_PRO_DTS}" ]; then
      echo "ERROR: 找不到 ${RUIJIE_X60_PRO_DTS}"
      exit 1
    fi
    echo "==== 补丁：扩大 Ruijie RG-X60 Pro 的 ubi 分区 ===="

    # 按 label 定位 ubi，改大小为 0x6b00000 (107MiB)
    perl -0pi -e 's/(label = "ubi";\s*reg = <0x680000 )0x[0-9a-fA-F]+(>;)/${1}0x6b00000${2}/' "${RUIJIE_X60_PRO_DTS}"

    echo ">>> 补丁后的分区信息："
    grep -n -E 'partition@|label =|reg = <0x' "${RUIJIE_X60_PRO_DTS}"

    grep -q 'reg = <0x680000 0x6b00000>;' "${RUIJIE_X60_PRO_DTS}" \
      || { echo "ERROR: Ruijie ubi 补丁未生效"; exit 1; }
    echo ">>> Ruijie RG-X60 Pro 107M 补丁应用成功"
    ;;

  #---------------- H3C Magic NX30 Pro: ubi 扩容 112M ----------------
  h3c_magic-nx30-pro)
    NX30_DTS="${SRC_DIR}/target/linux/mediatek/dts/mt7981b-h3c-magic-nx30-pro.dts"
    export NX30_UBI_SIZE="0x7000000"   # 112MiB，如需其他大小改这里

    if [ ! -f "${NX30_DTS}" ]; then
      echo "ERROR: 找不到 ${NX30_DTS}"
      exit 1
    fi
    echo "==== 补丁：H3C Magic NX30 Pro ubi 扩容到 ${NX30_UBI_SIZE} ===="

    # 按 label 定位 ubi，改大小
    perl -0pi -e 's/(label = "ubi";\s*reg = <0x0*580000 )0x[0-9a-fA-F]+(>;)/$1$ENV{NX30_UBI_SIZE}$2/' "${NX30_DTS}"

    # 按 label 删除 ubi 后面的 4 个分区（含前面的注释）
    perl -0pi -e 's/(?:[ \t]*\/\*[^*]*\*\/[ \t]*\n)?[ \t]*partition\@[0-9a-fA-F]+ \{\s*label = "(?:pdt_data|pdt_data_1|exp|plugin)";.*?\};\n//gs' "${NX30_DTS}"

    echo ">>> 补丁后的分区信息："
    grep -n -E 'partition@|label =|reg = <0x' "${NX30_DTS}"

    grep -q "reg = <0x0*580000 ${NX30_UBI_SIZE}>;" "${NX30_DTS}" \
      || { echo "ERROR: NX30 Pro ubi 大小未修改成功"; exit 1; }
    if grep -q -E 'label = "(pdt_data|pdt_data_1|exp|plugin)"' "${NX30_DTS}"; then
      echo "ERROR: NX30 Pro 多余分区未删除干净"; exit 1
    fi
    echo ">>> NX30 Pro ubi 扩容完成"
    ;;

  #---------------- Nokia EA0326GMP: ubi 扩容 ----------------
  # 分区表：删除 Aos-net / bvasPlugin，ubi 改为 0x980000 / 0x7680000
  nokia_ea0326gmp)
    NOKIA_DTS="$(find "${SRC_DIR}/target/linux/mediatek" -type f -name '*nokia-ea0326gmp*.dts' 2>/dev/null | head -n1)"
    if [ -z "${NOKIA_DTS}" ] || [ ! -f "${NOKIA_DTS}" ]; then
      echo "ERROR: 找不到 Nokia EA0326GMP 的 DTS"
      exit 1
    fi
    echo "==== 补丁：Nokia EA0326GMP ubi  扩容 ===="
    echo ">>> DTS: ${NOKIA_DTS}"

    # 1) 按 label 删除 Aos-net / bvasPlugin 分区
    perl -0pi -e 's/[ \t]*partition\@[0-9a-fA-F]+ \{\s*label = "(?:Aos-net|bvasPlugin)";.*?\};\n(?:[ \t]*\n)?//gs' "${NOKIA_DTS}"

    # 2) 按 label 改写 ubi：节点名、compatible、reg
    perl -0pi -e 's/partition\@[0-9a-fA-F]+ \{(\s*)(?:compatible = "linux,ubi";\s*)?label = "ubi";(\s*)reg = <[^>]*>;/partition\@980000 {$1compatible = "linux,ubi";$1label = "ubi";$2reg = <0x980000 0x7680000>;/' "${NOKIA_DTS}"

    echo ">>> 补丁后的分区信息："
    grep -n -E 'partition@|label =|compatible = "linux,ubi"|reg = <0x' "${NOKIA_DTS}"

    grep -q 'reg = <0x980000 0x7680000>;' "${NOKIA_DTS}" \
      || { echo "ERROR: Nokia ubi 大小未修改成功"; exit 1; }
    grep -q 'compatible = "linux,ubi";' "${NOKIA_DTS}" \
      || { echo "ERROR: Nokia ubi 缺少 compatible"; exit 1; }
    if grep -q -E 'label = "(Aos-net|bvasPlugin)"' "${NOKIA_DTS}"; then
      echo "ERROR: Aos-net/bvasPlugin 未删除干净"; exit 1
    fi
    [ "$(grep -c 'partition@980000' "${NOKIA_DTS}")" -eq 1 ] \
      || { echo "ERROR: partition@980000 节点数量不是 1"; exit 1; }
    echo ">>> Nokia EA0326GMP ubi 扩容完成"
    ;;
esac

#=================================================
# [3/5] 写入并规范化自定义 Feeds
#=================================================

echo "==== [3/5] 规范化自定义 Feeds ===="

# scripts/feeds 优先读取 feeds.conf；不存在时才读取 feeds.conf.default。
# 必须修改实际生效的文件，不能只修改 feeds.conf.default。
FEEDS_FILE="${SRC_DIR}/feeds.conf"
if [ ! -f "${FEEDS_FILE}" ]; then
  FEEDS_FILE="${SRC_DIR}/feeds.conf.default"
fi
if [ ! -f "${FEEDS_FILE}" ]; then
  echo "ERROR: 找不到 feeds.conf 或 feeds.conf.default"
  exit 1
fi

python3 - "${FEEDS_FILE}" <<'PY'
import pathlib
import re
import sys

path = pathlib.Path(sys.argv[1])
lines = path.read_text().splitlines()

managed = {
    "passwall": "https://github.com/Openwrt-Passwall/openwrt-passwall",
    "passwall_packages": "https://github.com/Openwrt-Passwall/openwrt-passwall-packages",
    "openclash": "https://github.com/vernesong/OpenClash",
    "luci_theme_argon": "https://github.com/jerrykuku/luci-theme-argon",
    "istore": "https://github.com/linkease/istore",
}

feed_line = re.compile(
    r"^\s*src-[\w-]+((?:\s+--\w+(?:=\S+)?)*)\s+(\w+)(?:\s+(\S.*))?$"
)

seen = set()
output = []
duplicates = []

for line_number, line in enumerate(lines, 1):
    active = line.split("#", 1)[0].strip()
    if not active:
        output.append(line)
        continue

    match = feed_line.match(active)
    if not match:
        output.append(line)
        continue

    name = match.group(2)

    if name in managed:
        # 自定义 Feed 由下方统一写入，避免保留源码中的旧地址或重复项。
        continue

    if name in seen:
        duplicates.append((name, line_number))
        continue

    seen.add(name)
    output.append(line)

for name, url in managed.items():
    output.append(f"src-git {name} {url}")

path.write_text("\n".join(output).rstrip() + "\n")

for name, line_number in duplicates:
    print(f">>> 删除重复 Feed 定义: {name}（原第 {line_number} 行，保留首次定义）")

print(f">>> 已规范化 Feed 文件: {path}")

check_seen = set()
for line_number, line in enumerate(path.read_text().splitlines(), 1):
    active = line.split("#", 1)[0].strip()
    if not active:
        continue
    match = feed_line.match(active)
    if not match:
        continue
    name = match.group(2)
    if name in check_seen:
        raise SystemExit(f"ERROR: Feed 名称仍然重复: {name}，第 {line_number} 行")
    check_seen.add(name)

for name in managed:
    if name not in check_seen:
        raise SystemExit(f"ERROR: 缺少自定义 Feed: {name}")

print(">>> Feed 名称无重复，四个自定义 Feed 均已配置")
PY

echo ">>> 生效的 Feed 配置文件: ${FEEDS_FILE}"
grep -nE '^[[:space:]]*src-' "${FEEDS_FILE}" || true
unset FEEDS_FILE

#=================================================
if [ "${DEVICE:-}" != "h3c_magic-nx30-pro" ]; then
# [4/5] 编译 Mihomo Meta ARM64
#=================================================

echo "==== [4/5] 准备 Mihomo Meta 核心 ===="

cd "${SRC_DIR}"

rm -rf mihomo

echo ">>> 克隆 Mihomo Meta 分支"

git clone \
  --depth=1 \
  --single-branch \
  --branch Meta \
  https://github.com/MetaCubeX/mihomo.git \
  mihomo

echo ">>> Mihomo Meta 源码准备完成"

cd "${SRC_DIR}/mihomo"

echo ">>> Mihomo Git 分支:"
git branch --show-current

echo ">>> Mihomo Commit:"
git rev-parse --short HEAD


#=================================================
# Mihomo Go 依赖
#=================================================

echo "==== 下载 Mihomo Go 依赖 ===="

go mod download


#=================================================
# 编译 Mihomo
#
# AX3000T:
#   CPU: MT7981
#   Architecture: ARM64 / AArch64
#
# 输出:
#   ${SRC_DIR}/clash_meta
#=================================================

echo "==== 编译 Mihomo Meta 核心 ===="

# Filogic 设备使用 ARM64 / AArch64
echo "==== 为 Filogic 编译 ARM64 Mihomo Meta ===="
CGO_ENABLED=0 GOOS=linux GOARCH=arm64 \
  go build -tags with_gvisor -trimpath -ldflags "-s -w" \
  -o "${SRC_DIR}/clash_meta"


#=================================================
# 检查编译结果
#=================================================

echo "==== 检查 Mihomo 核心 ===="

if [ ! -f "${SRC_DIR}/clash_meta" ]; then
    echo "ERROR: Mihomo 编译失败，找不到 clash_meta"
    exit 1
fi

echo ">>> 文件信息:"
file "${SRC_DIR}/clash_meta"

echo ">>> 文件大小:"
ls -lh "${SRC_DIR}/clash_meta"

echo ">>> 检查 Mihomo ELF 架构:"

if ! file "${SRC_DIR}/clash_meta" | grep -E "ARM aarch64|ARM64" >/dev/null 2>&1; then
  echo "ERROR: clash_meta 不是 ARM64/aarch64 可执行文件"
  file "${SRC_DIR}/clash_meta"
  exit 1
fi

echo ">>> Mihomo ARM64 核心编译成功"
echo ">>> 当前 GitHub Runner 是 x86_64"
echo ">>> 不在 Runner 上执行 ARM64 clash_meta"


#=================================================
# 安装到 OpenClash 核心目录
#=================================================

echo "==== 安装 Mihomo 到 OpenClash 核心目录 ===="

mkdir -p \
  "${SRC_DIR}/files/etc/openclash/core"

cp \
  "${SRC_DIR}/clash_meta" \
  "${SRC_DIR}/files/etc/openclash/core/clash_meta"

chmod 0755 \
  "${SRC_DIR}/files/etc/openclash/core/clash_meta"


#=================================================
# 检查 OpenClash Meta 核心
#=================================================

echo "==== 检查 OpenClash Meta 核心 ===="

if [ ! -f "${SRC_DIR}/files/etc/openclash/core/clash_meta" ]; then
    echo "ERROR: OpenClash Meta 核心安装失败"
    exit 1
fi

echo ">>> OpenClash Meta 核心:"
ls -lh \
  "${SRC_DIR}/files/etc/openclash/core/clash_meta"

echo ">>> 核心架构:"
file \
  "${SRC_DIR}/files/etc/openclash/core/clash_meta"

echo "==== Mihomo Meta 核心准备完成 ===="


#=================================================

else
  echo ">>> H3C NX30 Pro：跳过 Mihomo Meta 核心编译和安装"
fi

# [5/5] 更新并安装所有 Feeds
#=================================================

echo "==== [5/5] 更新并安装所有 Feeds ===="

cd "${SRC_DIR}"

./scripts/feeds update -a

./scripts/feeds install -a

echo "==== 查找 Argon 源码目录 ===="

find "${SRC_DIR}/package" \
     "${SRC_DIR}/feeds" \
     -maxdepth 5 \
     -type d \
     -iname "*argon*" \
     2>/dev/null || true
#=================================================
# 完成
#=================================================

echo "==============================================="
echo "       part1.sh 执行完毕"
echo "==============================================="

echo ">>> LEDE 源码:"
echo "${SRC_DIR}"

echo ">>> Mihomo 核心:"
echo "${SRC_DIR}/files/etc/openclash/core/clash_meta"

echo ">>> Go:"
go version

echo ">>> part1.sh 完成"
