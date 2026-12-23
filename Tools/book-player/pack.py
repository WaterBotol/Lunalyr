# Packs what book.py rendered of a desk for the app (see README.md beside this file):
#   Blender -b --factory-startup -P pack.py -- DESK FILM_FOLDER STILL.exr RESOURCES
# Blender only for its Python, which has numpy and OpenImageIO.
import glob, os, subprocess, sys
import numpy as np, OpenImageIO as oiio

desk, film, still, out = sys.argv[sys.argv.index('--') + 1:][:4]
FFMPEG = os.environ.get('FFMPEG', '/opt/homebrew/bin/ffmpeg')

def read(path):
    i = oiio.ImageInput.open(path); parts = {}; k = 0
    while i.seek_subimage(k, 0):
        s = i.spec(); d = i.read_image(k, 0, 0, s.nchannels, 'float').reshape(s.height, s.width, s.nchannels)
        for j, n in enumerate(s.channelnames): parts[n.replace('ViewLayer.', '')] = d[..., j]
        k += 1
    i.close(); return parts

def srgb(x):
    x = np.clip(x, 0, 1); return np.where(x <= 0.0031308, 12.92 * x, 1.055 * x ** (1 / 2.4) - 0.055)

def half(x):
    h, w = x.shape[0] // 2 * 2, x.shape[1] // 2 * 2; x = x[:h, :w]
    return (x[0::2, 0::2] + x[1::2, 0::2] + x[0::2, 1::2] + x[1::2, 1::2]) / 4

def frame(path):
    """The picture, and under it at half the size where it is bookcloth."""
    d = read(path); rgb = srgb(np.stack([d['Combined.' + c] for c in 'RGB'], -1)); cloth = np.clip(next(v for n, v in d.items() if n.startswith('cloth')), 0, 1)
    h, w = cloth.shape; whole = np.zeros((h + h // 2, w, 3), np.float32)
    whole[:h] = rgb; whole[h:, :w // 2] = half(cloth)[..., None]
    return whole

def reel(name, files):
    p = None
    for f in files:
        whole = frame(f); H, w = whole.shape[:2]
        if p is None:
            p = subprocess.Popen([FFMPEG, '-y', '-loglevel', 'error', '-f', 'rawvideo', '-pix_fmt', 'rgb48le', '-s', f'{w}x{H}', '-r', '60', '-i', '-',
                '-vf', 'scale=out_color_matrix=bt709:out_range=tv,format=yuv420p10le', '-c:v', 'libx265', '-preset', 'medium', '-crf', os.environ.get('CRF', '23'),
                '-x265-params', 'bframes=0:keyint=17:min-keyint=17:scenecut=0:open-gop=0:log-level=error', '-tag:v', 'hvc1',
                '-color_primaries', 'bt709', '-color_trc', 'iec61966-2-1', '-colorspace', 'bt709', '-movflags', '+faststart', os.path.join(out, name + '.mp4')], stdin=subprocess.PIPE)
        p.stdin.write((whole * 65535 + 0.5).astype('<u2').tobytes())
    p.stdin.close(); assert p.wait() == 0

def heic(name, picture, quality):
    png = f'/tmp/book-{os.getpid()}.png'; b = (np.clip(picture, 0, 1) * 65535 + 0.5).astype(np.uint16)
    s = oiio.ImageSpec(b.shape[1], b.shape[0], 3, 'uint16'); o = oiio.ImageOutput.create(png); o.open(png, s); o.write_image(b); o.close()
    subprocess.check_call(['sips', '-s', 'format', 'heic', '-s', 'formatOptions', str(quality), png, '--out', os.path.join(out, name + '.heic')], stdout=subprocess.DEVNULL); os.remove(png)

frames = sorted(glob.glob(os.path.join(film, '[0-9]*.exr')))
assert len(frames) == 205, len(frames)
heic('BookDesk-' + desk, frame(still), 62)
from concurrent.futures import ThreadPoolExecutor
with ThreadPoolExecutor(2) as pool: list(pool.map(lambda a: reel(*a), [('BookClosing-' + desk, frames), ('BookOpening-' + desk, frames[::-1])]))
