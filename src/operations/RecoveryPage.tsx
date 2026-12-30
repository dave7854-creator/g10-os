import {useState, type FormEvent} from 'react';
import {createRoot} from 'react-dom/client';
import {LockKeyhole} from 'lucide-react';
import {openReset, requestReset, type Recovery} from './passwordRecovery';
import '../index.css';

const setup = '/app?setup=pin&screen=work-orders';
const field = 'mt-1 block w-full rounded-xl border border-slate-600 bg-slate-950 p-3 text-base text-white focus:border-cyan-400';
const action = 'block w-full rounded-xl bg-red-600 px-3 py-3 text-center font-bold text-white hover:bg-red-700 disabled:opacity-60';
const link = 'block text-center text-sm text-cyan-300 underline underline-offset-4';
type Reset = Awaited<ReturnType<typeof openReset>>;

function RecoveryPage({reset, invalid}:{reset?:Reset; invalid:boolean}) {
  const [busy,setBusy] = useState(false);
  const [cooling,setCooling] = useState(false);
  const [saved,setSaved] = useState(false);
  const [notice,setNotice] = useState('');
  const [error,setError] = useState(invalid ? 'This link could not be verified. It may have expired or already been used. Request a new reset link below or return to staff sign-in.' : '');

  async function submit(e:FormEvent<HTMLFormElement>) {
    e.preventDefault();
    if (busy || cooling || saved) return;
    const form = e.currentTarget;
    const data = new FormData(form);
    setBusy(true);
    setError('');
    setNotice('');
    try {
      if (reset) {
        const problem = await reset.save(String(data.get('password')), String(data.get('confirm')));
        if (problem) setError(problem);
        else {
          form.reset();
          setSaved(true);
        }
      } else {
        const result = await requestReset(String(data.get('email')));
        setCooling(true);
        window.setTimeout(() => setCooling(false), 60000);
        if (result === 'limited') setError('Too many requests. Check your latest email or try again later.');
        else setNotice('If this is your Operations email, look for a reset link in your inbox or spam folder. Open the newest link to choose your password.');
      }
    } catch {
      setError(reset ? 'Could not save your password. Check your connection or request a new link.' : 'Could not request a link. Check your connection and try again later.');
    } finally {
      setBusy(false);
    }
  }

  return <main className="mx-auto w-full max-w-md px-5 py-12">
    <section className="space-y-5 rounded-3xl border border-slate-700 bg-slate-900 p-6 shadow-xl">
      <div className="flex items-center gap-2 text-xs font-bold uppercase tracking-wider text-slate-300"><LockKeyhole size={16}/> Fort Peck Auto</div>
      <h1 className="text-2xl font-bold">{saved ? 'Password saved' : reset ? 'Choose a new password' : 'Reset Operations password'}</h1>
      {saved ? <>
        <p role="status">Your shop PIN is unchanged. On your private device, use your new Operations password and current PIN once to connect Shop and Work Orders.</p>
        <a className={action} href={setup}>Set up one PIN</a>
      </> : <form onSubmit={submit} className="space-y-4">
        {reset ? <>
          <p className="text-sm text-slate-300">You’re changing the Operations password for <strong className="break-all text-white">{reset.email}</strong>. Use at least 12 characters and a password unique to this account.</p>
          <input type="hidden" name="username" autoComplete="username" value={reset.email}/>
          <label className="block text-sm">New password<input name="password" required minLength={12} type="password" autoComplete="new-password" className={field}/></label>
          <label className="block text-sm">Confirm new password<input name="confirm" required minLength={12} type="password" autoComplete="new-password" className={field}/></label>
        </> : <>
          <p className="text-sm text-slate-300">Enter your staff email for a one-time reset link. Your 4-digit shop PIN stays the same.</p>
          <label className="block text-sm">Operations email<input name="email" required type="email" autoComplete="username" readOnly={busy} className={field}/></label>
        </>}
        {error && <p role="alert" className="text-sm text-rose-300">{error}</p>}
        {notice && <p role="status" className="text-sm text-emerald-300">{notice}</p>}
        <button className={action} disabled={busy || cooling}>{busy ? 'Please wait…' : reset ? 'Save new password' : cooling ? 'Wait a minute before resending' : 'Send reset link'}</button>
        {reset && error && <a className={link} href="/operations-callback?reset=1">Request a new link</a>}
        <a className={link} href={setup}>Back to one-PIN setup</a>
      </form>}
      <a className={link} href="/app?screen=operations">Return to staff sign-in</a>
    </section>
  </main>;
}

export async function showRecovery(recovery:Recovery) {
  document.title = 'Reset Operations password | Fort Peck Auto';
  const root = createRoot(document.getElementById('callback')!);
  let reset:Reset|undefined;
  if (recovery.kind === 'verify') {
    root.render(<p className="p-6" role="status">Checking your reset link…</p>);
    try { reset = await openReset(recovery); } catch { /* Offer a fresh link. */ }
  }
  root.render(<RecoveryPage reset={reset} invalid={!reset && recovery.kind !== 'request'}/>);
}
