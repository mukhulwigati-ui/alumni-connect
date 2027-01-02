<script lang="ts">
 import type {Poll} from '#lib/server/interactions.ts';
 let {poll,id,action,disabled=false}:{poll:Poll;id:string;action:string;disabled?:boolean}=$props();
 const percent=(v:number)=>poll.total?Math.round(100*v/poll.total):0;
 const end=$derived(new Intl.DateTimeFormat('id-ID',{dateStyle:'medium',timeStyle:'short',timeZone:'Asia/Jakarta'}).format(new Date(poll.ends))+' WIB');
</script>
<section class="poll-card" aria-label="Polling">
 {#each poll.options as option,index}
  {#if poll.counts}
   <div class="poll-result" style={'--percent:'+percent(poll.counts[index]||0)+'%'}><span>{option}{poll.selected===index+1?' ✓':''}</span><strong>{percent(poll.counts[index]||0)}%</strong></div>
  {:else if !poll.closed}
   <form method="POST" action={action}><input type="hidden" name="postId" value={id}/><input type="hidden" name="choice" value={index+1}/><button class="secondary compact poll-choice" disabled={disabled||!poll.ready}>{option}</button></form>
  {/if}
 {/each}
 {#if !poll.ready}<p class="small muted">Hasil polling belum dapat dimuat.</p>{:else}<p class="small muted">{poll.total} suara · {poll.closed?'Selesai':'Berakhir '+end}</p>{/if}
</section>
