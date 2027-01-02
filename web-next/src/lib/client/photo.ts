export async function compressPhoto(file:File, options:{maxWidth?:number;maxHeight?:number;targetBytes?:number;minLongEdge?:number}={}):Promise<Blob>{
 let bitmap:ImageBitmap|null=null;
 try{
   if(!['image/jpeg','image/png','image/webp'].includes(file.type)||file.size>16*1024*1024)throw Error('Pilih foto JPG, PNG atau WebP maksimal 16 MB.');
   bitmap=await createImageBitmap(file,{imageOrientation:'from-image'});
   if(bitmap.width*bitmap.height>40_000_000)throw Error('Ukuran gambar terlalu besar.');
   const target=options.targetBytes??400*1024,minLong=options.minLongEdge??720;
   const scale=Math.min(1,(options.maxWidth??1440)/bitmap.width,(options.maxHeight??1440)/bitmap.height),canvas=document.createElement('canvas');
   canvas.width=Math.max(1,Math.round(bitmap.width*scale));canvas.height=Math.max(1,Math.round(bitmap.height*scale));
   const ctx=canvas.getContext('2d');if(!ctx)throw Error('Pemrosesan gambar tidak tersedia.');
   ctx.drawImage(bitmap,0,0,canvas.width,canvas.height);
   let photo:Blob|null=null;
   // Keep the browser payload below the local adapter's default body cap.
   // If a detailed image needs it, reduce dimensions proportionally, not crop.
   for(let attempt=0;attempt<3;attempt++){
    for(const quality of [0.84,0.72,0.60]){
     photo=await new Promise<Blob|null>(resolve=>canvas.toBlob(resolve,'image/webp',quality));
     if(photo?.type==='image/webp'&&photo.size<=target)break;
    }
    if(photo?.type==='image/webp'&&photo.size<=target)break;
    if(Math.max(canvas.width,canvas.height)<=minLong)break;
    const next=Math.max(minLong,Math.round(Math.max(canvas.width,canvas.height)*0.8))/Math.max(canvas.width,canvas.height);
    canvas.width=Math.max(1,Math.round(canvas.width*next));canvas.height=Math.max(1,Math.round(canvas.height*next));
    const nextCtx=canvas.getContext('2d');if(!nextCtx)throw Error('Pemrosesan gambar tidak tersedia.');
    nextCtx.drawImage(bitmap,0,0,canvas.width,canvas.height);
   }
   if(!photo||photo.type!=='image/webp'||photo.size>target)throw Error('Foto belum dapat dikompres. Pilih gambar lebih kecil.');
   return photo;

 }finally{bitmap?.close();}
}
