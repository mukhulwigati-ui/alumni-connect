<script lang="ts">
 import {tick,onDestroy} from 'svelte';
 import {mentionSearchTerm,validMentionHandle,insertMention} from '#lib/mention.ts';
 type Result={name:string;handle:string};
 let {id,label,value='',rows=2,maxlength=4000,placeholder='',required=false,disabled=false}:{id?:string;label:string;value?:string;rows?:number;maxlength?:number;placeholder?:string;required?:boolean;disabled?:boolean}=$props();
 const generatedId=$props.id();
 let editor:HTMLTextAreaElement;
 let queryInput=$state<HTMLInputElement>();
 let opened=$state(false),term=$state(''),results=$state<Result[]>([]),busy=$state(false),notice=$state('');
 let snapshot='',start=0,end=0;
 let pending:AbortController|undefined;
 function close(){
  pending?.abort();pending=undefined;opened=false;busy=false;results=[];notice='';term='';
 }
 onDestroy(()=>pending?.abort());
 async function open(){
  if(disabled)return;
  snapshot=editor.value;start=editor.selectionStart;end=editor.selectionEnd;
  opened=true;notice='';await tick();queryInput?.focus();
 }
 async function search(){
  const q=mentionSearchTerm(term);
  pending?.abort();results=[];notice='';
  if(!q){notice='Masukkan minimal dua karakter nama atau username.';return;}
  const request=new AbortController();pending=request;busy=true;
  try{
   const r=await fetch('/api/mentions?'+new URLSearchParams({q}),{signal:request.signal,cache:'no-store',credentials:'same-origin'});
   const body=await r.json();
   if(request.signal.aborted||pending!==request||!opened)return;
   if(!r.ok||!Array.isArray(body.rows)||body.rows.length>20){notice=typeof body.error==='string'?body.error:'Pencarian belum berhasil.';return;}
   results=body.rows.filter((n:Result)=>validMentionHandle(n.handle)&&typeof n.name==='string');
   if(!results.length)notice='Alumni tidak ditemukan.';
  }catch{if(!request.signal.aborted)notice='Pencarian belum berhasil. Coba lagi.';}
  finally{if(pending===request){pending=undefined;busy=false;}}
 }
 function changed(){
  pending?.abort();pending=undefined;busy=false;results=[];notice='';
 }
 async function choose(handle:string){
  if(editor.value!==snapshot){notice='Teks telah berubah. Buka kembali pilihan alumni.';return;}
  const inserted=insertMention(snapshot,start,end,handle,maxlength);
  if(!inserted){notice='Mention melebihi batas karakter.';return;}
  editor.value=inserted.value;editor.dispatchEvent(new Event('input',{bubbles:true}));
  close();await tick();editor.focus();editor.setSelectionRange(inserted.caret,inserted.caret);
 }
</script>
<div class="mention-editor">
 <label for={id||generatedId}>{label}</label>
 <textarea bind:this={editor} id={id||generatedId} name="body" {rows} {maxlength} {placeholder} {required} {disabled} {value}></textarea>
 <button type="button" class="secondary compact mention-open" onclick={open} {disabled} aria-expanded={opened}>@ Sebut alumni</button>
 {#if opened}
 <div class="mention-picker">
 <label for={generatedId+'-query'}>Nama atau username</label>
 <div class="mention-controls"><input bind:this={queryInput} id={generatedId+'-query'} bind:value={term} oninput={changed} onkeydown={e=>{if(e.key==='Enter'){e.preventDefault();search();}}} maxlength="41" placeholder="Cari alumni" autocomplete="off"/><button class="secondary compact" type="button" onclick={search} disabled={busy}>Cari</button></div>
 {#if busy}<p class="small muted" role="status">Mencari…</p>{/if}{#if notice}<p class="small muted" role="status">{notice}</p>{/if}
 {#each results as r (r.handle)}<button class="mention-result" type="button" onclick={()=>choose(r.handle)}><strong>{r.name}</strong><span>@{r.handle}</span></button>{/each}
 <button type="button" class="secondary compact" onclick={close}>Batal</button>
 </div>
 {/if}
</div>
<style>
 .mention-editor{display:flex;flex-direction:column;gap:6px}.mention-open{align-self:flex-start}.mention-picker{border:1px solid #c8ddd3;border-radius:9px;background:#fff;padding:10px;display:flex;flex-direction:column;gap:7px;max-width:100%}.mention-controls{display:flex;gap:6px;min-width:0}.mention-controls input{flex:1;min-width:0}.mention-result{display:flex;flex-direction:column;text-align:left;gap:3px;border:0;border-bottom:1px solid #e3ece7;background:white;padding:8px;color:#153f30;font:inherit}.mention-result span{font-size:.84rem;color:#60736a}.mention-result:hover,.mention-result:focus-visible{background:#eef8f1}
</style>
