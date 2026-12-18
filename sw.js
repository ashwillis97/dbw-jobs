// OneYard offline support: keeps the app itself available with weak or no signal.
// Data calls to Supabase are never cached here; the app queues those itself.
const CACHE='oneyard-v2';
const SHELL=['./','./index.html','./favicon.svg','./favicon-32.png','./oneyard-icon-180.png'];
self.addEventListener('install',e=>{self.skipWaiting();e.waitUntil(caches.open(CACHE).then(c=>c.addAll(SHELL)).catch(()=>{}))});
self.addEventListener('activate',e=>e.waitUntil(caches.keys().then(ks=>Promise.all(ks.filter(k=>k!==CACHE).map(k=>caches.delete(k)))).then(()=>self.clients.claim())));
const put=(req,res)=>{if(res&&(res.ok||res.type==='opaque')){const cp=res.clone();caches.open(CACHE).then(c=>c.put(req,cp))}return res};
const timeout=(p,ms)=>new Promise((ok,no)=>{const t=setTimeout(()=>no(new Error('timeout')),ms);p.then(r=>{clearTimeout(t);ok(r)},e=>{clearTimeout(t);no(e)})});
self.addEventListener('fetch',e=>{
  const r=e.request;if(r.method!=='GET')return;
  const u=new URL(r.url);
  if(u.hostname.endsWith('supabase.co'))return;
  if(u.origin===location.origin){ // app files: fresh copy when signal is OK, saved copy when it isn't
    e.respondWith(timeout(fetch(r,{cache:'no-cache'}),5000).then(res=>put(r,res)).catch(()=>caches.match(r,{ignoreSearch:true}).then(m=>m||caches.match('./index.html'))));return}
  if(/jsdelivr\.net|cdnjs\.cloudflare\.com|fonts\.(googleapis|gstatic)\.com/.test(u.hostname)){ // libraries and fonts: saved copy first
    e.respondWith(caches.match(r).then(m=>m||fetch(r).then(res=>put(r,res))))}
});
