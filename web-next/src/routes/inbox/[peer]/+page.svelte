<script lang="ts">
 import MobileNav from '#lib/MobileNav.svelte';
 import MemberPhoto from '#lib/MemberPhoto.svelte';
 let {data,form}=$props();
 let body=$state('');
 let acknowledged=$state('');
 let marked=$state(false);
 const emojiOnly=(v:string)=>/\p{Extended_Pictographic}/u.test(v)&&/^[\p{Extended_Pictographic}\p{Emoji_Modifier}\uFE0F\u200D\s]+$/u.test(v);
 $effect(()=>{data.peer;data.operation;body=form&&'draft' in form&&form.draft?form.draft.body:'';});
 async function acknowledge(peer:string,through:number){
  const key=peer+':'+through;if(acknowledged===key)return;
  acknowledged=key;marked=false;
  try{const r=await fetch('/inbox/'+peer+'/read',{method:'POST',headers:{'content-type':'application/x-www-form-urlencoded'},body:new URLSearchParams({through:String(through)}),cache:'no-store'});if(acknowledged===key)marked=r.status===204;}
  catch{/* No polling or automatic retry. User may reload if needed. */}
 }
 $effect(()=>{
  const through=data.readThrough,peer=data.peer;
  if(!through)return;
  const run=()=>{if(document.visibilityState==='visible')void acknowledge(peer,through);};
  run();document.addEventListener('visibilitychange',run);
  return()=>document.removeEventListener('visibilitychange',run);
 });
</script>
<svelte:head><title>Obrolan privat | FAMEDIA</title><meta name="robots" content="noindex,nofollow,noarchive,nosnippet"/></svelte:head>
<MobileNav/>
<header class="topbar"><a href="/inbox">‹ Obrolan</a><a href="/feed">Beranda</a></header>
<main class="feed-shell"><section class="timeline discussion chat-room">
 <header class="room-header"><MemberPhoto id={data.peer} kind="avatar" label={data.name} available={data.hasAvatar}/><div><a href={'/profile/'+data.peer}><strong>{data.name}</strong></a><p class="muted small">Pesan pribadi · hanya teks dan emoji</p></div><a href={'/inbox/'+data.peer} class="small">Perbarui</a></header>
 {#if form?.message&&!(form&&'draft' in form&&form.draft)}<p role="status" class="notice">{form.message}</p>{/if}
 {#if data.more}<a class="secondary compact" href={'?before='+data.more}>Pesan lebih lama</a>{/if}
 {#if data.before}<a class="small" href={'/inbox/'+data.peer}>Kembali ke pesan terbaru</a>{/if}
 <div class="chat-messages" aria-label="Isi obrolan">
 {#each data.messages as message (message.id)}
 <article class={['message',message.own?'own':'other']} data-id={message.id}>
  <div class={['message-bubble',message.deleted_for_all&&'deleted',emojiOnly(message.body)&&'emoji-only']}><p>{message.body}</p><time datetime={message.created_at}>{new Date(message.created_at).toLocaleString('id-ID',{hour:'2-digit',minute:'2-digit',day:'numeric',month:'short',timeZone:'Asia/Jakarta'})}</time></div>
  <details class="message-tools"><summary>Opsi pesan</summary>
   <form method="POST" action="?/remove"><input type="hidden" name="mid" value={message.id}/><input type="hidden" name="scope" value="self"/><label class="check-label"><input type="checkbox" name="confirm" value="yes" required/> Konfirmasi</label><button class="secondary compact">Hapus untuk saya</button></form>
   {#if message.own&&!message.deleted_for_all}<form method="POST" action="?/remove"><input type="hidden" name="mid" value={message.id}/><input type="hidden" name="scope" value="all"/><label class="check-label"><input type="checkbox" name="confirm" value="yes" required/> Konfirmasi</label><button class="secondary compact">Hapus untuk semua</button></form>{/if}
   {#if !message.own&&!message.deleted_for_all}<form method="POST" action="?/report"><input type="hidden" name="mid" value={message.id}/><label class="small">Alasan laporan<textarea name="reason" minlength="8" maxlength="500" rows="2" required></textarea></label><button class="secondary compact">Laporkan pesan</button></form>{/if}
  </details>
 </article>
 {:else}<p class="muted">Belum ada pesan. Sapa teman alumni.</p>{/each}
 </div>
 {#if data.readThrough}<p class="small muted">{marked?'Pesan ditandai dibaca.':'Tandai pesan dibaca saat percakapan dibuka.'}</p>{/if}
 {#if data.quota<3&&!data.before}
 <form class="chat-compose" method="POST" action="?/send">
  <input type="hidden" name="operation" value={form&&'draft' in form&&form.draft?form.draft.operation:data.operation}/>
  <label for="chat-body">Pesan</label><textarea id="chat-body" name="body" rows="2" maxlength="2000" required bind:value={body} placeholder="Tulis pesan…"></textarea>
  <div class="emoji-picker" aria-label="Emoji">{#each ['😊','👍','❤️','🙏','😂','🤝','🎉'] as emoji}<button type="button" onclick={()=>{if(body.length+emoji.length<=2000)body+=emoji;}}>{emoji}</button>{/each}</div>
  {#if form&&'needsTerms' in form&&form.needsTerms}<label class="check-label"><input type="checkbox" name="terms" value="yes" required/> Saya menyetujui <a href="https://famedia.web.id/ketentuan/" target="_blank" rel="noreferrer">ketentuan layanan</a>.</label>{/if}
  {#if form&&'draft' in form&&form.draft}<p role="alert" class="notice">{form.message}</p>{/if}
  <button type="submit" class="primary compact">Kirim (uji)</button>
 </form>
 {:else if data.quota>=3}<p class="notice">Pengiriman pesan dibatasi sementara untuk menjaga kuota.</p>{/if}
 <details class="block-tools"><summary>Pengaturan percakapan</summary><form method="POST" action="?/block"><label class="check-label"><input type="checkbox" name="confirm" value="yes" required/> Blokir teman ini dan sembunyikan percakapan.</label><button class="secondary compact">Blokir</button></form></details>
 </section></main>
