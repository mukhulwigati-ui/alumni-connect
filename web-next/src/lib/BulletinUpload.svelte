<script lang="ts">
 import type {Kind} from '#lib/bulletin.ts';
 let {kind,id,previous,disabled}:{kind:Kind;id:string;previous:string|null;disabled:boolean}=$props();
 let busy=$state(false),message=$state(''),file:File|null=$state(null);
 async function upload(){
  if(!file||busy||disabled)return;
  busy=true;message='';
  let bitmap:ImageBitmap|null=null;
  try{
   if(!['image/jpeg','image/png','image/webp'].includes(file.type)||file.size>16*1024*1024)throw Error('Pilih foto JPG, PNG atau WebP maksimal 16 MB.');
   bitmap=await createImageBitmap(file,{imageOrientation:'from-image'});
   if(bitmap.width*bitmap.height>40_000_000)throw Error('Ukuran gambar terlalu besar.');
   const scale=Math.min(1,1440/Math.max(bitmap.width,bitmap.height)),canvas=document.createElement('canvas');
   canvas.width=Math.max(1,Math.round(bitmap.width*scale));canvas.height=Math.max(1,Math.round(bitmap.height*scale));
   const ctx=canvas.getContext('2d');if(!ctx)throw Error('Pemrosesan gambar tidak tersedia.');
   ctx.drawImage(bitmap,0,0,canvas.width,canvas.height);
   let photo:Blob|null=null;
   // Keep the browser payload below the local adapter's default body cap.
   // If a detailed image needs it, reduce dimensions proportionally, not crop.
   for(let attempt=0;attempt<3;attempt++){
    for(const quality of [0.84,0.72,0.60]){
     photo=await new Promise<Blob|null>(resolve=>canvas.toBlob(resolve,'image/webp',quality));
     if(photo?.type==='image/webp'&&photo.size<=400*1024)break;
    }
    if(photo?.type==='image/webp'&&photo.size<=400*1024)break;
    if(Math.max(canvas.width,canvas.height)<=720)break;
    const next=Math.max(720,Math.round(Math.max(canvas.width,canvas.height)*0.8))/Math.max(canvas.width,canvas.height);
    canvas.width=Math.max(1,Math.round(canvas.width*next));canvas.height=Math.max(1,Math.round(canvas.height*next));
    const nextCtx=canvas.getContext('2d');if(!nextCtx)throw Error('Pemrosesan gambar tidak tersedia.');
    nextCtx.drawImage(bitmap,0,0,canvas.width,canvas.height);
   }
   if(!photo||photo.type!=='image/webp'||photo.size>400*1024)throw Error('Foto belum dapat dikompres. Pilih gambar lebih kecil.');
   const res=await fetch('/media/bulletin/'+kind+'/'+id+'?previous='+encodeURIComponent(previous||''),{method:'PUT',headers:{'Content-Type':'image/webp'},body:photo,credentials:'same-origin'});
   if(res.status===428)throw Error('Simpan teks dan setujui ketentuan layanan terlebih dahulu.');
   if(res.status!==201)throw Error(res.status===409?'Foto sudah berubah. Muat ulang sebelum mencoba lagi.':'Perubahan gambar belum terkonfirmasi. Periksa foto sebelum mengirim ulang.');
   location.reload();
  }catch(e){message=e instanceof Error?e.message:'Foto belum tersimpan.';}
  finally{bitmap?.close();busy=false;}
 }
</script>
<div class="bulletin-upload">
 <label>Foto (JPG, PNG, WebP)<input type="file" accept="image/jpeg,image/png,image/webp" onchange={e=>file=e.currentTarget.files?.[0]??null} disabled={disabled||busy}/></label>
 <button type="button" class="secondary compact" onclick={upload} disabled={!file||busy||disabled}>{busy?'Menyiapkan foto…':previous?'Ganti foto':'Unggah foto'}</button>
 {#if message}<p role="alert" class="notice">{message}</p>{/if}
</div>
