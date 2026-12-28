import {createClient,type SupabaseClient} from '@supabase/supabase-js';
const target='https://qzdufnazgmpicpfuzkzc.supabase.co';
const key='sb_publishable_CFS9wqceDBHzQv1RrnbwRw_LK-I-GXM';
const storageKey='fortpeck-operations-inapp-v1';
const activityKey='fortpeck-operations-inapp-activity';
let client:SupabaseClient|null=null;
export function getOperationsClient(callback=false){
 if(!client)client=createClient(target,key,{auth:{storage:sessionStorage,persistSession:true,autoRefreshToken:true,detectSessionInUrl:callback,flowType:'implicit',storageKey}});
 return client;
}
export function touchOperationsSession(){sessionStorage.setItem(activityKey,String(Date.now()));}
export function operationsSessionRecent(){const t=Number(sessionStorage.getItem(activityKey));return t>0&&t<=Date.now()&&Date.now()-t<15*60*1000;}
export async function verifyOperationsStaff(c:SupabaseClient){
 const user=await c.auth.getUser();if(user.error||!user.data.user)throw Error('No verified staff identity');
 const check=await c.rpc('fortpeck_staff_import_search',{search_text:''});
 if(check.error?.code!=='22023')throw Error('Not allowlisted');
}
export async function lockOperationsSession(){
 const current=client;
 sessionStorage.removeItem(activityKey);
 sessionStorage.removeItem(storageKey);
 if(current){await current.auth.signOut({scope:'local'});}
}
