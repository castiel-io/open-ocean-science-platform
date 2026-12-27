"""Exercise real section controls, station selection and experiment replay."""
from argparse import ArgumentParser
import json
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory
from time import perf_counter

from playwright.sync_api import expect, sync_playwright

from fixtures import args, channel, data, root
from globe import open_platform
from experiments import save, choose, menu
from languages import english


def run(page, name, files=None):
    page.select_option('#surveyLine', name)
    if files:
        page.fill('#fileOrder', files)
    start = perf_counter()
    page.click('[data-act=run]')
    expect(page.locator('[data-act=run]')).to_be_enabled(timeout=60000)
    assert page.evaluate('!!result?.transect'), page.locator('#toast').inner_text()
    page.wait_for_function("!!result?.transect && level===targetLevel && !viewDirty", timeout=60000)
    expect(page.locator('#curtain')).to_be_visible()
    expect(page.locator('.transport')).to_be_hidden()
    page.wait_for_function('el("curtain").width>200 && !!el("cmax").textContent')
    print(name, round(1000*(perf_counter()-start)), 'ms including camera and layout')
    assert page.evaluate('!gl.getError() && !gl.isContextLost()')
    return page.evaluate('result.transect.total')


def enter(page):
    page.click('[data-tab=data]')
    page.select_option('#topic', 'study')
    page.select_option('#studyKind', 'transect')


def verify(page):
    enter(page)
    result = run(page, 'atlantic')
    assert abs(result['left_relative_sv']-5.599376401823) < 1e-8
    assert page.evaluate('result.transect.front.candidates===4 && motion.route.length===3')
    page.select_option('#language', 'en')
    english(page, 'Atlantic')
    page.click('[data-cast="2"]')
    expect(page.locator('#lineSample')).to_contain_text('6902771')
    page.click('#lineLayers summary')
    expect(page.locator('#lineLayers tbody tr')).to_have_count(109)
    page.click('#curtain', position={'x': 68, 'y': 56})
    expect(page.locator('#lineSample')).to_contain_text('6902746')
    page.locator('#curtain').press('ArrowRight')
    expect(page.locator('#lineLayers tbody tr')).to_have_count(110)
    expect(page.locator('#lineLayers tr.lineMatch')).to_have_count(2)
    assert page.evaluate('siteLon===result.transect.sites[1].lon && result.transect.active===1')
    page.click('[data-focus="4"]')
    expect(page.locator('#feature')).to_contain_text('m/s')
    page.click('[data-act=cut]')
    page.wait_for_function("level===1 && !viewDirty")
    assert page.evaluate("scene.field==='c' && sample.profile.length===110")
    page.keyboard.press('Escape')
    expect(page.locator('#feature')).to_be_hidden()
    page.click('#showFeature')
    expect(page.locator('#feature')).to_be_visible()
    page.click('[data-act=globe]')
    page.wait_for_function("level===0 && !viewDirty")
    with page.expect_download() as download:
        page.click('[data-act=export]')
    exported = json.loads(Path(download.value.path()).read_bytes())
    assert len(exported['combined']['stations']) == 3
    assert exported['transect']['active_station'] == 1 and len(exported['output']['origins']) == 3
    assert len(exported['transect']['common_depth_intervals_m']) == 2
    saved = save(page)
    doc = json.loads(saved['buffer'])
    assert doc['options']['cursor'][0] == 1 and doc['view']['chartAt'] == 4
    link = None
    if page.url.startswith('http'):
        page.evaluate("""Object.defineProperty(navigator,'clipboard',{value:{
            async writeText(text){window.copiedScene=text}
        }})""")
        page.click('#shareExperiment')
        page.wait_for_function('!!window.copiedScene')
        link = page.evaluate('window.copiedScene')
    page.keyboard.press('Escape')
    assert abs(run(page, 'arctic')['left_relative_sv']-.134684522723) < 1e-8
    assert run(page, 'indian')['left_relative_sv'] is None
    page.select_option('#station', '1')
    assert page.evaluate("""result.transect.sites[1].levels[3].method==='gap' &&
        result.transect.legs[0].eligible_layers===1 && result.transect.coverage[0].length>1""")
    english(page, 'Indian Ocean gap')
    total = run(page, 'custom', '2,3,10')
    assert total['complete_legs'] == 0 and total['left_relative_sv'] is None
    assert page.evaluate('result.transect.sites[1].rows.length===0 && motion.route.every(a=>!a.path.length)')
    english(page, 'Empty middle station')
    page.fill('#fileOrder', '2,2')
    page.click('[data-act=run]')
    expect(page.locator('#toast')).to_contain_text('distinct')
    assert page.evaluate('result.transect.sites.length===3')
    page.select_option('#language', 'zh-CN')
    reverse = run(page, 'custom', '10,2')
    assert abs(reverse['left_relative_sv']+4.56867091495) < 1e-8
    reversed_files = save(page)
    choose(page, reversed_files)
    expect(page.locator('#files')).to_be_hidden(timeout=30000)
    assert page.evaluate('result.transect.sites[0].wmo==="6902757" && jobOutput.origins.length===2')
    page.click('header [data-act=import]')
    choose(page, saved)
    expect(page.locator('#files')).to_be_hidden(timeout=30000)
    assert page.evaluate("result.transect.active===1 && chartAt===4 && jobOutput.args.preset==='atlantic'")
    if link:
        page.goto('about:blank')
        page.goto(link, wait_until='networkidle')
        page.wait_for_function("result?.transect?.active===1 && chartAt===4", timeout=60000)
        assert page.evaluate("jobOutput.args.preset==='atlantic' && !gl.getError()")
    page.click('[data-tab=argo]')
    assert page.evaluate('!motion?.route && currentData.profiles.length===31 && currentData.check.checked===3067')
    print('Station, section, depth, gaps, export and replay passed')


def check_batch(saved, expected, originals):
    with TemporaryDirectory(dir=root / 'tmp') as tmp:
        folder = Path(tmp)
        config, invalid = folder / 'section.json', folder / 'invalid.json'
        config.write_bytes(saved['buffer'])
        invalid.write_bytes(saved['buffer'].replace(b'Tethys experiment', b'invalid experiment'))
        command = [sys.executable, str(root.parents[1] / 'scripts/replay_experiments.py'),
                   '--out', str(folder / 'results'), str(invalid), str(config)]
        for item in reversed(originals):
            command.extend(['--input', str(data / item['name'])])
        run_cli = subprocess.run(command, timeout=180)
        assert run_cli.returncode == 1
        assert not (folder / 'results/0001-invalid.json').exists()
        actual = json.loads((folder / 'results/0002-section.json').read_bytes())
        assert actual['transect'] == expected['transect']
        assert actual['combined'] == expected['combined']
        print('Batch replay rejected invalid input and reproduced the imported section')


def imported(page, url):
    # Start with a reversed pair that does not match demo files 1 and 2.
    originals = [dict(name=name, mimeType='application/x-netcdf', buffer=(data / name).read_bytes())
                 for name in ('D6902757_001.nc', 'D6902746_001.nc')]
    menu(page)
    page.set_input_files('#pick', originals)
    page.wait_for_function("!busy && topic==='profile' && currentData.names.length===2")
    enter(page)
    assert abs(run(page, 'custom', '1,2')['left_relative_sv']+4.56867091495) < 1e-8
    saved = save(page)
    assert json.loads(saved['buffer'])['source']['kind'] == 'files'
    if url == (root / 'Tethys.html').as_uri():
        check_batch(saved, page.evaluate('exportData'), originals)
    page.click('#shareExperiment')
    expect(page.locator('#sceneURL')).to_be_hidden()
    page.goto('about:blank')
    page.goto(url, wait_until='networkidle')
    page.wait_for_function("document.body.dataset.settled==='1' && currentData?.builtin")
    menu(page)
    choose(page, saved, *reversed(originals))
    expect(page.locator('#files')).to_be_hidden(timeout=30000)
    assert page.evaluate("""result.transect.sites[0].wmo==='6902757' && jobOutput.origins.length===0 &&
        Math.abs(result.transect.total.left_relative_sv+4.56867091495)<1e-8""")
    print('Imported files reopened in experiment order, independently of the active demo')


def touch(page):
    enter(page)
    run(page, 'atlantic')
    page.tap('[data-cast="2"]')
    expect(page.locator('#curtain')).to_be_visible()
    page.tap('#curtain', position={'x': 50, 'y': 58})
    expect(page.locator('#readout')).to_contain_text('6902746')
    page.select_option('#language', 'en')
    english(page, 'Touch section')
    page.tap('[data-act=fold-chart]')
    expect(page.locator('#curtain')).to_be_hidden()
    page.tap('#showFeature')
    expect(page.locator('#curtain')).to_be_visible()
    assert page.evaluate('document.body.scrollWidth<=innerWidth && !gl.getError()')
    print('Touch section and bilingual controls passed')


def main():
    parser = ArgumentParser(description=__doc__)
    parser.add_argument('url', nargs='?', default=(root / 'Tethys.html').as_uri())
    url, errors = parser.parse_args().url, []
    with sync_playwright() as p:
        browser = p.chromium.launch(channel=channel, headless=True, args=args)
        try:
            desktop = open_platform(browser, url, errors)
            desktop.emulate_media(reduced_motion='reduce')
            desktop.wait_for_function("document.body.dataset.settled==='1'")
            verify(desktop)
            imported(desktop, url)
            desktop.close()
            touch(open_platform(browser, url, errors, phone=True))
            assert not errors, errors
        finally:
            browser.close()


if __name__ == '__main__':
    main()
