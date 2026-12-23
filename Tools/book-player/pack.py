# Packs what book.py rendered for the app (see README.md beside this file):
#   Blender -b --factory-startup -P pack.py -- FILM_FOLDER SHUT.exr DESK_PREFIX RESOURCES
# Blender only for its Python, which has numpy and OpenImageIO.
import glob, os, subprocess, sys
import numpy as np, OpenImageIO as oiio

film, shut, desks, out = sys.argv[sys.argv.index('--') + 1:][:4]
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

def three(path):
    """The picture (over nothing), how much it covers, and how much of the book there is cloth."""
    d = read(path); one = lambda k: next(v for n, v in d.items() if n.startswith(k))
    rgb = np.stack([d['Combined.' + c] for c in 'RGB'], -1); cloth = one('cloth') + one('cover'); book = cloth + one('rest')
    # (Where there is no book the share is its nearest neighbour's, so that halving it leaves no seam.)
    share = np.where(book > 0.02, cloth / np.maximum(book, 1e-4), np.nan)
    for _ in range(3):
        gaps = np.isnan(share)
        if not gaps.any(): break
        near = np.stack([np.roll(share, s, a) for s in (1, -1) for a in (0, 1)]); 
        with np.errstate(all='ignore'):
            import warnings; warnings.simplefilter('ignore'); share = np.where(gaps, np.nanmean(near, 0), share)
    return rgb, np.clip(d['Combined.A'], 0, 1), np.clip(np.nan_to_num(share), 0, 1)

def reel(name, files):
    p = None
    for f in files:
        rgb, over, cloth = three(f); h, w = over.shape
        whole = np.zeros((h + h // 2, w, 3), np.float32)
        whole[:h] = srgb(rgb); whole[h:, :w // 2] = half(over)[..., None]; whole[h:, w // 2:] = half(cloth)[..., None]
        if p is None:
            p = subprocess.Popen([FFMPEG, '-y', '-loglevel', 'error', '-f', 'rawvideo', '-pix_fmt', 'rgb48le', '-s', f'{w}x{h + h // 2}', '-r', '60', '-i', '-',
                '-vf', 'scale=out_color_matrix=bt709:out_range=tv,format=yuv420p10le', '-c:v', 'libx265', '-preset', 'medium', '-crf', os.environ.get('CRF', '21'),
                '-x265-params', 'bframes=0:keyint=17:min-keyint=17:scenecut=0:open-gop=0:log-level=error', '-tag:v', 'hvc1',
                '-color_primaries', 'bt709', '-color_trc', 'iec61966-2-1', '-colorspace', 'bt709', '-movflags', '+faststart', os.path.join(out, name + '.mp4')], stdin=subprocess.PIPE)
        p.stdin.write((whole * 65535 + 0.5).astype('<u2').tobytes())
    p.stdin.close(); assert p.wait() == 0

def heic(name, picture, quality):
    png = f'/tmp/book-{os.getpid()}.png'; b = (np.clip(picture, 0, 1) * 65535 + 0.5).astype(np.uint16)
    s = oiio.ImageSpec(b.shape[1], b.shape[0], 3, 'uint16'); o = oiio.ImageOutput.create(png); o.open(png, s); o.write_image(b); o.close()
    subprocess.check_call(['sips', '-s', 'format', 'heic', '-s', 'formatOptions', str(quality), png, '--out', os.path.join(out, name + '.heic')], stdout=subprocess.DEVNULL); os.remove(png)

frames = sorted(glob.glob(os.path.join(film, '[0-9]*.exr')))
what = os.environ.get('ONLY', 'film,shut,desks')
if 'film' in what:
    from concurrent.futures import ThreadPoolExecutor
    with ThreadPoolExecutor(2) as pool: list(pool.map(lambda a: reel(*a), [('BookClosing', frames), ('BookOpening', frames[::-1])]))
if 'shut' in what:
    # (Drawn at three dots to the point and kept at two.)
    rgb, over, cloth = three(shut); h, w = over.shape; W, H = 1520, 1680
    def less(x):
        b = oiio.ImageBuf(oiio.ImageSpec(w, h, x.shape[2], 'float')); b.set_pixels(oiio.ROI(), np.ascontiguousarray(x.astype(np.float32)))
        return oiio.ImageBufAlgo.resize(b, 'lanczos3', roi=oiio.ROI(0, W, 0, H, 0, 1, 0, x.shape[2])).get_pixels('float')
    three_ = [srgb(np.clip(less(rgb), 0, 1)), srgb(np.repeat(np.clip(less(over[..., None]), 0, 1), 3, 2)), srgb(np.repeat(np.clip(less(cloth[..., None]), 0, 1), 3, 2))]
    heic('BookShut', np.concatenate(three_, 1), 78)
if 'desks' in what:
    for n in ('ember', 'night', 'grove', 'rose', 'noir'):
        d = read(f'{desks}{n}.exr'); heic('BookDesk-' + n, srgb(np.stack([d[c] for c in 'RGB'], -1)), 62)
