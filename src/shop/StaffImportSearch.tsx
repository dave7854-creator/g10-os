import { useEffect, useRef, useState } from 'react';
import { createClient, type SupabaseClient } from '@supabase/supabase-js';
import { ChevronRight, User, Car, Phone, Mail, MapPin, ArrowLeft } from 'lucide-react';
import type {RepairKey} from '../operations/StaffRepairEditor';
import {StaffVehicleBrowser,VehiclePriorWork} from '../operations/StaffVehicleBrowser';
import {parseCustomerLocation,customerLocationLabel,saveCustomerLocation} from '../operations/customerLocation';

export type SearchRow = { customer_id:string|null; first_name:string|null; last_name:string|null; phone:string|null;
  email:string|null; address:string|null; customer_name:string|null; company_name:string|null; customer_active:boolean|null; vehicle_id:string|null; vin:string|null; year:string|null;
  make:string|null; model:string|null; trim:string|null; mileage:number|null; vehicle_name:string|null; license_tag:string|null; license_state:string|null; engine:string|null; vehicle_active:boolean|null; customer_updated_at:string|null; vehicle_updated_at:string|null };

export function StaffImportSearch({ operationsClient, onOperationsLock,onOpenRepair }: { operationsClient?: SupabaseClient; onOperationsLock?: () => void; onOpenRepair?:(key:RepairKey)=>void } = {}) {
  // Separate memory-only auth session; never reuse the employee PIN session or
  // customer portal's credentials. The RPC itself enforces staff membership.
  const [client] = useState(() => operationsClient ?? createClient(import.meta.env.VITE_SUPABASE_URL, import.meta.env.VITE_SUPABASE_ANON_KEY, {
    auth:{persistSession:false, autoRefreshToken:false, detectSessionInUrl:false, storageKey:'fortpeck-staff-import'}
  }));
  const [signedIn,setSignedIn]=useState(!!operationsClient);
  const [email,setEmail]=useState('');
  const [password,setPassword]=useState('');
  const [query,setQuery]=useState('');
  const [rows,setRows]=useState<SearchRow[]>([]);
  const [searched,setSearched]=useState(false);
  const [selected,setSelected]=useState<SearchRow|null>(null);
  const [browse,setBrowse]=useState(!!operationsClient);
  const [busy,setBusy]=useState(false);
  const [error,setError]=useState('');
  const [message,setMessage]=useState('');
  const [edit,setEdit]=useState<{kind:'customer'|'vehicle';row:SearchRow|null;create:boolean}|null>(null);
  const request=useRef(0);
  const customerDirty=useRef(new Set<string>());
  useEffect(()=>{customerDirty.current.clear();},[edit]);
  useEffect(()=>()=>{ request.current++; if(!operationsClient) void client.auth.signOut({scope:'local'}); },[client,operationsClient]);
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
    e.preventDefault(); if(busy||query.trim().length<2)return;setBrowse(false);
    setBusy(true);setError('');setRows([]);setSearched(false);setSelected(null);const n=++request.current;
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
    if(onOperationsLock){onOperationsLock();return;}
    request.current++;setSignedIn(false);setRows([]);setPassword('');setQuery('');setSearched(false);setBusy(false);setError('');setEdit(null);setMessage('');
    void client.auth.signOut({scope:'local'});
  }
  async function save(e:React.FormEvent<HTMLFormElement>){
    e.preventDefault(); if(busy||!edit)return;
    const data=new FormData(e.currentTarget);const val=(k:string)=>String(data.get(k)??'').trim()||null;
    const row=edit.row;
    const simpleCustomer=!!operationsClient&&edit.kind==='customer';
    const createWithVehicle=simpleCustomer&&edit.create;
    const original=(k:keyof SearchRow)=>edit.create?null:row?.[k]??null;
    const field=(k:'first_name'|'last_name'|'customer_name'|'company_name'|'phone'|'email')=>simpleCustomer&&!edit.create&&!customerDirty.current.has(k)?original(k) as string|null:val(k);
    let address=val('address');
    if(simpleCustomer){
      const previous=original('address') as string|null;
      const parsed=parseCustomerLocation(previous);
      try{address=saveCustomerLocation(previous,customerDirty.current.has('address')?String(data.get('address')??''):previous??'',customerDirty.current.has('city')?String(data.get('city')??''):parsed.city,customerDirty.current.has('state')?String(data.get('state')??''):parsed.state);}catch(err){setError(err instanceof Error?err.message:'Check location details.');return;}
    }
    const active=simpleCustomer&&!edit.create&&!customerDirty.current.has('active')?row?.customer_active??null:val('active')==='true'?true:val('active')==='false'?false:null; const id=edit.create?null:edit.kind==='customer'?row?.customer_id:row?.vehicle_id;
    const expected=edit.create?null:edit.kind==='customer'?row?.customer_updated_at:row?.vehicle_updated_at;
    const mileage=val('mileage')===null?null:Number(val('mileage'));
    if(mileage!==null&&(!Number.isFinite(mileage)||mileage<0)){setError('Enter a valid nonnegative mileage.');return;}
    if(createWithVehicle&&!val('vin')&&!val('license_tag')&&(!val('make')||!val('model'))){setError('Enter the VIN, plate, or both vehicle make and model.');return;}
    setBusy(true);setError('');setMessage('');const n=++request.current;
    try {
      if(createWithVehicle){
        const result=await client.rpc('fortpeck_staff_create_customer_vehicle',{p_first:field('first_name'),p_last:field('last_name'),p_name:field('customer_name'),p_company:field('company_name'),p_phone:field('phone'),p_email:field('email'),p_address:address,p_active:active,p_vin:val('vin'),p_year:val('year'),p_make:val('make'),p_model:val('model'),p_trim:val('trim'),p_plate:val('license_tag'),p_plate_state:val('license_state'),p_engine:val('engine'),p_mileage:mileage});
        if(request.current!==n)return;
        if(result.error)throw result.error;
        const created=result.data as SearchRow|null;
        setEdit(null);setBrowse(false);
        if(!created?.customer_id||!created.vehicle_id){
          setRows([]);setSelected(null);setSearched(false);setMessage('Customer and vehicle saved. Search to view the linked records.');return;
        }
        // Use the exact newly-created linked row and server timestamps; do not rely on
        // a possibly ambiguous name or VIN search to identify the customer.
        setRows([created]);setSearched(true);setSelected(created);
        setQuery(([created.first_name,created.last_name].filter(Boolean).join(' ')||created.customer_name||created.company_name||created.vin||'').slice(0,120));
        setMessage('Customer and vehicle saved.');return;
      }
      const result=edit.kind==='customer'?await client.rpc('fortpeck_staff_save_customer',{p_id:id,p_expected:expected,p_first:field('first_name'),p_last:field('last_name'),p_name:field('customer_name'),p_company:field('company_name'),p_phone:field('phone'),p_email:field('email'),p_address:address,p_active:active}):await client.rpc('fortpeck_staff_save_vehicle',{p_id:id,p_expected:expected,p_customer_id:row?.customer_id??null,p_vin:val('vin'),p_year:val('year'),p_make:val('make'),p_model:val('model'),p_trim:val('trim'),p_name:val('vehicle_name'),p_plate:val('license_tag'),p_state:val('license_state'),p_engine:val('engine'),p_mileage:mileage,p_active:active});
      if(request.current!==n)return;
      if(result.error)throw result.error;
      setEdit(null);setSelected(null);setMessage('Saved.');
      const nextQuery=query.trim().length>=2?query.trim():(val('customer_name')||[val('first_name'),val('last_name')].filter(Boolean).join(' ')||val('company_name')||val('vin')||'');
      if(nextQuery.length>=2){setQuery(nextQuery);const fresh=await client.rpc('fortpeck_staff_import_search',{search_text:nextQuery});if(request.current===n){setRows((fresh.data??[]) as SearchRow[]);setSearched(!fresh.error);if(fresh.error)setError('Saved, but search refresh failed.');}}else{setRows([]);setSearched(false);}
    } catch (err){if(request.current===n)setError((err as {code?:string}).code==='40001'?'Record changed. Cancel and search again before editing.':'Unable to save. Check staff access and required fields.');}
    finally{if(request.current===n)setBusy(false);}
  }
  return <section className="space-y-4 text-white" aria-label="Imported customer search">
    <div className="flex items-center gap-3"><div className="w-11 h-11 rounded-2xl bg-cyan-500/15 grid place-items-center"><User className="text-cyan-400" size={23}/></div><div><h1 className="text-xl font-bold">Customers & Vehicles</h1><p className="text-slate-400 text-sm">Find customers and their vehicles</p></div></div>

    {message&&<p role="status" className="text-green-300">{message}</p>}
    {error&&<p role="alert" className="text-sm text-red-300">{error}</p>}
    {!signedIn?<form onSubmit={login} className="space-y-3">
      <label className="block">Staff email<input type="email" required value={email} onChange={e=>setEmail(e.target.value)} autoComplete="username" className="block w-full rounded bg-slate-800 p-3" /></label>
      <label className="block">Staff password<input type="password" required value={password} onChange={e=>setPassword(e.target.value)} autoComplete="current-password" className="block w-full rounded bg-slate-800 p-3"/></label>
      <button disabled={busy} className="rounded bg-red-600 px-4 py-2">{busy?'Signing in…':'Staff sign in'}</button>
    </form>:<>
      {!operationsClient&&<button type="button" className="underline text-sm" onClick={lock}>Lock staff search</button>}
      {operationsClient&&<div className="flex flex-wrap gap-2"><button disabled={busy||!!edit} onClick={()=>{setBrowse(true);setSelected(null);}} className={'rounded px-3 py-2 '+(browse?'bg-cyan-700':'bg-slate-800')}>Browse vehicles</button><button disabled={busy||!!edit} onClick={()=>{setBrowse(false);setSelected(null);}} className={'rounded px-3 py-2 '+(!browse?'bg-cyan-700':'bg-slate-800')}>Find customers</button></div>}
      <button disabled={busy} onClick={()=>{setBrowse(false);setEdit({kind:'customer',row:null,create:true});}} className="block rounded bg-cyan-700 px-4 py-2">{operationsClient?'Add customer & vehicle':'Add customer'}</button>
      {edit&&<form key={`${edit.kind}:${edit.create?'new':edit.row?.customer_id??''}:${edit.row?.vehicle_id??''}`} onChange={e=>{const name=(e.target as HTMLInputElement).name;if(edit.kind==='customer'&&name)customerDirty.current.add(name);}} onSubmit={save} className="rounded bg-slate-800 p-4 space-y-3">
        <h2 className="font-bold">{edit.create&&edit.kind==='customer'&&operationsClient?'Add customer & vehicle':(edit.create?'Add ':'Edit ')+edit.kind}</h2>
        {edit.kind==='customer'&&operationsClient ? <>
          <div className="grid grid-cols-2 gap-3">
            {([['first_name','First name'],['last_name','Last name']] as const).map(([k,label])=><label className="block" key={k}>{label}<input name={k} autoComplete={k==='first_name'?'given-name':'family-name'} defaultValue={edit.create?'':String(edit.row?.[k]??'')} className="block w-full rounded bg-slate-900 p-2"/></label>)}
          </div>
          {!edit.create&&!edit.row?.first_name&&!edit.row?.last_name&&<p className="text-sm text-slate-300">Existing name: {edit.row?.customer_name||edit.row?.company_name||'Not recorded'}</p>}
          <label className="block">Phone<input name="phone" type="tel" defaultValue={edit.create?'':edit.row?.phone??''} className="block w-full rounded bg-slate-900 p-2"/></label>
          {parseCustomerLocation(edit.create?null:edit.row?.address??null).structured ? <div className="grid grid-cols-3 gap-3">
            <label className="block col-span-2">City<input name="city" defaultValue={parseCustomerLocation(edit.create?null:edit.row?.address??null).city} className="block w-full rounded bg-slate-900 p-2"/></label>
            <label className="block">State<input name="state" maxLength={2} defaultValue={parseCustomerLocation(edit.create?null:edit.row?.address??null).state} className="block w-full rounded bg-slate-900 p-2 uppercase"/></label>
          </div>:<p className="text-sm text-slate-400">Original location cannot be split reliably. Open More details to view or update it.</p>}
          <label className="block">Email <span className="text-slate-400 text-sm">(optional)</span><input name="email" inputMode="email" defaultValue={edit.create?'':edit.row?.email??''} className="block w-full rounded bg-slate-900 p-2"/></label>
          <details className="rounded-xl bg-slate-900/60 p-3 space-y-3"><summary className="cursor-pointer font-medium">More details</summary>
            {([['customer_name','Display name'],['company_name','Company']] as const).map(([k,label])=><label key={k} className="block">{label}<input name={k} defaultValue={edit.create?'':String(edit.row?.[k]??'')} className="block w-full rounded bg-slate-900 p-2"/></label>)}
            <label className="block">Full address<textarea name="address" defaultValue={edit.create?'':edit.row?.address??''} className="block w-full rounded bg-slate-900 p-2" rows={2}/></label>
            <p className="text-xs text-slate-400">City and state edits keep the recorded street and ZIP. Edit Full address instead if those also need to change.</p>
            <label className="block">Active<select name="active" defaultValue={edit.create?'true':String(edit.row?.customer_active??'')} className="block rounded bg-slate-900 p-2"><option value="true">Active</option><option value="false">Inactive</option><option value="">Unknown</option></select></label>
          </details>
          {edit.create&&<fieldset className="border border-slate-600 rounded-xl p-3 space-y-3">
            <legend className="px-2 font-semibold"><span className="inline-flex items-center gap-2"><Car size={18} className="text-cyan-400"/> First vehicle</span></legend>
            <p className="text-sm text-slate-300">Enter a VIN, plate, or make and model. The vehicle will be saved to this customer.</p>
            <label className="block">VIN <span className="text-sm text-slate-400">(optional)</span><input name="vin" autoCapitalize="characters" className="block w-full rounded bg-slate-900 p-2"/></label>
            <div className="grid grid-cols-2 sm:grid-cols-3 gap-3">
              {([['year','Year'],['make','Make'],['model','Model'],['trim','Trim'],['engine','Engine']] as const).map(([k,label])=><label key={k} className="block">{label}<input name={k} inputMode={k==='year'?'numeric':undefined} className="block w-full rounded bg-slate-900 p-2"/></label>)}
            </div>
            <div className="grid grid-cols-3 gap-3"><label className="block col-span-2">Plate<input name="license_tag" className="block w-full rounded bg-slate-900 p-2"/></label><label className="block">Plate state<input name="license_state" maxLength={2} autoCapitalize="characters" className="block w-full rounded bg-slate-900 p-2 uppercase"/></label></div>
            <label className="block">Odometer (miles)<input name="mileage" type="number" min={0} step="any" className="block w-full rounded bg-slate-900 p-2"/></label>
          </fieldset>}
        </> : <>
        {(edit.kind==='customer'?[['first_name','First name'],['last_name','Last name'],['customer_name','Display name'],['company_name','Company'],['phone','Phone'],['email','Email'],['address','Address']]:[['vin','VIN'],['year','Year'],['make','Make'],['model','Model'],['trim','Trim'],['vehicle_name','Vehicle name'],['license_tag','Plate'],['license_state','Plate state'],['engine','Engine'],['mileage','Mileage']]).map(([k,label])=><label key={k} className="block">{label}<input name={k} type={k==='mileage'?'number':'text'} step={k==='mileage'?'any':undefined} min={k==='mileage'?0:undefined} defaultValue={edit.create?'':String(edit.row?.[k as keyof SearchRow]??'')} className="block w-full rounded bg-slate-900 p-2" /></label>)}
        <label className="block">Active<select name="active" defaultValue={edit.create?'true':String((edit.kind==='customer'?edit.row?.customer_active:edit.row?.vehicle_active)??'')} className="block rounded bg-slate-900 p-2"><option value="true">Active</option><option value="false">Inactive</option><option value="">Unknown</option></select></label>
        </>}
        <button disabled={busy} className="rounded bg-red-600 px-4 py-2">{busy?'Saving…':edit.kind==='customer'&&edit.create&&operationsClient?'Save customer & vehicle':'Save'}</button><button type="button" disabled={busy} onClick={()=>setEdit(null)} className="ml-3 underline">Cancel</button>
      </form>}
      <form onSubmit={search} className="space-y-2">
        <label className="block">Search customer name, phone, email, VIN or vehicle<input value={query} onChange={e=>setQuery(e.target.value)} minLength={2} maxLength={120} required className="block w-full rounded bg-slate-800 p-3" /></label>
        <button disabled={busy||query.trim().length<2} className="rounded bg-red-600 px-4 py-2">{busy?'Searching…':'Search'}</button>
      </form>
      {!browse&&searched&&<p className="text-sm text-slate-400">{rows.length===0?'No matches':rows.length===50?'Showing first 50 matches; refine your search.':rows.length+' matching records'}</p>}
      {operationsClient&&browse&&!edit ? <StaffVehicleBrowser client={client} onOpenRepair={onOpenRepair} onEdit={row=>{setSelected(row);setBrowse(false);}}/> : selected ? <article className="rounded-2xl border border-slate-700 bg-slate-800/70 p-4 space-y-4">
        <button disabled={busy||!!edit} onClick={()=>setSelected(null)} className="flex items-center gap-2 text-sm text-slate-400"><ArrowLeft size={16}/> Back to results</button>
        <div className="flex items-center gap-3"><div className="w-12 h-12 rounded-2xl bg-cyan-500/15 grid place-items-center"><User className="text-cyan-400" size={24}/></div><div><h2 className="font-bold text-lg">{(operationsClient?[selected.first_name,selected.last_name].filter(Boolean).join(' '):selected.customer_name)||selected.customer_name||[selected.first_name,selected.last_name].filter(Boolean).join(' ')||selected.company_name||'Unlinked vehicle'}</h2>{!operationsClient&&selected.company_name&&<p className="text-slate-400">{selected.company_name}</p>}</div></div>
        <div className="space-y-2 text-sm text-slate-300">
          <p className="flex gap-2"><Phone size={16}/>{selected.phone||'No phone recorded'}</p><p className="flex gap-2"><Mail size={16}/>{selected.email||'No email recorded'}</p><p className="flex gap-2"><MapPin size={16}/>{operationsClient?customerLocationLabel(selected.address):selected.address||'No address recorded'}</p>
          {operationsClient&&<details><summary className="cursor-pointer text-slate-400">More customer details</summary><p>Full address: {selected.address||'Not recorded'}</p>{selected.company_name&&<p>Company: {selected.company_name}</p>}{selected.customer_name&&<p>Display name: {selected.customer_name}</p>}</details>}
          {selected.customer_active===false&&<p className="text-amber-400">Inactive customer</p>}
        </div>
        {selected.vehicle_id&&<div className="rounded-xl bg-slate-900/70 p-4 space-y-2"><h3 className="flex gap-2 font-bold"><Car size={21} className="text-cyan-400"/>{[selected.year,selected.make,selected.model,selected.trim].filter(Boolean).join(' ')||selected.vehicle_name||'Vehicle'}</h3><p className="text-sm">VIN: <span className="font-mono">{selected.vin||'Not recorded'}</span></p><p className="text-sm">Plate: {selected.license_tag||'Not recorded'} {selected.license_state||''}</p>{selected.engine&&<p className="text-sm">Engine: {selected.engine}</p>}{selected.mileage!==null&&<p className="text-sm">Mileage: {selected.mileage}</p>}{selected.vehicle_active===false&&<p className="text-amber-400 text-sm">Inactive vehicle</p>}</div>}
        <div className="flex gap-2 flex-wrap">{selected.customer_id&&<><button disabled={busy||!!edit} onClick={()=>setEdit({kind:'customer',row:selected,create:false})} className="rounded-xl bg-cyan-700 px-3 py-2 font-medium text-sm">Edit customer</button><button disabled={busy||!!edit} onClick={()=>setEdit({kind:'vehicle',row:selected,create:true})} className="rounded-xl bg-slate-700 px-3 py-2 text-sm">Add vehicle</button></>}{selected.vehicle_id&&<button disabled={busy||!!edit} onClick={()=>setEdit({kind:'vehicle',row:selected,create:false})} className="rounded-xl bg-slate-700 px-3 py-2 text-sm">Edit vehicle</button>}</div>
        {operationsClient&&selected.vehicle_id&&<VehiclePriorWork key={selected.vehicle_id} client={client} vehicleId={selected.vehicle_id} onOpenRepair={onOpenRepair}/>}
      </article> : <div className="grid gap-2">
        {rows.map(row=><button type="button" disabled={busy||!!edit} onClick={()=>setSelected(row)} key={JSON.stringify([row.customer_id,row.vehicle_id])} className="flex gap-3 items-center text-left rounded-2xl border border-slate-700 bg-slate-800/60 p-4 hover:bg-slate-800">
          <div className="w-11 h-11 rounded-xl bg-cyan-500/15 grid place-items-center flex-shrink-0"><User size={20} className="text-cyan-400"/></div>
          <div className="min-w-0 flex-1"><h2 className="font-semibold text-white">{(operationsClient?[row.first_name,row.last_name].filter(Boolean).join(' '):row.customer_name)||row.customer_name||[row.first_name,row.last_name].filter(Boolean).join(' ')||row.company_name||'Unlinked vehicle'}</h2><p className="text-sm text-slate-400">{row.phone||row.email||'No contact recorded'}</p>{row.vehicle_id&&<p className="text-sm mt-1">{[row.year,row.make,row.model].filter(Boolean).join(' ')} · {row.vin||row.license_tag||'No VIN/plate'}</p>}</div><ChevronRight size={20} className="text-slate-500"/>
        </button>)}
      </div>}
    </>}
  </section>;
}
