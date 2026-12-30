"""Check repository Markdown links against tracked paths and GitHub headings."""
from functools import lru_cache
from pathlib import Path
import posixpath
import re
import subprocess
from urllib.parse import unquote, urlsplit

ROOT = Path(__file__).resolve().parents[1]
REPO = "castiel-io/open-ocean-science-platform"
VERSION = re.search(r'^version = "([^"]+)"', (ROOT / "moon.mod").read_text(), re.M)[1]


def tracked_files():
    if (ROOT / ".git").exists():
        return subprocess.check_output(["git", "ls-files", "-z"], cwd=ROOT).decode().split("\0")[:-1]
    # GitHub source archives include the explicit path list but no .git directory.
    rules = (ROOT / ".gitignore").read_text(encoding="utf-8").splitlines()
    return [r[2:] for r in rules if r.startswith("!/") and not r.endswith("/") and (ROOT / r[2:]).is_file()]


def links(text):
    # Inline links, nested badge images and reference definitions used here.
    text = re.sub(r"^(\x60{3}|~~~).*?^\1\s*$", "", text, flags=re.M | re.S)
    yield from re.findall(r"\]\(\s*<?([^\s)>]+)", text)
    yield from re.findall(r"^\s*\[[^]]+\]:\s*<?([^\s>]+)", text, re.M)
    yield from re.findall(r'<(?:img|a)\s[^>]*?(?:src|href)=["\x27]([^"\x27]+)', text)


@lru_cache(maxsize=None)
def headings(path):
    text = (ROOT / path).read_text(encoding="utf-8")
    ids = set(re.findall(r'<a\s+(?:id|name)="([^"]+)"', text))
    for title in re.findall(r"^#{1,6}\s+(.+)$", text, re.M):
        slug = re.sub(r"[^\w -]", "", title.lower().strip()).replace(" ", "-")
        anchor, i = slug, 0
        while anchor in ids:
            i += 1
            anchor = f"{slug}-{i}"
        ids.add(anchor)
    return ids


def check(tracked, registry_page):
    paths = set(tracked)
    folders = {d.as_posix() for f in paths for d in Path(f).parents}
    errors = []
    count = 0
    for name in sorted(p for p in paths if p.endswith(".md")):
        text = (ROOT / name).read_text(encoding="utf-8")
        if name == "README.md":
            if text.strip() != registry_page.strip():
                raise ValueError("Registry README differs from repository README")
            text = registry_page
        for url in links(text):
            parsed = urlsplit(url)
            path = unquote(parsed.path)
            fragment = unquote(parsed.fragment)
            if parsed.netloc or parsed.scheme:
                match = re.fullmatch(rf"https://(?:github\.com/{REPO}/(blob|tree)/|"
                                     rf"raw\.githubusercontent\.com/{REPO}/)(?:main|v{re.escape(VERSION)})/(.+)",
                                     url.split("#")[0])
                if not match:
                    continue
                target = unquote(match[2])
                valid = target in (folders if match[1] == "tree" else paths)
            else:
                if path and name in {"README.md", "README.mbt.md"}:
                    errors.append(f"{name}: relative path on Mooncakes: {url}")
                target = posixpath.normpath(posixpath.join(posixpath.dirname(name), path)) if path else name
                valid = target in paths or target in folders
            count += 1
            if not valid or (fragment and target.endswith(".md") and fragment not in headings(target)):
                errors.append(f"{name}: missing target {url}")
    if errors:
        raise ValueError("\n".join(errors))
    print(f"Verified {count} repository links and anchors")


if __name__ == "__main__":
    check(tracked_files(), (ROOT / "README.md").read_text(encoding="utf-8"))
