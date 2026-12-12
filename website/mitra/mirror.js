
(()=>{
 const c=window.MYPAY_STORE||{};
 const $=s=>document.querySelector(s);
 const set=(s,v)=>{const e=$(s);if(e&&v)e.textContent=v;};
 set("#eyebrow",c.eyebrow);
 set("#heroTitle",c.headline);
 set("#heroText",c.subhead);
 set("#heroMark",c.mark);
 set("#footerName",c.title);
 set("#footerText",c.footer);
 set("#year",String(new Date().getFullYear()));
 const nav=$("#nav");
 if(nav&&Array.isArray(c.nav)){
   nav.innerHTML=c.nav.map((v,i)=>'<a href="#katalog" data-nav="'+i+'">'+String(v).replace(/[&<>"]/g,'')+'</a>').join("");
   nav.querySelectorAll("a").forEach(a=>a.addEventListener("click",()=>{
     const label=a.textContent.trim().toLowerCase();
     const tiles=Array.from($("#tiles")?.querySelectorAll(".tile")||[]);
     const match=tiles.find(t=>t.dataset.category===label);
     if(match)match.click();
     else $("#katalog")?.scrollIntoView({behavior:"smooth",block:"start"});
   }));
 }
 const benefits=$("#benefits");
 if(benefits&&Array.isArray(c.benefits)){
   benefits.innerHTML=c.benefits.map(v=>'<div class="benefit">'+String(v).replace(/[&<>"]/g,'')+'</div>').join("");
 }
 const tiles=$("#tiles");
 if(tiles&&Array.isArray(c.categories)&&!tiles.children.length){
   tiles.innerHTML=c.categories.map((v,i)=>{
     const sub=(c.categorySub||[])[i]||"Jelajahi pilihan produk";
     const safe=String(v).replace(/[&<>"]/g,'');
     const detail=String(sub).replace(/[&<>"]/g,'');
     return '<button type="button" class="tile" data-category="'+safe.toLowerCase()+'"><strong>'+safe+'</strong><small>'+detail+'</small></button>';
   }).join("");
 }
 const title=$("#catalogTitle");if(title)title.textContent="Belanja "+(c.title||"mitra");
 const desc=$("#catalogText");if(desc)desc.textContent="Pilih produk dari katalog MyPay yang tersedia untuk mitra ini.";
})();
