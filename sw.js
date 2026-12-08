const CACHE_PREFIX = "babita-cart-";
const CACHE_NAME = "babita-cart-v2";
const APP_SHELL = ["./", "./index.html", "./manifest.json", "./icon.svg"];

self.addEventListener("install", event => {
  event.waitUntil(
    caches.open(CACHE_NAME)
      .then(cache => cache.addAll(APP_SHELL))
      .catch(error => console.warn("App shell cache skipped:", error))
  );
  self.skipWaiting();
});

self.addEventListener("activate", event => {
  event.waitUntil(
    caches.keys().then(keys =>
      Promise.all(keys
        .filter(key => key.startsWith(CACHE_PREFIX) && key !== CACHE_NAME)
        .map(key => caches.delete(key))
      )
    ).then(() => self.clients.claim())
  );
});

self.addEventListener("fetch", event => {
  const request = event.request;
  if (request.method !== "GET") return;

  const url = new URL(request.url);
  const sameOrigin = url.origin === self.location.origin;

  // Always ask GitHub Pages for the latest document first; use the saved shell offline.
  if (sameOrigin && request.mode === "navigate") {
    event.respondWith(
      fetch(request, { cache: "no-store" }).then(response => {
        if (response.ok) {
          const copy = response.clone();
          caches.open(CACHE_NAME).then(cache => cache.put(request, copy)).catch(() => {});
        }
        return response;
      }).catch(async () => {
        return (await caches.match(request)) ||
          (await caches.match(new URL("./index.html", self.registration.scope).href)) ||
          Response.error();
      })
    );
    return;
  }

  // Keep recipe/profile photos available when the network is slow or temporarily offline.
  // Opaque cross-origin image responses (e.g. Unsplash) are cacheable by the Cache API.
  if (request.destination === "image") {
    event.respondWith((async () => {
      const cache = await caches.open(CACHE_NAME);
      const cached = await cache.match(request);
      const network = fetch(request).then(response => {
        if (response.ok || response.type === "opaque") {
          cache.put(request, response.clone()).catch(() => {});
        }
        return response;
      }).catch(() => cached || Response.error());

      if (cached) {
        event.waitUntil(network.then(() => undefined));
        return cached;
      }
      return network;
    })());
    return;
  }

  // Network-first for this app's own shell files, with a cache fallback.
  if (sameOrigin) {
    event.respondWith(
      fetch(request).then(response => {
        if (response.ok) {
          const copy = response.clone();
          caches.open(CACHE_NAME).then(cache => cache.put(request, copy)).catch(() => {});
        }
        return response;
      }).catch(async () => (await caches.match(request)) || Response.error())
    );
  }
});
