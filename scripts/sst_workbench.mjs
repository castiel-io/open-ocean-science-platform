// Collect the public workbench climate output in memory for verify_sst.py.
import {readFileSync} from 'node:fs'
import {runInNewContext} from 'node:vm'

const context = {}
const filename = 'browser/platform/modules/earthlab/bundle.js'
runInNewContext(readFileSync(filename, 'utf8'), context, {filename})
const lab = context.earthLabs.find(entry => entry.id === 'climate')
const offsets = JSON.parse(readFileSync(0, 'utf8'))
const output = offsets.map(offset => {
  const rows = []
  for (let year = 2015; year <= 2025; year++) {
    const {metrics, charts} = lab.calc({year, offset})
    rows.push({metrics: metrics.map(item => Number(item[1])),
      daily: charts[0].series.map(entry => entry.points),
      annual: charts[1].series.map(entry => entry.points)})
  }
  return rows
})
process.stdout.write(JSON.stringify(output))
