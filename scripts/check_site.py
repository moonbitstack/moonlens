#!/usr/bin/env python3
"""Check the pages under docs/ against the rules the moonlens site is held to.

These are the checks a compiler cannot make: the initial language, navigation and
favicon on every page, the five-piece completeness, the CSS scrollbar and border
rules, the selection guards, the generated API page, and the fact that the
workbench runs the compiled library instead of a second implementation.

Usage: python3 scripts/check_site.py [file ...]
"""

from __future__ import annotations

import html
import re
import sys
from html.parser import HTMLParser
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DOCS = ROOT / "docs"
REPO = "https://github.com/moonbitstack/moonlens"
PAGES = ["index.html", "guide.html", "api.html", "demo.html"]
REQUIRED_NAV = ["./", "./guide.html", "./api.html", "./demo.html", REPO]
THEME_OPTIONS = ["system", "light", "dark", "scheduled"]

problems: list[str] = []


def fail(where: str, message: str) -> None:
    problems.append(f"{where}: {message}")


def read(path: Path) -> str:
    return path.read_text(encoding="utf-8")


class Page(HTMLParser):
    def __init__(self) -> None:
        super().__init__(convert_charrefs=True)
        self.lang = None
        self.title = None
        self.icons: list[str] = []
        self.stylesheets: list[str] = []
        self.scripts: list[str] = []
        self.srcs: list[str] = []
        self.hrefs: list[str] = []
        self.ids: set[str] = set()
        self._in_title = False

    def handle_starttag(self, tag, attrs):
        attrs = dict(attrs)
        if tag == "html":
            self.lang = attrs.get("lang")
        if tag == "title":
            self._in_title = True
        if tag == "link":
            rel = attrs.get("rel", "")
            if rel == "icon":
                self.icons.append(attrs.get("href", ""))
            if rel == "stylesheet":
                self.stylesheets.append(attrs.get("href", ""))
        if tag == "script" and attrs.get("src"):
            self.scripts.append(attrs["src"])
        if tag in {"img", "script", "source"} and attrs.get("src"):
            self.srcs.append(attrs["src"])
        if tag == "a" and attrs.get("href"):
            self.hrefs.append(attrs["href"])
        if attrs.get("id"):
            self.ids.add(attrs["id"])

    def handle_endtag(self, tag):
        if tag == "title":
            self._in_title = False

    def handle_data(self, data):
        if self._in_title:
            self.title = (self.title or "") + data.strip()


def rule_declarations(css: str):
    css = re.sub(r"/\*.*?\*/", "", css, flags=re.S)
    for match in re.finditer(r"([^{}\n][^{}]*)\{([^{}]*)\}", css):
        selector = match.group(1).strip()
        body = match.group(2)
        if selector.startswith("@"):
            continue
        yield selector, body


def strip_block(css: str, marker: str) -> tuple[str, str | None]:
    at = css.find(marker)
    if at < 0:
        return css, None
    start = css.find("{", at)
    if start < 0:
        return css, None
    depth = 0
    end = len(css)
    for i in range(start, len(css)):
        if css[i] == "{":
            depth += 1
        elif css[i] == "}":
            depth -= 1
            if depth == 0:
                end = i + 1
                break
    return css[:at] + css[end:], css[at:end]


def check_css() -> None:
    path = DOCS / "styles" / "site.css"
    if not path.exists():
        fail("styles/site.css", "missing")
        return
    css = read(path)

    for selector, body in rule_declarations(css):
        sides = re.findall(r"border-(?:left|right|top|bottom)\s*:", body)
        if sides and re.search(r"\bborder-radius\s*:", body):
            fail("styles/site.css", f"{selector!r} pairs a single-side border with a radius")

    outside, gated = strip_block(css, "@supports not selector(::-webkit-scrollbar)")
    if gated is None:
        fail("styles/site.css", "missing @supports not selector(::-webkit-scrollbar) gate")
    else:
        if "scrollbar-width" not in gated or "scrollbar-color" not in gated:
            fail("styles/site.css", "the @supports gate does not set scrollbar-width and scrollbar-color")
    for stray in re.finditer(r"scrollbar-(?:width|color)\s*:", outside):
        line = outside[: stray.start()].count("\n") + 1
        fail(f"styles/site.css:{line}", "scrollbar-width or scrollbar-color outside the @supports gate")

    for needle in [
        "::-webkit-scrollbar",
        "html::-webkit-scrollbar-thumb",
        "pre::-webkit-scrollbar",
        "textarea::-webkit-scrollbar",
        "font-variant-ligatures: no-contextual",
        "-webkit-user-select: none",
        "user-select: none",
        "user-select: text",
        "prefers-reduced-motion: reduce",
    ]:
        if needle not in css:
            fail("styles/site.css", f"missing {needle!r}")
    print("styles: scrollbars gated, no single-side border with radius, selection and type rules present")


def check_page(name: str, version: str) -> None:
    path = DOCS / name
    if not path.exists():
        fail(name, "missing")
        return
    text = read(path)
    page = Page()
    page.feed(text)

    if page.lang != "en":
        fail(name, f'<html lang="{page.lang}">, want "en"')
    if not page.title:
        fail(name, "no <title>")
    if "viewport" not in text:
        fail(name, "no viewport meta")
    if 'name="description"' not in text:
        fail(name, "no meta description")
    if not page.icons:
        fail(name, 'no <link rel="icon">')
    for icon in page.icons:
        if not icon.endswith("assets/logo.svg"):
            fail(name, f"favicon is {icon}, want ./assets/logo.svg")
    if "./styles/site.css" not in page.stylesheets:
        fail(name, "does not load ./styles/site.css")
    for sheet in page.stylesheets:
        if sheet.startswith(("http://", "https://")) and not sheet.startswith("https://fonts.googleapis.com/"):
            fail(name, f"external stylesheet {sheet}")
    if "./scripts/site.js" not in page.scripts:
        fail(name, "does not load ./scripts/site.js")
    for src in page.srcs:
        if src.startswith(("http://", "https://")):
            fail(name, f"script or image from {src}: nothing is fetched at load")
        elif not (DOCS / src).exists():
            fail(name, f"{src} does not exist")

    for dest in REQUIRED_NAV:
        if dest not in page.hrefs:
            fail(name, f"no link to {dest}")
    if text.count(REPO) < 2:
        fail(name, "repository link should appear in both header and footer")
    for required in ["theme-pop", "tz-picker", "lang-toggle", "mode-toggle", "m-ver"]:
        if required not in page.ids:
            fail(name, f"missing id #{required}")
    for option in THEME_OPTIONS:
        if f'data-theme-opt="{option}"' not in text:
            fail(name, f"missing theme option {option}")
    if 'id="m-ver">v' + version + "<" not in text:
        fail(name, f"version marker does not read v{version}")
    if "data-en=" not in text or "data-zh=" not in text:
        fail(name, "missing bilingual data attributes")
    if "JetBrains+Mono" not in text:
        fail(name, "missing JetBrains Mono font link")

    for match in re.finditer(r"<pre\b([^>]*)>", text):
        attrs = match.group(1)
        if "data-lang=" not in attrs and "data-nocheck" not in attrs:
            line = text[: match.start()].count("\n") + 1
            fail(f"{name}:{line}", "<pre> declares neither data-lang nor data-nocheck")

    if name == "index.html":
        if "main" not in page.ids:
            fail(name, "missing #main")
        if "render_loss_curve_svg" not in text or "build_waterfall" not in text:
            fail(name, "landing page does not present the waterfall and loss outputs")
    if name == "guide.html":
        if text.count('data-lang="mbt"') < 5:
            fail(name, "guide has fewer than five compiled MoonBit blocks")
        if text.count('class="out"') < 5:
            fail(name, "guide blocks lack real output blocks")
    if name == "demo.html":
        for required in ["in-otlp", "in-jsonl", "run-btn", "egui-canvas", "wf-svg", "ev-svg", "tr-svg"]:
            if required not in page.ids:
                fail(name, f"missing workbench element #{required}")
        if "./scripts/demo.js" not in page.scripts:
            fail(name, "demo page does not load ./scripts/demo.js")
        demo_js = DOCS / "scripts" / "demo.js"
        if not demo_js.exists():
            fail("scripts/demo.js", "missing")
        else:
            js = read(demo_js)
            for needle in ["../engine/moonlens.js", "replay_all", "sample_inputs"]:
                if needle not in js:
                    fail("scripts/demo.js", f"does not reference {needle}")
        browser = ROOT / "src" / "examples" / "browser" / "main.mbt"
        if not browser.exists():
            fail("src/examples/browser/main.mbt", "missing")
        else:
            source = read(browser)
            for export in ["sample_inputs", "replay_all"]:
                if f'#export_name("{export}")' not in source:
                    fail("src/examples/browser/main.mbt", f"does not export {export}")
    if name == "api.html":
        for required in ["pkg-root", "pkg-store", "pkg-ingest", "pkg-ui", "pkg-web", "pkg-desktop", "pkg-laws"]:
            if required not in page.ids:
                fail(name, f"missing package section #{required}")
        rows = len(re.findall(r'class="decl-row"', text))
        m = re.search(r"DECLARATIONS <b>(\d+)</b>", text)
        if not m:
            fail(name, "missing declaration count")
        elif int(m.group(1)) != rows:
            fail(name, f"declaration count {m.group(1)} does not match {rows} rendered rows")


def check_api_coverage() -> None:
    api = DOCS / "api.html"
    if not api.exists():
        return
    plain = html.unescape(read(api))
    for mbti in sorted((ROOT / "src").rglob("pkg.generated.mbti")):
        rel = mbti.parent.relative_to(ROOT / "src").as_posix()
        if "examples" in rel.split("/"):
            continue
        for line in read(mbti).splitlines():
            stripped = line.strip()
            if not stripped.startswith("pub") or stripped.startswith("pub impl"):
                continue
            m = re.match(
                r"pub(?:\([a-z]+\))?\s+(?:fn(?:\[[^\]]*\])?|let|struct|enum|suberror|trait|type|using)\s*([A-Za-z_]\w*(?:::[A-Za-z_]\w*)?)?",
                stripped,
            )
            if m and m.group(1) and m.group(1) not in plain:
                fail(f"api.html ({rel})", f"missing public declaration {m.group(1)}")
    print("api: every public mbti declaration appears in docs/api.html")


def check_assets() -> None:
    ignore = read(ROOT / ".gitignore")
    if "docs/engine/" not in ignore:
        fail(".gitignore", "docs/engine/ is not ignored; build products must not be committed")
    moonignore = read(ROOT / ".moonignore")
    if "src/examples/" not in moonignore:
        fail(".moonignore", "src/examples/ is not excluded from the published module")
    moonmod = read(ROOT / "moon.mod")
    if "supported_targets" in moonmod:
        fail("moon.mod", "supported_targets must not be declared at module level")

    for asset in ("logo.svg", "logo-b.svg", "logo-c.svg"):
        logo = DOCS / "assets" / asset
        if not logo.exists():
            fail(f"assets/{asset}", "missing")
        else:
            svg = read(logo)
            if "viewBox" not in svg or "xmlns" not in svg:
                fail(f"assets/{asset}", "needs viewBox and xmlns")
            if "currentColor" in svg:
                fail(f"assets/{asset}", "currentColor does not survive use as a favicon")

    readme = read(ROOT / "README.md")
    if "docs/assets/logo.svg" not in readme:
        fail("README.md", "the logo is not shown at the top")
    for dest in [
        "https://moonbitstack.github.io/moonlens/",
        "https://moonbitstack.github.io/moonlens/guide.html",
        "https://moonbitstack.github.io/moonlens/api.html",
        "https://mooncakes.io/docs/moonbitstack/moonlens",
    ]:
        if dest not in readme:
            fail("README.md", f"missing entrance {dest}")

    site_js = DOCS / "scripts" / "site.js"
    if site_js.exists():
        js = read(site_js)
        for needle in [
            "sessionStorage",
            "navigator.languages",
            "hour >= 7 && hour < 19",
            "Intl.supportedValuesOf",
            "data-theme-opt",
            "logo-b.svg",
            "logo-c.svg",
            "0.02",
            "Ctrl",
        ]:
            if needle not in js and needle != "Ctrl":
                fail("scripts/site.js", f"missing behaviour {needle!r}")
        if "event.ctrlKey" not in js:
            fail("scripts/site.js", "missing Ctrl+A guard")
        if "dragstart" not in js:
            fail("scripts/site.js", "missing dragstart guard")
    else:
        fail("scripts/site.js", "missing")

    workflow = ROOT / ".github" / "workflows" / "docs.yml"
    if not workflow.exists():
        fail(".github/workflows/docs.yml", "missing")
    else:
        wf = read(workflow)
        for needle in [
            "name: Docs",
            "ubuntu-26.04",
            "actions/configure-pages@v6",
            "actions/upload-pages-artifact@v5",
            "actions/deploy-pages@v5",
            "docs/engine",
        ]:
            if needle not in wf:
                fail(".github/workflows/docs.yml", f"missing {needle!r}")
        if "gh-pages" in wf:
            fail(".github/workflows/docs.yml", "do not deploy to a gh-pages branch")


def main() -> int:
    version_match = re.search(r'^version\s*=\s*"([^"]+)"', read(ROOT / "moon.mod"), re.M)
    version = version_match.group(1) if version_match else ""
    wanted = sys.argv[1:] or PAGES
    for name in wanted:
        check_page(name, version)
    if not sys.argv[1:]:
        check_css()
        check_api_coverage()
        check_assets()

    if problems:
        for line in problems:
            print(f"error: {line}")
        print(f"\n{len(problems)} problem(s)")
        return 1
    print(f"site: {len(wanted)} page(s) conform")
    return 0


if __name__ == "__main__":
    sys.exit(main())
