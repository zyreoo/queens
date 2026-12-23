#!/usr/bin/env python3
"""Protocol smoke test: plays a full game against a running queens-server-go
using exactly the messages the Godot client builds (scripts/protocol.gd), in
the same order (wait for hello -> rejoin? -> requests with request_id).

It checks the wire contract, not the Godot code. Usage:

    pip install websockets
    python3 tools/protocol_smoke.py ws://localhost:8080/ws [players=2]

Exit code 0 = a full game (create, list, join, ready, select, draw, discard
or swap, King peek / Jack swap when they come up, disconnect + rejoin
mid-game, QUEENS final round, result, rematch ready) worked with no
unexpected error. Works with protocol versions 2 and 3.
"""
import asyncio
import json
import sys

import websockets

URL = sys.argv[1] if len(sys.argv) > 1 else "ws://localhost:8080/ws"
N = int(sys.argv[2]) if len(sys.argv) > 2 else 2


class Client:
    def __init__(self, name):
        self.name = name
        self.ws = None
        self.req = 0
        self.token = ""
        self.player_id = ""
        self.state = None
        self.version = -1
        self.peeks = []
        self.inbox = asyncio.Queue()

    async def connect(self):
        self.ws = await websockets.connect(URL)
        hello = json.loads(await self.ws.recv())
        assert hello["type"] == "hello" and hello["protocol"] in (2, 3), hello
        if self.token:  # Network._on_hello: rejoin first
            await self.ws.send(json.dumps({"type": "rejoin", "session_token": self.token, "request_id": "rejoin"}))
        self.reader = asyncio.create_task(self._read())

    async def _read(self):
        try:
            async for raw in self.ws:
                msg = json.loads(raw)
                t = msg["type"]
                if t == "error":
                    raise AssertionError(f"{self.name} got error {msg}")
                if t == "joined":
                    self.token = msg["session_token"]
                    self.player_id = msg["player_id"]
                    self.version = -1
                if t == "state":
                    if self.version >= 0 and msg["version"] < self.version:
                        continue
                    self.version = msg["version"]
                    self.state = msg
                if t == "peek":
                    self.peeks.append(msg)
                await self.inbox.put(msg)
        except websockets.ConnectionClosed:
            pass

    async def send(self, msg):
        self.req += 1
        msg["request_id"] = f"c{self.req}"
        await self.ws.send(json.dumps(msg))

    async def wait(self, pred, what, timeout=5):
        async def loop():
            while True:
                if self.state is not None and pred(self.state):
                    return self.state
                await self.inbox.get()
        try:
            return await asyncio.wait_for(loop(), timeout)
        except asyncio.TimeoutError:
            raise AssertionError(f"{self.name}: timed out waiting for {what}; last state={json.dumps(self.state)[:600]}")

    def game(self):
        return (self.state or {}).get("game") or {}

    def my_hand(self):
        for h in self.game().get("hands", []):
            if h["player_id"] == self.player_id:
                return h
        return None


async def main():
    clients = [Client(f"P{i}") for i in range(N)]
    a = clients[0]
    await a.connect()
    # menu_screen._on_create
    await a.send({"type": "create_room", "player_name": "Alice", "room_name": "Alice's room", "public": True, "max_players": N})
    await a.wait(lambda s: s["room"]["players"], "room state")
    code = a.state["room"]["code"]
    print("room", code)

    for i, c in enumerate(clients[1:], 1):
        await c.connect()
        await c.send({"type": "list_rooms"})
        msg = None
        while msg is None or msg["type"] != "room_list":
            msg = await asyncio.wait_for(c.inbox.get(), 5)
        assert any(r["code"] == code for r in msg["rooms"]), msg
        await c.send({"type": "join_room", "player_name": f"Bob{i}", "code": code.lower() + " "})
        await c.wait(lambda s: len(s["room"]["players"]) == i + 1, "join")

    for c in clients:  # lobby_screen._toggle_ready
        await c.send({"type": "set_ready", "ready": True})
    for c in clients:
        await c.wait(lambda s: (s.get("game") or {}).get("phase") == "selecting", "selecting")

    for c in clients:  # game_screen._on_card_clicked x2
        ids = [card["id"] for card in c.my_hand()["cards"][:2]]
        await c.send({"type": "select_initial", "card_ids": ids})
    for c in clients:
        await c.wait(lambda s: (s.get("game") or {}).get("phase") == "playing", "playing")
        assert any(p["reason"] == "initial" for p in c.peeks), c.peeks

    by_id = {c.player_id: c for c in clients}
    turns = 0
    rejoined = False
    kings = 0
    jacks = 0
    queens = False
    while True:
        g = a.game()
        if g["phase"] == "finished":
            break
        cur = by_id[g["turn_player_id"]]
        await cur.wait(lambda s: s["version"] >= a.version, "sync")
        g = cur.game()
        step = g["step"]
        hand = cur.my_hand()["cards"]
        assert all("rank" not in c for h in g["hands"] for c in h["cards"]), "no faces in hands while playing"
        if step == "draw":
            turns += 1
            if turns >= 12 and not g.get("queens_called_by"):
                await cur.send({"type": "call_queens"})
                queens = True
            else:
                await cur.send({"type": "draw_card"})
        elif step == "decide":
            drawn = g["drawn_card"]
            assert "rank" in drawn, "the current player sees the drawn card's face"
            for other in clients:
                if other is not cur:
                    await other.wait(lambda s, v=cur.version: s["version"] >= v, "sync")
                    assert "rank" not in other.game()["drawn_card"], "others must not see the drawn card"
            if drawn["rank"] >= 11 or turns % 2 == 0:
                await cur.send({"type": "discard_drawn"})
            else:
                await cur.send({"type": "swap_drawn", "card_id": hand[turns % len(hand)]["id"]})
        elif step == "king_peek":
            kings += 1
            await cur.send({"type": "king_peek", "card_id": hand[0]["id"]})
        elif step == "jack_swap":
            jacks += 1
            target = next(h for h in g["hands"] if h["player_id"] != cur.player_id and h["cards"])
            await cur.send({"type": "jack_swap", "card_id": hand[0]["id"],
                            "target_player_id": target["player_id"], "target_card_id": target["cards"][-1]["id"]})
        else:
            raise AssertionError(f"unknown step {step}")
        v = a.version
        await a.wait(lambda s, v=v: s["version"] > v, "next state")

        if turns == 4 and not rejoined and N >= 2:
            rejoined = True
            b = clients[1]
            await b.ws.close()
            await a.wait(lambda s: any(not p["connected"] for p in s["room"]["players"]), "disconnected flag")
            await b.connect()
            await b.wait(lambda s: all(p["connected"] for p in s["room"]["players"]), "rejoin")
            print("rejoin ok")

    res = a.game()["result"]
    print("result", res["reason"], "winners", res["winners"], [(p["player_id"], p["score"]) for p in res["players"]])
    assert res["reason"] == "queens"
    assert a.state["room"]["phase"] == "lobby"
    # result_screen._on_again
    for c in clients:
        await c.send({"type": "set_ready", "ready": True})
    for c in clients:
        await c.wait(lambda s: (s.get("game") or {}).get("phase") == "selecting", "rematch")
    # GameState.leave_room
    await clients[-1].send({"type": "leave_room"})
    print(f"OK: {turns} turns, {kings} king peeks, {jacks} jack swaps, queens={queens}, rejoin={rejoined}, rematch started")
    for c in clients:
        c.reader.cancel()
        await c.ws.close()


asyncio.run(main())
