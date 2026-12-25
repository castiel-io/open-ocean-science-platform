"""Exercise the packed ESM tree on a loopback origin with a real profile."""
import argparse
import base64
import hashlib
import json
import tarfile
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

from playwright.sync_api import sync_playwright

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
VERSION = json.loads((HERE / "package.json").read_text("utf-8"))["version"]
ARCHIVE = ROOT / "_build" / "platform" / f"tethys-{VERSION}.tgz"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--argo", required=True, type=Path, help="Pinned D5900400_001.nc")
    parser.add_argument("--channel", default="msedge", help="Installed Playwright browser channel")
    args = parser.parse_args()
    profile = args.argo.read_bytes()
    manifest = json.loads((HERE.parent / "platform/data/profiles.json").read_text("utf-8"))
    expected = next(row["sha256"] for row in manifest if row["path"].endswith("/D5900400_001.nc"))
    if hashlib.sha256(profile).hexdigest() != expected:
        raise ValueError("Unexpected Argo fixture")

    # Serve only scripts and Wasm from the archive. The profile is passed
    # directly to the test context, never exposed by the HTTP server.
    page_html = b"""<!doctype html><meta charset=utf-8><link rel=icon href="data:,">
    <script type=importmap>{"imports":{"@castiel-io/tethys":"/package/index.mjs"}}</script>"""
    assets = {"/": ("text/html", page_html),
              "/verify.mjs": ("text/javascript", (HERE / "verify.mjs").read_bytes())}
    with tarfile.open(ARCHIVE, "r:gz") as archive:
        for member in archive:
            if not member.isfile() or not member.name.endswith((".js", ".mjs", ".wasm")):
                continue
            mime = "application/wasm" if member.name.endswith(".wasm") else "text/javascript"
            assets["/" + member.name] = (mime, archive.extractfile(member).read())

    class Handler(BaseHTTPRequestHandler):
        def do_GET(self):
            if self.path not in assets:
                self.send_error(404)
                return
            mime, content = assets[self.path]
            self.send_response(200)
            self.send_header("Content-Type", mime)
            self.send_header("Content-Length", str(len(content)))
            self.end_headers()
            self.wfile.write(content)

        def log_message(self, *args):
            pass

    with ThreadingHTTPServer(("127.0.0.1", 0), Handler) as server:
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        try:
            with sync_playwright() as playwright:
                browser = playwright.chromium.launch(channel=args.channel, headless=True)
                try:
                    page = browser.new_page()
                    errors = []
                    page.on("pageerror", lambda error: errors.append(str(error)))
                    page.goto(f"http://127.0.0.1:{server.server_port}/", wait_until="networkidle")
                    result = page.evaluate("""async data => {
                      const { verify } = await import('/verify.mjs')
                      const bytes = Uint8Array.from(atob(data), c => c.charCodeAt(0))
                      return verify(new File([bytes], 'D5900400_001.nc'))
                    }""", base64.b64encode(profile).decode("ascii"))
                    if errors or result.get("argoWorker") != "passed":
                        raise RuntimeError(errors or result)
                    print(args.channel, browser.version, result)
                finally:
                    browser.close()
        finally:
            server.shutdown()
            thread.join()


if __name__ == "__main__":
    main()
