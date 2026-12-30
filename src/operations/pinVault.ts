import {createClient, type Session} from '@supabase/supabase-js';

export const pairKey = 'fp.device.v1';
export const lockKey = 'fp.lock.v1';
export function pairedDevice() { return localStorage.getItem(pairKey); }
const sessionKey = (id: string) => 'fp.session.' + id;
const encode = (value:string) => new TextEncoder().encode(value);
const hex = (bytes: ArrayBuffer) => Array.from(new Uint8Array(bytes), b => b.toString(16).padStart(2, '0')).join('');
const b64 = (bytes: Uint8Array) => btoa(Array.from(bytes,b=>String.fromCharCode(b)).join(''));
const un64 = (s:string) => Uint8Array.from(atob(s), c=>c.charCodeAt(0));

// Non-exportable per-browser credential. No local PIN verifier, password or server share.
async function deviceKey(id:string, action:'read'|'write'|'delete', key?:CryptoKey) {
  const db = await new Promise<IDBDatabase>((resolve,reject)=>{
    const req=indexedDB.open('fp.operations.v1',1);
    req.onupgradeneeded=()=>req.result.createObjectStore('devices');
    req.onsuccess=()=>resolve(req.result);
    req.onerror=()=>reject(req.error);
  });
  try {
    return await new Promise<CryptoKey|undefined>((resolve,reject)=>{
      const tx=db.transaction('devices',action==='read'?'readonly':'readwrite');
      const store=tx.objectStore('devices');
      const req=action==='read'?store.get(id):action==='write'?store.put(key,id):store.delete(id);
      tx.oncomplete=()=>resolve(action==='read'?req.result:undefined);
      tx.onabort=()=>reject(tx.error);
    });
  } finally { db.close(); }
}
async function sign(key:CryptoKey, message:string) {
  return crypto.subtle.sign('HMAC', key, encode(message));
}
async function proof(key:CryptoKey,id:string,pin:string) {
  if(!/^\d{4}$/.test(pin)) throw Error('Invalid PIN');
  return hex(await sign(key,'fp-proof-v1:'+id+':'+pin));
}
async function cipher(key:CryptoKey,id:string,share:string) {
  return crypto.subtle.importKey('raw',await sign(key,'fp-store-v1:'+id+':'+share),'AES-GCM',false,['encrypt','decrypt']);
}

export async function forgetLocalDevice(id:string) {
  if(pairedDevice()===id) localStorage.removeItem(pairKey);
  localStorage.removeItem(sessionKey(id));
  await deviceKey(id,'delete');
}

export function pinVault(id:string, employee:string, staff:string, secret:CryptoKey) {
  const name=sessionKey(id);
  let live:CryptoKey|null=secret;
  const valid=()=>live!==null && pairedDevice()===id;
  const params=(iv:ReturnType<typeof un64>,slot:string)=>({name:'AES-GCM',iv,additionalData:encode(JSON.stringify([id,employee,staff,slot]))});
  async function seal(slot:string,value:string) {
    if(!live) throw Error('Locked');
    const iv=crypto.getRandomValues(new Uint8Array(12));
    const body=await crypto.subtle.encrypt(params(iv,slot),live,encode(value));
    return b64(iv)+'.'+b64(new Uint8Array(body));
  }
  const storage={
    async getItem(slot:string) {
      if(!live || !valid())return null;
      const raw=localStorage.getItem(slot);
      if(!raw)return null;
      const [iv,body]=raw.split('.');
      const bytes=await crypto.subtle.decrypt(params(un64(iv),slot),live,un64(body));
      return valid()?new TextDecoder().decode(bytes):null;
    },
    async setItem(slot:string,value:string) {
      if(!valid())return;
      const boxed=await seal(slot,value);
      if(valid())localStorage.setItem(slot,boxed);
    },
    removeItem(slot:string){if(valid())localStorage.removeItem(slot);}
  };
  return {name,storage,id,employee,staff,valid,close(){live=null;},
    async initialize(session:Session){
      if(session.user.id!==staff)throw Error('Staff mismatch');
      const boxed=await seal(name,JSON.stringify(session));
      localStorage.setItem(name,boxed);
      localStorage.setItem(pairKey,id);
    }
  };
}
export type PinVault=ReturnType<typeof pinVault>;

function temporary(url:string,publicKey:string){
  return createClient(url,publicKey,{auth:{storageKey:'fp.setup.'+crypto.randomUUID(),persistSession:false,autoRefreshToken:false,detectSessionInUrl:false}});
}
// Translate only known failures, never display a raw Auth or database response.
export class SetupError extends Error {}
function loginError(code?: string,status?: number){
  if(code==='invalid_credentials'||code==='invalid_grant'){
    return new SetupError('Your shop PIN matched. Check your Operations email and password. Use the staff password you set in Fort Peck Auto.');
  }
  if(status===429)return new SetupError('Too many sign-in attempts. Wait a few minutes before trying again.');
  if(status===0 || (status && status>=500))return new SetupError('Could not reach Operations. Check your connection and try again.');
  return new SetupError('Operations could not sign you in. Check your staff account or use the sign-in help below.');
}

export async function enroll(url:string,publicKey:string,employee:string,email:string,password:string,pin:string) {
  const client=temporary(url,publicKey);
  const key=await crypto.subtle.generateKey({name:'HMAC',hash:'SHA-256'},false,['sign']);
  const id=crypto.randomUUID();
  const previous=pairedDevice();
  const signed=await client.auth.signInWithPassword({email:email.trim(),password});
  if(signed.error || !signed.data.session)throw loginError(signed.error?.code,signed.error?.status);
  try {
    const result=await client.rpc('fp_pair_v1',{p_employee:employee,p_device:id,p_proof:await proof(key,id,pin)});
    if(result.error||typeof result.data!=='string'||result.data.length!==72)throw new SetupError('Your password was accepted, but Operations could not approve this device. Check staff access before retrying.');
    const vault=pinVault(id,employee,signed.data.user.id,await cipher(key,id,result.data));
    await deviceKey(id,'write',key);
    if(pairedDevice()!==previous)throw new SetupError('Device setup changed in another tab. Reload and try again.');
    await vault.initialize(signed.data.session);
    vault.close();
  } catch(err) {
    await client.auth.signOut({scope:'local'}).catch(()=>{});
    await forgetLocalDevice(id).catch(()=>{});
    if(err instanceof SetupError)throw err;
    throw new SetupError('Your password was accepted, but this browser could not save the pairing. Allow site storage and try again.');
  }
  if(previous){
    await forgetLocalDevice(previous).catch(()=>{});
    await client.rpc('fp_forget_v1',{p_device:previous});
  }
}
export async function openVault(url:string,publicKey:string,pin:string) {
  const id=pairedDevice();
  if(!id)throw Error('Device missing');
  const key=await deviceKey(id,'read');
  if(!key)throw Error('Device key missing');
  const result=await temporary(url,publicKey).rpc('fp_unlock_v1',{p_device:id,p_proof:await proof(key,id,pin)});
  const data=result.data;
  if(result.error || !data || typeof data.share!=='string' || !data.employee || !data.staff || pairedDevice()!==id)throw Error('Locked');
  return pinVault(id,data.employee,data.staff,await cipher(key,id,data.share));
}
