import {useEffect,useRef,useState} from 'react';
import {getOperationsClient,verifyOperationsStaff,touchOperationsSession,lockOperationsSession,pauseOperationsSession,isRememberedDevice,setRememberDevice,bindOperationsEmployee,operationsEmployeeMatches,isOperationsStorageEvent} from './operationsClient';
import {StaffImportSearch} from '../shop/StaffImportSearch';
import {StaffImportedImpounds} from '../towing/StaffImportedImpounds';
import {StaffRepairOrders} from './StaffRepairOrders';
import {StaffRepairHistory} from './StaffRepairHistory';

export function OperationsScreen({employeeId}:{employeeId:string}){
 const [client]=useState(()=>getOperationsClient());
 const [email,setEmail]=useState(''),[password,setPassword]=useState(''),[authenticated,setAuthenticated]=useState(false);
 const [tab,setTab]=useState<'customers'|'impounds'|'repair'|'history'>('customers'),[busy,setBusy]=useState(true),[error,setError]=useState(''),[notice,setNotice]=useState('');
 const [remember,setRemember]=useState(isRememberedDevice);
 const epoch=useRef(0);
 async function verifySession(){await verifyOperationsStaff(client);touchOperationsSession();}
 useEffect(()=>{
 const n=++epoch.current;
 const restore=async()=>{try{
  const session=await client.auth.getSession();if(epoch.current!==n)return;
  if(!session.data.session)return;
  if(!operationsEmployeeMatches(employeeId))throw Error('Device employee changed');
  await verifySession();if(epoch.current===n){setAuthenticated(true);setRemember(isRememberedDevice());}
 }catch{if(epoch.current===n){await lockOperationsSession();setError('Staff sign-in needs to be renewed.');}}
 finally{if(epoch.current===n)setBusy(false);}};
 void restore();
 const {data:{subscription}}=client.auth.onAuthStateChange((event)=>{if(event==='SIGNED_OUT'){setAuthenticated(false);setPassword('');}});
 return()=>{epoch.current++;subscription.unsubscribe();pauseOperationsSession();};
 },[client]);
 async function sendMagicLink(){
 if(busy||!email.trim())return;setBusy(true);setError('');setNotice('');
 try{const session=await client.auth.getSession();
 if(session.data.session){if(!operationsEmployeeMatches(employeeId))throw Error('Device employee changed');await verifySession();setAuthenticated(true);return;}
 bindOperationsEmployee(employeeId);setRememberDevice(remember);
 const redirect=new URL('/operations-callback.html',window.location.origin).toString();
 const result=await client.auth.signInWithOtp({email:email.trim(),options:{shouldCreateUser:false,emailRedirectTo:redirect}});
 if(result.error)throw result.error;setNotice('If this staff email is authorized, check your inbox for a secure sign-in link.');
 }catch{setError('Unable to send sign-in link. Verify email and operations access.');}finally{setBusy(false);}}
 async function lock(){epoch.current++;setAuthenticated(false);setPassword('');setBusy(true);setError('');try{await lockOperationsSession();}finally{setRemember(false);setBusy(false);}}
 async function rememberCurrent(){if(busy)return;const n=++epoch.current;setBusy(true);setError('');try{await client.auth.stopAutoRefresh();await verifySession();if(epoch.current!==n)return;if(!operationsEmployeeMatches(employeeId))throw Error('Device employee changed');setRememberDevice(true);setRemember(true);setNotice('This browser is remembered. Explicitly sign out on shared devices.');await client.auth.startAutoRefresh();}catch{if(epoch.current===n){setAuthenticated(false);await lockOperationsSession();setError('Staff sign-in needs to be renewed.');}}finally{if(epoch.current===n)setBusy(false);}}
 useEffect(()=>{
 if(!authenticated)return;
 void client.auth.startAutoRefresh();let active=true;
 const recheck=async()=>{if(!operationsEmployeeMatches(employeeId)){if(active){setAuthenticated(false);pauseOperationsSession();setError('The device staff account changed. Open Operations again.');}return;}try{await verifyOperationsStaff(client);}catch{if(active){setAuthenticated(false);await lockOperationsSession();setError('Staff access could not be verified. Sign in again.');}}};
 const timer=window.setInterval(()=>void recheck(),60000);const resumed=()=>{if(document.visibilityState==='visible')void recheck();};
 document.addEventListener('visibilitychange',resumed);
 const changed=(e:StorageEvent)=>{if(isOperationsStorageEvent(e)&&!operationsEmployeeMatches(employeeId)){setAuthenticated(false);pauseOperationsSession();}};
 window.addEventListener('storage',changed);
 return()=>{active=false;clearInterval(timer);document.removeEventListener('visibilitychange',resumed);window.removeEventListener('storage',changed);pauseOperationsSession();};
 },[authenticated,client]);
 async function login(e:React.FormEvent){e.preventDefault();if(busy)return;setBusy(true);setError('');const n=++epoch.current;
 try{const signed=await client.auth.signInWithPassword({email:email.trim(),password});if(signed.error)throw signed.error;
 await verifySession();
 if(epoch.current===n){bindOperationsEmployee(employeeId);setRememberDevice(remember);setAuthenticated(true);setTab('customers');}}
 catch{void lockOperationsSession();if(epoch.current===n)setError('Staff sign-in failed. Verify credentials and owner-granted Operations access.');}
 finally{if(epoch.current===n){setBusy(false);setPassword('');}}}
 return <main className="max-w-5xl mx-auto p-4 pt-14 pb-nav-safe lg:pt-8 md:px-8 space-y-5">
 <header className="flex justify-between gap-4"><div><h1 className="text-2xl font-bold">Fort Peck Auto Operations</h1><p className="text-slate-400">Private staff workspace</p></div>{authenticated&&<button className="underline" onClick={()=>void lock()}>Sign out of Operations</button>}</header>
 {!authenticated?<form onSubmit={login} className="max-w-lg space-y-4 rounded-xl bg-slate-900 p-5">
 {error&&<p role="alert" className="text-red-300">{error}</p>}{notice&&<p role="status" className="text-green-300">{notice}</p>}
 <label className="block">Staff email<input type="email" autoComplete="username" required value={email} onChange={e=>setEmail(e.target.value)} className="block w-full rounded bg-slate-800 p-3"/></label>
 <label className="block">Password<input type="password" autoComplete="current-password" required value={password} onChange={e=>setPassword(e.target.value)} className="block w-full rounded bg-slate-800 p-3"/></label>
 <label className="flex items-start gap-2 text-sm text-slate-300"><input type="checkbox" checked={remember} onChange={e=>setRemember(e.target.checked)}/> Remember this device (only on a trusted personal device)</label>
 <button disabled={busy} className="rounded bg-red-600 p-3">{busy?'Please wait…':'Sign in with password'}</button><button type="button" disabled={busy||!email.trim()} onClick={()=>void sendMagicLink()} className="block underline">Email me a sign-in link</button></form>:<>
 {!remember&&<div className="rounded-xl bg-slate-800 p-3 flex flex-wrap gap-3 items-center"><p className="text-sm text-slate-300 flex-1">Avoid repeated sign-ins on your trusted personal device.</p><button disabled={busy} onClick={()=>void rememberCurrent()} className="rounded bg-cyan-700 p-2 text-sm">Remember this device</button></div>}
 {remember&&<p className="text-xs text-slate-400">This device is remembered. Sign out of Operations on a shared device.</p>}
 {notice&&<p role="status" className="text-green-300">{notice}</p>}
 <nav className="flex flex-wrap gap-2" aria-label="Operations">{([['customers','Customers & vehicles'],['repair','Repair work orders'],['history','Repair history'],['impounds','Active impounds']] as const).map(([k,label])=><button key={k} onClick={()=>setTab(k)} className={'rounded px-3 py-2 '+(tab===k?'bg-red-700':'bg-slate-800')}>{label}</button>)}</nav>
 {tab==='customers'&&<StaffImportSearch operationsClient={client} onOperationsLock={()=>void lock()}/>}
 {tab==='repair'&&<StaffRepairOrders client={client}/>}
 {tab==='history'&&<StaffRepairHistory client={client}/>}
 {tab==='impounds'&&<StaffImportedImpounds operationsClient={client} onOperationsLock={()=>void lock()}/>}
 </>}
 </main>;
}
