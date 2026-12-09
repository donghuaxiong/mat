"""Reconstruct only the packaged 75-1 footer ornament, not the photo or text."""
from io import BytesIO
from PIL import Image

BBOX = (355, 927, 482, 964)
GOLD = (255, 219, 191)


def dragon_png(cover, paper):
    with Image.open(cover) as picture, Image.open(paper) as texture:
        assert picture.size == texture.size == (684, 980)
        stamped = picture.convert('RGB').crop(BBOX)
        bare = texture.convert('RGB').crop(BBOX)
        # Solve alpha using red-channel separation and the measured pale gold
        # ink, then validate chroma to ignore noisy residuals. Retain the mask,
        # not the original crop pixels, so no green paper gets baked in.
        out = Image.new('RGBA', stamped.size)
        result = []
        for rgb, bg in zip(stamped.getdata(), bare.getdata()):
            a = min(1.0, max(0.0, (rgb[0] - bg[0]) / (GOLD[0] - bg[0])))
            residual = max(abs(rgb[i] - (a * GOLD[i] + (1-a) * bg[i])) for i in range(3))
            result.append((*GOLD, round(a * 255) if a >= .02 and residual <= 23 else 0))
        out.putdata(result)
        assert out.getchannel('A').getbbox() is not None
        stream = BytesIO()
        out.save(stream, format='PNG', compress_level=9)
        return stream.getvalue()
