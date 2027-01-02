<script lang="ts">
 import {linkedText} from '#lib/linked-text.ts';
 let {body}:{body:string}=$props();
 let parts=$derived(linkedText(body));
</script>
<p class="post-body">{#each parts as part}{#if part.kind==='link'}<a href={part.href} target="_blank" rel="noopener noreferrer">{part.text}</a>{:else if part.kind==='mention'}<strong class="mention-text">{part.text}</strong>{:else}{part.text}{/if}{/each}</p>
<style>.mention-text{color:#16563c}.post-body a{color:#145eaa;overflow-wrap:anywhere;text-decoration:underline}</style>
