"""Compile verified R1 materials for the SwiftUI preview only."""
from pathlib import Path
from PIL import Image
import base64,sys,json,hashlib,zipfile,io,math
z=zipfile.ZipFile('docs/ios-r1/Yujian_iOS_R1_Kit.zip')
rows=json.loads(z.read('R1/contracts/assets.json'))
names='lake aqua shutter brand_wordmark brand_stroke dawn_title calm qing gui'.split()
out=Path(sys.argv[1])
with out.open('w') as f:
 def emit(s): print(s,file=f)
 emit('enum TextureBank {')
 effects=[]
 for name in names:
  row=next(r for r in rows if Path(r['path']).stem==name)
  raw=z.read('R1/'+row['path'])
  assert hashlib.sha256(raw).hexdigest()==row['sha256']
  im=Image.open(io.BytesIO(raw))
  fish=name in ('qing','gui')
  if fish: im=im.crop((0,0,640,773))
  target={"lake":205,"aqua":176,"dawn_title":184,"qing":132,"gui":132,"calm":180}.get(name)
  if name=="shutter": target=94
  if target: im=im.resize((target,round(im.height*target/im.width)),Image.Resampling.LANCZOS)
  w,h=im.size
  proxy=im.copy()
  proxy.thumbnail((88,182),Image.Resampling.LANCZOS)
  pw,ph=proxy.size
  buffer=io.BytesIO()
  proxy.save(buffer,format="PNG")
  emit(f' static let lab{name}=Sheet({pw},{ph},[Tile(0,0,{pw},{ph},0,0,{pw},{ph},"'+base64.b64encode(buffer.getvalue()).decode()+'")])')
  # Keep source dimensions and alpha assets. Indexed PNG bounds cold Wasm decode work.
  display=im.convert("RGB").quantize(colors=256,dither=0) if name in ("lake","aqua","qing","gui") else im
  nx,ny=1,1
  tiles=[]
  for y in range(ny):
   for x in range(nx):
    box=(x*w//nx,y*h//ny,(x+1)*w//nx,(y+1)*h//ny)
    edge=(max(0,box[0]-2),max(0,box[1]-2),min(w,box[2]+2),min(h,box[3]+2))
    buf=io.BytesIO()
    display.crop(edge).save(buf,format='PNG')
    assert Image.open(buf).convert('RGBA').tobytes()==display.crop(edge).convert('RGBA').tobytes()
    tiles.append('Tile('+','.join(map(str,box+edge))+',"'+base64.b64encode(buf.getvalue()).decode()+'")')
  print(name,w,h,len(tiles),row['sha256'])
  emit(' static let '+name+'=Sheet('+str(w)+','+str(h)+',['+',\n'.join(tiles)+'])')
  if fish or name in ('lake','aqua','calm'):
   size=(54,65) if fish else ((56,124) if name!='calm' else (70,36))
   q=im.convert('RGB').resize(size).quantize(60,dither=0)
   pal=q.getpalette()
   b=bytearray()
   for i in range(256):b.extend((pal[3*i:3*i+3] or [0]*3)+[255])
   b.extend(q.tobytes())
   if fish:b.extend(Image.open(io.BytesIO(z.read('R1/tests/'+name+'Mask.png'))).getchannel('A').crop((0,0,640,773)).resize(size).tobytes())
   effects.append(name)
   emit(' static let fx'+name+'=Raster(%d,%d,"%s",%s)'%(*size,base64.b64encode(b).decode(),str(fish).lower()))
 for fn,typ,prefix,items,default in [('get','Sheet','',names,'shutter'),('lab','Sheet','lab',names,'labshutter'),('fx','Raster','fx',effects,'fxcalm')]:
  emit(' static func '+fn+'(_ name:String)->'+typ+' { switch name {')
  for name in items:emit(' case "'+name+'":return '+prefix+name)
  emit(' default:return '+default+' } }')
 emit('}')
