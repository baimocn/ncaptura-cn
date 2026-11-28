# ncaptura-cn

在 COSMIC (Wayland) 上按 Alt+A 框选屏幕，图片自动进剪贴板，想要翻译就点一下按钮，出中文。OCR 和翻译都跑在本机，断网照样能用。

这是给 [ncaptura](https://github.com/arcat0v0/ncaptura) 打的一套补丁，外加一个本地离线翻译服务。上游是 arcat0v0 写的截图工具，MIT 许可，这里的改动也按 MIT 开源。

## 为什么有这个项目

我想要的功能本来在微信里。Windows 上的微信截图（Alt+A）框选、取字、翻译一条龙，Linux 版 4.1.13 也带着这套代码，但在 COSMIC 桌面下按了没反应。

查下来是这么回事。微信注册全局快捷键走 xdg-desktop-portal 的 GlobalShortcuts 接口，这个接口需要桌面环境自己实现后端。COSMIC 的 portal 后端声明的能力列表里没有它。GNOME 和 Hyprland 的后端又各自依赖自家合成器的私有协议，在 COSMIC 下都跑不起来。用 gdbus 看一眼，org.freedesktop.portal.GlobalShortcuts 在我机器上根本不存在。

我不死心，把微信切成 X11 模式，再用脚本激活窗口转发按键，快捷键确实能触发。但代价是每次截图都把微信主窗口拽到前台，挡住我正在看的东西。这算不上全局截图，纯粹是打扰。这条路放弃了。

后来在 GitHub 上找到 ncaptura。它本来就有框选、OCR 和翻译，GTK4 加 Rust，Wayland 原生。我在这上面改出了现在这套东西。

## 改了什么

补丁一共 279 行，对着上游 commit 1a1626b 写的，放在 patches/ 里。

- 框选后图片自动进剪贴板。上游只存文件，截图完还要去文件管理器找。
- 结果窗左侧加了一个「复制图片」按钮，想单独复制原图的时候用。
- 翻译改成按钮触发。上游是框选完自动翻译，但我多数时候只是截个图，等 OCR 和翻译跑完纯属浪费。现在窗口打开就绪，想翻译再点。
- 结果窗改成可拖动的普通窗口。上游用 layer-shell 定位，窗口钉死在原地拖不动。
- 语言默认固定中文。上游默认「自动」，中文截图会被译成英文，正好反了。

## 翻译为什么是本地的

上游的翻译走 mozhi 公共实例。我头一天用得好好的，第二天三个实例全 429，一个都连不上。截图翻译这种事不能看公共服务的脸色，我干脆把翻译搬回本机。

translate-proxy/ 里是一个两百行的 Python 服务，实现了 mozhi 的 API 格式。ncaptura 以为自己在跟 mozhi 说话，实际后端是本机的 NLLB-200-distilled-600M，Meta 的多语言模型，CTranslate2 int8 量化，618MB。systemd 用户服务跑在 127.0.0.1:3000，开机自启。

中间踩了三个坑，记下来省得后来人再踩一遍。

第一个坑，Marian 系翻译模型的 config 里 add_source_eos 默认是 false。推理时不在句尾补结束符，输出会变成 Hello world hello world hello world 这种复读机。解法是手动在 token 列表尾部补一个。

第二个坑，NLLB 的语言标签 zho_Hans 是特殊 token。我一开始把它当普通文本送进 tokenizer，它被拆成五个碎片，模型输出全是乱码。得用 token_to_id 拿到它的编号，拼在 token 列表开头。

第三个坑，Google 翻译的直连接口对 curl 放行，对 Python urllib 直接 429。同样的地址同样的参数，换成 curl 子进程就通了。八成是 TLS 指纹的事。现在翻译全走 NLLB，这个坑已经绕开了。

## OCR 的选型

OCR 是另一处费时间的地方。ncaptura 用 PaddleOCR，每次点翻译都新起一个 Python 进程，加载框架加模型要两秒，实际识别再一两秒，加起来 3.8 秒。

我嫌慢，把能找到的引擎都测了一遍，拿同一批截图对比。

| 引擎 | 耗时 | 结果 |
| --- | --- | --- |
| PaddleOCR PP-OCRv6_medium（现状） | 3.8s | 9 行，句子完整 |
| PP-OCRv5_server | 4.6s | 7 行，最准，长句不断 |
| RapidOCR | 0.55s | 15 行，一行长句拆成三截 |
| Tesseract 5.5 | 0.85s | 汉字之间塞空格，127.0.0.1:3000 认成 127.6.6.1;3696 |

RapidOCR 快得诱人，但断行碎得厉害，碎句子进翻译模型，译文跟着遭殃。Tesseract 更不行。最后留在 v6_medium，准和快的平衡点在这。

我也考虑过让 OCR 常驻后台，每次能省两秒。想想还是算了，为两秒钟挂一个 1GB 内存的进程，电费不答应。翻译服务倒是常驻的，它换来每次零点三秒的翻译速度，我觉得值。

## 安装

Arch 系一条命令。

```bash
git clone https://github.com/baimocn/ncaptura-cn.git
cd ncaptura-cn
./install.sh
```

脚本干五件事。装系统依赖，拉上游源码打补丁并编译，配 OCR 环境，下载 NLLB 模型（618MB，只走一次流量），起翻译服务并绑快捷键。

COSMIC 的快捷键配置是 RON 格式，有个坑值得一说。description 字段必须写成 Some("...")，直接给裸字符串会解析失败，整个自定义快捷键文件都加载不了。

装完按 Alt+A 框选一块有文字的区域，结果窗弹出，此刻图片已经在你剪贴板里。点「翻译」，等几秒，右边出中文。

## 已知的限界

- OCR 每次三秒多，其中两秒是 Python 进程启动加模型加载的固定开销。要快可以换 RapidOCR，代价看上面那张表。
- NLLB-600M 是小模型，翻译质量不如云端大模型，专有名词偶尔翻错，长句语法有时别扭。要质量可以自己把 config 里的 backend 换回云端服务，代价自己权衡。
- 翻译服务常驻，内存峰值 600MB 上下。介意的话把 systemd 服务停掉，翻译功能会不可用，截图复制不受影响。
- 只在 COSMIC 上验证过。其他 Wayland 桌面理论上能跑，快捷键那部分要按各自桌面改。

## 致谢

ncaptura 是 arcat0v0 的项目，MIT 许可。所有界面和截图能力都来自上游，我做的是 COSMIC 适配、离线翻译和几处交互调整。
