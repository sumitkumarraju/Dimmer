// Only the static shell is cached on secure origins. No cache for display or input data.
const version="dimmer-14";
self.oninstall=e=>e.waitUntil(caches.open(version).then(c=>c.addAll(["/","/app.js","/style.css","/icon.png","/manifest.webmanifest","/menu.json"])));
self.onactivate=e=>e.waitUntil(caches.keys().then(keys=>Promise.all(keys.filter(k=>k.startsWith("dimmer-")&&k!==version).map(k=>caches.delete(k)))));
self.onfetch=e=>{if(e.request.method==="GET"&&new URL(e.request.url).origin===self.location.origin)e.respondWith(fetch(e.request).catch(()=>caches.match(e.request)))};
