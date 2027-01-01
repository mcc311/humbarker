// The privacy policy and the terms are in Chinese and English. Visitors with another language read them in English, and keep their language for the rest of the site.
{
  const root = document.documentElement, codes = ["en", "zh-Hant", "zh-Hans", "ja", "ko", "es", "fr", "de", "it", "pt-BR", "ru"]
  const known = code => codes.includes(code) ? code : undefined, chinese = code => code.startsWith("zh")
  const match = tag => /^zh/i.test(tag) ? /hant|tw|hk|mo/i.test(tag) && !/hans/i.test(tag) ? "zh-Hant" : "zh-Hans" : codes.find(code => code.split("-")[0] === tag.toLowerCase().split("-")[0])
  let chosen
  try { chosen = localStorage.getItem("language") } catch {}
  // The page that sent the visitor here, or else the last choice, or else the browser
  let code = known(location.search.slice(1)) ?? known(chosen) ?? navigator.languages.map(match).find(Boolean) ?? "en"
  const sides = chinese(code) ? [code, "en"] : ["zh-Hant", code]
  const show = () => {
    root.lang = chinese(code) ? "zh-Hant" : "en"
    for (const link of document.querySelectorAll("a.to-home")) link.href = code === "en" ? "./" : code + "/"
    for (const link of document.querySelectorAll('a[href^="privacy.html"], a[href^="terms.html"]')) link.search = code
  }
  show(); addEventListener("DOMContentLoaded", show)
  addEventListener("click", event => {
    if (!event.target.closest(".language")) return
    code = sides[chinese(code) ? 1 : 0]
    try { localStorage.setItem("language", code) } catch {}
    history.replaceState(null, "", "?" + code + location.hash); show()
  })
}
