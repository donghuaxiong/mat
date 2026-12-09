"""Build synthetic QA samples; requires Pillow. No personal photos."""
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont
from PIL.TiffImagePlugin import IFDRational
import math

base = Path(__file__).resolve().parents[1] / 'test_fixtures'
base.mkdir(exist_ok=True)
w,h=720,480
im=Image.new('RGB',(w,h))
pixels=im.load()
for y in range(h):
  for x in range(w):
    t=y/h
    c=round(24*math.exp(-(((x-502)/165)**2+((y-165)/96)**2)))
    pixels[x,y]=(round(112+108*t+c),round(130+48*t+c),round(156+6*t-c))
d=ImageDraw.Draw(im)
d.ellipse((481,147,528,194), fill=(255,219,154))
d.polygon([(0,275),(0,120),(66,138),(145,200),(205,171),(270,213),(343,252),(391,235),(450,264),(519,249),(615,198),(720,221),(720,280)],fill=(88,95,120))
d.polygon([(0,285),(0,198),(92,224),(155,249),(217,230),(279,265),(355,277),(517,278),(579,257),(658,213),(720,247),(720,291)],fill=(44,66,80))
d.rectangle((0,285,720,480), fill=(48,75,80))
for y in range(292,470,4):
  spread=12+(y-291)//3
  for i in range(3):
    xx=503+round(math.sin(y*.123+i*3)*spread)
    dd=round((y-285)*.045)+5
    d.line((xx-dd,y,xx+dd,y),fill=(126-(y-290)//3,112-(y-290)//4,104-(y-290)//4))
d.line((427,385,427,345), fill=(201,183,141))
d.polygon([(426,347),(415,375),(425,375)],fill=(239,222,184))
d.polygon([(414,383),(443,383),(437,388),(420,388)],fill=(23,41,43))
e=Image.Exif()
for k,v in {271:'NIKON',272:'D5500',274:1,306:'2026:12:02 08:01:01'}.items(): e[k]=v
e[34665]={33434:IFDRational(1,250),33437:IFDRational(4,1),34855:200,36867:'2026:12:02 08:01:01',37386:IFDRational(35,1),42036:'AF-S DX 35mm'}
e[34853]={1:'N',2:(IFDRational(10),IFDRational(20),IFDRational(0)),3:'E',4:(IFDRational(20),IFDRational(10),IFDRational(0))}
im.save(base/'lake-exif.jpg',quality=93,exif=e)
qa=Image.new('RGB',(480,320),'white')
q=ImageDraw.Draw(qa); q.rectangle((0,0,239,159),fill='#d92636'); q.rectangle((240,0,479,159),fill='#15a66c'); q.rectangle((0,160,239,319),fill='#1754dd'); q.rectangle((240,160,479,319),fill='#ecbc25')
e[274]=6; e[272]='TEST ROTATE'
qa.save(base/'orientation-6.jpg',quality=94,exif=e)
blank=im.resize((390,390)); blank.save(base/'without-exif.png', optimize=True)
logo=Image.new('RGBA',(128,96))
mark=ImageDraw.Draw(logo)
mark.ellipse((14,8,94,88),outline='#eadbb5',width=6)
mark.line([(29,66),(49,36),(58,50),(65,41),(83,66)],fill='#eadbb5',width=6,joint='curve')
logo.save(base/'signature.png',optimize=True)
(base/'broken.jpg').write_bytes(b'invalid test photo\n')
