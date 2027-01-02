import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
type Candle={candle_open:string;candle_close:string;open_price:number;high_price:number;low_price:number;close_price:number};
const cors={"Access-Control-Allow-Origin":"*","Access-Control-Allow-Headers":"authorization, x-client-info, apikey, content-type","Access-Control-Allow-Methods":"GET, OPTIONS"};
const json=(v:unknown,s=200)=>new Response(JSON.stringify(v),{status:s,headers:{...cors,"Content-Type":"application/json","Cache-Control":"no-store"}});
const dayKey=(iso:string)=>new Date(Date.parse(iso)+7*3600000).toISOString().slice(0,10);
Deno.serve(async(req:Request)=>{
 if(req.method==="OPTIONS")return new Response("ok",{headers:cors});
 if(req.method!=="GET")return json({error:"method_not_allowed"},405);
 try{
  const token=(req.headers.get("Authorization")??"").replace(/^Bearer\s+/i,"").trim();
  if(!token)return json({error:"login_required"},401);
  const url=Deno.env.get("SUPABASE_URL"),service=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if(!url||!service)return json({error:"supabase_not_configured"},503);
  const admin=createClient(url,service,{auth:{persistSession:false,autoRefreshToken:false}});
  const {data:auth,error:authErr}=await admin.auth.getUser(token);
  if(authErr||!auth.user)return json({error:"invalid_session"},401);
  const db=admin.schema("gain_family");
  const {data:member,error:memberErr}=await db.from("member_access").select("access_state,ib_verified,exness_balance_band,trial_ends_at").eq("user_id",auth.user.id).maybeSingle();
  if(memberErr)throw memberErr;
  if(!member)return json({error:"member_access_not_found"},403);
  const cfgRow=await db.from("app_config").select("config").eq("config_key","main").maybeSingle();
  const cfg=(cfgRow.data?.config??{}) as Record<string,unknown>,minimum=Number(cfg.minimum_balance_band??3),band=Number(member.exness_balance_band);
  const eligible=member.ib_verified===true&&Number.isInteger(band)&&band>=minimum&&band<=6;
  const trial=!!member.trial_ends_at&&Date.parse(member.trial_ends_at)>Date.now();
  if(member.access_state==="blocked"||!(eligible||trial))return json({error:"backtest_access_denied"},403);
  const symbol=String(cfg.signal_symbol??"XAUUSD"),pip=Number(cfg.gfc_pip_size)||0.01;
  const {data,error}=await db.from("market_candles").select("candle_open,candle_close,open_price,high_price,low_price,close_price").eq("symbol",symbol).eq("timeframe","H1").order("candle_open",{ascending:true}).limit(5000);
  if(error)throw error;
  const candles=(data??[]) as Candle[];
  if(candles.length<3)return json({ok:true,strategy:"GFC_V1",status:"insufficient_data",available_candles:candles.length,backtest:null});
  const byDay=new Map<string,{c:Candle,i:number}[]>();
  candles.forEach((c,i)=>{const d=dayKey(c.candle_open);if(!byDay.has(d))byDay.set(d,[]);byDay.get(d)!.push({c,i});});
  const trades:any[]=[];
  for(const [day,bars] of byDay){
   if(bars.length<3)continue;
   const first=bars[0].c,second=bars[1].c,third=bars[2].c;
   const direction=second.close_price>first.close_price?"BUY":second.close_price<first.close_price?"SELL":null;
   if(!direction)continue;
   const buy=direction==="BUY",entry=third.open_price,sl=buy?first.close_price-pip:first.close_price+pip,sign=buy?1:-1;
   const targets=[20,40,60].map(distance=>entry+sign*distance);
   let tp1=false,tp2=false,tp3=false,exit:number|null=null,reason="OPEN",exitAt:string|null=null;
   for(let j=2;j<bars.length;j++){
    const bar=bars[j].c;
    const stop=buy?bar.low_price<=sl:bar.high_price>=sl;
    const h1=buy?bar.high_price>=targets[0]:bar.low_price<=targets[0];
    const h2=buy?bar.high_price>=targets[1]:bar.low_price<=targets[1];
    const h3=buy?bar.high_price>=targets[2]:bar.low_price<=targets[2];
    if(stop){reason="SL";exit=sl;exitAt=bar.candle_close;break;}
    if(h1)tp1=true;if(h2)tp2=true;
    if(h3){tp1=true;tp2=true;tp3=true;reason="TP3";exit=targets[2];exitAt=bar.candle_close;break;}
   }
   const realized=exit===null?0:Number((buy?exit-entry:entry-exit).toFixed(3));
   trades.push({day,direction,entry,stop_loss:sl,tp1:targets[0],tp2:targets[1],tp3:targets[2],tp1_hit:tp1,tp2_hit:tp2,tp3_hit:tp3,status:reason,exit_price:exit,exit_at:exitAt,realized_price_units:realized,first_h1_open:first.open_price,first_h1_close:first.close_price,second_h1_open:second.open_price,second_h1_close:second.close_price,entry_at:third.candle_open});
  }
  let equity=0,peak=0,maxDrawdown=0,grossProfit=0,grossLoss=0;
  const closed=trades.filter(t=>t.status!=="OPEN");
  for(const t of closed){equity+=t.realized_price_units;peak=Math.max(peak,equity);maxDrawdown=Math.max(maxDrawdown,peak-equity);if(t.realized_price_units>0)grossProfit+=t.realized_price_units;else grossLoss+=Math.abs(t.realized_price_units);}
  const wins=closed.filter(t=>t.status==="TP3").length,losses=closed.filter(t=>t.status==="SL").length;
  const backtest={period_start:candles[0].candle_open,period_end:candles.at(-1)!.candle_close,available_candles:candles.length,total_signals:trades.length,closed_trades:closed.length,open_trades:trades.length-closed.length,buy_signals:trades.filter(t=>t.direction==="BUY").length,sell_signals:trades.filter(t=>t.direction==="SELL").length,tp1_hits:trades.filter(t=>t.tp1_hit).length,tp2_hits:trades.filter(t=>t.tp2_hit).length,tp3_hits:wins,sl_hits:losses,win_rate_percent:closed.length?Number((wins/closed.length*100).toFixed(2)):0,net_profit_price_units:Number(equity.toFixed(3)),gross_profit_price_units:Number(grossProfit.toFixed(3)),gross_loss_price_units:Number(grossLoss.toFixed(3)),max_drawdown_price_units:Number(maxDrawdown.toFixed(3)),profit_factor:grossLoss?Number((grossProfit/grossLoss).toFixed(2)):null,average_price_units_per_closed_trade:closed.length?Number((equity/closed.length).toFixed(3)):0};
  return json({ok:true,strategy:"GFC_V1",strategy_name:"GFC (Gain Family Candle)",rules:{timeframe:"H1",timezone:"Asia/Jakarta",confirmation:"BUY jika Close H1 kedua > Close H1 pertama; SELL jika Close H1 kedua < Close H1 pertama",entry:"Open H1 ketiga",stop_loss:"Close H1 pertama ± 1 pip buffer",take_profit_price_distance:[20,40,60],exit_model:"SL atau TP3 sebagai hasil akhir; TP1/TP2 dicatat sebagai milestone, tanpa asumsi partial close",intrabar_priority:"SL diprioritaskan jika SL dan TP tersentuh pada candle yang sama"},backtest,trades:trades.slice().reverse()});
 }catch(e){console.error("gain-family-backtest",e instanceof Error?e.message:"unknown");return json({error:"backtest_failed",detail:e instanceof Error?e.message:"unknown"},500);}
});