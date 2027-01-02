import test from 'node:test';
import assert from 'node:assert/strict';
import {mentionSearchTerm,insertMention} from '../src/lib/mention.ts';
test('mention insertion preserves surrounding draft and selected range, cursor and maximum length',()=>{
 assert.deepEqual(insertMention('Halo teman semua',5,10,'amin_baru',50),{value:'Halo @amin_baru  semua',caret:16});
 assert.deepEqual(insertMention('Halo',4,4,'amin',20),{value:'Halo @amin ',caret:11});
 assert.deepEqual(insertMention('',0,0,'amin',6),{value:'@amin ',caret:6});
 assert.equal(insertMention('Halo',4,4,'amin',9),null);
 assert.equal(insertMention('Halo',-1,0,'amin',20),null);
 assert.equal(insertMention('Halo',0,1,'evil@user',20),null);
 assert.equal(mentionSearchTerm('@amin_baru'),'amin_baru');assert.equal(mentionSearchTerm('Amin Jepara'),'Amin Jepara');
 for(const q of ['','@a','%', 'alumni,or','abc?','abc\nfoo','\u0000','x'.repeat(41)])assert.equal(mentionSearchTerm(q),null);
});
