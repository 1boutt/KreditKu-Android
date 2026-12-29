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
  let cashOrderId: string | null = null;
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
      .select("id,quantity,product_id,grocery_products(id,sku,name,unit_name,retail_price,stock_on_hand,is_active,category_id,weight_kg)")
      .eq("customer_id",user.id);
    if (cartError || !cart?.length) return json({error:"Keranjang kosong atau tidak dapat dimuat."},400);

    const promoResult = await admin.from("grocery_promotions").select("*").eq("is_active",true);
    const promotions = promoResult.data ?? [];
    const lines: any[] = [];
    let subtotal = 0;
    let totalWeight = 0;
    for (const item of cart) {
      const p = item.grocery_products;
      const qty = Number(item.quantity);
      totalWeight += Math.max(0,Number(p?.weight_kg ?? 0))*qty;
      if (!p || p.is_active !== true || !Number.isFinite(qty) || qty <= 0 || qty > Number(p.stock_on_hand)) {
        return json({error:"Stok atau status salah satu produk berubah. Periksa kembali keranjang."},409);
      }
      let unit = Number(p.retail_price);
      const {data:tier} = await admin.from("grocery_product_tier_prices")
        .select("unit_price,min_qty").eq("product_id",p.id).lte("min_qty",qty)
        .order("min_qty",{ascending:false}).limit(1).maybeSingle();
      if (tier) unit = Number(tier.unit_price);
      const applicablePromos = promotions.filter((promo:any) => {
        const starts = promo.starts_at ? new Date(promo.starts_at).getTime() : 0;
        const ends = promo.ends_at ? new Date(promo.ends_at).getTime() : Number.MAX_SAFE_INTEGER;
        const now = Date.now();
        const products = Array.isArray(promo.product_ids) ? promo.product_ids : [];
        const categories = Array.isArray(promo.category_ids) ? promo.category_ids : [];
        return starts <= now && ends >= now &&
          (products.length === 0 && categories.length === 0 || products.includes(p.id) || categories.includes(p.category_id));
      });
      for (const promo of applicablePromos) {
        const cut = promo.discount_type === "percent"
          ? unit * Number(promo.discount_value) / 100
          : Number(promo.discount_value);
        unit = Math.max(0,unit-Math.max(0,cut));
      }
      const total = Math.round(unit * qty * 100) / 100;
      subtotal += total;
      lines.push({product_id:p.id,sku_snapshot:p.sku ?? "",product_name_snapshot:p.name,unit_snapshot:p.unit_name,quantity:qty,unit_price:unit,line_total:total});
    }
    subtotal = Math.round(subtotal * 100) / 100;
    let discount = 0;
    let voucherId: string | null = null;
    let voucherCode: string | null = null;
    const requestedVoucher = clean(input.voucher_code,60).toUpperCase();
    if (requestedVoucher) {
      const {data:voucher,error:voucherError} = await admin.from("grocery_vouchers").select("*")
        .eq("code",requestedVoucher).eq("is_active",true).maybeSingle();
      if (voucherError || !voucher) return json({error:"Kode voucher tidak ditemukan atau tidak aktif."},400);
      const now = Date.now();
      if ((voucher.starts_at && new Date(voucher.starts_at).getTime()>now) ||
          (voucher.ends_at && new Date(voucher.ends_at).getTime()<now)) return json({error:"Voucher belum berlaku atau sudah kedaluwarsa."},400);
      if (subtotal < Number(voucher.min_purchase ?? 0)) return json({error:"Belanja belum memenuhi minimum voucher."},400);
      const {count:usedTotal} = await admin.from("grocery_voucher_redemptions").select("id",{count:"exact",head:true}).eq("voucher_id",voucher.id);
      const {count:usedByCustomer} = await admin.from("grocery_voucher_redemptions").select("id",{count:"exact",head:true}).eq("voucher_id",voucher.id).eq("customer_id",user.id);
      if (voucher.usage_quota != null && Number(usedTotal ?? 0)>=Number(voucher.usage_quota)) return json({error:"Kuota voucher telah habis."},400);
      if (Number(usedByCustomer ?? 0)>=Number(voucher.per_customer_limit ?? 1)) return json({error:"Batas penggunaan voucher untuk akun ini telah tercapai."},400);
      const eligibleProducts = Array.isArray(voucher.applicable_product_ids)?voucher.applicable_product_ids:[];
      const eligibleCategories = Array.isArray(voucher.applicable_category_ids)?voucher.applicable_category_ids:[];
      if (eligibleProducts.length || eligibleCategories.length) {
        const eligible = cart.some((item:any) => eligibleProducts.includes(item.product_id) || eligibleCategories.includes(item.grocery_products?.category_id));
        if (!eligible) return json({error:"Voucher tidak berlaku untuk produk di keranjang."},400);
      }
      discount = voucher.discount_type === "percent" ? subtotal*Number(voucher.discount_value)/100 : Number(voucher.discount_value);
      if (voucher.max_discount != null) discount = Math.min(discount,Number(voucher.max_discount));
      discount = Math.max(0,Math.min(subtotal,discount));
      voucherId = String(voucher.id);
      voucherCode = requestedVoucher;
    }

    const {data:zones,error:zoneError} = await admin.from("grocery_shipping_zones").select("id")
      .eq("city",city).eq("is_active",true).limit(1);
    if (zoneError || !zones?.length) return json({error:"Wilayah pengiriman belum tersedia. Hubungi admin untuk pengaturan ongkir kota ini."},400);
    const {data:rate,error:rateError} = await admin.from("grocery_shipping_rates").select("id,base_fee,per_kg_fee,free_shipping_minimum,courier_name,service_name")
      .eq("zone_id",zones[0].id).eq("is_active",true).order("base_fee").limit(1).maybeSingle();
    if (rateError || !rate) return json({error:"Tarif kurir untuk wilayah ini belum tersedia."},400);
    let shippingFee = Number(rate.base_fee) + Number(rate.per_kg_fee ?? 0) * totalWeight;
    if (rate.free_shipping_minimum != null && subtotal >= Number(rate.free_shipping_minimum)) shippingFee = 0;
    shippingFee = Math.round(shippingFee*100)/100;
    const grandTotal = Math.round((subtotal - discount + shippingFee) * 100) / 100;
    if (!Number.isFinite(grandTotal) || grandTotal <= 0 || Math.round(grandTotal) !== grandTotal) {
      return json({error:"Total pembayaran harus berupa rupiah bulat."},400);
    }

    const now = new Date();
    const orderNumber = "MSF-" + now.toISOString().slice(0,10).replaceAll("-","") + "-" + crypto.randomUUID().slice(0,6).toUpperCase();
    const snapshot = {recipient_name:recipient,recipient_phone:phone,street,city,postal_code:postal};
    const {data:order,error:orderError} = await admin.from("grocery_orders").insert({
      order_number:orderNumber,customer_id:user.id,subtotal,discount_total:discount,shipping_total:shippingFee,grand_total:grandTotal,
      voucher_code:voucherCode,shipping_address_snapshot:snapshot,shipping_method:clean(rate.courier_name + " " + rate.service_name,100),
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
    cashOrderId = cashOrder.id;
    const {error:linkError} = await admin.from("grocery_orders").update({cash_order_id:cashOrder.id}).eq("id",order.id);
    if (linkError) {
      await admin.from("cash_purchase_orders").delete().eq("id",cashOrder.id);
      await admin.from("grocery_orders").delete().eq("id",order.id);
      return json({error:"Referensi pembayaran gagal disimpan."},500);
    }
    if (voucherId) {
      const {error:redemptionError} = await admin.from("grocery_voucher_redemptions").insert({voucher_id:voucherId,customer_id:user.id,order_id:order.id,discount_amount:discount});
      if (redemptionError) {
        await admin.from("cash_purchase_orders").delete().eq("id",cashOrder.id);
        await admin.from("grocery_orders").delete().eq("id",order.id);
        return json({error:"Voucher gagal dicatat. Silakan coba kembali."},500);
      }
    }
    await admin.from("grocery_cart_items").delete().eq("customer_id",user.id);
    return json({order_id:order.id,order_number:orderNumber,cash_order_id:cashOrder.id,amount:grandTotal});
  } catch (error) {
    if (orderId) {
      try {
        const keys = Deno.env.get("SUPABASE_SECRET_KEYS");
        const key = keys ? JSON.parse(keys).default : required("SUPABASE_SERVICE_ROLE_KEY");
        const admin = createClient(required("SUPABASE_URL"),key,{auth:{persistSession:false}});
        if (cashOrderId) await admin.from("cash_purchase_orders").delete().eq("id",cashOrderId);
        await admin.from("grocery_orders").delete().eq("id",orderId);
      } catch (_) {}
    }
    console.error("create-grocery-order:",error instanceof Error?error.message:"unknown");
    return json({error:error instanceof Error?error.message:"Pesanan belum dapat dibuat."},400);
  }
});
