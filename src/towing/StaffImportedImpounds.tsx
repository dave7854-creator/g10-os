import { useEffect, useRef, useState } from 'react';
import { createClient, type SupabaseClient } from '@supabase/supabase-js';
import { IMPOUND_COLUMNS, encodeImpoundCsv } from './impoundCsv.mjs';
import { ShieldCheck, Car, ChevronRight, ArrowLeft } from 'lucide-react';

type ImportedImpound = {source_call_id:string;current_values:string[];updated_at:string};

export function StaffImportedImpounds({ operationsClient, onOperationsLock }: { operationsClient?: SupabaseClient; onOperationsLock?: () => void } = {}){
 const [client]=useState(()=>operationsClient ?? createClient(import.meta.env.VITE_SUPABASE_URL,import.meta.env.VITE_SUPABASE_ANON_KEY,{auth:{persistSession:false,autoRefreshToken:false,detectSessionInUrl:false,storageKey:'fortpeck-staff-impounds'}}));
 const [email,setEmail]=useState(''),[password,setPassword]=useState(''),[signedIn,setSignedIn]=useState(!!operationsClient);
 const [rows,setRows]=useState<ImportedImpound[]>([]),[query,setQuery]=useState(''),[edit,setEdit]=useState<ImportedImpound|null>(null);
 const [selected,setSelected]=useState<ImportedImpound|null>(null);
 const [busy,setBusy]=useState(false),[error,setError]=useState(''),[message,setMessage]=useState('');
 const request=useRef(0);
 useEffect(()=>()=>{request.current++;if(!operationsClient)void client.auth.signOut({scope:'local'});},[client,operationsClient]);
 useEffect(()=>{ if(operationsClient){void reload();} },[operationsClient]);
 async function readRows(n:number){
  const res=await client.rpc('fortpeck_staff_active_impounds');
  if(request.current!==n)return false;
  if(res.error)throw res.error;
  setRows((res.data??[]) as ImportedImpound[]);setSelected(null);return true;
 }
 function lock(){
    if(onOperationsLock){onOperationsLock();return;}request.current++;setSignedIn(false);setRows([]);setEdit(null);setQuery('');setPassword('');setError('');setMessage('');setBusy(false);void client.auth.signOut({scope:'local'});}
 async function login(e:React.FormEvent){
  e.preventDefault();if(busy)return;const n=++request.current;setBusy(true);setError('');
  try{const auth=await client.auth.signInWithPassword({email:email.trim(),password}); if(auth.error)throw auth.error;
   if(request.current===n&&await readRows(n))setSignedIn(true);
  }catch{void client.auth.signOut({scope:'local'});if(request.current===n)setError('Could not access staff impounds. Confirm authorized account and connection.');}
  finally{if(request.current===n){setPassword('');setBusy(false);}}
 }
 async function reload(){if(busy)return;const n=++request.current;setBusy(true);setError('');setRows([]);
  try{await readRows(n);}catch{if(request.current===n)setError('Unable to refresh impounds. No records returned.');}
  finally{if(request.current===n)setBusy(false);}
 }
 async function save(e:React.FormEvent<HTMLFormElement>){
  e.preventDefault();if(!edit||busy)return;const fd=new FormData(e.currentTarget);
  const values=IMPOUND_COLUMNS.map((_,i)=>{const entered=String(fd.get('field'+i)??''); const old=edit.current_values[i]; const normalized=(v:string)=>v.replace(/\r\n?/g,'\n'); return normalized(entered)===normalized(old)?old:entered;});
  const n=++request.current;setBusy(true);setError('');setMessage('');
  try{const res=await client.rpc('fortpeck_staff_save_impound',{p_id:edit.source_call_id,p_expected:edit.updated_at,p_values:values});if(res.error)throw res.error;
   if(request.current!==n)return;setEdit(null);setMessage('Saved. Original source is retained.');
   try{await readRows(n);}catch{if(request.current===n){setRows([]);setError('Saved, but reload failed. Refresh records.');}}
  }catch(err){if(request.current===n)setError((err as {code?:string}).code==='40001'?'Record changed. Cancel and refresh before editing.':'Unable to save. Check required Call # and staff access.');}
  finally{if(request.current===n)setBusy(false);}
 }
 const filtered=rows.filter(r=>r.current_values.some(v=>v.toLowerCase().includes(query.toLowerCase())));
 async function download(safe:boolean){
  if(busy||edit)return;const n=++request.current;setBusy(true);setError('');
  try{const res=await client.rpc('fortpeck_staff_active_impounds');if(res.error)throw res.error;if(request.current!==n)return;
   const current=(res.data??[]) as ImportedImpound[];
   const url=URL.createObjectURL(new Blob([encodeImpoundCsv(current.map(r=>r.current_values),safe)],{type:'text/csv;charset=utf-8'}));
   const a=document.createElement('a');a.href=url;a.download=safe?'active-impounds-spreadsheet-safe.csv':'active-impounds-exact.csv';a.click();setTimeout(()=>URL.revokeObjectURL(url),500);
  }catch{if(request.current===n)setError('Export failed. No file downloaded.');}
  finally{if(request.current===n)setBusy(false);}
 }
 return <section className="rounded-xl border border-slate-700 bg-slate-900 p-4 text-white space-y-3">
  <div className="flex items-center gap-3"><div className="w-11 h-11 rounded-2xl bg-red-500/15 grid place-items-center"><ShieldCheck size={23} className="text-red-400"/></div><div><h2 className="text-xl font-bold">Active Impounds</h2><p className="text-sm text-slate-400">Current vehicle inventory</p></div></div>
  <p className="text-xs text-slate-400">Imported balances and days held are recorded values, not automatically recalculated.</p>
  {error&&<p role="alert" className="text-red-300">{error}</p>}{message&&<p role="status" className="text-green-300">{message}</p>}
  {!signedIn?<form onSubmit={login} className="space-y-2">
   <label className="block">Staff email<input required type="email" value={email} onChange={e=>setEmail(e.target.value)} autoComplete="username" className="block w-full rounded bg-slate-800 p-2"/></label>
   <label className="block">Staff password<input required type="password" value={password} onChange={e=>setPassword(e.target.value)} autoComplete="current-password" className="block w-full rounded bg-slate-800 p-2"/></label>
   <button disabled={busy} className="rounded bg-red-600 px-3 py-2">Staff sign in</button>
  </form>:<>
   <div className="flex flex-wrap gap-3 text-sm">{!operationsClient&&<button onClick={lock}>Lock</button>}<button disabled={busy||!!edit} onClick={reload}>Refresh</button><button disabled={busy||!!edit} onClick={()=>void download(true)}>Export spreadsheet-safe CSV</button><button disabled={busy||!!edit} onClick={()=>void download(false)}>Export exact CSV</button></div>
   <p className="text-xs text-slate-400">Exact CSV preserves text verbatim. Spreadsheet-safe export prefixes formula-like values; neither changes stored records. Exports include all current imported rows.</p>
   <input aria-label="Search imported impounds" placeholder="Search call, VIN, plate, account, vehicle…" value={query} onChange={e=>setQuery(e.target.value)} className="block w-full rounded bg-slate-800 p-2"/>
   {edit&&<form onSubmit={save} className="space-y-2 rounded bg-slate-800 p-3" key={edit.source_call_id}>
    <h3 className="font-bold">Edit impound</h3>{IMPOUND_COLUMNS.map((label,i)=><label key={i} className="block">{label||'Additional source field'}<textarea name={'field'+i} required={i===0} rows={i===13?3:1} defaultValue={edit.current_values[i]} className="block w-full rounded bg-slate-900 p-2"/></label>)}
    <button disabled={busy} className="rounded bg-red-600 px-3 py-2">Save</button><button type="button" disabled={busy} onClick={()=>setEdit(null)} className="ml-3">Cancel</button>
   </form>}
   <p>{filtered.length} of {rows.length} imported records</p>
   {selected ? <article key={selected.source_call_id} className="rounded-2xl border border-slate-700 bg-slate-800/70 overflow-hidden">
    <div className="bg-gradient-to-br from-slate-700 to-slate-900 p-5 flex items-center gap-4"><div className="w-14 h-14 rounded-xl bg-slate-900/40 grid place-items-center"><Car size={30} className="text-slate-300"/></div><div><h3 className="font-bold text-xl">{selected.current_values[4]||'Vehicle not recorded'}</h3><p className="text-sm text-slate-300">Call #{selected.current_values[0]} · {selected.current_values[5]||'No plate'}</p><p className="text-xs font-mono text-slate-400">{selected.current_values[6]||'No VIN'}</p></div></div>
    <div className="p-4 space-y-4"><button disabled={busy||!!edit} onClick={()=>setSelected(null)} className="text-slate-400 flex items-center gap-2 text-sm"><ArrowLeft size={16}/> Back to active impounds</button>
    <div className="grid grid-cols-2 gap-2"><div className="rounded-xl bg-slate-900/70 p-3"><p className="text-xs text-slate-400">Total recorded</p><p className="font-bold text-lg">{selected.current_values[9]||'—'}</p></div><div className="rounded-xl bg-slate-900/70 p-3"><p className="text-xs text-slate-400">Balance due</p><p className="font-bold text-lg text-amber-400">{selected.current_values[10]||'—'}</p></div></div>
    <dl className="grid grid-cols-2 gap-3 text-sm">{[[7,'Impound date'],[8,'Days held (recorded)'],[11,'Storage lot'],[3,'Account'],[1,'Stock number'],[2,'Invoice number']].map(([i,label])=><div key={i}><dt className="text-slate-400 text-xs">{label}</dt><dd className="font-medium">{selected.current_values[Number(i)]||'Not recorded'}</dd></div>)}</dl>
    {selected.current_values[13]&&<div className="rounded-xl bg-slate-900/70 p-3"><h4 className="text-xs text-slate-400">Tasks</h4><p className="whitespace-pre-wrap">{selected.current_values[13]}</p></div>}
    <button disabled={busy||!!edit} onClick={()=>setEdit(selected)} className="rounded-xl bg-red-600 px-4 py-2 font-medium">Edit impound</button>
    <details className="text-xs text-slate-400"><summary>Additional source fields</summary>{IMPOUND_COLUMNS.map((label,i)=><p key={i} className="whitespace-pre-wrap">{label||'Additional source field'}: {selected.current_values[i]}</p>)}</details></div>
    </article> : filtered.map(row=><button type="button" className="w-full text-left rounded-2xl border border-slate-700 bg-slate-800/60 p-4 flex gap-3 items-center hover:bg-slate-800" key={row.source_call_id} disabled={busy||!!edit} onClick={()=>setSelected(row)}>
    <div className="w-11 h-11 rounded-xl bg-slate-700/60 grid place-items-center flex-shrink-0"><Car size={22} className="text-slate-400"/></div>
    <div className="min-w-0 flex-1"><h3 className="font-semibold text-white">{row.current_values[4]||'Vehicle not recorded'}</h3><p className="text-sm text-slate-400">Call #{row.current_values[0]} · {row.current_values[5]||'No plate'}</p><p className="text-xs font-mono text-slate-400">{row.current_values[6]||'No VIN'}</p><p className="text-sm mt-1">{row.current_values[7]||'No date'} · {row.current_values[8]||'—'} days (recorded) · {row.current_values[11]||'No lot'}</p><p className="text-sm">Total: {row.current_values[9]||'—'} · <span className="text-amber-400">Balance: {row.current_values[10]||'—'}</span></p></div><ChevronRight size={20} className="text-slate-500"/>
   </button>)} 
  </>}
 </section>;
}
