import {useEffect,useRef,useState} from 'react';
import {usingDevicePin,getOperationsClient,verifyOperationsStaff,touchOperationsSession,lockOperationsSession,pauseOperationsSession,isRememberedDevice,setRememberDevice,bindOperationsEmployee,operationsEmployeeMatches,isOperationsStorageEvent} from './operationsClient';
import {StaffImportSearch} from '../shop/StaffImportSearch';
import {StaffImportedImpounds} from '../towing/StaffImportedImpounds';
import type {RepairKey} from './StaffRepairEditor';
import {StaffRepairOrders} from './StaffRepairOrders';
import {parseOperationsMagicLink} from './parseMagicLink';

const otpEnabled=import.meta.env.VITE_OPERATIONS_EMAIL_OTP==='true';
export function OperationsScreen({employeeId,onBack,onLock}:{employeeId:string;onBack:()=>void;onLock:()=>void}){
 const [client]=useState(()=>getOperationsClient());
 const [email,setEmail]=useState(''),[password,setPassword]=useState(''),[authenticated,setAuthenticated]=useState(false);
 const [tab,setTab]=useState<'customers'|'impounds'|'repair'>('repair'),[busy,setBusy]=useState(true),[error,setError]=useState(''),[notice,setNotice]=useState('');
 const [openRepair,setOpenRepair]=useState<RepairKey|null>(null);
 const [remember,setRemember]=useState(isRememberedDevice);
 const [pastedLink,setPastedLink]=useState('');
 const [resendUntil,setResendUntil]=useState(0),[resendSeconds,setResendSeconds]=useState(0);
 useEffect(()=>{if(!resendUntil)return;const update=()=>{const remaining=Math.max(0,Math.ceil((resendUntil-Date.now())/1000));setResendSeconds(remaining);if(!remaining)setResendUntil(0);};update();const timer=window.setInterval(update,1000);return()=>window.clearInterval(timer);},[resendUntil]);
 function startResendCooldown(){setResendSeconds(60);setResendUntil(Date.now()+60000);}
 const [otp,setOtp]=useState(''),[codeEmail,setCodeEmail]=useState('');
 const [showPasswordSetup,setShowPasswordSetup]=useState(false),[newPassword,setNewPassword]=useState(''),[confirmPassword,setConfirmPassword]=useState('');
 const [restoring,setRestoring]=useState(true);
 const waitingForEmail=useRef(false);
 const epoch=useRef(0);
 async function verifySession(){await verifyOperationsStaff(client);touchOperationsSession();}
 useEffect(()=>{
 const n=++epoch.current;
 const restore=async()=>{const initial=!waitingForEmail.current;try{
  const session=await client.auth.getSession();if(epoch.current!==n)return;
  if(session.error)throw session.error;
  if(!session.data.session)return;
  if(!operationsEmployeeMatches(employeeId))throw Error('Device employee changed');
  await verifySession();if(epoch.current===n&&operationsEmployeeMatches(employeeId)){waitingForEmail.current=false;setAuthenticated(true);setNotice("");setError("");setRemember(isRememberedDevice());}
 }catch{if(epoch.current===n){setError('Unable to verify staff access. Retry or sign in again.');}}
 finally{if(initial&&epoch.current===n){setBusy(false);setRestoring(false);}}};
 void restore();
 // A remembered login may finish in the email callback tab. Recheck
 // through Auth before showing any records in this tab.
 const resume=()=>{
   if(waitingForEmail.current && epoch.current===n && isRememberedDevice() && operationsEmployeeMatches(employeeId)) void restore();
 };
 const changed=(event:StorageEvent)=>{
   if(event.newValue && isOperationsStorageEvent(event)) resume();
 };
 const visible=()=>{if(document.visibilityState==='visible')resume();};
 window.addEventListener('storage',changed);
 document.addEventListener('visibilitychange',visible);
 const {data:{subscription}}=client.auth.onAuthStateChange((event)=>{if(event==='SIGNED_OUT'){setAuthenticated(false);setPassword('');}});
 return()=>{epoch.current++;window.removeEventListener("storage",changed);document.removeEventListener("visibilitychange",visible);subscription.unsubscribe();pauseOperationsSession();};
 },[client]);
 async function sendEmailCode(){
 if(busy||!email.trim()||Date.now()<resendUntil)return;setBusy(true);setError('');setNotice('');
 try{const session=await client.auth.getSession();
 if(session.data.session){if(!operationsEmployeeMatches(employeeId))throw Error('Device employee changed');await verifySession();setAuthenticated(true);return;}
 bindOperationsEmployee(employeeId);setRememberDevice(remember);
 const redirect=new URL('/operations-callback.html',window.location.origin).toString();
 const result=await client.auth.signInWithOtp({email:email.trim(),options:{shouldCreateUser:false,emailRedirectTo:redirect}});
 if(result.error)throw result.error;waitingForEmail.current=remember;startResendCooldown();if(otpEnabled){setCodeEmail(email.trim());setOtp('');setNotice('Check your email for the sign-in code. Enter it here without leaving the app.');}else setNotice(remember?'Open the email link in this same browser and return here. If your email opens a different browser, copy the unopened link and paste it below instead.':'Copy the unopened link from your email and paste it below to sign in here.');
 }catch(err){const authError=err as {code?:string;status?:number};if(authError.code==='over_email_send_rate_limit'||authError.status===429){startResendCooldown();setError('A sign-in email was recently requested. Check your latest email, or wait 60 seconds before requesting another.');}else setError('Unable to send the sign-in email. Verify the email address and Operations access.');}finally{setBusy(false);}}
 async function verifyEmailCode(){
 if(!otpEnabled||busy||!codeEmail||email.trim()!==codeEmail||!/^\d{6,10}$/.test(otp.trim()))return;
 const n=++epoch.current;setBusy(true);setError('');let authSucceeded=false;
 try{const result=await client.auth.verifyOtp({email:codeEmail,token:otp.trim(),type:'email'});if(result.error)throw result.error;authSucceeded=true;
 await verifySession();if(epoch.current===n){bindOperationsEmployee(employeeId);setRememberDevice(remember);setAuthenticated(true);setTab('repair');setNotice('');}}
 catch{if(epoch.current===n){if(authSucceeded)await lockOperationsSession();setError('Code could not be verified. Request a new code if it expired, or check staff access.');}}
 finally{if(epoch.current===n){setOtp('');setBusy(false);}}
 }
 async function verifyCopiedLink(){
 if(busy||!email.trim()||!pastedLink.trim())return;
 const n=++epoch.current,expectedEmail=email.trim().toLowerCase();setBusy(true);setError('');let authSucceeded=false;
 try{const tokenHash=parseOperationsMagicLink(pastedLink);setPastedLink('');
 const result=await client.auth.verifyOtp({token_hash:tokenHash,type:'email'});if(result.error)throw result.error;authSucceeded=true;
 const current=await client.auth.getUser();if(current.error||current.data.user?.email?.toLowerCase()!==expectedEmail)throw Error('Staff email mismatch');
 await verifySession();if(epoch.current===n){bindOperationsEmployee(employeeId);setRememberDevice(remember);setAuthenticated(true);setTab('repair');setNotice('');}}
 catch{if(epoch.current===n){if(authSucceeded)await lockOperationsSession();setError('Sign-in link could not be verified. Copy an unopened, original staff sign-in link from your email. If expired, request a fresh link.');}}
 finally{if(epoch.current===n){setPastedLink('');setBusy(false);}}
 }
 async function savePassword(e:React.FormEvent){
 e.preventDefault();if(busy||newPassword.length<12||newPassword!==confirmPassword)return;
 const n=++epoch.current;setBusy(true);setError('');setNotice('');
 try{await verifyOperationsStaff(client);if(epoch.current!==n)return;const result=await client.auth.updateUser({password:newPassword});
 if(result.error)throw result.error;
 if(epoch.current===n){setShowPasswordSetup(false);setNotice('Password saved. Use your staff email and this new password in the installed Operations app; choose Remember this device only on personal devices.');}}
 catch{if(epoch.current===n)setError('Password could not be saved. The server may require a recent secure sign-in before changing your password.');}
 finally{if(epoch.current===n){setNewPassword('');setConfirmPassword('');setBusy(false);}}
 }
 async function lock(){const wasPaired=usingDevicePin();epoch.current++;setAuthenticated(false);setPassword('');setOtp('');setCodeEmail('');setPastedLink('');setNewPassword('');setConfirmPassword('');setShowPasswordSetup(false);setBusy(true);setError('');try{await lockOperationsSession();}finally{setRemember(false);setBusy(false);if(wasPaired)onLock();}}
 async function rememberCurrent(){if(busy)return;const n=++epoch.current;setBusy(true);setError('');try{await client.auth.stopAutoRefresh();await verifySession();if(epoch.current!==n)return;if(!operationsEmployeeMatches(employeeId))throw Error('Device employee changed');setRememberDevice(true);setRemember(true);setNotice('This browser is remembered. Use Lock app for ordinary breaks and Forget this device before sharing it.');await client.auth.startAutoRefresh();}catch{if(epoch.current===n){setAuthenticated(false);await lockOperationsSession();setError('Staff sign-in needs to be renewed.');}}finally{if(epoch.current===n)setBusy(false);}}
 useEffect(()=>{
 if(!authenticated)return;
 void client.auth.startAutoRefresh();let active=true;
 const recheck=async()=>{if(!operationsEmployeeMatches(employeeId)){if(active){setAuthenticated(false);pauseOperationsSession();setError('The device staff account changed. Open Operations again.');}return;}try{await verifyOperationsStaff(client);}catch{if(active){setAuthenticated(false);pauseOperationsSession();setError('Unable to verify staff access. Retry or sign in again.');}}};
 const timer=window.setInterval(()=>void recheck(),60000);const resumed=()=>{if(document.visibilityState==='visible')void recheck();};
 document.addEventListener('visibilitychange',resumed);
 const changed=(e:StorageEvent)=>{if(isOperationsStorageEvent(e)&&!operationsEmployeeMatches(employeeId)){setAuthenticated(false);pauseOperationsSession();}};
 window.addEventListener('storage',changed);
 return()=>{active=false;clearInterval(timer);document.removeEventListener('visibilitychange',resumed);window.removeEventListener('storage',changed);pauseOperationsSession();};
 },[authenticated,client]);
 async function login(e:React.FormEvent){e.preventDefault();if(busy)return;setBusy(true);setError('');const n=++epoch.current;
 try{const signed=await client.auth.signInWithPassword({email:email.trim(),password});if(signed.error)throw signed.error;
 await verifySession();
 if(epoch.current===n){bindOperationsEmployee(employeeId);setRememberDevice(remember);setAuthenticated(true);setTab('repair');}}
 catch{void lockOperationsSession();if(epoch.current===n)setError('Staff sign-in failed. Verify credentials and owner-granted Operations access.');}
 finally{if(epoch.current===n){setBusy(false);setPassword('');}}}
 if(!restoring&&!authenticated&&usingDevicePin())return <div className="pt-20 px-6 text-white"><p>Staff access needs verification.</p><button type="button" onClick={onLock} className="mt-4 rounded bg-red-600 p-3">Return to keypad</button></div>;
 if(restoring)return <p role="status" className="p-8">Opening Operations…</p>;
 return <main className={(tab==='repair'?'max-w-screen-2xl w-full min-w-0':'max-w-5xl')+" mx-auto p-4 pt-14 pb-nav-safe lg:pt-8 md:px-8 space-y-5"}>
 <header className="flex justify-between gap-4"><div><h1 className="text-2xl font-bold">Fort Peck Auto Operations</h1><p className="text-slate-400">Private staff workspace</p></div><div className="flex flex-wrap items-start gap-2"><button type="button" onClick={onBack} className="rounded bg-slate-800 px-3 py-2">Home</button><button type="button" onClick={onLock} className="rounded bg-slate-800 px-3 py-2">Lock app</button>{authenticated&&<details className="text-sm"><summary className="cursor-pointer underline">Device security</summary><button type="button" className="mt-2 rounded bg-slate-800 p-2" onClick={()=>{if(window.confirm('Forget your authorized Operations sign-in on this device? You will need to verify once again before opening Operations.'))void lock();}}>Forget this device</button></details>}</div></header>
 {!authenticated?<form onSubmit={login} className="max-w-lg space-y-4 rounded-xl bg-slate-900 p-5"><h2 className="font-bold">Work Orders sign-in</h2><a href="/app?screen=work-orders&amp;setup=pin" className="block bg-red-600 rounded-xl p-3 text-center font-semibold">Set up one PIN</a><p className="text-sm text-slate-300">Pair your personal browser once, or sign in for this session below.</p>
 {error&&<p role="alert" className="text-red-300">{error} <button type="button" disabled={busy} className="underline" onClick={()=>window.location.reload()}>Retry</button></p>}{notice&&<p role="status" className="text-green-300">{notice}</p>}
 <label className="block">Staff email<input type="email" autoComplete="username" required value={email} onChange={e=>setEmail(e.target.value)} className="block w-full rounded bg-slate-800 p-3"/></label>
 <label className="block">Password<input type="password" autoComplete="current-password" required value={password} onChange={e=>setPassword(e.target.value)} className="block w-full rounded bg-slate-800 p-3"/></label>
 <a className="block text-sm text-cyan-300 underline underline-offset-4" href="/operations-callback?reset=1">Forgot password?</a>
 <label className="flex items-start gap-2 text-sm text-slate-300"><input type="checkbox" checked={remember} onChange={e=>setRemember(e.target.checked)}/> Remember this device (only on a trusted personal device)</label>
 <button disabled={busy} className="rounded bg-red-600 p-3">{busy?'Please wait…':'Sign in with password'}</button><button type="button" disabled={busy||!email.trim()||resendSeconds>0} onClick={()=>void sendEmailCode()} className="block underline">{resendSeconds>0?`Request again in ${resendSeconds}s`:otpEnabled?'Email me a sign-in code':'Email me a secure sign-in link'}</button>
 {!otpEnabled&&<div className="rounded bg-slate-800 p-3 space-y-2"><label className="block">Paste your unopened sign-in link<input type="password" autoComplete="off" value={pastedLink} onChange={e=>setPastedLink(e.target.value)} className="block w-full rounded bg-slate-900 p-3"/></label><button type="button" disabled={busy||!email.trim()||!pastedLink.trim()} onClick={()=>void verifyCopiedLink()} className="rounded bg-cyan-700 p-2">Verify link in this app</button><p className="text-xs text-slate-400">Copy the original link from email, do not open it. Paste only here, never into chat. Use Remember this device for one-time enrollment on a personal device.</p></div>}
 {otpEnabled&&codeEmail&&<div className="space-y-2 rounded bg-slate-800 p-3"><label className="block">Email sign-in code<input inputMode="numeric" autoComplete="one-time-code" value={otp} onChange={e=>setOtp(e.target.value.replace(/\D/g,'').slice(0,10))} className="block w-full rounded bg-slate-900 p-3" /></label><button type="button" disabled={busy||email.trim()!==codeEmail||otp.length<6} onClick={()=>void verifyEmailCode()} className="rounded bg-cyan-700 p-2">Verify code</button><p className="text-xs text-slate-400">Enter the code from the email here. No need to open the email link or another browser.</p></div>}</form>:<>
 {!remember&&<div className="rounded-xl bg-slate-800 p-3 flex flex-wrap gap-3 items-center"><p className="text-sm text-slate-300 flex-1">Avoid repeated sign-ins on your trusted personal device.</p><button disabled={busy} onClick={()=>void rememberCurrent()} className="rounded bg-cyan-700 p-2 text-sm">Remember this device</button></div>}
 {remember&&<p className="text-xs text-slate-400">{usingDevicePin()?'PIN connected. Lock the app when you step away.':'This browser has a saved staff sign-in.'}</p>}
 {notice&&<p role="status" className="text-green-300">{notice}</p>}
 {error&&<p role="alert" className="text-red-300">{error}</p>}
 <button disabled={busy} onClick={()=>{setShowPasswordSetup(v=>!v);setNewPassword('');setConfirmPassword('');}} className="underline text-sm">Set or update a password for Operations</button>
 {showPasswordSetup&&<form onSubmit={savePassword} className="rounded-xl bg-slate-800 p-4 space-y-3"><p className="text-sm text-slate-300">Choose a private password of at least 12 characters. This changes only your own authenticated Operations account, not the shop PIN.</p><label className="block">New password<input type="password" autoComplete="new-password" minLength={12} required value={newPassword} onChange={e=>setNewPassword(e.target.value)} className="block w-full rounded bg-slate-900 p-2"/></label><label className="block">Confirm password<input type="password" autoComplete="new-password" minLength={12} required value={confirmPassword} onChange={e=>setConfirmPassword(e.target.value)} className="block w-full rounded bg-slate-900 p-2"/></label><button disabled={busy||newPassword.length<12||newPassword!==confirmPassword} className="rounded bg-red-600 p-2">Save password</button><button type="button" disabled={busy} onClick={()=>{setShowPasswordSetup(false);setNewPassword('');setConfirmPassword('');}} className="ml-3">Cancel</button></form>}
 <nav className="flex flex-wrap gap-2" aria-label="Operations">{([['repair','Repair Work Orders'],['customers','Customers & Vehicles'],['impounds','Active Impounds']] as const).map(([k,label])=><button key={k} onClick={()=>setTab(k)} className={'rounded px-3 py-2 '+(tab===k?'bg-red-700':'bg-slate-800')}>{label}</button>)}</nav>
 {tab==='customers'&&<StaffImportSearch operationsClient={client} onOperationsLock={onLock} onOpenRepair={key=>{setOpenRepair(key);setTab('repair');}}/>}
 {tab==='repair'&&<StaffRepairOrders client={client} initialRecord={openRepair} onRecordHandled={()=>setOpenRepair(null)}/>}
 {tab==='impounds'&&<StaffImportedImpounds operationsClient={client} onOperationsLock={onLock}/>}
 </>}
 </main>;
}
