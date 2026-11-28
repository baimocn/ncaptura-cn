#!/usr/bin/env python3
"""本地离线翻译代理：实现 mozhi 的 /api/translate 接口。
使用 Meta NLLB-200-distilled-600M（ctranslate2 int8），单个模型覆盖中英双向。
完全离线，不调用任何云端服务。模型位于 ~/.local/share/ncaptura/translate-models/nllb-600M-int8/。
"""
import json
import os
import urllib.parse
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

import ctranslate2
from tokenizers import Tokenizer

D = os.path.expanduser("~/.local/share/ncaptura/translate-models/nllb-600M-int8")
_tk = Tokenizer.from_file(os.path.join(D, "tokenizer.json"))
_model = ctranslate2.Translator(D, device="cpu", compute_type="int8")
LANG = {"zh": "zho_Hans", "en": "eng_Latn"}


def is_chinese(text):
    return any("\u4e00" <= ch <= "\u9fff" for ch in text[:200])


def translate(text, target):
    # 目标语言决定方向：译成中文用 en->zh，其余用 zh->en
    src_key = "en" if target.startswith("zh") else "zh"
    tgt_key = "zh" if src_key == "en" else "en"
    src_tag = _tk.token_to_id(LANG[src_key])
    tgt_tag = _tk.token_to_id(LANG[tgt_key])
    ids = _tk.encode(text, add_special_tokens=False).ids + [2]  # EOS
    toks = [_tk.id_to_token(i) for i in [src_tag] + ids]
    prefix = [_tk.id_to_token(tgt_tag)]
    out = _model.translate_batch([toks], beam_size=4, target_prefix=[prefix])[0]
    result = out.hypotheses[0]
    return _tk.decode(
        [_tk.token_to_id(p) for p in result[1:]], skip_special_tokens=True
    ).strip()


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        parsed = urllib.parse.urlparse(self.path)
        if parsed.path != "/api/translate":
            self.send_error(404)
            return
        q = urllib.parse.parse_qs(parsed.query)
        text = q.get("text", [""])[0]
        target = q.get("to", ["en"])[0]
        try:
            result = translate(text, target)
            body = json.dumps({
                "engine": "offline-nllb-600m",
                "detected": "zh-CN" if is_chinese(text) else "en",
                "translated-text": result,
                "target_language": target,
            }, ensure_ascii=False).encode("utf-8")
            status = 200
        except Exception as e:
            body = json.dumps({"error": str(e)}, ensure_ascii=False).encode("utf-8")
            status = 502
        self.send_response(status)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, fmt, *args):
        pass


if __name__ == "__main__":
    ThreadingHTTPServer(("127.0.0.1", 3000), Handler).serve_forever()
