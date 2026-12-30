import { createHash } from 'node:crypto'
import { readFileSync } from 'node:fs'
import { basename, join } from 'node:path'
import { check, checkWater, distribution, engine, json, load,
  rejects, sample, same, sha } from './measure_common.mjs'

// Use the nine files selected by scripts/verify_science.py, in basename order.
const observations = [
  '2900782_010', '5900400_001', '5900400_010', '5900400_020', '5904468_001',
  '5904676_001', '6902746_001', '6902746_010', '6904086_001'
]
const atlantic = ['6902746_001', '6902757_001', '6902771_001']

async function inputs(dir, ids) {
  const core = await load(engine)
  const entries = ['profiles', 'transects'].flatMap(group =>
    json('browser/platform/data/' + group + '.json'))
  const pins = []
  function read(name, expected) {
    const bytes = readFileSync(join(dir, name))
    check(sha(bytes) === expected, 'A pinned observation or GSW-C table changed.')
    pins.push(expected)
    return new Blob([bytes])
  }
  const files = ids.map(id => {
    const name = 'D' + id + '.nc'
    const found = entries.filter(item => basename(item.path) === name)
    check(found.length === 1, 'Expected one manifest entry per observation.')
    return read(name, found[0].sha256)
  })
  const atlas = {
    grid: read('gsw_saar_data.h', core.gridHash()),
    boundaries: read('gsw_internal_const.h', core.boundariesHash())
  }
  return { files, atlas, core, pinsSha256: sha(pins.join('\n')) }
}

// Keep the first pair and atlas opening separate from matched repeated calls.
async function paired(once, open, quick) {
  const first = [], opening = [], reused = [], single = [], hot = []
  const baseline = await sample(once, first)
  const session = await sample(open, opening)
  try {
    same(await sample(session.run, reused), baseline, 'First atlas result changed.')
    for (let i = 0; i < (quick ? 2 : 12); i++) {
      for (const cached of i % 2 ? [true, false] : [false, true]) {
        const rows = await sample(cached ? session.run : once, cached ? hot : single)
        same(rows, baseline, 'Repeated atlas results differ.')
      }
    }
  } finally {
    session.close?.()
  }
  if (session.close) await rejects(session.run, /closed/, 'Closed session was still usable.')
  return { rows: baseline, timing: {
    firstOneShotMs: distribution(first).medianMs,
    openOnceMs: distribution(opening).medianMs,
    firstAfterOpenMs: distribution(reused).medianMs,
    repeatedOneShot: distribution(single), reused: distribution(hot),
    records: baseline.length, recordsSha256: sha(JSON.stringify(baseline))
  } }
}

function measurements(rows) {
  const profiles = new Map(), selected = [], data = [], water = []
  for (const row of rows) {
    const key = [Number(row.wmo), row.cycle, row.profile]
    const id = key.join('/')
    if (row.kind === 'profile') {
      check(!profiles.has(id), 'Duplicate Argo profile.')
      profiles.set(id, row)
    } else if (row.kind === 'level') {
      const cast = profiles.get(id)
      check(cast && [row.sa_g_kg, row.t90_c, row.p_dbar, cast.lat].every(Number.isFinite),
        'Missing or invalid Argo level.')
      selected.push([...key, row.level, row.sp, row.t90_c, row.p_dbar, cast.lon, cast.lat])
      data.push(row.sa_g_kg, row.t90_c, row.p_dbar, cast.lat)
      water.push(row.ct_c, row.rho_kg_m3, row.sigma0_kg_m3, row.speed_m_s, row.depth_m)
    } else {
      check(row.kind === 'rejected', 'Unexpected Argo output record.')
    }
  }
  check(rows.length === 2657 && profiles.size === 14 && selected.length === 1734, 'Unexpected Argo selection.')
  // Pack four uint32 and five binary64 values in big-endian order as in verify_science.py.
  const hash = createHash('sha256')
  selected.sort((a, b) => a[0] - b[0] || a[1] - b[1] || a[2] - b[2] || a[3] - b[3])
  for (const values of selected) {
    const bytes = Buffer.alloc(56)
    values.forEach((v, i) => i < 4 ? bytes.writeUInt32BE(v, i * 4) : bytes.writeDoubleBE(v, 16 + (i - 4) * 8))
    hash.update(bytes)
  }
  const identitySha256 = hash.digest('hex')
  check(identitySha256 === '938b8e76b33919425faa915696910fe7a682c45ff78de05091a9ec2ed1d66628',
    'Argo identities, measurements or coordinates changed.')
  return { input: Float64Array.from(data), identitySha256, verify(output) {
    const fields = []
    for (let i = 0; i < output.length; i += 7) {
      fields.push(output[i], output[i + 1], output[i + 2], output[i + 3], output[i + 6])
    }
    return checkWater(fields, water)
  } }
}

export async function profiles(dir, quick) {
  const { files, atlas, pinsSha256 } = await inputs(dir, observations)
  check(pinsSha256 === '34a22c2f09e4b25217d665cce136d0fe61ba3d648c4086d28a479d1eaba445df',
    'Observation or atlas manifest differs from verify_science.py.')
  const { analyze, openAtlas } = await load('browser/argo.mjs')
  const request = { files, levels: true }
  const run = () => analyze({ ...request, atlas })
  const { rows, timing } = await paired(run, async () => {
    const session = await openAtlas(atlas)
    return { run: () => session.analyze(request), close: session.close }
  }, quick)
  await rejects(() => openAtlas({ ...atlas, grid: new Blob(['changed']) }),
    /Unexpected GSW-C header/, 'Altered atlas accepted.')
  const { input, identitySha256, verify } = measurements(rows)
  return { input, verify, summary: { files: files.length, profiles: 14, closed: true,
    pinsSha256, identitySha256, invalidHeaderRejected: true, ...timing } }
}

export async function transect(dir, quick) {
  const { files, atlas, core, pinsSha256 } = await inputs(dir, atlantic)
  const { readProfiles } = await load('browser/argo.mjs')
  const settings = ['10,50,100,200,300,700', '10,1000,2', '42', true]
  const solve = async study => {
    const { data, grid, boundaries } = await readProfiles(files, study ? undefined : atlas)
    const rows = []
    const emit = line => rows.push(JSON.parse(line))
    const error = study ? study(data, ...settings, true, emit)
      : core.runTransect(data, grid, boundaries, ...settings, emit)
    check(!error, 'North Atlantic transect failed.')
    return rows
  }
  const { rows, timing } = await paired(() => solve(null), async () => {
    const { grid, boundaries } = await readProfiles(files, atlas)
    let study
    check(core.openWorkspaceAtlas(grid, boundaries, (_, run) => { study = run }) && study,
      'Cannot open a transect atlas.')
    return { run: () => solve(study) }
  }, quick)
  const stations = rows.filter(r => r.kind === 'section_station')
  const legs = rows.filter(r => r.kind === 'transport_leg')
  const totals = rows.filter(r => r.kind === 'transport_summary')
  same(stations.map(r => r.wmo), atlantic.map(x => x.split('_')[0]),
    'Station identity or order changed.')
  check(rows.length === 362 && totals.length === 1 && totals[0].status === 'complete' &&
    totals[0].reference_dbar === 700 && legs.length === 2 &&
    Math.abs(legs[0].left_relative_sv - 4.568670914951945) < 1e-8 &&
    Math.abs(legs[1].left_relative_sv - 1.0307054868713204) < 1e-8 &&
    Math.abs(totals[0].left_relative_sv - 5.599376401823266) < 1e-8,
    'Published North Atlantic transport differs.')
  return { files: 3, pinsSha256, referenceDbar: totals[0].reference_dbar,
    leftRelativeSv: totals[0].left_relative_sv, ...timing }
}
