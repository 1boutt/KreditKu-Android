import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import {createClient} from "https://esm.sh/@supabase/supabase-js@2";
const TF:Record<string,number>={M1:60,M5:300,M15:900,M30:1800,H1:3600,H4:14400,D1:86400};
const b64=(b:Uint8Array)=>btoa(String.fromCharCode(...b)).replace(/\+/g,"-").replace(/\//g,"_").replace(/=+$/g,"");
const hex=(s:string)=>{if(!/^[0-9a-fA-F]+$/.test(s)||s.length%2)throw new Error("Invalid EXN private key");return new Uint8Array(s.match(/.{2}/g)!.map(x=>parseInt(x,16)));};
function pem(s:string){return Uint8Array.from(atob(s.replace(/-----BEGIN PRIVATE KEY-----|-----END PRIVATE KEY-----|\s/g,"")),c=>c.charCodeAt(0));}
async function keyFor(s:string){let raw:Uint8Array;if(s.trim().startsWith("-----BEGIN PRIVATE KEY-----"))raw=pem(s.trim());else{const k=hex(s.trim());if(k.length!==64)throw new Error("EXN_PRIVATE_KEY format invalid");const prefix=hex("302e020100300506032b657004220420");raw=new Uint8Array(prefix.length+32);raw.set(prefix);raw.set(k.slice(0,32),prefix.length);}return await crypto.subtle.importKey("pkcs8",raw,{name:"Ed25519"},false,["sign"]);}
function origin(s:string){const u=new URL(s);if(u.protocol!=="https:"||u.username||u.password||u.pathname!=="/"||u.search||u.hash)throw new Error("Invalid Exness HTTPS origin");return u.origin;}
async function get(host:string,path:string,api:string,key:CryptoKey){const ts=Date.now(),bodyHash=b64(new Uint8Array(await crypto.subtle.digest("SHA-256",new Uint8Array()))),payload=new TextEncoder().encode(JSON.stringify({api_key:api,idempotency_key:"",timestamp:ts,sign_version:1,method:"GET",path,body_hash:bodyHash})),headers={"EXN-API-KEY":api,"EXN-IDEMPOTENCY-KEY":"","EXN-TIMESTAMP":String(ts),"EXN-SIGN-VERSION":"1","EXN-DATA":b64(payload),"EXN-SIGN":b64(new Uint8Array(await crypto.subtle.sign("Ed25519",key,payload))),"User-Agent":"GainFamilySupabaseWorker/2.0"};for(let i=0;i<3;i++){const r=await fetch(host+path,{headers,redirect:"error",signal:AbortSignal.timeout(15000)});if(r.ok)return await r.json();if(![429,500,502,503,504].includes(r.status)||i===2)throw new Error("Exness API HTTP "+r.status);await new Promise(ok=>setTimeout(ok,900*(i+1)));}throw new Error("Exness API unavailable");}
function stampOf(v:unknown){if(typeof v==="number"||(typeof v==="string"&&/^\d+(\.\d+)?$/.test(v))){const n=Number(v);return n<1e12?n*1000:n;}return Date.parse(String(v));}
Deno.serve(async(req:Request)=>{
 const out=(v:unknown,s=200)=>new Response(JSON.stringify(v),{status:s,headers:{"Content-Type":"application/json","Cache-Control":"no-store"}});
 if(req.method!=="POST")return out({error:"method_not_allowed"},405);
 try{
  const url=Deno.env.get("SUPABASE_URL"),service=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY"),api=Deno.env.get("EXN_API_KEY"),account=Deno.env.get("EXN_ACCOUNT_ID"),discovery=Deno.env.get("EXN_DISCOVERY_BASE_URL"),privateKey=Deno.env.get("EXN_PRIVATE_KEY");
  if(!url||!service||!api||!account||!discovery||!privateKey)return out({error:"supabase_or_exness_secrets_missing"},503);
  const admin=createClient(url,service,{auth:{persistSession:false,autoRefreshToken:false}}),db=admin.schema("gain_family"),incoming=req.headers.get("x-worker-token")??"";
  const {data:runtime,error:runtimeErr}=await db.from("worker_runtime").select("worker_token").eq("id",true).maybeSingle();if(runtimeErr)throw runtimeErr;if(!incoming||incoming!==runtime?.worker_token)return out({error:"worker_unauthorized"},401);
  if(!/^[1-9][0-9]*$/.test(account)||BigInt(account)>18446744073709551615n)throw new Error("EXN_ACCOUNT_ID invalid");
  const {data:cfgRow,error:cfgErr}=await db.from("app_config").select("config").eq("config_key","main").single();if(cfgErr)throw cfgErr;
  const cfg=cfgRow.config??{},symbol=String(cfg.signal_symbol??cfg.market_symbol??"XAUUSD"),configured=Array.isArray(cfg.chart_timeframes)?cfg.chart_timeframes.map((x:unknown)=>String(x).toUpperCase()).filter((x:string)=>x in TF):Object.keys(TF);
  const {data:latestKnown,error:latestErr}=await db.from("market_candles").select("candle_close").eq("symbol",symbol).order("candle_close",{ascending:false}).limit(1).maybeSingle();if(latestErr)throw latestErr;
  const nowMs=Date.now(),knownMs=latestKnown?.candle_close?Date.parse(latestKnown.candle_close):0,utc=new Date(nowMs),day=utc.getUTCDay(),hour=utc.getUTCHours(),likelyMarketOpen=(day>=1&&day<=4)||(day===5&&hour<22)||(day===0&&hour>=21),anchorMs=likelyMarketOpen?nowMs:(knownMs>0?knownMs:nowMs);
  const secondary=configured.filter((x:string)=>x!=="M15"),slot=Math.floor(nowMs/120000)%Math.max(1,secondary.length),toSync=[...(configured.includes("M15")?["M15"]:[]),...(secondary[slot]?[secondary[slot]]:[])];
  const key=await keyFor(privateKey),gateway=origin(discovery),disc=await get(gateway,"/v1/trading/access-point?account_id="+encodeURIComponent(account),api,key),host=origin(String(disc.access_point??""));
  const counts:Record<string,number>={},latest:Record<string,string>={},errors:Record<string,string>={};
  for(const tf of toSync){
   try{
    const sec=TF[tf],open=Math.floor(anchorMs/1000),limit=tf==="M1"||tf==="M5"?300:tf==="M15"?240:tf==="M30"?200:tf==="H1"?180:tf==="H4"?120:90;
    const q=new URLSearchParams({instrument:symbol,price_type:"both",timeframe:tf,from:new Date(anchorMs-limit*sec*1000).toISOString(),count:String(limit)});
    const payload=await get(host,"/v1/market-data/accounts/"+account+"/candles?"+q.toString(),api,key);
    const rows=(Array.isArray(payload?.candles)?payload.candles:[]).flatMap((c:Record<string,unknown>)=>{
     const ms=stampOf(c.time),bid=c.bid as Record<string,unknown>,ask=c.ask as Record<string,unknown>;
     if(!Number.isFinite(ms)||!bid||!ask||ms+sec*1000>Date.now())return[];
     const px:Record<string,number>={};for(const k of ["open","high","low","close"]){const b=Number(bid[k]),a=Number(ask[k]);if(!Number.isFinite(b)||!Number.isFinite(a))return[];px[k]=(a+b)/2;}
     if(Object.values(px).some(v=>v<=0))return[];
     return[{symbol,timeframe:tf,candle_open:new Date(ms).toISOString(),candle_close:new Date(ms+sec*1000).toISOString(),open_price:px.open,high_price:px.high,low_price:px.low,close_price:px.close,tick_count:Number(c.volume??0)||0,source:"exness"}];
    }).sort((a:any,b:any)=>a.candle_open.localeCompare(b.candle_open));
    if(rows.length){const {error}=await db.from("market_candles").upsert(rows,{onConflict:"symbol,timeframe,candle_open"});if(error)throw error;counts[tf]=rows.length;latest[tf]=rows.at(-1).candle_close;}else counts[tf]=0;
   }catch(e){const detail=e instanceof Error?e.message:(typeof e==="string"?e:JSON.stringify(e)??String(e));errors[tf]=detail;if(/HTTP 429|429/.test(detail))break;}
  }
  const stamp=new Date().toISOString();
  await db.from("worker_status").upsert({worker_name:"exness-xauusd",connection_state:Object.keys(latest).length?"connected":"degraded",last_candle_at:latest.M15??null,last_error_code:Object.keys(errors).length?Object.values(errors).join("; ").slice(0,500):null,updated_at:stamp},{onConflict:"worker_name"});
  const historical=await fetch(url+"/functions/v1/gain-family-historical-backfill",{method:"POST",headers:{"Content-Type":"application/json","x-worker-token":incoming},body:JSON.stringify({source:"scheduled_worker"})}),hist=await historical.json().catch(()=>({error:"invalid_historical_response"}));
  if(!historical.ok)throw new Error("Historical backfill HTTP "+historical.status);
  const engine=await fetch(url+"/functions/v1/gain-family-signal-engine",{method:"POST",headers:{"Content-Type":"application/json","x-worker-token":incoming},body:JSON.stringify({source:"scheduled_worker"})}),engineBody=await engine.json().catch(()=>({error:"invalid_engine_response"}));
  if(!engine.ok&&engine.status!==409)throw new Error("Signal engine HTTP "+engine.status);
  return out({ok:true,source:"Supabase scheduled Edge Function",symbol,timeframes_requested:toSync,candles:counts,latest,errors,historical_backfill:hist,signal_engine:engineBody,updated_at:stamp});
 }catch(e){const message=e instanceof Error?e.message:"unknown";console.error("gain-family-supabase-worker",message);if(message.includes("Exness API HTTP 429"))return out({ok:true,exness_sync:"rate_limited",retry:"next_cron",notice:"Exness rate limited; cached candles remain available."});return out({error:"worker_failed",detail:message},502);}
});