"""Converts the user guide (headings, lists, paragraphs) to a plain HTML page.
Headings let screen reader users jump through the guide (NVDA: H key).
Usage: python md2html.py input.md output.html lang"""
import html
import re
import sys

def inline(s):
    s = html.escape(s, quote=False)
    return re.sub(r"`([^`]+)`", r"<code>\1</code>", s)

def convert(text, lang):
    out, para, in_list = [], [], None
    title = "RE4 Access"

    def flush():
        nonlocal para, in_list
        if para:
            out.append("<p>" + inline(" ".join(para)) + "</p>")
            para = []
        if in_list:
            out.append("</%s>" % in_list)
            in_list = None

    for line in text.splitlines():
        m = re.match(r"^(#{1,6}) (.*)$", line)
        lm = re.match(r"^- (.*)$", line)
        om = re.match(r"^\d+\. (.*)$", line)
        if m:
            flush()
            n = len(m.group(1))
            if n == 1:
                title = m.group(2)
            out.append("<h%d>%s</h%d>" % (n, inline(m.group(2)), n))
        elif lm or om:
            kind = "ul" if lm else "ol"
            if para:
                out.append("<p>" + inline(" ".join(para)) + "</p>")
                para = []
            if in_list != kind:
                if in_list:
                    out.append("</%s>" % in_list)
                out.append("<%s>" % kind)
                in_list = kind
            out.append("<li>" + inline((lm or om).group(1)) + "</li>")
        elif not line.strip():
            flush()
        else:
            if in_list:
                out.append("</%s>" % in_list)
                in_list = None
            para.append(line.strip())
    flush()
    return ('<!DOCTYPE html>\n<html lang="%s">\n<head>\n<meta charset="utf-8">\n'
            '<title>%s</title>\n</head>\n<body>\n%s\n</body>\n</html>\n') % (lang, html.escape(title), "\n".join(out))

if __name__ == "__main__":
    src, dst, lang = sys.argv[1], sys.argv[2], sys.argv[3]
    with open(src, encoding="utf-8") as f:
        text = f.read()
    with open(dst, "w", encoding="utf-8") as f:
        f.write(convert(text, lang))
