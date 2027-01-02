<script lang="ts">
 import {compressPhoto} from '#lib/client/photo.ts';
 import type {Kind} from '#lib/bulletin.ts';
 let {kind,id,previous,disabled}:{kind:Kind;id:string;previous:string|null;disabled:boolean}=$props();
 let busy=$state(false),message=$state(''),file:File|null=$state(null);
 async function upload(){
  if(!file||busy||disabled)return;
  busy=true;message='';
  try{
   const photo=await compressPhoto(file);
   const res=await fetch('/media/bulletin/'+kind+'/'+id+'?previous='+encodeURIComponent(previous||''),{method:'PUT',headers:{'Content-Type':'image/webp'},body:photo,credentials:'same-origin'});
   if(res.status===428)throw Error('Simpan teks dan setujui ketentuan layanan terlebih dahulu.');
   if(res.status!==201)throw Error(res.status===409?'Foto sudah berubah. Muat ulang sebelum mencoba lagi.':'Perubahan gambar belum terkonfirmasi. Periksa foto sebelum mengirim ulang.');
   location.reload();
  }catch(e){message=e instanceof Error?e.message:'Foto belum tersimpan.';}
  finally{busy=false;}
 }
</script>
<div class="bulletin-upload">
 <label>Foto (JPG, PNG, WebP)<input type="file" accept="image/jpeg,image/png,image/webp" onchange={e=>file=e.currentTarget.files?.[0]??null} disabled={disabled||busy}/></label>
 <button type="button" class="secondary compact" onclick={upload} disabled={!file||busy||disabled}>{busy?'Menyiapkan foto…':previous?'Ganti foto':'Unggah foto'}</button>
 {#if message}<p role="alert" class="notice">{message}</p>{/if}
</div>
