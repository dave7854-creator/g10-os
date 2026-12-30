import {useRef, useState, type FormEvent} from 'react';
import {LockKeyhole} from 'lucide-react';
import {AppLock, type AppEmployee} from './AppLock';
import {PinPad} from './PinPad';
import {saveSession} from '@/auth/sessionService';
import {supabase} from '@/supabaseClient';
import {pairedDevice, SetupError} from '@/operations/pinVault';
import {enrollPin, endPinSession, unlockPin, usingDevicePin} from '@/operations/operationsClient';

const field='mt-1 w-full rounded-xl bg-slate-950 border border-slate-700 px-3 py-3 text-white focus:border-cyan-400';
type Mode='setup'|'shop'|'pin';
export function DeviceAccess({onUnlock}:{onUnlock:(employee:AppEmployee)=>void}){
  const paired=!!pairedDevice();
  const [mode,setMode]=useState<Mode>(()=>new URLSearchParams(location.search).get('setup')==='pin'?'setup':paired?'pin':'shop');
  const [error,setError]=useState('');
  const [busy,setBusy]=useState(false);
  const pending=useRef(false);
  function change(next:Mode){
    if(pending.current)return;
    setError('');
    setMode(next);
    const url=new URL(location.href);
    url.searchParams.delete('setup');
    history.replaceState(null,'',url);
  }
  async function unlock(pin:string, setup?:{email:string;password:string}){
    if(pending.current)return;
    pending.current=true;
    setError('');
    setBusy(true);
    let message='Could not reach the shop. Please try again.';
    try{
      if(setup){
        // One-time compatibility check against the original shop profile.
        // The PIN never becomes a staff password or a Supabase URL parameter.
        const profiles=await supabase.from('employees').select('id,pin_code').eq('active',true);
        if(profiles.error || !profiles.data)throw Error();
        const matches=profiles.data.filter(p=>p.pin_code===pin);
        message='Check your current shop PIN. It must match one active employee.';
        if(matches.length!==1)throw Error();
        message='Could not start pairing. Check your connection and allow browser storage for this site.';
        await enrollPin(matches[0].id,setup.email,setup.password,pin);
      }
      message='After 5 misses wait 15 minutes. After 10 or a PIN change, set up again.';
      const id=await unlockPin(pin);
      message='Could not confirm your active shop profile. Please retry.';
      const {data,error:profileError}=await supabase.from('employees')
        .select('id,name,role,active,created_at,pin_code').eq('id',id).eq('active',true).maybeSingle();
      if(profileError || !data || !usingDevicePin())throw Error();
      if(data.pin_code!==pin){
        message='Your shop PIN changed. Set up again with your current PIN.';
        throw Error();
      }
      const emp:AppEmployee={...data,pin_code:''};
      saveSession({id:emp.id,name:emp.name,role:emp.role,active:emp.active,source:'employees'});
      const url=new URL(location.href);
      url.searchParams.delete('setup');
      history.replaceState(null,'',url);
      onUnlock(emp);
    }catch(err){
      endPinSession(false);
      setError(err instanceof SetupError ? err.message : message);
    }finally{
      pending.current=false;
      setBusy(false);
    }
  }
  function submit(e:FormEvent<HTMLFormElement>){
    e.preventDefault();
    const data=new FormData(e.currentTarget);
    for(const field of ['password','pin']){
      const input=e.currentTarget.elements.namedItem(field);
      if(input instanceof HTMLInputElement)input.value='';
    }
    void unlock(String(data.get('pin')),{email:String(data.get('email')),password:String(data.get('password'))});
  }
  if(mode==='setup')return <main className="w-full max-w-md px-5 py-12 text-white">
    <form onSubmit={submit} className="space-y-4 rounded-3xl border border-slate-700 bg-slate-900 p-6 shadow-xl">
      <div className="flex gap-2 items-center text-xs font-bold tracking-wider uppercase text-slate-300"><LockKeyhole size={16}/> Fort Peck Auto</div>
      <h1 className="text-2xl font-bold">One PIN for Shop and Work Orders</h1>
      <p className="text-sm text-slate-300">Use your Fort Peck Auto staff account and current shop PIN once. After setup, use just your PIN in this browser.</p>
      <label className="block text-sm">Operations email<input name="email" autoComplete="username" type="email" required className={field}/></label>
      <label className="block text-sm">Operations password<input name="password" autoComplete="current-password" type="password" required className={field}/></label>
      <a className="block text-sm font-semibold text-cyan-300 underline underline-offset-4" href="/operations-callback?reset=1">Forgot password?</a>
      <label className="block text-sm">Current 4-digit shop PIN<input name="pin" type="password" inputMode="numeric" autoComplete="off" required maxLength={4} pattern="[0-9]{4}" className={field}/></label>
      <label className="flex gap-3 text-sm text-slate-300"><input type="checkbox" required className="mt-1 h-4 w-4 shrink-0"/>This is my private device. Anyone with my shop PIN and this browser could access customer records.</label>
      {error&&<p role="alert" className="text-rose-300 text-sm">{error}</p>}
      <button disabled={busy} className="w-full rounded-xl py-3 font-bold bg-red-600 disabled:opacity-60">{busy?'Checking access…':paired?'Replace device pairing':'Set up and open'}</button>
      <details className="text-sm text-slate-300">
        <summary className="cursor-pointer text-center underline">Operations sign-in help</summary>
        <p className="mt-3">Your staff password is separate from your Gmail and Supabase dashboard passwords.</p>
        <p className="mt-2">Use “Forgot password?” to reset your Operations password by email. Then return here with your new password and the same shop PIN.</p>
      </details>
      <button disabled={busy} type="button" onClick={()=>change(paired?'pin':'shop')} className="w-full text-sm text-slate-300 py-1">Back to keypad</button>
    </form>
  </main>;
  return <>
    {mode==='pin'
      ? <PinPad onSubmit={pin=>void unlock(pin)} title="Fort Peck Auto" subtitle="Shop & Work Orders" error={error} checking={busy} icon={<LockKeyhole size={28} className="text-red-400"/>}/>
      : <AppLock onUnlock={onUnlock}/>}
    <div className="fixed top-2 inset-x-0 z-50 flex justify-center gap-5 text-sm text-slate-300">
      {paired&&<button type="button" disabled={busy} className="py-2" onClick={()=>change(mode==='pin'?'shop':'pin')}>{mode==='pin'?'Shop only':'Use paired PIN'}</button>}
      {mode==='pin'||!paired?<button type="button" disabled={busy} className="py-2 underline" onClick={()=>change('setup')}>{paired?'Set up again':'Set up one PIN'}</button>:null}
    </div>
  </>;
}
