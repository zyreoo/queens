# Answers for Steam's content survey

Steam asks this before the store page and the build can be reviewed. It has three parts:
general content (makes the age ratings), mature content, and generative AI
([Valve's page](https://partner.steamgames.com/doc/gettingstarted/contentsurvey)). Valve's
page does not list the exact questions, so these answers go by topic. **The answers are
the owner's statement to Valve: read them before you send them.** Some cannot be changed
after approval without writing to Steam Support.

## 1. General content

| Topic | Answer |
|---|---|
| Violence, blood, fear | None |
| Sex, nudity | None. The court cards are clothed, classic playing-card figures |
| Bad language | None in the game's own text |
| Drugs, alcohol, tobacco | None |
| Gambling with real money | None |
| Simulated gambling | None: playing cards, but no betting, chips, stakes, odds or prizes |
| Purchases in the game, random items | None |
| Players interact online | **Yes.** They see each other's player names and room names (free text) and a fixed set of emotes. No text chat, no voice, no pictures |
| Shares the player's location | No |
| Filter and moderation | The server refuses offensive player and room names. The host can remove a player before the game starts. There is **no report or block button** yet |

If a question asks whether players can meet unmoderated content of other players, the
honest answer is yes, player and room names, filtered by a word list.

## 2. Mature content

Nothing to declare. No description needed.

## 3. Generative AI

**Pre-generated: yes.** Valve counts "Any kind of content that ships with your game and is
consumed by players that is created with the help of AI tools during development." Draft:

> The artwork (playing-card figures and pips, card back, logo, table backgrounds, and
> button and panel graphics) was generated with Canva's AI image tools, then selected,
> cleaned to a fixed palette and assembled into the game's sprites. No AI-generated voices
> or music are used.

Before sending, check two things:

- **Sound and music.** `assets/audio/LICENSES.md` names the author of every file:
  effects by Kenney, music by Abstraction, all CC0. If a file is replaced, check this again.
- **Text and code.** AI tools also helped to write the program and texts such as this
  store page. Valve's wording is about content players consume, so list the in-game texts
  if they were written with AI ("Interface texts were written with the help of AI").

**Live-generated: no.** Nothing is generated while the game runs. The bots follow fixed
rules on the server; they are not a language model.
