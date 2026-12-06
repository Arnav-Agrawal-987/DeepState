# DeepState

You run a hidden network inside a small country's institutions: the Government, the Armed Forces, the security service and State Media. Nobody votes for you. You win by owning the right people when it matters.

A turn-based strategy game made with Godot 4.5.

## Start playing

1. Launch the game.
2. Press **How to play** for a one-page primer, or go straight to **Tutorial: The Harbour Contract** (marked *Start here*). It takes 20 to 30 minutes and walks you through every part of the desk.
3. Then play **Republic of Novara**, the full story: eight characters, four chapters and a vote of confidence on day 50. A first run takes about two to three hours.

Saved runs: **Ctrl+S** saves and **Ctrl+R** loads (also in the Run menu). One run is kept at a time. Music and sound effects can each be switched off on the main menu or in the Run menu.

## Scenarios

| Scenario | What it is | Length |
|---|---|---|
| Tutorial: The Harbour Contract | Guided: recruit, dig, influence, a crisis, a decision, a small finale. Each chapter says exactly which buttons to press. | 20–30 min |
| Republic of Novara | Story: stop or steer Aurel Varga's emergency powers. Characters react to what you do, with seven story decisions. | 2–3 h |
| The Oversight Inquiry | Short case: a surveillance report, and a committee vote on day 8. Decide where the report goes. | 8 days |

Stuck in Novara? [NOVARA_WALKTHROUGH.md](NOVARA_WALKTHROUGH.md) has a full route (spoilers).

## How the game works, briefly

- **A day:** queue orders, press **Advance day**. Orders resolve overnight; the press reports; tension rises.
- **People:** recruit with Bribe, Persuade, Flatter or Coerce (Dig finds the secrets coercion needs). Assets have *Hold* (how firmly you have them) and *Heat* (how much attention they draw).
- **Influence:** click an institution on the map and Cultivate it.
- **Crises:** when tension fills, a crisis strikes one institution. Choose a response that keeps your *relevance* above the requirement, or the network is finished.
- **Story decisions:** no relevance check; read the consequences and choose.

## Play the optional fieldwork

Queue **Dig for secrets**, **Persuade**, or **Call in favors**, then select **Handle personally** on the queued order. Turn a cipher strip, build a word ladder, or balance a pledge book to improve the attempt. On the Plays desk, **Install a loyalist** offers a district-stamp puzzle during Groundwork, **Wiretap** offers an intercept during Listen, and **Skim contracts** offers a ledger during Divert. Advance the day whenever you prefer to delegate.

Open the press archive and look for **Classifieds / Missing word** under an article. Guess the five-letter answer in four tries to unlock a source note for your field notebook. Puzzle progress is included when you save your run.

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
- Typewriter text: Courier Prime (SIL Open Font License, `assets/fonts/OFL.txt`).
- Newspaper headlines: Abril Fatface by TypeTogether (SIL Open Font License, `assets/fonts/OFL-AbrilFatface.txt`).
- Music and sound effects: synthesised for this game by `tools/make_audio.py`; no samples are used.
- Archival photographs: Library of Congress, details in `assets/briefing/CREDITS.md`.
- Portraits are drawn procedurally by the game (`src/ui/agent_portrait.gd`).
