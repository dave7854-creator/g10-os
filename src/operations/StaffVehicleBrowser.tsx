import {useEffect,useRef,useState} from 'react';
import type {SupabaseClient} from '@supabase/supabase-js';
import {Car,ChevronRight,ArrowLeft} from 'lucide-react';
import type {RepairKey} from './StaffRepairEditor';
import type {SearchRow} from '../shop/StaffImportSearch';
type VehicleRow=SearchRow&{last_repair_date:string|null;total_count:number};
type HistoryRow={source_kind:string;record_id:string;work_order_number:string|null;source_date:string|null;source_status:string|null;description:string|null;line_count:number};
type Detail={order:Record<string,unknown>;lines:Record<string,unknown>[]};
const text=(v:unknown)=>v===null||v===undefined?'':String(v);
export function VehiclePriorWork({client,vehicleId,onOpenRepair}:{client:SupabaseClient;vehicleId:string;onOpenRepair?:(key:RepairKey)=>void}){
 const [rows,setRows]=useState<HistoryRow[]>([]),[offset,setOffset]=useState(0),[error,setError]=useState(''),[busy,setBusy]=useState(true),[detail,setDetail]=useState<Detail|null>(null);
 const seq=useRef(0);
 useEffect(()=>{const n=++seq.current;setBusy(true);setError('');setRows([]);setDetail(null);
 void(async()=>{try{const r=await client.rpc('fortpeck_staff_vehicle_history',{p_vehicle:vehicleId,p_offset:offset,p_limit:25});if(r.error)throw r.error;if(seq.current===n)setRows((r.data??[]) as HistoryRow[]);}catch{if(seq.current===n)setError('Could not load prior work.');}finally{if(seq.current===n)setBusy(false);}})();
 return()=>{seq.current++;};},[client,vehicleId,offset]);
 async function open(r:HistoryRow){if(busy)return;if(onOpenRepair){onOpenRepair({kind:r.source_kind==='TRACS'?'TRACS':'Operations',id:r.record_id});return;}if(r.source_kind!=='TRACS')return;const n=++seq.current;setBusy(true);setError('');
 try{const result=await client.rpc('fortpeck_staff_tracs_history_detail',{p_id:r.record_id});if(result.error||!result.data)throw Error();if(seq.current===n)setDetail(result.data as Detail);}catch{if(seq.current===n)setError('Could not load original work order.');}finally{if(seq.current===n)setBusy(false);}}
 return <section className="space-y-2 rounded-xl bg-slate-900/70 p-3">
 <h3 className="font-bold">Prior repair work</h3>{error&&<p role="alert" className="text-red-300">{error}</p>}
 {busy&&<p className="text-sm text-slate-400">Loading history…</p>}{!busy&&!rows.length&&!error&&<p className="text-sm text-slate-400">No work orders on this vehicle.</p>}
 {detail&&<article className="rounded-xl bg-slate-800 p-3"><button onClick={()=>setDetail(null)} className="underline text-sm">Close invoice details</button><h4 className="font-bold">Work order {text(detail.order.WoNumber)}</h4><p className="text-sm">{text(detail.order.CreatedOn)} · {text(detail.order.Status)}</p><p className="whitespace-pre-wrap">{text(detail.order.Note)}</p>
 <div className="space-y-1">{detail.lines.map((line,i)=><div key={i} className="text-sm border-t border-slate-700 pt-1">{text(line.Description)||text(line.DisplayItem)||'Line item'} {line.Total!==null&&line.Total!==undefined&&line.Total!==''&&<span className="float-right">{text(line.Total)}</span>}</div>)}</div>
 <details className="text-xs text-slate-400"><summary>Original source fields</summary><pre className="whitespace-pre-wrap break-all">{JSON.stringify(detail,null,2)}</pre></details></article>}
 {rows.map(r=><article key={r.source_kind+'-'+r.record_id} className="rounded-xl bg-slate-800 p-3"><div className="flex justify-between"><strong>WO {r.work_order_number||r.record_id}</strong><span className="text-sm text-slate-400">{r.source_status}</span></div><p className="text-sm text-slate-400">{r.source_date||'Date not recorded'}</p><p className="text-sm whitespace-pre-wrap">{r.description||'No description'}</p>{(r.source_kind==='TRACS'||onOpenRepair)&&<button type="button" disabled={busy} onClick={()=>void open(r)} className="underline text-sm">{onOpenRepair?'Open work order':'View work order ('+r.line_count+' lines)'}</button>}</article>)}
 <div className="flex gap-3"><button disabled={busy||offset===0} onClick={()=>setOffset(v=>Math.max(0,v-25))} className="underline disabled:opacity-40">Previous</button><button disabled={busy||rows.length<25} onClick={()=>setOffset(v=>v+25)} className="underline disabled:opacity-40">More</button></div>
 </section>;
}
export function StaffVehicleBrowser({client,onEdit,onOpenRepair}:{client:SupabaseClient;onEdit:(row:SearchRow)=>void;onOpenRepair?:(key:RepairKey)=>void}){
 const [sort,setSort]=useState('vehicle'),[offset,setOffset]=useState(0),[rows,setRows]=useState<VehicleRow[]>([]),[selected,setSelected]=useState<VehicleRow|null>(null);
 const [busy,setBusy]=useState(true),[error,setError]=useState('');const seq=useRef(0);
 useEffect(()=>{const n=++seq.current;setBusy(true);setError('');setRows([]);setSelected(null);
 void(async()=>{try{const r=await client.rpc('fortpeck_staff_vehicle_list',{p_sort:sort,p_offset:offset,p_limit:25});if(r.error)throw r.error;if(seq.current===n)setRows((r.data??[]) as VehicleRow[]);}catch{if(seq.current===n)setError('Vehicle list is not available. Confirm list migration and staff access.');}finally{if(seq.current===n)setBusy(false);}})();return()=>{seq.current++;};},[client,sort,offset]);
 const label=(r:VehicleRow)=>[r.year,r.make,r.model,r.trim].filter(Boolean).join(' ')||r.vehicle_name||'Vehicle';
 const total=rows[0]?.total_count??0;
 if(selected&&selected.vehicle_id)return <article className="rounded-2xl border border-slate-700 bg-slate-800/60 p-4 space-y-3"><button onClick={()=>setSelected(null)} className="flex gap-2 items-center text-sm text-slate-400"><ArrowLeft size={16}/> Back to vehicles</button><h3 className="font-bold text-xl">{label(selected)}</h3><p>VIN: <span className="font-mono">{selected.vin||'Not recorded'}</span></p><p>Plate: {selected.license_tag||'Not recorded'} {selected.license_state||''}</p><p>Customer: {selected.customer_name||[selected.first_name,selected.last_name].filter(Boolean).join(' ')||selected.company_name||'Unlinked'}</p>{selected.mileage!==null&&<p>Mileage: {selected.mileage}</p>}{selected.engine&&<p>Engine: {selected.engine}</p>}<button onClick={()=>onEdit(selected)} className="bg-cyan-700 rounded-xl px-3 py-2">View / edit vehicle and customer</button><VehiclePriorWork key={selected.vehicle_id} client={client} vehicleId={selected.vehicle_id} onOpenRepair={onOpenRepair}/></article>;
 return <section className="space-y-3"><div className="flex flex-wrap gap-3 items-center"><label>Sort vehicles <select value={sort} onChange={e=>{setSort(e.target.value);setOffset(0);}} className="bg-slate-800 rounded p-2"><option value="vehicle">Year / make / model</option><option value="customer">Customer</option><option value="vin">VIN</option><option value="last_repair">Most recent repair record</option></select></label></div>
 {error&&<p role="alert" className="text-red-300">{error}</p>}{busy&&<p>Loading vehicles…</p>}
 {!busy&&!error&&<p className="text-slate-400 text-sm">{rows.length?offset+1:0}–{offset+rows.length} of {total} vehicles</p>}
 {rows.map(r=><button type="button" className="w-full p-4 rounded-2xl bg-slate-800/60 border border-slate-700 flex items-center gap-3 text-left" key={r.vehicle_id} onClick={()=>setSelected(r)}><div className="w-11 h-11 rounded-xl grid place-items-center bg-cyan-500/15"><Car className="text-cyan-400" size={22}/></div><div className="flex-1 min-w-0"><h3 className="font-bold">{label(r)}</h3><p className="text-sm text-slate-400">{r.customer_name||[r.first_name,r.last_name].filter(Boolean).join(' ')||r.company_name||'Unlinked customer'}</p><p className="text-xs font-mono text-slate-400">{r.vin||'No VIN'} · {r.license_tag||'No plate'}</p><p className="text-xs text-slate-400">Latest recorded work: {r.last_repair_date||'Not recorded'}</p></div><ChevronRight size={20} className="text-slate-400"/></button>)}
 <div className="flex gap-3"><button disabled={busy||offset===0} onClick={()=>setOffset(v=>Math.max(0,v-25))} className="underline disabled:opacity-40">Previous</button><button disabled={busy||offset+rows.length>=total} onClick={()=>setOffset(v=>v+25)} className="underline disabled:opacity-40">Next</button></div></section>;
}
