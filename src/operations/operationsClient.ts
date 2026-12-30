import {enroll, forgetLocalDevice, lockKey, openVault, pairedDevice, type PinVault} from './pinVault';
import {createClient,type SupabaseClient} from '@supabase/supabase-js';
const target='https://qzdufnazgmpicpfuzkzc.supabase.co';
const key='sb_publishable_CFS9wqceDBHzQv1RrnbwRw_LK-I-GXM';
const storageKey='fortpeck-operations-inapp-v1';
const activityKey='fortpeck-operations-inapp-activity';
const employeeKey='fortpeck-operations-legacy-employee';
const rememberKey='fortpeck-operations-remember-device';
let client:SupabaseClient|null=null;
let generation=0;
let vault:PinVault|null=null;

// Password recovery is confined to the callback page. It must never reuse
// a staff session, write to the paired vault or broadcast to other tabs.
export function createRecoveryClient(){
  return createClient(target,key,{auth:{
    persistSession:false,autoRefreshToken:false,detectSessionInUrl:false,
    storageKey:'fp.recovery.'+crypto.randomUUID(),flowType:'implicit'
  }});
}

export function usingDevicePin(){return Boolean(vault?.valid());}
export function endPinSession(notify=true){
  if(!vault)return;
  vault.close();
  vault=null;
  generation++;
  pauseOperationsSession();
  client=null;
  if(notify)localStorage.setItem(lockKey,crypto.randomUUID());
}
function clearPreviousSession(){
  generation++;
  pauseOperationsSession();
  client=null;
  storage.removeItem(storageKey);
  storage.removeItem(employeeKey);
  localStorage.removeItem(rememberKey);
  sessionStorage.removeItem(activityKey);
}
export async function enrollPin(employee:string,email:string,password:string,pin:string){
  await enroll(target,key,employee,email,password,pin);
  clearPreviousSession();
}
export async function unlockPin(pin:string){
  const epoch=localStorage.getItem(lockKey);
  const box=await openVault(target,key,pin);
  if(epoch!==localStorage.getItem(lockKey)||!box.valid()){box.close();throw Error('Device changed');}
  clearPreviousSession();
  vault=box;
  try{
    const c=getOperationsClient();
    await verifyOperationsStaff(c);
    if(!box.valid()||vault!==box||epoch!==localStorage.getItem(lockKey))throw Error('Locked');
    return box.employee;
  }catch(e){endPinSession(false);throw e;}
}
export function isRememberedDevice(){return usingDevicePin() || localStorage.getItem(rememberKey)==='1';}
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
 const associated=from.getItem(employeeKey);
 if(enabled)localStorage.setItem(rememberKey,'1');else localStorage.removeItem(rememberKey);
 if(previous)storage.setItem(storageKey,previous);
 if(associated)storage.setItem(employeeKey,associated);
}
export function getOperationsClient(callback=false){
 if(vault){
  if(!vault.valid()||callback)throw Error('Please unlock this device');
  if(!client)client=createClient(target,key,{auth:{storage:vault.storage,persistSession:true,autoRefreshToken:false,detectSessionInUrl:false,storageKey:vault.name}});
  return client;
 }
 if(pairedDevice())throw Error('Please unlock with your device PIN');
 if(!client){const n=generation;client=createClient(target,key,{auth:{storage:{getItem:k=>n===generation?storage.getItem(k):null,setItem:(k,v)=>{if(n===generation)storage.setItem(k,v);},removeItem:k=>{if(n===generation)storage.removeItem(k);}},persistSession:true,autoRefreshToken:false,detectSessionInUrl:callback,flowType:'implicit',storageKey}});}
 return client;
}
export function hasOperationsSignIn(employeeId:string){
 return operationsEmployeeMatches(employeeId) && Boolean(storage.getItem(storageKey));
}
export function bindOperationsEmployee(employeeId:string){
 if(vault && (!vault.valid()||vault.employee!==employeeId))endPinSession();
 if(pairedDevice())return;
 const associated=storage.getItem(employeeKey);
 if(associated&&associated!==employeeId){
  // Other named employee: discard local owner credentials immediately. This is
  // a device-isolation check, not a replacement for genuine Supabase Auth.
  generation++;pauseOperationsSession();client=null;storage.removeItem(storageKey);storage.removeItem(employeeKey);localStorage.removeItem(rememberKey);
 }
 storage.setItem(employeeKey,employeeId);
}
export function operationsEmployeeMatches(employeeId:string){if(vault)return vault.valid()&&vault.employee===employeeId;return storage.getItem(employeeKey)===employeeId;}
export function isOperationsStorageEvent(event:StorageEvent){return event.key===storageKey||event.key===employeeKey||event.key===rememberKey||event.key===null;}
export function touchOperationsSession(){sessionStorage.setItem(activityKey,String(Date.now()));}
export function pauseOperationsSession(){if(client)void client.auth.stopAutoRefresh().catch(()=>{});}
export async function verifyOperationsStaff(c:SupabaseClient){
 const user=await c.auth.getUser();if(user.error||!user.data.user)throw Error('No verified staff identity');
 // Require a successful, staff-authorized board read instead of inferring
 // access from a search validation error. Empty boards are valid.
 if(vault && (c!==client||!vault.valid()||vault.staff!==user.data.user.id))throw Error('Account mismatch');
 const check=await c.rpc('fortpeck_staff_repair_workboard',{p_filter:'all',p_query:'',p_sort:'created',p_desc:true,p_offset:0,p_limit:1}).select('record_id');
 if(check.error||!Array.isArray(check.data))throw Error('Unable to verify staff access');
 return user.data.user;
}
export async function lockOperationsSession(){
 if(vault){
  const {id}=vault;
  try{
   if(client){
    await client.rpc('fp_forget_v1',{p_device:id});
    await client.auth.signOut({scope:'local'});
   }
  }finally{
   endPinSession();
   clearPreviousSession();
   await forgetLocalDevice(id);
  }
  return;
 }
 // Explicit sign-out, unlike ordinary app PIN lock. Revoke this refresh session
 // through Auth where available, then clear both local copies regardless of network.
 try{if(client)await client.auth.signOut({scope:'local'});}
 finally{pauseOperationsSession();storage.removeItem(storageKey);sessionStorage.removeItem(activityKey);localStorage.removeItem(rememberKey);storage.removeItem(employeeKey);}
}
