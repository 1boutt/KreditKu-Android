import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
type Candle={candle_open:string;candle_close:string;open_price:number;high_price:number;low_price:number;close_price:number};
const cors={"Access-Control-Allow-Origin":"*","Access-Control-Allow-Headers":"authorization, x-client-info, apikey, content-type","Access-Control-Allow-Methods":"POST, OPTIONS"};
const json=(v:unknown,s=200)=>new Response(JSON.stringify(v),{status:s,headers:{...cors,"Content-Type":"application/json","Cache-Control":"no-store"}});
const dayKey=(iso:string)=>new Date(Date.parse(iso)+7*3600000).toISOString().slice(0,10);
Deno.serve(async(req:Request)=>{
 if(req.method==="OPTIONS")return new Response("ok",{headers:cors});
 if(req.method!=="POST")return json({error:"method_not_allowed"},405);
 try{
  const url=Deno.env.get("SUPABASE_URL"),service=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");if(!url||!service)return json({error:"supabase_not_configured"},503);
  const admin=createClient(url,service,{auth:{persistSession:false,autoRefreshToken:false}}),db=admin.schema("gain_family"),incoming=req.headers.get("x-worker-token")??"";
  if(incoming){const {data:r,error}=await db.from("worker_runtime").select("worker_token").eq("id",true).maybeSingle();if(error)throw error;if(!r?.worker_token||r.worker_token!==incoming)return json({error:"worker_unauthorized"},401);}
  else{const token=(req.headers.get("Authorization")??"").replace(/^Bearer\\s+/i,"").trim();if(!token)return json({error:"login_required"},401);const {data,error}=await admin.auth.getUser(token);if(error||!data.user)return json({error:"invalid_session"},401);}
  const {data:cfgRow,error:cfgErr}=await db.from("app_config").select("config").eq("config_key","main").single();if(cfgErr)throw cfgErr;
  const cfg=(cfgRow.config??{}) as Record<string,unknown>,symbol=String(cfg.signal_symbol??"XAUUSD"),pip=Number(cfg.gfc_pip_size)||0.01;
  const {data:candles,error}=await db.from("market_candles").select("candle_open,candle_close,open_price,high_price,low_price,close_price").eq("symbol",symbol).eq("timeframe","H1").order("candle_open",{ascending:true}).limit(2000);
  if(error)throw error;const h1=(candles??[]) as Candle[];if(h1.length<3)return json({ok:true,strategy:"GFC",created_signal:null,reason:"insufficient_h1"});
  if(Date.now()-Date.parse(h1.at(-1)!.candle_close)>2*3600000)return json({ok:true,strategy:"GFC",created_signal:null,reason:"stale_h1_waiting_for_market"});
  const day=dayKey(h1.at(-1)!.candle_open),today=h1.filter(c=>dayKey(c.candle_open)===day),prior=h1.filter(c=>dayKey(c.candle_open)<day);
  if(today.length<3||!prior.length)return json({ok:true,strategy:"GFC",created_signal:null,reason:"waiting_for_third_h1_open",today_candles:today.length});
  const first=today[0],second=today[1],third=today[2],prev=prior.at(-1)!;
  const buy=second.close_price>first.close_price,sell=second.close_price<first.close_price;
  if(!buy&&!sell)return json({ok:true,strategy:"GFC",created_signal:null,reason:"no_directional_confirmation",reference:{previous_day_close:prev.close_price,first_h1_open:first.open_price,first_h1_close:first.close_price,second_h1_close:second.close_price}});
  const direction=buy?"BUY":"SELL",entry=third.open_price,sl=buy?first.close_price-pip:first.close_price+pip,sign=buy?1:-1;
  const tps=[20,40,60].map((p,i)=>({level:"TP"+(i+1),pips:p,price:entry+sign*p*pip}));
  const {data:existing,error:existingErr}=await db.from("signals").select("id").eq("strategy_code","GFC_V1").eq("timeframe","H1").eq("rationale_internal->>trade_day",day).limit(1);if(existingErr)throw existingErr;
  let created=null;
  if(!existing?.length){
   const row={symbol,direction,timeframe:"H1",entry_price:entry,stop_loss:sl,take_profits:tps,status:"active",strategy_code:"GFC_V1",generated_at:third.candle_open,rationale_internal:{strategy_name:"GFC (Gain Family Candle)",trade_day:day,previous_day_close:prev.close_price,first_h1:{open:first.open_price,high:first.high_price,low:first.low_price,close:first.close_price,at:first.candle_open},second_h1:{open:second.open_price,high:second.high_price,low:second.low_price,close:second.close_price,at:second.candle_open},third_h1_open:third.open_price,signal_bar_at:third.candle_open,entry_rule:"Entry at open of third H1 candle after second H1 candle closes beyond first H1 close",pip_size:pip,tp_pips:[20,40,60],source:"Exness H1 candles",is_historical:false}};
   const {data,error}=await db.from("signals").insert(row).select().single();if(error)throw error;created=data;
  }
  const {data:open,error:openErr}=await db.from("signals").select("id,direction,status,entry_price,stop_loss,take_profits,tp1_hit,tp2_hit,tp3_hit,rationale_internal,generated_at").eq("strategy_code","GFC_V1").in("status",["active","tp1","tp2"]);
  if(openErr)throw openErr;let updated=0;const latest=h1.at(-1)!;
  for(const s of open??[]){if(Date.parse(latest.candle_open)<=Date.parse(s.generated_at))continue;const isBuy=s.direction==="BUY",slHit=isBuy?latest.low_price<=Number(s.stop_loss):latest.high_price>=Number(s.stop_loss),t=(s.take_profits??[]) as any[],hit=t.map(x=>isBuy?latest.high_price>=Number(x.price):latest.low_price<=Number(x.price));let patch:any={updated_at:new Date().toISOString()},status=s.status;
   if(slHit){status="sl";patch={...patch,status,closed_at:latest.candle_close,exit_price:s.stop_loss,exit_reason:"SL"};}
   else if(hit[2]){status="tp3";patch={...patch,status,tp1_hit:true,tp2_hit:true,tp3_hit:true,closed_at:latest.candle_close,exit_price:t[2].price,exit_reason:"TP3"};}
   else if(hit[1]){status="tp2";patch={...patch,status,tp1_hit:true,tp2_hit:true,tp3_hit:false,exit_price:t[1].price,exit_reason:"TP2"};}
   else if(hit[0]){status="tp1";patch={...patch,status,tp1_hit:true,exit_price:t[0].price,exit_reason:"TP1"};}
   if(status!==s.status){const hit1=Boolean(s.tp1_hit)||Boolean(hit[0]),hit2=Boolean(s.tp2_hit)||Boolean(hit[1]),hit3=Boolean(s.tp3_hit)||Boolean(hit[2]);const partial=(Number(hit1)+Number(hit2)+Number(hit3))*20/3;const pips=Number((status==="sl"?partial-(3-Number(hit1)-Number(hit2)-Number(hit3))*20/3:status==="tp3"?20:partial).toFixed(1));patch.rationale_internal={...(s.rationale_internal??{}),realized_pips:pips,realized_percent:Number((pips*pip/Number(s.entry_price)*100).toFixed(4))};const {error}=await db.from("signals").update(patch).eq("id",s.id);if(error)throw error;updated++;}
  }
  return json({ok:true,strategy:"GFC_V1",strategy_name:"GFC (Gain Family Candle)",symbol,day,previous_day_close:prev.close_price,first_h1_close:first.close_price,second_h1_close:second.close_price,entry:third.open_price,direction,stop_loss:sl,take_profits:tps,created_signal:created,updated_signals:updated});
 }catch(e){console.error("gain-family-signal-engine",e instanceof Error?e.message:"unknown");return json({error:"gfc_engine_error",detail:e instanceof Error?e.message:"unknown"},500);}
});