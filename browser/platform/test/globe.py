"""Exercise the built platform through real pointer, keyboard and touch input."""
from argparse import ArgumentParser

from playwright.sync_api import expect, sync_playwright

from fixtures import args, channel, root


def open_platform(browser, url, errors, phone=False):
    page = browser.new_page(locale='zh-CN',
        viewport=dict(width=390, height=844) if phone else dict(width=1440, height=900),
        has_touch=phone, is_mobile=phone, reduced_motion='reduce' if phone else 'no-preference')
    page.set_default_timeout(15000)
    page.on('pageerror', lambda e: errors.append(str(e)))
    response = page.goto(url, wait_until='networkidle', timeout=60000)
    assert response is None or response.ok, response.status
    page.wait_for_function('document.body.dataset.ready && currentData?.check?.checked > 0', timeout=60000)
    gpu = page.evaluate("gl.getParameter(gl.getExtension('WEBGL_debug_renderer_info').UNMASKED_RENDERER_WEBGL)")
    print('Phone' if phone else 'Desktop', gpu, flush=True)
    assert gpu and 'swiftshader' not in gpu.lower() and 'llvmpipe' not in gpu.lower()
    return page


def marker(page, index):
    # Observe the projected position. The browser must still hit the canvas,
    # show a matching hover label and route the subsequent pointer events.
    page.wait_for_function('i => level === 0 && !viewDirty && targets.some(p => p.i === i)', arg=index)
    x, y, wmo = page.evaluate("""i => {
        const p = targets.find(p => p.i === i), r = canvas.getBoundingClientRect()
        return [r.left + p.x, r.top + p.y, stations[i].id]
    }""", index)
    page.mouse.move(x, y)
    expect(page.locator('#stationHint')).to_be_visible()
    expect(page.locator('#stationHint')).to_contain_text(wmo)
    return x, y


def verify_cut(page, index, wmo, rows):
    page.wait_for_function('level === 1 && dig === 1 && !focusFlight && !viewDirty')
    expect(page.locator('[data-act=cut]')).to_have_class('active')
    expect(page.locator('#station')).to_have_value(str(index))
    expect(page.locator('#loc')).to_contain_text(wmo)
    expect(page.locator('#plot0 svg path').first).to_be_visible()
    assert page.evaluate("""([i, id, count]) => {
        const p = exportData.profile, points = plots[0].c.series[0].points
        return station === stations[i] && station.id === id && station.rows.length === count &&
            p.id === id && p.index === station.profile && p.cycle === station.cycle &&
            p.lat === station.lat && p.lon === station.lon && points.length === count &&
            points.every(([c,z], j) => c === station.rows[j].c && z === station.rows[j].z) &&
            reliefMap && bedUniform[0] === 1 && bedUniform[3] === reliefMap.z[reliefMap.z.length >> 1] &&
            exportData.terrainModel.centerDepthM === bedUniform[3] && !gl.isContextLost() && !gl.getError()
    }""", [index, wmo, rows]), (index, wmo, rows)


def playback(page):
    page.wait_for_function("document.body.dataset.settled === '1'")
    scrub, play = page.locator('#scrub'), page.locator('#play')
    expect(page.locator('#oceanView')).to_be_hidden()
    expect(page.locator('#playLabel')).to_have_text('声线传播')
    expect(scrub).to_be_visible()
    scrub.press('Home')
    scrub.press('ArrowRight')
    expect(scrub).to_have_value('1')
    assert page.evaluate('!scene.playing && scene.pulse === .001')
    start = page.evaluate('seaTime')
    page.wait_for_function('t => seaTime > t + .15', arg=start, timeout=2500)
    assert page.evaluate('scene.pulse === .001')
    scrub.press('End')
    later = page.evaluate('seaTime')
    scrub.press('Home')
    assert page.evaluate('t => seaTime >= t && scene.pulse === 0', later)
    paths = page.locator('[data-check=rays]')
    paths.uncheck()
    expect(page.locator('.transport')).to_be_hidden()
    expect(play).to_be_hidden()
    start = page.evaluate('seaTime')
    page.wait_for_function('t => seaTime > t + .15', arg=start, timeout=2500)
    paths.check()
    expect(page.locator('.transport #play')).to_be_visible()
    expect(scrub).to_be_visible()
    page.click('[data-act=replay]')
    page.wait_for_function('scene.playing && scene.pulse > 0')
    assert page.evaluate('t => seaTime > t', start)
    close, show = page.locator('#foldPlayback'), page.locator('#showPlayback')
    close.click()
    expect(play).to_be_hidden()
    expect(show).to_be_focused()
    hold, start = page.evaluate('[scene.pulse, seaTime]')
    page.wait_for_function('t => seaTime > t + .15', arg=start, timeout=2500)
    assert page.evaluate('x => scene.playing && scene.pulse === x && !replaying()', hold)
    page.select_option('#language', 'en')
    expect(show).to_have_text('Show playback controls')
    show.click()
    expect(close).to_have_accessible_name('Hide playback controls')
    page.wait_for_function('x => replaying() && scene.pulse !== x', arg=hold)
    page.select_option('#language', 'zh-CN')
    page.emulate_media(reduced_motion='reduce')
    page.wait_for_function('reduceMotion && !renderPending && !scene.playing')
    stopped = page.evaluate('seaTime')
    page.wait_for_timeout(150)
    assert page.evaluate('seaTime') == stopped
    page.emulate_media(reduced_motion='no-preference')
    page.wait_for_function('t => !reduceMotion && seaTime > t', arg=stopped)
    print('Continuous waves and independent scientific playback passed', flush=True)


def ocean_view(page):
    page.wait_for_function('level === 0 && !viewDirty')
    # Freeze the longitude while comparing projections across both base maps.
    page.emulate_media(reduced_motion='reduce')
    page.wait_for_function('reduceMotion && !viewDirty && !canSpin()')
    surface, bed = [page.locator('[data-act=' + k + ']') for k in ('surface', 'seabed')]
    expect(surface).to_have_attribute('aria-pressed', 'true')
    local_bed = page.get_by_role('checkbox', name='局部海床')
    local_bed.uncheck()
    expect(surface).to_have_attribute('aria-pressed', 'true')
    expect(page.locator('.transport')).to_be_hidden()
    expect(page.locator('#play')).to_be_hidden()
    assert page.evaluate("el('viewport').clientHeight === el('center').clientHeight")
    view = '() => [station.id, globeLat, globeYaw, targets.map(p => [p.i, p.x, p.y])]'
    original = page.evaluate(view)
    for button, relief in [(bed, True), (surface, False)]:
        button.click()
        page.wait_for_function('bed => !viewDirty && gl.getUniform(fullP.p,fullP.oceanBed) === bed', arg=relief)
        expect(button).to_have_attribute('aria-pressed', 'true')
        assert page.evaluate(view) == original
        expect(local_bed).not_to_be_checked()
    local_bed.check()
    expect(surface).to_have_attribute('aria-pressed', 'true')
    page.emulate_media(reduced_motion='no-preference')
    page.wait_for_function('canSpin() && !viewDirty')
    print('Surface and seafloor retain camera and markers', flush=True)


def rotation(page):
    mouse = page.mouse
    rect = page.locator('canvas').first.bounding_box()
    x, y = rect['x'] + rect['width'] / 2, rect['y'] + rect['height'] / 2
    mouse.move(rect['x'] + 12, y)
    page.wait_for_function("!pinsVisible && label.style.opacity === '0' && targets.length")
    page.locator('canvas').first.press('Enter')
    expect(page.locator('#nearForm')).to_be_visible()
    page.keyboard.press('Escape')
    page.wait_for_function('pinsVisible && document.activeElement === canvas')
    lat = page.evaluate('globeLat')
    mouse.move(x, y)
    page.wait_for_function("pinsVisible && label.style.opacity === '1'")
    before = page.evaluate('globeYaw')
    mouse.down()
    page.wait_for_function('a => globeYaw > a + .002 && canSpin()', arg=before, timeout=1500)
    assert page.evaluate('globeLat') == lat
    mouse.move(x + 24, y)
    page.wait_for_function('!canSpin() && !viewDirty')
    held = page.evaluate('globeYaw')
    page.wait_for_timeout(150)
    assert page.evaluate('globeYaw') == held
    mouse.up()
    page.wait_for_function('a => canSpin() && globeYaw > a', arg=held, timeout=600)
    mouse.move(1, 1)
    page.wait_for_function("!pinsVisible && label.style.opacity === '0'")
    page.click('[data-act=reset]')
    print('Eastward rotation, pointer reveal, drag pause and release passed', flush=True)


def globe(page):
    click, select, mouse = page.click, page.select_option, page.mouse
    select('#station', '1')
    click('[data-act=globe]')
    ocean_view(page)
    rotation(page)
    x, y = marker(page, 9)
    mouse.down()
    mouse.move(x + 47, y + 26, steps=10)
    mouse.up()
    # Both negative checks must outlast the 200 ms single-click delay.
    page.wait_for_timeout(320)
    assert page.evaluate('level === 0 && !focusFlight && Math.abs(globeYaw) > .01 && station === stations[1]')
    expect(page.locator('#stationChoices')).to_be_hidden()
    mouse.dblclick(*marker(page, 9))
    page.wait_for_timeout(320)
    verify_cut(page, 1, '6902746', 109)
    assert page.evaluate('globeYaw === 0 && globeLat === defaultLat')

    before = page.locator('#plot0 svg path').first.get_attribute('d')
    click('[data-act=globe]')
    point = marker(page, 9)
    # Keep observations in an isolated handle, without setting camera state.
    frames = page.evaluate_handle("""() => {
        const trace = [], start = performance.now()
        function sample() {
            trace.push([level, Math.hypot(globeYaw, globeLat - siteLat), dig, !!focusFlight])
            if (level < 1 && performance.now() - start < 15000) requestAnimationFrame(sample)
        }
        sample()
        return trace
    }""")
    mouse.click(*point)
    # The web index adds a second Arctic float within the hit radius.
    if page.locator('#stationChoices').is_visible():
        expect(page.locator('#stationChoices')).to_contain_text('6900335')
        page.click('[data-pick="9"]')
    verify_cut(page, 9, '6904086', 228)
    trace = frames.json_value()
    frames.dispose()
    turn = [angle for level, angle, dig, focusing in trace if focusing and level == 0]
    assert turn and turn[0] - turn[-1] > .1, 'No camera turn towards the selected station'
    assert any(0 < level < .57 and angle < .001 for level, angle, _, _ in trace), 'No centred approach'
    assert any(0 < dig < 1 for _, _, dig, _ in trace), 'No animated cutaway'
    assert page.locator('#plot0 svg path').first.get_attribute('d') != before
    print('Drag, double click and Arctic approach passed:', len(trace), 'frames', flush=True)

    select('#station', '4')
    click('[data-act=globe]')
    point = marker(page, 4)
    for close in (True, False):
        mouse.click(*point)
        expect(page.locator('#stationChoices [data-pick="4"]')).to_contain_text('495')
        choice = page.locator('#stationChoices [data-pick="5"]')
        expect(choice).to_contain_text('66')
        expect(page.locator('#station')).to_have_value('4')
        if close:
            page.keyboard.press('Escape')
        else:
            choice.click()
        expect(page.locator('#stationChoices')).to_be_hidden()
    verify_cut(page, 5, '5904468', 66)
    assert page.evaluate('exportData.profile.index === 1')
    print('Co-located profiles passed', flush=True)

    for i, wmo, rows, depth in [(11, '2901787', 24, 80), (12, '1902713', 38, 62.982),
                                (15, '5900131', 55, 9316.352)]:
        select('#station', str(i))
        click('[data-act=globe]')
        marker(page, i)
        expect(page.locator('[data-act=globe]')).to_have_class('active')
        assert page.evaluate('dig === 0 && Math.abs(offset[0] - matrix[3]*radius) < 1e-5 && '
                             'Math.abs(offset[1] - matrix[4]*radius) < 1e-5')
        click('[data-act=cut]')
        verify_cut(page, i, wmo, rows)
        expect(page.locator('#scaleNote')).to_be_visible()
        if i == 11:
            assert page.evaluate('station.rows[0].z < analysis.source && analysis.source < station.rows.at(-1).z && '
                                 'Math.max(...analysis.rays.map(r => r.distance)) > 1000')
            page.locator('#p-source').press('End')
            page.wait_for_function('analysis.source === station.rows.at(-1).z')
            page.click('[data-act=defaults]')
            page.wait_for_function('analysis.source === ac.source && analysis.source < station.rows.at(-1).z')
        metres, scale = page.evaluate('[bedUniform[3], soundDepthScale]')
        assert abs(metres - depth) < .01 and (scale > 1 if i != 15 else 0 < scale < 1)
        print('Station', i, 'depth (m)', round(metres, 3), 'scale', round(scale, 3), flush=True)


def panels(page):
    page.click('[data-tab=ocean]')
    feature = page.locator('#feature')
    show = page.locator('#showFeature')
    bar = page.locator('.transport')
    def clear_globe():
        page.wait_for_function('level === 0 && !viewDirty')
        for node in (feature, show, bar, page.locator('#showPlayback')):
            expect(node).to_be_hidden()
        page.wait_for_function("el('viewport').clientHeight === el('center').clientHeight")
        assert page.evaluate("!replaying() && controlsOn === 'idle'")

    expect(feature.locator('svg').first).to_be_visible()
    expect(bar).to_be_visible()
    expect(page.locator('#foldPlayback')).to_be_hidden()
    title = feature.locator('h2').inner_text()
    height = page.locator('#viewport').bounding_box()['height']
    page.locator('canvas').first.hover()
    page.mouse.wheel(0, 2100)
    clear_globe()
    assert page.evaluate('!chartFolded')
    page.click('[data-act=cut]')
    page.wait_for_function('level === 1 && !viewDirty')
    expect(feature.locator('h2')).to_have_text(title)
    expect(bar).to_be_visible()
    page.locator('#scrub').press('End')
    page.locator('#scrub').press('Home')
    for escape in (False, True):
        if escape:
            page.keyboard.press('Escape')
        else:
            feature.locator('[data-act=fold-chart]').click()
        expect(feature).to_be_hidden()
        expect(bar).to_be_hidden()
        expect(show).to_be_visible()
        assert page.locator('#viewport').bounding_box()['height'] > height
        if not escape:
            page.click('[data-act=globe]')
            clear_globe()
            page.click('[data-act=cut]')
            page.wait_for_function('level === 1 && !viewDirty')
            expect(show).to_be_visible()
            expect(bar).to_be_hidden()
        show.click()
        expect(bar).to_be_visible()
        assert page.evaluate('!scene.playing && scene.pulse === 0')
        expect(show).to_be_hidden()
        expect(feature.locator('h2')).to_have_text(title)
        expect(feature.locator('svg').first).to_be_visible()

    page.click('[data-act=globe]')
    clear_globe()
    page.click('[data-tab=clim]')
    page.wait_for_function('level === 1 && !viewDirty')
    expect(feature).to_be_visible()
    expect(bar).to_be_visible()
    page.click('[data-tab=data]')
    page.select_option('#topic', 'quality')
    expect(page.locator('#playLabel')).to_have_text('逐层观测')
    page.keyboard.press('Escape')
    expect(bar).to_be_hidden()
    page.click('#showPlayback')
    expect(bar).to_be_visible()
    original = page.locator('#readings table')
    expect(original).to_have_count(1)
    summary = original.text_content()
    assert summary
    levels = page.locator('#controls [data-act=levels]')
    for escape in (False, True):
        levels.click()
        expect(page.locator('#observationRows tbody tr')).to_have_count(55)
        if escape:
            page.keyboard.press('Escape')
        else:
            page.click('#observationRows [data-act=levels]')
        expect(page.locator('#observationRows')).to_have_count(0)
        expect(levels).to_have_attribute('aria-expanded', 'false')
        expect(original).to_have_count(1)
        assert original.text_content() == summary
    print('Chart and observation table controls passed', flush=True)


def phone_panels(page):
    page.tap('[data-act=globe]')
    page.tap('[data-act=seabed]')
    expect(page.locator('[data-act=seabed]')).to_have_attribute('aria-pressed', 'true')
    page.tap('[data-act=cut]')
    expect(page.locator('#oceanView')).to_be_hidden()
    expect(page.locator('#playLabel')).to_be_visible()
    page.tap('#foldPlayback')
    expect(page.locator('.transport')).to_be_hidden()
    expect(page.locator('#showPlayback')).to_be_visible()
    page.tap('[data-act=globe]')
    expect(page.locator('[data-act=seabed]')).to_have_attribute('aria-pressed', 'true')
    expect(page.locator('#showPlayback')).to_be_hidden()
    page.tap('[data-act=surface]')
    page.tap('[data-act=cut]')
    page.tap('#showPlayback')
    expect(page.locator('.transport')).to_be_visible()
    assert page.evaluate("el('scrub').clientWidth > 40 && el('playback').scrollWidth <= el('center').clientWidth")
    for side, panel in [('left', '#controls'), ('right', '#readings')]:
        toggle = page.locator('[data-act=' + side + ']')
        for escape in (False, True):
            toggle.tap()
            expect(toggle).to_have_attribute('aria-expanded', 'true')
            expect(page.locator(panel)).to_be_visible()
            if escape:
                page.keyboard.press('Escape')
            else:
                rect = page.locator('#viewport').bounding_box()
                x = rect['width'] - 26 if side == 'left' else 26
                page.touchscreen.tap(rect['x'] + x, rect['y'] + rect['height'] / 2)
            expect(toggle).to_have_attribute('aria-expanded', 'false')
            expect(page.locator(panel)).to_be_hidden()
    assert page.evaluate('station === stations[0] && level === 1 && !gl.getError()')
    print('Phone sidebar outside taps and Escape passed', flush=True)


def main():
    parser = ArgumentParser(description=__doc__)
    parser.add_argument('url', nargs='?', default=(root / 'Tethys.html').as_uri())
    errors = []
    url = parser.parse_args().url
    with sync_playwright() as p:
        browser = p.chromium.launch(channel=channel, headless=True, args=args)
        try:
            desktop = open_platform(browser, url, errors)
            playback(desktop)
            globe(desktop)
            panels(desktop)
            desktop.close()
            phone_panels(open_platform(browser, url, errors, phone=True))
            assert not errors, errors
        finally:
            browser.close()


if __name__ == '__main__':
    main()
