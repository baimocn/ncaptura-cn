#!/usr/bin/env bash
# COSMIC 全局快捷键 Alt+A 调用：框选截图 → OCR → 翻译
# < /dev/null 是必须的：cosmic-comp 启动的进程 stdin 是不关闭的管道，
# slurp 会把它当成选区列表读到 EOF 而永久卡死。
exec /home/baimo/.local/bin/ncaptura translate region < /dev/null
