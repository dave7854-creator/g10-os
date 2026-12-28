import {useState} from 'react';
import type {SupabaseClient} from '@supabase/supabase-js';
import {Plus} from 'lucide-react';
import {StaffRepairWorkboard} from './StaffRepairWorkboard';
import {StaffRepairHistory} from './StaffRepairHistory';
import {StaffRepairEditor,type RepairKey} from './StaffRepairEditor';
export function StaffRepairOrders({client}:{client:SupabaseClient}){
 const [record,setRecord]=useState<RepairKey|null>(null),[message,setMessage]=useState('');
 if(record)return <StaffRepairEditor client={client} record={record} onClose={()=>setRecord(null)} onSaved={()=>{setRecord(null);setMessage('Work order saved.');}}/>;
 return <section className="space-y-4 min-w-0">
 <div className="flex items-center justify-between gap-3"><h2 className="text-xl font-bold">Repair Work Orders</h2><button type="button" aria-label="New work order" title="New work order" onClick={()=>{setMessage('');setRecord({kind:'Operations',id:null});}} className="grid place-items-center w-11 h-11 rounded-xl bg-red-600"><Plus size={25}/></button></div>
 {message&&<p role="status" className="text-green-300">{message}</p>}
 <StaffRepairWorkboard client={client} onEdit={key=>{setMessage('');setRecord(key);}} fallback={<StaffRepairHistory client={client} browse/>}/>
 </section>;
}
