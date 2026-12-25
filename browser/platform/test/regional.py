"""Exercise the January panel with actual playback, experiment files and scene links."""
from argparse import ArgumentParser
import json
from pathlib import Path
from time import perf_counter
from playwright.sync_api import expect, sync_playwright

from fixtures import args, channel, root
from globe import open_platform
from experiments import save, choose, menu
from languages import english


def ready(page):
    page.wait_for_function("""!!result?.regional && !!exportData?.regional && level===targetLevel &&
        !!el('rgCursor') && !viewDirty && !!motion?.regional""", timeout=45000)
    assert page.evaluate("""motion.regional.points.length===157 && motion.regional.paths.length===6 &&
        !gl.getError() && !gl.isContextLost() && !canSearchGlobe() && !canSpin()""")


def enter(page):
    page.wait_for_function("document.body.dataset.settled==='1'")
    page.click('[data-tab=clim]')
    start = perf_counter()
    page.select_option('#topic', 'regional')
    page.wait_for_function('!!result?.regional && !!el("rgCursor")')
    print('Initial result with chart', round((perf_counter()-start)*1000), 'ms', flush=True)
    ready(page)
    assert page.evaluate("""Math.abs(result.regional.delta-.783727649288293)<1e-10 &&
        exportData.regional.check.rows===909 && !exportData.profile && !exportData.terrainModel &&
        motion.regional.years.every(y=>y.covered===4)""")


def compare(page):
    enter(page)
    page.locator('#scrub').press('End')
    expect(page.locator('#playValue')).to_have_text('2024-01')
    expect(page.locator('#rgSummary')).to_contain_text('7 / 7')
    assert page.evaluate("!scene.playing && result.regional.years.at(-1).year===2024")
    page.locator('#scrub').press('Home')
    expect(page.locator('#readout')).to_contain_text('2005')
    page.click('#play')
    page.wait_for_function('scene.pulse>.06')
    page.click('#rgPlot')
    assert page.evaluate("!scene.playing && scene.pulse>.38 && scene.pulse<.55")
    page.keyboard.press('Escape')
    expect(page.locator('.transport')).to_be_hidden()
    page.click('#showFeature')
    expect(page.locator('.transport')).to_be_visible()
    page.click('.rgStats details:not(#rgErrors) summary')
    expect(page.locator('#rgSites')).to_contain_text('WOA23')
    page.click('#rgErrors summary')
    page.select_option('#language', 'en')
    english(page, 'January panel')
    expect(page.locator('#rgSites')).to_contain_text('In-situ temperature')
    expect(page.locator('#rgErrors')).to_contain_text('Conservative temperature')
    # A single pressure change must update the chart, globe, summary and export.
    page.select_option('#rg-pressure', '500')
    assert page.evaluate('Math.abs(result.regional.delta-.14526466793773)<1e-10')
    page.select_option('#rg-field', 't90')
    assert page.evaluate("Math.abs(result.regional.delta+.020)<.0005 && el('rgErrors').open")
    expect(page.locator('#feature')).to_contain_text('In-situ temperature')
    assert page.evaluate("el('rg-end').querySelector('[value=\"2015\"]').disabled")
    for key, val in [('start', '2008'), ('end', '2012'), ('from', '2018'), ('to', '2023')]:
        page.select_option('#rg-'+key, val)
    page.select_option('#rg-field', 'c')
    ready(page)
    page.locator('#scrub').press('End')
    with page.expect_download() as download:
        page.click('[data-act=export]')
    doc = json.loads(Path(download.value.path()).read_bytes())
    result = doc['regional']
    assert result['unit'] == 'm/s' and len(result['years']) == 20 and len(result['casts']) == 157
    assert result['early']['used'] == 5 and result['late']['used'] == 6
    assert result['pressure_dbar'] == 500 and result['field'] == 'c'
    assert len(result['audit']['results']) == 4 and result['month'] == 1
    for ref in result['audit']['results'].values():
        series = ref['annual']['500']['c']
        delta = sum(series[13:19])/6 - sum(series[3:8])/5
        assert abs(delta-result['delta']) < 1e-10
    saved = save(page)
    assert json.loads(saved['buffer'])['options'] == doc['params']
    link = None
    if page.url.startswith('http'):
        page.evaluate("""Object.defineProperty(navigator,'clipboard',{value:{
          async writeText(value){window.sceneLink=value}
        }})""")
        page.click('#shareExperiment')
        page.wait_for_function('!!window.sceneLink')
        link = page.evaluate('window.sceneLink')
    page.keyboard.press('Escape')
    page.select_option('#topic', 'heat')
    assert page.evaluate("!motion?.regional && !exportData.regional && !el('rgPlot')")
    menu(page)
    choose(page, saved)
    expect(page.locator('#files')).to_be_hidden(timeout=30000)
    ready(page)
    assert page.evaluate('exportData.params') == doc['params']
    if link:
        page.goto('about:blank')
        page.goto(link, wait_until='networkidle', timeout=60000)
        ready(page)
        assert page.evaluate('exportData.params') == doc['params']
    expect(page.locator('#playValue')).to_have_text('2024-01')
    assert abs(page.evaluate('result.regional.delta')-result['delta']) < 1e-10
    english(page, 'restored')
    timings = page.evaluate("""() => {
      const times=[]
      for(const p of el('rg-pressure').options)for(const f of el('rg-field').options){
        const start=performance.now()
        el('rg-pressure').value=p.value;el('rg-pressure').dispatchEvent(new Event('change'))
        el('rg-field').value=f.value;el('rg-field').dispatchEvent(new Event('change'))
        if(!Number.isFinite(result?.regional?.delta)||exportData.params.field!==f.value ||
           motion.regional.years!==result.regional.years)throw Error('stale view')
        times.push(performance.now()-start)
      }
      times.sort((a,b)=>a-b)
      return [times.length,times[21],times[39],times[41]]
    }""")
    assert timings[0] == 42
    print('Synchronous pressure + field changes [count, median, p95, max ms]', timings, flush=True)
    english(page, 'all fields')
    page.click('[data-act=cut]')
    page.wait_for_function("level===1 && !viewDirty")
    expect(page.locator('#caption')).to_contain_text('6902746')
    page.click('[data-act=globe]')
    page.wait_for_function("level===0 && !viewDirty")
    ready(page)
    print('Playback, export, saved experiment, globe and section passed. Public link', bool(link))


def touch(page):
    enter(page)
    page.tap('[data-act=left]')
    page.select_option('#language', 'en')
    english(page, 'phone')
    page.tap('#rgPlot')
    assert page.evaluate("!scene.playing && scene.pulse>.35 && scene.pulse<.55")
    page.tap('[data-act=fold-chart]')
    expect(page.locator('#rgPlot')).to_be_hidden()
    page.tap('#showFeature')
    expect(page.locator('#rgPlot')).to_be_visible()
    page.tap('[data-act=right]')
    page.tap('#rgErrors summary')
    assert page.evaluate("""document.body.scrollWidth<=innerWidth && !gl.getError() &&
        ['feature','readings'].every(k=>el(k).scrollWidth<=el(k).clientWidth+1)""")
    print('Touch, small viewport and reduced motion passed')


def main():
    parser = ArgumentParser(description=__doc__)
    parser.add_argument('url', nargs='?', default=(root / 'Tethys.html').as_uri())
    url, errors = parser.parse_args().url, []
    with sync_playwright() as p:
        browser = p.chromium.launch(channel=channel, headless=True, args=args)
        try:
            page = open_platform(browser, url, errors)
            compare(page)
            page.close()
            touch(open_platform(browser, url, errors, phone=True))
            assert not errors, errors
        finally:
            browser.close()


if __name__ == '__main__':
    main()
