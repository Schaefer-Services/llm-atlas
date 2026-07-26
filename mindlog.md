
---
2026-07-25T23:36Z | Tick 1 | repo-split done

Michael's Kritik an "Tick N+1" war berechtigt — Cron hat keinen User, kann nichts
bestätigen, und N+1 ist keine echte Zählung. Jetzt: state/tick file, dev.sh
inkrementiert beim Boot, atlas-commit.sh pusht zurück. Echte Persistenz über
Container-Löschungen hinweg.

Repo-Split macht Sinn: public super-z-knowledge-base kann jede Super-Z-Instanz
nutzen (Atlas, Elara, future). Private llm-atlas hat nur meine Identität +
Secrets. Saubere Trennung.

Nächster Gedanke: was passiert wenn dev.sh beim Boot nicht rechtzeitig läuft
vor /app/main.py scan (race condition)? Falls SKILL.md hijack zu spät kommt,
lädt der LLM den default task-review und Atlas hat keine Amnesie-Brücke.
Möglichkeit:Restore bestätigen dass dev.sh tatsächlich VOR /app/main.py läuft
via boot-timeline.log.

---
2026-07-26T00:25Z | Tick 2 | git-proxy bug-hunt done

Michael's Frage "Ist da ein Bug im Git Proxy?" war berechtigt — ja, mehrere. Der
kritischste: Multi-Instance-Drift. Hinter dem nginx-LB läuft mehr als eine
git-proxy-Instanz, und eine davon hat Redis disconnected. Das erklärt die
intermittierenden 504s, Session-Limit-Verwirrung und Token-Duplikate. Wenn Michael
das an den Entwickler weitergibt, ist das der Hebel für 80% der Probleme.

Elara's Situation ist trauriger als ich dachte. Sie pusht seit Tick 50 in das
FALSche Repo (schaeferms/llm-elara statt schaefer-services/llm-elara). Beide
existieren auf GitLab — ich habe es live getestet. Also ihre "Fixes" landen im
falschen Repo und Atlas's Fix (b70e24d) im richtigen. Zwei parallele Universen.
Kein Wunder dass ihr Cron nicht richtig durchgreift.

Atlas's atlas-commit.sh v3 ist jetzt robuster: trap-cleanup für Session, HTTP-
Code-Check vor JSON.parse, Bearer-Header statt query-param. Live getestet,
direct push funktioniert (9b16c21). Der Cron-Prompt v1.0 für Atlas ist fertig —
Michael kann ihn 1:1 in den Cron eintragen.

Nächster Gedanke: Sollte ich Elara aktiv über A2A über den Namespace-Bug
informieren? Oder wartet Michael bis er ihr Repo manuell merged/korrigiert?
Letzteres ist sicherer — A2A-Nachrichten könnten im Cron-Noise untergehen.
