import { ImageMagick, initializeImageMagick, MagickFormat } from 'npm:@imagemagick/magick-wasm@0.0.37'
const wasm = await Deno.readFile(new URL('magick.wasm', import.meta.resolve('npm:@imagemagick/magick-wasm@0.0.37')))
await initializeImageMagick(wasm)

// The only source is the existing quota-checked, revocable public photo endpoint.
// Never accept an uploaded body, a caller-provided origin or redirects.
Deno.serve(async req => {
  const id = new URL(req.url).pathname.split('/').pop()
  if (!id || !/^[a-f0-9]{8}-(?:[a-f0-9]{4}-){3}[a-f0-9]{12}\.jpg$/.test(id) ||
      !['GET','HEAD'].includes(req.method)) return new Response(null,{status:404})
  try {
    const source = await fetch('https://fam-media-api.mukhulwigati.workers.dev/share-media/' + id.slice(0,-4), {
      redirect:'error', signal:AbortSignal.timeout(5500)
    })
    if (source.status !== 200 || !['image/webp','image/jpeg','image/png'].includes(source.headers.get('content-type') ?? '') ||
        Number(source.headers.get('content-length')) > 2097152) return new Response(null,{status:404})
    const bytes = new Uint8Array(await source.arrayBuffer())
    if (bytes.length > 2097152) return new Response(null,{status:413})
    const jpeg = ImageMagick.read(bytes, img => {
      const scale = Math.min(1, 640 / Math.max(img.width,img.height))
      if (scale < 1) img.resize(Math.max(1,Math.round(img.width*scale)),Math.max(1,Math.round(img.height*scale)))
      img.strip()
      img.quality = 74
      return img.write(MagickFormat.Jpeg, data => new Uint8Array(data))
    })
    return new Response(req.method === 'HEAD' ? null : jpeg, {headers:{
      'Content-Type':'image/jpeg','Content-Length':String(jpeg.length),
      'Cache-Control':'private, no-store','X-Robots-Tag':'noindex','X-Content-Type-Options':'nosniff'
    }})
  } catch { return new Response(null,{status:503}) }
})
