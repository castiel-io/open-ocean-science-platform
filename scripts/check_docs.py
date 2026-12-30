"""Check repository Markdown links against tracked paths and GitHub headings."""
from functools import lru_cache
from pathlib import Path
import json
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


def check_versions(name, text):
    if name not in {"README.md", "README.zh-CN.md", "README.mbt.md"}:
        return
    installs = re.findall(r"^moon add castiel-io/tethys@(\S+)", text, re.M)
    if set(installs) != {VERSION}:
        raise ValueError(f"{name}: expected Mooncakes version {VERSION}")
    if name == "README.mbt.md":
        return
    package = json.loads((ROOT / "browser/package/package.json").read_text(encoding="utf-8"))
    npm = package["version"]
    installs = re.findall(r"^npm (?:i|install) @castiel-io/tethys@(\S+)", text, re.M)
    if set(installs) != {npm}:
        raise ValueError(f"{name}: expected npm version {npm}")
    intro = text.split("## ", 1)[0]
    if re.findall(r"\b\d+\.\d+\.\d+\b", intro) != [VERSION, npm]:
        raise ValueError(f"{name}: check both versions in the introduction")
    downloads = [url for url in links(text) if "/releases/download/" in url]
    for suffix in ("Tethys.html", ".zip"):
        asset = "Tethys.html" if suffix == "Tethys.html" else f"castiel-io-tethys-{VERSION}.zip"
        expected = f"https://github.com/{REPO}/releases/download/v{VERSION}/{asset}"
        if {url for url in downloads if url.endswith(suffix)} != {expected}:
            raise ValueError(f"{name}: check release links for {asset}")


def check(tracked, registry_page):
    paths = set(tracked)
    missing = {"README.md", "README.zh-CN.md", "README.mbt.md"} - paths
    if missing:
        raise ValueError(f"Missing guides: {sorted(missing)}")
    folders = {d.as_posix() for f in paths for d in Path(f).parents}
    errors = []
    count = 0
    for name in sorted(p for p in paths if p.endswith(".md")):
        text = (ROOT / name).read_text(encoding="utf-8")
        if name == "README.md":
            if text.strip() != registry_page.strip():
                raise ValueError("Registry README differs from repository README")
            text = registry_page
        check_versions(name, text)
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
