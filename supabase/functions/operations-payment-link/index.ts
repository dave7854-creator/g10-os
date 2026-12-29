// Sandbox-only draft. Never deploy with production provider credentials or use for collection.
import { createClient } from "npm:@supabase/supabase-js@2.57.4";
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
