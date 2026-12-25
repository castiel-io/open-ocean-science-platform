"""Exercise globe, regional seabed and local ETOPO exports on a Pages build."""
from argparse import ArgumentParser
import hashlib
import json
from pathlib import Path
import struct

from playwright.sync_api import expect, sync_playwright

from fixtures import args, channel
from globe import open_platform
from languages import english
from nearby import enter, globe, query


# Search lon, lat, Argo float, cycle and the unscaled centre of the local grid (m).
CASES = [
    (-180, 0, '5903565', 1, 5235.66845703125),
    (124.332, 35.532, '2901796', 4, 80.0),
    (142.461, 11.354, '5905672', 129, 10375.990234375),
]


def download(page, wmo, cycle, depth):
    with page.expect_download() as saved:
        page.click('[data-act=export]')
    data = json.loads(Path(saved.value.path()).read_bytes())
    assert (data['profile']['id'], data['profile']['cycle']) == (wmo, cycle)
    assert data['terrainModel']['centerDepthM'] == depth
    return data


def check_section(page, wmo, cycle, depth):
    page.wait_for_function('level === 1 && dig === 1 && !focusFlight && !viewDirty')
    expect(page.locator('[data-act=cut]')).to_have_class('active')
    expect(page.locator('#loc')).to_contain_text(wmo)
    expect(page.locator('#scaleNote')).to_contain_text('ETOPO 2022')
    assert page.evaluate("""([id, cycle, z]) => station.id === id && station.cycle === cycle &&
        localMap(station) === reliefMap && reliefMap.z[reliefMap.z.length >> 1] === z &&
        bedUniform[0] === 1 && bedUniform[3] === z && exportData.terrainModel.centerDepthM === z &&
        profileMode === 1 && atDepth(station, z) === null && station.rows.at(-1).z < z &&
        !gl.isContextLost() && !gl.getError()""", [wmo, cycle, depth]), wmo


def zoom_seabed(page, depth):
    page.click('[data-act=globe]')
    page.wait_for_function('level === 0 && canSearchGlobe() && !viewDirty')
    expect(page.locator('[data-act=globe]')).to_have_class('active')
    page.click('[data-act=surface]')
    expect(page.locator('[data-act=surface]')).to_have_attribute('aria-pressed', 'true')
    page.click('[data-act=seabed]')
    expect(page.locator('[data-act=seabed]')).to_have_attribute('aria-pressed', 'true')
    page.locator('#viewport canvas').first.hover()
    # A physical wheel event advances the camera from level 0 to ~0.43.
    page.mouse.wheel(0, -768)
    page.wait_for_function("""level > .42 && level < .44 && level === targetLevel &&
        !viewDirty && scene.oceanBed && regionReady === true""")
    assert page.evaluate("""z => {
        const area = reliefMap.area
        const metres = new DataView(area.buffer, area.byteOffset, area.byteLength)
        const centre = metres.getInt16(2 * (48 * 97 + 48), true)
        const active = gl.getParameter(gl.ACTIVE_TEXTURE)
        gl.activeTexture(gl.TEXTURE9)
        const texture = gl.getParameter(gl.TEXTURE_BINDING_2D)
        gl.activeTexture(active)
        // The context tile stores signed whole metres, the local tile float32.
        // On compatible GPUs read back the actual centre texel, even after
        // changing stations. Restore the workbench's original framebuffer.
        if (texture && gl.getExtension('EXT_color_buffer_float')) {
            const old = gl.getParameter(gl.READ_FRAMEBUFFER_BINDING)
            const fbo = gl.createFramebuffer()
            try {
                gl.bindFramebuffer(gl.READ_FRAMEBUFFER, fbo)
                gl.framebufferTexture2D(gl.READ_FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_2D, texture, 0)
                if (gl.checkFramebufferStatus(gl.READ_FRAMEBUFFER) !== gl.FRAMEBUFFER_COMPLETE) return false
                const pixel = new Float32Array(4)
                gl.readPixels(48, 48, 1, 1, gl.RGBA, gl.FLOAT, pixel)
                if (pixel[0] !== centre) return false
            } finally {
                gl.bindFramebuffer(gl.READ_FRAMEBUFFER, old)
                gl.deleteFramebuffer(fbo)
            }
        }
        return !!texture && Math.abs(centre - z) <= .5 && radius > 100 && radius < 200 && !dig &&
            bedUniform[3] === z && !gl.isContextLost() && !gl.getError()
    }""", depth)
    page.click('[data-act=cut]')


def check_terrain(page, wmo, cycle, depth):
    page.click('[data-tab=view]')
    page.select_option('#topic', 'terrain')
    page.wait_for_function("topic === 'terrain' && exportData?.regional && !viewDirty")
    data = download(page, wmo, cycle, depth)
    grid = data['regional']
    w, h, values = grid['w'], grid['h'], grid['depthM']
    assert len(values) == w * h and values[len(values) // 2] == depth
    assert grid['centerDepthM'] == depth and grid['positive'] == 'down'
    assert grid['widthKm'] == 52 and grid['heightKm'] == 44.8 and grid['radiusKm'] == 6371
    assert hashlib.sha256(struct.pack(f'<{w*h}f', *values)).hexdigest() == grid['sha256']
    # Charts run west to east and south to north. The grid starts in the northwest.
    axes = {c['axis']: c for c in data['charts'] if c.get('bathymetry')}
    for axis, row in [('EW', values[(h//2)*w:(h//2+1)*w]), ('NS', values[w//2::w][::-1])]:
        chart = axes[axis]
        points, coords = chart['series'][0]['points'], chart['coordinates']
        assert [point[1] for point in points] == row and len(coords) == len(row)
        assert points[len(row)//2][:2] == [0, depth]
        for key in ('lon', 'lat'):
            assert abs(coords[len(row)//2][key] - grid['center'][key]) < 1e-9
            assert abs(grid['center'][key] - data['profile'][key]) < 1e-5
    if wmo == '5903565':
        line = axes['EW']['coordinates']
        assert line[0]['lon'] > 179 and line[-1]['lon'] < -179
        assert all(0 < (b['lon'] - a['lon']) % 360 < .01 for a, b in zip(line, line[1:]))
    page.fill('#terrainBearing', '37')
    page.click('[data-act=mesh]')
    page.wait_for_function('exportData?.mesh?.localSection?.bearing===37')
    mesh = download(page, wmo, cycle, depth)['mesh']
    section = mesh['localSection']
    mid = len(section['points']) // 2
    assert section['points'][mid] == [0, -depth] and section['sha256'] == grid['sha256']
    assert section['coordinates'][0]['lat'] < section['coordinates'][-1]['lat']
    assert page.evaluate("plots.some(q=>q.series.some(s=>s.localBed)) && !gl.getError()")


def exercise(page):
    for lon, lat, wmo, cycle, depth in CASES:
        globe(page)
        assert query(page, lon, lat, 15) > 0
        expect(page.locator('#nearReady')).to_contain_text(f'{wmo} / {cycle}')
        page.select_option('#language', 'en')
        english(page, 'search ' + wmo)
        enter(page, wmo)
        check_section(page, wmo, cycle, depth)
        english(page, 'profile ' + wmo)
        profile = download(page, wmo, cycle, depth)
        assert profile['observation']['entry']['wmo'] == wmo
        assert profile['rows'][-1]['z'] < depth
        zoom_seabed(page, depth)
        check_section(page, wmo, cycle, depth)
        check_terrain(page, wmo, cycle, depth)
        english(page, 'terrain ' + wmo)
        page.click('[data-tab=audio]')
        page.select_option('#topic', 'multipath')
        page.wait_for_function("topic==='multipath' && !pendingCalc")
        assert page.evaluate("z=>analysis.water===z && exportData.terrainModel.water===z", depth)
        page.click('[data-tab=argo]')
        page.select_option('#topic', 'profile')
        page.select_option('#language', 'zh-CN')
        expect(page.locator('[data-act=cut]')).to_have_text('剖面')
        check_section(page, wmo, cycle, depth)
        print(f'{wmo}/{cycle}: {depth} m, {len(profile["rows"])} levels, exports, slice and flat boundary passed', flush=True)


if __name__ == '__main__':
    parser = ArgumentParser(description=__doc__)
    parser.add_argument('url')
    options = parser.parse_args()
    errors = []
    with sync_playwright() as p:
        browser = p.chromium.launch(channel=channel, headless=True, args=args)
        try:
            page = open_platform(browser, options.url, errors)
            page.set_default_timeout(45000)
            exercise(page)
            page.close()
            assert not errors, errors
        finally:
            browser.close()
