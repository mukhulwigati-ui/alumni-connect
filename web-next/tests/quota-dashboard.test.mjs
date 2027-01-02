import test from 'node:test';
import assert from 'node:assert/strict';
import {forecast,projectQuota} from '../src/lib/quota-dashboard.ts';
test('quota forecasts are advisory for valid measured UTC cycles only, never unknown or stale',()=>{
 const daily={id:'worker_requests',cadence:'day',stale:false,used:15000,limit:80000,checked:'2027-01-02T06:00:00Z',reset:'2027-01-03T00:00:00Z'};
 const now=Date.parse('2027-01-02T12:00:00Z');
 assert.deepEqual(forecast(daily,now),{projected:60000,exceeds:false});
 assert.deepEqual(forecast({...daily,used:24000},now),{projected:96000,exceeds:true});
 for(const v of [{...daily,stale:true},{...daily,used:null},{...daily,checked:'2027-01-02T00:30:00Z'},{...daily,reset:'2027-01-03T09:00:00Z'},{...daily,id:'database_bytes'}])assert.equal(forecast(v,now),null);
 const p=projectQuota({mode:0,metrics:[{id:'database_bytes',used:null,limit:400000000,stale:true,secret:'not serialized'},{id:'private-secret',used:999}],app_egress:{token:'not serialized'}});
 assert.equal(p.metrics.length,1);assert.equal(p.metrics[0].used,null);assert.doesNotMatch(JSON.stringify(p),/not serialized|private-secret/);
});
