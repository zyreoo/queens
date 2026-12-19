# queens-server-node (abandonat)

Serverul Node.js/Express original al jocului Queens (HTTP polling pe `/join`, `/state`, `/play`).

**Nu mai e folosit și nu se mai întreține.** A fost înlocuit de un server nou scris în Go,
care trăiește într-un repo separat și vorbește cu clientul Godot prin WebSocket.

Codul e păstrat aici doar ca referință pentru regulile vechi. Problemele cunoscute sunt
descrise în auditul tehnic (secțiunea 2).

Istoric:

- Serverul a avut și un repo propriu, `zyreoo/queens-server-host`, folosit pentru deploy.
  Acel repo nu mai e sursa de adevăr.
- Certificatele TLS care stăteau în `ssl/` au fost scoase; vezi `SECURITY-NOTE.md` din rădăcină.
