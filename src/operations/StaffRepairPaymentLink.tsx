import {useState} from 'react';
import type {SupabaseClient} from '@supabase/supabase-js';
import type {RepairKey} from './StaffRepairEditor';
type Quote={amount_cents:number;currency:'USD';work_order_number:string;revision:string;balance:number};
type Result={mode:'configuration_required'|'sandbox_ready'|'sandbox_link';quote:Quote;url?:string};
export function StaffRepairPaymentLink({client,record}:{client:SupabaseClient;record:RepairKey}){
 const [result,setResult]=useState<Result|null>(null),[busy,setBusy]=useState(false),[message,setMessage]=useState('');
 async function run(create=false){if(busy||!record.id||record.kind!=='Operations')return;setBusy(true);setMessage('');
 try{const r=await client.functions.invoke('operations-payment-link',{body:{kind:record.kind,recordId:record.id,action:create?'create_sandbox_test_link':'prepare',expectedRevision:result?.quote.revision,expectedAmountCents:result?.quote.amount_cents}});if(r.error||!r.data?.quote)throw Error();setResult(r.data as Result);}
 catch{setResult(null);setMessage('Payment link is unavailable. Save a current invoice with a positive balance and check the payment provider setup.');}finally{setBusy(false);}}
 if(!record.id||record.kind!=='Operations')return <p className="text-xs text-slate-400">Online payment links require a saved current invoice; archived balances are not authorized for collection.</p>;
 return <div className="space-y-2 rounded border border-slate-700 p-3"><button type="button" disabled={busy} onClick={()=>void run()} className="rounded bg-slate-700 px-3 py-2">Prepare payment link</button><p className="text-xs text-slate-400">Payment links are in sandbox testing only. No customer message or live charge will be sent.</p>
 {message&&<p role="status" className="text-sm">{message}</p>}
 {result&&<><p>Saved invoice balance: {new Intl.NumberFormat('en-US',{style:'currency',currency:'USD'}).format(result.quote.amount_cents/100)}</p>
 {result.mode==='configuration_required'&&<p className="text-sm text-amber-300">Square sandbox setup required. No payment link created.</p>}
 {result.mode==='sandbox_ready'&&<button type="button" disabled={busy} onClick={()=>void run(true)} className="rounded bg-cyan-700 p-2">Create TEST link</button>}
 {result.mode==='sandbox_link'&&result.url&&<><p className="text-amber-300 text-sm">TEST ONLY — do not send to a customer.</p><input readOnly value={result.url} aria-label="Sandbox payment link" onFocus={e=>e.currentTarget.select()} className="w-full rounded bg-slate-900 p-2"/><button type="button" className="underline" onClick={()=>{void navigator.clipboard.writeText(result.url!).then(()=>setMessage('Test link copied.')).catch(()=>setMessage('Select and copy the test link manually.'));}}>Copy test link</button></>}
 </>}
 </div>;
}
