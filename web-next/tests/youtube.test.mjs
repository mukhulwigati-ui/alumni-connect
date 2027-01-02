import test from 'node:test';
import assert from 'node:assert/strict';
import {youtubeVideoId,youtubeEmbedUrl,youtubeWatchUrl} from '../src/lib/youtube.ts';
const id='Abcdef123_-';
test('YouTube URLs yield only a validated 11-character video ID on exact HTTPS hosts',()=>{
 for(const u of [
  'https://youtu.be/'+id,'https://youtube.com/watch?v='+id+'&autoplay=1',
  'https://www.youtube.com/shorts/'+id,'https://m.youtube.com/live/'+id,'https://music.youtube.com/embed/'+id
 ])assert.equal(youtubeVideoId('Caption '+u+'.'),id);
 for(const u of [
  'http://youtube.com/watch?v='+id,'https://youtube.com.evil.invalid/watch?v='+id,'https://youtube.com:443/watch?v='+id,
  'https://user@youtube.com/watch?v='+id,'https://u:p@youtube.com/watch?v='+id,'https://youtube.com./watch?v='+id,
  'https://youtu.be/'+id+'/other','https://www.youtube.com/watch?v='+id+'&v=AAAAAAAAAAA',
  'https://www.youtube.com/watch?v=bad','https://youtu.be/'+id+'x','https://evil.invalid/#https://youtube.com/watch?v='+id,
  'www.youtube.com/watch?v='+id, 'https://youtube.com/watch?v='+id+'%2f','https://youtube.com\\evil.invalid/watch?v='+id
 ])assert.equal(youtubeVideoId(u),null,u);
 assert.equal(youtubeEmbedUrl(id),'https://www.youtube-nocookie.com/embed/'+id+'?autoplay=0&playsinline=1');
 assert.equal(youtubeWatchUrl(id),'https://www.youtube.com/watch?v='+id);
 assert.equal(youtubeEmbedUrl('https://bad.invalid/'),null);
});
