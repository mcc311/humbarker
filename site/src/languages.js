// The languages of the site, and what each of them says
const files = import.meta.glob("./text/*.json", { eager: true, import: "default" })
export const names = {"en": "English", "zh-Hant": "繁體中文", "zh-Hans": "简体中文", "ja": "日本語", "ko": "한국어", "es": "Español", "fr": "Français", "de": "Deutsch", "it": "Italiano", "pt-BR": "Português (Brasil)", "ru": "Русский"}
export const site = "https://humbarker.mcc311.me/"
// English lives at the top, every other language in a folder of its own
export const path = lang => lang === "en" ? "" : lang + "/"

const bark = {"en": "Woof!", "zh-Hant": "汪！", "ja": "ワン！", "ko": "멍멍!", "es": "¡Guau!", "fr": "Ouaf\u202f!", "de": "Wuff!", "it": "Bau!", "pt-BR": "Au au!", "ru": "Гав!"}
// The bark of every language, this one first
export const barks = lang => { const own = lang.startsWith("zh") ? "zh-Hant" : lang; return Object.entries(bark).sort(([a], [b]) => (b === own) - (a === own)) }

// The songs: Chinese puns for Chinese, English ones for everybody else
export const covers = ["crossing", "prism", "pool", "helmet", "bolt", "ridge"]
const songs = {
  "zh-Hant": ["汪比路/披頭汪", "月之汪面/汪克佛洛伊德", "從不在汪/涅汪", "超時空汪憶體/傻瓜汪克", "閃電汪/大衛汪伊", "未知的汪愉/歡樂汪隊"],
  "zh-Hans": ["汪比路/披头汪", "月之汪面/汪克弗洛伊德", "从不在汪/涅汪", "超时空汪忆体/傻瓜汪克", "闪电汪/大卫汪伊", "未知的汪愉/欢乐汪队"],
  "en": ["Abbey Bark/The Beagles", "The Bark Side/Pink Fluff", "Neverbark/Nirvarf", "Random Access Barks/Daft Pup", "Barkin’ Sane/David Bowwow", "Unknown Barks/Joy Pawvision"],
}

export function texts(lang) {
  const text = files[`./text/${lang}.json`], english = files["./text/en.json"], chinese = lang.startsWith("zh")
  const missing = Object.keys(english).filter(key => !(key in text)); if (missing.length) throw Error(`${lang}: no ${missing}`)
  const named = ["en", "zh-Hant", "zh-Hans", "ja", "ko"].includes(lang)   // European keyboards have only the arrow on this key
  return {
    ...text, ...Object.fromEntries((songs[lang] ?? songs.en).flatMap((song, i) => { const [title, artist] = song.split("/"); return [[covers[i], title], [covers[i] + "By", artist]] })),
    code: lang, legal: chinese ? "zh-Hant" : "en", typed: chinese ? "汪" : "bark", return: named ? "return" : "↩", returnKey: named ? "return ↩" : "↩",
  }
}
