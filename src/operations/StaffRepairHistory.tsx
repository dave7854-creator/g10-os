import {useEffect,useRef,useState} from 'react';
import type {SupabaseClient} from '@supabase/supabase-js';
type RecordRow={source_id:string;work_order_number:string|null;source_status:string|null;source_created_on:string|null;customer_label:string;vehicle_label:string;line_count:number};
type Detail={order:Record<string,unknown>;lines:Record<string,unknown>[]};
export function StaffRepairHistory({client}:{client:SupabaseClient}){
 const [query,setQuery]=useState(''),[records,setRecords]=useState<RecordRow[]>([]),[detail,setDetail]=useState<Detail|null>(null),[searched,setSearched]=useState(false),[busy,setBusy]=useState(false),[error,setError]=useState('');
 const seq=useRef(0);useEffect(()=>()=>{seq.current++;},[]);
 async function search(e:React.FormEvent){e.preventDefault();if(busy||query.trim().length<2)return;const n=++seq.current;setBusy(true);setError('');setRecords([]);setDetail(null);setSearched(false);
 try{const r=await client.rpc('fortpeck_staff_tracs_history_search',{p_query:query.trim()});if(r.error)throw r.error;if(seq.current===n){setRecords((r.data??[]) as RecordRow[]);setSearched(true);}}catch{if(seq.current===n)setError('History is not accessible yet. Confirm archived data and staff authorization.');}finally{if(seq.current===n)setBusy(false);}}
 async function open(id:string){if(busy)return;setBusy(true);setError('');setDetail(null);const n=++seq.current;
 try{const r=await client.rpc('fortpeck_staff_tracs_history_detail',{p_id:id});if(r.error||!r.data)throw Error('not available');if(seq.current===n)setDetail(r.data as Detail);}catch{if(seq.current===n)setError('Unable to load original record.');}finally{if(seq.current===n)setBusy(false);}}
 const value=(v:unknown)=>v===null||v===undefined?'':String(v);
 return <section className="space-y-4">
 <h2 className="text-xl font-bold">Historical Repair Records</h2><p className="text-sm text-slate-400">Read-only original NAPA TRACS work orders and line items. Historical status, dates and amounts remain as exported; no accounting or invoice reconstruction.</p>
 {error&&<p role="alert" className="text-red-300">{error}</p>}
 <form onSubmit={search} className="space-y-2"><label className="block">Search customer, VIN, work order, plate or status<input required minLength={2} maxLength={120} value={query} onChange={e=>setQuery(e.target.value)} className="block w-full rounded bg-slate-800 p-3"/></label><button disabled={busy} className="rounded bg-red-600 p-2">Search</button></form>
 {searched&&<p>{records.length===100?'First 100 matches. Refine search.':records.length+' matches'}</p>}
 {detail&&<article className="bg-slate-800 rounded p-4 space-y-3">
 <div className="flex justify-between"><h3 className="font-bold">Original work order {value(detail.order.WoNumber)}</h3><button onClick={()=>setDetail(null)}>Close</button></div>
 <p>{value(detail.order.Status)} · {value(detail.order.CreatedOn)}</p><p className="whitespace-pre-wrap">{value(detail.order.Note)}</p>
 <details><summary>All original work order fields</summary><dl>{Object.entries(detail.order).map(([k,v])=><div className="grid grid-cols-2 gap-2 text-sm" key={k}><dt>{k}</dt><dd className="whitespace-pre-wrap break-all">{value(v)}</dd></div>)}</dl></details>
 <h4 className="font-bold">Original line items ({detail.lines.length})</h4>
 {detail.lines.map((l,i)=><details key={i} className="rounded bg-slate-900 p-2"><summary>{value(l.Description)||value(l.DisplayItem)||value(l.ItemType)||'Original line item'} · {value(l.Total)}</summary><dl>{Object.entries(l).map(([k,v])=><div key={k} className="grid grid-cols-2 gap-2 text-sm"><dt>{k}</dt><dd className="whitespace-pre-wrap break-all">{value(v)}</dd></div>)}</dl></details>)}
 </article>}
 {records.map(r=><button onClick={()=>void open(r.source_id)} disabled={busy} key={r.source_id} className="block text-left rounded bg-slate-800 w-full p-3"><strong>WO {r.work_order_number??r.source_id} · {r.customer_label}</strong><p>{r.vehicle_label}</p><p className="text-sm text-slate-400">{r.source_status} · {r.source_created_on} · {r.line_count} lines</p></button>)}
 </section>;
}
