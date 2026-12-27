# Step groups

**Overview:** LPub3D prints several steps of a model on one page when the file puts them in a group: `0 !LPUB MULTI_STEP BEGIN` … `0 !LPUB MULTI_STEP END`. The packages read those lines, lay such a page out as LPub3D prints it, draw it, and write a changed grouping back in a form LPub3D reads. They can also fill a model's pages with as many steps as fit.

It builds on the step parts list and on callouts. Read [step_part_list_frame.md](step_part_list_frame.md) and [step_callouts.md](step_callouts.md) first: the page, the list's packer, the callout boxes and the way a meta line is found in force are described there.

The Bricksmith app itself still shows one step at a time. Everything here is in the packages, for a host that shows a model as a book.

## What a group is in the file

```
0 !LPUB MULTI_STEP BEGIN
1 0 0 0 0 1 0 0 0 1 0 0 0 1 3001.dat
0 STEP
1 4 0 -24 0 1 0 0 0 1 0 0 0 1 3002.dat
0 STEP
0 !LPUB MULTI_STEP DIVIDER
1 4 0 -48 0 1 0 0 0 1 0 0 0 1 3003.dat
0 STEP
0 !LPUB MULTI_STEP END
```

- `BEGIN` stands at the top of the group's first step, after any `GLOBAL` lines and after an `END` or `DIVIDER` of the page before.
- `END` stands after the `STEP` line of the group's last step. In the file's steps that makes it the first line of the step that follows.
- `DIVIDER` stands after a step's `STEP` line too. The step after it starts a new column of the page.
- A group that ends its model has its `END` alone in a last step that builds nothing.
- An `END` or `DIVIDER` that stands before a step's first part closes the page before, so a line written for the step goes after it: `+[LDrawStepGroup indexAfterPageBeforeInStep:]`. The edits of the group, the assembly and the parts list all write there. A `BEGIN` above such an `END` would open a group that the `END` closes at once.

Only a step that holds a part, a hose or a band is printed. A group that prints no step is not a group, and a group that prints one step is a page of one step.

## What is drawn

Each step of the page is laid out as a page of one step is: its parts list, its assembly at the size `ASSEM MODEL_SCALE` gives it, and its callouts placed against its own assembly. The steps are then placed together:

- The steps of a column run down the page, each with its parts list at the left and its assembly beside it.
- The lists of a column are left aligned and share a width.
- A step is as tall as the taller of its list and its assembly. The list is at the top, the assembly in the middle.
- Down the page the spare room is shared out: above, between and below one or two steps, and only between three or more.
- Across the page the spare room is shared equally by the columns, and each assembly is centered in what its column has beside the lists.
- Steps that need more than the room keep their least gaps and are centered over it. `fitsPage` says so, for a host that warns of it.
- When the host shows step numbers (`+[LDrawStepPartList setShowsStepNumbers:]`), each step has its number at the top left of its room, with its list at the number's right. The numbers of a page take the width of the widest, so the lists stay in line.
- When the host shows turn signs (`+[LDrawStepPartList setShowsTurnSigns:]`), a step that is seen turned from the step before has a sign beside its assembly. It goes in last, in the free space of the step's own room, so no list or assembly moves for it. The room goes halfway to the steps above and below.

The room the steps fill is the page less the larger of its `PAGE MARGINS` and half the group's `MULTI_STEP MARGINS`. A list and its assembly are the group's parts list and assembly margins apart, and two steps at least the larger of those two. The line between two columns is the file's `MULTI_STEP SEPARATOR`.

A parts list that is wider than its column leaves is packed narrower, so the assembly beside it keeps its room.

Nothing on such a page is live. The assemblies are pictures, as the pictures in a callout's box are, and the host lays the page out again when the view or the file changes.

## The size a renderer draws at

LPub3D's standard is 1/64 inch to the LDU at a scale of 1.0. That holds for LDGLite. Its other renderers set their cameras their own way, and a book printed with one of them has every assembly and part smaller or larger by one factor, on pages laid out for that size.

`+[LPubModelScale setRendererScale:]` takes that factor. A host that shows such books sets it once, before any page is laid out. It is 1 to begin with, and it goes for pages of one step too.

## Changing which steps share a page

`LDrawStepGroupPlan` is a value that says which of a model's printed steps go on which page, and in which column. It is read from a model, changed, and written back:

| Change | What it does |
|--------|--------------|
| `planByBringingNextStepIntoPage:` | The first step of the next page joins the last column of this one |
| `planByTakingLastStepOffPage:` | The last step of a page gets a page of its own, after it |
| `planBySettingColumnCount:ofPage:` | The steps of a page are shared out over that many columns |
| `planBySplittingPage:` | Every step of a page gets a page of its own |
| `planByStartingPageAtStep:` | A step and the steps after it on its page go to a new page |
| `planByGivingOwnPageToStep:` | A step gets a page of its own, and the steps after it the page after |
| `planByTogglingColumnAtStep:` | A step starts a new column, or its column joins the one before |
| `planByFillingSinglePagesWithSlots:…` | Each run of pages of one step is filled with as many steps as fit |

No change touches the model. `LDrawStepGroupEdit` writes a plan to the file through an edit host, as the callout edits do, so the host makes it one step of undo. Only the pages that change are written: a page the plan leaves as it is keeps its lines, where ever they stand.

### Filling the pages

`+[LDrawStepGroupPresentation planFillingPagesOfModel:host:maximumColumns:]` measures every printed step of a model at the page's size, and answers the plan that fills each run of pages of one step with as many steps as fit. A page that holds several steps already is kept: its maker chose it. The model must show its steps while it is measured, since a model that does not has no page.

Nothing is written. The host shows what the plan would do and writes it with `LDrawStepGroupEdit`.

## Editing one step of a shared page

A page edit is made for the step its model has on display. On a page of several steps the host wants to change one of them, and the model shows the page's last.

`+[LDrawStepPartList performShowingStep:ofModel:block:]` runs a block with a named step standing for the one on display, in every layout and every page edit made while it runs. The model itself is not changed. So the edits of the parts list, the assembly and the callouts all work on any step of the page:

```objc
[LDrawStepPartList performShowingStep:step ofModel:model block:^{
	edit = [LDrawStepAssemblyEdit editSettingScale:1.2 scope:LDrawStepAssemblyScopeStep inModel:model];
}];
```

The page places its steps itself, so an offset of the assembly or a place of the list has no effect there. A size, an angle, a list's columns and part size, and a callout's settings do.

While a host tries a size, before the page is laid out for it, the renderer can draw one assembly picture stretched from its middle: `stretchedPicture` and `pictureStretch` of `LDrawStepOverlayRenderer`.

## The order of the pages

`+[LDrawStepPageOrder pageOrderOfFile:groupsSteps:]` gives a file's pages in the order a book prints them. With `groupsSteps` the steps of a group are one page. Without it every printed step is a page, whatever groups the file has: for a host that draws each step by itself.

## Where the code is

| What | Where |
|------|-------|
| The lines | `LPubStepGroup` (LDrawCore). The group's separator and margins are read by the callout's style metas with the branch `LPubStyleBranchStepGroup` |
| The size a renderer draws at | `LPubModelScale` (LDrawCore) |
| The groups of a model, and which steps are printed | `LDrawStepGroup` (LDrawFeatures) |
| Where the steps go on the page | `LDrawStepGroupLayout` (LDrawFeatures) |
| Everything a host draws for the page | `LDrawStepGroupPresentation`, `LDrawStepGroupCell` (LDrawFeatures) |
| Which steps go on which page | `LDrawStepGroupPlan` (LDrawFeatures) |
| The step a layout or an edit is made for | `+[LDrawStepPartList shownStepOfModel:]`, `+performShowingStep:ofModel:block:` (LDrawFeatures) |
| The order of the pages | `LDrawStepPageOrder` (LDrawFeatures) |
| Drawing the page | `-[LDrawStepOverlayRenderer drawGroupPage:inContext:viewSize:]` (LDrawStepRendering) |
| Writing the lines | `LDrawStepGroupEdit` (LDrawStepEditing) |

## How it was checked

The package tests cover the lines, the groups of a model, the layout, the plan and each of its changes, the edit and the text it writes, the page order, an edit made for a named step, where a step's own lines start, and the step numbers and turn signs of a page. They run with no part catalog.

Against a printed book of 155 pages, of which most hold several steps: the pages come out with the same steps in the same columns as the book's. Filling the pages of the same model with its groups taken out gives 166 pages, and many of them are the book's own.

## Limits

- **`MULTI_STEP PLACEMENT`** and the placements of a list or a callout against the group are not read. A list is beside its step, and a callout against its step's assembly.
- **Step numbers** are the host's switch, not the file's: `ASSEM SHOW_STEP_NUMBER` and the step number's own font and placement are not read. The number is drawn in the page number's font and color.
- **A column's line cannot be dragged**, and neither can a step, a list or a callout on a shared page. The page places them.
- **Steps that do not fit** are drawn past the page's edge. Nothing makes them smaller: the host warns, and its user takes a step off, adds a column or sets a smaller size.
- **Filling never changes a page that holds several steps**, and gives a page no more columns than the host allows.
- **A parts list's `CONSTRAIN` that only carries in** is used as a page of one step uses it. LPub3D sizes such a list by itself in a group.
- **The pictures** of the assemblies are made off screen, so a build without that draws none. See the last limits of [step_callouts.md](step_callouts.md).
