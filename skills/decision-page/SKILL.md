---
name: decision-page
description: Put several pending decisions to the human on one self-contained HTML page of options side by side, each card with a recommendation and a note box, and a Copy answers button, instead of asking one question at a time in chat. Use when three or more decisions are waiting on the human, especially ones easier to judge by seeing the options (designs, layouts, flows, naming, trade-offs). Not for one or two quick questions.
---

Several decisions are waiting on the human. Asking them one at a time in chat is slow, and the human can't compare options they can only read about. Put them all on **one page**: a card per decision, the options side by side, a recommendation on each, a note box, and a **Copy answers** button. The human answers in one pass and pastes the block back.

## When to use a page

Use one when **three or more** decisions are waiting, or when fewer are waiting but the options are easier to judge by looking (two layouts, two flows, two wordings in context).

Don't use one for one or two quick questions. Just ask. A page costs the human a context switch, and that only pays off with volume.

## Before building

1. **Ask at most 2-3 cross-cutting questions in chat first.** Only the ones whose answer changes what the other options are.
2. **Answer factual questions yourself** from the repo, the docs, earlier conversation, closed tickets. Don't make the human decide what they would have to look up. Show anything settled as a decided card or in the "Already decided" strip, citing the source.
3. **Don't invent facts on the cards.** No names, numbers or API details that nobody has chosen. If an option depends on something unsettled, say so on the card.
4. **Check what exists.** If an option is already built (a prototype, a page, a build behind a switch), you will screenshot it. If nothing is built, you will sketch it.

## What goes on the page

- A header: the title, one intro line, and an "Already decided" strip for what is settled.
- **One card per decision**, each with the question in plain words, 2-3 options and a note box.
- **Options show what they are:**
  - Already built: a **real screenshot**, shrunk and embedded as a data URI so the file stays self-contained, with alt text. A screenshot can't misrepresent what was built; a sketch can.
  - Not built yet: an HTML/CSS **sketch** using the template's classes. Sketches show behaviour, not visual design.
  - The intro line says which the reader is looking at.
  - Each option has a one-line trade-off.
- **A recommendation on each card, with its source in a few words** ("from the brief", "from your earlier note", "from both screenshots"). Where the choice is pure taste, or nothing you read supports one, set no recommendation and say so on the card and why. Never invent one: a made-up recommendation looks like advice and steers the answer.
- **Don't invent a built state.** If an option is shown by hand-altering a copy (for example deleting one style rule from a scratch copy to show "without it"), say so on the card.
- **Small second choices** that hang off a card go on a **map card**: a segmented control per row, defaults pre-filled. It is the only place the template has segmented controls.
- **A waiting block** for decisions that can't be answered yet because other work is in progress. It sits apart from the cards, looks different, and is left out of the copied answers.
- Cards already decided are shown read-only and still exported.
- Picks and notes live in `localStorage` under a key named for the page. No database.

## Style: ice and ink

**Start from [`assets/decision-page-template.html`](assets/decision-page-template.html).** Copy it, then fill in `TITLE`, `KEY`, `DECIDED`, `Q`, `MAP` and `WAITING` at the top of its script, and the intro line in the header. **Never restyle it per effort.** One look across every decision page is the point: the human learns where things are.

Keep the page **one self-contained file**: CSS in a `<style>` tag, JS in a `<script>` tag, images as data URIs. No linked stylesheet, script or image files; linked files often fail to load in IDE previews and file viewers. The Google Fonts link is the one external file, and system fonts take over if it fails.

The look, so new sketches stay in it:

- **Colour:** ice background `#dff1f7`, white cards, ink text `#06222e`, muted `#3d5a66`, lines `#b9d9e4`. One accent, hot pink `#ff2e7e`: selected option, Recommended label, primary button, progress bar. Status tags only: green ok, red bad, amber warn, always with a word or symbol too. Dark mode swaps through `light-dark()`.
- **Type:** Space Grotesk 600 for headings and option names, Inter 16px body, monospace for code.
- **Shape:** flat. No shadows or gradients. Cards round 14px, options 12px, mock rows 6px. A selected option has a pink border and pale pink fill.
- **Layout:** sticky bar with count, progress bar, Copy answers and jump chips. Options sit in a grid and stack on narrow screens.
- **Access:** 44px targets, a 3px pink focus outline, real radio inputs, `aria-pressed` on segmented buttons, reduced motion respected.
- **Sketch vocabulary** (template classes): `.ins` heading, `.r` rows, `.tg` tags, `.fb` feedback strip, `.banner`, `.sel`, `.chain`, `.tl` timeline, `.sl` slider, `table.g`, `.bars`, `.ck` checklist, `.dia` diagram. **Screenshots:** `shots(shot(src,caption,alt), ...)` for one or two images in an option.

Don't take a style from a design-system generator for this page.

## Saving and sharing

1. **Save it as a local file** in the project, somewhere the human expects scratch or design material (for example `.scratch/` or `docs/`), and tell them the absolute path. Offer to open it. If a local server is already running for the project, you may serve it there.
2. **Publish only if the human chooses to.** Publishing sends the page's content, screenshots included, to a hosted service, and the human should decide that. Offer it in a line; don't do it by default.
3. **Never republish, or overwrite the file of, a page the human may have open without asking.** A reload can wipe their picks. Edit the source, then ask: "Update now? It reloads the page."

## Checking it before handing over

- The script parses: extract the `<script>` body and run `node --check` on it.
- Open the page at **desktop width and at phone width**. Nothing overflows sideways, the sticky bar holds, options stack.
- **No image is broken**, and every image has alt text.
- Picking an option **moves the counter** ("1 of N answered") and the progress bar.
- Open the card text and check no sketch or sentence claims more than was built.

## Reading the answers

The human pastes the copied block back. It looks like this:

```
<page title>
1. <tag> <question>: B · <option name> (rec)
   note: <the note, if any>
2. <tag> <question>: A · <option name> (decided)
3. <tag> <question>: not answered
4. <map title> (defaults kept): <row> <value>, <row> <value>
```

`(rec)` means the pick is the recommended option; `(decided)` means it was settled before the page. The waiting block does not appear.

- Record each pick where decisions live (the ticket, the plan, the doc).
- Turn notes into the rule or follow-up they ask for: a flag, a rename, a new task.
- **A note can overturn the card.** If a note says the card's premise was a misreading of what the human asked for, the note is the answer. Don't record the pick. Re-open the question as the human framed it.
- If the human defers a card, take the recommendation, say so in the record, and flag it. If there was no recommendation, ask again.
- "not answered" is not a deferral. Ask whether they skipped it or want it deferred.

## Handing the page to a subagent

Building a page is good work to delegate. The brief must give it:

- the **decisions and their options**, as exactly as you have them;
- **what is already decided**, with the sources;
- **where the facts live** (files, docs, prototypes, screenshots) and which options are built and which are not;
- **what it may and may not touch**: normally write only the one page file, change nothing else, publish nothing;
- **where to save** the page, and that it starts from the template and does not restyle it;
- that every recommendation names its source and that "no recommendation" is allowed.

Ask it to report the path and the checks it ran, then check the page yourself before the human sees it.
