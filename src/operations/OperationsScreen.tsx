import {useEffect,useRef,useState} from 'react';
import {getOperationsClient,verifyOperationsStaff,touchOperationsSession,operationsSessionRecent,lockOperationsSession} from './operationsClient';
import {StaffImportSearch} from '../shop/StaffImportSearch';
import {StaffImportedImpounds} from '../towing/StaffImportedImpounds';
import {StaffRepairOrders} from './StaffRepairOrders';
import {StaffRepairHistory} from './StaffRepairHistory';

export function OperationsScreen(){
 const [client]=useState(()=>getOperationsClient());
 const [email,setEmail]=useState(''),[password,setPassword]=useState(''),[authenticated,setAuthenticated]=useState(false);
 const [tab,setTab]=useState<'customers'|'impounds'|'repair'|'history'>('customers'),[busy,setBusy]=useState(false),[error,setError]=useState(''),[notice,setNotice]=useState('');
 const epoch=useRef(0),lastActivity=useRef(Date.now());
 async function verifySession(){await verifyOperationsStaff(client);touchOperationsSession();}
 useEffect(()=>{const n=epoch.current;void(async()=>{const session=await client.auth.getSession();if(!session.data.session||epoch.current!==n)return;if(!operationsSessionRecent()){await lockOperationsSession();return;}setBusy(true);try{await verifySession();if(epoch.current===n)setAuthenticated(true);}catch{await lockOperationsSession();if(epoch.current===n)setError('Staff access is not granted.');}finally{if(epoch.current===n)setBusy(false);}})();},[client]);
 async function sendMagicLink(){if(busy||!email.trim())return;setBusy(true);setError('');setNotice('');try{const redirect=new URL('/operations-callback.html',window.location.origin).toString();const result=await client.auth.signInWithOtp({email:email.trim(),options:{shouldCreateUser:false,emailRedirectTo:redirect}});if(result.error)throw result.error;setNotice('If this staff email is authorized, check your inbox for a secure sign-in link.');}catch{setError('Unable to send sign-in link. Verify email and operations access.');}finally{setBusy(false);}}
 async function lock(){epoch.current++;setAuthenticated(false);setPassword('');setBusy(false);setError('');await client.auth.signOut({scope:'local'});}
 useEffect(()=>{if(!authenticated)return;const activity=()=>{lastActivity.current=Date.now();touchOperationsSession();};lastActivity.current=Date.now();touchOperationsSession();
 window.addEventListener('pointerdown',activity);window.addEventListener('keydown',activity);
 const t=window.setInterval(()=>{if(Date.now()-lastActivity.current>15*60*1000)void lock();},10000);
 return()=>{window.removeEventListener('pointerdown',activity);window.removeEventListener('keydown',activity);clearInterval(t);};
 },[authenticated,client]);
 async function login(e:React.FormEvent){e.preventDefault();if(busy)return;setBusy(true);setError('');const n=++epoch.current;
 try{const signed=await client.auth.signInWithPassword({email:email.trim(),password});if(signed.error)throw signed.error;
 await verifySession();
 if(epoch.current===n){setAuthenticated(true);setTab('customers');}}
 catch{void lockOperationsSession();if(epoch.current===n)setError('Staff sign-in failed. Verify credentials and owner-granted Operations access.');}
 finally{if(epoch.current===n){setBusy(false);setPassword('');}}}
 return <main className="max-w-5xl mx-auto p-4 pt-14 pb-nav-safe lg:pt-8 md:px-8 space-y-5">
 <header className="flex justify-between gap-4"><div><h1 className="text-2xl font-bold">Fort Peck Auto Operations</h1><p className="text-slate-400">Private staff workspace</p></div>{authenticated&&<button className="underline" onClick={()=>void lock()}>Lock / Sign out</button>}</header>
 {!authenticated?<form onSubmit={login} className="max-w-lg space-y-4 rounded-xl bg-slate-900 p-5">
 {error&&<p role="alert" className="text-red-300">{error}</p>}{notice&&<p role="status" className="text-green-300">{notice}</p>}
 <label className="block">Staff email<input type="email" autoComplete="username" required value={email} onChange={e=>setEmail(e.target.value)} className="block w-full rounded bg-slate-800 p-3"/></label>
 <label className="block">Password<input type="password" autoComplete="current-password" required value={password} onChange={e=>setPassword(e.target.value)} className="block w-full rounded bg-slate-800 p-3"/></label>
 <button disabled={busy} className="rounded bg-red-600 p-3">{busy?'Please wait…':'Sign in with password'}</button><button type="button" disabled={busy||!email.trim()} onClick={()=>void sendMagicLink()} className="block underline">Email me a sign-in link</button></form>:<>
 <nav className="flex flex-wrap gap-2" aria-label="Operations">{([['customers','Customers & vehicles'],['repair','Repair work orders'],['history','Repair history'],['impounds','Active impounds']] as const).map(([k,label])=><button key={k} onClick={()=>setTab(k)} className={'rounded px-3 py-2 '+(tab===k?'bg-red-700':'bg-slate-800')}>{label}</button>)}</nav>
 {tab==='customers'&&<StaffImportSearch operationsClient={client} onOperationsLock={()=>void lock()}/>}
 {tab==='repair'&&<StaffRepairOrders client={client}/>}
 {tab==='history'&&<StaffRepairHistory client={client}/>}
 {tab==='impounds'&&<StaffImportedImpounds operationsClient={client} onOperationsLock={()=>void lock()}/>}
 </>}
 </main>;
}
