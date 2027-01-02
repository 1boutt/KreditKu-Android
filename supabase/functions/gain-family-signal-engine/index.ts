import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
const cors={"Access-Control-Allow-Origin":"*","Access-Control-Allow-Headers":"authorization, x-client-info, apikey, content-type","Access-Control-Allow-Methods":"POST, OPTIONS"};
type Candle={candle_open:string;candle_close:string;open_price:number;high_price:number;low_price:number;close_price:number};
type Zone={type:"DEMAND"|"SUPPLY";proximal:number;distal:number;formed_at:string;base_start:string;base_end:string;departure_at:string;timeframe?:string};
const n=(v:unknown,d:number)=>Number.isFinite(Number(v))?Number(v):d;
function atr(c:Candle[],period=14){const tr=c.slice(1).map((x,i)=>Math.max(x.high_price-x.low_price,Math.abs(x.high_price-c[i].close_price),Math.abs(x.low_price-c[i].close_price)));const a=tr.slice(-period);return a.length?a.reduce((s,v)=>s+v,0)/a.length:0;}
function findZones(c:Candle[],tf:string,lookback=160):Zone[]{
 const start=Math.max(0,c.length-lookback),out:Zone[]=[];
 for(let j=Math.max(start+2,2);j<c.length-1;j++){
  const baseAtr=atr(c.slice(Math.max(0,j-20),j+1),14);if(!baseAtr)continue;
  for(let len=1;len<=3;len++){
   const a=j-len+1;if(a<start)continue;
   const base=c.slice(a,j+1),bh=Math.max(...base.map(x=>x.high_price)),bl=Math.min(...base.map(x=>x.low_price));
   const body=base.reduce((s,x)=>s+Math.abs(x.close_price-x.open_price),0)/len;
   if(bh-bl>baseAtr*1.35||body>baseAtr*.75)continue;
   const next=c.slice(j+1,Math.min(c.length,j+4));if(!next.length)continue;
   const up=Math.max(...next.map(x=>x.close_price)),down=Math.min(...next.map(x=>x.close_price));
   let z:Zone|null=null;
   if(up>=bh+baseAtr*1.15)z={type:"DEMAND",proximal:Math.max(...base.map(x=>Math.max(x.open_price,x.close_price))),distal:bl,formed_at:next[next.length-1].candle_close,base_start:base[0].candle_open,base_end:base[base.length-1].candle_close,departure_at:next[0].candle_open,timeframe:tf};
   else if(down<=bl-baseAtr*1.15)z={type:"SUPPLY",proximal:Math.min(...base.map(x=>Math.min(x.open_price,x.close_price))),distal:bh,formed_at:next[next.length-1].candle_close,base_start:base[0].candle_open,base_end:base[base.length-1].candle_close,departure_at:next[0].candle_open,timeframe:tf};
   if(!z)continue;
   const after=c.filter(x=>Date.parse(x.candle_open)>Date.parse(z!.formed_at));
   const retested=after.some(x=>z!.type==="DEMAND"?x.low_price<=z!.proximal:x.high_price>=z!.proximal);
   if(retested)continue;
   if(!out.some(x=>x.type===z!.type&&Math.abs(x.proximal-z!.proximal)<=baseAtr*.15))out.push(z);
  }
 }
 return out.sort((a,b)=>Date.parse(b.formed_at)-Date.parse(a.formed_at)).slice(0,30);
}
function rejection(c:Candle,z:Zone){return z.type==="DEMAND"?c.low_price<=z.proximal&&c.low_price>=z.distal&&c.close_price>z.proximal&&c.close_price>c.open_price:c.high_price>=z.proximal&&c.high_price<=z.distal&&c.close_price<z.proximal&&c.close_price<c.open_price;}
function targets(entry:number,risk:number,direction:"BUY"|"SELL",opposing:Zone[]){
 const candidates=opposing.map(z=>z.proximal).filter(v=>direction==="BUY"?v>entry:v<entry).sort((a,b)=>direction==="BUY"?a-b:b-a);
 if(!candidates.length)return [1,2,3].map((r,i)=>({price:direction==="BUY"?entry+r*risk:entry-r*risk,r_multiple:r,level:"TP"+(i+1)}));
 const cap=Math.min(3,Math.abs(candidates[0]-entry)/risk*.9);
 if(cap<1.2)return [];
 const t3=cap,t2=Math.min(2,t3*.75),t1=Math.min(1,t2*.75);
 if(t1<.65)return [];
 return [t1,t2,t3].map((r,i)=>({price:direction==="BUY"?entry+r*risk:entry-r*risk,r_multiple:r,level:"TP"+(i+1)}));
}
Deno.serve(async(req:Request)=>{
 const json=(v:unknown,s=200)=>new Response(JSON.stringify(v),{status:s,headers:{...cors,"Content-Type":"application/json","Cache-Control":"no-store"}});
 if(req.method==="OPTIONS")return new Response("ok",{headers:cors});if(req.method!=="POST")return json({error:"method_not_allowed"},405);
 try{
  const url=Deno.env.get("SUPABASE_URL"),service=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");if(!url||!service)return json({error:"supabase_not_configured"},503);
  const admin=createClient(url,service,{auth:{persistSession:false,autoRefreshToken:false}}),db=admin.schema("gain_family");
  const workerToken=req.headers.get("x-worker-token")??"";
  if(workerToken){const {data:r,error}=await db.from("worker_runtime").select("worker_token").eq("id",true).maybeSingle();if(error)throw error;if(!r?.worker_token||r.worker_token!==workerToken)return json({error:"worker_unauthorized"},401);}
  else{const token=(req.headers.get("Authorization")??"").replace(/^Bearer\s+/i,"").trim();if(!token)return json({error:"login_required"},401);const {data,error}=await admin.auth.getUser(token);if(error||!data.user)return json({error:"invalid_session"},401);}
  const {data:cfgRow,error:cfgErr}=await db.from("app_config").select("config").eq("config_key","main").single();if(cfgErr)throw cfgErr;
  const cfg=cfgRow.config??{};if(cfg.signal_engine_enabled!==true)return json({error:"signal_engine_disabled"},409);
  const symbol=String(cfg.signal_symbol??"XAUUSD"),entryTf=String(cfg.signal_entry_timeframe??"M15"),confirmTf=String(cfg.signal_confirmation_timeframe??"H1"),trendTf=String(cfg.signal_trend_timeframe??"H4");
  async function load(tf:string,limit=240):Promise<Candle[]>{const {data,error}=await db.from("market_candles").select("candle_open,candle_close,open_price,high_price,low_price,close_price").eq("symbol",symbol).eq("timeframe",tf).order("candle_open",{ascending:false}).limit(limit);if(error)throw error;return (data??[]).reverse() as Candle[];}
  const [m15,h1,h4]=await Promise.all([load(entryTf),load(confirmTf),load(trendTf)]);
  if(m15.length<40||h1.length<20||h4.length<20)return json({error:"insufficient_candle_history",counts:{[entryTf]:m15.length,[confirmTf]:h1.length,[trendTf]:h4.length}},409);
  const now=Date.now(),last=m15.at(-1)!,ages={[entryTf]:(now-Date.parse(last.candle_close))/1000,[confirmTf]:(now-Date.parse(h1.at(-1)!.candle_close))/1000,[trendTf]:(now-Date.parse(h4.at(-1)!.candle_close))/1000};
  const maxAge=n(cfg.signal_max_candle_age_seconds,1800);
  if(ages[entryTf]>maxAge||ages[confirmTf]>Math.max(maxAge,7200)||ages[trendTf]>Math.max(maxAge,28800))return json({error:"stale_market_data",ages_seconds:ages},409);
  const priorM15=m15.slice(0,-1),zones=findZones(priorM15,entryTf),demand=zones.filter(z=>z.type==="DEMAND"),supply=zones.filter(z=>z.type==="SUPPLY");
  const h1zones=findZones(h1.filter(x=>Date.parse(x.candle_close)<=Date.parse(last.candle_close)),confirmTf),h4zones=findZones(h4.filter(x=>Date.parse(x.candle_close)<=Date.parse(last.candle_close)),trendTf);
  const hitDemand=demand.filter(z=>rejection(last,z)).sort((a,b)=>Math.abs(last.close_price-a.proximal)-Math.abs(last.close_price-b.proximal))[0];
  const hitSupply=supply.filter(z=>rejection(last,z)).sort((a,b)=>Math.abs(last.close_price-a.proximal)-Math.abs(last.close_price-b.proximal))[0];
  const zone=hitDemand??hitSupply??null,direction=zone?(zone.type==="DEMAND"?"BUY":"SELL"):null;
  const allOpposing=[...zones,...h1zones,...h4zones].filter(z=>z.type===(direction==="BUY"?"SUPPLY":"DEMAND"));
  const riskAtr=atr(m15,14),entry=last.close_price,buffer=Math.max(riskAtr*.15,0.01);
  const sl=zone?(direction==="BUY"?zone.distal-buffer:zone.distal+buffer):null,risk=sl===null?0:Math.abs(entry-sl);
  const tp=direction&&risk>0?targets(entry,risk,direction,allOpposing):[];
  const {data:active,error:activeErr}=await db.from("signals").select("id,status").eq("strategy_code","SUPPLY_DEMAND_V1").in("status",["active","tp1","tp2"]);if(activeErr)throw activeErr;
  const {data:existing,error:existingErr}=await db.from("signals").select("id,rationale_internal").eq("timeframe",entryTf).eq("strategy_code","SUPPLY_DEMAND_V1").order("generated_at",{ascending:false}).limit(1);if(existingErr)throw existingErr;
  const already=(existing?.[0]?.rationale_internal?.signal_bar_at===last.candle_open);
  let created=null;
  if(zone&&direction&&risk>0&&tp.length===3&&!already&&(active??[]).length===0){
   const sameH1=h1zones.filter(z=>z.type===zone.type&&entry>=Math.min(z.proximal,z.distal)-riskAtr*2&&entry<=Math.max(z.proximal,z.distal)+riskAtr*2).length>0;
   const sameH4=h4zones.filter(z=>z.type===zone.type&&entry>=Math.min(z.proximal,z.distal)-riskAtr*3&&entry<=Math.max(z.proximal,z.distal)+riskAtr*3).length>0;
   const row={symbol,direction,timeframe:entryTf,entry_price:entry,stop_loss:sl,take_profits:tp,status:"active",strategy_code:"SUPPLY_DEMAND_V1",generated_at:last.candle_close,rationale_internal:{setup:"SUPPLY_DEMAND_RETEST_REJECTION",zone_type:zone.type,zone,signal_bar:{open:last.open_price,high:last.high_price,low:last.low_price,close:last.close_price},signal_bar_at:last.candle_open,entry_basis:"M15 closed-candle rejection",entry_timeframe:entryTf,confirmation_timeframe:confirmTf,trend_timeframe:trendTf,higher_timeframe_confluence:{[confirmTf]:sameH1,[trendTf]:sameH4},opposing_zones:allOpposing.slice(0,5),risk_distance:risk,sl_buffer:buffer,source:"Exness candles in Supabase",engine_version:"supply-demand-1.0.0",is_historical:false}};
   const {data,error}=await db.from("signals").insert(row).select().single();if(error)throw error;created=data;
  }
  const {data:open,error:openErr}=await db.from("signals").select("id,direction,status,stop_loss,take_profits,tp1_hit,tp2_hit,tp3_hit").eq("strategy_code","SUPPLY_DEMAND_V1").in("status",["active","tp1","tp2"]);if(openErr)throw openErr;
  let updated=0;
  for(const s of open??[]){const buy=s.direction==="BUY",slHit=buy?last.low_price<=Number(s.stop_loss):last.high_price>=Number(s.stop_loss),tps=Array.isArray(s.take_profits)?s.take_profits:[],hit=tps.map((t:any)=>buy?last.high_price>=Number(t.price):last.low_price<=Number(t.price));let patch:any={updated_at:new Date().toISOString()},status=s.status;
   if(slHit){status="sl";patch={...patch,status,closed_at:last.candle_close,exit_price:s.stop_loss,exit_reason:"SL"};}
   else if(hit[2]){status="tp3";patch={...patch,status,tp1_hit:true,tp2_hit:true,tp3_hit:true,closed_at:last.candle_close,exit_price:tps[2]?.price,exit_reason:"TP3"};}
   else if(hit[1]){status="tp2";patch={...patch,status,tp1_hit:true,tp2_hit:true,tp3_hit:false};}
   else if(hit[0]){status="tp1";patch={...patch,status,tp1_hit:true};}
   if(status!==s.status){const {error}=await db.from("signals").update(patch).eq("id",s.id);if(error)throw error;updated++;}
  }
  return json({ok:true,source:"Supabase market_candles",strategy:"SUPPLY_DEMAND_V1",symbol,ages_seconds:ages,counts:{[entryTf]:m15.length,[confirmTf]:h1.length,[trendTf]:h4.length},zones:{demand:demand.length,supply:supply.length},analysis:{direction,zone,setup:zone?"SUPPLY_DEMAND_RETEST_REJECTION":"NONE"},created_signal:created,updated_signals:updated});
 }catch(e){console.error("gain-family-signal-engine",e instanceof Error?e.message:"unknown");return json({error:"signal_engine_error",detail:e instanceof Error?e.message:"unknown"},500);}
});