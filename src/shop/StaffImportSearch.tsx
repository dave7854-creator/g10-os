import { useEffect, useRef, useState } from 'react';
import { createClient } from '@supabase/supabase-js';

type SearchRow = { customer_id:string|null; first_name:string|null; last_name:string|null; phone:string|null;
  email:string|null; address:string|null; customer_name:string|null; company_name:string|null; customer_active:boolean|null; vehicle_id:string|null; vin:string|null; year:string|null;
  make:string|null; model:string|null; trim:string|null; mileage:number|null; vehicle_name:string|null; license_tag:string|null; license_state:string|null; engine:string|null; vehicle_active:boolean|null };

export function StaffImportSearch() {
  // Separate memory-only auth session; never reuse the employee PIN session or
  // customer portal's credentials. The RPC itself enforces staff membership.
  const [client] = useState(() => createClient(import.meta.env.VITE_SUPABASE_URL, import.meta.env.VITE_SUPABASE_ANON_KEY, {
    auth:{persistSession:false, autoRefreshToken:false, detectSessionInUrl:false, storageKey:'fortpeck-staff-import'}
  }));
  const [signedIn,setSignedIn]=useState(false);
  const [email,setEmail]=useState('');
  const [password,setPassword]=useState('');
  const [query,setQuery]=useState('');
  const [rows,setRows]=useState<SearchRow[]>([]);
  const [searched,setSearched]=useState(false);
  const [busy,setBusy]=useState(false);
  const [error,setError]=useState('');
  const request=useRef(0);
  useEffect(()=>()=>{ request.current++; void client.auth.signOut({scope:'local'}); },[client]);
  async function login(e:React.FormEvent) {
    e.preventDefault(); if(busy)return;
    setBusy(true);setError('');const n=++request.current;
    try {
      const signIn=await client.auth.signInWithPassword({email:email.trim(),password});
      if(request.current!==n)return;
      if(signIn.error)throw signIn.error;
      // Validate membership before showing search without requesting records:
      // an authorized RPC must reject a one-character query with input error.
      const check=await client.rpc('fortpeck_staff_import_search',{search_text:''});
      if(request.current!==n)return;
      if(check.error?.code!=='22023')throw new Error('Staff access is not enabled.');
      setSignedIn(true);
    } catch {
      void client.auth.signOut({scope:'local'});
      if(request.current===n)setError('Unable to sign in to staff search. Verify account access with your administrator.');
    } finally {if(request.current===n){setPassword('');setBusy(false);}}
  }
  async function search(e:React.FormEvent) {
    e.preventDefault(); if(busy||query.trim().length<2)return;
    setBusy(true);setError('');setRows([]);setSearched(false);const n=++request.current;
    try {
      const result=await client.rpc('fortpeck_staff_import_search',{search_text:query.trim()});
      if(request.current!==n)return;
      if(result.error)throw result.error;
      setRows((result.data??[]) as SearchRow[]);setSearched(true);
    } catch {
      if(request.current===n)setError('Search failed. Confirm your staff access and connection; no records were returned.');
    } finally {if(request.current===n)setBusy(false);}
  }
  function lock(){
    request.current++;setSignedIn(false);setRows([]);setPassword('');setQuery('');setSearched(false);setBusy(false);setError('');
    void client.auth.signOut({scope:'local'});
  }
  return <section className="space-y-4 text-white" aria-label="Imported customer search">
    <h1 className="text-xl font-bold">Imported Customers & Vehicles</h1>
    <p className="text-sm text-slate-400">Staff-only, read-only lookup. Imported records do not activate customer portals.</p>
    {error&&<p role="alert" className="text-sm text-red-300">{error}</p>}
    {!signedIn?<form onSubmit={login} className="space-y-3">
      <label className="block">Staff email<input type="email" required value={email} onChange={e=>setEmail(e.target.value)} autoComplete="username" className="block w-full rounded bg-slate-800 p-3" /></label>
      <label className="block">Staff password<input type="password" required value={password} onChange={e=>setPassword(e.target.value)} autoComplete="current-password" className="block w-full rounded bg-slate-800 p-3"/></label>
      <button disabled={busy} className="rounded bg-red-600 px-4 py-2">{busy?'Signing in…':'Staff sign in'}</button>
    </form>:<>
      <button type="button" className="underline text-sm" onClick={lock}>Lock staff search</button>
      <form onSubmit={search} className="space-y-2">
        <label className="block">Search customer name, phone, email, VIN or vehicle<input value={query} onChange={e=>setQuery(e.target.value)} minLength={2} maxLength={120} required className="block w-full rounded bg-slate-800 p-3" /></label>
        <button disabled={busy||query.trim().length<2} className="rounded bg-red-600 px-4 py-2">{busy?'Searching…':'Search'}</button>
      </form>
      {searched&&<p className="text-sm text-slate-400">{rows.length===0?'No matches':rows.length===50?'Showing first 50 matches; refine your search.':rows.length+' matching records'}</p>}
      <div className="grid gap-2">
        {rows.map(r=><article key={JSON.stringify([r.customer_id,r.vehicle_id])} className="rounded bg-slate-800 p-3">
          <h2 className="font-semibold">{r.customer_name||[r.first_name,r.last_name].filter(Boolean).join(' ')||r.company_name||'Customer not linked'}</h2>
          {r.company_name&&<p>{r.company_name}</p>}{r.customer_active===false&&<p className="text-slate-400">Inactive customer</p>}<p>{r.phone||''} {r.email||''}</p><p>{r.address||''}</p>
          {r.vehicle_id&&<><p className="mt-2 font-semibold">{[r.year,r.make,r.model,r.trim].filter(Boolean).join(' ')}</p><p>VIN: {r.vin||'Unknown'}</p>{r.license_tag&&<p>Plate: {r.license_tag} {r.license_state||''}</p>}{r.engine&&<p>Engine: {r.engine}</p>}{r.vehicle_active===false&&<p className="text-slate-400">Inactive vehicle</p>}{r.mileage!==null&&<p>Mileage: {r.mileage}</p>}</>}
        </article>)}
      </div>
    </>}
  </section>;
}
