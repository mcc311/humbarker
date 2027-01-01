import { defineConfig } from "astro/config"

// "preserve" keeps the addresses: privacy.html stays privacy.html, and every language has its own folder
export default defineConfig({ site: "https://humbarker.mcc311.me", build: { format: "preserve" }, compressHTML: true })
