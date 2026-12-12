import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "npm:@supabase/supabase-js@2";

const json=(body:unknown,status=200)=>new Response(JSON.stringify(body),{status,headers: {"Content-Type":"application/json","Cache-Control":"no-store","Access-Control-Allow-Origin":"*","Access-Control-Allow-Headers":"authorization, apikey, content-type, x-client-info","Access-Control-Allow-Methods":"POST, OPTIONS"}});
const clean=(v:unknown,max=300)=>String(v??"").trim().replace(/[\r\n\t]/g," ").slice(0,max);

Deno.serve(async(req:Request)=>{
  if(req.method==="OPTIONS")return new Response("ok",{headers:{"Access-Control-Allow-Origin":"*","Access-Control-Allow-Headers":"authorization, apikey, content-type, x-client-info","Access-Control-Allow-Methods":"POST, OPTIONS"}});
  if(req.method!=="POST")return json({error:"Method not allowed"},405);
  try{
    const authorization=req.headers.get("Authorization")??"";
    const jwt=authorization.toLowerCase().startsWith("bearer ")?authorization.slice(7).trim():"";
    if(!jwt)return json({error:"Silakan login kembali."},401);
    const keys=Deno.env.get("SUPABASE_SECRET_KEYS");
    const serviceKey=keys?JSON.parse(keys).default:Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
    const admin=createClient(Deno.env.get("SUPABASE_URL")!,serviceKey,{auth:{persistSession:false}});
    const {data:authData,error:authError}=await admin.auth.getUser(jwt);
    if(authError||!authData.user)return json({error:"Sesi login tidak valid."},401);
    const input=await req.json();
    const productId=clean(input.product_id,64);
    const variantId=clean(input.product_variant_id,64)||null;
    const merchant=clean(input.merchant_name,80)||"MyPay";
    if(!["MyPay","Erafone","Erablue","Topsell","Sentraponsel","Xiaomi Online Store"].includes(merchant))return json({error:"Merchant tidak valid."},400);
    const tenor=Number(input.tenor_months);
    if(!productId||!Number.isInteger(tenor))return json({error:"Produk atau tenor belum dipilih."},400);
    const shipping={
      shipping_method:clean(input.shipping_method,50),
      recipient_name:clean(input.recipient_name,120),
      recipient_phone:clean(input.recipient_phone,30),
      shipping_street:clean(input.shipping_street,300),
      shipping_rt_rw:clean(input.shipping_rt_rw,30),
      shipping_kelurahan:clean(input.shipping_kelurahan,100),
      shipping_kecamatan:clean(input.shipping_kecamatan,100),
      shipping_city:clean(input.shipping_city,100),
      shipping_postal_code:clean(input.shipping_postal_code,12)
    };
    const {data:order,error}=await admin.rpc("create_paylater_purchase_order",{
      p_customer_id:authData.user.id,p_product_id:productId,p_variant_id:variantId,
      p_merchant_name:merchant,p_tenor_months:tenor,p_shipping:shipping
    });
    if(error||!order){
      console.error("create-paylater-purchase-order:",error?.message??"unknown");
      const message=String(error?.message??"");
      if(/limit.*tidak mencukupi/i.test(message))return json({error:"Limit PayLater Anda tidak mencukupi untuk produk ini."},409);
      if(/belum aktif/i.test(message))return json({error:"Akun MyPay PayLater Anda belum aktif."},403);
      return json({error:message||"Pesanan PayLater belum dapat dibuat."},400);
    }
    return json({order});
  }catch(e){
    console.error("create-paylater-purchase-order:",e instanceof Error?e.message:"unknown");
    return json({error:"Checkout PayLater belum dapat diproses. Silakan coba kembali."},400);
  }
});