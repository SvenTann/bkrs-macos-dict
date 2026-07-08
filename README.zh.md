# bkrs-macos-dict

把 [bkrs.info](https://bkrs.info) 每天更新的中俄词典数据转换成 macOS
`Dictionary.app` 能直接使用的词典包——并且解决了一个关键痛点：**俄语变格/变位查词**。读俄语文章时，划词（三指轻点触控板 / Force Touch / Control+Command+D）查任意变格变位后的词形，都能查到，而不是只能查词典原形。

会安装两本词典：

- **БРуКС**（俄→汉）——多数人真正需要的那本：读俄语文章时选中任意词形，直接查到中文意思。
- **大БКРС**（中→俄）

## 为什么做这个

网上流传的第三方 大БКРС/БРуКС 词典包（大多是2016年左右做的）有两个问题：内容过时；更关键的是，系统级划词查询只能匹配词典原形。俄语变格变位非常多，实际读到的文本里几乎不会出现原形——划词划到一个变格后的词，查不到结果，"划词查生词"这个功能也就名存实亡了。

这个工具解决了这两点：始终用 bkrs.info 每日更新的数据构建；对俄语词头，用
[pymorphy3](https://github.com/no-plagiarism/pymorphy3) 提前生成每个词的全部格/时/数变化形式，注册成指向原词条的索引别名。

## 环境要求

- macOS
- Xcode 命令行工具（`xcode-select --install`）
- Python 3

## 安装

```bash
git clone https://github.com/<your-username>/bkrs-macos-dict.git
cd bkrs-macos-dict
./install.sh
```

默认安装两本词典。可选参数：

```bash
./install.sh --bruks         # 只装俄→汉（如果只需要一本，推荐这个）
./install.sh --bkrs          # 只装中→俄
./install.sh --no-inflect    # 不做俄语变格展开（更快、更小，但只能查原形）
```

整个流程（下载、转换、编译、安装）大约需要15-25分钟，大部分时间花在苹果自己的词典索引编译工具上（要处理几十万到几百万条词条），这是正常现象，不要中途打断。

跑完之后，打开 `Dictionary.app` → 设置 → 词典，确认新词典已经勾选。手动在
Dictionary.app 里搜索应该立刻就能用。

**重要提示**：系统级"三指查词"手势由一个独立的后台服务
（`com.apple.DictionaryServiceHelper`）负责，它有自己的缓存，光重启
Dictionary.app 不一定会刷新。如果装完之后三指查词还是显示旧结果/查不到，**登出重新登录一次**（或者重启电脑），这是每次(重新)安装后需要做一次的步骤。

## 更新

bkrs.info 每天都发布新数据。直接重新跑 `./install.sh` 就行——会下载当天最新数据并从头构建，没有增量更新，每次都是干净重建。

## 工作原理

`dsl_to_apple_dict.py` 是一个独立的 DSL（bkrs.info 导出的 Lingvo/ABBYY 文本词典格式）转 XML 转换器，输出格式是苹果
[Dictionary Development Kit](https://github.com/nanoskript/dictionary-development-kit)
能编译成 `.dictionary` 包的那种 XML。可以单独使用：

```bash
python3 dsl_to_apple_dict.py 输入.dsl 输出.xml --title "词典名" [--limit 500] [--inflect-ru]
```

- `--limit N`：只转换前N条（在跑几百万条的全量转换之前，先小范围测试用）
- `--inflect-ru`：针对俄语词头的词典——用 pymorphy3 生成每个词的全部变格/变位形式，注册成额外索引项

`install.sh` 在这个转换脚本外面包了一层完整流程：获取苹果的 Dictionary
Development Kit、生成 `Makefile`/`Info.plist`（包含
`DCSDictionaryLanguages`/`DCSDictionaryPrimaryLanguage` 这两个字段——系统级查词服务要靠它们判断某本词典是否匹配当前文本语言，DDK 自带的样例
`Info.plist` 模板里恰恰没有这两个字段，非常容易漏掉）、编译、安装到
`~/Library/Dictionaries/`。

转换脚本本身是通用的 DSL→Apple Dictionary 转换器，不绑定 bkrs.info，理论上能处理其他标签规则相近的 Lingvo DSL 词典（`[b] [i] [u] [c] [sup] [sub]
[ref] [url] [p] [t] [m0]-[m9] [*] [ex] [']`），只是 `install.sh` 里的每日下载地址和语言代码是专门为 bkrs.info 的中俄词典写的。

## 数据来源与许可

这个仓库本身不包含任何词典数据——`install.sh` 会在安装时直接从 bkrs.info
下载。据 bkrs.info 下载页原文：

> Использование баз: базы можно использовать свободно в любых целях. Можно
> указать данный сайт как источник.
>
> （数据库使用说明：数据库可以自由用于任何目的，可以注明本站为来源。）

发布前已经在 bkrs.info 论坛跟版主确认过。词典内容的所有功劳都属于 bkrs.info
社区——这个仓库只是一个转换工具。

本仓库代码（`dsl_to_apple_dict.py`、`install.sh`）采用 MIT 许可，见
[LICENSE](LICENSE)。
