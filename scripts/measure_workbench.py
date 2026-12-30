"""Measure the offline release or public site with a fresh browser context per run."""
import argparse
import hashlib
import json
import math
import os
from pathlib import Path
import statistics
import tempfile
import time

from playwright.sync_api import sync_playwright

ROOT = Path(__file__).resolve().parents[1]
SITE = "https://castiel-io.github.io/open-ocean-science-platform/"
IDLE = "!busy && !pendingCalc && !viewDirty && level === targetLevel && !storeTasks.size"


def require(condition, reason):
    if not condition:
        raise ValueError(reason)


def check_ray(page):
    return page.evaluate("""() => JSON.stringify([exportData.profile, exportData.params,
        exportData.acoustics?.rays, exportData.acoustics?.raw, exportData.charts])""")


def measure(browser, url, rate, early):
    with browser.new_context(locale="en-US", viewport=dict(width=1440, height=900),
                             offline=url.startswith("file:"), accept_downloads=True) as context:
        page = context.new_page()
        page.set_default_timeout(45000)
        errors = []
        page.on("pageerror", lambda _: errors.append("script"))
        session = context.new_cdp_session(page)
        session.send("Emulation.setCPUThrottlingRate", {"rate": rate})
        session.send("Network.enable")
        session.send("Network.setCacheDisabled", {"cacheDisabled": True})
        start = time.perf_counter()

        def elapsed():
            return (time.perf_counter() - start) * 1000

        page.goto(url, wait_until="commit")
        page.wait_for_function("document.body?.dataset.ready === '1'")
        record = dict(ready_ms=elapsed())
        if not early:
            page.wait_for_function("document.body.dataset.settled === '1' && " + IDLE)
            record["settled_ms"] = elapsed()
        record["heap_after_start_mib"] = session.send("Runtime.getHeapUsage")["usedSize"] / 2**20
        software = page.evaluate("""() => {
          const ext=gl.getExtension('WEBGL_debug_renderer_info')
          return ext ? /swiftshader|llvmpipe|software|basic render/i.test(
            gl.getParameter(ext.UNMASKED_RENDERER_WEBGL)) : null
        }""")
        start = time.perf_counter()
        page.click("[data-tab=argo]")
        page.select_option("#topic", "profile")
        page.wait_for_function("topic === 'profile' && level === 1 && " + IDLE)
        record["profile_ms"] = elapsed()
        start = time.perf_counter()
        page.click("[data-tab=audio]")
        page.select_option("#topic", "ray")
        page.wait_for_function("topic === 'ray' && !!exportData?.acoustics?.rays && " + IDLE)
        record["ray_ms"] = elapsed()
        page.evaluate("""() => {
          const clear = gl.clear.bind(gl)
          window.frameSamples = 0
          gl.clear = (...a) => { window.frameSamples++; return clear(...a) }
        }""")
        if not page.evaluate("replaying()"):
            page.click("#play")
        page.wait_for_function("replaying() && frameSamples > 2")
        start = time.perf_counter()
        page.click("#play")
        page.wait_for_function("!replaying() && " + IDLE)
        record["pause_ms"] = elapsed()
        page.wait_for_timeout(800)
        page.evaluate("window.frameSamples=0")
        page.wait_for_timeout(1500)
        record["paused_clears_1500ms"] = page.evaluate("frameSamples")
        require(record["paused_clears_1500ms"] == 0, "Unexpected GL clears while paused")
        expected = check_ray(page)
        page.click("header [data-act=import]")
        with page.expect_download() as event:
            page.click("#saveExperiment")
        data = Path(event.value.path()).read_bytes()
        experiment = json.loads(data)
        require(experiment["view"]["topic"] == "ray" and not experiment["files"], "Wrong saved scene")
        page.keyboard.press("Escape")
        page.click("[data-tab=argo]")
        page.select_option("#topic", "profile")
        page.wait_for_function("topic === 'profile' && " + IDLE)
        page.click("header [data-act=import]")
        with page.expect_file_chooser() as picker:
            page.click("#openExperiment")
        start = time.perf_counter()
        picker.value.set_files(dict(name="ray.json", mimeType="application/json", buffer=data))
        page.wait_for_function("topic === 'ray' && !el('files').open && " + IDLE)
        record["reopen_ms"] = elapsed()
        require(expected == check_ray(page), "Station, parameters, rays or charts changed after reopening")
        record["heap_after_reopen_mib"] = session.send("Runtime.getHeapUsage")["usedSize"] / 2**20
        require(not errors and page.evaluate("!gl.isContextLost() && !gl.getError()"), "Browser failure")
        return software, record


def distribution(values):
    ordered = sorted(values)
    return {k: round(v, 3) for k, v in dict(median=statistics.median(ordered),
            p95=ordered[math.ceil(.95*len(values))-1], maximum=ordered[-1]).items()}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    group = parser.add_mutually_exclusive_group()
    group.add_argument("--site", action="store_true", help="Open the published site over HTTPS")
    group.add_argument("--html", type=Path, default=ROOT / "_build/platform/release/Tethys.html")
    parser.add_argument("--early", action="store_true", help="Click as soon as ready during the intro")
    parser.add_argument("--runs", type=int, default=10)
    parser.add_argument("--cpu", type=int, choices=(1, 4), default=1)
    args = parser.parse_args()
    require(1 <= args.runs <= 100, "Use 1 to 100 repetitions")
    channel = os.environ.get("TETHYS_BROWSER", "msedge" if os.name == "nt" else "chrome")
    flags = ["--enable-gpu", "--no-first-run"]
    if os.name == "nt":
        flags.append("--use-angle=d3d11")
    if args.site:
        url, source = SITE, "public site"
    else:
        url = args.html.resolve(strict=True).as_uri()
        source = hashlib.sha256(args.html.read_bytes()).hexdigest()
    work = ROOT / "_build"
    work.mkdir(exist_ok=True)
    rows = []
    with tempfile.TemporaryDirectory(dir=work) as tmp:
        for key in ("TEMP", "TMP", "TMPDIR"):
            os.environ[key] = tmp
        with sync_playwright() as p:
            browser = p.chromium.launch(channel=channel, headless=True, args=flags)
            try:
                for _ in range(args.runs):
                    software, row = measure(browser, url, args.cpu, args.early)
                    rows.append(row)
                report = dict(source=source, early=args.early, chromium=browser.version.split(".")[0],
                              possible_software_gl=software, cpu_throttle=args.cpu, runs=len(rows),
                              summary={k: distribution([row[k] for row in rows]) for k in rows[0]})
            finally:
                browser.close()
    print(json.dumps(report, allow_nan=False, indent=2))


if __name__ == "__main__":
    main()
