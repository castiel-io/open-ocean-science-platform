import gzip
import json
from pathlib import Path
from fixtures import args, channel, data, heat, root
from playwright.sync_api import sync_playwright

with sync_playwright() as p:
    b=p.chromium.launch(channel=channel,headless=True,args=args)
    try:
        page=b.new_page(locale='zh-CN', viewport={'width':1440,'height':900},accept_downloads=True)
        page.set_default_timeout(6500)
        errors=[]
        page.on('console',lambda m:print(m.type,m.text[:260],flush=True) if m.type in ('warning','error') else None)
        page.on('pageerror',lambda e:errors.append(str(e)) or print('ERROR',e, e.stack[:400],flush=True))
        page.goto((root/'Tethys.html').as_uri())
        ev=page.evaluate
        wait=page.wait_for_function
        click=page.click
        def snap(k):
            page.wait_for_timeout(380)
            page.screenshot(path='tmp/'+k+'.png')
        wait("document.body.dataset.ready && currentData && currentData.check.checked===3067")
        gpu=ev("gl.getParameter(gl.getExtension('WEBGL_debug_renderer_info').UNMASKED_RENDERER_WEBGL)")
        print('GPU',gpu,ev('[workerBackend,gl.getError()]'),flush=True)
        assert gpu
        wait("document.body.dataset.settled==='1'",timeout=9000)
        print('UI ready',ev("[mode[0],document.querySelectorAll('nav button').length,labs.length, plots.length]"),flush=True)
        snap('Platform')
        page.set_viewport_size({'width':1920,'height':1080})
        page.wait_for_timeout(380)
        print('desktop performance',ev((root/'test/bench.js').read_text()),flush=True)
        click('[data-act=reset]')
        page.set_viewport_size({'width':1440,'height':900})
        page.wait_for_timeout(550)
        click('#play')
        hold=ev('[seaTime,scene.pulse]')
        page.wait_for_timeout(300)
        assert ev('[seaTime,scene.pulse]')==hold
        click('#play')
        page.wait_for_function('x => scene.pulse !== x', arg=hold[1])
        click('[data-act=rate]')
        assert ev('scene.speed')==2
        rate=ev("""async()=>{
          const start=seaTime, pulse=scene.pulse
          await new Promise(resolve=>setTimeout(resolve,250))
          const replay=((scene.pulse-pulse+1)%1)*activeDuration()
          return replay/(seaTime-start)
        }""")
        assert abs(rate-2)<.001
        def query_states():
            return ev("""async()=>{let problems=[],tested=0,guarded=0;
            for(const m of modes)for(const id of m[3]){
                await changeTopic(id)
                if(!result||!exportData)problems.push([id,el('source').textContent])
                if(id==='seaice'){
                    const saved=scene.pulse
                    scene.pulse=(2000-1979)/(2026-1979)
                    syncTimeline()
                    if(!el('pointX').textContent.includes('2000')||!el('live1').textContent.startsWith('6.038 '))
                        problems.push([id,'trend',el('pointX').textContent,el('live1').textContent])
                    scene.pulse=saved
                }
                if(isLab()){
                    for(const d of isLab().params){
                        const v=labValues[id][d.key]
                        for(const value of d.options?d.options.map(o=>o[0]):[d.min,d.max]){
                            labValues[id][d.key]=value;calculate()
                            const reason=el('source').textContent
                            const expected=d.key==='externalSource'&&value==='local'?/请先导入/:
                              id==='oxygen'&&value==='bgc-local'?/请导入 BGC-Argo/:
                              id==='optics'&&value==='par-local'?/请导入光照/:
                              id==='hydro'&&d.key==='kind'&&value==='observed'?/不同半球/:
                              id==='modes'&&['top','bottom'].includes(d.key)?/实测覆盖深度|下界深度需大于上界/:null
                            if(expected){
                                if(result||exportData||!expected.test(reason))problems.push([id,d.key,value,reason])
                                else guarded++
                            }else if(!result||!plots.length||!exportData||!el('feature').querySelector('svg'))problems.push([id,d.key,value,reason])
                            tested++
                        }
                        labValues[id][d.key]=v
                    }
                }
            }
            return [tested,problems,guarded]
            }""")
        report=query_states()
        print('topics',ev("modes.flatMap(m=>m[3]).length"),'parameter checks',report[0],'expected refusals',report[2],'failures',report[1][:8],flush=True)
        assert not report[1]
        click('[data-tab=view]')
        page.select_option('#topic','overview')
        for i in range(31):
            page.select_option('#station',str(i))
            assert ev('analysis.rays.length>0 && result && exportData.profile.lat===station.lat')
        page.select_option('#station','1')
        print('Atlantic',ev('[analysis.raw.bias,analysis.source,analysis.raw.twoWay]'),flush=True)
        assert abs(ev('analysis.raw.bias')+7.45)<.01
        page.select_option('#field','s')
        assert ev("scene.field==='s'")
        click('[data-act=globe]')
        wait('level===0')
        snap('Globe-Atlantic')
        page.mouse.move(700,430);page.mouse.down();page.mouse.move(970,240,steps=14);page.mouse.up()
        assert ev('Math.abs(offset[0]-matrix[3]*radius)<1e-5&&Math.abs(offset[1]-matrix[4]*radius)<1e-5')
        click('[data-act=cut]')
        wait('level===1')
        click('[data-tab=audio]')
        page.select_option('#topic','ray')
        page.locator('#p-angle').press('ArrowRight')
        wait('analysis.angle===3.1')
        page.locator('#p-frequency').press('End')
        wait('analysis.frequency===100')
        page.select_option('#topic','multipath')
        assert ev("analysis.water===5295.5 && analysis.arrivals.length===2 && sample.rays===analysis.arrivals && bedUniform[0]===2")
        page.select_option('#station','0')
        assert ev("Math.abs(analysis.water-4365.615)<.01&&analysis.arrivals.length===3")
        page.locator('#p-aperture').press('ArrowRight')
        wait("analysis.aperture===11")
        page.locator('#scrub').evaluate("""node=>{node.value=444;node.dispatchEvent(new Event('input',{bubbles:true}))}""")
        assert ev("!scene.playing&&Math.abs(scene.pulse-.444)<1e-5")
        snap('Multipath')
        click('#play')
        page.select_option('#station','1')
        page.locator('#p-aperture').press('Home')
        wait("analysis.aperture===0 && sample.rays.length===0")
        page.locator('#p-aperture').press('End')
        wait("analysis.aperture===90 && sample.rays.length>3")
        page.select_option('#topic','ray')
        assert ev('sample.rays===analysis.rays && bedUniform[0]===1')
        click('[data-act=wide]');page.wait_for_timeout(450)
        assert ev("stage.clientWidth===innerWidth")
        click('[data-act=wide]');page.wait_for_timeout(450)
        assert ev("stage.clientWidth<innerWidth")
        click('[data-tab=ocean]')
        page.select_option('#topic','modes')
        snap('Modes')
        assert ev("profileMode===1&&modePeriod>0&&result.download.internalWaves.status==='ok'&&document.querySelector('.phase')")
        page.locator('#scrub').evaluate("n=>{n.value=500;n.dispatchEvent(new Event('input',{bubbles:true}))}")
        assert ev("!scene.playing && document.querySelector('.phase').getAttribute('transform').includes('scale(1 -1)')&&el('playValue').textContent===fmt(modePeriod/2,2)+' h'")
        click('#play')
        page.select_option('#p-kind','model')
        assert page.locator('#p-depth').is_visible()
        assert ev("modePeriod===0&&modeBand[2]===0&&!document.querySelector('.phase')")
        page.select_option('#p-kind','observed')
        page.select_option('#station','0')
        page.select_option('#topic','hydro')
        page.select_option('#p-kind','observed')
        assert ev("station.id==='6902746'&&stations[other].id==='6902757'&&exportData.geostrophic.length===51&&Math.abs(exportData.geostrophic[0].left_relative_m_s-.060433)<1e-6")
        snap('Atlantic-pair')
        page.select_option('#station','10')
        assert ev("stations[other].id==='6902746'&&Math.abs(exportData.geostrophic[0].left_relative_m_s+.060433)<1e-6")
        page.select_option('#other','0')
        assert ev("!result && !exportData && el('source').textContent.length>2")
        page.select_option('#p-kind','model')
        assert ev('!!result')
        click('[data-tab=clim]');page.select_option('#topic','enso')
        snap('ENSO')
        click('[data-focus="1"]');assert ev('chartAt===1')
        page.locator('#feature .plot svg').hover()
        assert page.locator('#feature .tip').is_visible()
        click('[data-tab=ocean]');page.select_option('#topic','drift');page.select_option('#p-kind','oil')
        snap('Drift')
        with page.expect_download() as dl:click('[data-act=export]')
        assert json.loads(Path(dl.value.path()).read_text(encoding='utf8'))['params']['kind']=='oil'
        click('[data-tab=data]');page.select_option('#topic','study')
        click('[data-act=run]');wait('jobOutput?.rows.length>2000')
        print('study records',ev('jobOutput.rows.length'),flush=True)
        click('[data-act=front]');wait('jobOutput?.args?.options?.front')
        page.select_option('#topic','catalog')
        page.fill('#wmo','5900400')
        click('[data-act=search]');wait('indexData?.length===4')
        click('[data-act=index]')
        sample=b'file,date,latitude,longitude,ocean,profiler_type,institution,date_update\ndemo/12345/profiles/D12345_001.nc,20240301000000,0,179,P,123,XX,20240401120000'
        page.set_input_files('#pick',{'name':'ar_index_global_prof.txt.gz','mimeType':'application/gzip','buffer':gzip.compress(sample)})
        wait('indexData?.[0]?.matched===1')
        click('[data-tab=view]');page.select_option('#topic','terrain')
        page.select_option('#station','9')
        assert ev('reliefMap && bedUniform[1]<120 && bedUniform[2]>2700')
        wait('targetLevel===1&&level===1')
        page.wait_for_timeout(3400)
        snap('Arctic')
        page.select_option('#station','1')
        click('[data-act=mesh]');wait("surfaceData?.patch?.terrain.triangles.length>0&&surfaceData.patch.tiles.length>1&&surfaceData.slice.terrain.points.length>0")
        click('[data-act=terrain]');wait("terrainJob?.[0].levels>0")
        click('[data-act=import]');page.select_option('#importType','heat')
        page.set_input_files('#pick',heat())
        wait('seriesOutput?.rows.length>0')
        print('series',ev('seriesOutput.rows.length'),flush=True)
        click('[data-act=import]');page.select_option('#importType','files')
        page.set_input_files('#pick',{'name':'bad.nc','mimeType':'application/octet-stream','buffer':b'bad'})
        wait("el('importMsg').textContent.includes('失败')")
        assert ev('currentData.profiles.length===31')
        page.set_input_files('#pick',[data/'D5900400_001.nc',data/'D6902746_001.nc'])
        wait('stations.length===2&&currentData.check.checked===164')
        page.select_option('#topic','compare')
        wait('targetLevel===1&&level===1')
        page.wait_for_timeout(3400)
        assert ev("profileMode===2&&lastPair[0]===station&&lastPair[1]===stations[other]&&bedUniform[0]===1")
        snap('Compare')
        click('[data-tab=ocean]');page.select_option('#topic','hydro')
        page.select_option('#p-kind','observed')
        assert ev("!currentData.builtin&&stations.length===2&&station.id==='5900400'&&!exportData&&el('source').textContent.includes('不同半球')")
        click('[data-tab=argo]')
        page.set_viewport_size({'width':390,'height':844})
        snap('Mobile')
        click('[data-act=left]');snap('Mobile-control');click('[data-act=left]')
        click('[data-act=right]');snap('Mobile-charts');click('[data-act=right]')
        state=ev('[gl.getError(),seaTime,scale,topic]')
        print('final',state,errors,flush=True)
        assert not errors and state[0]==0
        page.set_viewport_size({'width':1366,'height':768})
        click('[data-tab=view]');page.select_option('#topic','overview')
        click('[data-act=globe]');wait("level===0")
        snap('Overview-earth')
        page.emulate_media(reduced_motion='reduce')
        click('[data-act=cut]');wait("level===1")
        wait('renderPending===0')
        assert ev('!scene.playing')
        print('reduced motion verified',flush=True)
    except Exception as error:
        print('state',page.evaluate("document.body.innerText.slice(-640)"),flush=True)
        page.screenshot(path='tmp/uiFailed.png')
        raise
    finally:b.close()
