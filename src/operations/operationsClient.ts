import {createClient,type SupabaseClient} from '@supabase/supabase-js';
const target='https://qzdufnazgmpicpfuzkzc.supabase.co';
const key='sb_publishable_CFS9wqceDBHzQv1RrnbwRw_LK-I-GXM';
const storageKey='fortpeck-operations-inapp-v1';
const activityKey='fortpeck-operations-inapp-activity';
const rememberKey='fortpeck-operations-remember-device';
let client:SupabaseClient|null=null;
export function isRememberedDevice(){return localStorage.getItem(rememberKey)==='1';}
// Only the same origin's verified Supabase session is retained. The legacy PIN does
// not mint, exchange, or authorize a new Operations credential.
const storage={
 getItem(k:string){return (isRememberedDevice()?localStorage:sessionStorage).getItem(k);},
 setItem(k:string,v:string){const remembered=isRememberedDevice();(remembered?localStorage:sessionStorage).setItem(k,v);(remembered?sessionStorage:localStorage).removeItem(k);},
 removeItem(k:string){localStorage.removeItem(k);sessionStorage.removeItem(k);}
};
export function setRememberDevice(enabled:boolean){
 // Only called before genuine Auth or after server-verified staff consent.
 const from=isRememberedDevice()?localStorage:sessionStorage;
 const previous=from.getItem(storageKey);
 if(enabled)localStorage.setItem(rememberKey,'1');else localStorage.removeItem(rememberKey);
 if(previous)storage.setItem(storageKey,previous);
}
export function getOperationsClient(callback=false){
 if(!client)client=createClient(target,key,{auth:{storage,persistSession:true,autoRefreshToken:false,detectSessionInUrl:callback,flowType:'implicit',storageKey}});
 return client;
}
export function touchOperationsSession(){sessionStorage.setItem(activityKey,String(Date.now()));}
export function pauseOperationsSession(){if(client)void client.auth.stopAutoRefresh();}
export async function verifyOperationsStaff(c:SupabaseClient){
 const user=await c.auth.getUser();if(user.error||!user.data.user)throw Error('No verified staff identity');
 const check=await c.rpc('fortpeck_staff_import_search',{search_text:''});
 if(check.error?.code!=='22023')throw Error('Not allowlisted');
}
export async function lockOperationsSession(){
 // Explicit sign-out, unlike ordinary app PIN lock. Revoke this refresh session
 // through Auth where available, then clear both local copies regardless of network.
 try{if(client)await client.auth.signOut({scope:'local'});}
 finally{storage.removeItem(storageKey);sessionStorage.removeItem(activityKey);localStorage.removeItem(rememberKey);pauseOperationsSession();}
}
