"""Recompute saved Tethys experiments in isolated headless workbench sessions."""
import argparse
import json
import os
from pathlib import Path
import sys

from playwright.sync_api import Error as BrowserError, sync_playwright

ROOT = Path(__file__).resolve().parents[1]


def originals(doc, supplied):
    # Never open a path from untrusted JSON. The caller selects each input.
    refs = doc["files"]
    if not isinstance(refs, list) or len(refs) > 66:
        raise ValueError("Invalid input list")
    paths = []
    for ref in refs:
        matches = [path for path in supplied if path.name == ref["name"]
                   and path.stat().st_size == ref["size"]]
        if not matches:
            raise ValueError("Missing original or incorrect size. Supply it with --input")
        paths.extend(path for path in matches if path not in paths)
    if sum(path.stat().st_size for path in paths) > 160 * 1024 * 1024:
        raise ValueError("Originals exceed the workbench size limit")
    return paths


def replay(browser, workbench, config, inputs):
    if config.stat().st_size > 128 * 1024 + 128:
        raise ValueError("Experiment is too large")
    raw = config.read_bytes()
    doc = json.loads(raw)
    paths = originals(doc, inputs)
    with browser.new_context(locale="en-US", reduced_motion="reduce") as context:
        page = context.new_page()
        page.set_default_timeout(90000)
        page.goto(workbench.as_uri(), wait_until="networkidle")
        page.wait_for_function("document.body.dataset.settled==='1' && currentData?.builtin && !busy && !pendingCalc")
        # Use the workbench's own checksum, file matching, computation and
        # numerical comparison. A failed restore must never export the default view.
        picker = page.evaluate_handle("""() => {
          const input = document.createElement('input')
          input.type = 'file'
          input.multiple = true
          return input
        }""").as_element()
        if paths:
            picker.set_input_files(paths)
        result = page.evaluate("""async ([picker, text]) => {
          const file = new File([text], 'Tethys-experiment.json')
          await Experiment.open([file, ...picker.files])
          if (document.querySelector('#files').open || !exportData)
            return {error: document.querySelector('#importMsg').textContent}
          return {result: JSON.stringify(exportData)}
        }""", [picker, raw.decode("utf-8")])
        if "error" in result:
            raise ValueError(result["error"] or "Experiment did not restore")
        return json.loads(result["result"])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("experiments", nargs="+", type=Path)
    parser.add_argument("--input", action="append", type=Path, default=[], help="original file, repeatable")
    parser.add_argument("--workbench", type=Path, default=ROOT / "browser/platform/Tethys.html",
                        help="trusted local Tethys.html")
    parser.add_argument("--browser", default=os.getenv("TETHYS_BROWSER", "msedge" if os.name == "nt" else "chrome"))
    parser.add_argument("--out", type=Path, required=True, help="new output directory")
    args = parser.parse_args()
    html = args.workbench.resolve(strict=True)
    inputs = [path.absolute() for path in args.input]
    args.out.mkdir(parents=True, exist_ok=False)
    failed = 0
    with sync_playwright() as playwright:
        browser = playwright.chromium.launch(channel=args.browser, headless=True, args=["--enable-gpu"])
        try:
            for i, path in enumerate(args.experiments, 1):
                try:
                    data = replay(browser, html, path, inputs)
                    target = args.out / f"{i:04d}-{path.stem}.json"
                    target.write_text(json.dumps(data, ensure_ascii=False, allow_nan=False), encoding="utf8")
                    print(f"{path.name} -> {target}", flush=True)
                except (BrowserError, OSError, ValueError, TypeError, KeyError, RecursionError) as exc:
                    failed += 1
                    print(f"{path.name}: {exc}", file=sys.stderr)
        finally:
            browser.close()
    return int(failed > 0)


if __name__ == "__main__":
    sys.exit(main())
