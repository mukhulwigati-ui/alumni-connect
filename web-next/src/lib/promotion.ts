export const promotionPrefix='[UMKM FAM]';
export const categories=['Kuliner','Busana','Jasa','Kesehatan','Pendidikan','Lainnya'] as const;
export const statuses=['Tersedia','Habis'] as const;
export type Promotion={name:string;price:string;description:string;category:string|null;status:string|null;contact:string|null;number:string|null};
export function parsePromotion(body:string):Promotion|null{
 const lines=body.replace(/\r\n/g,'\n').trimEnd().split('\n');
 if(lines.length<3||lines[0]!==promotionPrefix||!lines[1].trim()||!lines[2].startsWith('Harga: ')||!lines[2].slice(7).trim())return null;
 const c=lines[3]?.startsWith('Kategori: ')?lines[3].slice(10).trim():null,s=lines[4]?.startsWith('Status: ')?lines[4].slice(8).trim():null;
 const meta=categories.some(x=>x===c)&&statuses.some(x=>x===s),start=meta?5:3;
 const contact=/^WhatsApp: (https:\/\/wa\.me\/([1-9][0-9]{7,14}))$/.exec(lines.at(-1)||'');
 const end=contact&&lines.length>start?lines.length-1:lines.length;
 return {name:lines[1].trim(),price:lines[2].slice(7).trim(),description:lines.slice(start,end).join('\n').trim(),category:meta?c:null,status:meta?s:null,contact:contact&&end<lines.length?contact[1]:null,number:contact&&end<lines.length?contact[2]:null};
}
export type PromotionDraft={name:string;price:string;category:string;status:string;description:string;number:string};
export function promotionDraft(f:FormData):PromotionDraft{
 return {name:String(f.get('name')||'').trim(),price:String(f.get('price')||'').trim(),category:String(f.get('category')||''),status:String(f.get('status')||''),description:String(f.get('description')||'').trim().replace(/\r\n/g,'\n'),number:String(f.get('number')||'').trim()};
}
export function formatPromotion(d:PromotionDraft){
 let number=d.number.replace(/[ +()-]/g,'');if(number.startsWith('0'))number='62'+number.slice(1);
 if(!d.name||d.name.length>160||!d.price||d.price.length>100||/[\r\n]/.test(d.name+d.price)||!categories.some(x=>x===d.category)||!statuses.some(x=>x===d.status)||!/^([1-9]\d{7,14})$/.test(number))return null;
 const body=[promotionPrefix,d.name,'Harga: '+d.price,'Kategori: '+d.category,'Status: '+d.status,d.description,'WhatsApp: https://wa.me/'+number].join('\n');
 return body.length<=2000?body:null;
}
