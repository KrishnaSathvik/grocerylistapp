import { defineConfig } from "vite";
import react from "@vitejs/plugin-react";
import { VitePWA } from "vite-plugin-pwa";

const MARKETING_ROUTES = ["/privacy", "/support"];
const SHARE_ROUTE = /^\/s\/[^/]+\/?$/;

function marketingStaticPages() {
  const rewriteMarketingRoute = (req) => {
    const [pathname, query = ""] = (req.url ?? "").split("?");
    for (const route of MARKETING_ROUTES) {
      if (pathname === route || pathname === `${route}/`) {
        req.url = `${route}/index.html${query ? `?${query}` : ""}`;
        return;
      }
    }

    if (SHARE_ROUTE.test(pathname)) {
      req.url = `/s/index.html${query ? `?${query}` : ""}`;
    }
  };

  // In dev the PWA entry is the source /index.html; in preview (built dist/)
  // finalize-dist.mjs has moved it to /app/index.html.
  const attachMiddleware = (server, { preview = false } = {}) => {
    server.middlewares.use((req, res, next) => {
      const [pathname, query = ""] = (req.url ?? "").split("?");

      if (pathname === "/home" || pathname === "/home/") {
        res.statusCode = 301;
        res.setHeader("Location", `/${query ? `?${query}` : ""}`);
        res.end();
        return;
      }

      if (pathname === "/" || pathname === "") {
        req.url = `/home/index.html${query ? `?${query}` : ""}`;
        next();
        return;
      }

      if (pathname === "/app" || pathname === "/app/") {
        req.url = `${preview ? "/app/index.html" : "/index.html"}${query ? `?${query}` : ""}`;
      }
      rewriteMarketingRoute(req);
      next();
    });
  };

  return {
    name: "marketing-static-pages",
    configureServer: attachMiddleware,
    configurePreviewServer: (server) => attachMiddleware(server, { preview: true }),
  };
}

export default defineConfig({
  plugins: [
    react(),
    marketingStaticPages(),
    VitePWA({
      // The web app lives at /app (canonical URL). The scope must contain
      // start_url, so both are "/app" (which also covers /app/ and /app?…).
      scope: "/app",
      registerType: "autoUpdate",
      includeAssets: [
        "logo.png",
        "favicon.ico",
        "favicon.svg",
        "apple-touch-icon.png",
        "android-chrome-192x192.png",
        "android-chrome-512x512.png",
      ],
      manifest: {
        name: "Groceries — Smart Lists",
        short_name: "Groceries",
        description:
          "Smart grocery lists with natural input, store and category views, sharing, and dark mode.",
        theme_color: "#faf8f4",
        background_color: "#faf8f4",
        display: "standalone",
        orientation: "portrait",
        scope: "/app",
        start_url: "/app",
        categories: ["productivity", "food", "utilities"],
        icons: [
          {
            src: "/android-chrome-192x192.png",
            sizes: "192x192",
            type: "image/png",
          },
          {
            src: "/android-chrome-512x512.png",
            sizes: "512x512",
            type: "image/png",
          },
          {
            src: "/android-chrome-512x512.png",
            sizes: "512x512",
            type: "image/png",
            purpose: "maskable",
          },
        ],
      },
      workbox: {
        // Only the web app shell is precached. Marketing, privacy, support and
        // shared-list (/s/) pages are plain static pages outside the app scope.
        // (index.html is the PWA here; finalize-dist.mjs moves it to app/index.html
        // and rewrites the precache entry accordingly.)
        globPatterns: ["index.html", "registerSW.js", "assets/**/*.{js,css,woff2}"],
        navigateFallback: "app/index.html",
        navigateFallbackDenylist: [
          // "/app" scope is a prefix match, so also exclude look-alike paths.
          /^\/(favicon|icon|apple-touch-icon|android-chrome|og-image)/,
          /^\/$/,
          /^\/privacy(\/|$)/,
          /^\/support(\/|$)/,
          /^\/s(\/|$)/,
          /^\/api\//,
        ],
        runtimeCaching: [
          {
            urlPattern: /^https:\/\/fonts\.googleapis\.com\/.*/i,
            handler: "CacheFirst",
            options: {
              cacheName: "google-fonts-cache",
              expiration: { maxEntries: 10, maxAgeSeconds: 60 * 60 * 24 * 365 },
              cacheableResponse: { statuses: [0, 200] },
            },
          },
          {
            urlPattern: /^https:\/\/fonts\.gstatic\.com\/.*/i,
            handler: "CacheFirst",
            options: {
              cacheName: "gstatic-fonts-cache",
              expiration: { maxEntries: 10, maxAgeSeconds: 60 * 60 * 24 * 365 },
              cacheableResponse: { statuses: [0, 200] },
            },
          },
        ],
      },
    }),
  ],
});
