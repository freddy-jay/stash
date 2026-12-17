# Stash: design brief

## What it is

Stash is a free, local clipboard history for macOS. It lives in the menu bar. The user presses
⌘⇧V in any app, a small panel opens at the mouse, they type to search, pick an item with the
arrow keys and press Return. The panel closes and the item is pasted into the app they were in.

The panel is open for 1 to 3 seconds at a time, many times a day. It must feel like part of
macOS (think Spotlight), calm and fast, never like a web page.

## What exists today (Sources/Stash/Panel.swift)

- Panel 440 x 480 pt, `.regularMaterial` background, default window corners.
- Search field at the top: plain text field, `.title3`, no icon.
- List: rows of 1 to 2 lines of text, or a 48 pt high image thumbnail.
  Selected row: accent color at 25 % opacity, 6 pt corner radius.
  Pinned rows show `pin.fill` at the right. Rows that look like secrets show `lock.fill`.
- Footer: one caption line of key hints ("↵ paste  ⌥↵ plain text  ⌘P pin  ⌘⌫ delete  esc close").
- Empty states: "Nothing copied yet", "No matches", centered gray text.
- Menu bar icon: SF Symbol `doc.on.clipboard`.

It works, but it looks unfinished: no visual hierarchy, no metadata, plain search field,
text-only key hints.

## What to design

1. **Panel**: shape, corner radius, material, shadow, size. Keep width between 400 and 520 pt.
   The panel must not grow or jump while the user types.
2. **Search bar**: magnifier icon, placeholder, optional result count.
3. **Row anatomy** for each kind:
   - text (1 line and multi-line)
   - image (thumbnail plus size, for example "PNG 1280 x 800")
   - link (show domain)
   - color hex like `#FF8800` (show a swatch)
   - secret (masked, for example `sk-ant-…a1b2 ••••`, with a "memory only" cue, or "hides in 2 min"
     when the optional timer is on)
   Each row can show the source app icon, and time ago ("2m", "3h").
4. **Row states**: default, hover, selected (keyboard), pinned, selected + pinned.
5. **Sections**: "Pinned" above "Recent", with light headers.
6. **Footer**: key hints as small keycaps. Show actions for the selected row only if that is
   clearer.
7. **Empty states**: first launch (explain ⌘⇧V and that nothing leaves the Mac), and no matches.
8. **Motion**: open and close. Short (under 150 ms), no bounce. A plain fade when the user turns
   on Reduce Motion.
9. **Menu bar icon**: a template icon (one color, 16 x 16 pt) that is clear in light and dark
   menu bars.

## Rules

- Must work in light mode, dark mode, Increase Contrast and Reduce Transparency.
- Use SF Pro and SF Symbols only, system accent color, system materials. No custom fonts and
  no brand colors: it ships with plain SwiftUI and AppKit, no extra libraries.
- Use an 8 pt spacing grid. Body text 13 pt, secondary 11 pt, which are the macOS defaults.
- Text contrast: WCAG AA at least.
- Keyboard first. Every action has a key. The mouse is optional.
- No logo or splash, and no onboarding beyond the empty state.

## Out of scope

Settings window, paste stack, iCloud sync, app icon (separate brief later).

## Deliverables

- Frames for light and dark: panel with mixed rows, panel with a search query, both empty states.
- A component sheet with every row kind and state.
- Specs: sizes, spacing, radii, font styles, symbol names, colors as system color names
  (for example `secondaryLabelColor`), not hex.
- Motion as short notes (duration, curve, what moves).
