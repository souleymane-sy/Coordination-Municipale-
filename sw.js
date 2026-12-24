/* COORDINATION & GESTION MUNICIPALE : service worker.
   Conçue et créée par Souleymane SY, Consultant spécialiste en gestion de projets (F’ASTACO Consulting). © 2026 Souleymane SY. Tous droits réservés.
   L'application s'ouvre même avec une connexion faible ; les données viennent toujours du serveur.
   Changer VERSION à chaque mise à jour pour que les appareils prennent la nouvelle version. */
const VERSION = 'cm-2026-12-24-140';
const FICHIERS = ['./', 'index.html', 'js/supabase.js', 'js/purify.min.js', 'js/qrcode.js', 'js/cm-db.js', 'manifest.webmanifest', 'icons/icon-192.png', 'icons/icon-512.png', 'icons/logo.png', 'icons/realisations.jpg'];
self.addEventListener('install', e => { e.waitUntil(caches.open(VERSION).then(c => c.addAll(FICHIERS)).then(() => self.skipWaiting())) });
self.addEventListener('activate', e => { e.waitUntil(caches.keys().then(k => Promise.all(k.filter(x => x !== VERSION).map(x => caches.delete(x)))).then(() => self.clients.claim())) });
self.addEventListener('fetch', e => {
  const u = new URL(e.request.url);
  if (e.request.method !== 'GET' || u.origin !== location.origin) return;  // Supabase : jamais en cache
  // Réseau d'abord, copie locale si le réseau ne répond pas.
  e.respondWith(fetch(e.request).then(r => { if (r.ok) { const c = r.clone(); caches.open(VERSION).then(x => x.put(e.request, c)) } return r }).catch(() => caches.match(e.request).then(r => r || caches.match('index.html'))));
});
