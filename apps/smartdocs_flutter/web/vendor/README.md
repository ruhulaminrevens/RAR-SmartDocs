# Vendored browser libraries

Served from this site so document text never goes to a third-party CDN.
Downloaded from the npm registry; each tarball's sha512 matched the
registry's `integrity` value on 2026-12-20.

| Path | Package | Version | License |
|---|---|---|---|
| pdfjs/ | pdfjs-dist (build/pdf.min.mjs, build/pdf.worker.min.mjs, renamed to .js so every static host serves them as JavaScript); the `legacy/build` variant for wider browser support | 6.5.438 | Apache-2.0 |
| tesseract/*.js | tesseract.js (dist/) | 7.0.0 | Apache-2.0 |
| tesseract/core/ | tesseract.js-core (LSTM builds only) | 7.0.0 | Apache-2.0 |
| tesseract/lang/eng.traineddata.gz | @tesseract.js-data/eng (4.0.0_best_int) | 1.0.0 | Apache-2.0 |
| tesseract/lang/ben.traineddata.gz | @tesseract.js-data/ben (4.0.0_best_int) | 1.0.0 | Apache-2.0 |
