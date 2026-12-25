"""Check the packaged acoustic workspace with pointer, keyboard, files and touch."""
from argparse import ArgumentParser
import json
from pathlib import Path
from time import perf_counter

from playwright.sync_api import expect, sync_playwright

from fixtures import args, channel, data, root
from globe import open_platform
from experiments import save, choose, menu
from languages import english


def ready(page, name):
    page.wait_for_function("""name=>exportData?.params.surveyLine===name &&
        !!result?.propagation && level===targetLevel && !viewDirty &&
        !el('readings').hasAttribute('aria-busy') && el('rayField').width>0""", arg=name, timeout=60000)
    assert page.evaluate("!gl.getError() && !gl.isContextLost() && flight<.52 && motion.route.length>=2")
    return page.evaluate("""() => {
        const {variable:a,reference:b,comparison:c}=exportData.propagation
        return [a.stop,a.points.at(-1),a.times.at(-1),a.events.length,b.stop,c.time_delta_s]
    }""")


def change(page, name):
    start = perf_counter()
    page.select_option('#surveyLine', name)
    result = ready(page, name)
    print(name, round(1000*(perf_counter()-start)), 'ms including layout', result, flush=True)
    english(page, name)
    return result


def enter(page):
    page.click('[data-tab=audio]')
    page.select_option('#topic', 'propagation')
    return ready(page, 'atlantic')


def verify(page):
    a = enter(page)
    assert a[0] == 'range' and abs(a[2]-290.765004114) < 1e-7 and abs(a[5]+.067266) < 1e-6
    page.locator('#scrub').press('End')
    expect(page.locator('#rayWater')).to_contain_text('保守温度')
    expect(page.locator('#readout')).to_contain_text('1609.1 m')
    dot = page.locator('#rayDot')
    expect(dot).to_be_visible()
    end = dot.bounding_box()['x']
    page.locator('#scrub').press('Home')
    assert dot.bounding_box()['x'] < end - 120
    page.click('#play')
    page.wait_for_function('scene.pulse>.015')
    page.click('#play')
    page.keyboard.press('Escape')
    expect(page.locator('.transport')).to_be_hidden()
    page.click('#showFeature')
    expect(page.locator('.transport')).to_be_visible()
    page.select_option('#language', 'en')
    page.click('details.pathStats summary')
    english(page, 'expanded audit')
    with page.expect_download() as download:
        page.click('[data-act=export]')
    result = json.loads(Path(download.value.path()).read_bytes())
    assert 'profile' not in result and len(result['propagation']['stations']) == 3
    assert len(result['terrainModel']['models']) == 2
    assert len(result['propagation']['reference']['audit']) == 3
    assert abs(change(page, 'arctic')[2]-50.94358554745) < 1e-7
    assert abs(change(page, 'indian')[2]-122.12137644709) < 1e-7
    # Drag through several solutions before the worker returns the last one.
    page.evaluate("""() => {
        for(const [k,v] of [['source',500],['source',1000],['angle',3]]){
            const n=el('p-'+k);n.value=v;n.dispatchEvent(new Event('input'))
        }
    }""")
    gap = ready(page, 'indian')
    assert gap[0] == 'gap' and gap[5] is None and abs(gap[1][0]-1886.844) < .01
    expect(page.locator('#readings')).to_contain_text('Gap in profile')
    hit = change(page, 'slope')
    assert hit[3] == 1 and abs(hit[1][1]-12.79998) < .001
    page.locator('#p-range').press('End')
    assert ready(page, 'slope')[0] == 'coverage'
    page.locator('#p-angle').press('ArrowRight')
    ready(page, 'slope')
    assert page.evaluate('exportData.params.angle===5.1 && exportData.params.range===20000')
    saved = save(page)
    assert json.loads(saved['buffer'])['options']['surveyLine'] == 'slope'
    link = None
    if page.url.startswith('http'):
        page.evaluate("""Object.defineProperty(navigator,'clipboard',{value:{
          async writeText(value){window.sceneLink=value}
        }})""")
        page.click('#shareExperiment')
        page.wait_for_function('!!window.sceneLink')
        link = page.evaluate('window.sceneLink')
    page.keyboard.press('Escape')
    change(page, 'pair')
    change(page, 'custom')
    page.fill('#fileOrder', '1,1')
    page.press('#fileOrder', 'Enter')
    expect(page.locator('#readings')).to_contain_text('2')
    assert page.evaluate('!result && !exportData && !motion?.route')
    english(page, 'invalid order')
    page.fill('#fileOrder', '10，2')
    page.press('#fileOrder', 'Enter')
    ready(page, 'custom')
    assert page.evaluate("exportData.propagation.stations[0].wmo==='6902757'")
    menu(page)
    choose(page, saved)
    expect(page.locator('#files')).to_be_hidden(timeout=30000)
    ready(page, 'slope')
    if link:
        page.goto('about:blank')
        page.goto(link, wait_until='networkidle', timeout=60000)
        ready(page, 'slope')
    assert page.evaluate('exportData.params.angle===5.1 && exportData.params.range===20000')
    page.select_option('#topic', 'ray')
    assert page.evaluate('!motion?.route && scene.rays && !exportData.propagation')
    print('Playback, export, restoration, language and error handling passed')


def imported(page, url):
    originals = [dict(name=name, mimeType='application/x-netcdf', buffer=(data / name).read_bytes())
                 for name in ('D6902757_001.nc', 'D6902746_001.nc')]
    menu(page)
    page.set_input_files('#pick', originals)
    page.wait_for_function("!busy && topic==='profile' && currentData.names.length===2")
    enter(page)
    change(page, 'custom')
    saved = save(page)
    page.click('#shareExperiment')
    expect(page.locator('#sceneURL')).to_be_hidden()
    page.goto('about:blank')
    page.goto(url, wait_until='networkidle', timeout=60000)
    page.wait_for_function("document.body.dataset.settled==='1' && currentData?.builtin")
    menu(page)
    choose(page, saved, *reversed(originals))
    expect(page.locator('#files')).to_be_hidden(timeout=30000)
    ready(page, 'custom')
    assert page.evaluate("""exportData.propagation.stations[0].wmo==='6902757' &&
        exportData.propagation.origins.length===0 && !currentData.builtin""")
    print('Restored private profiles in the saved order')


def touch(page):
    enter(page)
    page.tap('[data-act=left]')
    page.select_option('#language', 'en')
    english(page, 'touch')
    page.tap('[data-act=fold-chart]')
    expect(page.locator('#rayField')).to_be_hidden()
    page.tap('#showFeature')
    expect(page.locator('#rayField')).to_be_visible()
    page.tap('#scrub')
    assert page.evaluate("""document.body.scrollWidth<=innerWidth &&
        el('feature').scrollWidth<=el('feature').clientWidth+1 && !gl.getError()""")
    print('Touch controls passed')


def main():
    parser = ArgumentParser(description=__doc__)
    parser.add_argument('url', nargs='?', default=(root / 'Tethys.html').as_uri())
    url, errors = parser.parse_args().url, []
    with sync_playwright() as p:
        browser = p.chromium.launch(channel=channel, headless=True, args=args)
        try:
            desktop = open_platform(browser, url, errors)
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
