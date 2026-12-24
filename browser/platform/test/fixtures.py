"""Provide small local inputs for the two browser tests."""
import json
import os
from pathlib import Path

root = Path(__file__).resolve().parents[1]
os.chdir(root)
output = root / 'tmp'
output.mkdir(exist_ok=True)
for variable in ('TMP', 'TEMP', 'TMPDIR'):
    os.environ[variable] = str(output)
data = Path(os.environ.get('TETHYS_INPUT', root.parents[1] / '_build/platform/inputs'))
channel = os.environ.get('TETHYS_BROWSER', 'msedge' if os.name == 'nt' else 'chrome')
args = ['--enable-gpu', '--no-first-run']
if os.name == 'nt':
    args.append('--use-angle=d3d11')

samples = json.loads((root / 'modules/earthlab/samples.json').read_text(encoding='utf8'))


def payload(name, text):
    return dict(name=name, mimeType='text/plain', buffer=text.encode())


def heat():
    files = []
    for depth, rows in zip([700, 2000], samples['heat']):
        text = ['YEAR WO WOse NH NHse SH SHse']
        for year, *values in rows:
            text.append(f'{year}.500 ' + ' '.join(map(str, values)))
        files.append(payload(f'h{depth}.txt', '\n'.join(text)))
    return files


def ice():
    files = []
    for key, rows in samples['ice'].items():
        region, month = key.split('_')
        text = ['year,mo,source_dataset,region,extent,area']
        for year, extent, area, ids in rows:
            codes = ','.join(f'NSIDC-{i:04d}' for i in ids) or '-9999'
            if len(ids) > 1:
                codes = '"' + codes + '"'
            text.append(','.join(str(v if v is not None else -9999)
                                 for v in [year, month, codes, region, extent, area]))
        files.append(payload(f'{key}.csv', '\n'.join(text)))
    return files


def sea_level():
    text = ['decimal_year,gmsl_mm']
    text.extend(','.join(map(str, row)) for row in samples['levels'])
    return payload('levels.csv', '\n'.join(text))
