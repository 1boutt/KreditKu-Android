import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "npm:@supabase/supabase-js@2";
const json=(body:unknown,status=200)=>new Response(JSON.stringify(body),{status,headers:{"Content-Type":"application/json","Cache-Control":"no-store","Access-Control-Allow-Origin":"*","Access-Control-Allow-Headers":"authorization, apikey, content-type"}});
Deno.serve(async(req:Request)=>{
 if(req.method==="OPTIONS")return new Response("ok",{headers:{"Access-Control-Allow-Origin":"*","Access-Control-Allow-Headers":"authorization, apikey, content-type","Access-Control-Allow-Methods":"POST, OPTIONS"}});
 if(req.method!=="POST")return json({error:"Method not allowed"},405);
 try{
  const auth=req.headers.get("Authorization")||"",jwt=auth.toLowerCase().startsWith("bearer ")?auth.slice(7).trim():"";
  if(!jwt)return json({error:"Silakan login terlebih dahulu."},401);
  const keys=Deno.env.get("SUPABASE_SECRET_KEYS"),serviceKey=keys?JSON.parse(keys).default:Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  const url=Deno.env.get("SUPABASE_URL"),apiKey=Deno.env.get("TIPZY_API_KEY");
  if(!url||!serviceKey||!apiKey)return json({error:"Konfigurasi pembayaran belum tersedia."},503);
  const admin=createClient(url,serviceKey,{auth:{persistSession:false}});
  const {data,error}=await admin.auth.getUser(jwt);
  if(error||!data.user)return json({error:"Sesi login tidak valid."},401);
  const response=await fetch("https://api.tipzy.id/api/v1/gateway/payment-channels",{headers:{"Authorization":"Bearer "+apiKey,"User-Agent":"MyPay/1.0"},signal:AbortSignal.timeout(10000)});
  const result=await response.json().catch(()=>({}));
  if(!response.ok||result?.success!==true)return json({error:"Metode pembayaran Tipzy belum dapat dimuat."},502);
  const countries=Array.isArray(result?.result?.countries)?result.result.countries:[];
  const indonesia=countries.find((x:any)=>String(x.code||"").toUpperCase()==="ID");
  const channels=Array.isArray(indonesia?.channels)?indonesia.channels:[];
  return json({channels:channels.filter((c:any)=>c.code).map((c:any)=>({code:String(c.code),label:String(c.label||c.name||c.code),payment_category:c.payment_category||null,presentation:c.presentation||null,requires_phone:c.requires_phone===true}))});
 }catch(e){console.error("tipzy-cash-payment-channels",e instanceof Error?e.message:"unknown");return json({error:"Tidak dapat memuat metode pembayaran."},500);}
});