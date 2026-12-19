#!/usr/bin/env python3
"""Generate docs/api.html from docs/api.template.html, moon.mod, pkg.generated.mbti and /// docs.

Every public declaration of every package is listed: root, store, ingest, ui,
web, desktop and laws. Packages that do not emit pkg.generated.mbti on the
default backend (web is JS-only, desktop is native-only) are read from source.

The script also refreshes the version markers in the static pages so a version
bump in moon.mod does not leave stale numbers behind.
"""

from __future__ import annotations

import html
import pathlib
import re

ROOT = pathlib.Path(__file__).resolve().parent.parent
TEMPLATE = ROOT / "docs" / "api.template.html"
OUT = ROOT / "docs" / "api.html"
PAGES = [ROOT / "docs" / name for name in ("index.html", "guide.html", "demo.html")]

DECL_SRC = re.compile(
    r"^pub(?:\([a-z]+\))?\s+(?:fn(?:\[[^\]]*\])?|let|struct|enum|suberror|trait|type)\s+([A-Za-z_]\w*(?:::[A-Za-z_]\w*)?)"
)
IMPL_SRC = re.compile(
    r"^pub\s+impl(?:\[[^\]]*\])?\s+.+?\bfor\s+([A-Za-z_]\w*)\s+with\s+fn\s+([A-Za-z_]\w*)"
)
SECTION_NAMES = {
    "Values": "Values",
    "Errors": "Errors",
    "Types and methods": "Types and methods",
    "Type aliases": "Type aliases",
    "Traits": "Traits",
}


def read_meta():
    mod = (ROOT / "moon.mod").read_text(encoding="utf-8")
    name = re.search(r'^name\s*=\s*"([^"]+)"', mod, re.M).group(1)
    version = re.search(r'^version\s*=\s*"([^"]+)"', mod, re.M).group(1)
    return name, version


def collect_docs(folder: pathlib.Path):
    docs = {}
    for path in sorted(folder.glob("*.mbt")):
        if path.name.endswith(("_test.mbt", "_wbtest.mbt")):
            continue
        pending = []
        for line in path.read_text(encoding="utf-8").splitlines():
            s = line.strip()
            if s == "///|":
                pending = []
                continue
            if s.startswith("///"):
                pending.append(s[3:].strip())
                continue
            if s.startswith("#"):
                continue
            m = DECL_SRC.match(s)
            if m and pending:
                docs[m.group(1)] = " ".join(p for p in pending if p and not p.startswith("```"))
            else:
                impl = IMPL_SRC.match(s)
                if impl and pending:
                    docs[f"{impl.group(1)}::{impl.group(2)}"] = " ".join(
                        p for p in pending if p and not p.startswith("```")
                    )
            pending = []
    return docs


def section_for(line: str) -> str:
    stripped = line.strip()
    if stripped.startswith("pub using"):
        return "Re-exports"
    if "suberror" in stripped:
        return "Errors"
    if re.match(r"^pub(?:\([a-z]+\))?\s+(?:fn|let)\b", stripped):
        return "Values"
    if re.match(r"^pub(?:\([a-z]+\))?\s+(?:struct|enum)\b", stripped):
        return "Types and methods"
    if re.match(r"^pub(?:\([a-z]+\))?\s+trait\b", stripped):
        return "Traits"
    if re.match(r"^pub\s+typealias\b", stripped):
        return "Type aliases"
    return "Types and methods"


def parse_mbti(mbti_path: pathlib.Path):
    """Return a list of {section, key, lines} entries in file order."""
    lines = mbti_path.read_text(encoding="utf-8").splitlines()
    entries = []
    section = "Values"
    i = 0
    while i < len(lines):
        line = lines[i]
        stripped = line.strip()
        if stripped.startswith("// ") and stripped[3:] in SECTION_NAMES:
            section = SECTION_NAMES[stripped[3:]]
            i += 1
            continue
        if not stripped.startswith("pub"):
            i += 1
            continue
        if stripped.startswith("pub impl"):
            i += 1
            continue
        block = [line]
        depth = line.count("{") - line.count("}")
        j = i + 1
        while depth > 0 and j < len(lines):
            block.append(lines[j])
            depth += lines[j].count("{") - lines[j].count("}")
            j += 1
        key = stripped
        name_m = re.search(
            r"^pub(?:\([a-z]+\))?\s+(?:fn(?:\[[^\]]*\])?|let|struct|enum|suberror|trait|type|using)\s*([A-Za-z_]\w*(?:::[A-Za-z_]\w*)?)?",
            stripped,
        )
        if name_m and name_m.group(1):
            key = name_m.group(1)
        entries.append(
            {
                "section": section if not stripped.startswith("pub using") else "Re-exports",
                "key": key,
                "lines": block,
            }
        )
        i = j
    return entries


def entries_from_source(folder: pathlib.Path):
    """Fallback for packages without a generated mbti on the default backend."""
    entries = []
    for path in sorted(folder.glob("*.mbt")):
        if path.name.endswith(("_test.mbt", "_wbtest.mbt")):
            continue
        lines = path.read_text(encoding="utf-8").splitlines()
        i = 0
        while i < len(lines):
            stripped = lines[i].strip()
            if not re.match(r"^pub(?:\([a-z]+\))?\s+(?:fn|struct|enum|suberror|trait|type)\b", stripped):
                i += 1
                continue
            block = [stripped]
            depth = stripped.count("(") - stripped.count(")")
            j = i
            while (depth > 0 or not re.search(r"(?:\{|$)", block[-1])) and j + 1 < len(lines):
                j += 1
                nxt = lines[j].strip()
                block.append(nxt)
                depth += nxt.count("(") - nxt.count(")")
                if depth <= 0 and nxt.endswith("{"):
                    break
            # drop method bodies for structs/enums
            cleaned = []
            for index, part in enumerate(block):
                if index > 0 and part.endswith("{"):
                    cleaned.append(part)
                    break
                cleaned.append(part)
            joined = " ".join(cleaned)
            joined = re.sub(r"\s*\{\s*$", "", joined)
            joined = re.sub(r"\s+", " ", joined).strip()
            name_m = DECL_SRC.match(joined)
            key = name_m.group(1) if name_m else joined
            entries.append(
                {
                    "section": section_for(joined),
                    "key": key,
                    "lines": [joined],
                }
            )
            i = j + 1 if j > i else i + 1
    return entries


def main():
    mod_name, version = read_meta()
    src = ROOT / "src"
    packages = []
    for pkg_dir in sorted(p.parent for p in src.rglob("moon.pkg")):
        rel = pkg_dir.relative_to(src).as_posix()
        parts = rel.split("/")
        if "examples" in parts or "internal" in parts:
            continue
        mbti = pkg_dir / "pkg.generated.mbti"
        docs = collect_docs(pkg_dir)
        entries = parse_mbti(mbti) if mbti.exists() else entries_from_source(pkg_dir)
        pkg_name = mod_name if rel == "." else f"{mod_name}/{rel}"
        slug = "pkg-root" if rel == "." else "pkg-" + rel.replace("/", "-")
        packages.append((pkg_name, slug, entries, docs, mbti.exists()))

    total_items = sum(len(entries) for _, _, entries, _, _ in packages)
    nav_html = "\n        ".join(
        f'<a href="#{slug}" title="{html.escape(pkg_name)}">{html.escape(pkg_name.split("/")[-1])} <b>({len(entries)})</b></a>'
        for pkg_name, slug, entries, _, _ in packages
    )

    sections = []
    for pkg_name, slug, entries, docs, has_mbti in packages:
        order = ["Values", "Errors", "Types and methods", "Type aliases", "Traits", "Re-exports"]
        groups = {name: [] for name in order}
        for item in entries:
            groups.setdefault(item["section"], []).append(item)
        rows = []
        for category in order:
            items = groups.get(category, [])
            if not items:
                continue
            rows.append(f'          <div class="api-cat">{html.escape(category.upper())}</div>')
            for item in items:
                sig = html.escape("\n".join(item["lines"]), quote=False)
                doc = docs.get(item["key"], "")
                doc_html = (
                    f'\n            <p class="decl-doc">{html.escape(doc, quote=False)}</p>'
                    if doc
                    else ""
                )
                rows.append(
                    f'          <div class="decl-row">\n'
                    f'            <pre class="decl-sig" data-nocheck>{sig}</pre>{doc_html}\n'
                    f'          </div>'
                )
        source_note = "" if has_mbti else ' <span class="chip">from source (target-only package)</span>'
        sections.append(
            f'        <section class="api-pkg" data-pkg="{html.escape(pkg_name)}" id="{slug}">\n'
            f'          <div class="pkg-head"><h2>{html.escape(pkg_name)}</h2><div><span class="chip">{len(entries)} items</span>{source_note}</div></div>\n'
            f'          <div class="pkg-body">\n'
            + "\n".join(rows)
            + "\n          </div>\n        </section>"
        )

    tpl = TEMPLATE.read_text(encoding="utf-8")
    out = (
        tpl.replace("<!-- VERSION -->", version)
        .replace("<!-- PKG_COUNT -->", str(len(packages)))
        .replace("<!-- ITEM_COUNT -->", str(total_items))
        .replace("<!-- PKG_NAV -->", nav_html)
        .replace("<!-- GENERATED_API -->", "\n".join(sections))
    )
    OUT.write_text(out, encoding="utf-8", newline="\n")

    for page in PAGES:
        if not page.exists():
            continue
        text = page.read_text(encoding="utf-8")
        updated = re.sub(
            r'(<b id="m-ver">)v?[^<]*(</b>)',
            rf"\g<1>v{version}\2",
            text,
        )
        if updated != text:
            page.write_text(updated, encoding="utf-8", newline="\n")

    print(
        f"wrote {OUT.relative_to(ROOT)} ({len(packages)} packages, {total_items} declarations)"
    )


if __name__ == "__main__":
    main()
