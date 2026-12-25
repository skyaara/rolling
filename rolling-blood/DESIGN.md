# Rolling's design system

The kit is a package of its own, in `packages/kit`: the values are in `design.blood`, the metal in
`sheen.blood`, and the controls in `parts/`, by kind. It knows
nothing of recordings, so anything written in Blood can use it, and the site does where the two overlap.
Screens are built from those controls. To see them all, run `tools/showcase.sh` (or `tools/showcase.sh 2` for a
page). That is a program of its own, in `packages/showcase`, and no part of the app.

## Rules

- A bar is `kit.bar`, and an edge that is dragged to make room is `kit.grip`, which arrow keys move too.
- A screen file never names a colour, a corner or a size of words itself. `src/studio/design_tests.blood` fails if one does.
- If two screens need the same thing, it becomes a part.
- Every change to a part is looked at in the kit first, then in the Studio at 720 × 520 and 1410 × 860.

## Space and size

| Use | Token |
|---|---|
| Within a control | `TIGHT` 4 |
| Things that belong together | `NEAR` 6 |
| A symbol and its words | `CLEAR` 8 |
| Groups, and the edge of a pane | `APART` 12 |
| Inside a card | `WIDE` 16 |
| Small button, menu line, control, large button, line of a card | `SLIM` 20, `ITEM` 24, `ROW` 26, `HIGH` 32, `TALL` 42 |
| Corners: inside a control, a control, a card | `INNER` 4, `ROUND` 5, `OUTER` 8 |
| Words: caption, label, text, card title | `CAPTION` 10, `LABEL` 11, `TEXT` 12, `TITLE` 14 |

A card (`sheet`, or `popover` when it hangs from a button) is `WIDE` 16 inside on all four sides, has
`APART` 12 between one thing and the next, and is as tall as what is in it. Its body puts in no spacers
and no height. It starts with `card_name` and ends with its answers, `beside` each other at the right. A
menu keeps `TIGHT` 4, since its lines have room of their own. A bar with one line of words is `HIGH` 32.

The welcome is the exception. Its window is a poster, so `hello.blood` keeps roomier values of its own.
It opens at four fifths of the Studio's size (`WELCOMING`), in the middle of the screen, and grows to
`USUAL` when it is over. Skip is at the top right of every screen. A swipe goes one screen on or back,
however long it coasts, and so do the arrow keys.
It looks as the site does:

- Its three headings, and nothing else, are Chainsaw Carnage in blood metal. The lamp flickers as it
  catches, and the letters stay the same.
- Everything else is OpenMono: a card's name in white, one or two lines about it in `SOFT`. Lay them with
  `told`, since words that wrap by themselves lose all but their first line in a font from a file.
- A card is flat: `SLATE`, one `SEAM` round it, corners of 10. No metal and no shadow. The clips have the
  same ground, so that a picture goes over into its card without an edge.
- One red button to a screen, and `.Dried` beside it. The setup screen has more: each button that opens an
  agent is red as well.
- The setup screen is plain words: a name, a short line and one button for each thing to allow or put in, and
  a tick once it is there. No clips or previews, which belong to the screen before it. What Rolling can do by
  itself, like putting its command in, isn't on it.
- Leaving with Screen Recording or Accessibility off, or opening the app without them, asks once: which is
  off, what won't work without it, a button to allow it, and Skip. "Don't ask again" is also in Settings.
- What a card says is a real feature with its real number. When the number changes, change the card.

## Colour

- Grounds: `PIT` behind the video and in wells, `SHELL` for panes, `FLOAT` for menus.
- Controls: `FILL` at rest, `OVER` under the pointer, `HELD` for the chosen row of a list.
- Lines: `LINE` between groups, `EDGE` round controls, `EDGE_OVER` under the pointer.
- The name of the recording, over its video, is in OpenMono.
- Captions in a video are in New York, warm white, with the word being said in the headings' light gold and the
  ones to come faint. They lie on dark glass, which is a plate over whatever is in the video and all but gone over black. A
  sentence too long for one breaks after a comma where it can, and never leaves a word by itself.
- Words: `INK` matters, `SOFT` names things, `DIM` and `FAINT` step back.
- What is chosen is light with dark words, in a rail and in a menu alike. A menu has no ticks.
- What the pointer is on in a menu is `HELD`, a little lighter than the menu.
- The accent is only for the one thing a screen is for.
- Each kind of layer has its own: `ZOOMS`, `CAMERAS`, `TITLES`, `OVERLAYS`, `CAPTIONS`, `MUSIC`. Labels
  share the titles' row and colour.

## Metal

`sheen` lays one still picture of light over a control's colour. It is smooth, with no brushed lines.
The light comes from the top left and never moves. Edges stay plain.

- Metal: red and grey buttons, openers, the taken choice in a rail, knobs, and your own layers.
- Flat: outlined buttons, anything that can't be pressed now, labels, lists, cards, and layers Rolling made.

## Which control

- 2 to 5 short choices that fit: `choice` draws a rail. More, or too little room: it becomes a menu by itself.
- The pages of a pane: `pages`, a symbol each, with the name on the open one.
- What is about every page of a pane, like the preset: a group of its own right under the pages, with a
  name, and away while one thing on the timeline has the pane.
- What finishes the work, like rendering: at the foot of the settings, under a rule, on every page. Its own
  settings open upwards from there. While the pane is hidden, a `BAR` at the bottom of the window has it.
- What something came from, like the preset of a look: its name stays once it is changed, with "Edited"
  beside it and Reset at the end of its heading. With "None", Reset goes back to the usual look.
- A line of a card that sets one thing: `asked`, from rule to rule. The card itself is a `pane_sheet`, with bars like the Studio's and `pages_down` at its side.
- A page on the web: `link`, with the site's own logo or its address, and the arrow that says it leaves the app. The logos are in `app/logos`.
- How loud something is: a `knob` called Volume, from Off up. The speaker under the video opens all of them on one card.
- An edge that makes room: `grip`. The list, the settings, the timeline and each of its rows have one. A second click puts it back.
- On the timeline everything that has an edge has it on a whole pixel: `crisp`. A line is 1 wide.
- A time or a length over the timeline: `stamp`. Dark under the pointer, light for what is dragged. It keeps its width as the digits change.
- Yellow on the timeline is only the line that says what a drag has landed on.
- The ends of a `layer` show two marks once it is pointed at or chosen, if they can be dragged.
- A row of the timeline is always there. Empty, it says how to put something on it. Things at the same moment get a row each.
- Something picked on the video by a click, like what a label is on: a message says what to click, with Cancel, the
  pointer over the video is a cross, and Escape calls it off.
- A symbol without words: nothing to add. A `tip` comes up beside whatever the pointer rests on, or the keyboard comes to, with
  the name the control was given and the key that does the same (`KEYS` in `tips.blood`). It is looked up in what was drawn, so a
  new button has one as soon as it has a name. Words that were cut short are told in full the same way.
- On or off: `toggle`, or `flick` in a row that already has a name. A number: `knob`. Something done now: `button`.
- One red button to a screen. Beside it, grey. To leave or undo, outlined.

## For everyone

- Everything that can be pressed is given a name that says what it does: "Split the clip here", not "Scissors".
- What can't be pressed now is still a button, told as dimmed, and its `tip` still comes up.
- What people save to use again, like a preset, can have a note. It stands under the name in the menu, cut short to a line
  (`add_noted`), and in full where the thing is in use.
- A menu says what it sets and then what is chosen, a slider says its value as it is written beside it, and a choice in a rail says
  what it is a choice of.
- Words are `INK` or `SOFT`, or `DIM` on `PIT`, so that they stand out by 4.5 to 1. `FAINT` is for what can't be used, and for drawings.
- The pointer is a hand on what can be pressed, a bar where words are typed, and arrows on an edge that makes room.

## Movement

`touch` for the pointer, `follow` for what is dragged, `pop` for menus, `arrive` for cards, `slide` for panes.
