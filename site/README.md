# HumBarker website

https://humbarker.mcc311.me, made with [Astro](https://astro.build).

```bash
npm install
npx astro dev              # work on it
npx astro build            # make dist/
swift tools/share.swift    # draw the share pictures again, after a build
python3 tools/covers.py    # draw the covers again
```

- `src/text/`: the words of every language
- `src/components/`: one file for every part of the page
- `src/pages/privacy.astro`, `src/pages/terms.astro`: the legal pages
- `src/shared/`: copies of shared parts, not to be changed here

A push to `main` publishes it.
