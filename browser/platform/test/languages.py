"""Check the localized workbench at a file URL or the public site."""
from argparse import ArgumentParser
import json

from playwright.sync_api import expect, sync_playwright

from fixtures import args, channel, root

# Do not scan the worker program, the embedded terrain or the endonyms
# in the language selector. SVG labels, options and ARIA names count.
scan = r"""() => {
 const left=new Set()
 function scan(s){if(s && /[\u3400-\u9fff]/.test(s))left.add(s.trim())}
 const nodes=document.createTreeWalker(document.body,NodeFilter.SHOW_TEXT)
 while(nodes.nextNode())if(!nodes.currentNode.parentElement.closest('script,style,[translate=no]'))scan(nodes.currentNode.data)
 document.querySelectorAll('[title],[aria-label],[placeholder]').forEach(n=>{
  for(const attr of ['title','aria-label','placeholder'])scan(n.getAttribute(attr))
 })
 return [...left]
}"""


def ready(page, url):
    page.goto(url, wait_until='networkidle', timeout=60000)
    page.wait_for_function("document.body.dataset.ready && currentData?.check?.checked === 3067", timeout=60000)
    renderer = page.evaluate("gl.getParameter(gl.getExtension('WEBGL_debug_renderer_info').UNMASKED_RENDERER_WEBGL)")
    print(renderer, flush=True)
    assert renderer and 'swiftshader' not in renderer.lower() and 'llvmpipe' not in renderer.lower()


def english(page, context):
    expect(page.locator('html')).to_have_attribute('lang', 'en')
    untranslated = page.evaluate(scan)
    assert not untranslated, (context, untranslated[:6])


def run(page, url):
    ready(page, url)
    english(page, 'initial')
    selector = page.locator('#language')
    expect(selector).to_have_value('auto')
    expect(page.locator('[data-act=globe]')).to_have_text('Globe')
    expect(page).to_have_title('Tethys · Open Ocean Science Platform')
    # Check every dictionary entry independently of the sampled views.
    catalog = {}
    for path in sorted((root / 'src').glob('*.en.json')):
        items = json.loads(path.read_text(encoding='utf8'))
        assert not catalog.keys() & items.keys(), path
        catalog.update(items)
    misses = page.evaluate("""entries => entries.filter(([zh,en]) => Locale.translate(zh)!==en)""", list(catalog.items()))
    assert not misses, misses[:6]
    page.click('[data-tab=audio]')
    page.locator('#p-angle').press('ArrowRight')
    page.wait_for_function("analysis.angle === 3.1 && !pendingCalc")
    page.locator('#scrub').press('End')
    page.locator('#readings details summary').first.click()
    state = page.evaluate_handle("""() => ({data:exportData,observations:currentData,view:[station.id,
        level,yaw,pitch,scene.pulse,scene.playing,scene.angle],node:el('p-angle')})""")
    for choice, lang, label in [('zh-CN', 'zh-CN', '声线传播'), ('en', 'en', 'Ray propagation')]:
        selector.select_option(choice)
        expect(page.locator('html')).to_have_attribute('lang', lang)
        expect(page.locator('#playLabel')).to_have_text(label)
        assert page.evaluate("""s=>s.data===exportData && s.observations===currentData &&
            s.node===el('p-angle') && document.querySelector('#readings details').open &&
            JSON.stringify(s.view)===JSON.stringify([station.id,level,yaw,pitch,scene.pulse,scene.playing,scene.angle])""", state)
    state.dispose()
    page.locator('#plot0 svg').hover(position={'x': 80, 'y': 55})
    expect(page.locator('#plot0 .tip')).to_be_visible()
    english(page, 'tooltip')
    page.mouse.move(1, 1)
    page.click('[data-act=import]')
    for kind in page.evaluate('formats.map(f=>f[0])'):
        page.select_option('#importType', kind)
        english(page, kind)
        assert page.locator('#fileHint').text_content().strip(), kind
    page.select_option('#importType', 'sound-csv')
    page.set_input_files('#pick', {'name': 'bad.csv', 'mimeType': 'text/csv', 'buffer': b'invalid'})
    expect(page.locator('#importMsg')).to_contain_text('Could not read')
    english(page, 'import error')
    page.keyboard.press('Escape')
    page.click('[data-tab=data]')
    page.select_option('#topic', 'quality')
    page.click('#controls [data-act=levels]')
    expect(page.locator('#observationRows th').first).to_be_visible()
    english(page, 'quality table')
    selector.select_option('zh-CN')
    expect(page.locator('#observationRows')).to_contain_text('逐层观测')
    ready(page, url)
    expect(selector).to_have_value('zh-CN')
    expect(page.locator('html')).to_have_attribute('lang', 'zh-CN')
    expect(page.locator('[data-act=globe]')).to_have_text('地球')
    selector.select_option('auto')
    english(page, 'return to automatic')
    topics = page.evaluate('modes.flatMap(m=>m[3])')
    for topic in topics:
        page.evaluate('id=>changeTopic(id)', topic)
        if topic == 'regional':
            page.wait_for_function("!!result?.regional && !!exportData", timeout=60000)
        if topic == 'propagation':
            page.wait_for_function("!!result?.propagation && !!exportData", timeout=60000)
        if topic == 'variable':
            page.wait_for_function('!!cfData && !!result')
        english(page, topic)
        if topic == 'waves':
            expect(page.locator('#p-period').locator('..')).to_contain_text('Wave period')
        if topic == 'study' and page.evaluate('!!motion?.sections'):
            page.wait_for_function('!!motion.tile')
            old = page.evaluate_handle('motion.tile')
            selector.select_option('zh-CN')
            assert page.evaluate('tile=>!!motion.tile && tile!==motion.tile', old)
            selector.select_option('en')
            old.dispose()
            english(page, 'redrawn section')
        if topic == 'tides':
            expect(page.locator('#readings')).to_contain_text('Prediction error')
        assert not page.evaluate('gl.getError()'), topic
    print(len(topics), 'views,', page.evaluate('formats.length'), 'imports,', len(catalog), 'labels and phrases passed', flush=True)


def mobile(page, url):
    ready(page, url)
    expect(page.locator('html')).to_have_attribute('lang', 'zh-CN')
    page.tap('[data-act=globe]')
    page.select_option('#language', 'en')
    english(page, 'mobile')
    page.tap('[data-act=seabed]')
    expect(page.locator('[data-act=seabed]')).to_have_attribute('aria-pressed', 'true')
    for w in [320, 390, 768, 940]:
        page.set_viewport_size({'width': w, 'height': 844})
        for sel in ['#language', '[data-act=import]', '[data-act=surface]', '[data-act=right]']:
            rect = page.locator(sel).bounding_box()
            assert rect and rect['x'] >= 0 and rect['x'] + rect['width'] <= w + 1, (sel, rect, w)
    ready(page, url)
    expect(page.locator('#language')).to_have_value('en')
    english(page, 'saved selection')
    page.select_option('#language', 'auto')
    expect(page.locator('html')).to_have_attribute('lang', 'zh-CN')
    print('Mobile, regional Chinese, saved selection and automatic mode passed', flush=True)


def main():
    parser = ArgumentParser(description=__doc__)
    parser.add_argument('url', nargs='?', default=(root / 'Tethys.html').as_uri())
    url = parser.parse_args().url
    errors = []
    with sync_playwright() as p:
        browser = p.chromium.launch(channel=channel, headless=True, args=args)
        try:
            for language, width, test in [('en-US', 1440, run), ('zh-TW', 390, mobile)]:
                page = browser.new_page(locale=language, viewport={'width': width, 'height': 900},
                                        reduced_motion='reduce', has_touch=test is mobile)
                page.on('pageerror', lambda e: errors.append(str(e)))
                test(page, url)
                page.close()
            assert not errors, errors
        finally:
            browser.close()


if __name__ == '__main__':
    main()
