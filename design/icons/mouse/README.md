# Mouse binding icons

These original SVGs identify the physical control in a binding row. The set uses generic top, side, underside, and thumb-plate drawings. In the top view the nose points up. In the thumb-side view it points left, with a small circular wheel arc to orient the reader. Each export shows the mouse silhouette and a single filled control. The top view shows the narrow tread of the wheel. An arrow beside the filled wheel distinguishes scrolling from pressing.

The device list uses **#42**, a generic mouse drawn from the same top-view silhouette with an outlined wheel. Its catalog target is `None` so the exporter leaves the controls unfilled.

![Numbered mouse binding icons with enlarged and 24 px samples](preview.svg)

## Using an icon

Each file in [MouseBindings/](../../../OpenSnek/Sources/OpenSnek/Resources/MouseBindings/) stands alone on a transparent 32 × 32 canvas and uses `currentColor`. Use the same icon as the assigned action changes. Place it beside a physical button label and let that label provide the accessible name. For a standalone control, supply a localized accessible name in the host UI.

The table gives one example mapping for the Basilisk V3 X HyperSpeed receiver and Bluetooth layouts. Verify the control location when reusing an icon on another profile. A slot number can identify different physical buttons across models. See the [device profiles](../../../OpenSnek/Sources/OpenSnekCore/DeviceSupport.swift) and the [manufacturer’s layout diagram, page 4](https://dl.razerzone.com/master-guides/RazerSynapse3/BASILISKV3XHYPERSPEED-00000185-en.pdf#page=4).

| Physical target | SVG | Example slot |
| --- | --- | ---: |
| Left button | [left-button.svg](../../../OpenSnek/Sources/OpenSnek/Resources/MouseBindings/left-button.svg) | 1 |
| Right button | [right-button.svg](../../../OpenSnek/Sources/OpenSnek/Resources/MouseBindings/right-button.svg) | 2 |
| Center button behind the wheel (DPI cycle) | [top-center.svg](../../../OpenSnek/Sources/OpenSnek/Resources/MouseBindings/top-center.svg) | 96 |
| Wheel press | [wheel-press.svg](../../../OpenSnek/Sources/OpenSnek/Resources/MouseBindings/wheel-press.svg) | 3 |
| Forward wheel rotation (scroll up) | [wheel-up.svg](../../../OpenSnek/Sources/OpenSnek/Resources/MouseBindings/wheel-up.svg) | 9 |
| Backward wheel rotation (scroll down) | [wheel-down.svg](../../../OpenSnek/Sources/OpenSnek/Resources/MouseBindings/wheel-down.svg) | 10 |
| Front thumb button (forward) | [thumb-front.svg](../../../OpenSnek/Sources/OpenSnek/Resources/MouseBindings/thumb-front.svg) | 5 |
| Rear thumb button (back) | [thumb-rear.svg](../../../OpenSnek/Sources/OpenSnek/Resources/MouseBindings/thumb-rear.svg) | 4 |
| Thumb trigger below and ahead of the pair | [thumb-trigger.svg](../../../OpenSnek/Sources/OpenSnek/Resources/MouseBindings/thumb-trigger.svg) | 57 |

## Review numbers and device layouts

The number prefixed with `#` identifies an illustration across review rounds. A plate label identifies the physical key. For example, **#30** shows key **1** on the twelve-button plate. The full-size vector grid pairs every illustration with a dark 24 px sample.

| Device family | Positions in the numbered grid |
| --- | --- |
| Basilisk V3 X HyperSpeed and Orochi V2 | #01–08 cover their common controls. The V3 X also uses #09 for its thumb trigger. |
| Basilisk V3, V3 Pro and their 35K variants | #10–11 show wheel tilt, #09 the clutch, #12–13 the pair behind the wheel and #16 the underside profile control. The profile specifies which controls each transport exposes. |
| Basilisk V4 HyperSpeed | The receiver and Bluetooth side row uses #18–20 for the leading extra, forward and back buttons, respectively. #21 is the paddle and #16 the underside. Wired mode exposes the standard nine click, side and wheel controls. |
| Basilisk Mobile | The three-button side row uses #18 for forward, #19 for back and #20 for the rear AI Prompt Master button. #10–11 cover tilt. |
| Naga Pro and Naga V2 Pro | #12–13 show the forward and rear top pair. #16 shows the underside profile button. The V2 top pair is documented as read-only. |
| Naga V3 Pro | #12–13 show the pair behind the wheel, #14–15 the index-finger pair, #16 the underside control and #17 the pinky button. |
| All three Naga Pro generations | The two-button plate uses #07–08. #24–29 cover keys 1–6 and #30–41 cover keys 1–12. |
| Original Basilisk and Lancehead Tournament Edition | Button remapping is currently unmapped. #22–23 depict the Lancehead’s opposite-side pair for visual reference. |

The thumb-side panel close-ups face left, with the chamfer at the upper front. Read the six-key plate as `1 2 3` above `6 5 4`. Read the twelve-key plate as `3 6 9 12`, `2 5 8 11`, then `1 4 7 10`. The underside view uses a sensor window and glide feet as orientation cues. The filled button indicates its general location.

Layout references include the [Naga Pro diagram, pages 4–5](https://dl.razerzone.com/master-guides/RazerSynapse3/NAGAPRO-00000143-en.pdf#page=5), [Naga panel press captures](../../../captures/usb/2026-10-06-naga-pro-side-panel-validation/README.md), [Basilisk Mobile diagram, page 3](https://files.bbystatic.com/3q6BDZ9BMSTewmC8SGkHLg%3D%3D/Basilisk%2BMobile%2BUser%2BManual#page=3), [Lancehead layout](https://dl.razerzone.com/master-guides/RazerSynapse/LanceheadTournamentEdition-00000096-en.pdf#page=7), and the repository’s [device and transport support matrix](../../../docs/DEVICE_SUPPORT.md).

## Adding a position

1. Identify the physical target from the device layout and a reference diagram. Choose a lowercase, hyphenated filename describing the position or wheel gesture. This keeps the asset reusable when a button has a different factory binding.
2. Edit the matching drawing in [sources/](sources/). To introduce a different layout, add a drawing on the same 32-unit canvas. Use rounded caps and joins with a 1-unit body outline. Size each highlight for 24 px. The main buttons each fill a front quadrant up to the centerline. Smaller controls can use the space around their physical position because each icon displays one target.
3. Give the target shape a unique `data-target` value. Put each control directly under the root SVG element. The exporter keeps the matching target and omits the other tagged controls. Reserve untagged paths for the shared silhouette. The shell uses 80% stroke opacity and the selected button fills at full opacity. A path tagged `data-only="wheel-up"`, for example, appears only in that named export. Several gestures can share one target region.
4. Add the next unused review number, filename stem, label, source drawing stem, and target to the matching section in `CATALOG` in [generate.py](generate.py). Preserve existing numbers when rearranging the sheet. Update the relevant device mapping above.
5. From the repository root, run `python3 design/icons/mouse/generate.py`. It uses the Python standard library and writes the app’s bundled SVGs and the [preview sheet](preview.svg). When renaming an icon, remove the obsolete export and update its references.
6. Open the sheet at 100%. The large drawings expose geometry issues. The dark sample in each cell shows the icon at binding-row size in reverse contrast. Check that neighboring targets are distinguishable, scroll direction is legible, and the silhouette stays still when you switch targets. Commit the source, exports, and preview together.
