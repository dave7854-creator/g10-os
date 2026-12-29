import {useState} from 'react';
import type {SupabaseClient} from '@supabase/supabase-js';
import type {RepairKey} from './StaffRepairEditor';
type Quote={amount_cents:number;currency:'USD';work_order_number:string;revision:string;balance:number};
type State={id:string;status:string;amount_cents:number;url?:string};
type Result={mode:'configuration_required'|'sandbox_ready'|'sandbox_link'|'live_ready'|'live_state';quote?:Quote;url?:string;state?:State};
type Action='prepare'|'create_sandbox_test_link'|'create_live_link'|'check_live_link'|'cancel_live_link';
const money=(c:number)=>new Intl.NumberFormat('en-US',{style:'currency',currency:'USD'}).format(c/100);
export function StaffRepairPaymentLink({client,record,onRefresh}:{client:SupabaseClient;record:RepairKey;onRefresh?:()=>void}){
 const [result,setResult]=useState<Result|null>(null),[busy,setBusy]=useState(false),[message,setMessage]=useState('');
 async function run(action:Action='prepare'){if(busy||!record.id||record.kind!=='Operations')return;
 if(action==='create_live_link'&&!window.confirm('Create a one-time Square payment link for the displayed saved amount? This does not send it to the customer.'))return;
 if(action==='cancel_live_link'&&!window.confirm('Cancel the unpaid payment link at Square? If payment is already complete it will be reconciled instead.'))return;
 setBusy(true);setMessage('');
 try{const r=await client.functions.invoke('operations-payment-link',{body:{kind:record.kind,recordId:record.id,action,expectedRevision:result?.quote?.revision,expectedAmountCents:result?.quote?.amount_cents}});if(r.error||!r.data?.mode)throw Error();setResult(r.data as Result);if(r.data.state?.status==='paid'||r.data.state?.status==='canceled')onRefresh?.();}
 catch{setResult(null);setMessage('Payment action not confirmed. Prepare again to check current link status; do not create another or enter an alternate payment until the existing link is resolved.');}finally{setBusy(false);}}
 async function copy(value:string){try{await navigator.clipboard.writeText(value);setMessage('Link copied. Nothing has been sent.');}catch{setMessage('Select and copy the link manually.');}}
 if(!record.id||record.kind!=='Operations')return <p className="text-xs text-slate-400">Online payment links require a saved current invoice; archived balances are not authorized for collection.</p>;
 const state=result?.state;
 return <div className="space-y-2 rounded border border-slate-700 p-3"><button type="button" disabled={busy} onClick={()=>void run()} className="rounded bg-slate-700 px-3 py-2">Prepare payment link</button><p className="text-xs text-slate-400">Square-hosted one-time checkout; nothing is sent automatically or charged by this button.</p>
 {message&&<p role="status" className="text-sm">{message}</p>}
 {result?.quote&&<p>Saved invoice balance: {money(result.quote.amount_cents)}</p>}
 {result?.mode==='configuration_required'&&<p className="text-sm text-amber-300">Square setup required. No payment link created.</p>}
 {result?.mode==='sandbox_ready'&&<button type="button" disabled={busy} onClick={()=>void run('create_sandbox_test_link')} className="rounded bg-cyan-700 p-2">Create TEST link</button>}
 {result?.mode==='sandbox_link'&&result.url&&<><p className="text-amber-300 text-sm">TEST ONLY — do not send to a customer.</p><input readOnly value={result.url} aria-label="Sandbox payment link" onFocus={e=>e.currentTarget.select()} className="w-full rounded bg-slate-900 p-2"/><button type="button" className="underline" onClick={()=>void copy(result.url!)}>Copy test link</button></>}
 {result?.mode==='live_ready'&&<button type="button" disabled={busy} onClick={()=>void run('create_live_link')} className="rounded bg-cyan-700 p-2">{state?.status==='reserved'?'Retry reserved link':'Create payment link'}</button>}
 {result?.mode==='live_state'&&state&&<><p>Payment link: {state.status} · {money(state.amount_cents)}</p>
 {state.status==='open'&&state.url&&<><input readOnly value={state.url} aria-label="Square hosted payment link" onFocus={e=>e.currentTarget.select()} className="w-full rounded bg-slate-900 p-2"/><button type="button" onClick={()=>void copy(state.url!)} className="rounded bg-cyan-700 p-2">Copy payment link</button><p className="text-xs text-slate-400">Share with the customer yourself. Check payment before changing charges or accepting another payment.</p><button type="button" disabled={busy} onClick={()=>void run('cancel_live_link')} className="underline text-red-300">Cancel unpaid link</button></>}
 {['open','paid'].includes(state.status)&&<button type="button" disabled={busy} onClick={()=>void run('check_live_link')} className="ml-3 underline">Check Square payment</button>}
 {state.status==='review'&&<p role="alert" className="text-amber-300">Square payment requires manual reconciliation. No further collection or invoice edits until resolved.</p>}
 {state.status==='paid'&&<p className="text-green-300">Payment verified and recorded.</p>}
 {state.status==='canceled'&&<p>Unpaid checkout canceled at Square.</p>}</>}
 </div>;
}
