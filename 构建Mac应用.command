#!/bin/bash
cd "$(dirname "$0")"
if ./build-mac.sh; then
  open -R "dist/蟹You發財💰.app"
else
  read -r -p "按回车关闭。"
fi
