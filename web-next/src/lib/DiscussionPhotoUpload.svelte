<script lang="ts">
 import {compressPhoto} from '#lib/client/photo.ts';
 let {kind,id,disabled=false}:{kind:'post'|'comment';id:string;disabled?:boolean}=$props();
 let file:File|null=$state(null),busy=$state(false),message=$state('');
 async function upload(){
  if(!file||busy||disabled)return;busy=true;message='';
  try{
   const photo=await compressPhoto(file);
   const r=await fetch('/media/'+(kind==='comment'?'comment':'photo')+'/'+id,{method:'PUT',headers:{'content-type':'image/webp'},body:photo,credentials:'same-origin'});
   if(r.status!==200&&r.status!==201)throw Error(r.status===409?'Postingan sudah memiliki foto lain.':r.status===428?'Setujui ketentuan layanan saat mengirim postingan atau komentar dahulu.':'Foto belum terkonfirmasi. Periksa sebelum mencoba lagi.');
   location.reload();
  }catch(e){message=e instanceof Error?e.message:'Foto belum tersimpan.';}finally{busy=false;}
 }
</script>
 <label>Tambahkan foto<input type="file" accept="image/jpeg,image/png,image/webp" onchange={e=>file=e.currentTarget.files?.[0]??null} disabled={disabled||busy}/></label>
 <button type="button" class="secondary compact" onclick={upload} disabled={!file||busy||disabled}>{busy?'Menyiapkan foto…':'Unggah foto'}</button>
 {#if message}<p class="notice" role="alert">{message}</p>{/if}
