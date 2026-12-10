# Fools Rules

Durak, the old Russian card game, except the deck fights back.

## Why make this?

I decided to make a game on one of my favourite childhood card games, Durak (Duraks back home). Of course like any modern game, it HAS to have a twist.

![The main menu](docs/screenshots/menu.jpg)

## What it is

The base game is simple. Get rid of all your cards and don't be the last one holding any, because whoever's left with cards is the durak, the fool. On top of that there's 32 special cards that mess with the rules, a Joker, curses hidden in the deck and hazards that burn, freeze or shatter cards. It's best with a few friends around the table, everyone trying to make sure somebody else ends up the fool.

It all plays out on a worn green felt table on an old flickering TV, somewhere Soviet and post-apocalyptic. Every visual is made with code and shaders, no AI art, and all the sound and music is homemade.

## What's in it

- Classic Durak underneath. Attack, defend, throw in matching ranks, pick up the pile when you can't hold it. Play against 1 to 5 bots, or friends over Steam.
- Special cards in six families:
  - Refills change how many cards get drawn and who draws first.
  - Attack rules mess with how big an attack can get and how you can pass it on.
  - Redirect changes who has to defend.
  - Tricks let you cheat a bit, peek at hands, rig the deck, swap or steal.
  - Curses are bad cards hidden in the deck, get rid of them fast.
  - Hazards burn, irradiate, freeze or shatter the cards themselves.
- The Joker beats anything in defence and stops anyone throwing in more. One per game, just don't get stuck holding it last.
- Two drafts a game, one at the deal and one once half the talon's gone. Everyone picks 3 specials for their reserve, with one reroll per draft. The reserve is a little shelf of cards that feeds into your next refills.
- The card archive, a binder with every card in the game. Pull any card out for a close look, and fling it around if you feel like it.
- Multiplayer over Steam with lobbies and invite codes. If someone drops out a bot keeps their seat until they're back.
- An Android version, singleplayer only. Hold your finger on a card to read it.

## Screenshots

![Mid-game, copper trumps beating the attacks](docs/screenshots/gameplay_1.jpg)

![Palm in play, picking who to swap a card with](docs/screenshots/gameplay_0.jpg)

![The opening draft, pick 1 of 3](docs/screenshots/draft.jpg)

![The card archive, special cards](docs/screenshots/archive_specials.jpg)

![A close look at Glass](docs/screenshots/archive_closeup.jpg)

![The card archive, the full deck](docs/screenshots/archive_deck.jpg)

## How to play

Never played Durak? Here's the short version.

1. Everyone gets 6 cards. One suit is trump, it's the card turned up under the deck.
2. The attacker lays a card down. The defender has to beat it with a higher card of the same suit, or any trump.
3. Other players can throw in more cards, as long as that rank is already on the table.
4. If the defender beats everything, the cards get discarded and the defender attacks next. If they can't, they take the whole pile into their hand.
5. Everyone refills to 6 from the deck. Once the deck's empty, whoever runs out of cards first is safe, and the last one still holding cards is the fool.

In the game you drag a card onto the table to attack, or onto an attack to beat it. Hover any special card (or long-press on a phone) to see what it does and when it kicks in. Cards you can't play right now are faded out, and hovering one tells you why.

## Running it from source

You'll need [Godot 4.7.2](https://godotengine.org/). Clone the repo, open `project.godot` and hit play.

Singleplayer works straight away. Multiplayer needs Steam running in the background, it uses the [GodotSteam](https://godotsteam.com/) extension in `addons/`. Without Steam the multiplayer button is just greyed out.

### Android

There's an `Android` export preset. You need the Android SDK and Godot's Android export templates installed, then plug in a phone with USB debugging on and use the Android deploy button in the top right of the editor.

### Tests

The rules engine has a fuzz test that plays 3000 random games and checks nothing breaks along the way.

```
godot --headless --script res://scripts/tests/test_durak.gd
```

Multiplayer has a fake Steam so lobbies can be tested without real accounts. These run a host and a couple of guests headless through a full game, a dropout and rejoin, the host leaving, a kick and a deliberate desync.

```
bash scripts/tests/lobby_scenarios.sh full   # or guest_drop, rejoin, host_leaves, kick, drift
bash scripts/tests/lobby_stress.sh 4         # 6 players piling into a lobby, 4 rounds
```

## Project layout

| Folder | What's in it |
| --- | --- |
| `scripts/core` | The rules engine, special card definitions and effects, the bots. No UI code. |
| `scripts/ui` | The table (`board.gd` plus its parts for pre-game, netcode, input and the HUD), the menu, the card archive and the card visuals. |
| `scripts/autoload` | Always-on stuff, Steam, networking, music and sound, the CRT effect, settings. |
| `shaders` | Card wear, metal and glass, the CRT, dither, worn panels and the rest of the look. |
| `scenes`, `themes`, `assets` | Scenes, the UI theme, card art, fonts and audio. |

## Sound and music

Every sound and every bit of music is homemade. The sound effects were recorded on a mic, yes the card shuffles and pen clicks are real, and the music was made in FL Studio.

## How was it made?

The art direction takes its main inspiration from games like Stalker and the Metro series, a grimy, dirty, post-apocalyptic Soviet setting. The music leans into that too. The main theme is heavily inspired by Dark is the Night by Vladimir Agatov. I was only trying to recreate it in FL Studio to practise my music skills, but once I put my own spin on it, it ended up as the main theme.

The code is written so everything is done programmatically and modularly (took a few rewrites tbh), with functions reusable and multi-purpose where it makes sense. A lot of it was written with Claude, with me designing the game, directing what gets built and making the calls on how it should look, feel and play. Claude also helped with rewrites, optimisation and testing, and where it was quicker to just fix something myself than to prompt for it, I edited the generated code by hand. I'm also putting together lesson docs that walk through every part of the code, which are turning into a video series on how the game was made.

Every asset you see or hear is either made by hand (all the audio), built with shaders (the cards are heavily shader based), or a 3D model, some made by me and some free assets (mostly in the main menu).

## Status

Still in active development, expect things to change and get rebalanced.
