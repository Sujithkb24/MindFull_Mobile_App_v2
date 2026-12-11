# DESIGN.md — Mobile App Design Guidelines

Derived from the "Medical Health Mobile App – Dermatology App UI Kit" (Figma community file).
Use this as the style contract for every screen in the app. The **Splash** and **Login** screens are kept as designed in the kit; every other screen is built from the rules below.

> Design mood: clean, calm, clinical-friendly. One strong brand blue on white, with soft blue-tinted surfaces and fully rounded "pill" shapes. Light, airy, lots of whitespace. Single typeface, thin line icons.

---

## 1. Canvas & Layout

| Property | Value |
|---|---|
| Reference frame | 360 × 800 (portrait mobile) |
| Screen background | `#FFFFFF` |
| Horizontal page margin | **30px** (content width ≈ 300px on a 360 frame) |
| Safe area top | System status bar area (~28px). Tint: `#E2EAFF` @ 66% (optional) |
| Safe area bottom | 77px reserved for the floating bottom nav |
| Header top offset | Back arrow / title sits ~60–65px from top |
| Vertical rhythm | 8 / 12 / 16 / 24 / 32 px; list items spaced **8px** apart |

Scale the 30px margin proportionally (≈ 8% of screen width) on other device widths; keep the content column centered.

---

## 2. Color Tokens

### Brand & surface
| Token | Hex | Usage |
|---|---|---|
| `primary` | `#2260FF` | Titles, active states, primary buttons, icons, links, selected chips, nav bar |
| `primary-hover` / `secondary-accent` | `#4378FF` | Secondary accents, hover/pressed variant |
| `primary-soft` | `#6892FF` | Tertiary accents |
| `surface-strong` | `#CAD6FF` | Cards, list rows, unselected chips, icon circles, inactive tab pills, chat bubbles (sent) |
| `surface-soft` | `#ECF1FF` | Text inputs, option rows, received chat bubbles, disabled/available chips |
| `surface-tint` | `#E2EAFF` (66%) | Status bar area, subtle bands |
| `background` | `#FFFFFF` | Screen background, inner cards on blue surfaces, chips on blue cards |
| `placeholder` | `#809CFF` | Placeholder & hint text, input value text, secondary text on soft surfaces |
| `muted-blue` | `#A9BCFE` | Disabled text, unavailable time slots, timestamps |
| `primary-dark` | `#00278C` | Active nav icon highlight / pressed icon |

### Text & neutrals
| Token | Hex | Usage |
|---|---|---|
| `text-primary` | `#000000` | Body text, list labels, form labels, names |
| `text-body-alt` | `#070707` | Long descriptions |
| `text-on-primary` | `#FFFFFF` | Text/icons on `primary` |
| `placeholder-image` | `#D9D9D9` | Avatar/image placeholder fill |

### Usage ratios
Roughly: white 60% · blue tints 30% · `primary` 10%. Never introduce a second hue; semantic feedback colors (error/success) are not in the kit — add them sparingly and keep them desaturated to match the palette (suggested: error `#E5484D`, success `#2BA84A`).

### Borders & strokes
- Default stroke color: `primary` (`#2260FF`), **1px** (icons, outlined chips).
- Emphasis stroke: `primary`, **2px** (selected outlines, back arrow, key icons).
- Soft stroke: `#CAD6FF`, 1–2px (text areas, inactive outlines).
- On blue backgrounds: white 1–2px.
- Dividers: 1px black or `primary`, full content width.

### Shadows
Essentially **flat design**. No elevation shadows on cards or buttons. Only one drop shadow exists (`0 4px 4px rgba(0,0,0,.25)`) — treat it as exceptional, not standard.

---

## 3. Typography

**Typeface:** [League Spartan](https://fonts.google.com/specimen/League+Spartan) (Google Fonts) — geometric sans, used for everything. Fallback: `"League Spartan", "Inter", system-ui, sans-serif`.

| Role | Size | Weight | Color | Example |
|---|---|---|---|---|
| Screen title | 24px | SemiBold (600) | `primary` | "Settings", "Log In" |
| Section heading | 24px | SemiBold (600) | `primary` | "Welcome" |
| Form label / list item | 20px | Medium (500) | `text-primary` | "Email or Mobile Number", menu rows |
| Input text / large body | 20px | Regular (400) | `placeholder` | Input value |
| Primary button label | 24px | Medium (500) | white | "Log In" |
| Card title | 14–16px | Medium (500) | `primary` | Doctor name |
| Body / meta | 12–13px | Light (300) | `text-primary` | Descriptions, specialities |
| Small label / chip | 12–13px | Light–Regular | `primary` | Chip text, time slots |
| Date numerals | 24px | Medium (500) | black / white when selected | Calendar day numbers |
| Link / helper | 12px | Medium (500) | `primary` | "Forget Password" |

Notes:
- Line height is "auto" (≈ 1.2). Keep it tight; use 1.4 for multi-line body copy for readability.
- Weights are mostly **Light (300)** for supporting text — ensure contrast stays accessible (see §9).
- Title case for titles and menu items. No all-caps.
- Text is left-aligned, except **screen titles which are centered** in the header row.

---

## 4. Shape, Radius & Spacing

| Element | Radius |
|---|---|
| Large pill (primary button, search bar, nav bar, chips) | **fully rounded** (≥ height/2; 24–100) |
| Inputs, option rows, inner white cards | **13px** (also reads as soft pill for 45px height) |
| List cards (doctor, appointment) | **17–20px** |
| Calendar day tiles / capsules | **18px** (tall pill 42×64) |
| Avatars | **circle** (≈ 57px in lists, ~105px on profile) |
| Icon buttons | circle (19–27px) |
| Big sections (e.g. calendar block) | 20–30px |

Common sizes:
- Text input: **299×45**, radius 13
- Primary button: **~207×45**, radius pill, centered
- List card: **300×74** (compact) to **300×150** (with actions), gap 8px
- Small chip: height **18–21px**, horizontal padding ~10px
- Medium chip / filter tab: height **~25px**
- Icon circle (menu leading icon): **~40px**
- Bottom nav: **298×48**, radius 24, 30px side margin, 10px from the bottom edge

Spacing between a field label and its input: **~12px**. Between field groups: **~20–25px**.

---

## 5. Iconography

- **Style:** outline / line icons, thin stroke (1–1.5px), rounded caps. Never filled except for "active" states (e.g. selected heart, filled star for a rating).
- **Color:** `primary` on light surfaces; white on `primary` surfaces (nav bar); black only for utility icons in inputs (eye toggle, filter).
- **Sizes:** 24px (nav & list leading icons), 17–20px (header actions), 9–12px (inline meta inside chips).
- Recommended set: Lucide / Feather / Phosphor (Regular, 1.5px) — visually closest to the kit.
- Leading menu icons sit inside a `surface-strong` circle (~40px).
- Trailing chevrons (`>`) in `primary` (or `#A9BCFE` when subdued) for navigable rows.
- Back arrow: chevron-left, `primary`, 2px stroke, top-left at the 30px margin.

---

## 6. Components

### 6.1 Primary Button
- Fill `primary`, label white, 24px Medium, fully rounded, ~45px tall, **horizontally centered** (not full-width).
- Secondary / small buttons: same shape with smaller height (~25–33px) and 13–16px label.
- Disabled: `surface-strong` fill with `muted-blue` label.
- States: pressed → `primary-dark` or 90% opacity.

### 6.2 Text Input
- Fill `surface-soft` (`#ECF1FF`), radius 13, height 45, no border (or 1px `#CAD6FF` when focused/outlined variant).
- Text 20px Regular, color `placeholder` for placeholder; use `primary`/`#000` for entered value.
- Label above in 20px Medium black. Helper link (e.g. "Forget Password") right-aligned, 12px Medium `primary`, ~8px below field.
- Multi-line: large rounded rectangle (radius ~20) with 1px `#CAD6FF` stroke and white fill, 20px inner padding.
- Trailing icon (eye, mic, search) inside the field, right-aligned, 20px from the right edge.

### 6.3 Search Bar
- Pill, `surface-strong` fill, height 33, with a white circular "filter" button on the left (26px) and a search icon (`primary`) on the right.

### 6.4 Chips / Tabs / Segmented controls
- Inactive: `surface-strong` fill, `primary` text, no stroke (or `surface-soft` for lighter variants).
- Active: `primary` fill, white text.
- Unavailable/disabled: `surface-soft` fill, `muted-blue` text.
- Outlined variant (e.g. "Yourself / Another Person", gender): 1px `primary` stroke, transparent fill; selected = filled `primary`.
- Always fully rounded; text 12–14px.

### 6.5 List Card (entity row — doctor / appointment / item)
- Container: `surface-strong`, radius 17–20, padding ~12px, 300px wide.
- Left: circular avatar (~57px).
- Right: inner **white** rounded block (radius 13) holding the name (14–16px Medium `primary`) and sub-text (12px Light black).
- Below: small white pill chips with 9–12px icon + 12px `primary` text (rating, reviews, date, time).
- Trailing actions: 19px white circle icon buttons with `primary` glyph (favorite, help, confirm, cancel).
- Stack cards with 8px gap; no shadows.

### 6.6 Menu / Settings Row
- 40px circular `surface-strong` leading icon, 20px Medium black label, `primary` chevron on the right.
- Row height ~56–60px; no divider lines, no container background.
- Use for profile menus, settings lists, help.

### 6.7 Option Row (selectable — payment methods)
- `surface-soft` pill, radius ~20, height ~44.
- Leading brand/outline icon, label in `placeholder` blue, trailing **radio** (concentric circle, `primary`).
- Group under a 20px Medium black section label.

### 6.8 Header / Top Bar
- **Standard:** back chevron at left (30px margin), centered 24px SemiBold `primary` title.
- **Profile/entity:** name rendered as a `primary` pill with white text, followed by small circular action buttons (call, video, chat, favorite).
- **Chat:** full-width `primary` band with white back arrow, white 24px title, and white circle action buttons.

### 6.9 Date Strip (calendar)
- Horizontal row of capsules (42×64, radius 18) — day number 24px Medium over weekday 12px Light.
- Default: white; today/selected: `primary` with white text; other highlighted days may use `primary`. Placed on a `surface-strong` band.
- Companion "time slot" grid: pills in `surface-soft`, selected `primary`, booked `surface-strong`, unavailable `muted-blue` text.

### 6.10 Chat Bubbles
- Sent: `surface-strong`, large radius (~20) with one square corner toward the sender; Received: `surface-soft`.
- Body text 12–13px Light black; timestamp 12px `muted-blue`, aligned below bubble on the sender's side.
- Typing indicator: small `primary` text. Composer: `surface-strong` bar with white pill input, attach icon (circle), `primary` circular send button.

### 6.11 Bottom Navigation (floating pill)
- 298×48, radius 24, `primary` fill, **floating** 30px from sides on a white 77px footer.
- 4 outline icons (home, chat, profile, calendar/appointments), white; the **active** item uses a darker outline (`#00278C`) or filled treatment.
- No labels. Show on all primary screens (Home, Messages, Profile, Appointments); hide on auth and deep flows (payment, success).

### 6.12 Avatar
- Circle, `#D9D9D9` placeholder; profile avatar ~105px with a 27px `primary` circular edit badge (white pencil) at the bottom-right.

### 6.13 Dividers & Section Headings
- Section heading: 14–20px Medium `primary` (inside forms) or black (list sections).
- Divider: 1px full-content-width line (black or `primary`).

---

## 7. Screen Patterns (reuse for new pages)

Every screen is one of these templates. Pick the closest and compose from §6 components.

**A. Dashboard / Home** — greeting row (avatar + "Hi, …" `primary` 12px + name 14px) with circular notification/settings buttons → quick-action icons with 12px labels → search bar → `surface-strong` full-bleed band containing date strip + schedule card → vertical list of List Cards → bottom nav.

**B. List screen** — centered title header → filter chips row (Complete / Upcoming / Cancelled style) → stack of List Cards → bottom nav.

**C. Menu / Settings screen** — back arrow + centered title → vertical Menu Rows. Plenty of empty whitespace below; do not pad with filler.

**D. Profile screen** — title → large avatar + edit badge → bold black name (20px) → Menu Rows (icon circle + label + chevron). Destructive row (Logout) uses the same style, not red.

**E. Detail + form screen** — entity header pill with actions → date strip → time-slot chips → divider → section heading + segmented chips → labeled Text Inputs → multi-line input → primary button / nav.

**F. Selection screen (payment, preferences)** — title → grouped section labels (black 20px) → Option Rows with radio indicators → centered primary button at the bottom.

**G. Chat / conversation** — blue header band → scrolling bubbles → composer → nav.

**H. Success / empty / confirmation** — centered illustration or icon in `primary`, 24px SemiBold `primary` heading, 12–13px Light supporting text, one centered primary button.

**I. Auth (kept as designed)** — Splash + Login/Sign-up as in the kit. Auth screens: back arrow, centered title, `primary` 24px "Welcome" heading, intro text, labeled inputs, centered primary button, "or sign up with" + three circular `surface-strong` social buttons (~40px), footer "Don't have an account? **Sign Up**" (link in `primary`).

---

## 8. Interaction & Motion

The kit doesn't define motion; recommended defaults consistent with the style:
- Press: 90% opacity or switch to `primary-dark`; 100–150ms ease-out.
- Chip/segment selection: instant fill swap with 150ms color transition.
- Screen transitions: standard platform push (iOS slide / Android shared axis), 250–300ms.
- Bottom sheets and modals: slide up, rounded top corners 24–30px, white background, scrim `rgba(0,0,0,.4)`.
- Avoid bounce/elastic effects; keep it calm and clinical.

---

## 9. Accessibility Notes

- `#809CFF` and `#A9BCFE` text on `#ECF1FF`/white **fails WCAG AA** contrast. Use them only for placeholders, disabled states, or timestamps; for meaningful text use `primary` (`#2260FF`, ≈ 5.3:1 on white) or black.
- Light (300) 12px text is thin — consider Regular (400) for essential content, and don't go below 12px.
- Minimum touch target **44×44px**: the kit's 19–21px icon circles and 18px chips are visually small — extend the hit area (padding) even if the visual stays the same.
- Never rely on color alone for state; pair selected chips with fill + text contrast change (as designed) and add checkmark/radio indicators.
- Provide accessible labels for icon-only buttons (nav, call, video, favorite).
- Respect OS font scaling; allow cards to grow vertically.

---

## 10. Do / Don't

**Do**
- Keep a single accent hue (`#2260FF`) with its tints.
- Use pill shapes for anything tappable (buttons, chips, search, nav).
- Layer tints: white → `#ECF1FF` → `#CAD6FF` → `#2260FF` to express hierarchy instead of shadows.
- Place white elements on blue surfaces (cards, chips) for contrast.
- Keep generous whitespace and one primary action per screen.

**Don't**
- Don't add drop shadows, gradients, or extra accent colors.
- Don't use filled/solid heavy icons or mixed icon styles.
- Don't use full-width primary buttons — the kit centers them at ~70% width.
- Don't use bold black headings in titles — titles are always `primary` blue (black is reserved for body/labels and names on profile).
- Don't use more than two font weights within one component.

---

## 11. Design Tokens (copy-paste)

### CSS variables
```css
:root {
  /* Color */
  --color-primary: #2260FF;
  --color-primary-hover: #4378FF;
  --color-primary-soft: #6892FF;
  --color-primary-dark: #00278C;
  --color-surface-strong: #CAD6FF;
  --color-surface-soft: #ECF1FF;
  --color-surface-tint: rgba(226, 234, 255, 0.66);
  --color-placeholder: #809CFF;
  --color-muted: #A9BCFE;
  --color-bg: #FFFFFF;
  --color-text: #000000;
  --color-text-on-primary: #FFFFFF;
  --color-image-placeholder: #D9D9D9;

  /* Typography */
  --font-family: "League Spartan", "Inter", system-ui, sans-serif;
  --fs-title: 24px;   --fw-title: 600;
  --fs-label: 20px;   --fw-label: 500;
  --fs-card-title: 14px; --fw-card-title: 500;
  --fs-body: 12px;    --fw-body: 300;
  --fs-button: 24px;  --fw-button: 500;

  /* Shape */
  --radius-input: 13px;
  --radius-card: 17px;
  --radius-capsule: 18px;
  --radius-pill: 999px;

  /* Spacing */
  --space-page: 30px;
  --space-xs: 4px;
  --space-sm: 8px;
  --space-md: 12px;
  --space-lg: 16px;
  --space-xl: 24px;

  /* Sizes */
  --size-input-h: 45px;
  --size-button-h: 45px;
  --size-nav-h: 48px;
  --size-avatar-list: 57px;
  --size-icon: 24px;
}
```

### Flutter / React Native hint
```dart
// Flutter
const primary = Color(0xFF2260FF);
const surfaceStrong = Color(0xFFCAD6FF);
const surfaceSoft = Color(0xFFECF1FF);
const placeholder = Color(0xFF809CFF);
// Font: google_fonts -> GoogleFonts.leagueSpartan()
```

---

## 12. Checklist for a New Screen

1. White background, 30px side margins, bottom nav clearance (≥ 77px) if it's a primary tab screen.
2. Header: back chevron + centered 24px SemiBold `primary` title (or a template header from §6.8).
3. Content built only from §6 components — pill shapes, flat surfaces, tints for hierarchy.
4. One primary action, centered pill button.
5. Text in League Spartan using the type scale in §3; blue for headings/actions, black for content.
6. Icons: thin outline, `primary`; touch targets ≥ 44px.
7. Verify contrast for any `placeholder`/`muted` text.
