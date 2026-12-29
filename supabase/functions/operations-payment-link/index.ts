// Disabled by default. Live requires explicit owner merchant/location setup and tested manual reconciliation.
import { createClient } from "npm:@supabase/supabase-js@2.57.4";
type SquareLinkState = {
  id: string;
  status: "reserved" | "open" | "paid" | "canceled" | "review";
  amount_cents: number;
  location_id: string;
  hosted_url: string | null;
  provider_link_id: string | null;
  provider_order_id: string | null;
};
const allowedOrigins=new Set(["https://fortpeckauto.com","https://www.fortpeckauto.com","https://fort-peck-auto-operations.pages.dev","https://wolfpointautoparts.com","https://www.wolfpointautoparts.com"]);
export function squareRequest(amountCents:number,location:string,idempotency:string){
  if(!Number.isSafeInteger(amountCents)||amountCents<=0||amountCents>100000000||!location||!idempotency)throw Error("Invalid quote");
  return {idempotency_key:idempotency,quick_pay:{name:"Fort Peck Auto — TEST invoice balance",price_money:{amount:amountCents,currency:"USD"},location_id:location},checkout_options:{allow_tipping:false}};
}
Deno.serve(async req=>{
 const origin=req.headers.get("Origin")??"";
 const cors={"Access-Control-Allow-Origin":allowedOrigins.has(origin)?origin:"null","Access-Control-Allow-Headers":"authorization,apikey,content-type,x-client-info","Access-Control-Allow-Methods":"POST,OPTIONS","Vary":"Origin"};
 const json=(value:unknown,status=200)=>new Response(JSON.stringify(value),{status,headers:{...cors,"Content-Type":"application/json","Cache-Control":"no-store"}});
 if(req.method==="OPTIONS")return new Response(null,{status:204,headers:cors});
 if(req.method!=="POST"||!allowedOrigins.has(origin))return json({error:"Not allowed"},403);
 try{
  const auth=req.headers.get("Authorization");
  if(!auth?.startsWith("Bearer "))return json({error:"Staff sign-in required"},401);
  const url=Deno.env.get("SUPABASE_URL"),anon=Deno.env.get("SUPABASE_ANON_KEY");
  if(!url||!anon)return json({error:"Operations auth configuration missing"},503);
  const client=createClient(url,anon,{global:{headers:{Authorization:auth}},auth:{persistSession:false,autoRefreshToken:false}});
  const user=await client.auth.getUser(auth.slice(7));if(user.error||!user.data.user)return json({error:"Staff sign-in required"},401);
  const body=await req.json();if(body?.kind!=="Operations"||typeof body.recordId!=="string"||body.recordId.length>100)return json({error:"Saved current invoice required"},400);
  // Do not accept amount, currency, customer identity, or arbitrary redirect from the browser.
  const state=await client.rpc("fortpeck_staff_square_link_state",{p_record:body.recordId});
  if(state.error)return json({error:"Staff access or payment link setup unavailable"},state.error.code==="42501"?403:503);
  const liveToken=Deno.env.get("OPERATIONS_SQUARE_LIVE_TOKEN"),liveLocation=Deno.env.get("OPERATIONS_SQUARE_LIVE_LOCATION_ID"),serviceKey=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  const liveEnabled=Deno.env.get("OPERATIONS_SQUARE_LIVE_LINKS_ENABLED")==="true"&&!!liveToken&&!!liveLocation&&!!serviceKey;
  const isLiveAction=["create_live_link","check_live_link","cancel_live_link"].includes(body.action);
  if(isLiveAction&&!liveEnabled)return json({error:"Live Square is not enabled"},503);
  if(liveEnabled){
   const service=createClient(url,serviceKey!,{auth:{persistSession:false,autoRefreshToken:false}});
   const rpc=async(name:string,params:Record<string,unknown>)=>{const r=await service.rpc(name,{p_actor:user.data.user!.id,...params});if(r.error)throw Error("Secure link state unavailable");return r.data;};
   const square=async(path:string,method="GET",payload?:unknown)=>{const r=await fetch("https://connect.squareup.com/v2"+path,{method,headers:{Authorization:"Bearer "+liveToken,"Square-Version":"2026-12-16","Content-Type":"application/json"},body:payload===undefined?undefined:JSON.stringify(payload)});if(!r.ok)throw Error("Square verification unavailable");return await r.json();};
   const safe=(l:SquareLinkState)=>({mode:"live_state",state:{id:l.id,status:l.status,amount_cents:l.amount_cents,url:l.status==="open"?l.hosted_url:undefined}});
   const verify=async(l:SquareLinkState)=>{
    if(!l.provider_order_id||l.location_id!==liveLocation)throw Error("Unconfirmed checkout location");
    const o=(await square("/orders/"+encodeURIComponent(l.provider_order_id))).order;
    if(o?.id!==l.provider_order_id||o.location_id!==liveLocation||o.total_money?.currency!=="USD"||o.total_money?.amount!==l.amount_cents){return await rpc("fortpeck_square_resolve_service",{p_id:l.id,p_status:"review"});}
    const tenders=Array.isArray(o.tenders)?o.tenders:[];
    if(!tenders.length){if(o.state==="CANCELED"&&l.status==="open")return await rpc("fortpeck_square_resolve_service",{p_id:l.id,p_status:"canceled"});return l;}
    if(tenders.length!==1)return await rpc("fortpeck_square_resolve_service",{p_id:l.id,p_status:"review"});
    const paymentId=tenders[0].payment_id??tenders[0].id;
    if(typeof paymentId!=="string")return await rpc("fortpeck_square_resolve_service",{p_id:l.id,p_status:"review"});
    const p=(await square("/payments/"+encodeURIComponent(paymentId))).payment;
    if(p?.status!=="COMPLETED")return l;
    if(p.id!==paymentId||p.order_id!==l.provider_order_id||p.location_id!==liveLocation||p.amount_money?.currency!=="USD"||p.amount_money?.amount!==l.amount_cents||(p.refunded_money?.amount??0)!==0||(p.tip_money?.amount??0)!==0)
      return await rpc("fortpeck_square_resolve_service",{p_id:l.id,p_status:"review"});
    // Use Square's verified location timezone, never the browser clock or UTC date prefix.
    const location=(await square("/locations/"+encodeURIComponent(liveLocation!))).location;
    if(location?.id!==liveLocation||typeof location.timezone!=="string"||!location.timezone||typeof p.created_at!=="string"||!/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d+)?(?:Z|[+-]\d{2}:\d{2})$/i.test(p.created_at)||!Number.isFinite(Date.parse(p.created_at)))
      return await rpc("fortpeck_square_resolve_service",{p_id:l.id,p_status:"review"});
    return await rpc("fortpeck_square_resolve_service",{p_id:l.id,p_status:"paid",p_provider_payment:p.id,p_amount:l.amount_cents,p_method:p.source_type==="CARD"?"Card":"Other",p_provider_created_at:p.created_at,p_location_timezone:location.timezone});
   };
   if(body.action==="check_live_link"||body.action==="cancel_live_link"){
    let l=await rpc("fortpeck_square_read_service",{p_record:body.recordId});if(!l||l.status==="reserved"||l.status==="review")return json({error:"Retry creation or contact staff for unresolved provider state"},409);
    l=await verify(l);
    if(body.action==="cancel_live_link"&&l.status==="open"){
     if(!l.provider_link_id)throw Error("Unconfirmed checkout link");
     await square("/online-checkout/payment-links/"+encodeURIComponent(l.provider_link_id),"DELETE");
     l=await verify(l);
     if(l.status==="open")return json({error:"Cancellation not yet confirmed; invoice remains locked"},409);
    }
    return json(safe(l));
   }
   if(body.action==="create_live_link"){
    // Server quotes again, and reserves under the same parent-order lock as mutations.
    const q=await client.rpc("fortpeck_staff_payment_link_quote",{p_kind:"Operations",p_record:body.recordId});
    if(q.error||q.data.revision!==body.expectedRevision||q.data.amount_cents!==body.expectedAmountCents)return json({error:"Saved balance changed; prepare again"},409);
    let l=await rpc("fortpeck_square_reserve_service",{p_record:body.recordId,p_amount:q.data.amount_cents,p_revision:q.data.revision,p_location:liveLocation});
    if(l.status==="open")return json(safe(l));
    if(l.status!=="reserved")return json({error:"Existing checkout requires review"},409);
    const payload=squareRequest(l.amount_cents,liveLocation!,l.id);
    payload.quick_pay.name="Fort Peck Auto invoice balance";
    const data=await square("/online-checkout/payment-links","POST",payload),link=data?.payment_link;
    const hosted=new URL(link.url);
    if(hosted.protocol!=="https:"||hosted.hostname!=="square.link"||hosted.username||hosted.password||!link.id||!link.order_id)throw Error("Unexpected live checkout response");
    l=await rpc("fortpeck_square_attach_service",{p_id:l.id,p_link:link.id,p_order:link.order_id,p_url:hosted.href});
    return json(safe(l));
   }
   if(state.data&&["open","review","paid"].includes(state.data.status))return json({mode:"live_state",state:state.data});
   const q=await client.rpc("fortpeck_staff_payment_link_quote",{p_kind:"Operations",p_record:body.recordId});
   if(q.error)return json({error:"A verified positive saved invoice balance is required"},400);
   return json({mode:"live_ready",quote:q.data,state:state.data?.status==="reserved"?state.data:undefined});
  }
  const result=await client.rpc("fortpeck_staff_payment_link_quote",{p_kind:body.kind,p_record:body.recordId});
  if(result.error)return json({error:"A verified positive saved invoice balance is required"},result.error.code==="42501"?403:400);
  const quote=result.data;
  const token=Deno.env.get("OPERATIONS_SQUARE_SANDBOX_TOKEN"),location=Deno.env.get("OPERATIONS_SQUARE_SANDBOX_LOCATION_ID");
  if(Deno.env.get("OPERATIONS_SQUARE_SANDBOX_LINKS_ENABLED")!=="true"||!token||!location)
   return json({mode:"configuration_required",quote},200);
  // Explicit test-only action and same quote snapshot; no production endpoint exists in this code.
  if(body.action!=="create_sandbox_test_link")return json({mode:"sandbox_ready",quote});
  if(body.expectedRevision!==quote.revision||body.expectedAmountCents!==quote.amount_cents)return json({error:"Saved balance changed; prepare again"},409);
  const digest=await crypto.subtle.digest("SHA-256",new TextEncoder().encode(JSON.stringify([body.recordId,quote.revision,quote.amount_cents,location])));
  const key=Array.from(new Uint8Array(digest)).map(x=>x.toString(16).padStart(2,"0")).join("");
  const response=await fetch("https://connect.squareupsandbox.com/v2/online-checkout/payment-links",{method:"POST",headers:{"Authorization":"Bearer "+token,"Square-Version":"2026-12-16","Content-Type":"application/json"},body:JSON.stringify(squareRequest(quote.amount_cents,location,key))});
  if(!response.ok)return json({error:"Sandbox checkout could not be created"},502);
  const data=await response.json(),link=data?.payment_link;
  const hosted=new URL(link.url);
  if(hosted.protocol!=="https:"||hosted.hostname!=="sandbox.square.link"||hosted.username||hosted.password||!link.id||!link.order_id)return json({error:"Unexpected sandbox checkout response"},502);
  return json({mode:"sandbox_link",quote,url:hosted.href,providerLinkId:link.id,providerOrderId:link.order_id});
 }catch{return json({error:"Payment link preparation failed"},400);}
});
