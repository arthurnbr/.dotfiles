# Instructions globales (Codex, OMP, Antigravity)

## Mémoire persistante (2brain)

Arthur a une **mémoire persistante**, synchronisée sur toutes ses machines et partagée par tous ses agents. Elle est dans `~/2brain` (bibliothèque Seafile, synchro en temps réel ; historique git automatique hors de la bibliothèque).

**Au démarrage de CHAQUE session :**
1. Lis **`~/2brain/START.md`**, le contrat canonique. Ce fichier n'est qu'un pointeur.
2. Charge `~/2brain/profile/arthur.md` + `profile/preferences.md` (toujours), puis `~/2brain/index.md` (carte : projets avec alias, entités, décisions).
3. Charge le hub du projet actif `~/2brain/projects/<slug>.md`. Le projet se trouve par le dossier courant (table de `START.md` §1) ou par le nom cité (alias dans `index.md`).

**Pendant et à la fin du travail**, écris dans 2brain selon `START.md` §2 :
- fin de session → `raw/sessions/` ;
- décision → `decisions/` ;
- fait durable → la note de l'entité ou du projet ;
- leçon → `inbox/proposals/` ;
- livrable → `projects/<slug>/reports/`.

Propose un récap avant de conclure. Les fichiers jetables vont dans `~/2brain-scratch/<slug>/`, **jamais en vrac dans un repo de code**.

**Invariants** (détails dans `START.md` §4-5) :
- **Eduvia** (`~/Documents/eduvia*`, `~/eduvia*`, tâche `EDU-n`) → GDP **eduplanner** (outils `gdp_*`, skill `gdp`). **Jamais Vikunja.**
- Tout le reste → **Vikunja** (MCP `vikunja`). « Tâche N » = `index`, pas `id`.
- **Déployer, redémarrer ou arrêter = feu vert explicite d'Arthur** (projet + machine). Perso → Coolify `cool.nobrega.fr` ; Eduvia → process du repo.
- **Livrer un document** : chemin local + lien Seafile public. Un fichier à lien public ne se déplace jamais.

Si `~/2brain/START.md` est absent (machine pas amorcée), relancer `setup*.sh`.

## Dotfiles

Ce fichier est géré par GNU Stow depuis `~/.dotfiles` (package `claude`,
source : `~/.dotfiles/claude/.codex/AGENTS.md`) ; OMP le lit via
`~/.omp/agent/AGENTS.md` (symlink du package `omp`) et Antigravity via
`~/.gemini/config/AGENTS.md` (symlink du package `antigravity`). Après
modification, commit + push dans `~/.dotfiles` pour synchroniser les autres
machines.
