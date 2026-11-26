# Vocal fixed-lane comp assistant: implementation plan

Status: planning only; no implementation or REAPER compatibility has been verified.
The checkboxes are deliberately unchecked until the executing agent completes
and verifies the work.

## Repository baseline

- This directory starts empty. Existing examples include
  [`Mark Takes.lua`](../Mark%20Takes/Mark%20Takes.lua) for a deferred ReaImGui
  UI and fixed-lane enumeration, and
  [`HarmonicaScope.jsfx`](../HarmonicaScope/HarmonicaScope.jsfx) for note/scale
  calculations; the latter is not a validated vocal pitch detector. Reuse
  patterns only after checking their suitability. The former reads track chunks;
  that does not establish a safe API for writing comp areas.
- [`index.xml`](../index.xml) shows the repository's ReaPack packaging pattern.
  No existing repository-wide test suite was identified during planning.
- On the planning machine REAPER was found at
  `C:\Program Files\REAPER (x64)\reaper.exe`, and Lua 5.1 is on PATH.
  Neither the REAPER version nor the availability of its extensions was verified.

## Outcome and boundaries

Build a local REAPER ReaScript that helps a user turn multiple, time-aligned
vocal performances on one fixed-lane track into a comp. The workflow is:

1. Propose shared phrase boundaries; let the user adjust them.
2. Measure pitch on each available lane and explain a relative ranking.
3. Let the user audition and override the proposal, then optionally create a
   separate comp lane after explicit confirmation.

The tool advises, not corrects, pitch. Pitch is only one dimension of a good
performance; tone, timing, diction, breaths and emotional delivery still require
listening. Start with one selected track, monophonic solo vocals, roughly
time-aligned performances, and one active audio take per item. Variable item
lengths, gaps and multiple non-overlapping items per lane are normal. Do not
silently treat missing material as silence or a good performance.

True word recognition, lyric alignment, harmonies, automatic pitch correction,
multi-track comping, effects-aware pitch analysis and automatic timing alignment
are out of the first release. Phrase segments may be manually split into smaller
units, but are not claimed to be words. If a capability is unsupported, explain
it in the UI and leave the project unchanged.

## Decisions for the first implementation

- **Host:** Lua ReaScript with a deferred, interactive UI. Prefer ReaImGui for
  the phrase-by-lane matrix, boundary editing and audition controls; verify the
  supported extension/version at the feasibility gate and show a useful install
  message when absent. No JSFX, VST, Python, network service or MCP is required
  at runtime. Consider native/JSFX acceleration only if measured performance
  makes Lua inadequate and distribution and synchronization are solved.
- **Non-destructive first:** analysis, boundary edits, grades and proposals live
  in the assistant, not as splits or colors on the original items. The matrix
  supplies colored grades *and text*, including an unknown state; a timeline
  view should show the shared phrase boundaries. Do not assume a REAPER arrange
  overlay is available. Optional item splitting/coloring is later, opt-in and
  separately undoable.
- **Target melody:** offer a user-selected reference lane and a multi-lane
  consensus mode. Consensus must require agreement from at least two
  independent lanes, mark ambiguous or single-lane regions unknown, and expose
  the evidence; agreement is not proof of the intended melody. A user-selected
  key/scale and tuning can constrain the target, but a key alone cannot tell
  which scale note is intended. Never label an in-key but wrong note accurate
  just because it is in the scale. Default tuning is A4 = 440 Hz, editable.
- **Output:** the first milestone is an auditable proposal with no project
  edits. The optional comp is a new, clearly named lane of copied segments,
  not a claim that it has native swipe-comp source-area linkage. Native comp
  areas are a separate spike: use them only after their API and behavior are
  demonstrated, otherwise do not promise them.
- **Safety:** project mutations require a preview, explicit confirmation and a
  single undoable operation. Never modify, split, recolor, overwrite, delete,
  glue or pitch-correct source items. Abort safely on project changes or
  unsupported item configurations. A no-comp/cancel path is always available.

## Workflow and data contracts

All positions are project seconds; intervals are half-open `[start, end)`. The
user selects exactly one fixed-lane track and, optionally, a time selection;
otherwise use the union of eligible source-item extents. Record the project and
track identity and each lane/item/take GUID, position, length and relevant
take/source settings. Do not include an existing destination/comp lane as a
source without an explicit user choice.

The in-memory model should separate host access from analysis:

- **Source inventory:** ordered lane IDs and names, item/take IDs, time ranges,
  and eligibility or a visible reason for exclusion. Multiple overlapping
  items in one lane are ambiguous and blocked until the user resolves them.
- **Phrase:** stable ID, shared start/end and user-adjusted boundaries. Build
  from per-lane activity on the common timeline; retain each lane's actual
  availability and voiced/unvoiced coverage. Silence detection is a suggestion,
  not word transcription; preserve lead-ins, consonants and breaths for review.
- **Pitch frames:** lane, project time, estimated Hz, voiced state and detector
  confidence. The accessor is pre-FX, so warn that take/track FX and
  pitch-correction effects are not being scored. Verify exactly which take
  transformations are represented before supporting them.
- **Target and grade:** per-frame target, evidence and mode, cents deviation,
  voiced/reference coverage and confidence. Summaries show robust typical and
  worst-case deviations, coverage and low-confidence warnings. Treat vibrato,
  slides, intentional chromatic notes, missing audio and pitch-detector octave
  mistakes as limitations, not automatically bad performances. Do not
  aggregate unvoiced consonants as wrong notes.
- **Proposal:** one explicit lane choice per phrase or an unresolved state,
  with source coverage, a reason and a user override/lock. Rank only comparable,
  sufficiently covered, sufficiently confident material against the same target;
  deterministic tie-breaking must be documented. Never fill gaps silently.

Edits to boundaries, the reference, tuning/scale or source material invalidate
the affected analysis and proposals. Revalidate project, item and accessor
state before audition or commit; do not rely on cached pointer values surviving
edits. Initially retain working results only during the running session and
make that explicit; assess project-local persistence later rather than silently
discarding edits on close.

## Execution phases

### 0. Feasibility spikes and acceptance baseline

- [ ] Record the actual REAPER version/OS and locally generated ReaScript API
  documentation. Determine and document the minimum supported REAPER and
  ReaImGui versions by running the spikes, not by assumption. Lua 5.1 found on
  PATH is not necessarily REAPER's embedded Lua version.
- [ ] In a disposable project, enumerate fixed lanes and item/take identities;
  confirm lane ordering, item-to-lane mapping, multiple items, empty lanes,
  existing comp lanes and the effect of lane insertion. Test unsupported
  overlapping items and alternate takes.
- [ ] Probe take audio accessors against known signals for project-time mapping,
  channel order, offsets, gain/fades, playback rate, pitch changes, stretch
  markers, loops and reversed sources. Document what is represented and block
  unsupported cases instead of guessing. Always destroy accessors; distinguish
  no audio from an accessor error.
- [ ] Prove a safe audition method in a disposable project: select a lane and
  phrase, play with context, switch candidates, stop, and restore the prior
  transport, selection, loop/time selection, lane-play/solo/mute state even on
  cancellation or error. If safe restoration is not possible, do not implement
  audition by temporarily changing project state; document a safe alternative.
- [ ] Prove creation of a new lane with copied, trimmed items using public APIs
  or supported actions. Verify preserved source offsets, active-take settings,
  item/take FX and envelopes where supported, colors, fades and GUID uniqueness;
  compare source item/take properties, media references and audible behavior
  before and after (accounting for any lane-index changes), and verify one undo
  restores the entire operation. If that cannot be guaranteed, block comp
  creation and retain proposal-only mode.
- [ ] Separately investigate native swipe-comp area creation and synchronization.
  Record the REAPER version, exact APIs/actions and observations. Do not use
  undocumented chunk editing as a shortcut; native linkage is not an MVP gate.
- [ ] Benchmark a small pure-Lua YIN-style pitch prototype on representative
  audio and measure UI responsiveness. Evaluate an alternative local backend
  only if the stated performance gate fails; document its license, packaging,
  platform support and repeatability before adoption.

### 1. Inventory, safety and UI skeleton

- [ ] Add an entry-point ReaScript and small, focused modules following existing
  repository conventions. Implement explicit dependency/host checks, selected
  track validation and a cancellable deferred UI.
- [ ] Implement the inventory contract above with visible errors. Provide a
  source-lane selector and prevent accidental inclusion of a generated comp.
  Save no project state during scanning.
- [ ] Add automated tests for timeline interval logic and host-facing validation
  with a mocked REAPER boundary. Add a minimal repeatable disposable REAPER test
  project/fixture recipe without committing private vocal recordings.

### 2. Phrase proposals and editing

- [ ] Extract bounded audio blocks through the verified accessor adapter;
  derive a robust activity envelope per lane and propose shared phrase
  boundaries from union/consensus activity. Expose relevant threshold and
  minimum-gap controls and use sensible defaults determined by fixtures.
- [ ] Display phrases against the timeline and permit add, move, remove, split
  and merge boundaries. Clamp to valid non-overlapping ordered ranges; keep
  leading/trailing audio and lane coverage visible.
- [ ] Test silence, low-volume passages, breaths/consonants, unequal durations,
  staggered entries, multiple items, overlap and absent material. User-edited
  boundaries survive recalculation unless explicitly replaced.

### 3. Pitch and explainable rankings

- [ ] Implement a tested pitch-detector adapter and a local YIN-style monophonic
  detector if the spike passes. Use bounded windows, sensible vocal frequency
  limits, periodicity/energy gates and explicit unvoiced/unknown results.
  Process incrementally via `reaper.defer` with progress and cancel; do not
  block the REAPER UI for a whole song.
- [ ] Generate target notes from a chosen reference or robust multi-lane
  consensus on the shared timeline. Clearly indicate unknown/ambiguous targets;
  handle non-simultaneous onset and modest timing differences conservatively
  and do not claim dynamic time alignment. Allow key/scale as an optional,
  reviewable constraint, not an automatic correctness oracle.
- [ ] Compute signed and absolute cents error against the same target,
  comparable voiced coverage and confidence. Exclude transitions or unstable
  frames according to documented rules; keep vibrato/portamento visible.
  Show per-phrase/lane grade, evidence and warnings; never imply unknown is
  good. Produce a deterministic proposal only when comparison is valid.
- [ ] Synthetic tests cover known pitches and offsets, scale-external intended
  notes, wrong in-key notes, missing data, unvoiced audio, noise, vibrato,
  slides and octave errors. Compare both Hz/cents results and ordering, not
  just whether a nonempty score is returned.

### 4. Review and audition

- [ ] Build a phrase-by-lane matrix with accessible labels, score, coverage,
  confidence and reason. Distinguish recommended, manually selected, locked,
  missing and unknown cells without relying on color alone.
- [ ] Implement the proven safe audition mechanism, including pre/post-roll,
  A/B switching, stop and restoration. Allow user selection and locks without
  source edits. If REAPER/project state changes during audition, stop safely
  and report what requires manual attention.
- [ ] Test audition, state restoration, cancel, closing the UI and stale-project
  detection in REAPER, including when playback was already active.

### 5. Optional comp generation

- [ ] Show an explicit preflight: selected sources, proposed destination,
  unresolved phrases/gaps, transitions and unsupported edits. Require user
  confirmation; never auto-fill an unresolved phrase.
- [ ] Copy chosen material to a new fixed lane using the phase 0 proven method;
  preserve relevant source playback semantics. Leave missing portions as
  visible gaps, with a warning. Do not split or mutate source items.
- [ ] Address boundaries using a documented conservative fade/crossfade policy
  on copies only. Never pull audio from outside available source ranges; flag
  transitions that cannot be safely faded for manual review.
- [ ] Recheck source identity and project state immediately before writing;
  use one undo block and restore UI/playback state. On failure report it and
  roll back partial destination changes; do not report success.
- [ ] Verify undo/redo and save/reopen, unchanged original sources, correct
  copied audio/timing and fixed-lane playback. Clearly label the lane as copied
  output unless native comp-area linkage has separately been proven.

### 6. Release validation and documentation

- [ ] Document installation, dependency/version checks, input restrictions,
  workflow, color/grade meaning, target/key limitations, pre-FX analysis,
  privacy, cancellation, undo and troubleshooting. Include a short walkthrough
  for creating a disposable fixed-lane vocal test project.
- [ ] Follow the repository's ReaPack packaging convention if distribution via
  its index is intended; verify installation from the resulting package.
- [ ] Run automated tests and recorded REAPER integration checks on the supported
  host, including save/reopen and undo/redo. Capture REAPER/OS versions and
  concrete results. Resolve or explicitly document failed/untested cases.
- [ ] Do a listening pass with varied, permission-cleared vocals: low and high
  voices, vibrato, slides, consonants, breaths, uneven phrases and intentionally
  wrong notes. Compare ranking and transitions with an expert's choices; tune
  only from documented evidence and keep uncertainty visible.

## Verification gates

These are initial engineering targets, not claims about existing behavior. If a
spike cannot meet them, record measured results and revise the design before
proceeding rather than marking it complete.

1. **Numerical:** for generated clean stationary voiced tones across the
   supported frequency range, at least 95% of eligible central frames are within
   20 cents; silence and missing audio produce no valid pitch. A zero-cent
   candidate must rank above both known +25- and -25-cent candidates; retain
   their signed differences. Include an in-key wrong-note case and
   unknown/ambiguous consensus case.
2. **Timeline:** synthetic phrases with known silence gaps have boundaries
   within 100 ms of the annotated gap onsets/ends, subject to documented
   padding; edits remain ordered and coverage calculations never invent audio.
   This is not a claim of word-level accuracy.
3. **Responsiveness:** on the actual development machine, processing a
   repeatable 60-second, four-lane fixture must remain cancellable and process
   UI updates at least every 250 ms; record total analysis time and hardware.
   If timing is not met, optimize or change backend before release.
4. **Integrity:** analysis/review leave source project content unchanged; a
   confirmed comp leaves source items unchanged and a single undo restores the
   pre-commit project. Verify failures and cancellation do not leave partial
   output, and audition restores all state it changed.
5. **Human review:** a representative listening pass confirms usable phrases,
   understandable rankings and editable selections. It must not be presented
   as statistical proof of accuracy; record examples and limitations.

## Development-only MCP assessment

No REAPER MCP tool is currently exposed in this session's discovered tools.
An MCP could speed repeatable test-project setup, invoking actions, inspecting
tracks and capturing integration evidence, but it does not replace actual
listening or prove fixed-lane/comp behavior. One candidate,
[bonfire-systems/reaper-mcp](https://github.com/bonfire-systems/reaper-mcp),
advertises REAPER 7+, Python and the enabled python-reapy distant API; its
published tool list does not establish fixed-lane comp-area support. Evaluate
only if setup time and its actual tools beat a small local ReaScript test
harness. Inspect source, permissions, network binding and maintenance first;
use an isolated disposable project and obtain approval before installation or
enabling a remote API. Do not expose private recordings or project data to a
third-party service. The delivered assistant must not depend on MCP.

## Starting references

- [REAPER ReaScript and locally generated API documentation](https://www.reaper.fm/sdk/reascript/);
  the [online API reference](https://www.reaper.fm/sdk/reascript/reascripthelp.html)
  warns that it may not be the latest version. `GetAudioAccessorSamples`
  documents pre-FX, interleaved audio and distinct success/no-audio/error states.
- [YIN fundamental-frequency estimation paper](https://cagnazzo.wp.imt.fr/files/2013/05/2002_JASA_YIN.pdf):
  algorithm background, not a guarantee of accuracy on every vocal.
- [ReaImGui](https://github.com/cfillion/reaimgui): UI option; check current
  distribution and compatibility during the phase 0 spike.

## Handoff rules

The next agent should start at phase 0, record actual findings here, then check
off work only after its relevant tests pass. Phase 1 follows phase 0; phases 2
and 3 follow phase 1; phase 4 follows phases 2 and 3; phase 5 follows phases 0
and 4; release validation follows the completed scope. If phase 0 blocks safe
audition or output, deliver and label the viable proposal-only subset rather
than treating those stages as passed. Do not install dependencies or
change the user's REAPER configuration merely to execute this plan without
approval. If host/API spikes invalidate the proposed UI, pitch backend, audition
or comp method, document the evidence and choose a safe alternative before
continuing. Keep work scoped to this project and preserve unrelated worktree
changes.
