#!/bin/bash
#=================================================
# part2.sh
# 功能：合并 通用配置 + 设备配置 生成 .config
#       写入默认系统设置覆盖目录 files/
#       执行 defconfig 解析依赖
#=================================================
set -e

SRC_DIR="${SRC_DIR:-$(pwd)/openwrt}"
BASE_DIR="$GITHUB_WORKSPACE"   # 仓库根目录（本地调试可自行改成绝对路径）
[ -z "$BASE_DIR" ] && BASE_DIR="$(pwd)"

if [ -z "${DEVICE}" ]; then
  echo "错误：未指定 DEVICE 环境变量（例如 export DEVICE=h3c_magic-nx30-pro）"
  exit 1
fi

DEVICE_CONFIG="${BASE_DIR}/config/devices/${DEVICE}.config"
if [ ! -f "${DEVICE_CONFIG}" ]; then
  echo "错误：找不到设备配置文件 ${DEVICE_CONFIG}"
  echo "请检查 config/devices/ 目录下是否有对应的 .config 文件"
  exit 1
fi

echo "==== 写入通用配置 + 设备配置：${DEVICE} ===="
cat "${BASE_DIR}/config/base.config" "${DEVICE_CONFIG}" > "${SRC_DIR}/.config"

echo "==== 写入默认系统设置覆盖目录 files/ ===="
rm -rf "${SRC_DIR}/files"
mkdir -p "${SRC_DIR}/files"
cp -r "${BASE_DIR}/files/." "${SRC_DIR}/files/"
# 确保首次开机脚本有执行权限（git 有时不保留执行位）
find "${SRC_DIR}/files/etc/uci-defaults" -type f -exec chmod +x {} \;

if [ "${DEVICE}" = "h3c_magic-nx30-pro" ]; then
  echo "==== H3C NX30 Pro：跳过 Mihomo Meta 核心写回 ===="
  rm -rf "${SRC_DIR}/files/etc/openclash"
else
  echo "==== 写回预编译的 Mihomo Meta 核心 ===="
  mkdir -p "${SRC_DIR}/files/etc/openclash/core"
  if [ -f "${SRC_DIR}/clash_meta" ]; then
    cp "${SRC_DIR}/clash_meta" "${SRC_DIR}/files/etc/openclash/core/clash_meta"
    chmod 0755 "${SRC_DIR}/files/etc/openclash/core/clash_meta"
  else
    echo "警告：未找到预编译的 clash_meta，跳过内核写入"
  fi
fi

echo "==== 执行 make defconfig 解析依赖 ===="
cd "${SRC_DIR}"
make defconfig

echo "==== 校验 iStore 是否被 defconfig 保留 ===="
if ! grep -q '^CONFIG_PACKAGE_luci-app-store=y' .config; then
  echo "错误：iStore 未被选入最终配置（依赖不满足时 defconfig 会静默丢弃），终止构建"
  exit 1
fi

echo "==== 放入 iStore 中文语言文件（预编译 lmo，base64 存放于 scripts/） ===="
# luci-app-store 靠 /usr/lib/lua/luci/i18n/iStore.zh-cn.lmo 判定前端语言（istore_vue_lang -> zh-cn），
# 本树构建未生成该文件、商店会回退英文；lmo 已用官方 po2lmo 预编译并以 base64 随仓库携带，这里解码放入 files/
ISTORE_LMO_DIR="${SRC_DIR}/files/usr/lib/lua/luci/i18n"
mkdir -p "${ISTORE_LMO_DIR}"
base64 -d "${BASE_DIR}/scripts/istore-i18n-zh-cn.b64" > "${ISTORE_LMO_DIR}/iStore.zh-cn.lmo"
base64 -d "${BASE_DIR}/scripts/istore-i18n-zh-tw.b64" > "${ISTORE_LMO_DIR}/iStore.zh-tw.lmo"
if [ -s "${ISTORE_LMO_DIR}/iStore.zh-cn.lmo" ] && grep -a -q 'zh-cn' "${ISTORE_LMO_DIR}/iStore.zh-cn.lmo"; then
  echo ">>> iStore.zh-cn.lmo 已放入（$(wc -c < "${ISTORE_LMO_DIR}/iStore.zh-cn.lmo") 字节）"
else
  echo "错误：iStore.zh-cn.lmo 解码失败或内容异常，终止构建"
  exit 1
fi

echo ">>> part2.sh 执行完毕，当前编译设备：${DEVICE}"
