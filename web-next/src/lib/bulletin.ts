export type Kind='announcement'|'agenda';
export const validKind=(v:string):v is Kind=>v==='announcement'||v==='agenda';
export const entryTable=(kind:Kind)=>kind==='announcement'?'fam_announcements':'alumni_events';
export const entryTitle=(kind:Kind)=>kind==='announcement'?'Pengumuman':'Agenda Alumni';
export const entryFields=(kind:Kind)=>'id,title,body,created_at,photo_key'+(kind==='agenda'?',location,starts_at,ends_at':'');
