# Pack seed data: sources and licences

Pack manifests are hand-curated. Where a list was adapted from a published
dataset, the source and its licence are recorded here. Only data whose terms
allow redistribution in a paid app is bundled.

## Used

### Shopify Standard Product Taxonomy (MIT)

https://github.com/Shopify/product-taxonomy (`dist/en/categories.txt`,
`attributes.txt`, `attribute_values.txt`, 2026-11 snapshot).

Clothing, Electronics and Tools category trees and these option lists were
adapted (renamed, merged, trimmed) from it: clothing fabrics, patterns,
colors, fits, age/gender groups; electronics connectivity, power source and
operating systems; tools power source.

```
Copyright (c) Shopify

Permission is hereby granted, free of charge, to any person obtaining
a copy of this software and associated documentation files (the
"Software"), to deal in the Software without restriction, including
without limitation the rights to use, copy, modify, merge, publish,
distribute, sublicense, and/or sell copies of the Software, and to
permit persons to whom the Software is furnished to do so, subject to
the following conditions:

The above copyright notice and this permission notice shall be
included in all copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND,
EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF
MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND
NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE
LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION
OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION
WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.
```

### Brand names

Brand, battery platform and size lists are plain factual names compiled by
hand, not copied from a dataset. Names are used only to identify what a
user owns.

## Considered and not bundled

| Source | Why not |
|---|---|
| Google Product Taxonomy | No explicit open licence; Shopify's MIT taxonomy covers it and maps to it |
| Wikidata (CC0) | Usable; not reachable from the build environment yet. Planned for brand lists |
| Open Products Facts | ODbL share-alike on derived databases; thin coverage for these domains |
| GS1 GPC | GS1 terms, not an open licence |
| UNSPSC | Licensed by membership; redistribution restricted |
| Open Icecat | Registered fair-use terms; content owned by brands |
| iFixit device data | CC BY-NC-SA (non-commercial) |
| Scraped phone-spec and fashion datasets (Kaggle, GitHub) | Scraped data, licences unreliable |
| UPC/EAN databases, Amazon PA-API, Best Buy API | Terms forbid bulk redistribution or caching |
