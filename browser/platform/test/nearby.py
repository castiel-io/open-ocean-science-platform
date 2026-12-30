"""Real browser regression for a site built with the nearby Argo index."""
from argparse import ArgumentParser
import json
from pathlib import Path

from playwright.sync_api import sync_playwright, expect
from fixtures import args, channel, root
from globe import open_platform
from languages import english


def globe(page, touch=False):
    page.click('[data-act=globe]')
    page.wait_for_function('canSearchGlobe() && !viewDirty && extraPins.length > 0')
    x, y = page.evaluate("""() => {
        const r = canvas.getBoundingClientRect()
        for(const dx of [0,42,-42,82,-82]){
            const x = Math.floor(r.left+r.width/2)+dx, y = Math.floor(r.top+r.height/2)
            if(targets.every(t=>Math.hypot(t.x+r.left-x,t.y+r.top-y)>28)){
                return [x,y]
            }
        }
    }""")
    # The globe can rotate between choosing a screen pixel and releasing it.
    # Check the selected position on the actual release frame.
    point = page.evaluate_handle("""() => {
        const hit={}
        canvas.addEventListener('pointerup',e=>{
            const r=canvas.getBoundingClientRect()
            Object.assign(hit,globePoint(e.clientX-r.left,e.clientY-r.top))
        },{capture:true,once:true})
        return hit
    }""")
    (page.touchscreen.tap if touch else page.mouse.click)(x, y)
    hit = point.json_value()
    point.dispose()
    page.wait_for_selector('#nearForm', timeout=5000)
    assert abs(float(page.input_value('#nearLon'))-hit['lon'])<.00001
    assert abs(float(page.input_value('#nearLat'))-hit['lat'])<.00001


def query(page, lon=180, lat=0, radius=100):
    for key, value in [('Lon', lon), ('Lat', lat), ('Radius', radius)]:
        page.fill('#near' + key, str(value))
    page.click('#nearForm button')
    page.wait_for_function('nearbyJob?.result && nearbyJob.list')
    return page.evaluate('nearbyJob.result.matched')


def enter(page, wmo):
    page.locator('[data-near]').filter(has_text=wmo).first.click()
    page.wait_for_function("w=>station.id===w && level===1 && !viewDirty && !focusFlight", arg=wmo)
    assert page.evaluate("""topic==='profile' && exportData.profile.id===station.id &&
        exportData.rows.length===station.rows.length && plots[0].c.series[0].points.every(
        ([v,z],i)=>v===station.rows[i][field] && z===station.rows[i].z) && !gl.getError()""")


def exercise(page):
    assert not page.evaluate("performance.getEntriesByType('resource').some(e=>e.name.includes('/nearby/'))")
    globe(page)
    assert page.evaluate("""targets.every(t=>{
        const p=sitePins()[t.i],q=globePoint(t.x,t.y)
        return q && Math.abs(q.lat-p.lat)<.005 && (Math.abs(p.lat)===90 || Math.abs((q.lon-p.lon+540)%360-180)<.005)
    }) && !globePoint(0,0)""")
    page.keyboard.press('Escape')
    page.click('[data-tab=audio]')
    page.wait_for_function("level===1 && !viewDirty")
    angle = page.locator('#p-angle')
    original = page.evaluate("[analysis.angle,analysis.raw.duration,el('plot0').innerHTML,sample.rays[0].points.at(-1)[1],analysis.raw.bias]")
    angle.press('ArrowRight')
    page.wait_for_function("v=>analysis.angle!==v[0] && analysis.raw.duration!==v[1] && el('plot0').innerHTML!==v[2] && sample.rays[0].points.at(-1)[1]!==v[3] && analysis.raw.bias===v[4]", arg=original)
    assert page.evaluate('exportData.acoustics.angle===analysis.angle && station.id==="5900400"')
    globe(page)
    n = query(page)
    matches = page.evaluate('nearbyJob.result.rows')
    assert n > 1 and matches[0]['wmo'] == '5903565'
    assert any(r['lon'] < 0 for r in matches) and any(r['lon'] > 0 for r in matches)
    assert query(page, -180) == n and matches == page.evaluate('nearbyJob.result.rows')
    expect(page.locator('#nearReady button').first).to_contain_text('1.27 km')
    assert page.locator('#nearList a').first.get_attribute('href').startswith('https://data-argo.ifremer.fr/dac/')
    page.select_option('#language', 'en')
    english(page, 'search')
    enter(page, '5903565')
    english(page, 'downloaded profile')
    with page.expect_download() as saved:
        page.click('[data-act=export]')
    data = json.loads(Path(saved.value.path()).read_text(encoding='utf-8'))
    src = data['observation']
    assert src['query']['lon'] == -180 and src['entry']['observed'] == '20110711042826'
    assert src['entry']['sha256'] != src['entry']['public_sha256']
    assert src['entry']['file'] == 'aoml/5903565/profiles/D5903565_001.nc'
    assert data['profile']['cycle'] == 1 and len(data['rows']) == 906
    assert abs(data['rows'][-1]['z'] - 1794.1556994305333) < 1e-8
    assert page.evaluate("Math.abs(station.mld_m-18.3502152399632)<1e-8 && exportData.terrainModel.centerDepthM===5235.66845703125")
    page.click('[data-tab=data]')
    page.click('[data-act=levels]')
    expect(page.locator('#observationRows tbody tr')).to_have_count(906)
    page.keyboard.press('Escape')
    page.select_option('#topic', 'catalog')
    page.fill('#near', '180,0,100')
    page.click('[data-act=search]')
    page.wait_for_function("indexData?.[1]?.wmo==='5903565' && indexData[0].matched===1")
    page.click('[data-tab=argo]')
    page.select_option('#station', '1')
    assert page.evaluate("station.id==='5900400' && currentData.builtin")
    with page.expect_download() as restored:
        page.click('[data-act=export]')
    back = json.loads(Path(restored.value.path()).read_bytes())
    original = json.loads((root / 'data/profiles.json').read_bytes())[0]
    assert 'query' not in back['observation']
    entry = back['observation']['entry']
    assert entry['wmo'] == back['profile']['id'] == '5900400'
    assert (entry['file'], entry['sha256']) == (original['path'], original['sha256'])
    assert entry['levels'] == len(back['rows']) == 55
    assert page.evaluate("(async()=> (await ask('fileAt',{index:0})).name)()") == 'D5900400_001.nc'
    page.select_option('#language', 'zh-CN')
    for lon, lat, wmo in [(124.31, 35.539, '2901796'), (142.518, 11.304, '5900131')]:
        globe(page)
        assert query(page, lon, lat) > 1
        if wmo == '2901796':
            expect(page.locator('#nearReady button').first).to_contain_text('2901787')
            enter(page, wmo)
            assert page.evaluate("""station.rows.length===20 && station.rows.at(-1).z<39 && soundDepthScale>1 &&
                plots[0].c.series[0].points.at(-1)[2] && atDepth(station,37)===null &&
                atDepth(station,0)===null && atDepth(station,40)===null""")
        else:
            enter(page, wmo)
            assert page.evaluate("""Math.abs(exportData.terrainModel.centerDepthM-9316.35)<.01 &&
                station.rows.at(-1).z<971 && profileMode===1 && atDepth(station,1000)===null""")
    print('Globe, antimeridian, export, 906 levels, batch restore, gaps and trench passed.', n, flush=True)


def phone(page):
    globe(page, True)
    assert query(page, 142.6, 11.2, .1) == 0
    expect(page.locator('#nearReady button')).to_have_count(0)
    page.tap('[data-act=dismiss-sites]')
    expect(page.locator('#stationChoices')).to_be_hidden()
    page.locator('canvas').first.press('Enter')
    page.wait_for_selector('#nearForm')
    query(page)
    page.select_option('#language', 'en')
    english(page, 'mobile')
    assert page.evaluate("""el('stationChoices').clientWidth>=el('stationChoices').scrollWidth &&
        el('stationChoices').getBoundingClientRect().bottom<=el('viewport').getBoundingClientRect().bottom""")
    page.tap('[data-near="1"]')
    page.wait_for_function("station.id==='5904865' && level===1 && currentData.check.checked===1008")
    expect(page.locator('#stationChoices')).to_be_hidden()
    print('Phone touch, empty region, close, keyboard, English, second profile passed.', flush=True)


def pins(page):
    globe(page)
    page.keyboard.press('Escape')
    for wmo in ('5903565', '5902220'):
        page.wait_for_function("level===0 && !viewDirty")
        x, y = page.evaluate("""w=>{
            const t=targets.find(t=>sitePins()[t.i].id===w), r=canvas.getBoundingClientRect()
            return [r.left+t.x,r.top+t.y]
        }""", wmo)
        page.mouse.click(x,y)
        if wmo=='5903565':
            expect(page.locator('[data-pick]')).to_have_count(2)
            page.locator('[data-pick]').filter(has_text=wmo).click()
        page.wait_for_function('w=>station.id===w && level===1 && !viewDirty', arg=wmo)
        assert page.evaluate('exportData.observation.entry.wmo===station.id && !gl.getError()')
        page.select_option('#station','1')
        page.click('[data-act=globe]')
    print('Additional markers, coincident choices and direct opening passed.', flush=True)


def faults(page):
    page.route('**/nearby/*-*.bin', lambda route: route.abort())
    globe(page)
    query(page)
    assert page.evaluate('!nearbyJob.result.complete && nearbyJob.result.missing>0')
    expect(page.locator('.nearWarn')).to_be_visible()
    page.unroute('**/nearby/*-*.bin')
    assert query(page) > 0
    url = page.evaluate("new URL('nearby/'+nearbyJob.matches[0].profile.bundle+'.bin',location.href).href")
    for corrupt in (False, True):
        def fail(route):
            if corrupt:
                route.fulfill(body=b'damaged file')
            else:
                route.abort()
        page.route(url, fail)
        page.click('[data-near="0"]')
        expect(page.locator('#nearMsg')).to_contain_text('校验失败' if corrupt else '下载失败')
        assert page.evaluate("station.id==='5900400' && currentData.builtin")
        page.unroute(url)
    held = []
    page.route(url, lambda route: held.append(route))
    for cancel in (True, False):
        page.click('[data-near="0"]')
        expect(page.locator('#nearMsg')).to_contain_text('复核')
        page.wait_for_timeout(150)
        if cancel:
            page.keyboard.press('Escape')
            assert page.evaluate("!nearbyJob && currentData.builtin")
            page.locator('canvas').first.press('Enter')
            page.wait_for_selector('#nearForm')
            query(page)
        else:
            enter(page, '5904865')
    assert len(held) == 2
    for route in held:
        route.abort()
    assert page.evaluate("station.id==='5904865' && !nearbyJob")
    print('Missing tiles, retry, failed/corrupt file, cancel and rapid reselection passed.', flush=True)


if __name__ == '__main__':
    parser = ArgumentParser(description=__doc__)
    parser.add_argument('url')
    parser.add_argument('--faults', action='store_true')
    options = parser.parse_args()
    errors = []
    with sync_playwright() as p:
        browser = p.chromium.launch(channel=channel, headless=True, args=args)
        try:
            for check in [exercise, phone, pins] + ([faults] if options.faults else []):
                page = open_platform(browser, options.url, errors, phone=check is phone)
                page.set_default_timeout(35000)
                check(page)
                page.close()
            assert not errors, errors
        finally:
            browser.close()
