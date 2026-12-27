# What has been checked, and how far

Blood has no general theorem prover. It comes with a model checker, a way to hold real code to a
model, a simulated disk that can lose power, and random testing that shrinks what it finds. So the
word "proved" is used here only for the first kind below.

| Kind | What it means |
|---|---|
| **Proved, within limits** | Every state a small model can reach was visited, and the real code was run beside the model and agreed at every step. True of the model's sizes (say, four clips), not of every size. |
| **Every case** | The real code was run on every case of a list that can be finished. No model. |
| **Random** | The real code was run on thousands of made-up cases against a rule. It can miss something. |
| **Only tested** | Tried by hand or by a script on a real Mac. |

Run it all with `blood test`, or one part with `blood test src/proofs/prove_studio_tests.blood`. A failure prints
a token, and `blood test --replay TOKEN` runs that same case again.

## The flows

| Flow | File | Kind | What holds |
|---|---|---|---|
| Cutting, splitting, moving and removing clips | `prove_clips_tests` | Proved, within limits | Clips stay in order, inside the recording and no shorter than the least; there is always one left |
| Undo and redo by command | `prove_undo_tests` | Proved, within limits: 387 histories | It keeps to a plain history, also with Studio changes in between |
| Stopping and orders between programs | `prove_filming_tests` | Proved, within limits: 194 states | One recording is never stopped for another's order, and an order to stop is always answered, also after a crash |
| The video's clock | `prove_clock_tests` | Every case: 21,417 edits | Video time and recording time agree both ways; pieces never overlap or leave holes |
| Cutting out and putting in | `prove_clock_tests` | Every case: 35,802 cuts, 22,163 put in | The rest of the video stays as it was |
| What ends a recording by itself | `prove_guard_tests` | Every case: 2.2 million looks | It agrees with a slow, plain version of the same rules |
| Saving, finishing and editing when the power goes | `prove_files_tests` | Every case: 304 places to cut the power | What is on the disk is the old or the new, whole |
| Naming and renaming | `prove_names_tests` | Every case: 1,536 folders, and a failing disk at each step | No file is replaced or parted from its recording |
| Undo in the Studio | `prove_studio_tests` | Every case: 117,649 orders of six things | It keeps to a plain history |
| Which version is newer | `prove_updates_tests` | Every case: 155 versions, in twos and threes | One order, with the first number counting most |
| Scripts, programs, options | `prove_scripts_tests` | Random | Any text is read or refused, and never ends the app |
| What a camera step takes | `prove_looks_tests` | Every hundredth part of each range, and just past both ends: 1,563 | All of the range is taken, and nothing past it |
| Looks, camera paths, times, colours | `prove_looks_tests` | Random | What is written reads back the same |
| Update addresses and answers | `prove_updates_tests` | Random | Only something newer, whole and from a safe address is offered |
| From a recording to its video | `flows_tests` | One copy of the sample, for real | A recording that is cut and labelled gives a video with a picture for every moment, which shows what the Studio draws then, with its narration and subtitles in time. A stopped or failed one leaves the last video as it was. Every kind of file is made and opens |
| The Studio and a command at once | `together_tests` | One copy of the sample, for real | What each changed is kept, in the window and in the files |

## What goes over the picture

| Layer | File | Kind | What holds |
|---|---|---|---|
| Zoom and view | `prove_picture_tests` | Random | On every frame the view is inside the picture, not stretched, and doesn't leap |
| 3D camera | `prove_picture_tests`, `prove_looks_tests` | Random | It passes through every place on its path; a point can be found again from where it is seen |
| Pointer | `prove_picture_tests` | Random | It is somewhere sensible on every frame, and fades and is pressed as fast as an exact spring |
| Captions and subtitles | `prove_words_tests` | Random | Every word once and in order; subtitles say what the picture says at the same moment |
| Narration and sound | `prove_words_tests` | Random | Lines never talk over each other, and other sound makes way |
| Beats, and putting a video on them | `beat_tests` | Random: 500 edits | No footage is lost or shown twice, and cuts and titles land on a beat |
| How letters arrive | `letters_tests` | Random: 800 | Every part gets one turn and ends exactly in its place |
| The Studio's layout | `room_tests` | Random: 600 windows | Nothing is cut off or overlaps, from 900 by 600 up |
| Shaders, letters and cuts | `gpu_tests` | Every one there is | The Mac's graphics take it, and it draws something |
| Titles, zooms and moves on the timeline | `prove_studio_tests` | Random | Either end can be dragged anywhere; letting go where you took hold changes nothing |
| The pill and the border | `prove_picture_tests` | Random | Both go where they can be seen |

## Checking the checks

Mistakes were put into a copy of the real code, one at a time, to see whether anything noticed. Four
of the first nineteen went unnoticed, so those checks were made stricter, and they now catch them.
Of the first 30, two still got past: how fast the pointer fades, and the shortest time
`for` takes on a camera path. Both now have a check of their own. All 35 mistakes planted then were
caught.
When the tests were cut from 703 to 385, the ones that still fit the code were planted again beside new ones, 57 in all.
55 are caught. Left are a second guard on a file that is already taken away, and a limit in dragging that no test gets to.
`.build/tools/mine/mutate.py` does this. Some files also hold planted mistakes that run every time.

## Bugs this found, all fixed

1. The Studio crashed when you dragged an end of something shown for less than 0.2 seconds.
2. Dragging or adding a title, zoom or camera move over a cut lost the part after the cut.
3. A power cut while filming could lose all of a recording's notes.
4. A power cut at the wrong moment of an update could leave no app. The two now trade places in one step.
5. An order to stop could reach the wrong recording, or be lost after a crash.
6. A rename that failed half way parted a recording from its video.
7. A new recording could take a name that still had subtitles beside it.
8. A command that changed nothing used up an undo and threw away redo.
9. Holding a drag still for a second made it two undo steps.
10. A colour in the Studio could stop a shade short, and keep the Studio drawing for good.
11. Subtitles came out of order, or two at once, after clips were moved or captions overlapped.
12. Captions stayed behind when a line with a tab in it was moved or deleted.
13. `inf`, `nan` and numbers like `1e999` were taken as real settings.
14. `in APP` before a JSON step in a script was ignored.
15. Recording into a folder with old edits in it applied them to the new recording.
16. A shader setting or voice whose name starts with a letter like "é" crashed the app.
17. Music of no length gave a volume that isn't a number.
18. An update address with a tab or another hidden character in it was accepted.
19. If the first picture of a recording was refused, the next one could end the app.
20. Making a video asked more of the encoder after it had failed, which could end the app or leave it
    waiting for good.

21. A pointer that first moves later on, such as the second one in a script, flashed as the video opened.

19 and 20 came from reading the code after old crash reports, not from a proof. Neither was seen
happening. Pulling a disk out while a video was being made gave a plain error both before and after.

## What this can't tell you

- **macOS itself**: capturing the screen, real clicks and keys, recording sound, permissions, and the
  hidden 2x display. These are only tested.
- **The app while it films**: the order of its programs is proved, not its timing on a busy Mac.
- **The pixels**: where things go is checked, but not what the graphics card draws there.
- **The voices**, and the timing they give.
- **The Studio's buttons and panels**, beyond the timeline, undo and gliding.
- **Fetching and unpacking a real update.** The trade of the two apps was run on a real disk.
- **Larger sizes.** Nothing suggests that ten clips behave differently from four, but only the random
  tests go there.
