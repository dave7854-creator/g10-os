import {getOperationsClient,touchOperationsSession,verifyOperationsStaff,lockOperationsSession} from './operationsClient';
import {pairedDevice} from './pinVault';
import {readRecovery} from './passwordRecovery';
import {showRecovery} from './RecoveryPage';

void(async()=>{
 // Process recovery before the normal redirect, including on paired devices.
 const recovery=readRecovery(window.location);
 if(recovery){
   window.history.replaceState(null,'',window.location.pathname+'?reset=1');
   await showRecovery(recovery);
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
