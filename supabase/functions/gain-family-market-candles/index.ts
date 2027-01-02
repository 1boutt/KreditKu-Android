import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "GET, OPTIONS",
};
const TIMEFRAMES: Record<string, number> = { M1:60, M5:300, M15:900, M30:1800, H1:3600, H4:14400, D1:86400 };
const DEFAULT_CONFIG = { minimum_balance_band: 3, market_symbol: "XAUUSD", chart_timeframes: ["M1","M5","M15","M30","H1","H4","D1"] };
const b64url = (bytes: Uint8Array) => btoa(String.fromCharCode(...bytes)).replace(/\+/g,"-").replace(/\//g,"_").replace(/=+$/g,"");
const hexBytes = (value: string) => {
  if (!/^[0-9a-fA-F]+$/.test(value) || value.length % 2) throw new Error("Invalid hex key");
  return new Uint8Array(value.match(/.{2}/g)!.map((v)=>parseInt(v,16)));
};
function pemBytes(value:string):Uint8Array {
  const body=value.replace(/-----BEGIN PRIVATE KEY-----|-----END PRIVATE KEY-----|\s/g,"");
  return Uint8Array.from(atob(body),(c)=>c.charCodeAt(0));
}
async function signingKey(value:string):Promise<CryptoKey> {
  let pkcs8:Uint8Array;
  if(value.trim().startsWith("-----BEGIN PRIVATE KEY-----")) pkcs8=pemBytes(value.trim());
  else {
    const raw=hexBytes(value.trim());
    if(raw.length!==64) throw new Error("EXN_PRIVATE_KEY must be 128 hex chars or PKCS#8 PEM");
    const prefix=hexBytes("302e020100300506032b657004220420");
    pkcs8=new Uint8Array(prefix.length+32); pkcs8.set(prefix); pkcs8.set(raw.slice(0,32),prefix.length);
  }
  return await crypto.subtle.importKey("pkcs8",pkcs8,{name:"Ed25519"},false,["sign"]);
}
function httpsOrigin(value:string):string {
  const url=new URL(value);
  if(url.protocol!=="https:"||url.username||url.password||url.pathname!=="/"||url.search||url.hash) throw new Error("Expected HTTPS origin");
  return url.origin;
}
async function exnessGet(host:string,path:string,apiKey:string,key:CryptoKey) {
  const timestamp=Date.now();
  const payload=new TextEncoder().encode(JSON.stringify({api_key:apiKey,idempotency_key:"",timestamp,sign_version:1,method:"GET",path,body_hash:b64url(new Uint8Array(await crypto.subtle.digest("SHA-256",new Uint8Array())))}));
  const headers={
    "EXN-API-KEY":apiKey,"EXN-IDEMPOTENCY-KEY":"","EXN-TIMESTAMP":String(timestamp),"EXN-SIGN-VERSION":"1",
    "EXN-DATA":b64url(payload),"EXN-SIGN":b64url(new Uint8Array(await crypto.subtle.sign("Ed25519",key,payload))),
    "User-Agent":"GainFamilySignals/1.0",
  };
  for(let attempt=0;attempt<3;attempt++){
    const response=await fetch(host+path,{method:"GET",headers,redirect:"error",signal:AbortSignal.timeout(15000)});
    if(response.ok)return await response.json();
    if(![429,500,502,503,504].includes(response.status)||attempt===2) throw new Error("Exness Trading API HTTP "+response.status);
    await new Promise(resolve=>setTimeout(resolve,700*(attempt+1)));
  }
  throw new Error("Exness Trading API unavailable");
}
Deno.serve(async(req:Request)=>{
  if(req.method==="OPTIONS")return new Response("ok",{headers:cors});
  const json=(body:unknown,status=200)=>new Response(JSON.stringify(body),{status,headers:{...cors,"Content-Type":"application/json","Cache-Control":"no-store"}});
  if(req.method!=="GET")return json({error:"method_not_allowed"},405);
  let cachedFallback:any[]=[];
  let fallbackSymbol="XAUUSD",fallbackTimeframe="M15";
  try{
    const token=(req.headers.get("Authorization")??"").replace(/^Bearer\s+/i,"").trim();
    if(!token)return json({error:"Sesi login diperlukan."},401);
    const supabaseUrl=Deno.env.get("SUPABASE_URL"),serviceKey=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
    if(!supabaseUrl||!serviceKey)return json({error:"Konfigurasi Supabase belum lengkap."},503);
    const admin=createClient(supabaseUrl,serviceKey,{auth:{persistSession:false,autoRefreshToken:false}});
    const {data:authData,error:authError}=await admin.auth.getUser(token);
    if(authError||!authData.user)return json({error:"Sesi tidak valid."},401);
    const db=admin.schema("gain_family");
    const {data:cfgRow}=await db.from("app_config").select("config").eq("config_key","main").maybeSingle();
    const config={...DEFAULT_CONFIG,...(cfgRow?.config??{})};
    const {data:member,error:memberError}=await db.from("member_access").select("access_state,ib_verified,exness_balance_band,trial_ends_at").eq("user_id",authData.user.id).maybeSingle();
    if(memberError)throw memberError;
    if(!member)return json({error:"Akses anggota tidak ditemukan."},403);
    const minimumBand=Number(config.minimum_balance_band??3),band=Number(member.exness_balance_band);
    const eligible=member.ib_verified===true&&Number.isInteger(band)&&band>=minimumBand&&band<=6;
    const trialActive=!!member.trial_ends_at&&new Date(member.trial_ends_at).getTime()>Date.now();
    if(member.access_state==="blocked"||!(eligible||trialActive))return json({error:"Akses chart memerlukan masa trial aktif atau verifikasi IB dan rentang saldo yang memenuhi syarat."},403);
    const url=new URL(req.url),timeframe=(url.searchParams.get("timeframe")??"M15").toUpperCase();
    const configuredFrames=Array.isArray(config.chart_timeframes)?config.chart_timeframes.map((v:unknown)=>String(v).toUpperCase()):Object.keys(TIMEFRAMES);
    if(!(timeframe in TIMEFRAMES)||!configuredFrames.includes(timeframe))return json({error:"unsupported_timeframe"},400);
    const limit=Number(url.searchParams.get("limit")??"300");
    if(!Number.isInteger(limit)||limit<50||limit>500)return json({error:"invalid_limit"},400);
    const apiKey=Deno.env.get("EXN_API_KEY"),accountId=Deno.env.get("EXN_ACCOUNT_ID"),discoveryBase=Deno.env.get("EXN_DISCOVERY_BASE_URL"),privateKey=Deno.env.get("EXN_PRIVATE_KEY");
    if(!apiKey||!accountId||!discoveryBase||!privateKey)return json({error:"Kredensial Trading API Exness belum dipasang di Supabase Secrets."},503);
    if(!/^[1-9][0-9]*$/.test(accountId)||BigInt(accountId)>18446744073709551615n)return json({error:"EXN_ACCOUNT_ID tidak valid."},503);
    const key=await signingKey(privateKey),gateway=httpsOrigin(discoveryBase);
    const discovery=await exnessGet(gateway,"/v1/trading/access-point?account_id="+encodeURIComponent(accountId),apiKey,key);
    const accessPoint=httpsOrigin(String(discovery.access_point??""));
    const seconds=TIMEFRAMES[timeframe],nowMs=Date.now(),now=Math.floor(nowMs/1000),currentOpen=now-(now%seconds);
    const symbol=String(config.market_symbol??"XAUUSD");fallbackSymbol=symbol;fallbackTimeframe=timeframe;
    const {data:cached,error:cacheError}=await db.from("market_candles").select("symbol,candle_open,candle_close,open_price,high_price,low_price,close_price,tick_count").eq("symbol",symbol).eq("timeframe",timeframe).order("candle_open",{ascending:false}).limit(limit);
    if(cacheError)throw cacheError;
    cachedFallback=(cached??[]).reverse();
    const latestCached=cachedFallback.at(-1),cacheFresh=!!latestCached&&(nowMs-Date.parse(latestCached.candle_close))<=Math.max(seconds*3000,180000);
    if(cachedFallback.length>=Math.min(50,limit)&&cacheFresh)return json({symbol,timeframe,source:"Supabase cached Exness candles",cached:true,stale:false,updated_at:latestCached.candle_close,stored:cachedFallback.length,candles:cachedFallback.map((c:any)=>({start:Math.floor(Date.parse(c.candle_open)/1000),open:Number(c.open_price),high:Number(c.high_price),low:Number(c.low_price),close:Number(c.close_price),ticks:Number(c.tick_count??0)}))});
    const stampOf=(v:unknown)=>{if(typeof v==="number"||(typeof v==="string"&&/^\d+(\.\d+)?$/.test(v))){const n=Number(v);return n<1e12?n*1000:n;}return Date.parse(String(v));};
    const {data:latestKnown,error:latestError}=await db.from("market_candles").select("candle_close").eq("symbol",symbol).order("candle_close",{ascending:false}).limit(1).maybeSingle();
    if(latestError)throw latestError;
    const knownMs=latestKnown?.candle_close?Date.parse(latestKnown.candle_close):0;
    const utc=new Date(nowMs),day=utc.getUTCDay(),hour=utc.getUTCHours(),likelyMarketOpen=(day>=1&&day<=4)||(day===5&&hour<22)||(day===0&&hour>=21);
    const anchorMs=likelyMarketOpen?nowMs:(knownMs>0?knownMs:nowMs);
    const params=new URLSearchParams({instrument:symbol,price_type:"both",timeframe,from:new Date(anchorMs-limit*seconds*1000).toISOString(),count:String(limit)});
    const payload=await exnessGet(accessPoint,"/v1/market-data/accounts/"+accountId+"/candles?"+params.toString(),apiKey,key);
    const rows=Array.isArray(payload?.candles)?payload.candles:[];
    const candles=rows.flatMap((row:Record<string,unknown>)=>{
      try{
        const stamp=stampOf(row.time),bid=row.bid as Record<string,unknown>,ask=row.ask as Record<string,unknown>;
        if(!Number.isFinite(stamp)||!bid||!ask||stamp+seconds*1000>Date.now())return[];
        const prices:Record<string,number>={};
        for(const k of ["open","high","low","close"]){const b=Number(bid[k]),a=Number(ask[k]);if(!Number.isFinite(b)||!Number.isFinite(a))return[];prices[k]=(b+a)/2;}
        if(Object.values(prices).some(v=>v<=0))return[];
        return[{start:Math.floor(stamp/1000),open:prices.open,high:prices.high,low:prices.low,close:prices.close,ticks:Number(row.volume??0)}];
      }catch{return[];}
    }).sort((a:{start:number},b:{start:number})=>a.start-b.start).slice(-limit);
    const storedRows=candles.map((c:{start:number,open:number,high:number,low:number,close:number,ticks:number})=>({symbol,timeframe,candle_open:new Date(c.start*1000).toISOString(),candle_close:new Date((c.start+seconds)*1000).toISOString(),open_price:c.open,high_price:c.high,low_price:c.low,close_price:c.close,tick_count:Number.isFinite(c.ticks)?Math.round(c.ticks):0,source:"exness"}));
    if(storedRows.length){
      const {error:saveError}=await db.from("market_candles").upsert(storedRows,{onConflict:"symbol,timeframe,candle_open"});
      if(saveError)throw saveError;
      await db.from("worker_status").upsert({worker_name:"exness-xauusd",connection_state:"connected",last_candle_at:storedRows[storedRows.length-1].candle_close,last_tick_at:new Date().toISOString(),last_error_code:null,updated_at:new Date().toISOString()},{onConflict:"worker_name"});
    }
    if(!candles.length&&cachedFallback.length)return json({symbol:cachedFallback.at(-1)?.symbol??fallbackSymbol,timeframe:fallbackTimeframe,source:"Supabase cached Exness candles",cached:true,stale:true,updated_at:cachedFallback.at(-1)?.candle_close,warning:"Exness mengembalikan candle kosong untuk sesi ini; menampilkan histori tersimpan.",stored:cachedFallback.length,candles:cachedFallback.map((x:any)=>({start:Math.floor(Date.parse(x.candle_open)/1000),open:Number(x.open_price),high:Number(x.high_price),low:Number(x.low_price),close:Number(x.close_price),ticks:Number(x.tick_count??0)}))});
    return json({symbol,timeframe,source:"Exness Trading API",cached:false,stale:false,updated_at:new Date().toISOString(),stored:storedRows.length,candles});
  }catch(error){
    console.error("gain-family-market-candles:",error instanceof Error?error.message:"unknown");
    try{
    if(cachedFallback.length)return json({symbol:cachedFallback.at(-1)?.symbol??fallbackSymbol,timeframe:fallbackTimeframe,source:"Supabase cached Exness candles",cached:true,stale:true,updated_at:cachedFallback.at(-1)?.candle_close,warning:"Data Exness sedang tidak dapat diperbarui; menampilkan candle tersimpan.",stored:cachedFallback.length,candles:cachedFallback.map((c:any)=>({start:Math.floor(Date.parse(c.candle_open)/1000),open:Number(c.open_price),high:Number(c.high_price),low:Number(c.low_price),close:Number(c.close_price),ticks:Number(c.tick_count??0)}))});
    console.error("Market candle fetch failed:",error instanceof Error?error.message:"unknown");
    const aggregateSource:Record<string,{tf:string,ratio:number}>={M5:{tf:"M1",ratio:5},M15:{tf:"M5",ratio:3},M30:{tf:"M15",ratio:2},H1:{tf:"M15",ratio:4},H4:{tf:"H1",ratio:4},D1:{tf:"H4",ratio:6}};
    const source=aggregateSource[fallbackTimeframe];
    if(source){
      const {data:base,error:baseError}=await db.from("market_candles").select("candle_open,candle_close,open_price,high_price,low_price,close_price,tick_count").eq("symbol",fallbackSymbol).eq("timeframe",source.tf).order("candle_open",{ascending:false}).limit(limit*source.ratio+source.ratio);
      if(baseError){console.error("Candle aggregation read failed:",baseError.message);return json({error:"Data candle cadangan tidak dapat dibaca.",timeframe:fallbackTimeframe},502);}
      const groups=new Map<number,any[]>();
      for(const x of (base??[]).reverse()){const ms=Date.parse(x.candle_open),key=Math.floor(ms/(seconds*1000))*seconds*1000;if(!groups.has(key))groups.set(key,[]);groups.get(key)!.push(x);}
      const aggregate=[...groups.entries()].filter(([,xs])=>xs.length===source.ratio).sort((a,b)=>a[0]-b[0]).slice(-limit).map(([ms,xs])=>({symbol:fallbackSymbol,timeframe:fallbackTimeframe,candle_open:new Date(ms).toISOString(),candle_close:new Date(ms+seconds*1000).toISOString(),open_price:xs[0].open_price,high_price:Math.max(...xs.map(x=>Number(x.high_price))),low_price:Math.min(...xs.map(x=>Number(x.low_price))),close_price:xs.at(-1).close_price,tick_count:xs.reduce((s,x)=>s+Number(x.tick_count??0),0),source:"exness_aggregate_"+source.tf}));
      if(aggregate.length){
        const {error:saveError}=await db.from("market_candles").upsert(aggregate,{onConflict:"symbol,timeframe,candle_open"});
        if(saveError)console.error("Candle aggregation cache write failed:",saveError.message);
        return json({symbol:fallbackSymbol,timeframe:fallbackTimeframe,source:"Supabase aggregated Exness candles",cached:true,stale:true,updated_at:aggregate.at(-1)?.candle_close,aggregated_from:source.tf,stored:aggregate.length,candles:aggregate.map((x:any)=>({start:Math.floor(Date.parse(x.candle_open)/1000),open:Number(x.open_price),high:Number(x.high_price),low:Number(x.low_price),close:Number(x.close_price),ticks:Number(x.tick_count)}))});
      }
    }
    return json({symbol:fallbackSymbol,timeframe:fallbackTimeframe,source:"No fresh Exness candles",cached:false,stale:true,warning:"Data timeframe ini sedang belum tersedia dari Exness dan cache candle masih kosong.",stored:0,candles:[]},200);
    }catch(fallbackError){console.error("Market candle fallback failed:",fallbackError instanceof Error?fallbackError.message:"unknown");return json({symbol:fallbackSymbol,timeframe:fallbackTimeframe,source:"Fallback unavailable",cached:false,stale:true,warning:"Data candle belum dapat diambil; coba perbarui kembali.",stored:0,candles:[]},200);}
  }
});