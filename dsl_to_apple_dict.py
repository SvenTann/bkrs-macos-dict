#!/usr/bin/env python3
"""
dsl_to_apple_dict.py
将 DSL (ABBYY Lingvo) 格式的词典文件转换为苹果 Dictionary Development Kit
所需的 XML 格式（Apple Dictionary XHTML）。

用法:
    python3 dsl_to_apple_dict.py 大БКРС.dsl output.xml --title "大БКРС"

之后用 Dictionary Development Kit 的 project_templates/Makefile 编译:
    cp output.xml ~/Desktop/project_templates/MyDictionary.xml
    cd ~/Desktop/project_templates
    make && make install

注意:
- 这是一个通用转换器，覆盖 DSL 常见标签（[b] [i] [u] [c] [sup] [sub] [ref] [url]
  [p] [t] [m0]-[m9] [*] [ex] [']），未识别的标签会被安全剥离（去标签保留文字）。
- 支持多音头共享同一释义（DSL 里连续几行无缩进的词头，后面跟一段缩进释义）。
- 支持 "~" 在释义中被替换为当前词头。
- 词典体量很大时（几十万词条），转换和后续 make 编译都需要一些时间和内存，属正常现象。
"""

import argparse
import html
import re
import sys


def detect_encoding(path):
    with open(path, "rb") as f:
        head = f.read(4)
    if head[:2] in (b"\xff\xfe",):
        return "utf-16-le"
    if head[:2] in (b"\xfe\xff",):
        return "utf-16-be"
    if head[:3] == b"\xef\xbb\xbf":
        return "utf-8-sig"
    return "utf-8"


TAG_RE = re.compile(r"\[(/?)(\w+)([^\]]*)\]")

# 零宽/格式控制字符：源 DSL 里偶尔混入这些不可见字符（软连字符、零宽空格、
# 从左到右/从右到左标记等），Dictionary Development Kit 的索引编译工具遇到
# 它们会直接报 normalize_key_text 失败，所以统一清理掉。
INVISIBLE_CHARS_RE = re.compile("[­​‌‍‎‏﻿\x7f]")


def strip_invisible(s):
    return INVISIBLE_CHARS_RE.sub("", s)

# 简单标签 -> (开标签, 闭标签) 的 XHTML 映射
SIMPLE_TAG_MAP = {
    "b": ("<b>", "</b>"),
    "i": ("<i>", "</i>"),
    "u": ("<u>", "</u>"),
    "sup": ("<sup>", "</sup>"),
    "sub": ("<sub>", "</sub>"),
    "'": ("<span class=\"stress\">", "</span>"),
}


def tag_spec(name):
    """返回 (key, 开标签html, 闭标签html)，未识别标签返回 None。"""
    if name in ("m0", "m1", "m2", "m3", "m4", "m5", "m6", "m7", "m8", "m9"):
        level = int(name[1:])
        return ("m", f'<div class="ind" style="margin-left:{level}em">', "</div>")
    if name == "ref" or name == "url":
        return ("ref", '<a href="#" class="ref">', "</a>")
    if name == "p":
        return ("p", '<span class="pos">', "</span>")
    if name == "t":
        return ("t", '<span class="transcription">', "</span>")
    if name == "c":
        return ("c", '<span class="color">', "</span>")
    if name == "ex":
        return ("ex", '<div class="example">', "</div>")
    if name == "*":
        return ("*", '<span class="optional">', "</span>")
    if name in SIMPLE_TAG_MAP:
        o, c = SIMPLE_TAG_MAP[name]
        return (name, o, c)
    return None


def convert_inline(text, headword):
    """将一行 DSL 释义文本转换为 XHTML 片段。"""
    # 处理转义字符
    text = text.replace("\\[", "\u0001").replace("\\]", "\u0002")
    text = text.replace("\\{", "\u0003").replace("\\}", "\u0004")

    # 去掉 {{...}} 注释块（DSL 里 {{}} 是不显示的注释, 与 [c]{}[/c] 颜色不同）
    text = re.sub(r"\{\{.*?\}\}", "", text)

    out = []
    pos = 0
    stack = []  # [(key, open_html, close_html), ...]
    for m in TAG_RE.finditer(text):
        out.append(html.escape(text[pos:m.start()]))
        pos = m.end()
        closing, name, rest = m.group(1), m.group(2).lower(), m.group(3)

        # DSL 里 [m1]...[/m] 的闭合标签不带数字，统一按 key "m" 匹配
        key = "m" if name == "m" or (name[:1] == "m" and name[1:].isdigit()) else name

        if not closing:
            spec = tag_spec(name)
            if spec is None:
                continue  # 未识别标签: 直接丢弃标签本身，保留内容
            key, open_html, close_html = spec
            stack.append((key, open_html, close_html))
            out.append(open_html)
            continue

        # 闭合标签：从栈顶向下找同 key 的开标签（DSL 里标签有时没有严格嵌套，
        # 例如 [c][i]x[/c]y[/i]，这里按栈弹出/重开的方式修正成合法嵌套）
        idx = None
        for i in range(len(stack) - 1, -1, -1):
            if stack[i][0] == key:
                idx = i
                break
        if idx is None:
            continue  # 没有对应的开标签，忽略这个多余的闭合标签

        reopen = []
        for i in range(len(stack) - 1, idx, -1):
            out.append(stack[i][2])
            reopen.append(stack[i])
        out.append(stack[idx][2])
        del stack[idx:]
        for k, o, c in reversed(reopen):
            out.append(o)
            stack.append((k, o, c))

    out.append(html.escape(text[pos:]))
    # 一行结束时强制闭合所有未闭合的标签，避免污染后续行
    for _, _, close_html in reversed(stack):
        out.append(close_html)
    result = "".join(out)

    # 还原转义字符
    result = (result.replace("\u0001", "[").replace("\u0002", "]")
                     .replace("\u0003", "{").replace("\u0004", "}"))

    # ~ 代表当前词头
    result = result.replace("~", html.escape(headword))
    return result


def parse_dsl(path):
    """生成 (headwords: list[str], body_lines: list[str]) 的词条流。"""
    enc = detect_encoding(path)
    with open(path, encoding=enc, errors="replace") as f:
        lines = f.read().split("\n")

    headwords = []
    body = []
    state = "seek_head"  # seek_head | in_body

    for raw in lines:
        line = strip_invisible(raw.rstrip("\r"))
        if not line.strip():
            continue
        if line.startswith("#"):
            continue  # 词典头部元信息，跳过

        is_indented = line[:1] in ("\t", " ")

        if not is_indented:
            if state == "in_body":
                # 上一个词条结束
                yield headwords, body
                headwords, body = [], []
            headwords.append(line.strip())
            state = "seek_head"
        else:
            state = "in_body"
            body.append(line.lstrip("\t "))

    if headwords:
        yield headwords, body


def entry_id(n):
    return f"e{n}"


# 单个俄语词（允许连字符复合词，如 "по-русски"），排除词组/带数字或拉丁字母的词头
RU_WORD_RE = re.compile(r"^[А-Яа-яЁё]+(-[А-Яа-яЁё]+)*$")

_morph = None


def get_morph():
    global _morph
    if _morph is None:
        import pymorphy3
        _morph = pymorphy3.MorphAnalyzer()
    return _morph


def russian_inflections(word):
    """返回 word 的全部变格/变位形式（不含原形本身）。俄语的格/时/性/数变化
    很多，系统级取词遇到变化后的词形默认查不到原形词条，这里把变化形式也
    注册成同一词条的索引项来解决这个问题。"""
    morph = get_morph()
    p = morph.parse(word)[0]
    forms = {f.word for f in p.lexeme}
    forms.discard(word.lower())
    return forms


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("dsl_path")
    ap.add_argument("xml_out")
    ap.add_argument("--title", default="Dictionary")
    ap.add_argument("--limit", type=int, default=0,
                     help="仅转换前 N 条，0 表示全部（先用小数字测试再跑全量）")
    ap.add_argument("--inflect-ru", action="store_true",
                     help="为俄语单词词头额外生成全部变格/变位形式并注册为索引项"
                          "（用于俄语作为词头的词典，需要 pymorphy3）")
    args = ap.parse_args()

    count = 0
    inflect_count = 0
    with open(args.xml_out, "w", encoding="utf-8") as out:
        out.write('<?xml version="1.0" encoding="UTF-8"?>\n')
        out.write(
            '<d:dictionary xmlns="http://www.w3.org/1999/xhtml" '
            'xmlns:d="http://www.apple.com/DTDs/DictionaryService-1.0.rng">\n'
        )

        for headwords, body in parse_dsl(args.dsl_path):
            if not headwords:
                continue
            count += 1
            if args.limit and count > args.limit:
                break

            main_head = headwords[0]
            eid = entry_id(count)

            body_html = "\n".join(
                convert_inline(line, main_head) for line in body
            )

            out.write(f'<d:entry id="{html.escape(eid)}" d:title="{html.escape(main_head)}">\n')
            # 所有同义词头都注册为可索引标题，这样查任意一个写法都能命中
            seen = set()
            for hw in headwords:
                if hw in seen:
                    continue
                seen.add(hw)
                out.write(f'  <d:index d:value="{html.escape(hw)}"/>\n')

            if args.inflect_ru:
                for hw in headwords:
                    if not RU_WORD_RE.match(hw):
                        continue
                    for form in russian_inflections(hw):
                        if form in seen:
                            continue
                        seen.add(form)
                        inflect_count += 1
                        out.write(f'  <d:index d:value="{html.escape(form)}" d:title="{html.escape(main_head)}"/>\n')

            out.write(f'  <h1>{html.escape(" / ".join(headwords))}</h1>\n')
            out.write(f'  <div class="entry-body">{body_html}</div>\n')
            out.write('</d:entry>\n')

            if count % 20000 == 0:
                print(f"...已转换 {count} 条", file=sys.stderr)

        out.write("</d:dictionary>\n")

    msg = f"完成，共转换 {count} 条词条"
    if args.inflect_ru:
        msg += f"，额外生成 {inflect_count} 个变格/变位索引项"
    print(f"{msg} -> {args.xml_out}", file=sys.stderr)


if __name__ == "__main__":
    main()
