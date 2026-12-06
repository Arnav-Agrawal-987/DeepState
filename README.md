# DeepState

You run a hidden network inside a small country's institutions: the Government, the Armed Forces, the security service and State Media. Nobody votes for you. You win by owning the right people when it matters.

A turn-based strategy game made with Godot 4.5.

## Start playing

1. Launch the game.
2. Press **How to play** for a one-page primer, or go straight to **Tutorial: The Harbour Contract** (marked *Start here*). It takes 20 to 30 minutes and walks you through every part of the desk.
3. Then play **Republic of Novara**, the full story: eight characters, four chapters and a vote of confidence on day 50. A first run takes about two to three hours.
4. Mission 2, **The Novara Files**, picks up six months later: a reporter is writing down how Novara really changed hands, and her series goes to press on day 40.

Saved runs: **Ctrl+S** saves and **Ctrl+R** loads (also in the Run menu). One run is kept at a time. Music and sound effects can each be switched off on the main menu or in the Run menu.

## Scenarios

| Scenario | What it is | Length |
|---|---|---|
| Tutorial: The Harbour Contract | Guided: recruit, dig, influence, a crisis, a decision, a small finale. Each chapter says exactly which buttons to press. | 20–30 min |
| Republic of Novara | Story: stop or steer Aurel Varga's emergency powers. Characters react to what you do, with seven story decisions. | 2–3 h |
| The Novara Files | Mission 2: six months after the vote, find the reporter, her source inside the Bureau, and the doors that stop a press. Five story decisions and a two-stage finale on edition night. | 1–2 h |
| The Oversight Inquiry | Short case: a surveillance report, and a committee vote on day 8. Decide where the report goes. | 8 days |

Stuck in Novara? [NOVARA_WALKTHROUGH.md](NOVARA_WALKTHROUGH.md) has a full route (spoilers).

## How the game works, briefly

- **A day:** queue orders, press **Advance day**. Orders resolve overnight; the press reports; tension rises.
- **People:** recruit with Bribe, Persuade, Flatter or Coerce (Dig finds the secrets coercion needs). Assets have *Hold* (how firmly you have them) and *Heat* (how much attention they draw).
- **Influence:** click an institution on the map and Cultivate it.
- **Crises:** when tension fills, a crisis strikes one institution. Choose a response that keeps your *relevance* above the requirement, or the network is finished.
- **Story decisions:** no relevance check; read the consequences and choose.

## Noir operations

**Intimidate** is a fear-based recruitment attempt with no evidence requirement. A compliant source starts with 30 hold. **Kill asset** removes the source permanently at settlement and trades institutional influence and stability for lower exposure. The death makes the paper. **Fund riots** is a three-day network play on the Plays desk. Its outcome can bring the next crisis forward.

## Play the optional fieldwork

Some orders can be handled personally: queue the order, then press **Handle personally**. Every sheet is built from the live game, so solving it tells you something true and settles the attempt. You can handle **two files a day**; anything else is delegated and runs at its normal odds.

| Order | Sheet | Solve it | Get it wrong |
|---|---|---|---|
| Dig for secrets | **Intercept**: turn two alphabet strips until the message reads; it ends with the target's surname and what their file holds | You learn the secret now and the dig is certain | Heat on the target |
| Persuade, Flatter | **Talking points**: pick three of six lines; the file says what drives them | A strong pitch recruits outright | A bad pitch is turned down |
| Bribe | **Sealed offer**: work out their price from rank, greed, loyalty and leverage | Exact price: certain. The envelope is paid on top | Too little: refused |
| Raise funds | **Forged counterfoil**: find the slip that was never paid (dated on a Sunday) | Extra $45 | Exposure rises |
| Go quiet | **Mole hunt** (three or more assets): clues single out the source drawing attention | Exposure falls further, the leak cools | The accused asset resents it |
| Install a loyalist (Groundwork) | **District sheet**: a fresh one-solution stamp puzzle | The stage cannot be discovered | Three bad filings: riskier |
| Wiretap (Listen) | **Intercept** naming someone at the target | Stage undiscoverable, their secret confirmed | Riskier stage |
| Skim contracts (Divert) | **Forged counterfoil** | Stage undiscoverable | Riskier stage |

Open the press archive and look for **Classifieds / Missing word** under an article. Guess the five-letter answer in four tries to unlock a source note, with a desk note on where stress is highest and which institution is most alert, for your field notebook. Newspapers do not count against the two daily files. Puzzle progress is included when you save your run.

## Building

The repository is the Godot project. Open it in Godot 4.5, then:

1. Install the export templates once: *Editor → Manage Export Templates → Download and Install*.
2. *Project → Export*, choose **Windows Desktop** or **Web**, and press *Export Project*. Output goes to `build/`.

From the command line:

```powershell
godot --headless --path . --export-release "Windows Desktop" build/windows/DeepState.exe
```

The presets pack `content/*.json` (scenarios, rules, maps) and leave out `tools/`, `results/` and `saved-games/`. For a Web build, Godot uses the Compatibility renderer automatically.

For writing scenarios see [content/README.md](content/README.md); for testing tools see [TEST_AND_DEBUG_GUIDE.md](TEST_AND_DEBUG_GUIDE.md).

## Credits

- Title lettering: Big Shoulders Stencil Display, © The Big Shoulders Project Authors (SIL Open Font License, `assets/fonts/OFL-BigShoulders.txt`).
- Body text and headings: Old Standard TT, © The Old Standard Project Authors (SIL Open Font License, `assets/fonts/OFL-OldStandard.txt`).
- Typewriter text (field sheets, map): Courier Prime (SIL Open Font License, `assets/fonts/OFL.txt`).
- Newspaper headlines: Abril Fatface by TypeTogether (SIL Open Font License, `assets/fonts/OFL-AbrilFatface.txt`).
- Music and sound effects: synthesised for this game by `tools/make_audio.py`; no samples are used.
- Archival photographs: Library of Congress, details in `assets/briefing/CREDITS.md`.
- Portraits are drawn procedurally by the game (`src/ui/agent_portrait.gd`).
