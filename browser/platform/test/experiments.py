"""Reopen local experiments and published scenes on a site with the nearby index."""
from argparse import ArgumentParser
import base64
import gzip
import hashlib
import json
from pathlib import Path
from urllib.parse import urlsplit

from playwright.sync_api import expect, sync_playwright

from fixtures import args, channel, root
from globe import open_platform
from languages import english
from nearby import enter, globe, query


def fresh(browser, url, errors):
    page = open_platform(browser, url, errors)
    page.set_default_timeout(35000)
    page.wait_for_function("document.body.dataset.settled==='1' && !busy && !pendingCalc && !viewDirty")
    return page


def menu(page):
    page.click('header [data-act=import]')
    expect(page.locator('#files')).to_be_visible()


def save(page):
    menu(page)
    with page.expect_download() as download:
        page.click('#saveExperiment')
    file = download.value
    return dict(name=file.suggested_filename, mimeType='application/json', buffer=Path(file.path()).read_bytes())


def choose(page, *files):
    with page.expect_file_chooser() as picker:
        page.click('#openExperiment')
    assert picker.value.element.get_attribute('id') == 'experimentPick'
    picker.value.set_files(list(files))
    page.wait_for_function('!busy && !pendingCalc && !viewDirty')


def capture(page):
    # Compare all levels and ray paths in the same browser, independently
    # of the smaller numerical checks stored in the experiment.
    return page.evaluate("""() => ({
        topic, field, camera:[level,yaw,pitch], layers:[scene.bed,scene.isolines,showRays],
        playback:[scene.pulse,scene.speed,scene.playing], params:exportData.params,
        profile:exportData.profile, observation:exportData.observation, mld:station.mld_m,
        rows:station.rows, quality:currentData.quality, checks:currentData.check.checked,
        rays:exportData.acoustics?.rays, raw:exportData.acoustics?.raw, charts:exportData.charts
    })""")


def restored(page, expected):
    expect(page.locator('#files')).to_be_hidden()
    now = capture(page)
    assert now == expected, [k for k in expected if now.get(k) != expected[k]]
    expect(page.locator('#scrub')).to_have_value(str(round(1000 * expected['playback'][0])))
    expect(page.locator('#rate')).to_have_text(str(expected['playback'][1]) + '×')
    assert page.evaluate('!gl.isContextLost() && !gl.getError()')


def public_scene(page):
    globe(page)
    assert query(page) > 1
    enter(page, '5903565')
    page.select_option('#field', 's')
    page.uncheck('[data-check=isolines]')
    page.click('[data-tab=audio]')
    page.locator('#p-angle').press('ArrowRight')
    page.wait_for_function("topic==='ray' && !pendingCalc && analysis.angle===3.1")
    page.click('#rate')
    page.locator('#scrub').press('Home')
    page.locator('#scrub').press('PageUp')
    box = page.locator('canvas').first.bounding_box()
    x, y = box['x'] + box['width']/2, box['y'] + box['height']/2
    page.mouse.move(x, y)
    page.mouse.down()
    page.mouse.move(x+60, y+24, steps=8)
    page.mouse.up()
    page.mouse.wheel(0, -80)
    page.wait_for_function('level===targetLevel && level>1 && !viewDirty && !scene.playing')
    expected = capture(page)
    assert expected['profile']['cycle'] == 1 and expected['observation']['entry']['observed'] == '20110711042826'
    assert expected['checks'] == len(expected['rows']) == 906
    assert abs(expected['mld'] - 18.3502152399632) < 1e-8
    assert abs(expected['rows'][-1]['z'] - 1794.1556994305333) < 1e-8
    assert expected['field'] == 's' and not expected['layers'][1] and expected['rays']
    assert expected['playback'][0] > 0 and expected['playback'][1] == 2
    assert expected['camera'][1] > -.3 and expected['camera'][2] > .415
    saved = save(page)
    doc = json.loads(saved['buffer'])
    assert doc['version'] == 1 and not doc['files']
    assert doc['source']['kind'] == 'nearby' and doc['view']['topic'] == 'ray'
    # Capture the browser's write request without replacing the system clipboard.
    page.evaluate("""Object.defineProperty(navigator,'clipboard',{value:{
        async writeText(text){window.copiedScene=text}
    }})""")
    page.click('#shareExperiment')
    page.wait_for_function('!!window.copiedScene')
    link = page.evaluate('window.copiedScene')
    assert urlsplit(link).fragment.startswith('scene=') and link.split('#')[0] == page.url.split('#')[0]
    body = urlsplit(link).fragment.removeprefix('scene=')
    zipped = body.startswith('gz.')
    payload = base64.urlsafe_b64decode(body.removeprefix('gz.') + '===')
    assert json.loads(gzip.decompress(payload) if zipped else payload) == doc
    if page.evaluate('!!(window.CompressionStream && window.DecompressionStream)'):
        assert zipped and len(payload) < len(saved['buffer'])
    page.evaluate("() => { navigator.clipboard.writeText=async()=>{throw Error('denied')} }")
    page.click('#shareExperiment')
    expect(page.locator('#sceneURL')).to_be_visible()
    expect(page.locator('#sceneURL')).to_have_value(link)
    return expected, saved, link


def private_scene(page):
    page.select_option('#language', 'en')
    menu(page)
    page.select_option('#importType', 'cast')
    raw = (root.parents[1] / 'docs/argo-5900400.csv').read_bytes()
    original = dict(name='cast.csv', mimeType='text/csv', buffer=raw)
    page.set_input_files('#pick', original)
    page.wait_for_function("topic==='profile' && station.localCast && !busy && !viewDirty")
    # Home alone may have no effect if the new profile is still at zero.
    page.locator('#scrub').press('End')
    page.locator('#scrub').press('Home')
    expected = capture(page)
    assert expected['playback'][::2] == [0, False]
    saved = save(page)
    doc = json.loads(saved['buffer'])
    assert doc['files'] == [dict(name='cast.csv', size=len(raw), sha256=hashlib.sha256(raw).hexdigest())]
    assert raw.splitlines()[1] not in saved['buffer']
    page.click('#shareExperiment')
    expect(page.locator('#importMsg')).to_contain_text('cannot be shared')
    expect(page.locator('#sceneURL')).to_be_hidden()
    english(page, 'private link')
    return expected, saved, original


def retry(page, expected, saved, original):
    page.select_option('#language', 'en')
    menu(page)
    before = page.evaluate_handle('[station,currentData,exportData]')
    old = json.loads(saved['buffer'])
    old['version'] = 0
    choose(page, dict(saved, buffer=json.dumps(old).encode()))
    status = page.locator('#importMsg')
    expect(status).to_contain_text('version')
    english(page, 'unsupported version')
    choose(page, saved)
    expect(status).to_contain_text('cast.csv')
    expect(status).to_contain_text('original files')
    english(page, 'missing input')
    # Change the bytes but leave both the length and filename intact.
    wrong = original['buffer'].replace(b'5900400', b'5900401')
    assert wrong != original['buffer']
    choose(page, dict(original, buffer=wrong))
    expect(status).to_contain_text('do not match')
    english(page, 'wrong input')
    assert page.evaluate('s => station===s[0] && currentData===s[1] && exportData===s[2]', before)
    before.dispose()
    # A well-formed file with a different reference result must roll back
    # even when its inputs and document checksum match.
    prior = page.evaluate('[topic,station.id,currentData.check.checked,exportData.charts]')
    different = page.evaluate("""async text => {
        const {checksum,...doc}=JSON.parse(text)
        doc.checks.columns[0][1]+=1000
        const bytes=new TextEncoder().encode(JSON.stringify(doc))
        const hash=new Uint8Array(await crypto.subtle.digest('SHA-256',bytes))
        return JSON.stringify({...doc,checksum:Array.from(hash,x=>x.toString(16).padStart(2,'0')).join('')})
    }""", saved['buffer'].decode())
    choose(page, dict(saved, buffer=different.encode()), original)
    expect(status).to_contain_text('results differ')
    assert prior == page.evaluate('[topic,station.id,currentData.check.checked,exportData.charts]')
    choose(page, saved)
    choose(page, original)
    restored(page, expected)
    english(page, 'recovered input')


def run(browser, url):
    errors = []
    page = fresh(browser, url, errors)
    expected, saved, link = public_scene(page)
    page.close()
    page = fresh(browser, url, errors)
    menu(page)
    choose(page, saved)
    restored(page, expected)
    page.close()
    page = fresh(browser, link, errors)
    restored(page, expected)
    print('Nearby profile, 906 levels, layers, camera, ray playback and scene link passed.', flush=True)
    private = private_scene(page)
    page.close()
    page = fresh(browser, url, errors)
    retry(page, *private)
    page.close()
    assert not errors, errors
    print('Local CSV, private link refusal, version, missing and incorrect inputs passed.', flush=True)


if __name__ == '__main__':
    parser = ArgumentParser(description=__doc__)
    parser.add_argument('url')
    options = parser.parse_args()
    with sync_playwright() as pw:
        browser = pw.chromium.launch(channel=channel, headless=True, args=args)
        try:
            run(browser, options.url)
        finally:
            browser.close()
