import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
type Candle={candle_open:string;candle_close:string;open_price:number;high_price:number;low_price:number;close_price:number};
type Zone={type:"DEMAND"|"SUPPLY";proximal:number;distal:number;formed_at:string;base_start:string;base_end:string;departure_at:string;timeframe?:string};
const avg=(a:number[])=>a.length?a.reduce((s,v)=>s+v,0)/a.length:0;
function atr(c:Candle[],p=14){const tr=c.slice(1).map((x,i)=>Math.max(x.high_price-x.low_price,Math.abs(x.high_price-c[i].close_price),Math.abs(x.low_price-c[i].close_price)));return avg(tr.slice(-p));}
function findZones(c:Candle[],tf:string,lookback=140):Zone[]{
 const start=Math.max(0,c.length-lookback),out:Zone[]=[];
 for(let j=Math.max(start+2,2);j<c.length-1;j++){
  const a14=atr(c.slice(Math.max(0,j-20),j+1),14);if(!a14)continue;
  for(let len=1;len<=3;len++){
   const a=j-len+1;if(a<start)continue;
   const base=c.slice(a,j+1),bh=Math.max(...base.map(x=>x.high_price)),bl=Math.min(...base.map(x=>x.low_price));
   const body=avg(base.map(x=>Math.abs(x.close_price-x.open_price)));
   if(bh-bl>a14*1.35||body>a14*.75)continue;
   const next=c.slice(j+1,Math.min(c.length,j+4));if(!next.length)continue;
   const up=Math.max(...next.map(x=>x.close_price)),down=Math.min(...next.map(x=>x.close_price));let z:Zone|null=null;
   if(up>=bh+a14*1.15)z={type:"DEMAND",proximal:Math.max(...base.map(x=>Math.max(x.open_price,x.close_price))),distal:bl,formed_at:next[next.length-1].candle_close,base_start:base[0].candle_open,base_end:base.at(-1)!.candle_close,departure_at:next[0].candle_open,timeframe:tf};
   else if(down<=bl-a14*1.15)z={type:"SUPPLY",proximal:Math.min(...base.map(x=>Math.min(x.open_price,x.close_price))),distal:bh,formed_at:next[next.length-1].candle_close,base_start:base[0].candle_open,base_end:base.at(-1)!.candle_close,departure_at:next[0].candle_open,timeframe:tf};
   if(!z)continue;
   const after=c.filter(x=>Date.parse(x.candle_open)>Date.parse(z!.formed_at));
   if(after.some(x=>z!.type==="DEMAND"?x.low_price<=z!.proximal:x.high_price>=z!.proximal))continue;
   if(!out.some(x=>x.type===z!.type&&Math.abs(x.proximal-z!.proximal)<=a14*.15))out.push(z);
  }
 }
 return out.sort((a,b)=>Date.parse(b.formed_at)-Date.parse(a.formed_at)).slice(0,25);
}
function rejection(c:Candle,z:Zone){return z.type==="DEMAND"?c.low_price<=z.proximal&&c.low_price>=z.distal&&c.close_price>z.proximal&&c.close_price>c.open_price:c.high_price>=z.proximal&&c.high_price<=z.distal&&c.close_price<z.proximal&&c.close_price<c.open_price;}
function buildTargets(entry:number,risk:number,direction:"BUY"|"SELL",opposing:Zone[]){
 const xs=opposing.map(z=>z.proximal).filter(v=>direction==="BUY"?v>entry:v<entry).sort((a,b)=>direction==="BUY"?a-b:b-a);
 if(!xs.length)return [1,2,3].map((r,i)=>({price:direction==="BUY"?entry+r*risk:entry-r*risk,r_multiple:r,level:"TP"+(i+1)}));
 const cap=Math.min(3,Math.abs(xs[0]-entry)/risk*.9);
 if(cap<1.2)return [];
 const t3=cap,t2=Math.min(2,t3*.75),t1=Math.min(1,t2*.75);
 if(t1<.65)return [];
 return [t1,t2,t3].map((r,i)=>({price:direction==="BUY"?entry+r*risk:entry-r*risk,r_multiple:r,level:"TP"+(i+1)}));
}
Deno.serve(async(req:Request)=>{
 const json=(v:unknown,s=200)=>new Response(JSON.stringify(v),{status:s,headers:{"Content-Type":"application/json","Cache-Control":"no-store"}});
 if(req.method!=="POST")return json({error:"method_not_allowed"},405);
 try{
  const url=Deno.env.get("SUPABASE_URL"),service=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");if(!url||!service)return json({error:"supabase_not_configured"},503);
  const admin=createClient(url,service,{auth:{persistSession:false,autoRefreshToken:false}}),db=admin.schema("gain_family");
  const incoming=req.headers.get("x-worker-token")??"",{data:runtime,error:runtimeErr}=await db.from("worker_runtime").select("worker_token").eq("id",true).maybeSingle();
  if(runtimeErr)throw runtimeErr;if(!incoming||incoming!==runtime?.worker_token)return json({error:"worker_unauthorized"},401);
  const {data:cfgRow,error:cfgErr}=await db.from("app_config").select("config").eq("config_key","main").single();if(cfgErr)throw cfgErr;
  const cfg=cfgRow.config??{},symbol=String(cfg.signal_symbol??"XAUUSD"),entryTf=String(cfg.signal_entry_timeframe??"M15"),confirmTf=String(cfg.signal_confirmation_timeframe??"H1"),trendTf=String(cfg.signal_trend_timeframe??"H4");
  async function load(tf:string):Promise<Candle[]>{const {data,error}=await db.from("market_candles").select("candle_open,candle_close,open_price,high_price,low_price,close_price").eq("symbol",symbol).eq("timeframe",tf).order("candle_open",{ascending:true}).limit(2000);if(error)throw error;return (data??[]) as Candle[];}
  const [m15,h1,h4]=await Promise.all([load(entryTf),load(confirmTf),load(trendTf)]);
  if(m15.length<60||h1.length<25||h4.length<25)return json({ok:true,created:0,reason:"insufficient_candle_history",counts:{[entryTf]:m15.length,[confirmTf]:h1.length,[trendTf]:h4.length}},200);
  const {data:existing,error:existingErr}=await db.from("signals").select("rationale_internal").eq("strategy_code","SUPPLY_DEMAND_V1").eq("timeframe",entryTf).limit(2000);if(existingErr)throw existingErr;
  const seen=new Set((existing??[]).map((x:any)=>x.rationale_internal?.signal_bar_at).filter(Boolean));
  const rows:any[]=[];let nextAvailable=40,checked=0;
  for(let i=40;i<m15.length-1;i++){
   const last=m15[i],barAt=last.candle_open;if(seen.has(barAt)||i<nextAvailable)continue;
   const before=m15.slice(0,i),zones=findZones(before,entryTf),demand=zones.filter(z=>z.type==="DEMAND"),supply=zones.filter(z=>z.type==="SUPPLY");
   const zone=demand.filter(z=>rejection(last,z)).sort((a,b)=>Math.abs(last.close_price-a.proximal)-Math.abs(last.close_price-b.proximal))[0]??supply.filter(z=>rejection(last,z)).sort((a,b)=>Math.abs(last.close_price-a.proximal)-Math.abs(last.close_price-b.proximal))[0];
   if(!zone)continue;checked++;
   const direction=zone.type==="DEMAND"?"BUY":"SELL",entry=last.close_price,buffer=Math.max(atr(before,14)*.15,.01),sl=direction==="BUY"?zone.distal-buffer:zone.distal+buffer,risk=Math.abs(entry-sl);
   if(!Number.isFinite(risk)||risk<=0)continue;
   const t=Date.parse(last.candle_close),h1Before=h1.filter(x=>Date.parse(x.candle_close)<=t),h4Before=h4.filter(x=>Date.parse(x.candle_close)<=t);
   const hZones=[...findZones(h1Before,confirmTf),...findZones(h4Before,trendTf)],opposing=hZones.concat(zones).filter(z=>z.type!==(zone.type));
   const nearZone=(z:Zone)=>entry>=Math.min(z.proximal,z.distal)-risk*2&&entry<=Math.max(z.proximal,z.distal)+risk*2;
   const confluence={[confirmTf]:hZones.some(z=>z.timeframe===confirmTf&&z.type===zone.type&&nearZone(z)),[trendTf]:hZones.some(z=>z.timeframe===trendTf&&z.type===zone.type&&nearZone(z))};
   const tps=buildTargets(entry,risk,direction,opposing);if(tps.length!==3)continue;
   let tp1=false,tp2=false,tp3=false,closedAt=m15.at(-1)!.candle_close,exitPrice=m15.at(-1)!.close_price,exitReason="BACKTEST_WINDOW_END",resolvedAt=m15.length-1;
   let realizedR=0;
   for(let j=i+1;j<m15.length;j++){
    const c=m15[j],slHit=direction==="BUY"?c.low_price<=sl:c.high_price>=sl,hit=tps.map(x=>direction==="BUY"?c.high_price>=x.price:c.low_price<=x.price);
    if(slHit){exitReason=tp1||tp2?"BACKTEST_SL_AFTER_PARTIALS":"BACKTEST_SL";exitPrice=sl;closedAt=c.candle_close;realizedR=(tp1?tps[0].r_multiple/3:0)+(tp2?tps[1].r_multiple/3:0)+(tp3?tps[2].r_multiple/3:0)-(3-(Number(tp1)+Number(tp2)+Number(tp3)))/3;resolvedAt=j;break;}
    if(hit[0]&&!tp1){tp1=true;realizedR+=tps[0].r_multiple/3;exitReason="BACKTEST_TP1";exitPrice=tps[0].price;closedAt=c.candle_close;resolvedAt=j;}
    if(hit[1]&&!tp2){tp2=true;realizedR+=tps[1].r_multiple/3;exitReason="BACKTEST_TP2";exitPrice=tps[1].price;closedAt=c.candle_close;resolvedAt=j;}
    if(hit[2]&&!tp3){tp3=true;realizedR+=tps[2].r_multiple/3;exitReason="BACKTEST_TP3";exitPrice=tps[2].price;closedAt=c.candle_close;resolvedAt=j;break;}
   }
   if(exitReason==="BACKTEST_WINDOW_END"){const remaining=(3-Number(tp1)-Number(tp2)-Number(tp3))/3,mark=(direction==="BUY"?exitPrice-entry:entry-exitPrice)/risk;realizedR+=remaining*mark;}
   const historicalStatus=exitReason==="BACKTEST_TP3"?"tp3":exitReason.includes("SL")?"sl":"closed";
   const row={symbol,direction,timeframe:entryTf,entry_price:entry,stop_loss:sl,take_profits:tps,status:historicalStatus,strategy_code:"SUPPLY_DEMAND_V1",generated_at:last.candle_close,closed_at:closedAt,exit_price:exitPrice,exit_reason:exitReason,realized_r:realizedR,tp1_hit:tp1,tp2_hit:tp2,tp3_hit:tp3,rationale_internal:{is_historical:true,source:"Exness historical candles",backtest_version:"supply-demand-1.0.0",setup:"SUPPLY_DEMAND_RETEST_REJECTION",zone_type:zone.type,zone,signal_bar:{open:last.open_price,high:last.high_price,low:last.low_price,close:last.close_price},signal_bar_at:barAt,signal_bar_close:last.candle_close,entry_basis:"M15 closed-candle zone rejection",entry_timeframe:entryTf,confirmation_timeframe:confirmTf,trend_timeframe:trendTf,higher_timeframe_zones:hZones.slice(0,8),higher_timeframe_confluence:confluence,opposing_zones:opposing.slice(0,8),risk_distance:risk,sl_buffer:buffer,outcome:exitReason,realized_r:realizedR,evaluation_candles:resolvedAt-i,partial_exit_model:"Equal thirds at TP1/TP2/TP3; SL applied to remaining thirds; same-candle SL has priority"}};
   rows.push(row);seen.add(barAt);nextAvailable=resolvedAt+1;
  }
  let inserted=0,duplicates=0;for(let i=0;i<rows.length;i+=50){const {data,error}=await db.from("signals").insert(rows.slice(i,i+50)).select("id");if(error){if(error.code==="23505"){duplicates++;continue;}throw error;}inserted+=(data??[]).length;}
  return json({ok:true,source:"historical_candle_backtest",symbol,strategy:"SUPPLY_DEMAND_V1",created:inserted,duplicates,signals_checked:checked,candle_counts:{[entryTf]:m15.length,[confirmTf]:h1.length,[trendTf]:h4.length},first_candle:m15[0]?.candle_open,last_candle:m15.at(-1)?.candle_close,notice:"Historical supply and demand backtest; not a live trading signal."});
 }catch(e){console.error("gain-family-historical-backfill",e instanceof Error?e.message:"unknown");return json({error:"historical_backfill_failed",detail:e instanceof Error?e.message:"unknown"},500);}
});