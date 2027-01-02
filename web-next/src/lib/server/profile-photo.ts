// Strict bounded WebP header checks before handing the bytes to private Storage.
// The bucket also has its own MIME/size restriction and authenticated RLS.
export function webpDimensions(bytes:Uint8Array){
 if(bytes.length<30)return null;
 const view=new DataView(bytes.buffer,bytes.byteOffset,bytes.byteLength);
 const tag=(at:number,s:string)=>[...s].every((c,i)=>bytes[at+i]===c.charCodeAt(0));
 if(!tag(0,'RIFF')||!tag(8,'WEBP')||view.getUint32(4,true)!==bytes.length-8)return null;
 let width=0,height=0;
 if(tag(12,'VP8 ')&&bytes[23]===157&&bytes[24]===1&&bytes[25]===42){
  width=view.getUint16(26,true)&16383;height=view.getUint16(28,true)&16383;
 }else if(tag(12,'VP8L')&&bytes[20]===47){
  const n=view.getUint32(21,true);width=1+(n&16383);height=1+((n>>>14)&16383);
 }else if(tag(12,'VP8X')&&(bytes[20]&2)===0){
  const dim=(at:number)=>1+bytes[at]+bytes[at+1]*256+bytes[at+2]*65536;width=dim(24);height=dim(27);
 }else return null;
 return width>0&&height>0?{width,height}:null;
}
export const profilePhotoLimits={avatar:{maxWidth:512,maxHeight:512,maxBytes:50_000,minLongEdge:256},banner:{maxWidth:1500,maxHeight:500,maxBytes:150_000,minLongEdge:500}} as const;
