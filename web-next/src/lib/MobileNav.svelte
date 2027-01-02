<script lang="ts">
 import {page} from '$app/state';
 let {profile,unread}:{profile?:string;unread?:number|null}=$props();
 const links=[{label:'Beranda',path:'/feed',icon:'home'},{label:'Alumni',path:'/directory',icon:'people'},{label:'Profil',path:'/profile/me',icon:'profile'},{label:'Notifikasi',path:'/notifications',icon:'bell'},{label:'Inbox',path:'/inbox',icon:'chat'}] as const;
 const active=(icon:string)=>icon==='home'?page.url.pathname==='/feed'||page.url.pathname.startsWith('/app/post/'):icon==='people'?page.url.pathname.startsWith('/directory')||page.url.pathname.startsWith('/konsul'):icon==='profile'?page.url.pathname.startsWith('/profile/'):icon==='bell'?page.url.pathname.startsWith('/notifications'):page.url.pathname.startsWith('/inbox');
</script>
<nav class="mobile-bottom-nav" aria-label="Navigasi utama">
 {#each links as link}
 <a href={link.icon==='profile'&&profile?'/profile/'+profile:link.path} aria-current={active(link.icon)?'page':undefined} class:current={active(link.icon)}>
  <span class="mobile-icon"><svg viewBox="0 0 24 24" aria-hidden="true" fill="none" stroke="currentColor" stroke-width="1.65" stroke-linecap="round" stroke-linejoin="round">
  {#if link.icon==='home'}<path d="m3 10 9-7 9 7v10a1 1 0 0 1-1 1h-5v-7H9v7H4a1 1 0 0 1-1-1z"/>
  {:else if link.icon==='people'}<circle cx="9" cy="8" r="3"/><path d="M2.5 20v-2.5a5.8 5.8 0 0 1 6-5.5h1a5.8 5.8 0 0 1 6 5.5V20zM16 5a3 3 0 0 1 0 6m2 2a5 5 0 0 1 4 4.7V20h-3"/>
  {:else if link.icon==='profile'}<circle cx="12" cy="12" r="9.5"/><circle cx="12" cy="9" r="3"/><path d="M5.5 18a7 7 0 0 1 13 0"/>
  {:else if link.icon==='bell'}<path d="M18 8a6 6 0 0 0-12 0c0 7-2 7-2 9h16c0-2-2-2-2-9M10 21h4"/>
  {:else}<path d="M21 11.5a8.5 8.5 0 0 1-8.8 8.5 10 10 0 0 1-3.5-.6L3 21l1.7-5.6A8 8 0 0 1 3 11.5 8.7 8.7 0 0 1 12 3a8.7 8.7 0 0 1 9 8.5z"/><path d="M8 12h8"/>{/if}
  </svg>{#if link.icon==='bell'&&unread&&unread>0}<span class="nav-dot">{unread>99?'99+':unread}</span>{/if}</span><span>{link.label}</span>
 </a>
 {/each}
</nav>
