import {useEffect,useRef,useState} from 'react';
import {createRoot} from 'react-dom/client';
import {createClient,type SupabaseClient} from '@supabase/supabase-js';
import {StaffImportSearch} from '../shop/StaffImportSearch';
import {StaffImportedImpounds} from '../towing/StaffImportedImpounds';
import {StaffRepairOrders} from './StaffRepairOrders';
import '../index.css';

const target='https://qzdufnazgmpicpfuzkzc.supabase.co';
const url=String(import.meta.env.VITE_OPERATIONS_SUPABASE_URL??target).replace(/\/$/,'');
const key=String(import.meta.env.VITE_OPERATIONS_SUPABASE_ANON_KEY??'');
function publicKey(k:string){if(k.startsWith('sb_publishable_'))return true;try{const parts=k.split('.');return parts.length===3&&JSON.parse(atob(parts[1].replace(/-/g,'+').replace(/_/g,'/'))).role==='anon';}catch{return false;}}
function OperationsApp({client}:{client:SupabaseClient}){
 const [email,setEmail]=useState(''),[password,setPassword]=useState(''),[authenticated,setAuthenticated]=useState(false);
 const [tab,setTab]=useState<'customers'|'impounds'|'repair'>('customers'),[busy,setBusy]=useState(false),[error,setError]=useState('');
 const epoch=useRef(0),lastActivity=useRef(Date.now());
 async function lock(){epoch.current++;setAuthenticated(false);setPassword('');setBusy(false);setError('');await client.auth.signOut({scope:'local'});}
 useEffect(()=>{if(!authenticated)return;const activity=()=>{lastActivity.current=Date.now();};lastActivity.current=Date.now();
 window.addEventListener('pointerdown',activity);window.addEventListener('keydown',activity);
 const t=window.setInterval(()=>{if(Date.now()-lastActivity.current>15*60*1000)void lock();},10000);
 return()=>{window.removeEventListener('pointerdown',activity);window.removeEventListener('keydown',activity);clearInterval(t);};
 },[authenticated,client]);
 async function login(e:React.FormEvent){e.preventDefault();if(busy)return;setBusy(true);setError('');const n=++epoch.current;
 try{const signed=await client.auth.signInWithPassword({email:email.trim(),password});if(signed.error)throw signed.error;
 const check=await client.rpc('fortpeck_staff_import_search',{search_text:''});
 if(check.error?.code!=='22023')throw new Error('not allowlisted');
 if(epoch.current===n){setAuthenticated(true);setTab('customers');}}
 catch{void client.auth.signOut({scope:'local'});if(epoch.current===n)setError('Staff sign-in failed. Verify credentials and owner-granted Operations access.');}
 finally{if(epoch.current===n){setBusy(false);setPassword('');}}}
 return <main className="max-w-5xl mx-auto p-4 md:p-8 space-y-5">
 <header className="flex justify-between gap-4"><div><h1 className="text-2xl font-bold">Fort Peck Auto Operations</h1><p className="text-slate-400">Private staff workspace</p></div>{authenticated&&<button className="underline" onClick={()=>void lock()}>Lock / Sign out</button>}</header>
 {!authenticated?<form onSubmit={login} className="max-w-lg space-y-4 rounded-xl bg-slate-900 p-5">
 {error&&<p role="alert" className="text-red-300">{error}</p>}
 <label className="block">Staff email<input type="email" autoComplete="username" required value={email} onChange={e=>setEmail(e.target.value)} className="block w-full rounded bg-slate-800 p-3"/></label>
 <label className="block">Password<input type="password" autoComplete="current-password" required value={password} onChange={e=>setPassword(e.target.value)} className="block w-full rounded bg-slate-800 p-3"/></label>
 <button disabled={busy} className="rounded bg-red-600 p-3">{busy?'Signing in…':'Sign in'}</button></form>:<>
 <nav className="flex flex-wrap gap-2" aria-label="Operations">{([['customers','Customers & vehicles'],['repair','Repair work orders'],['impounds','Active impounds']] as const).map(([k,label])=><button key={k} onClick={()=>setTab(k)} className={'rounded px-3 py-2 '+(tab===k?'bg-red-700':'bg-slate-800')}>{label}</button>)}</nav>
 {tab==='customers'&&<StaffImportSearch operationsClient={client} onOperationsLock={()=>void lock()}/>}
 {tab==='repair'&&<StaffRepairOrders client={client}/>}
 {tab==='impounds'&&<StaffImportedImpounds operationsClient={client} onOperationsLock={()=>void lock()}/>}
 </>}
 </main>;
}
const root=createRoot(document.getElementById('root')!);
if(url!==target||!publicKey(key))root.render(<main className="p-6">Operations is not configured. The correct project and publishable client key are required.</main>);
else root.render(<OperationsApp client={createClient(url,key,{auth:{persistSession:false,autoRefreshToken:true,detectSessionInUrl:false,storageKey:'fortpeck-operations-v1'}})}/>);
