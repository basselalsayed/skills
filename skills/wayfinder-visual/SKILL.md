---
name: wayfinder-visual
description: Wayfinder with a visual decision page. Plan a huge chunk of work — more than one agent session can hold — as a shared map of decision tickets on your issue tracker, and resolve them one at a time until the way to the destination is clear. Every back-and-forth with the human goes on one published page of mocked-up options instead of serial chat questions.
disable-model-invocation: true
---

A loose idea has arrived — too big for one agent session, and wrapped in fog: the way from here to the **destination** isn't visible yet. Wayfinding is about finding that way, not charging at the destination. This skill charts the way as a **shared map** on the repo's issue tracker, then works its **decision tickets** — questions whose resolution is a decision, not slices of a build to execute — one at a time until the route is clear.

The destination varies per effort, and naming it is the first act of charting — it shapes every ticket. It might be a spec to hand off and iterate on, a decision to lock before planning starts, or a change made in place like a data-structure migration. The map is domain-agnostic — engineering work, course content, whatever fits the shape.

This is a fork of Matt Pocock's `wayfinder` skill ([mattpocock/skills](https://github.com/mattpocock/skills), MIT; notice in [LICENSE-UPSTREAM](LICENSE-UPSTREAM)). One change: the human answers decisions on a **[decision page](#decision-pages)**, not one question at a time in chat.

## Skills this one leans on

This file calls on `/grilling`, `/domain-modeling`, `/research` and `/prototype`. Copies come bundled in `references/`, so the skill works on its own. If the skill is installed, use it; otherwise follow the bundled copy:

| Called as | Bundled copy |
| --- | --- |
| `/grilling` | [references/grilling.md](references/grilling.md) |
| `/domain-modeling` | [references/domain-modeling.md](references/domain-modeling.md) |
| `/research` | [references/research.md](references/research.md) |
| `/prototype` | [references/prototype.md](references/prototype.md) |

Whichever you use, each grilling round goes on a [decision page](#decision-pages), not in chat.

## Plan, don't do

Wayfinder is **planning** by default: each ticket resolves a decision, and the map is done when the way is clear — nothing left to decide before someone goes and does the thing. The pull to just do the work is usually the signal you've reached the edge of the map and it's time to hand off. An effort can override this in its **Notes** — carrying execution into the map itself — but absent that, produce decisions, not deliverables.

## Refer by name

Every map and ticket is an issue, so it has a **name** — its title. In everything the human reads — narration, the map's Decisions-so-far — refer to it by that name, never by a bare id, number, or slug. A wall of `#42, #43, #44` is illegible; names read at a glance. The id and URL don't vanish — a name wraps its link — but they ride _inside_ the name, never stand in for it.

## The Map

The map is a single issue on this repo's issue tracker, labelled `wayfinder:map` — the canonical artifact. Its tickets are child issues of the map.

The map is an **index**, not a store. It lists the decisions made and points at the tickets that hold their detail; a decision lives in exactly one place — its ticket — so the map never restates it, only gists it and links.

**Where the map, its child tickets, blocking, and frontier queries physically live is tracker-specific.** Use the repo's own tracker doc if it has one (often `docs/agents/issue-tracker.md`), and follow its "Wayfinding operations" section. If it has none, use a bundled one: [references/tracker-github.md](references/tracker-github.md) when the repo is on GitHub and the user wants issues, otherwise [references/tracker-local.md](references/tracker-local.md) (markdown files in the repo). Ask once if you can't tell which.

### The map body

The whole map at low resolution, loaded once per session. Open tickets are **not** listed — they are open child issues, found by query.

```markdown
## Destination

<what reaching the end of this map looks like — the spec, decision, or change this effort is finding its way to. One or two lines; every session orients to it before choosing a ticket.>

## Notes

<domain; skills every session should consult; standing preferences for this effort>

## Decisions so far

<!-- the index — one line per closed ticket: enough to judge relevance, then zoom the link for the detail the ticket holds -->

- [<closed ticket title>](link) — <one-line gist of the answer>

## Not yet specified

<!-- see "Fog of war": in-scope fog you can't ticket yet; graduates as the frontier advances -->

## Out of scope

<!-- see "Out of scope": work ruled beyond the destination; closed, never graduates -->
```

### Tickets

Each ticket is a **child issue** of the map; the tracker's issue id is its identity. Its body is the question, sized to one 100K token agent session:

```markdown
## Question

<the decision or investigation this ticket resolves>
```

Each ticket carries a `wayfinder:<type>` label — one of `research`, `prototype`, `grilling`, `task` (see [Ticket Types](#ticket-types)).

A session **claims** a ticket by assigning it to the dev driving the map, **first**, before any work, so concurrent sessions skip it. That assignee _is_ the claim: an open, unassigned ticket is unclaimed.

Blocking uses the tracker's **native** dependency relationship — essential because it renders the frontier _visually_ in the tracker's own UI, so the human sees what's takeable without opening the map. Only a tracker that lacks native blocking falls back to a body convention. A ticket is **unblocked** when every ticket blocking it is closed; the **frontier** is the open, unblocked, unclaimed children — the edge of the known.

The answer isn't part of the body — it's recorded on resolution (see [Work through the map](#work-through-the-map)). Assets created while resolving a ticket are linked from the issue, not pasted in.

## Ticket Types

Every ticket is either **HITL** — human in the loop, worked _with_ a human who speaks for themselves — or **AFK**, driven by the agent alone. A HITL ticket only resolves through that live exchange; the agent never stands in for the human's side of it (a grilling agent that answers its own questions has broken this).

- **Research** (AFK): Reading documentation, third-party APIs, or local resources like knowledge bases to surface a fact a decision waits on. Resolved by a `/research` **subagent**. Use when knowledge outside the current working directory is required.
- **Prototype** (HITL): Raise the fidelity of the discussion by making a cheap, rough, concrete artifact to react to — an outline, a rough take, a stub, or UI/logic code via the /prototype skill. Links the prototype as an asset. Use when "how should it look" or "how should it behave" is the key question.
- **Grilling** (HITL): Conversation. The default case. Always invoke the /grilling and /domain-modeling skills. Use them to find the questions; put the questions to the human on a [decision page](#decision-pages).
- **Task** (HITL or AFK): Manual work that must happen before a _decision_ can be made — nothing to decide, prototype, or research, but the discussion is blocked until it's done. Signing up for a service so its API can be judged, provisioning access, moving data so its shape can be seen. This is the one type that _does_ rather than decides — and it earns its place by unblocking a decision, not by delivering the destination. The agent drives it alone where it can (AFK); otherwise it hands the human a precise checklist (HITL). Resolved when the work is done; the answer records what was done and any resulting facts (credentials location, new URLs, row counts) later tickets depend on.

## Decision pages

Every HITL exchange in this skill — naming the destination, mapping the frontier, grilling or prototype tickets — puts its decisions to the human on **one published page**. Don't ask them one by one in chat. Seeing options side by side, as mock-ups, lets the human answer ten decisions in one pass.

### Before building the page

1. **Ask at most 2–3 cross-cutting questions in chat first.** Only ask the ones whose answer changes what the other options are (e.g. "is open input free text or a pick list?").
2. **Answer factual questions yourself.** Use the sources: the repo, the docs, a related codebase, closed tickets. Don't make the human decide things they'd have to look up. If they say they don't know the material, look it up and mark that card decided, citing the source.
3. **Don't invent facts on the cards.** No lesson numbers before there's a lesson plan, no API names before they're chosen, no figures you made up. If an option depends on something unsettled, say so on the card.

### What goes on the page

- A header: the ticket name, one line on what's being decided, and a "decided so far" strip.
- **One card per decision.** Each card has:
  - the question in plain words;
  - 2–3 options, each a **small mock-up** of what the end user would see or what the artefact would look like (HTML/CSS, not prose), with a one-line trade-off;
  - the recommended option marked, with one line on why;
  - a note box.
- Cards already decided (by the sources or by chat) are shown as decided, not asked again.
- Many small parallel choices (e.g. one per section) go on one **map card** with a segmented control per row, defaults pre-filled.
- A **Copy answers** button that writes a compact block (`1 B — note`, one line per card). Keep a fallback textarea in case the clipboard is blocked.
- Keep picks in `localStorage`, under a key named after the ticket. A database isn't needed.

### Style: ice and ink

**Start every page from [`assets/decision-page-template.html`](assets/decision-page-template.html).** Copy it, then fill in `TITLE`, `KEY`, `DECIDED`, `Q` and `MAP` at the top of its script. The template already holds the layout, the copy logic and the mock-up vocabulary. Don't restyle it per effort; one look across all decision pages is the point.

**Keep the page one self-contained file.** All CSS goes in a `<style>` tag and all JS in a `<script>` tag inside the HTML. Never link a stylesheet or script file (`<link rel="stylesheet" href="…css">`, `<script src>`). Linked files often fail to load in IDE previews and file viewers, and the page then shows up unstyled. The one external link allowed is the Google Fonts stylesheet: if it fails, the page falls back to system fonts and still works.

The look, so you can keep new mock-ups in it:

- **Colour:** ice background `#dff1f7`, white cards, ink text `#06222e`, muted text `#3d5a66`, lines `#b9d9e4`. One accent, hot pink `#ff2e7e`: the selected option, the Recommended label, the primary button, the progress bar. Status tags only: green ok, red bad, amber warn, always with a word or symbol too. Dark mode swaps through `light-dark()`.
- **Type:** Space Grotesk 600 for headings and option names, Inter for body at 16px, monospace for code.
- **Shape:** flat. No shadows, no gradients. Cards round 14px, options 12px, mock rows 6px. A selected option gets a pink border and a pale pink fill.
- **Layout:** sticky bar with count, progress bar, Copy answers and jump chips. Options sit side by side in a grid and stack on narrow screens.
- **Access:** 44px targets, a 3px pink focus outline, real radio inputs and `aria-pressed` on segmented buttons, reduced motion respected.
- **Mock-ups:** draw them with the template's classes (rows, tags, feedback strips, timelines, sliders, bars, checklists). Mock-ups are rough sketches of behaviour, not the product's visual design.

Don't take a style from a design-system generator for this page. They suggest children's or "clay" styles for anything course-shaped.

### Publishing

1. Copy the template into the effort's assets folder, next to the map (`<effort>/assets/<ticket-slug>-decisions.html`; with the local tracker, `.scratch/<effort>/assets/`), and fill it in. **While charting, the map doesn't exist yet:** pick the effort slug first, save the pages as `<effort>/assets/charting-<n>-decisions.html`, and link them from the map's Notes once you create it. Check the script parses (`node --check` on the extracted `<script>`).
2. Publish it as an artifact (claude.ai artifacts server: call `guide` first). Without an artifact server, send the HTML file to the human to open.
3. Link the page from the ticket as an asset (from the map's Notes, while charting) and give the human the URL.
4. **Never republish a page the human may have open without asking first.** A republish reloads the page and can wipe their picks. Edit the local source, then ask: "Republish now? It reloads the page."

### Reading the answers

The human pastes the copied block back into chat. Record each pick in the ticket's resolution. Turn notes into the rule or follow-up they ask for: a flag, a rename, a new ticket. If the human defers a card, take the recommendation, say so in the resolution, and note that they'll flag it when the first draft lands.

## Fog of war

The map is _deliberately_ incomplete: don't chart what you can't yet see. Beyond the live tickets lies the **fog of war** — the dim view of decisions and investigations you can tell are coming but can't yet pin down, because they hang on questions still open. Resolving a ticket clears the fog ahead of it, graduating whatever's now specifiable into fresh tickets — one at a time, until the way to the destination is clear and no tickets remain.

The map's **Not yet specified** section is where that dim view is written down: the suspected question, the area to revisit later. It's the undiscovered frontier _toward_ the destination — everything here is in scope, just not sharp enough to ticket. Write as loosely or as fully as the view allows; it doubles as a signpost for collaborators reading where the effort is headed.

**Fog or ticket?** The test is whether you can state the question precisely now — _not_ whether you can answer it now.

- **Ticket when** the question is already sharp — even if it's blocked and you can't act on it yet.
- **Not yet specified when** you can't yet phrase it that sharply. Don't pre-slice the fog into ticket-sized pieces: it's coarser than a ticket, and one patch may graduate into several tickets, or none, once the frontier reaches it.

**Not yet specified** excludes what's already decided (Decisions so far), what's already a live ticket, and what's out of scope (the next section).

## Out of scope

Fog only ever gathers _toward_ the destination. The destination fixes the scope, so work beyond it is **out of scope** — it isn't fog, and it doesn't belong in **Not yet specified**. It gets its own **Out of scope** section on the map: work you've consciously ruled out of _this_ effort. Scope, not sharpness, lands it here.

Out-of-scope work never graduates — the frontier stops at the destination — so it returns only if the destination is redrawn, and then as a fresh effort, not a resumption.

Ruling something out of scope is a scoping act, not a step on the route. When a ticket that already exists turns out to sit past the destination — mis-scoped in while charting, or exposed by a resolution — **close it** (a closed ticket is unambiguously off the frontier) and leave one line in the **Out of scope** section: the gist plus why it's out of scope, linking the closed ticket. It stays out of **Decisions so far**, which records the route actually walked — a scope boundary isn't a step on it.

## Invocation

Two modes. Either way, **never resolve more than one ticket per session** — with the exception of research tickets.

### Chart the map

User invokes with a loose idea.

1. **Name the destination.** Run a `/grilling` and `/domain-modeling` session to pin down what this map is finding its way to — the spec, decision, or change. The destination fixes the scope, so it's settled first. If there's more than one way to read the idea, show the candidate destinations on a [decision page](#decision-pages).
2. **Map the frontier.** Grill again, **breadth-first** this time: fan out across the whole space rather than deep on any one thread, surfacing the open decisions and the first steps takeable now. Put the scoping choices (in, out, or fog) on a [decision page](#decision-pages). **If this surfaces no fog** — the way to the destination is already clear, the whole journey small enough for one session — you don't need a map. Stop and ask the user how they'd like to proceed.
3. **Create the map** (label `wayfinder:map`): Destination and Notes filled in, Decisions-so-far empty, the fog sketched into **Not yet specified**.
4. **Create the tickets you can specify now** as child issues of the map — then wire blocking edges in a **second pass** (issues need ids before they can reference each other). Wiring sorts them into the frontier and the blocked; everything you can't yet specify stays in the fog — the **Not yet specified** section.
5. **Fire the research subagents.** For each `research` ticket you just created, spin up a `/research` subagent to resolve it in parallel, capturing its findings on a throwaway `research/<name>` branch with a context pointer from the ticket.
6. Stop — charting is one session's work; it hand-resolves nothing.

### Work through the map

User invokes with a map (URL or number). A ticket is **optional** — without one, you pick the next decision, not the user.

1. Load the **map** — the low-res view, not every ticket body.
2. Choose the ticket. If the user named one, use it. Otherwise take the first frontier ticket in order. **Claim it**: assign it to yourself before any work.
3. Resolve it — **zoom as needed**: fetch the full body of any related or closed ticket on demand; invoke the skills the `## Notes` block names. If in doubt, use `/grilling` and `/domain-modeling`. For a HITL ticket, build its [decision page](#decision-pages) and wait for the human's pasted answers.
4. Record the resolution: post the answer as a **resolution comment** (linking the decision page), **close** the issue, and **append a context pointer** to the map's Decisions-so-far.
5. Add newly-surfaced tickets (create-then-wire); graduate any fog the answer has made specifiable, clearing each graduated patch from **Not yet specified** so it lives only as its new ticket. If the answer reveals a ticket — this one or another — sits beyond the destination, **rule it out of scope** rather than resolving it on the route. If the decision invalidates other parts of the map, update or delete those tickets.

The user may run unblocked tickets in parallel, so expect other sessions to be editing the tracker concurrently.
