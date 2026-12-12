#!/bin/bash
set -e
cat > RELEASE_NOTES.md << EOF
## LEDE-qualcomm

- 后台地址：192.168.6.1
- 用户名：root
- 密码：password
- WiFi 名称：OpenWrt_2.4G / OpenWrt_5G
- WiFi 密码：password
- 内核版本：6.12（随 LEDE master，构建时为准）
EOF
echo "RELEASE_NOTES.md 生成完毕"
