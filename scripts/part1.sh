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

git clone \
  --depth=1 \
  --single-branch \
  --branch "${REPO_BRANCH}" \
  "${REPO_URL}" \
  "${SRC_DIR}"

cd "${SRC_DIR}"
# 锁定 LEDE 提交：ramips 在此版本为 5.10 内核（最新版已升 6.18）
git fetch -q --depth=1 origin 19ee132838ed55d1fbf32fdc59437b2df7def708
git checkout -q FETCH_HEAD

echo ">>> LEDE 源码目录:"
echo "${SRC_DIR}"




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
# [4/5] 编译 Mihomo Meta MIPSLE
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
#   Architecture: MIPSLE (MT7621, softfloat)
#
# 输出:
#   ${SRC_DIR}/clash_meta
#=================================================

echo "==== 编译 Mihomo Meta 核心 ===="

echo "==== 编译 MIPSLE Mihomo Meta ===="
CGO_ENABLED=0 GOOS=linux GOARCH=mipsle GOMIPS=softfloat \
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

if ! file "${SRC_DIR}/clash_meta" | grep -E "ELF 32-bit LSB.*MIPS" >/dev/null 2>&1; then
  echo "ERROR: clash_meta 不是 MIPSLE 可执行文件"
  file "${SRC_DIR}/clash_meta"
  exit 1
fi

echo ">>> Mihomo MIPSLE 核心编译成功"
echo ">>> 当前 GitHub Runner 是 x86_64"
echo ">>> 不在 Runner 上执行 MIPSLE clash_meta"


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
