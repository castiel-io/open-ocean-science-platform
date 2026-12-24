"""Convert NOAA ETOPO1 bedrock elevations to a global little-endian uint16 grid."""
import hashlib
from pathlib import Path
import subprocess
import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parent
SOURCE = ROOT / 'etopo1.tif'
OUTPUT = ROOT / 'earth.bin'
ENDPOINT = ('https://gis.ngdc.noaa.gov/arcgis/rest/services/DEM_mosaics/'
            'ETOPO1_bedrock/ImageServer/exportImage?bbox=-180,-90,180,90'
            '&bboxSR=4326&imageSR=4326&size=4096,2048&format=tiff&pixelType=S16'
            '&interpolation=RSP_BilinearInterpolation&compression=LZ77&f=image')


def convert():
    if not SOURCE.is_file():
        subprocess.run(['curl', '--fail', '--location', '--silent', '--show-error',
                        '--max-time', '120', '--max-filesize', '25000000',
                        '-o', str(SOURCE), ENDPOINT], check=True)
    with Image.open(SOURCE) as grid:
        tags = grid.tag_v2
        assert grid.size == (4096, 2048) and tags[339] == (2,) and tags[258] == (16,)
        assert tags[33922] == (0., 0., 0., -180., 90., 0.)
        assert tags[33550] == (360/4096, 180/2048, 0.)
        keys = np.asarray(tags[34735][4:]).reshape(-1, 4)
        assert {int(k): int(v) for k, loc, n, v in keys if loc==0}[2048] == 4326
        elevation = np.asarray(grid, dtype=np.int32)
    assert -11500 < elevation.min() < -9000 and 5000 < elevation.max() < 8900
    assert -4750 < elevation[int((90+32.436)*2048/180),int((180-133.408)*4096/360)] < -4000
    assert elevation[int((90-30)*2048/180),int((180+88)*4096/360)] > 4000
    packed = (elevation + 32768).astype('<u2').tobytes()
    if OUTPUT.exists():
        if OUTPUT.read_bytes() != packed:
            raise FileExistsError(f'{OUTPUT} differs from converted source')
    else:
        with OUTPUT.open('xb') as stream:
            stream.write(packed)
    decoded = np.fromfile(OUTPUT, dtype='<u2').reshape(elevation.shape).astype(np.int32) - 32768
    assert np.array_equal(decoded, elevation)
    print(f'Elevations {elevation.min()} to {elevation.max()} m, {elevation.size} samples verified')
    for path in (SOURCE, OUTPUT):
        print(path.name, path.stat().st_size, hashlib.sha256(path.read_bytes()).hexdigest())


if __name__ == '__main__':
    convert()
