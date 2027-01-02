import { defineConfig } from "astro/config"

// "preserve" keeps the addresses: privacy.html stays privacy.html, and every language has its own folder
// The styles are in the page itself: Safari does not wait for a separate file before the scripts run, and they measure the page
export default defineConfig({ site: "https://humbarker.mcc311.me", build: { format: "preserve", inlineStylesheets: "always" }, compressHTML: true })
