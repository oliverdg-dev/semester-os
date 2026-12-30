---
name: SemesterOS
description: A calm, exact study planner for phones and tablets, native on iOS and Android.
colors:
  background: "#F6F7F8"
  surface: "#FFFFFF"
  surface-variant: "#EEF0F2"
  divider: "#E3E6EA"
  outline: "#838B95"
  text-primary: "#15181C"
  text-secondary: "#4A525C"
  accent: "#0F766E"
  on-accent: "#FFFFFF"
  accent-container: "#D5F0EC"
  info: "#3B5B7A"
  attention: "#8A5A00"
  capacity: "#52398F"
  success: "#1E7A3C"
  danger: "#B42318"
  info-container: "#E6EEF6"
  attention-container: "#FFF1D6"
  capacity-container: "#ECE8F6"
  success-container: "#DFF3E5"
  danger-container: "#FDE7E5"
  subject-blue: "#255893"
  subject-plum: "#8F3D8F"
  subject-green: "#339955"
  subject-rose: "#8E294B"
  subject-orange: "#A54312"
  subject-olive: "#719C1C"
  subject-ochre: "#AA7B0E"
  subject-sky: "#1281A5"
  subject-slate: "#535A65"
  subject-brown: "#815637"
  dark-background: "#111315"
  dark-surface: "#1A1D21"
  dark-surface-variant: "#23272C"
  dark-divider: "#2C3136"
  dark-outline: "#6B7380"
  dark-text-primary: "#E8EAED"
  dark-text-secondary: "#A9B0B9"
  dark-accent: "#5EC4B6"
  dark-on-accent: "#04201D"
  dark-accent-container: "#12403B"
  dark-info: "#9DB8D6"
  dark-attention: "#F2C063"
  dark-capacity: "#B09FDB"
  dark-success: "#7BD39A"
  dark-danger: "#FF8A80"
  dark-info-container: "#1D2B3A"
  dark-attention-container: "#3A2C10"
  dark-capacity-container: "#29234A"
  dark-success-container: "#173222"
  dark-danger-container: "#3D1D1B"
  dark-subject-blue: "#7CAADE"
  dark-subject-plum: "#C270C2"
  dark-subject-green: "#94DBAC"
  dark-subject-rose: "#DA819E"
  dark-subject-orange: "#EF986C"
  dark-subject-olive: "#C0E774"
  dark-subject-ochre: "#F3C968"
  dark-subject-sky: "#6CCEEF"
  dark-subject-slate: "#9AA2AC"
  dark-subject-brown: "#CEA88D"
typography:
  display:
    fontFamily: "IBM Plex Sans"
    fontSize: "32px"
    fontWeight: 600
    lineHeight: "40px"
    letterSpacing: "0"
  headline:
    fontFamily: "IBM Plex Sans"
    fontSize: "24px"
    fontWeight: 600
    lineHeight: "32px"
    letterSpacing: "0"
  title-page:
    fontFamily: "IBM Plex Sans"
    fontSize: "20px"
    fontWeight: 600
    lineHeight: "28px"
    letterSpacing: "0"
  title-section:
    fontFamily: "IBM Plex Sans"
    fontSize: "16px"
    fontWeight: 600
    lineHeight: "24px"
    letterSpacing: "0"
  body:
    fontFamily: "IBM Plex Sans"
    fontSize: "16px"
    fontWeight: 400
    lineHeight: "24px"
    letterSpacing: "0"
  body-small:
    fontFamily: "IBM Plex Sans"
    fontSize: "14px"
    fontWeight: 400
    lineHeight: "20px"
    letterSpacing: "0"
  label:
    fontFamily: "IBM Plex Sans"
    fontSize: "14px"
    fontWeight: 500
    lineHeight: "20px"
    letterSpacing: "0"
  caption:
    fontFamily: "IBM Plex Sans"
    fontSize: "12px"
    fontWeight: 400
    lineHeight: "16px"
    letterSpacing: "0"
  timer:
    fontFamily: "IBM Plex Sans"
    fontSize: "56px"
    fontWeight: 500
    lineHeight: "64px"
    letterSpacing: "0"
rounded:
  chip: "4px"
  block: "8px"
  group: "10px"
  sheet: "16px"
spacing:
  xs: "4px"
  sm: "8px"
  md: "12px"
  lg: "16px"
  xl: "24px"
  xxl: "32px"
  xxxl: "48px"
components:
  button-primary:
    backgroundColor: "{colors.accent}"
    textColor: "{colors.on-accent}"
    typography: "{typography.label}"
    rounded: "{rounded.block}"
    height: "48px"
  button-text:
    textColor: "{colors.accent}"
    typography: "{typography.label}"
    height: "48px"
---

# Design System: SemesterOS

Short summary for tools and new contributors, taken from the shipped app on 2026-12-24. The values come from `lib/app/theme/tokens.dart`. The full rules, with reasons and measured contrast, are in `docs/DESIGN_SYSTEM.md`; layouts are in `docs/RESPONSIVE_DESIGN.md`. If they disagree, the code and those documents win.

## Overview

A steady study partner: calm, exact, on the student's side. Every screen answers "what should I do next?" first. Screens are flat and quiet, built from text, spacing and hairlines, so the one filled button stands out. The app follows each platform: iOS looks like iOS, Android like Android.

## Colors

One teal accent on cool, near-white neutrals. Dark mode has its own values (`dark-*`), not inverted ones.

- **Accent** (`accent`): the primary button, text buttons, the selected tab, studied time. Nothing decorative.
- **Text** (`text-primary`, `text-secondary`): body text at least 4.5:1 on every surface, checked by test.
- **Status**: `attention` for overdue and missed, `capacity` for work that does not fit, `success` for done, `info` for notices. Each comes with an icon or words, never colour alone.
- **Danger** (`danger`): deleting and removing only. Being behind is never red.
- **Subjects**: ten colours the student picks from, shown as a dot, an outline or a light wash.

## Typography

IBM Plex Sans, bundled, for content on both platforms. On iOS, navigation, tab bar, form rows and buttons use the system font. Times and durations use tabular figures. Body text is never below 16 on Android or 17 on iOS. Letter spacing is 0. Layouts are built for large text: rows wrap and stack, and nothing is cut off.

## Layout

- Four-point spacing. Page margin 16 on phones, 24 on wider windows. More space above a heading than below it.
- Compact is under 600 wide, or any window under 480 tall; medium is under 840; expanded is wider.
- Reading width is at most 720. The planner grid uses the full width. Wide screens add a second column; they do not stretch the phone layout.
- Content starts at the top and the leading edge.

## Elevation & Depth

Flat. Hairlines or a light surface tone separate content. Only sheets, dialogs and the add button are raised; the session bar is flat, with a hairline above it.

## Shapes

Radius 4 for chips, 8 for blocks and inputs, 10 for iOS groups, 16 for sheets and dialogs. Planned sessions are outlined in the subject colour, with no side stripe. Planned bars are hollow and studied bars are filled, so they differ without colour.

## Components

- **Buttons** (`AppButton`): at most one filled button per screen or panel, then secondary and text buttons. At least 44 pt on iOS and 48 dp on Android.
- **Lists**: inset grouped rows on iOS, full-width rows with hairlines on Android. The whole row responds to a tap.
- **Navigation**: four tabs. System tab bar on iOS; bar, rail or drawer on Android by width.
- **Banner**: one at a time, stating what happened and what to do.
- **Empty and error states**: a headline, one sentence and one action, where the content will appear. No illustration, and no red.
- **Session timer**: large digits; nothing moves between running and paused.

## Do's and Don'ts

- **Do** use the tokens and the shared widgets in `lib/core/widgets`.
- **Do** say the true thing in one short sentence and offer a way forward.
- **Do** check light, dark, large text, phone and tablet for every screen.
- **Don't** use gradients, glows, card mosaics, decorative icons or emoji.
- **Don't** use guilt, exclamation marks in warnings, or red for being behind.
- **Don't** show status by colour alone.
- **Don't** put an iOS control on Android or the other way round.
