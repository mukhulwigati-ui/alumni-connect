export function konsulKey(value:unknown){
 const k=String(value??'').trim().toLowerCase().replace(/\s+/g,' ').replace(/^(?:kabupaten|kab\.?)\s+/,'').trim();
 return !k||['-','belum diisi','tidak diketahui'].includes(k)?null:k;
}
export const konsulLabel=(key:string)=>key.split(' ').filter(Boolean).map(x=>x.charAt(0).toUpperCase()+x.slice(1)).join(' ');
export const konsulTabs={members:'Anggota',discussion:'Diskusi',agenda:'Agenda',umkm:'UMKM'};
