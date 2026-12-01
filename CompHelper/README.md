# CompHelper

Experimental REAPER vocal comp assistant with **confirmed, native source-linked comp output**. It proposes phrase
boundaries, compares pitch across selected fixed lanes, and lets you edit
boundaries and record a preferred lane for each phrase. **Create comp from
choices** creates real REAPER comp selections in a new comp lane or updates
the current native comp. Source provenance stays visible and the selections
are editable using REAPER's comp controls. Source items are not edited.
Use REAPER's own transport to listen; automatic audition is not implemented.

## Install and run

Tested with REAPER 7.86 on Windows and ReaImGui 0.10.0.5. Install ReaImGui via
ReaPack, then keep `CompHelper.lua`, `host.lua`, `processor.lua`, `pitch.lua`,
`analysis.lua`, `review.lua`, `timeline.lua`, and `comp.lua` together in a folder. In REAPER, use
**Actions > Show action list > ReaScript: Load**, and load `CompHelper.lua`.
Run it with exactly one fixed-lane track selected.

1. Select the lanes to analyze explicitly. Existing comp lanes are not
   automatically excluded; select only the original vocal lanes you want.
2. Optionally set a REAPER time selection first. Otherwise, the analysis range
   is the union of the selected items. Click **Analyze selected lanes**.
3. Review the lane timeline. Click a phrase header to show its numeric
   start/end times and split, merge, or remove controls below the timeline.
   Expand **Detection settings and adding phrases** to add phrases or change
   detection settings. **Replace all boundaries** requires a second confirmation
   because it discards your edits and choices. After upgrading, reanalyze or
   confirm replacement to use the improved phrase ends; existing choices and
   previously created comps are not changed automatically.
4. Expand **Target and tuning** to choose **Lane consensus** or **Reference
   lane** and set tuning. Click a timeline cell or the detail view's **Choose**
   button to record a manual choice; **Use suggestion** returns to the automatic
   proposal. Empty cells cannot be chosen; partial audio is allowed but warned.
5. Stop playback, choose a **Comp destination**, and click **Create comp from
   choices**. Review the confirmation before accepting, then use REAPER's
   transport to listen. See the output rules below.
6. Analysis and review choices exist only while this window remains open.
   Created native comp selections and output items are saved with the project.
   External edits, undo/redo, or switching projects may make analysis stale;
   reload and reanalyze when warned. Successfully creating a comp retains the
   verified unchanged source analysis. External edits to audio files after
   analysis finishes cannot reliably be detected.

If a selected lane contains unsupported media, analysis stops with an
explanation. The current supported input is mono audio, one active take per
item, roughly aligned lanes, and non-overlapping items within each lane.
MIDI, muted items, alternate takes, looping beyond the source, section/reversed
sources, changed playback rate or pitch, and stretch markers are rejected.
Different item durations, gaps, non-overlapping items, and source offsets are
supported. A time selection with no source overlap is rejected.

Phrase detection starts with the main activity threshold, then follows
quieter tails across all selected lanes down to one tenth of that threshold,
bridging pauses up to the **Maximum gap**. It adds **Tail padding** (default
0.2 seconds) and merges proposals that overlap. Lower the activity threshold
or increase tail padding if endings are still cut; raise the threshold or
reduce padding if noise makes phrases too long or merged. Changes to these
settings do not discard edits until **Replace all boundaries** is confirmed.
No automatic threshold can distinguish every breath, consonant or noise floor:
listen and adjust boundaries manually, and ensure the analysis time selection
includes the entire tail.

## Creating a comp

Save your project before trying this experimental operation.

- **Create new comp lane** is the default. REAPER inserts a native comp lane named **AC1**,
  **AC2**, etc., using the first unused name (case-insensitive). These are
  CompHelper autocomps, named differently from REAPER's **C** comps but using
  the same native source-linked comping mechanism.
- Alternatively choose **Update current comp lane** in **Comp destination**.
  Activate the desired native comp in REAPER **before analysis** and exclude
  it from the analyzed sources. The UI shows its name; an inactive lane
  cannot be targeted by name alone. Existing destination names are preserved.
- An update replaces native comp selections **only inside the entire analyzed
  range**, including unresolved phrases and silence gaps. Outside comp
  selections are retained, clipped at the range edges if needed. Locked
  destination items and intersecting unsynced comp areas block updates.
  REAPER can inherit source item locks into generated comp items; unlock those
  destination items before updating, without unlocking the originals.
  Nothing is replaced until the preview is confirmed.
- Manual choices take priority over suggestions. Unresolved phrases and
  missing source material remain gaps; partial phrases select only available
  audio. With no chosen audio, creation is blocked rather than clearing a lane.
- Creation uses supported REAPER actions **Comp into new empty lane** and
  **Create fixed lane comp area**, not manual item cloning or comp-chunk writes.
  REAPER generates the linked destination items. An update first replaces the
  analyzed range with a temporary empty-source comp selection, then removes
  that temporary source lane and creates the requested selections.
  Source items, grouping, locks and selections are preserved. Inserting a
  lane changes lane indices/display geometry; cached choices and analysis
  are remapped so they continue to refer to the same sources.
- Automatic comp crossfades are temporarily disabled and restored to keep
  exact phrase boundaries and unresolved gaps. No minimum fade is added by
  the assistant. Listen for dips/clicks and refine transitions with REAPER's
  native comp controls afterward.
- The destination remains the **active native comp** and plays exclusively
  on that track. This prevents doubled source lanes.
  Track mute/solo, other tracks, the edit cursor, time/loop selections and
  transport are not deliberately changed; playback must already be stopped.
  Razor selections on all tracks are restored, with REAPER's lane-geometry
  adjustment retained when inserting a lane.
- One undo restores the entire operation, including destination contents,
  lane playback and native comping state. A detected write failure attempts
  rollback and checks original items, native selections, lane names/settings
  and playback.
  A rollback that cannot be verified is explicitly reported; inspect the
  project before continuing.

Native mode and source linkage are read from REAPER's track state for
verification; those fields are never written. This schema is verified on
REAPER 7.86/x64; unsupported native area formats are rejected rather than
guessed. There is no independent copied-output fallback.

Synthetic REAPER 7.86/x64 tests verify native source/destination metadata,
source switching using REAPER's own comp action, offsets, gain/pan, one take
JSFX and volume envelope, gaps, range-only updates, source integrity, grouped
sources, all-track ripple mode, razor/preference restoration, single undo/redo,
new/update injected-failure rollback, save/reopen and retained inactive comps.
This is not exhaustive validation
of third-party plug-ins/ARA, every item setting, or audible vocal transitions.

## Lining up the display with REAPER

The timeline runs left-to-right in project seconds, with proportional phrase
widths and one row per fixed lane in REAPER's order. Unselected lanes remain
visible as **Not analyzed**, so excluding a comp lane does not shift source
rows. The lower strips show item coverage and an RMS activity envelope, not a
sample waveform; blank strips are gaps. **Auto**, **Manual**, **Suggested**,
**Unknown**, **Missing** and **Partial** labels supplement the grade colors.
A white outline marks the effective choice; **Manual** choices are locked
against target/tuning recalculation until cleared or their boundaries change.
Hover a cell for score evidence, or click a phrase header for the detailed view.

By default the full analysis range fits the available width. Enable **Follow
arrange start and zoom** to read REAPER's current arrange start and horizontal
pixels/second on each UI update. Resize or position the assistant so the
timeline's left edge lines up with REAPER's arrange content, and adjust **Lane
height (pixels)** to match the visible lanes. Wider or narrower assistant
windows then show more or less time without changing that horizontal scale.
The ruler remains in seconds even if REAPER uses beats.

This is a separate window, not an arrange overlay: vertical placement, lane
height and scrolling are manual, and collapsed/variable-height lane layouts
are not automatically mirrored. Live visual/DPI alignment still needs a
REAPER check. Following only reads the view; it never moves REAPER's cursor,
selection, zoom or transport. If project state changes, following pauses and
the assistant shows its cached analysis range with a stale-results warning.
Expand **Source lanes and analysis** to reload or reanalyze.

## Interpreting results

Audio is read **pre-FX**, without item/take gain; fades may not be reflected.
The analysis does not hear track or take effects, including pitch correction. Stereo sources are not
yet supported. Phrase detection is an amplitude/gap heuristic, not speech or
word recognition; adjust boundaries to retain consonants and breaths.

The detector searches 60-900 Hz; estimates close to the limits can be rejected
as outside the range. The
reference mode rounds the selected lane's detected pitch to the nearest
chromatic note at the chosen A4 tuning. Consensus requires at least two lanes
to agree on a note and leaves ties, a single lane, or ambiguous pitch unranked.
These are guesses about the intended melody, not ground truth. No key/scale
input, lyric alignment, timing alignment, or automatic pitch correction is
provided.

For each phrase, the displayed typical error is the median absolute cents
deviation from the inferred target; signed median, 90th percentile, coverage,
target-frame count, and detector periodicity are shown as supporting evidence.
Coverage is the share of target frames for which that lane has a detected
pitch, not the share of the entire phrase. A lane requires at least three
comparable frames and 70% coverage to be ranked. Lower
`median absolute cents + 0.25 * 90th-percentile absolute cents` ranks first;
ties go to the first selected lane in track order. Green (up to 15 cents),
amber (up to 30), and red (above 30) are descriptive thresholds, not a
calibrated quality scale; gray means unknown. Periodicity is a detector
heuristic, not a calibrated probability. In particular, a very weak fundamental
can be reported an octave high even with strong periodicity. Noise, vibrato,
slides, intentional chromatic notes, or a shared wrong note can also mislead it.
Never choose a take on pitch alone.

## Tests

Run the fast, dependency-free tests from this directory with a Lua interpreter:

```powershell
lua tests\test_pitch.lua
lua tests\test_analysis.lua
lua tests\test_host.lua
lua tests\test_processor.lua
lua tests\test_review.lua
lua tests\test_timeline.lua
lua tests\test_comp.lua
lua tests\test_ui.lua
```

`tests\benchmark.lua` is a longer synthetic four-lane benchmark. The
`tests\reaper_integration.lua`, `tests\reaper_benchmark.lua` and
`tests\reaper_comp.lua` scripts generate
temporary synthetic WAV files and create tracks: **run them only in a new,
empty disposable project and isolated REAPER resource folder**, never in an
active project. They report their result in the REAPER console and remove their
temporary track and WAV when finished. A failed cleanup is reported.
The comp test also creates a temporary synthetic JSFX and project file,
reopens its own saved fixture without prompting, and exercises undo/redo,
native comping and all-track ripple mode. Its disposable resource/configuration
must not be your normal REAPER setup.

See [plan.md](plan.md) for completed work, remaining safety gates, and
validation evidence. No MCP, network access, JSFX, VST, or Python is required by
the assistant.
