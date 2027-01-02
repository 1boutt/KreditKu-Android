import "jsr:@supabase/functions-js/edge-runtime.d.ts";
Deno.serve(async(req:Request)=>new Response(JSON.stringify({ok:true,strategy:"GFC_V1",message:"Historical backfill metode lama dinonaktifkan. Riwayat GFC dimulai dari sinyal live baru."}),{status:200,headers:{"Content-Type":"application/json","Cache-Control":"no-store"}}));
