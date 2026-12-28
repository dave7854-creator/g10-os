import {useEffect,useRef,useState} from 'react';
import type {SupabaseClient} from '@supabase/supabase-js';
import {Plus} from 'lucide-react';
import {StaffRepairWorkboard} from './StaffRepairWorkboard';
import {StaffRepairHistory} from './StaffRepairHistory';
type Match={customer_id:string|null;vehicle_id:string|null;customer_name:string|null;first_name:string|null;last_name:string|null;company_name:string|null;year:string|null;make:string|null;model:string|null;vin:string|null};
export type Order={id:string;work_order_number:string;customer_id:string;vehicle_id:string;customer_name:string;vehicle_label:string;description:string;notes:string|null;status:string;updated_at:string;created_at:string};
const statuses=['estimate','approved','in_progress','waiting_parts','completed','cancelled'];
type Selection={customer_id:string;vehicle_id:string;label:string};
export function StaffRepairOrders({client}:{client:SupabaseClient}){
 const [orders,setOrders]=useState<Order[]>([]),[query,setQuery]=useState(''),[matches,setMatches]=useState<Match[]>([]);
 const [selection,setSelection]=useState<Selection|null>(null),[edit,setEdit]=useState<Order|null>(null),[show,setShow]=useState(false);
 const [busy,setBusy]=useState(false),[error,setError]=useState(''),[message,setMessage]=useState('');
 const request=useRef(0);
 useEffect(()=>{void reload();return()=>{request.current++;};},[client]);
 async function readOrders(n:number){const result=await client.rpc('fortpeck_staff_repair_orders');if(result.error)throw result.error;if(request.current===n)setOrders((result.data??[]) as Order[]);}
 async function reload(){const n=++request.current;setBusy(true);setError('');try{await readOrders(n);}catch{if(request.current===n)setError('Could not load work orders.');}finally{if(request.current===n)setBusy(false);}}
 function begin(row:Order|null){setEdit(row);setShow(true);setSelection(row?{customer_id:row.customer_id,vehicle_id:row.vehicle_id,label:row.customer_name+' / '+row.vehicle_label}:null);setMatches([]);setQuery('');setMessage('');setError('');}
 async function search(e:React.FormEvent){e.preventDefault();if(busy||query.trim().length<2)return;const n=++request.current;setBusy(true);setError('');
 try{const r=await client.rpc('fortpeck_staff_import_search',{search_text:query.trim()});if(r.error)throw r.error;if(request.current===n)setMatches((r.data??[]) as Match[]);}catch{if(request.current===n)setError('Customer/vehicle search failed.');}finally{if(request.current===n)setBusy(false);}}
 async function save(e:React.FormEvent<HTMLFormElement>){e.preventDefault();if(busy||!selection)return;const d=new FormData(e.currentTarget);const n=++request.current;setBusy(true);setError('');setMessage('');
 try{const r=await client.rpc('fortpeck_staff_save_repair_order',{p_id:edit?.id??null,p_expected:edit?.updated_at??null,p_customer:selection.customer_id,p_vehicle:selection.vehicle_id,p_description:String(d.get('description')??''),p_notes:String(d.get('notes')??''),p_status:String(d.get('status')??'estimate')});if(r.error)throw r.error;
 if(request.current!==n)return;setShow(false);setMessage('Saved new work-order information.');try{await readOrders(n);}catch{if(request.current===n)setError('Saved but refresh failed.');}}
 catch(e){if(request.current===n)setError((e as {code?:string}).code==='40001'?'Record changed. Refresh before editing.':'Unable to save. Verify selection and description.');}finally{if(request.current===n)setBusy(false);}}
 return <section className="space-y-4">
 <div className="flex items-center justify-between gap-3"><h2 className="text-xl font-bold">Repair Work Orders</h2><button type="button" aria-label="New work order" title="New work order" disabled={busy||show} onClick={()=>begin(null)} className="grid place-items-center w-11 h-11 rounded-xl bg-red-600 disabled:opacity-50"><Plus size={25}/></button></div>
 {error&&<p role="alert" className="text-red-300">{error}</p>}{message&&<p role="status" className="text-green-300">{message}</p>}
 
 {show&&<div className="bg-slate-800 rounded p-3 space-y-3">
 <h3 className="font-bold">{edit?'Edit '+edit.work_order_number:'Create new work order'}</h3>
 <form onSubmit={search} className="space-y-2"><label>Find customer or vehicle<input className="block bg-slate-900 rounded p-2 w-full" required minLength={2} value={query} onChange={e=>setQuery(e.target.value)}/></label><button disabled={busy} className="underline">Find</button></form>
 {matches.filter(m=>m.customer_id&&m.vehicle_id).map(m=>{const label=(m.customer_name||[m.first_name,m.last_name].filter(Boolean).join(' ')||m.company_name||'Customer')+' / '+[m.year,m.make,m.model,m.vin].filter(Boolean).join(' ');return <button key={m.vehicle_id!} disabled={busy} className="block text-left bg-slate-900 rounded p-2 w-full" onClick={()=>setSelection({customer_id:m.customer_id!,vehicle_id:m.vehicle_id!,label})}>{label}</button>;})}
 <p>{selection?'Selected: '+selection.label:'Select a linked customer and vehicle.'}</p>
 <form onSubmit={save} className="space-y-2" key={edit?.id??'new'}>
 <label className="block">Requested repairs / description<textarea name="description" required defaultValue={edit?.description??''} className="block bg-slate-900 rounded p-2 w-full"/></label>
 <label className="block">Notes<textarea name="notes" defaultValue={edit?.notes??''} className="block bg-slate-900 rounded p-2 w-full"/></label>
 <label className="block">Status<select name="status" defaultValue={edit?.status??'estimate'} className="block bg-slate-900 rounded p-2">{statuses.map(s=><option key={s} value={s}>{s.replace(/_/g,' ')}</option>)}</select></label>
 <button disabled={busy||!selection} className="rounded bg-red-600 p-2">Save</button><button type="button" disabled={busy} onClick={()=>setShow(false)} className="ml-3">Cancel</button></form>
 </div>}
 {!show&&<StaffRepairWorkboard client={client} onEdit={begin} fallback={<>
 {orders.length>0&&<div className="flex items-center justify-between"><h3 className="font-bold">Operations work orders</h3><button disabled={busy||show} onClick={reload} className="text-sm underline">Refresh</button></div>}{orders.map(o=><article className="rounded bg-slate-800 p-3" key={o.id}><h3 className="font-bold">{o.work_order_number} · {o.customer_name}</h3><p>{o.vehicle_label}</p><p className="whitespace-pre-wrap">{o.description}</p><p className="text-slate-400">{['completed','cancelled'].includes(o.status)?'Closed · ':'Active · '}{o.status.replace(/_/g,' ')}</p><button disabled={busy||show} className="underline" onClick={()=>begin(o)}>Edit</button></article>)}
 <StaffRepairHistory client={client} browse/>
</>}/>}
 </section>;
}
