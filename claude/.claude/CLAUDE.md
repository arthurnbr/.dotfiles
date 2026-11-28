# Global Instructions

## Dotfiles (stow + git)

Ce fichier (`~/.claude/CLAUDE.md`) est un **symlink** géré par [GNU Stow](https://www.gnu.org/software/stow/) depuis mon repo dotfiles :

- **Repo** : `~/.dotfiles` (remote: `git@github.com:arthurnbr/.dotfiles.git`)
- **Source réelle** : `~/.dotfiles/claude/.claude/CLAUDE.md`
- **Setup** : `~/.dotfiles/setup.sh` (le package `claude` est dans la liste `PACKAGES`)

Je travaille **de la même manière sur tous mes OS** : chaque machine clone le repo dotfiles dans `~/.dotfiles` puis exécute `setup.sh` (macOS) ou `setup-arch.sh` (Arch / Omarchy), qui fait `stow --target="$HOME" claude` (entre autres).

**Règles pour Claude** :
- Toute modification de `~/.claude/CLAUDE.md` édite en réalité le fichier du repo dotfiles via le symlink — c'est voulu.
- Après une modification, **commit et push dans le repo dotfiles** (`~/.dotfiles`), sans demander confirmation, pour que la config soit synchronisée sur mes autres machines. Ne jamais laisser un changement non commité dans ce repo.
- Si tu ajoutes un nouveau fichier de config à gérer globalement (pas seulement `CLAUDE.md`), place-le dans `~/.dotfiles/<package>/<chemin-relatif-à-HOME>/` et, si c'est un nouveau package, ajoute-le à `PACKAGES` dans `setup.sh` et re-stow.

## Mémoire persistante (2brain)

J'ai une **mémoire persistante**, synchronisée sur toutes mes machines et partagée par tous mes agents. Elle est dans `~/2brain` (bibliothèque Seafile, synchro en temps réel ; historique git automatique hors de la bibliothèque).

**Au démarrage de CHAQUE session :**
1. Lis **`~/2brain/START.md`**, le contrat canonique. Ce bloc n'est qu'un pointeur.
2. Charge `~/2brain/profile/arthur.md` + `profile/preferences.md` (toujours), puis `~/2brain/index.md` (carte : projets avec alias, entités, décisions).
3. Charge le hub du projet actif `~/2brain/projects/<slug>.md`. Le projet se trouve par le dossier courant (table de `START.md` §1) ou par le nom que je cite (alias dans `index.md`).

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
- **Déployer, redémarrer ou arrêter = feu vert explicite de ma part** (projet + machine). Perso → Coolify `cool.nobrega.fr` ; Eduvia → process du repo.
- **Livrer un document** : chemin local + lien Seafile public. Un fichier à lien public ne se déplace jamais.

Si `~/2brain/START.md` est absent (machine pas encore amorcée), relancer `setup*.sh`.


## Tmux Window Naming

When running inside a tmux session, rename the current tmux window to a short name (2-4 words max) reflecting the current task or modifications being made.

**IMPORTANT**: you MUST rename the window **every time the focus of the work changes** — not just once at the start of the conversation. As soon as you switch to a different task, feature, bug, or area of the codebase, update the window name immediately to reflect the new focus. A stale window name is worse than no name — it misleads. Be proactive: if in doubt, rename.

Before renaming, check if the window has a custom name set by the user (i.e. not the default shell name like "zsh", "bash", or "claude"). If it already has a custom name, do not rename it.

```bash
# Check current window name before renaming
tmux display-message -p '#W'
# Only rename if the name is a default one (zsh, bash, claude, etc.)
tmux rename-window "short-task-name"
```

## Herdr (terminal multiplexer)

Arthur utilise **herdr** (`~/.local/bin/herdr`) comme terminal workspace manager (à la place de tmux natif). Commandes utiles :

```bash
# Lister les panes
herdr pane list

# Splitter un pane (créer un nouveau à côté)
herdr pane split <pane_id> --direction right|down [--cwd PATH] [--focus]

# Envoyer du texte / des touches dans un pane
herdr pane send-text <pane_id> "<command>"
herdr pane send-keys <pane_id> Enter

# Lire le contenu d'un pane
herdr pane read <pane_id> [--lines N]

# Renommer / fermer un pane
herdr pane rename <pane_id> "label"
herdr pane close <pane_id>

# Exécuter une commande dans un pane
herdr pane run <pane_id> "<command>"
```

**Tabs** (préféré aux panes pour les processus longs) :

```bash
herdr tab create [--cwd PATH] [--label TEXT] [--no-focus]
herdr tab list
herdr tab close <tab_id>
```

**Pour lancer des serveurs ou processus longs** : créer une **tab** (pas un pane), la nommer, et y envoyer la commande via `herdr pane send-text <root_pane_id>` — ne pas bloquer le pane agent.