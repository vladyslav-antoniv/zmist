# Visual pages: shapes instead of a share of dark pixels

1.0 spec §3.4 «Visual pages» said: mask the text, and if more than ~3 % of
the page is dark, the page is visual. That misses thin line drawings — the
usual diagrams in course notes. A page image costs ~1,500 tokens on a
detailed answer, so a false "visual" costs money and a missed one hides a
diagram.

## What was measured

Generated A4 pages (`Tests/Fixtures/FixtureFactory.swift`), lines 0.75 pt,
text masked by PDFKit's selection lines. Numbers from a measurement test run
on 2026-12-01 (not kept in the suite).

| Page | Dark share, 400 px | Box around all shapes | Shapes |
|------|-------------------:|----------------------:|-------:|
| Three outlined boxes with arrows | 0.65 % | 5.9 % | 3 |
| Ruled table with text in cells | 3.2 % | 32 % | 1 |
| Line chart, thin axes | 0.78 % | 28 % | 2 |
| Plain text | 0 % | 0 % | 0 |
| Text + one horizontal rule | 0.42 % | 0.4 % | 1 |
| Text inside a page border | 1.5 % | 90 % | 1 |
| Text + header and footer lines | 0.42 % | 74 % | 2 |
| Text + small corner logo (before the badge was added to the fixture) | 0.12 % | 0.2 % | 1 |

- **Dark share > 3 %** (the old rule) misses the boxes and the chart, and the
  table passes by 0.2 %.
- **Box around all shapes > 3 %** catches every drawing but also the page
  border and the header/footer lines.
- **Count of shapes** cannot work alone: a table, a page border and a single
  rule are each one shape.
- Masking text glyph by glyph (`PDFPage.characterBounds`) instead of by
  selection line left hundreds of letter specks; selection lines left none
  and did not cut the table's grid.

## Options

| Option | For | Against |
|--------|-----|---------|
| Box of the ink outside text, as a share of the page | One number | Page borders and header/footer lines make the box the whole page |
| Count of separate non-text shapes | Ignores how big the ink is | A table and a border are both one shape; a few specks look like a diagram |
| **Both (chosen):** split ink into shapes, drop decoration, then the box of what is left > 3 % | Correct on all 8 pages above | Five numbers to tune instead of one; a render twice as large |

## The rule (`FileIngestion/VisualPageDetector.swift`)

1. Under 200 characters of text → visual (unchanged).
2. Render at 800 px on the long side; mask text lines; find connected dark
   shapes (8 neighbors); drop specks under 6 pixels.
3. Drop decoration: a shape no thicker than 3 pt (a rule); an empty frame
   covering ≥ 85 % of the page both ways (a page border); a shape under 1 %
   of the page lying inside the outer 10 % band (a logo, a page-number badge).
4. Visual when the box around the remaining shapes covers > 3 % of the page.

All its numbers are in `Budgets.swift`. Each decoration check has a test
that goes red when the check is removed (seen on 2026-12-01).

Why 800 px and not 400: at 400 px a 0.75 pt line is a third of a pixel, so a
thinner or diagonal line can turn too light to count, and a rule comes out
2 px thick, so "thin" stops working. The cost: the eight upload scenarios
(the 1,200-page textbook included) take 3.0 s in a Release build; the same
scenario tests in Debug went from 4 s to 19 s.

## Known misses

- A box drawn around a paragraph (a callout) makes the page visual.
- A diagram made only of very short marks in the margin is dropped.
- A diagonal line alone across a page makes it visual.

**To check on real files:** add a real course PDF with diagrams and look at
screen 21 «File — pages» (handback, «Verify yourself»).
