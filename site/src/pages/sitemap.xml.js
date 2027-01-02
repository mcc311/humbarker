import { names, path, site } from "../languages.js"

// Every page; the home page with its other languages
const codes = Object.keys(names)
const others = [...codes, "x-default"].map(code => `<xhtml:link rel="alternate" hreflang="${code}" href="${site}${path(code === "x-default" ? "en" : code)}"/>`).join("")
const urls = [...codes.map(code => `<url><loc>${site}${path(code)}</loc>${others}</url>`), ...["privacy.html", "terms.html"].map(page => `<url><loc>${site}${page}</loc></url>`)]
export const GET = () => new Response(`<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9" xmlns:xhtml="http://www.w3.org/1999/xhtml">\n${urls.join("\n")}\n</urlset>\n`)
