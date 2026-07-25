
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
