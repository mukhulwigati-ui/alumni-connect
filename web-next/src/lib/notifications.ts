export const safeNotificationCount=(v:unknown)=>typeof v==='number'&&Number.isInteger(v)&&v>=0&&v<=100?v:0;
export const notificationLabel=(count:number)=>count>=100?'99+':String(count);
