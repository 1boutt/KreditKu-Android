import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "npm:@supabase/supabase-js@2";

const headers = {
  "Content-Type": "application/json",
  "Cache-Control": "no-store",
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info",
  "Access-Control-Allow-Methods": "POST, OPTIONS"
};
const json = (body: unknown, status = 200) => new Response(JSON.stringify(body), {status, headers});
const required = (key: string) => {
  const value = Deno.env.get(key)?.trim();
  if (!value) throw new Error("Konfigurasi server belum lengkap: " + key);
  return value;
};
const clean = (v: unknown, max = 240) => String(v ?? "").trim().replace(/[\r\n\t]/g, " ").slice(0,max);

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", {headers});
  if (req.method !== "POST") return json({error:"Method not allowed"},405);
  let orderId: string | null = null;
  try {
    const auth = req.headers.get("Authorization") ?? "";
    const jwt = auth.toLowerCase().startsWith("bearer ") ? auth.slice(7).trim() : "";
    if (!jwt) return json({error:"Silakan login kembali."},401);
    const secretKeys = Deno.env.get("SUPABASE_SECRET_KEYS");
    const serviceKey = secretKeys ? JSON.parse(secretKeys).default : required("SUPABASE_SERVICE_ROLE_KEY");
    const admin = createClient(required("SUPABASE_URL"),serviceKey,{auth:{persistSession:false}});
    const {data:authData,error:authError} = await admin.auth.getUser(jwt);
    if (authError || !authData.user) return json({error:"Sesi login tidak valid."},401);
    const user = authData.user;
    const input = await req.json();
    const ship = input.shipping ?? {};
    const recipient = clean(ship.recipient_name,100);
    const phone = clean(ship.recipient_phone,30);
    const street = clean(ship.street,400);
    const city = clean(ship.city,100);
    const postal = clean(ship.postal_code,20);
    if (![recipient,phone,street,city].every(Boolean)) return json({error:"Lengkapi nama, nomor HP, alamat, dan kota pengiriman."},400);

    const {data:cart,error:cartError} = await admin.from("grocery_cart_items")
      .select("id,quantity,product_id,grocery_products(id,sku,name,unit_name,retail_price,stock_on_hand,is_active,category_id)")
      .eq("customer_id",user.id);
    if (cartError || !cart?.length) return json({error:"Keranjang kosong atau tidak dapat dimuat."},400);

    const lines: any[] = [];
    let subtotal = 0;
    for (const item of cart) {
      const p = item.grocery_products;
      const qty = Number(item.quantity);
      if (!p || p.is_active !== true || !Number.isFinite(qty) || qty <= 0 || qty > Number(p.stock_on_hand)) {
        return json({error:"Stok atau status salah satu produk berubah. Periksa kembali keranjang."},409);
      }
      let unit = Number(p.retail_price);
      const {data:tier} = await admin.from("grocery_product_tier_prices")
        .select("unit_price,min_qty").eq("product_id",p.id).lte("min_qty",qty)
        .order("min_qty",{ascending:false}).limit(1).maybeSingle();
      if (tier) unit = Number(tier.unit_price);
      const total = Math.round(unit * qty * 100) / 100;
      subtotal += total;
      lines.push({product_id:p.id,sku_snapshot:p.sku ?? "",product_name_snapshot:p.name,unit_snapshot:p.unit_name,quantity:qty,unit_price:unit,line_total:total});
    }
    subtotal = Math.round(subtotal * 100) / 100;

    const {data:zones,error:zoneError} = await admin.from("grocery_shipping_zones").select("id")
      .eq("city",city).eq("is_active",true).limit(1);
    if (zoneError || !zones?.length) return json({error:"Wilayah pengiriman belum tersedia. Hubungi admin untuk pengaturan ongkir kota ini."},400);
    const {data:rate,error:rateError} = await admin.from("grocery_shipping_rates").select("id,base_fee,courier_name,service_name")
      .eq("zone_id",zones[0].id).eq("is_active",true).order("base_fee").limit(1).maybeSingle();
    if (rateError || !rate) return json({error:"Tarif kurir untuk wilayah ini belum tersedia."},400);
    const shippingFee = Number(rate.base_fee);
    const grandTotal = Math.round((subtotal + shippingFee) * 100) / 100;
    if (!Number.isFinite(grandTotal) || grandTotal <= 0 || Math.round(grandTotal) !== grandTotal) {
      return json({error:"Total pembayaran harus berupa rupiah bulat."},400);
    }

    const now = new Date();
    const orderNumber = "MSF-" + now.toISOString().slice(0,10).replaceAll("-","") + "-" + crypto.randomUUID().slice(0,6).toUpperCase();
    const snapshot = {recipient_name:recipient,recipient_phone:phone,street,city,postal_code:postal};
    const {data:order,error:orderError} = await admin.from("grocery_orders").insert({
      order_number:orderNumber,customer_id:user.id,subtotal,shipping_total:shippingFee,grand_total:grandTotal,
      shipping_address_snapshot:snapshot,shipping_method:clean(rate.courier_name + " " + rate.service_name,100),
      shipping_status:"awaiting_confirmation",order_status:"pending",payment_provider:"tipzy",payment_status:"unpaid"
    }).select("id").single();
    if (orderError || !order) return json({error:"Pesanan belum dapat dibuat."},500);
    orderId = order.id;
    const {error:lineError} = await admin.from("grocery_order_items").insert(lines.map(x=>({...x,order_id:order.id})));
    if (lineError) {
      await admin.from("grocery_orders").delete().eq("id",order.id);
      return json({error:"Detail pesanan gagal disimpan."},500);
    }

    const {data:sentinel,error:productError} = await admin.from("products").select("id").limit(1).maybeSingle();
    if (productError || !sentinel) {
      await admin.from("grocery_orders").delete().eq("id",order.id);
      return json({error:"Produk referensi pembayaran belum tersedia."},500);
    }
    const {data:profile} = await admin.from("profiles").select("full_name,phone").eq("id",user.id).maybeSingle();
    const {data:cashOrder,error:cashError} = await admin.from("cash_purchase_orders").insert({
      order_number:orderNumber,customer_id:user.id,product_id:sentinel.id,
      product_brand:"Mitra Sidofast",product_model:"Pesanan Grosir " + orderNumber,
      unit_price:grandTotal,recipient_name:recipient,recipient_phone:phone || profile?.phone || "",
      shipping_street:street,shipping_rt_rw:"",shipping_kelurahan:"",shipping_kecamatan:"",
      shipping_city:city,shipping_postal_code:postal,shipping_method:clean(rate.courier_name + " " + rate.service_name,100),
      shipping_insurance:false,payment_status:"unpaid",purchase_type:"cash",merchant_name:"MyPay"
    }).select("id").single();
    if (cashError || !cashOrder) {
      await admin.from("grocery_orders").delete().eq("id",order.id);
      return json({error:"Penghubung pembayaran Tipzy belum dapat dibuat."},500);
    }
    const {error:linkError} = await admin.from("grocery_orders").update({cash_order_id:cashOrder.id}).eq("id",order.id);
    if (linkError) {
      await admin.from("cash_purchase_orders").delete().eq("id",cashOrder.id);
      await admin.from("grocery_orders").delete().eq("id",order.id);
      return json({error:"Referensi pembayaran gagal disimpan."},500);
    }
    await admin.from("grocery_cart_items").delete().eq("customer_id",user.id);
    return json({order_id:order.id,order_number:orderNumber,cash_order_id:cashOrder.id,amount:grandTotal});
  } catch (error) {
    if (orderId) {
      try {
        const keys = Deno.env.get("SUPABASE_SECRET_KEYS");
        const key = keys ? JSON.parse(keys).default : required("SUPABASE_SERVICE_ROLE_KEY");
        const admin = createClient(required("SUPABASE_URL"),key,{auth:{persistSession:false}});
        await admin.from("grocery_orders").delete().eq("id",orderId);
      } catch (_) {}
    }
    console.error("create-grocery-order:",error instanceof Error?error.message:"unknown");
    return json({error:error instanceof Error?error.message:"Pesanan belum dapat dibuat."},400);
  }
});
