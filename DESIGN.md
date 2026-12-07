---
name: Tacit
description: Real-time call copilot for macOS. One cue line you can read mid-sentence.
colors:
  studio: "#0E1016"
  studio-raised: "#1F2330"
  ground-light: "#E9ECF2"
  ground-dark: "#16191F"
  card-light: "#FFFFFF"
  card-dark: "#1F232B"
  field-light: "#F3F5F9"
  field-dark: "#181B21"
  ink-light: "#0E1016"
  ink-dark: "#F2F4F8"
  ink-secondary-light: "#4A5163"
  ink-secondary-dark: "#A7AEBE"
  ink-tertiary-light: "#626979"
  ink-tertiary-dark: "#8A91A3"
  marker-blue: "#1D6CF2"
  marker-blue-dark: "#5B9BFF"
  cue-amber: "#FFB547"
  amber-ink-light: "#9A5B00"
  amber-ink-dark: "#FFC56E"
  danger-light: "#D93A3F"
  danger-dark: "#FF6B6E"
  danger-fill: "#E5484D"
  done-light: "#1E8E50"
  done-dark: "#4CC97F"
typography:
  cue:
    fontFamily: "SF Pro Rounded, system-ui"
    fontSize: "26px"
    fontWeight: 800
    lineHeight: 1.16
  cue-overlay:
    fontFamily: "SF Pro Rounded, system-ui"
    fontSize: "20px"
    fontWeight: 800
    lineHeight: 1.16
  page-title:
    fontFamily: "SF Pro Rounded, system-ui"
    fontSize: "22px"
    fontWeight: 700
  row-title:
    fontFamily: "SF Pro Rounded, system-ui"
    fontSize: "13.5px"
    fontWeight: 600
  section-title:
    fontFamily: "SF Pro, system-ui"
    fontSize: "13px"
    fontWeight: 600
  reading:
    fontFamily: "SF Pro, system-ui"
    fontSize: "14px"
    fontWeight: 400
  body:
    fontFamily: "SF Pro, system-ui"
    fontSize: "13px"
    fontWeight: 400
  meta:
    fontFamily: "SF Pro, system-ui"
    fontSize: "11.5px"
    fontWeight: 400
  label:
    fontFamily: "SF Pro, system-ui"
    fontSize: "11px"
    fontWeight: 600
rounded:
  control: "8px"
  button: "9px"
  row: "11px"
  group: "12px"
  card: "14px"
spacing:
  row-x: "12px"
  row-y: "10px"
  card-row-x: "16px"
  card-row-y: "11px"
  card: "20px"
  page-x: "24px"
  sidebar: "212px"
components:
  button-primary:
    backgroundColor: "{colors.marker-blue}"
    textColor: "#FFFFFF"
    rounded: "{rounded.button}"
    padding: "0 16px"
    height: "32px"
  button-primary-compact:
    backgroundColor: "{colors.marker-blue}"
    textColor: "#FFFFFF"
    rounded: "{rounded.button}"
    padding: "0 12px"
    height: "28px"
  button-secondary:
    backgroundColor: "rgba(14,16,22,0.05)"
    textColor: "{colors.ink-light}"
    rounded: "{rounded.control}"
    padding: "0 12px"
    height: "28px"
  cue-card:
    backgroundColor: "{colors.card-light}"
    rounded: "{rounded.card}"
    padding: "20px"
  grouped-card:
    backgroundColor: "{colors.card-light}"
    rounded: "{rounded.group}"
    padding: "14px 16px"
  text-field:
    backgroundColor: "{colors.field-light}"
    textColor: "{colors.ink-light}"
    rounded: "{rounded.control}"
    padding: "0 10px"
    height: "30px"
  tag-chip:
    backgroundColor: "rgba(74,81,99,0.12)"
    textColor: "{colors.ink-secondary-light}"
    rounded: "999px"
    padding: "2px 7px"
  sidebar-row-selected:
    backgroundColor: "{colors.studio-raised}"
    textColor: "#FFFFFFEB"
    rounded: "{rounded.control}"
    padding: "0 10px"
    height: "32px"
---

# Design System: Tacit

## Overview

**Creative North Star: "Cue Cards"**

Tacit holds the one line you need where only you can see it. Every screen has a single cue line set heavy and large in SF Pro Rounded on white card stock. Everything around it is quiet: hairlines, small grey meta, native controls. The overlay works the same way during a call: a black pill, a white card, one heavy sentence you can read in a glance before you go back to talking.

The shell is studio-dark (sidebar, pill, progress rail) and stays dark in both appearances. Content sits on card stock over a cool grey ground that follows the macOS light or dark setting. Density is a Mac utility's, not a dashboard's. Lists are rows, not tiles; settings are grouped cards of hairline-separated rows. It refuses two looks by name: the grey translucent sidebar with one blue accent (the stock Mac meeting app) and the grey-card SaaS dashboard. It also refuses "too moody to read". Dark mode is lifted enough that cards separate from the ground and the ground separates from the shell.

It is still a Mac app. Native segmented pickers, switches, menus, keyboard shortcuts (⌘1 to ⌘4, ⌘N, ⌘S, arrow keys in lists) and window chrome stay. The identity lives in type, palette, density and the cue line.

**Key Characteristics:**
- One heavy rounded cue line per screen; the rest stays small and calm.
- A studio-dark shell around card stock on a cool grey ground.
- Marker blue for actions and the key phrase; amber only for live and now.
- Rows and grouped cards; never a stack of floating tiles.
- Native Mac controls and keyboard behaviour kept intact.

## Colors

Near-black studio and cool greys carry the structure. Two signals do all the talking: marker blue and one amber light.

### Primary
- **Marker Blue** (`marker-blue`, lifted to `marker-blue-dark` for text in dark mode): primary buttons, the selected tint for native controls, the key phrase inside a cue line, the user's chat bubbles, the text-field focus ring. Fills always use the unlifted value so white labels keep contrast.

### Secondary
- **Cue Amber** (`cue-amber`): the cue light. It marks a live call (pulsing dot in the pill, sidebar and meeting prompt), the current stage on the progress rail, the "Next call" call type, the selected sidebar icon and the "Next" row on a call. Use `amber-ink-*` when amber has to be text on a card.

### Neutral
- **Studio** (`studio`) and **Studio Raised** (`studio-raised`): the shell. Sidebar, pill and rail backgrounds, and the selected sidebar row.
- **Cool Ground** (`ground-light` / `ground-dark`): the window behind cards and list columns.
- **Card Stock** (`card-light` / `card-dark`): every card, the selected list row, overlay cards.
- **Sunken Field** (`field-light` / `field-dark`): text fields, the email body, answer bubbles.
- **Ink ramp** (`ink-*`, `ink-secondary-*`, `ink-tertiary-*`): titles, body, meta. Tertiary is the lightest text allowed and holds 4.5:1 on card and ground.
- **Rule**: ink at 9% (light) or white at 8% (dark), drawn at 0.5pt for hairlines and card borders.
- **Status**: `danger-*` for errors and destructive buttons only; `done-*` for saved and connected.

### Named Rules
**The One Light Rule.** Amber means live, now, or next. Nothing else is amber, and a screen never shows two amber elements competing side by side.

**The Blue Marks Rule.** Blue is for what you can act on and the one phrase that matters. It is never a decorative background.

**The Shell Stays Dark Rule.** Sidebar, pill and rail are studio-dark in both appearances. The ground and cards follow the system setting.

## Typography

**Display Font:** SF Pro Rounded (system)
**Body Font:** SF Pro (system)

**Character:** One family on a strict scale. The rounded cut at heavy weight gives the cue line a voice. Plain SF Pro does every other job without competing.

### Hierarchy
- **Cue** (heavy 800, 26px main window, 20px overlay, 22px editor, 32px onboarding, line spacing 8% of size): the one line on the screen. Call outcome, advice suggestion, call-type name, page hero.
- **Page Title** (bold 700, 22px rounded): list-column headers (Calls, Call Types, Knowledge, Settings).
- **Row Title** (semibold 600, 13.5px rounded, up to 2 lines): list rows.
- **Section Title** (semibold 600, 13px): headings inside or above cards. Sentence case, no label above it.
- **Reading** (regular 14px; 15px for the summary overview): notes and transcript.
- **Body** (regular 13px): controls, settings rows, chat.
- **Meta** (regular 11.5px, tertiary ink): dates, counts, footers, detail lines.
- **Label** (semibold 11px): small badges. Chips use 10.5px semibold.

### Named Rules
**The One Cue Rule.** Each screen gets exactly one cue line. If two things want to be heavy and large, one of them is wrong.

**The No Kicker Rule.** No uppercase eyebrow labels above titles. A section is named once, by its title.

## Layout

The main window is three columns. On the left is a fixed 212px studio sidebar under the traffic lights: the mark at 46px from the top, sections, and New Call pinned at the bottom. Next comes a list column on the ground (300px for Calls, 280px for Call Types), separated by a hairline. The detail fills the rest, with content capped at 780px (call detail) or 680px (settings). The title bar is hidden and content runs under it. Headers clear the traffic lights with about 40px of top padding.

Rhythm: list rows pad 12 by 10; card rows pad 16 by 11 (settings) or 16 by 14 (item lists); cards pad 20; pages pad 24 horizontally. Sections in a page stack 20px apart. The minimum window is 900 by 600. When space runs short, controls use ViewThatFits fallbacks (the email button drops to icon-only) and never truncate mid-label.

## Elevation & Depth

Depth comes in three tonal steps: shell, ground, card. One soft shadow vocabulary lifts card stock off the ground. Shadows are ambient and offset downward, never hard or coloured.

### Shadow Vocabulary
- **Card lift** (black 7%, radius 10, y 4, plus black 4%, radius 1, y 1): cue cards and the selected list row.
- **Group lift** (black 5%, radius 6, y 2): grouped and settings cards.
- **Overlay float** (black 28% on studio or 16% on card, radius 14, y 6, plus black 8%, radius 2, y 1): pill, advice card, rail and meeting prompt over other apps.

### Named Rules
**The Card Stock Rule.** Only card stock casts a shadow. The ground and shell are flat, and there is no glass or blur anywhere.

## Shapes

Continuous (squircle) corners throughout, stepping up with size: controls and secondary buttons 8, primary buttons 9, list rows 11, grouped cards 12, cue cards 14. The pill, rail and chips are capsules. Borders are 0.5pt rule-colour hairlines. Nothing uses a coloured side border.

## Components

### Buttons
- **Shape:** continuous rounded rectangle (9px primary, 8px secondary).
- **Primary:** marker-blue fill, white semibold 13px label, 32px tall with 16px sides. Compact is 28px tall, 12px label. One per screen: Start Call, New Call, Save, Open in Mail, Finish Setup.
- **Pressed / Disabled:** fill drops to 82% when pressed and 40% when disabled.
- **Secondary:** ink at 5% wash (8% hover, 12% pressed), medium 12.5px ink label, 28px tall. Pass a danger tint for Remove and Stop.
- **Icon:** 28px square on the same wash, for list-column toolbars and the ⋯ menu.

### Chips
- **Style:** capsule, tint at 12% behind tint-coloured 10.5px semibold text. Used for "Simulated", "Optional", "echo".

### Cards / Containers
- **Cue card:** card stock, 14px corners, 20px padding, hairline border, card lift. Holds the cue line, meta line and the amber "Next" row.
- **Grouped card:** one card of hairline-separated rows (rules inset 16px from the leading edge) for keys, permissions, documents and settings. Optional title above and footer below in meta.

### Inputs / Fields
- **Style:** sunken field fill, 8px corners, 30px tall, 0.5pt rule border.
- **Focus:** the border becomes marker blue at 70%, 1.5pt.
- **Ask bar:** a 42px capsule on card stock with the same focus ring and a blue send arrow.

### Navigation
- **Sidebar rows:** 32px tall with a 13px label in on-studio secondary white and an icon. When selected, the fill turns studio-raised, the label turns on-studio white semibold, and the icon turns amber. Hover is white at 5%. Counts sit trailing in 11px semibold. ⌘1 to ⌘4.
- **List rows:** plain on the ground at rest, ink at 4% on hover. The selected row lifts onto card stock with card lift. Every call row carries the same furniture: title, who, then date · duration · type. Arrow keys move the selection once the list has focus.

### Cue Light (signature)
An 8px amber dot (7px in the pill). While live it breathes between 100% and 45% opacity over 1.2s. The pulse is scoped to the dot's opacity so it never animates layout, and it holds steady under Reduce Motion.

### Advice Card (signature)
A white card under the studio pill. The suggestion is set in cue type at 20px, with the key phrase in blue. A new card slides up 14px into place with a fade (220ms ease-out) and only crossfades under Reduce Motion.

## Do's and Don'ts

### Do:
- **Do** give every screen exactly one cue line in heavy SF Pro Rounded, with at most one phrase in marker blue.
- **Do** keep the sidebar, pill and rail studio-dark (#0E1016) in both appearances.
- **Do** put lists of items in one grouped card with hairline rows.
- **Do** keep native pickers, switches, menus and keyboard shortcuts, tinted marker blue at the window root.
- **Do** keep the lightest text at ink-tertiary or darker so meta holds 4.5:1.
- **Do** scope any pulse or entrance to the element that moves, and give it a Reduce Motion fallback.

### Don't:
- **Don't** use amber for anything except live, now or next, and never show two amber elements competing.
- **Don't** stack floating cards for a list; a list is rows on one card or rows on the ground.
- **Don't** use glass, blur, gradient text, coloured side borders or uppercase kicker labels.
- **Don't** darken the dark ground toward the shell; cards, ground and shell must stay distinguishable.
- **Don't** add a second accent colour or a decorative blue background.
