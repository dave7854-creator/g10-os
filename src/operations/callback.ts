import {getOperationsClient,touchOperationsSession,verifyOperationsStaff,lockOperationsSession} from './operationsClient';
import {pairedDevice} from './pinVault';
import {createElement} from 'react';
import {createRoot} from 'react-dom/client';
import {readRecovery, openReset} from './passwordRecovery';
import {RecoveryPage} from './RecoveryPage';

void(async()=>{
 // Process recovery before the normal redirect, including on paired devices.
 const recovery=readRecovery(window.location);
 if(recovery){
   const page = recovery.kind === 'request' ? '?reset=1' : '?reset=link';
   window.history.replaceState(null,'',window.location.pathname+page);
   let reset:Awaited<ReturnType<typeof openReset>>|undefined;
   if(recovery.kind === 'verify'){
     try { reset = await openReset(recovery); } catch { /* Offer a fresh link. */ }
   }
   const invalid = !reset && recovery.kind !== 'request';
   document.title = invalid ? 'Link unavailable | Fort Peck Auto' : 'Reset Operations password | Fort Peck Auto';
   const root = createRoot(document.getElementById('callback')!);
   root.render(createElement(RecoveryPage,{reset,invalid}));
   return;
 }
 if(pairedDevice()){window.location.replace('/app?screen=work-orders');return;}
 const client=getOperationsClient(true);
 const status=document.getElementById('status');
 try{
 const session=await client.auth.getSession();
 if(session.error||!session.data.session)throw Error('No session');
 await verifyOperationsStaff(client);
 touchOperationsSession();
 window.location.replace('/app.html?screen=operations');
 }catch{
 await lockOperationsSession();
 window.history.replaceState(null,'',window.location.pathname);
 if(status)status.textContent='Operations sign-in could not be verified. Return to the staff app and try again.';
 const a=document.createElement('a');a.href='/app.html?screen=operations';a.textContent='Open staff app';document.body.append(a);
 }
})();
