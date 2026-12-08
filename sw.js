/* Babita Smart Food Cart: safe automatic updates + image cache */
const CACHE_PREFIX = "babita-smart-food-cart-";
const CACHE_NAME = CACHE_PREFIX + "v2";
const APP_SHELL = ["./", "./index.html", "./manifest.json", "./icon.svg"];

self.addEventListener("install", event => {
  event.waitUntil(
    caches.open(CACHE_NAME)
      .then(cache => cache.addAll(APP_SHELL))
      .catch(error => console.warn("App shell cache could not be fully warmed:", error))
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

  // Always check GitHub Pages for the latest page first.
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

  // Cache local and external images, including opaque cross-origin responses.
  if (request.destination === "image") {
    event.respondWith((async () => {
      const cache = await caches.open(CACHE_NAME);
      const cached = await cache.match(request);
      const refresh = fetch(request).then(response => {
        if (response.ok || response.type === "opaque") {
          cache.put(request, response.clone()).catch(() => {});
        }
        return response;
      }).catch(() => cached || Response.error());

      if (cached) {
        event.waitUntil(refresh.then(() => undefined));
        return cached;
      }
      return refresh;
    })());
    return;
  }

  // Network-first for this site's scripts, styles and other same-origin assets.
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
