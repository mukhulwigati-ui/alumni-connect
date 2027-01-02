import type {SubmitFunction} from '$app/forms';
import {compressPhoto} from '#lib/client/photo.ts';
// Native form remains functional for text-only. In a hydrated browser,
// replace the source file with bounded WebP before the actual request.
const pendingForms=new WeakSet<HTMLFormElement>();
export function preparePhotoForm(setMessage:(text:string)=>void):SubmitFunction{
 return async({formData,cancel,formElement})=>{
  if(pendingForms.has(formElement)){cancel();return;}
  pendingForms.add(formElement);
  setMessage('');
  const file=formData.get('photo');
  if(file instanceof File&&file.size>0){
   try{
    const photo=await compressPhoto(file);
    formData.set('photo',new File([photo],'photo.webp',{type:'image/webp'}));
   }catch(e){pendingForms.delete(formElement);cancel();setMessage(e instanceof Error?e.message:'Gambar belum dapat diproses.');return;}
  } else formData.delete('photo');
  return async({update})=>{try{await update({reset:false});}finally{pendingForms.delete(formElement);}};
 };
}
