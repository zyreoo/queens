# Queens: Privacy Policy

<!-- The published page is made from this file: `python3 tools/make_site.py` writes it to
docs/ at the top of the repository. The words in [BRACKETS] are filled in by the same
script (see its --help). Whenever the server starts to store or log something new,
update this file and STORE-COMPLIANCE.md together, and run the script again. -->

Last updated: [DATE]

Queens is an online card game made by [DEVELOPER NAME], [COUNTRY] ("we").
Contact: [CONTACT EMAIL].

## In short

- You can play without an account.
- No ads, no analytics or tracking tools, no sale of data.
- The game server needs some data to run a game between several people. Most of it
  is deleted when the room closes.
- You can erase your data from the game: **Privacy → Delete my data**.

## What we process, and why

| Data | Why | How long |
|---|---|---|
| The player name you type | Shown to the others in your room | Until the room closes: when the last person leaves, or after 30 minutes in which nothing happens in its lobby. If you leave earlier, your name can stay with the room until its next game starts or it closes. |
| Room names, your moves, cards and emotes | To run the game. Room names and player counts of public rooms are visible to everyone. | As above |
| A random player id and session token | To give you your seat back after a lost connection | As above. The token stops working the moment you leave the room. |
| Your IP address | To carry the connection, and to stop abuse (too many connections, rooms or guessed room codes). The address that created a room is kept with it, and so is the address (with Steam, also the SteamID) of a player whom the host removed, so that they cannot come back to that room. | In memory while needed, with the room until it closes, and in the server log |
| Server log: IP address, time and length of connections, game version and platform, room codes, random player ids, and what happened (a game started or ended, a player left, a turn ran out) | To find faults and abuse. Player names, room names and SteamIDs are not logged. | 7 days |
| **Only if you play through Steam:** your SteamID, name, number of games, wins and forfeits, first and last visit | To show your statistics | Until you delete them |

Rooms and Steam statistics are kept in a database on the server's encrypted disk, so
that a game survives a restart. Our host copies that disk once a day and deletes each
copy after 5 days. Something that was on the disk when a copy was made, and was deleted
since, is therefore gone from the copies after at most 5 more days. We use the copies
only to repair the server.

On your device the game keeps your name, your settings and the session token. They
stay there until you delete them or remove the game. A device backup may include them.

We do not ask for your real name, email, contacts, photos, microphone, camera or
precise location. Please do not use personal details as a player or room name.

## Who else receives data

- **The other players in your room** see your player name and moves.
- **Fly.io**, our hosting provider, runs the server in Frankfurt, Germany, and processes
  the data for us. Fly.io is a company based in the United States; a data processing
  agreement covers what it does for us.
- **Valve (Steam)**, only in the Steam version: we ask Steam to confirm who you are.
- Authorities, when the law obliges us.

The store you got the game from (Apple, Google, Valve) processes data under its own
policy.

## Legal basis (EU, EEA and UK)

Running the game you asked for: performance of a contract. Logs and protection
against abuse: our legitimate interest in a working, fair service.

## Your rights

You can ask for access, correction, deletion, restriction or a copy of your data,
object to its use, and complain to your data protection authority.

**Deleting:** Privacy → Delete my data in the game removes you from your room, and
erases your seat, your Steam statistics if you have any, and what is stored on the
device. If a game is running, your seat stays in it as "Deleted player" until the game
is over. Daily copies of the disk disappear within 5 days, and log entries, which are
not linked to a name, after the time above. Without the game, see [how to ask for
deletion](delete-data.html) or write to [CONTACT EMAIL].

## Children

The game is not directed at children under 13. We do not knowingly collect
personal data from them. Write to us if you think a child gave us such data.

## Security

The connection to the server is encrypted (TLS), and so is the server's disk. Access to the server is limited to
the people who run it.

## Changes

We publish changes on this page and update the date above.
