# PBR Desktop Cat Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Replace the bundled 3D cat with the supplied PBR model, play randomized state-appropriate idle animations and touch feedback, and support rotation without breaking overlay movement.

**Architecture:** Convert the source USDZ's mutually exclusive animation variants into one validated, merged animation timeline, then expose its clip metadata through a small deterministic animation policy. `DesktopPetModelView` owns playback and yaw; the page supplies one-finger yaw while the iOS overlay supplies a separate two-finger rotation binding alongside its existing one-finger move gesture.

**Tech Stack:** SwiftUI, RealityKit, Swift Testing, Apple USD command-line tools, Xcode 26.

**Spec:** `docs/superpowers/specs/2026-11-26-pbr-desktop-cat-design.md`

## Global Constraints

- Keep the current 2D pixel cat, 2D/3D selector, and Widget unchanged in capability.
- Bundle only `/Users/fjwyz/Desktop/zzj/base_basic_pbr.usdz`, not the shaded asset.
- Add no third-party runtime dependencies.
- Touch feedback outranks feeding, sleeping/hungry state actions, and ordinary idle actions; after feedback, re-read current state.
- Preserve page one-finger rotation and overlay one-finger movement; overlay rotation uses two fingers.

## Review Focus

- A USD variant with a different frame range must be rebased without losing its first/last sample; Task 1 validates every emitted clip boundary.
- Model loading failure must still fall back to the existing 2D cat; Task 3 keeps and tests the fallback composition path.
- A touch arriving during an idle transition must cancel that transition and play feedback immediately; Task 2 tests priority selection and Task 3 tests task cancellation wiring.
- A state change during touch feedback must resume the new state, not the old one; Task 2 tests policy re-evaluation from the latest pose.
- Overlay rotation must not persist or alter overlay position; Task 4 tests position persistence separately and keeps yaw view-local.

---

### Task 1: Prepare and validate the merged PBR animation asset

**Files:**
- Create: `Tools/prepare_desktop_cat.sh`
- Replace: `Infinity/Features/DesktopPet/Resources/DesktopPetCat.usdz`
- Create: `Infinity/Features/DesktopPet/Resources/DesktopPetCatClips.json`
- Modify: `README.md`

**Interfaces:**
- Consumes: `/Users/fjwyz/Desktop/zzj/base_basic_pbr.usdz` with 10 `animation` variants at 30 fps.
- Produces: one `DesktopPetCat.usdz` whose first RealityKit animation is a continuous timeline, plus JSON entries `{id, startFrame, endFrame, duration}` used to create Swift clip constants.

- [x] **Step 1: Add a failing validation mode to `Tools/prepare_desktop_cat.sh`**

The script accepts `source.usdz destination.usdz clips.json`, uses only `/usr/bin/usdcat`, `/usr/bin/usdchecker`, `/usr/bin/usdzip`, and standard shell tools, and fails unless it finds exactly 10 variants and every output clip has `endFrame > startFrame` with contiguous, non-overlapping output ranges.

- [x] **Step 2: Run validation against the unmodified PBR input**

Run: `Tools/prepare_desktop_cat.sh /Users/fjwyz/Desktop/zzj/base_basic_pbr.usdz /tmp/DesktopPetCat.usdz /tmp/DesktopPetCatClips.json`

Expected: FAIL because merged-timeline generation is not implemented.

- [x] **Step 3: Implement variant extraction, frame rebasing, concatenation, packaging, and `usdchecker` validation**

Preserve the PBR mesh/material/texture payload once, copy each `SkelAnimation` into one animation timeline in stable source order, offset all rotation/scale/translation samples to contiguous output ranges, and record those exact ranges in JSON.

- [x] **Step 4: Generate the checked-in resource and inspect clip boundaries**

Run: `Tools/prepare_desktop_cat.sh /Users/fjwyz/Desktop/zzj/base_basic_pbr.usdz Infinity/Features/DesktopPet/Resources/DesktopPetCat.usdz Infinity/Features/DesktopPet/Resources/DesktopPetCatClips.json`

Expected: `usdchecker` reports `Success!`; JSON contains 10 entries; the model remains Z-up, 30 fps, and contains all PBR texture references.

- [x] **Step 5: Document the reproducible asset command in `README.md` and commit**

Commit: `feat: prepare PBR desktop cat asset`

### Task 2: Define and test deterministic animation selection

**Files:**
- Create: `Infinity/Features/DesktopPet/Domain/DesktopPetAnimationPolicy.swift`
- Create: `InfinityTests/DesktopPet/DesktopPetAnimationPolicyTests.swift`
- Modify: `Infinity.xcodeproj/project.pbxproj`

**Interfaces:**
- Consumes: `DesktopPetPose`, previous clip ID, and an injected integer/random interval source.
- Produces: `DesktopPetAnimationClip`, `DesktopPetAnimationPolicy.idleCandidates(for:)`, `nextIdle(for:excluding:choice:)`, `interactionClip`, and `idleDelayRange`.

- [x] **Step 1: Add failing policy tests**

Test names and assertions: `idleCandidatesCoverEveryPose` asserts every pose has at least one clip; `nextIdleAvoidsImmediateRepeat` asserts a repeated ID is excluded when alternatives exist; `singleCandidateRemainsPlayable` asserts no empty selection; `interactionAlwaysOutranksIdle` asserts the interaction request wins; `resumeUsesLatestPose` changes pose during feedback and asserts the next candidates belong to the new pose.

- [x] **Step 2: Run the focused tests and confirm failure**

Run: `xcodebuild test -project Infinity.xcodeproj -scheme Infinity -destination 'platform=macOS' -only-testing:InfinityTests/DesktopPetAnimationPolicyTests`

Expected: FAIL because the policy types do not exist.

- [x] **Step 3: Implement the policy and map all 10 generated ranges**

Define `DesktopPetAnimationClip: Hashable, Sendable` with `id`, `frames`, `speed`, and computed duration. Keep randomness injected so tests are deterministic; use a 25...60 second idle delay and prevent immediate repeats when the candidate pool has multiple clips.

- [x] **Step 4: Run focused tests and commit**

Expected: all `DesktopPetAnimationPolicyTests` pass.

Commit: `feat: add desktop cat animation policy`

### Task 3: Replace playback and add interruptible touch feedback

**Files:**
- Modify: `Infinity/Features/DesktopPet/Presentation/DesktopPetModelView.swift`
- Modify: `Infinity/Features/DesktopPet/Presentation/DesktopPetView.swift`
- Modify: `InfinityTests/DesktopPet/DesktopPetPresentationTests.swift`

**Interfaces:**
- Consumes: Task 2's clip/policy APIs and `state.lastPettedAt` as the interaction trigger.
- Produces: `DesktopPetModelView(state:framing:yaw:)`, interruptible playback that re-evaluates the latest pose, and the existing 2D fallback on load failure.

- [x] **Step 1: Update the bundled-model test to fail on the old resource contract**

Assert the loaded entity has an animation, its duration matches the final generated clip end at 30 fps, and the PBR model visual bounds are non-empty. Add a composition test covering `DesktopPetModelView` before and after a pet trigger without requiring successful rendering.

- [x] **Step 2: Run the focused presentation tests and confirm failure**

Run: `xcodebuild test -project Infinity.xcodeproj -scheme Infinity -destination 'platform=macOS' -only-testing:InfinityTests/DesktopPetPresentationTests`

Expected: FAIL on the old merged-timeline duration or missing new initializer.

- [x] **Step 3: Refactor `DesktopPetModelView` playback**

Replace old Rodin frame constants with Task 2 clips; accept an optional yaw binding, retain local yaw for the page, cancel the current playback task when pose or `lastPettedAt` changes, play interaction once, and then start the latest pose's randomized idle loop with RealityKit transition blending.

- [x] **Step 4: Update page copy and keep the fallback behavior**

Keep the pixel selector and `DesktopPetAnimatedCat` fallback; update tips so they describe varied idle motion rather than the old fixed lying behavior.

- [x] **Step 5: Run focused tests and commit**

Expected: all presentation and policy tests pass.

Commit: `feat: animate and interact with PBR desktop cat`

### Task 4: Add independent overlay rotation and complete verification

**Files:**
- Modify: `Infinity/Features/DesktopPet/Presentation/DesktopPetOverlay.swift`
- Modify: `Infinity/Features/DesktopPet/Presentation/DesktopPetDesktopWindow.swift`
- Modify: `InfinityTests/DesktopPet/DesktopPetPresentationTests.swift`

**Interfaces:**
- Consumes: Task 3's yaw binding.
- Produces: view-local overlay yaw changed by a two-finger `RotateGesture`; one-finger drag continues to update only overlay position.

- [ ] **Step 1: Add failing gesture-state tests around extracted yaw math**

Assert rotation accumulation wraps to `-π...π`, cancelling a rotation leaves persisted overlay position unchanged, and repeated hide/show still preserves only the position preference.

- [ ] **Step 2: Run focused tests and confirm failure**

Run: `xcodebuild test -project Infinity.xcodeproj -scheme Infinity -destination 'platform=macOS' -only-testing:InfinityTests/DesktopPetPresentationTests`

Expected: FAIL because yaw normalization/helper APIs do not exist.

- [ ] **Step 3: Wire overlay yaw and rotation gestures**

On iOS, combine the existing one-finger move gesture with a two-finger `RotateGesture` passed into `DesktopPetModelView`; on macOS, preserve window dragging and use the model view's rotation gesture without changing window origin. Keep yaw ephemeral and out of `UserDefaults`.

- [ ] **Step 4: Run complete automated verification**

Run: `usdchecker Infinity/Features/DesktopPet/Resources/DesktopPetCat.usdz`

Run: `xcodebuild test -project Infinity.xcodeproj -scheme Infinity -destination 'platform=macOS'`

Run: `xcodebuild build -project Infinity.xcodeproj -scheme Infinity -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=26.5'`

Expected: USD validation succeeds; all tests pass; macOS and iOS targets build without warnings introduced by this change.

- [ ] **Step 5: Manually inspect both form factors and commit**

Verify page framing, PBR materials, page single-finger yaw, overlay movement, overlay rotation, random idle transitions, touch interruption, state resumption, 2D selector, and Widget rendering.

Commit: `feat: rotate PBR cat in desktop overlays`
