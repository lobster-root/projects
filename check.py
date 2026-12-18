#!/usr/bin/env python3
"""Перевірка сайту перед публікацією: биті посилання, картинки без опису, забуті заглушки."""
import sys
from html.parser import HTMLParser
from pathlib import Path

SITE = Path(__file__).parent / "site"


class Page(HTMLParser):
    def __init__(self):
        super().__init__()
        self.links, self.ids, self.errors = [], set(), []

    def handle_starttag(self, tag, attrs):
        a = dict(attrs)
        if "id" in a:
            self.ids.add(a["id"])
        if tag == "img" and not a.get("alt"):
            self.errors.append(f"картинка без опису: {a.get('src')}")
        self.links += [a[k] for k in ("href", "src") if a.get(k)]


def check(path: Path) -> list[str]:
    page = Page()
    page.feed(path.read_text(encoding="utf-8"))
    errors = page.errors
    for link in page.links:
        if link.startswith("TODO"):
            errors.append(f"заглушка замість посилання: {link}")
        elif link.startswith("#"):
            if link[1:] not in page.ids:
                errors.append(f"немає такого розділу: {link}")
        elif link.startswith("http://"):
            errors.append(f"посилання без HTTPS: {link}")
        elif not link.startswith(("https://", "mailto:", "data:")):
            if not (path.parent / link).is_file():
                errors.append(f"немає файлу: {link}")
    return errors


problems = [f"{p.name}: {e}" for p in sorted(SITE.rglob("*.html")) for e in check(p)]
print("\n".join(problems) or "Сайт перевірено, помилок немає")
sys.exit(bool(problems))
