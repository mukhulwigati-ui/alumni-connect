export type Role='super_admin'|'admin'|'moderator';
export const canAdmin=(role:Role)=>role==='super_admin'||role==='admin';
export const roleTitle=(role:Role)=>role==='super_admin'?'Super Admin Center':role==='admin'?'Admin Center':'Moderator Center';
export const queues={
 posts:'fam_reports_pending',comments:'fam_pending_comment_reports',profiles:'fam_pending_profile_reports',messages:'fam_dm_reports_pending'
} as const;
export type Queue=keyof typeof queues;
export const isQueue=(v:string):v is Queue=>Object.hasOwn(queues,v);
export const queueTitles:Record<Queue,string>={posts:'Laporan postingan',comments:'Laporan komentar',profiles:'Laporan profil',messages:'Laporan pesan'};
export const numberCount=(v:unknown)=>typeof v==='number'&&Number.isSafeInteger(v)&&v>=0?v:null;
