// Ana Cakes: service worker sencillo.
// La página siempre se pide primero a internet (así cada cambio llega enseguida);
// las fotos y archivos se guardan para que abra rápido. Supabase nunca se guarda.
const CACHE = 'anacakes-v16';
const BASE = ['./', 'index.html', 'supabase.min.js', 'hero.jpg', 'muffin.jpg',
  'queque-pequeno.jpg', 'queque-mediano.jpg', 'queque-grande.jpg', 'queque-grande-hd.jpg', 'queque-pequeno-hd.jpg', 'muffin-hd.jpg', 'icons/icon-192.png'];
self.addEventListener('install', e => {
  e.waitUntil(caches.open(CACHE).then(c => c.addAll(BASE)).then(() => self.skipWaiting()));
});
self.addEventListener('activate', e => {
  e.waitUntil(caches.keys().then(ks => Promise.all(ks.filter(k => k !== CACHE).map(k => caches.delete(k))))
    .then(() => self.clients.claim()));
});
self.addEventListener('fetch', e => {
  const req = e.request, url = new URL(req.url);
  if (req.method !== 'GET' || url.origin !== location.origin) return;
  if (req.mode === 'navigate' || url.pathname.endsWith('.html') || url.pathname.endsWith('/')) {
    e.respondWith(fetch(req).then(r => { const c = r.clone(); caches.open(CACHE).then(x => x.put(req, c)); return r; })
      .catch(() => caches.match(req).then(r => r || caches.match('index.html'))));
    return;
  }
  e.respondWith(caches.match(req).then(hit => hit || fetch(req).then(r => {
    if (r.ok) { const c = r.clone(); caches.open(CACHE).then(x => x.put(req, c)); }
    return r;
  })));
});
