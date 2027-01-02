<script lang="ts">
 import {compressPhoto} from '#lib/client/photo.ts';
 let {id,kind,disabled=false}:{id:string;kind:'avatar'|'banner';disabled?:boolean}=$props();
 let compressed:Blob|null=$state(null),preview=$state(''),busy=$state(false),message=$state(''),terms=$state(false),seq=0;
 let title=$derived(kind==='avatar'?'foto profil':'banner');
 let limits=$derived(kind==='avatar'?{maxWidth:512,maxHeight:512,targetBytes:50_000,minLongEdge:256}:{maxWidth:1500,maxHeight:500,targetBytes:150_000,minLongEdge:500});
 async function select(file:File|undefined){
  const turn=++seq,owner=id,target=kind;compressed=null;preview='';message='';if(!file)return;busy=true;
  try{
   const photo=await compressPhoto(file,limits);
   const data=await new Promise<string>((resolve,reject)=>{const reader=new FileReader();reader.onload=()=>resolve(String(reader.result));reader.onerror=reject;reader.readAsDataURL(photo);});
   if(turn!==seq||id!==owner||kind!==target)return;compressed=photo;preview=data;
  }catch(e){if(turn===seq)message=e instanceof Error?e.message:'Foto belum dapat diproses.';}finally{if(turn===seq)busy=false;}
 }
 async function save(){
  if(!compressed||busy||disabled)return;busy=true;message='';
  try{
   const r=await fetch('/media/profile/'+id+'/'+kind+(terms?'?terms=yes':''),{method:'PUT',headers:{'content-type':'image/webp'},body:compressed,credentials:'same-origin'});
   if(r.status!==204)throw Error(r.status===428?'Setujui ketentuan layanan terlebih dahulu.':r.status===409?'Foto belum terkonfirmasi. Periksa izin, kuota dan foto yang tampil sebelum mencoba lagi.':'Foto belum terkonfirmasi. Periksa kembali profil.');
   location.reload();
  }catch(e){message=e instanceof Error?e.message:'Foto belum tersimpan.';}finally{busy=false;}
 }
</script>
<details class="profile-photo-editor">
 <summary>{kind==='avatar'?'Edit foto profil':'Edit banner'}</summary>
 <label>Pilih {title}<input type="file" accept="image/jpeg,image/png,image/webp" onchange={e=>select(e.currentTarget.files?.[0])} disabled={disabled||busy}/></label>
 {#if preview}<div class="photo-preview"><img src={preview} alt={'Pratinjau '+title}/><small>Pratinjau · {Math.ceil((compressed?.size||0)/1024)} KB</small></div>{/if}
 {#if compressed}<label class="check-label"><input type="checkbox" bind:checked={terms}/> Saya setuju dengan <a href="https://famedia.web.id/ketentuan/" target="_blank" rel="noreferrer">ketentuan layanan</a> (jika belum).</label>{/if}
 <button type="button" class="secondary compact" onclick={save} disabled={disabled||busy||!compressed}>{busy?'Memproses…':'Simpan '+title}</button>
 {#if message}<p class="notice" role="alert">{message}</p>{/if}
</details>
