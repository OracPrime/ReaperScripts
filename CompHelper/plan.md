# Vocal fixed-lane comp assistant: implementation plan

Status: **experimental analysis/review and native-comp implementation**. Phrase
suggestions, pitch analysis, manual choices and confirmed source-linked comp output
exist; automatic audition and release validation are not complete. Checkboxes
represent completed, verified work rather than the presence of a partial
implementation.

## Execution record

- Phrase detection now follows quieter tails across all selected lanes at one
  tenth of the main RMS threshold, allowing the configured maximum gap, and
  adds adjustable 0.2-second default tail padding. Overlapping proposals merge
  rather than cutting one another; the analysis range remains a hard limit.
  Settings require confirmed boundary replacement, preserving existing edits
  until then. Synthetic low-level, staggered, interrupted-tail and noise
  fixtures cover this heuristic; real vocals and noisy rooms still need review.
- Implemented the Lua entry point, explicit source-lane selection, conservative
  input checks, cancellable analysis, editable phrase ranges, reference/consensus
  pitch rankings and manual choices. See [README.md](README.md) for use and
  restrictions. No source items are edited by the assistant.
- On Windows, REAPER 7.86/x64, embedded Lua 5.4 and ReaImGui 0.10.0.5 were
  observed. In an isolated REAPER resource folder, a synthetic two-lane test
  verified basic lane enumeration, take offsets, item-relative accessor time
  and correct phrase/pitch results. An actual ReaImGui smoke test completed.
  Item/take volume changes did not change the sampled accessor audio.
- A REAPER-specific issue was found and fixed: `GetAudioAccessorSamples`
  returned nil inside a Lua coroutine, so all host calls now run outside
  coroutines. The detector's pure Lua calculations remain time-sliced.
- The 60-second/four-lane synthetic benchmark on an AMD Ryzen 7 9800X3D took
  14.49 seconds elapsed in REAPER, with a 15.5 ms maximum processing slice.
  The standalone Lua 5.1 benchmark took 16.54 seconds with a 17 ms maximum
  slice. These are synthetic measurements, not real-vocal accuracy claims.
- In a disposable project, duplicating an item and assigning lane 2 created a
  third lane; after a separately established fixture undo point, undo restored
  the two items and the inspected source position. This narrow spike does not
  establish preservation of all item properties, correct crossfades, native
  comp linkage, or safe operation with ripple/grouping. Output remained disabled
  at that stage; the later native-comp tests below supersede that narrow spike.
- Added a comp-style lane timeline: proportional phrase widths, all lanes in
  track order (including excluded rows), source coverage/RMS strips, text
  grades and auto/manual/unknown/missing/partial states. Phrase headers focus
  the boundary editor; cells record manual choices without changing source
  items. Empty audio cannot be selected; partial coverage produces a warning.
  Settings are collapsible to prioritize the overview.
- Added optional read-only following of REAPER's arrange start and horizontal
  pixels/second, with adjustable row height. This is a separate window, not an
  overlay or automatic vertical alignment. Standalone Lua tests verify exact
  proportional geometry, clipping, unchanged scale on resize, coverage gaps,
  rendered cell coordinates, phrase selection and stale-project follow
  suspension. All seven fast test scripts and Lua syntax checks passed.
  The new timeline has not yet been visually checked inside REAPER, including
  display scaling, docked layouts and lane scrolling; no host was launched or
  user project changed for these tests.
- Replaced the initial copied-output implementation at the user's request:
  output must show native source provenance and remain editable in REAPER.
  **Create comp from choices** now offers **Create new comp lane** (default,
  uniquely named **AC1**, **AC2**, etc.) or **Update current comp lane**.
  Activate the desired current native comp before analysis and exclude it
  from source selection. A confirmation discloses destination, gaps, partial
  phrases and playback changes; no chosen audio or unsafe state blocks writes.
- Native creation uses supported action **42797** (Comp into new empty lane),
  source-lane `P_RAZOREDITS_EXT` ranges and **42475** (Create fixed lane comp
  area). Native `LANEREC`/`LINKEDLANE` state is read only to discover/verify
  active mode and source linkage; no comp chunks or item clones are written.
  Unsupported native area schemas are rejected. Action **42645** cannot serve
  as a mode guard: its toggle query returned -1 both on and off.
- Updating the current comp replaces only the analyzed range, including gaps:
  comp that range temporarily from a new empty bottom source lane, then remove
  that lane and create the chosen source selections. Outside selections remain.
  Locked destination items and intersecting unsynced areas block updates.
  REAPER can inherit source locks into generated destination items; those must
  be unlocked before updating, without modifying original source locks.
- Temporarily disable/restore automatic comp crossfades (**42631**) for exact
  phrase ranges and gaps. Restore razor selections on all tracks. Keep the
  destination active in native comping mode and playing exclusively. Native
  insertion shifts source indices, so inventory, choices, scores, pitch frames,
  activity bins and reference/selection IDs are remapped.
- With user approval, verified a fresh isolated REAPER 7.86/x64 instance using
  dummy audio and disabled startup plug-in scanning. `tests/reaper_comp.lua`
  verifies actual `LINKEDLANE` provenance and source switching through native
  action **42708**, take offsets/gain/pan/JSFX/envelope, unchanged source items
  (allowing lane display geometry), gaps, range-only updates, retained inactive
  comps, grouping/all-track ripple, razor/preferences, single undo/redo,
  injected native-action-failure rollback for new/update modes, and save/reopen.
  The fixture prohibits manual item-creation/chunk-write fallback during
  creation. All eight standalone tests and Lua syntax checks pass.
- **Next:** listen to native transitions on permission-cleared vocals and
  exercise varied third-party take FX/ARA before broader claims. Validate
  timeline DPI/docking/lane scrolling, stereo, accessor transformations and
  platform compatibility. Automatic audition remains a separate restoration
  gate; normal REAPER transport can audition the native comp now. Optional
  key/scale, persistence and packaging remain future work.

## Repository baseline

- At planning time this directory was empty. Existing examples include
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
- **Output:** review remains non-destructive. Confirmed generation creates
  native source-linked comp selections in a new uniquely named AC lane or
  updates the current native comp within the analyzed range. Independent
  copied audio does not satisfy this requirement and is not a fallback.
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
- [x] Prove creation of native source-linked comp selections using supported
  actions. Verify source offsets, tested take settings/FX/envelopes, gaps,
  unchanged originals, range-only updates, one undo/redo, save/reopen and
  failure rollback. Verified on REAPER 7.86/x64 with synthetic mono fixtures;
  listening, third-party FX and exhaustive item compatibility remain follow-ups.
- [x] Prove native comp-area creation and editing; record version, actions and
  observations above. Native linkage is required. No undocumented chunk writes.
- [ ] Benchmark a small pure-Lua YIN-style pitch prototype on representative
  audio and measure UI responsiveness. Evaluate an alternative local backend
  only if the stated performance gate fails; document its license, packaging,
  platform support and repeatability before adoption.

### 1. Inventory, safety and UI skeleton

- [x] Add an entry-point ReaScript and small, focused modules following existing
  repository conventions. Implement explicit dependency/host checks, selected
  track validation and a cancellable deferred UI.
- [x] Implement the inventory contract above with visible errors. Provide a
  source-lane selector and prevent accidental inclusion of a generated comp.
  Save no project state during scanning.
- [x] Add automated tests for timeline interval logic and host-facing validation
  with a mocked REAPER boundary. Add a minimal repeatable disposable REAPER test
  project/fixture recipe without committing private vocal recordings.

### 2. Phrase proposals and editing

- [ ] Extract bounded audio blocks through the verified accessor adapter;
  derive a robust activity envelope per lane and propose shared phrase
  boundaries from union/consensus activity. Expose relevant threshold and
  minimum-gap controls and use sensible defaults determined by fixtures.
- [x] Display phrases against the timeline and permit add, move, remove, split
  and merge boundaries. Clamp to valid non-overlapping ordered ranges; keep
  leading/trailing audio and lane coverage visible. Timeline geometry and
  numeric boundary edits are covered by standalone tests; live visual
  alignment remains an explicit host-validation follow-up.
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

- [x] Build a phrase-by-lane matrix with accessible labels, score, coverage,
  confidence and reason. Distinguish recommended, manually selected, locked,
  missing and unknown cells without relying on color alone. Compact cell
  labels link to tooltip/detail evidence; manual choices remain locked until
  cleared or their boundaries change. Verified with the mocked UI; actual
  REAPER visual and interaction checks remain outstanding.
- [ ] Implement the proven safe audition mechanism, including pre/post-roll,
  A/B switching, stop and restoration. Allow user selection and locks without
  source edits. If REAPER/project state changes during audition, stop safely
  and report what requires manual attention.
- [ ] Test audition, state restoration, cancel, closing the UI and stale-project
  detection in REAPER, including when playback was already active.

### 5. Optional comp generation

- [x] Show an explicit preflight: selected sources, proposed destination,
  unresolved phrases/gaps, transitions and unsupported edits. Require user
  confirmation; never auto-fill an unresolved phrase.
- [x] Create native source-linked comp areas using the phase 0 proven method;
  preserve relevant source playback semantics. Leave missing portions as
  visible gaps, with a warning. Do not split or mutate source items. Default to
  a unique AC lane; optionally replace only the analyzed range on an existing
  active native comp lane after confirmation.
- [x] Address boundaries using a documented conservative fade/crossfade policy
  without source edits. Temporarily disable/restore automatic native comp
  crossfades to preserve exact phrase ranges and gaps. Do not extend beyond
  available audio or add minimum fades. Refine transitions with REAPER's native
  controls; listening/release validation is outstanding.
- [x] Recheck source identity and project state immediately before writing;
  use one undo block and restore UI/playback state. On failure report it and
  roll back partial destination changes; do not report success.
- [x] Verify undo/redo and save/reopen, unchanged original sources, correct
  native source/destination linkage, source switching, audio timing and
  exclusive destination playback. There is no copied-output fallback.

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

Start with the execution record and outstanding gates; retain the verified
work instead of restarting completed phases. Record actual findings here and
check off work only after its relevant tests pass. The user requires editable
native comp selections, not independent audio copies. Phase 5's native-comp
safety spike is verified independently of temporary audition-state restoration.
Automatic audition must still pass its phase 0 and phase 4 gates; release
validation follows the completed scope. If a feasibility gate blocks safe
audition or output, deliver and label the viable proposal-only subset rather
than treating those stages as passed. Do not install dependencies or
change the user's REAPER configuration merely to execute this plan without
approval. If host/API spikes invalidate the proposed UI, pitch backend, audition
or comp method, document the evidence and choose a safe alternative before
continuing. Keep work scoped to this project and preserve unrelated worktree
changes.
