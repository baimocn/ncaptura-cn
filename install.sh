#!/usr/bin/env bash
# ncaptura-cn 一键安装
# 适用 Arch 系（含 CachyOS），Wayland 会话（COSMIC / Hyprland / Sway 等 wlroots 系）
# 做五件事：装依赖、编译打补丁的 ncaptura、配置离线翻译（NLLB）、
# 起本地翻译服务、绑定 COSMIC 全局快捷键。
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
UPSTREAM_COMMIT="1a1626b"
NCAPI_DIR="$HOME/.local/share/ncaptura"
MODEL_DIR="$NCAPI_DIR/translate-models/nllb-600M-int8"

say() { printf '\n\033[1;32m==> %s\033[0m\n' "$*"; }

# ---------- 0. 前置检查 ----------
if [[ ! -x /usr/bin/pacman ]]; then
  echo "本脚本按 Arch 系发行版写，检测不到 pacman。其他发行版请照 README 手动步骤来。"; exit 1
fi
command -v git >/dev/null || { echo "缺 git"; exit 1; }
command -v cargo >/dev/null || { echo "缺 cargo（rustup 或 pacman -S rust）"; exit 1; }

say "1/7 安装系统依赖（需要 sudo）"
sudo pacman -S --needed --noconfirm \
  grim slurp wl-clipboard gtk4 libadwaita gtk4-layer-shell \
  gst-plugins-ugly gst-plugin-pipewire wf-recorder \
  python313 pkgconf git

say "2/7 拉取 ncaptura 上游并打补丁"
SRC="$NCAPI_DIR/ncaptura-src"
if [[ ! -d "$SRC/.git" ]]; then
  git clone --depth 1 https://github.com/arcat0v0/ncaptura.git "$SRC"
fi
git -C "$SRC" fetch --depth 1 origin "$UPSTREAM_COMMIT" 2>/dev/null || true
git -C "$SRC" checkout -q "$UPSTREAM_COMMIT" 2>/dev/null || \
  echo "（提示：本地浅克隆没有该 commit，如补丁应用失败请完整克隆）"
git -C "$SRC" apply --3way "$REPO_DIR/patches/ncaptura-ui-and-translate.patch" \
  || { echo "补丁应用失败，可能上游已大改。请检查 patches/ 内容并手工合并。"; exit 1; }

say "3/7 编译 ncaptura（几分钟）"
cd "$SRC"
RUSTUP_TOOLCHAIN=stable cargo build --release
install -Dm755 target/release/ncaptura "$HOME/.local/bin/ncaptura"

say "4/7 OCR 环境（PaddleOCR，首次使用时会下载约 130MB 模型）"
"$HOME/.local/bin/ncaptura" ocr setup

say "5/7 离线翻译环境（NLLB-600M，模型 618MB，一次性下载）"
python3 -m venv "$NCAPI_DIR/offline-venv" --system-site-packages
"$NCAPI_DIR/offline-venv/bin/pip" install -q ctranslate2 sentencepiece tokenizers
mkdir -p "$MODEL_DIR"
for f in model.bin sentencepiece.bpe.model config.json tokenizer_config.json \
         special_tokens_map.json shared_vocabulary.txt tokenizer.json; do
  [[ -f "$MODEL_DIR/$f" ]] && continue
  echo "  下载 $f"
  curl -sL --retry 3 "https://huggingface.co/JustFrederik/nllb-200-distilled-600M-ct2-int8/resolve/main/$f" \
    -o "$MODEL_DIR/$f"
done

say "6/7 本地翻译服务（127.0.0.1:3000，开机自启）"
mkdir -p "$HOME/.local/bin" "$HOME/.config/systemd/user" "$HOME/.config/ncaptura"
cp "$REPO_DIR/translate-proxy/ncaptura-translate-proxy.py" "$HOME/.local/bin/"
cp "$REPO_DIR/translate-proxy/ncaptura-translate-proxy.service" "$HOME/.config/systemd/user/"
systemctl --user daemon-reload
systemctl --user enable --now ncaptura-translate-proxy.service
cp "$REPO_DIR/config.example.yaml" "$HOME/.config/ncaptura/config.yaml"

say "7/7 COSMIC 全局快捷键（Alt+A）"
cp "$REPO_DIR/hotkey/ncaptura-hotkey.sh" "$HOME/.local/bin/" && chmod +x "$HOME/.local/bin/ncaptura-hotkey.sh"
CUSTOM="$HOME/.config/cosmic/com.system76.CosmicSettings.Shortcuts/v1/custom"
if [[ -f "$CUSTOM" ]]; then
  echo "检测到你已有自定义快捷键（$CUSTOM），没有覆盖。"
  echo "请手动把下面这行加进文件顶层的花括号里："
  echo '    (modifiers: [Alt], key: "a", description: Some("Screenshot OCR Translate")): Spawn("/home/baimo/.local/bin/ncaptura-hotkey.sh"),'
else
  mkdir -p "$(dirname "$CUSTOM")"
  cp "$REPO_DIR/hotkey/cosmic-shortcuts-custom" "$CUSTOM"
  echo "已写入 $CUSTOM，即时生效"
fi

say "完成。按 Alt+A 框选试试，结果窗里点「翻译」出中文。"
echo "截图保存在 ~/图片/NCaptura/screenshots/，图片会自动进剪贴板。"
