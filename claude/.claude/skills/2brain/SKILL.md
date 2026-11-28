---
name: 2brain
description: >-
  Mémoire persistante d'Arthur (~/2brain, Obsidian-compatible, partagée par tous ses agents).
  À utiliser au démarrage de session, et dès qu'il parle de sa mémoire, de ce qu'on a fait,
  de ses projets, d'un projet nommé (Eduvia, NS. CAPITAL, 2fleet, dotfiles…), d'une décision,
  d'une leçon, d'une note ou d'un rapport à garder.
---

# 2brain

Le contrat qui fait foi est **`~/2brain/START.md`**. Cette skill n'ajoute que des recettes pratiques.

## Lire
1. `~/2brain/START.md`, puis `profile/arthur.md` + `profile/preferences.md`, puis `index.md`.
2. Projet actif : `projects/<slug>.md`. Le slug se trouve par le dossier courant (table de START §1) ou par un alias (`rg -il '<alias>' ~/2brain/index.md`).
3. Chercher :
   - `rg -n '<mot>' ~/2brain --glob '!raw/**'` pour le savoir rédigé ;
   - `rg -n '<mot>' ~/2brain/raw/sessions` pour les épisodes ;
   - `rg -l '\[\[<slug>\]\]' ~/2brain` pour les rétroliens ;
   - `rg -l 'status: accepted' ~/2brain/decisions | xargs rg -l '<sujet>'` pour les décisions en vigueur.

## Écrire (règles : START §2)
- **Épisode de fin de session**, un nouveau fichier jamais modifié ensuite :
  `~/2brain/raw/sessions/$(date +%Y/%m)/$(date +%Y-%m-%d-%H%M)-$(hostname)-<agent>.md`, gabarit `_meta/templates/session.md`.
- **Décision** : `decisions/YYYY-MM-DD-<slug>.md` (gabarit `decision`), à lier depuis le hub du projet.
- **Fait durable** : une ligne `- YYYY-MM-DD — …` sous `## Observations` de l'entité ou du hub, et mise à jour de `updated:`.
- **Leçon** : uniquement dans `inbox/proposals/`. Seul Arthur l'active.
- **Nouvelle note** : copier le gabarit `_meta/templates/<type>.md`, slug ASCII unique, lier la première mention de chaque entité `[[slug]]`.
- **Interdits** :
  - modifier `raw/`, `journal/`, `index.md` (généré) ;
  - déplacer un fichier qui a un lien public Seafile ;
  - y mettre un secret.

## Vérifier
`python3 ~/2brain/_meta/scripts/build-index.py --check` liste les frontmatter invalides. L'index est régénéré automatiquement à chaque commit.
