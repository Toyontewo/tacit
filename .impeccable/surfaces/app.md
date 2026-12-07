---
version: 1
slug: "app"
primary_target: "App"
related_targets: []
---

# Tacit app interface

Scope: every app surface (main window with Calls, Call Types, Knowledge, Settings; New Call; Live Transcript; onboarding; overlay pill, advice card, ask box, progress rail, meeting prompt). Mode: Operate. Light and dark follow macOS.

Audience and job: a solo founder or consultant on sales, onboarding, support and partner calls. During a call they glance at the overlay for one line; between calls they read notes, send the follow-up, and set up call types and knowledge.

Constraints: must still feel like a Mac app (native controls, keyboard, menus). Must not read as a SaaS dashboard, must not be loud during calls, must not be too dark to read notes. Overlay stays hidden from screen share.

Memorable moment: the advice card as a cue card, one heavy line you can read mid-sentence.

## Direction contract

THESIS: The one line you need, held where only you can see it. Every surface has one cue line set heavy and large on white card stock; everything else is quiet. Refuses the grey translucent sidebar with one blue accent (stock Mac meeting app) and the grey-card SaaS dashboard.

OWN-WORLD: Studio-dark shell (#0E1016) that stays dark in both modes, around card-stock surfaces on a cool grey ground (#E9ECF2 light, #16191F dark; cards white or #1F232B). Dark values lifted from the first draft (#0A0C11 / #181B23) because the user ruled out "too moody to read" and the dark sidebar has to separate from the ground. Cue lines in SF Pro Rounded heavy; UI text in SF Pro on a strict scale. Tacit blue #1D6CF2 is the marker colour for actions and the key phrase; amber #FFB547 is the single cue light for live and now; red only for errors. Flat fills, soft offset shadows on cards only.

STORY: The user knows where everything is before noticing the style: sidebar, list, detail. Each call opens on its outcome line. During a call they read one line in a glance and go back to talking.

FIRST VIEWPORT: Main window. Left, a 212 pt studio-dark sidebar under the traffic lights: Tacit mark, Calls, Call Types, Knowledge, Settings, New Call button pinned at the bottom. Middle, the call list on the grey ground: name, date, outcome line in rounded; the selected call lifts as a white card. Right, the open call: a cue card holding the outcome line at 28 pt heavy rounded with the key phrase in blue, a meta line (who, type, date, length, cost) under it, then Summary and Transcript, notes, follow-up email, ask box. Overlay: black pill with an amber live light, white cue card with the suggestion at 20 pt heavy rounded, ask box, black progress rail.

FORM: Cue Cards, my top-ranked grounded candidate (IMPECCABLE'S PICK, rank 1 of 7). Seed key 802dd7bf. Raises kept from declined challengers: state restyles in place without moving layout (split-flap); one fixed importance ramp (star atlas); flat colour owns whole shell regions (zoo map); every call row carries the same furniture (character catalog); one family on a strict scale (bitmap specimen). Signature motion: the cue card slides up into place from just below its slot, 220 ms ease-out, crossfade under Reduce Motion.

FINISH: unreviewed and undocumented is unfinished; this build ends with the finish review, the verdict, DESIGN.md, and every shipping raster carrying its provenance
