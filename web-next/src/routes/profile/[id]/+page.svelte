<script lang="ts">
 import MobileNav from '#lib/MobileNav.svelte';
 import LinkedText from '#lib/LinkedText.svelte';
 import LinkCard from '#lib/LinkCard.svelte';
 import YoutubeAttachment from '#lib/YoutubeAttachment.svelte';
 import PollCard from '#lib/PollCard.svelte';
 import OriginalCard from '#lib/OriginalCard.svelte';
 import ImpressionTracker from '#lib/ImpressionTracker.svelte';
 import InlineDiscussion from '#lib/InlineDiscussion.svelte';
 import ProfilePhotoEditor from '#lib/ProfilePhotoEditor.svelte';
 import MemberPhoto from '#lib/MemberPhoto.svelte';
 import {parsePromotion,promotionPrefix} from '#lib/promotion.ts';
 import PromotionCard from '#lib/PromotionCard.svelte';
 import PrivatePhoto from '#lib/PrivatePhoto.svelte';
 let postCounts=$state<Record<string,number>>({});
 let {data,form}=$props();
 type Post=(typeof data.posts)[number];
 let p=$derived(data.profile);
 let draft=$derived((form&&'draft' in form&&form.draft?form.draft:p) as Record<string,unknown>);
 const val=(v:unknown)=>v==null?'':String(v);
 function discussionUrl(id:string){return '?'+new URLSearchParams({tab:data.tab,page:String(data.page),discussion:id});}
 let inlineAction=$derived(data.discussion?'?/inlineComment&'+new URLSearchParams({tab:data.tab,page:String(data.page),discussion:data.discussion.id}):'');
 function pageUrl(page:number){return '?'+new URLSearchParams({tab:data.tab,page:String(page)});}
</script>
<svelte:head><title>Profil alumni | FAMEDIA</title><meta name="robots" content="noindex,nofollow,noarchive,nosnippet"/></svelte:head>
<MobileNav/>
<header class="topbar"><a href="/feed" class="brand"><img src="/img/fam.png" width="48" height="48" alt="FAM"/> FAMEDIA</a><a href="/directory">Teman Alumni</a></header>
<main class="feed-shell"><section class="timeline discussion profile-shell">
 <div class="profile-hero"><MemberPhoto id={p.user_id} kind="banner" label={p.display_name} available={data.hasBanner}/><div class="profile-avatar"><MemberPhoto id={p.user_id} kind="avatar" label={p.display_name} available={data.hasAvatar} large/></div></div>
 {#if data.own}<div class="photo-controls"><ProfilePhotoEditor id={p.user_id} kind="avatar" disabled={data.quota>=3}/><ProfilePhotoEditor id={p.user_id} kind="banner" disabled={data.quota>=3}/></div>{/if}
 <div class="profile-details"><h1>{p.display_name}</h1>{#if data.role}<span class="role-badge">{data.role}</span>{/if}<p class="muted">@{p.mention_handle||'alumni'}{p.nickname?' · '+p.nickname:''}</p>
 {#if p.bio}<p class="post-body">{p.bio}</p>{/if}
 <p class="muted small">{[p.city,p.profession,p.cohort_number?'Angkatan '+p.cohort_number:null,p.graduation_year?'Lulus '+p.graduation_year:null].filter(Boolean).join(' · ')}</p>
 {#if p.whatsapp_number}<p class="small">WhatsApp (khusus anggota): {p.whatsapp_number}</p>{/if}
 {#if !data.own}{#if data.muted}<p class="small muted">Alumni ini dibisukan. <a href="/inbox/preferences">Batalkan mute di preferensi</a>.</p>{:else}<a class="secondary compact" href={"/inbox/"+p.user_id}>Kirim pesan</a>{/if}
 <details open={Boolean(form&&'safetyError' in form&&form.safetyError)}><summary>Kontrol interaksi</summary>
 <div class="safety-controls">
 <form method="POST" action="?/safety"><input type="hidden" name="kind" value="mute"/><label class="check-label"><input type="checkbox" name="confirm" value="yes" required/> Sembunyikan postingan, notifikasi, dan obrolan alumni ini dari Anda. Profil tetap dapat dibuka.</label><button class="secondary compact">Mute alumni</button></form>
 <form method="POST" action="?/safety"><input type="hidden" name="kind" value="block"/><label class="check-label"><input type="checkbox" name="confirm" value="yes" required/> Blokir interaksi dan sembunyikan akun ini bagi kedua pihak.</label><button class="secondary compact">Blokir alumni</button></form>
 <form method="POST" action="?/safety"><input type="hidden" name="kind" value="report"/><label>Alasan laporan profil<textarea name="reason" minlength="8" maxlength="500" required rows="3"></textarea></label><label class="check-label"><input type="checkbox" name="confirm" value="yes" required/> Kirim alasan ini hanya ke pengelola FAM.</label><button class="secondary compact">Laporkan profil</button></form>
 </div></details>{/if}
 {#if data.own}<p><a class="secondary compact" href="/inbox/preferences">Kelola blokir dan mute</a> <a class="secondary compact" href={'/profile/'+p.user_id+'/password'}>Ubah kata sandi</a></p>{/if}
 {#if data.own&&data.role}<p><a class="secondary compact" href="/admin">Pusat Pengelolaan FAM</a></p>{/if}
 {#if data.own}<details open={Boolean(form&&'editError' in form&&form.editError)}><summary>Edit profil</summary>
  <form class="profile-edit" method="POST" action="?/edit">
   <label>Nama lengkap<input name="display_name" value={val(draft.display_name)} required minlength="2" maxlength="100"/></label>
   <label>Nama panggilan<input name="nickname" value={val(draft.nickname)} maxlength="80"/></label>
   <label>Username<input name="mention_handle" value={val(draft.mention_handle)} required minlength="3" maxlength="30" pattern={"[a-z0-9_]{3,30}"}/></label>
   <label>Bio<textarea name="bio" rows="2" maxlength="160" value={val(draft.bio)}></textarea></label>
   <label>Domisili<input name="city" value={val(draft.city)} maxlength="100"/></label>
   <label>Profesi<input name="profession" value={val(draft.profession)} maxlength="100"/></label>
   <label>Angkatan<input name="cohort_number" type="number" min="1" max="999" value={val(draft.cohort_number)}/></label>
   <label>Tahun kelulusan<input name="graduation_year" type="number" min="1900" max={new Date().getFullYear()} value={val(draft.graduation_year)}/></label>
   <label>Jenis kelamin<select name="gender" value={val(draft.gender)}><option value="">Tidak dicantumkan</option><option value="male">Laki-laki</option><option value="female">Perempuan</option><option value="other">Lainnya</option></select></label>
   <label>WhatsApp (opsional, khusus alumni terverifikasi)<input name="whatsapp_number" type="tel" value={val(draft.whatsapp_number)} maxlength="32"/></label>
   {#if form&&'needsTerms' in form&&form.needsTerms}<label class="check-label"><input type="checkbox" name="terms" value="yes" required/> Saya menyetujui <a href="https://famedia.web.id/ketentuan/" target="_blank" rel="noreferrer">ketentuan layanan</a>.</label>{/if}
   {#if form&&'editError' in form&&form.editError}<p class="notice" role="alert">{form.message}</p>{/if}
   <button class="primary compact">Simpan profil (uji)</button>
  </form></details>{/if}</div>
 {#if form?.message&&!(form&&'editError' in form&&form.editError)}<p class="notice" role="alert">{form.message}</p>{/if}
 <nav class="profile-tabs">{#each [['posts','Postingan'],['media','Media'],['reposts','Repost']] as t}<a aria-current={data.tab===t[0]?'page':undefined} href={'?tab='+t[0]}>{t[1]}</a>{/each}</nav>
 <ImpressionTracker kind="post" ids={data.own?[]:[...new Set([...data.posts.map(p=>p.id),...(data.pin?[data.pin.id]:[]),...(data.discussion?[data.discussion.id]:[])])]} quota={data.quota} onCounts={v=>postCounts=v}/>
 {#snippet renderPost(post:Post,isPin:boolean)}
  <article class="post" id={'profile-post-'+post.id}><div data-impression-post={post.id}>{#if isPin}<p class="small muted">📌 Disematkan</p>{/if}<div class="small muted">{new Date(post.created_at).toISOString().slice(0,10)} · {post.is_public?'Publik (uji)':'Khusus FAM'}</div>{#if post.body.startsWith(promotionPrefix)}<PromotionCard info={parsePromotion(post.body)} id={post.id} body={post.body} photo={post.photo_attached} manual={data.mediaMode>=4}/>{:else if post.is_repost}<p class="small muted">Memposting ulang</p>{:else}<LinkedText body={post.body}/>{#key post.body}<YoutubeAttachment body={post.body}/>{/key}<LinkCard id={post.id} body={post.body} isPublic={post.is_public} photo={post.photo_attached} repost={post.is_repost} disabled={data.mediaMode!==0}/>{/if}{#if post.reference}<OriginalCard original={post.original} manual={data.mediaMode>=4}/>{/if}{#if post.poll}<PollCard poll={post.poll} id={post.id} action={'?/vote&'+new URLSearchParams({tab:data.tab,page:String(data.page)})} disabled={data.quota>=3}/>{/if}{#if post.photo_attached&&!post.body.startsWith(promotionPrefix)}<PrivatePhoto id={post.id} manual={data.mediaMode>=4}/>{/if}<span class="small muted">{postCounts[post.id]??post.views} tayangan</span> <a class="post-action" href={discussionUrl(post.id)+'#inline-'+post.id}>Komentar dan balasan</a></div>
  {#if data.discussion&&data.discussion.id===post.id}<InlineDiscussion discussion={data.discussion} base={discussionUrl(post.id)} action={inlineAction} close={pageUrl(data.page)} quota={data.quota} mediaMode={data.mediaMode} draft={form&&'inlineDraft' in form?form.inlineDraft:null} message={form&&'inlineError' in form&&form.inlineError?form.message:undefined} needsTerms={form&&'needsTerms' in form?form.needsTerms:false}/>{/if}
  {#if data.own&&!post.is_repost}<form method="POST" action="?/pin"><input type="hidden" name="id" value={isPin?'':post.id}/><button class="secondary compact" disabled={!isPin&&data.quota>=3}>{isPin?'Lepas sematan':'Sematkan'}</button></form>{/if}</article>
 {/snippet}
 {#if data.discussion&&data.pin?.id!==data.discussion.id&&!data.posts.some(p=>p.id===data.discussion?.id)}<article class="post"><div data-impression-post={data.discussion.id}><LinkedText body={data.discussion.body}/>{#key data.discussion.body}<YoutubeAttachment body={data.discussion.body}/>{/key}<span class="small muted">{postCounts[data.discussion.id]??data.discussion.views} tayangan</span></div><InlineDiscussion discussion={data.discussion} base={discussionUrl(data.discussion.id)} action={inlineAction} close={pageUrl(data.page)} quota={data.quota} mediaMode={data.mediaMode} draft={form&&'inlineDraft' in form?form.inlineDraft:null} message={form&&'inlineError' in form&&form.inlineError?form.message:undefined} needsTerms={form&&'needsTerms' in form?form.needsTerms:false}/></article>{/if}
 {#if data.pin}{@render renderPost(data.pin,true)}{/if}
 {#each data.posts as post (post.id)}{@render renderPost(post,false)}{:else}{#if !data.pin}<p class="muted">Belum ada postingan.</p>{/if}{/each}
 <nav class="page-links">{#if data.page>0}<a class="secondary" href={pageUrl(data.page-1)}>Sebelumnya</a>{/if}{#if data.more}<a class="secondary" href={pageUrl(data.page+1)}>Berikutnya</a>{/if}</nav>
 </section></main>
<style>.safety-controls{display:grid;gap:10px}.safety-controls form{border:1px solid #dbe5de;border-radius:8px;padding:12px}.safety-controls textarea{display:block;width:100%;max-width:100%;margin:6px 0}</style>
