#!/bin/bash
cd "$(dirname "$0")"
if ./build-mac.sh; then
  open -R dist/AnnanWinterDesk.app
else
  read -r -p "按回车关闭。"
fi
